#!/usr/bin/env node
/*
 * check.js
 * Bulletin, a sample of FreeCoreData for Cappuccino
 *
 * The sample in a browser, used as a person would use it: that the cibs
 * load and are connected, that a post written on one board reaches the
 * other - another stack on the same database - through the persistent
 * history, that the History window shows the log with its tombstones,
 * that a board merges only what it did not write itself, that its token
 * is kept, and that Compact History purges.  Then the same page in a
 * second tab of the same browser: what is posted in one tab appears in
 * the other.  The browser is a Chromium without a window, driven over
 * its debugging port with Node's own WebSocket; nothing is installed.
 *
 *   Examples/Bulletin/setup.sh
 *   (cd Examples/Bulletin && python3 -m http.server 8646) &
 *   CHROME=/path/to/chrome node Examples/Bulletin/check.js [page, http://127.0.0.1:8646/]
 *
 * CHROME names a Chrome, Chromium or chrome-headless-shell binary; without
 * it the usual places are tried.  The browser's profile is new, so the
 * store is empty at first.  CHECK_SHOTS names a folder for screenshots
 * (CHECK_SCALE=2 for sharp ones).  Each step prints a line; the exit
 * status says whether any failed.
 */

const { spawn } = require("child_process");
const fs = require("fs");
const os = require("os");
const path = require("path");

const pageURL = process.argv[2] || "http://127.0.0.1:8646/";
const debugPort = Number(process.env.CHECK_DEBUG_PORT || 9386);
const shots = process.env.CHECK_SHOTS;
const scale = Number(process.env.CHECK_SCALE || 1);

function findBrowser()
{
    const candidates = [process.env.CHROME,
        "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
        "/Applications/Chromium.app/Contents/MacOS/Chromium",
        "/usr/bin/chromium", "/usr/bin/chromium-browser", "/usr/bin/google-chrome"];

    /* Playwright's, if it was ever installed for something else. */
    for (const cache of [path.join(os.homedir(), "Library/Caches/ms-playwright"), path.join(os.homedir(), ".cache/ms-playwright")])
    {
        if (!fs.existsSync(cache))
            continue;

        for (const name of fs.readdirSync(cache).filter(name => name.startsWith("chromium_headless_shell-")).sort().reverse())
            for (const folder of fs.readdirSync(path.join(cache, name)))
                candidates.push(path.join(cache, name, folder, "chrome-headless-shell"));
    }

    return candidates.find(candidate => candidate && fs.existsSync(candidate));
}

/* --- the browser ------------------------------------------------------ */

let browser = null, profile = null;

async function openBrowser()
{
    const binary = findBrowser();

    if (!binary)
        throw new Error("no Chromium found: name one with CHROME");

    profile = fs.mkdtempSync(path.join(os.tmpdir(), "bulletin-check-"));
    browser = spawn(binary, ["--headless=new", "--remote-debugging-port=" + debugPort, "--user-data-dir=" + profile, "--window-size=1100,700", "--hide-scrollbars", "--no-first-run", "about:blank"], { stdio: "ignore" });

    for (let tries = 0; tries < 50; tries++)
    {
        try
        {
            return await (await fetch("http://127.0.0.1:" + debugPort + "/json")).json();
        }
        catch (error)
        {
            await new Promise(resolve => setTimeout(resolve, 200));
        }
    }

    browser.kill();
    throw new Error(binary + " did not open its debugging port " + debugPort);
}

async function closeBrowser()
{
    if (!browser)
        return;

    await new Promise(function(resolve)
    {
        browser.on("exit", resolve);
        browser.kill();
    });

    fs.rmSync(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
}

/* A page of the browser's: the first is the one it opened with, another
   is a tab more - of the same profile, so of the same IndexedDB. */
async function openPage(url)
{
    const target = browser
        ? await (await fetch("http://127.0.0.1:" + debugPort + "/json/new?about:blank", { method: "PUT" })).json()
        : (await openBrowser()).find(target => target.type === "page");
    const socket = new WebSocket(target.webSocketDebuggerUrl);
    await new Promise((resolve, reject) => { socket.onopen = resolve; socket.onerror = reject; });

    const waiting = new Map();
    const page = { console: [], exceptions: [], requests: [] };
    let next = 1;

    socket.onmessage = function(event)
    {
        const message = JSON.parse(event.data);

        if (message.id && waiting.has(message.id))
        {
            const { resolve, reject } = waiting.get(message.id);

            waiting.delete(message.id);
            message.error ? reject(new Error(JSON.stringify(message.error))) : resolve(message.result);
        }
        else if (message.method === "Runtime.consoleAPICalled")
            page.console.push(message.params.type + ": " + message.params.args.map(arg => arg.value !== undefined ? arg.value : arg.description).join(" "));
        else if (message.method === "Log.entryAdded")
            page.console.push(message.params.entry.level + ": " + message.params.entry.text + " " + (message.params.entry.url || ""));
        else if (message.method === "Runtime.exceptionThrown")
            page.exceptions.push(message.params.exceptionDetails.text + " " + ((message.params.exceptionDetails.exception || {}).description || ""));
        else if (message.method === "Network.requestWillBeSent")
            page.requests.push({ id: message.params.requestId, method: message.params.request.method, url: message.params.request.url });
        else if (message.method === "Network.responseReceived")
        {
            const request = page.requests.find(request => request.id === message.params.requestId);

            if (request)
                request.status = message.params.response.status;
        }
    };

    page.send = function(method, params)
    {
        const id = next++;

        socket.send(JSON.stringify({ id, method, params: params || {} }));

        return new Promise((resolve, reject) => waiting.set(id, { resolve, reject }));
    };

    page.evaluate = async function(expression)
    {
        const result = await page.send("Runtime.evaluate", { expression, returnByValue: true, awaitPromise: true });

        if (result.exceptionDetails)
            throw new Error("evaluate: " + JSON.stringify(result.exceptionDetails.exception || result.exceptionDetails));

        return result.result.value;
    };

    page.sleep = ms => new Promise(resolve => setTimeout(resolve, ms));

    page.waitFor = async function(expression, what)
    {
        const until = Date.now() + 15000;

        while (Date.now() < until)
        {
            try
            {
                if (await page.evaluate(expression))
                    return;
            }
            catch (error)
            {
            }

            await page.sleep(100);
        }

        throw new Error("timed out waiting for " + what);
    };

    page.click = async function(x, y, count)
    {
        await page.send("Input.dispatchMouseEvent", { type: "mouseMoved", x, y });

        for (let click = 1; click <= (count || 1); click++)
        {
            await page.send("Input.dispatchMouseEvent", { type: "mousePressed", x, y, button: "left", clickCount: click });
            await page.send("Input.dispatchMouseEvent", { type: "mouseReleased", x, y, button: "left", clickCount: click });
        }

        await page.sleep(150);
    };

    page.key = async function(key, code, keyCode, more)
    {
        const event = Object.assign({ key, code, windowsVirtualKeyCode: keyCode, nativeVirtualKeyCode: keyCode }, more || {});

        /* A key that types (Return) is a keyDown with its text. */
        await page.send("Input.dispatchKeyEvent", Object.assign({ type: event.text ? "keyDown" : "rawKeyDown" }, event));
        await page.send("Input.dispatchKeyEvent", Object.assign({ type: "keyUp" }, event));
        await page.sleep(100);
    };

    page.type = async function(text)
    {
        await page.send("Input.insertText", { text });
        await page.sleep(100);
    };

    page.screenshot = async function(name)
    {
        if (!shots)
            return;

        fs.mkdirSync(shots, { recursive: true });
        await page.send("Page.bringToFront");
        fs.writeFileSync(path.join(shots, name), Buffer.from((await page.send("Page.captureScreenshot", { format: "png" })).data, "base64"));
    };

    page.close = function()
    {
        try
        {
            socket.close();
        }
        catch (error)
        {
        }
    };

    await page.send("Runtime.enable");
    await page.send("Log.enable");
    await page.send("Network.enable");
    await page.send("Page.enable");
    await page.send("Emulation.setDeviceMetricsOverride", { width: 1100, height: 700, deviceScaleFactor: scale, mobile: false });
    page.navigate = url => page.send("Page.navigate", { url });
    await page.navigate(url);

    return page;
}

/* --- the check -------------------------------------------------------- */

let failures = 0;

function check(what, ok, detail)
{
    if (!ok)
        failures++;

    console.log((ok ? "ok    " : "FAIL  ") + what + (detail !== undefined && detail !== "" ? "  (" + detail + ")" : ""));
}

/* What is asked of a page: the application's objects, by where they are. */
const A = "objj_msgSend(CPApp, 'delegate')";
const board = author => `objj_msgSend(${A}, '${author}WindowController')`;
const history = `objj_msgSend(${A}, 'historyWindowController')`;
const reader = author => `${board(author)}._reader`;
const context = author => `objj_msgSend(${reader(author)}, 'context')`;
const coordinator = author => `objj_msgSend(${context(author)}, 'persistentStoreCoordinator')`;
const store = author => `objj_msgSend(${coordinator(author)}, 'persistentStores')[0]`;

function user(page)
{
    const centreOf = view => page.evaluate(`(function() { var rect = (${view})._DOMElement.getBoundingClientRect(); return [rect.left + rect.width / 2, rect.top + rect.height / 2]; })()`);
    const press = async view => page.click(...await centreOf(view));
    const rows = table => page.evaluate(`(function() { var table = ${table}, rows = []; for (var row = 0; row < objj_msgSend(table, 'numberOfRows'); row++) rows.push(objj_msgSend(table, 'tableColumns').map(function(column, index) { return objj_msgSend(objj_msgSend(table, 'viewAtColumn:row:makeIfNecessary:', index, row, true), 'stringValue'); }).join('|')); return rows.join('\\n'); })()`);
    const cell = (table, row) => page.evaluate(`(function() { var table = ${table}, rect = table._DOMElement.getBoundingClientRect(), frame = objj_msgSend(table, 'frameOfDataViewAtColumn:row:', 0, ${row}); return [rect.left + frame.origin.x + 12, rect.top + frame.origin.y + frame.size.height / 2]; })()`);
    const withoutTimes = text => text.replace(/\|\d\d:\d\d:\d\d\|/g, "|");

    return {
        press,
        /* a board's posts as its table shows them: "author|text", a line a post */
        posts: async author => withoutTimes(await rows(`${board(author)}.tableView`)),
        /* the log as its table shows it: "number|author|changes" */
        log: async () => withoutTimes(await rows(`${history}.tableView`)),
        times: async author => (await rows(`${board(author)}.tableView`)).split("\n").map(line => line.split("|")[1]),
        status: view => page.evaluate(`objj_msgSend(${view}.statusField, 'stringValue')`),
        write: async function(author, words, how)
        {
            await press(`${board(author)}.composeField`);
            await page.type(words);

            if (how === "button")
                await press(`${board(author)}.postButton`);
            else
                await page.key("Enter", "Enter", 13, { text: "\r" });
        },
        select: async (author, row) => page.click(...await cell(`${board(author)}.tableView`, row)),
        waitForPosts: (author, count, what) => page.waitFor(`objj_msgSend(${board(author)}.tableView, 'numberOfRows') === ${count} && objj_msgSend(objj_msgSend(${board(author)}.posts, 'arrangedObjects'), 'count') === ${count}`, what),
        waitForLog: (count, what) => page.waitFor(`objj_msgSend(${history}.tableView, 'numberOfRows') === ${count}`, what),
        started: () => page.waitFor(`typeof CPApp !== 'undefined' && CPApp && ${A} && ${board("alice")} && ${board("bob")} && ${history} && objj_msgSend(objj_msgSend(${history}, 'window'), 'isVisible')`, "the three windows"),
        /* every transaction a board's stack has: "number author" */
        transactions: author => page.evaluate(`objj_msgSend(objj_msgSend(${context(author)}, 'executeRequest:error:', objj_msgSend(CPPersistentHistoryChangeRequest, 'fetchHistoryAfterDate:', objj_msgSend(CPDate, 'distantPast')), null), 'result').map(transaction => objj_msgSend(transaction, 'transactionNumber') + ' ' + objj_msgSend(transaction, 'author')).join()`),
        merged: author => page.evaluate(`objj_msgSend(${reader(author)}, 'lastMergedCount')`)
    };
}

async function main()
{
    const page = await openPage(pageURL);
    const one = user(page);
    let other = null;

    try
    {
        await one.started();
        await page.sleep(300);

        /* the cibs */
        check("the boards' and the log's outlets are connected", await page.evaluate(`[[${board("alice")}, ['posts', 'tableView', 'composeField', 'postButton', 'deleteButton', 'statusField']], [${board("bob")}, ['posts', 'tableView', 'composeField', 'postButton', 'deleteButton', 'statusField']], [${history}, ['transactions', 'tableView', 'refreshButton', 'compactButton', 'statusField']]].map(pair => pair[1].filter(name => !pair[0][name]).join()).join('')`) === "");
        check("each board is a window of its own, loaded from the same cib", await page.evaluate(`objj_msgSend(${board("alice")}, 'window') !== objj_msgSend(${board("bob")}, 'window') && ${board("alice")}.tableView !== ${board("bob")}.tableView && [${board("alice")}, ${board("bob")}, ${history}].map(controller => objj_msgSend(controller, 'windowCibName') + ' ' + objj_msgSend(objj_msgSend(controller, 'window'), 'title')).join()`) === "BoardWindow Bulletin — alice,BoardWindow Bulletin — bob,HistoryWindow Bulletin — History");
        check("a board's posts are an array controller with the cib's entity, its context bound to the window's controller", await page.evaluate(`['alice', 'bob'].map(author => objj_msgSend(CPApp, 'delegate')[author + 'WindowController']).every(controller => objj_msgSend(controller.posts, 'className') === 'CPArrayController' && objj_msgSend(controller.posts, 'entityName') === 'Post' && objj_msgSend(controller.posts, 'managedObjectContext') === objj_msgSend(controller._reader, 'context') && objj_msgSend(objj_msgSend(controller.posts, 'infoForBinding:', 'managedObjectContext'), 'objectForKey:', CPObservedObjectKey) === controller)`));
        check("the tables are bound to their controllers, the columns to what a post and a transaction say of themselves", await page.evaluate(`[${board("alice")}, ${board("bob")}, ${history}].map(controller => (objj_msgSend(objj_msgSend(controller.tableView, 'infoForBinding:', 'content'), 'objectForKey:', CPObservedObjectKey) === (controller.posts || controller.transactions) && !objj_msgSend(controller.tableView, 'dataSource')) + ' ' + objj_msgSend(controller.tableView, 'tableColumns').map(column => objj_msgSend(objj_msgSend(column, 'infoForBinding:', 'value'), 'objectForKey:', CPObservedKeyPathKey).replace('arrangedObjects.', '')).join()).join(' / ')`) === "true author,timeDescription,text / true author,timeDescription,text / true transactionNumber,authorName,timeDescription,changesSummary");
        const loose = await page.evaluate(`[${board("alice")}, ${board("bob")}, ${history}].map(controller => ['composeField', 'postButton', 'deleteButton', 'refreshButton', 'compactButton'].filter(name => controller[name]).filter(name => !objj_msgSend(controller[name], 'action') || objj_msgSend(controller[name], 'target') !== controller || !objj_msgSend(controller, 'respondsToSelector:', objj_msgSend(controller[name], 'action'))).join()).join('')`);
        check("every control's action is one its window's controller has", loose === "", loose);
        check("Delete is enabled by the posts' controller", await page.evaluate(`objj_msgSend(objj_msgSend(${board("alice")}.deleteButton, 'infoForBinding:', 'enabled'), 'objectForKey:', CPObservedKeyPathKey) === 'canRemove' && !objj_msgSend(${board("alice")}.deleteButton, 'isEnabled')`));
        const menu = await page.evaluate(`(function() { var titles = [], wrong = []; (function walk(menu) { objj_msgSend(menu, 'itemArray').forEach(function(item) { if (objj_msgSend(item, 'isSeparatorItem')) return; titles.push(objj_msgSend(item, 'title')); if (objj_msgSend(item, 'hasSubmenu')) return walk(objj_msgSend(item, 'submenu')); var action = objj_msgSend(item, 'action'), target = objj_msgSend(item, 'target') || CPApp; if (!action || !objj_msgSend(target, 'respondsToSelector:', action)) wrong.push(objj_msgSend(item, 'title')); }); })(objj_msgSend(CPApp, 'mainMenu')); return titles.join() + ' / ' + wrong.join(); })()`);
        check("the menu is the cib's, and its items' actions are ones their targets have", menu === "Bulletin,About Bulletin,History,Refresh History,Compact History / ", menu);

        /* the model and the two stacks */
        check("the model is the one the bundle's Info.plist names", await page.evaluate(`objj_msgSend(objj_msgSend(CPBundle, 'mainBundle'), 'objectForInfoDictionaryKey:', 'CPManagedObjectModels').join() + ' ' + objj_msgSend(objj_msgSend(objj_msgSend(${coordinator("alice")}, 'managedObjectModel'), 'entitiesByName'), 'allKeys').join()`) === "Bulletin.momd Post");
        check("there are two stacks: two coordinators, two contexts, two stores", await page.evaluate(`${coordinator("alice")} !== ${coordinator("bob")} && ${context("alice")} !== ${context("bob")} && ${store("alice")} !== ${store("bob")}`));
        check("on one database in IndexedDB, which is one store to both", await page.evaluate(`[${store("alice")}, ${store("bob")}].map(store => objj_msgSend(store, 'type') + ' ' + objj_msgSend(objj_msgSend(store, 'URL'), 'absoluteString')).join() + ' ' + (objj_msgSend(${store("alice")}, 'identifier') === objj_msgSend(${store("bob")}, 'identifier'))`) === "IndexedDB coredata://stores/Bulletin,IndexedDB coredata://stores/Bulletin true");
        check("each keeps a history and posts the remote change", await page.evaluate(`[${store("alice")}, ${store("bob")}].every(store => objj_msgSend(objj_msgSend(store, 'options'), 'objectForKey:', CPPersistentHistoryTrackingKey) && objj_msgSend(objj_msgSend(store, 'options'), 'objectForKey:', CPPersistentStoreRemoteChangeNotificationPostOptionKey))`));
        check("each context writes under its author's name", await page.evaluate(`['alice', 'bob'].map(author => objj_msgSend(objj_msgSend(objj_msgSend(CPApp, 'delegate')[author + 'WindowController']._reader, 'context'), 'transactionAuthor')).join()`) === "alice,bob");
        check("the boards are empty, and say whose they are", (await one.posts("alice")) === "" && (await one.status(board("alice"))) === "0 posts — you are “alice”" && (await one.status(board("bob"))) === "0 posts — you are “bob”", await one.status(board("alice")));
        check("the log is empty", (await one.log()) === "" && (await one.status(history)) === "0 transactions in the log", await one.status(history));

        /* alice posts; bob's stack learns of it through the history */
        await one.write("alice", "Hello from alice");
        await one.waitForPosts("alice", 1, "alice's post on her board");
        check("a post written on alice's board is a managed object of her context, saved", (await one.posts("alice")) === "alice|Hello from alice" && await page.evaluate(`objj_msgSend(objj_msgSend(${board("alice")}.posts, 'arrangedObjects')[0], 'className') === 'BLPost' && !objj_msgSend(${context("alice")}, 'hasChanges') && objj_msgSend(${board("alice")}.composeField, 'stringValue') === ''`), await one.posts("alice"));
        await one.waitForPosts("bob", 1, "alice's post on bob's board");
        check("it appears on bob's board: another object, of another context, read from the database", (await one.posts("bob")) === "alice|Hello from alice" && await page.evaluate(`(function() { var hers = objj_msgSend(${board("alice")}.posts, 'arrangedObjects')[0], his = objj_msgSend(${board("bob")}.posts, 'arrangedObjects')[0]; return hers !== his && objj_msgSend(his, 'managedObjectContext') === ${context("bob")} && objj_msgSend(objj_msgSend(hers, 'objectID'), 'isEqual:', objj_msgSend(his, 'objectID')); })()`), await one.posts("bob"));
        check("with the time it was written", /^\d\d:\d\d:\d\d$/.test((await one.times("bob"))[0]), (await one.times("bob"))[0]);
        check("the author filter: bob's reader merged alice's transaction, alice's merged none of her own", (await one.merged("bob")) === 1 && (await one.merged("alice")) === 0 && await page.evaluate(`objj_msgSend(objj_msgSend(${reader("bob")}, 'predicateForOthersTransactions'), 'predicateFormat')`).then(format => /^author != "bob" OR contextName != "board-bob-/.test(format)), (await one.merged("bob")) + " and " + (await one.merged("alice")));
        await one.waitForLog(1, "the transaction in the log");
        check("the History window shows the transaction", (await one.log()) === "1|alice|+Post" && (await one.status(history)) === "1 transaction in the log", await one.log());
        check("the boards count their posts", (await one.status(board("bob"))) === "1 post — you are “bob”", await one.status(board("bob")));

        /* bob answers, with the button */
        await one.write("bob", "Hi alice", "button");
        await one.waitForPosts("alice", 2, "bob's post on alice's board");
        await one.waitForPosts("bob", 2, "bob's post on his board");
        check("bob's post reaches alice's board the same way, in the order they were written", (await one.posts("alice")) === "alice|Hello from alice\nbob|Hi alice" && (await one.posts("bob")) === (await one.posts("alice")) && (await one.merged("alice")) === 1, await one.posts("alice"));
        check("words that are none are no post", await (async function() { await one.write("alice", "   "); await page.sleep(300); return (await one.posts("alice")).split("\n").length === 2 && (await one.transactions("alice")) === "1 alice,2 bob"; })());
        await page.evaluate(`objj_msgSend(${board("alice")}.composeField, 'setStringValue:', '')`);

        /* the token */
        check("each reader's token is where its store is", await page.evaluate(`['alice', 'bob'].every(author => { var reader = objj_msgSend(CPApp, 'delegate')[author + 'WindowController']._reader; return objj_msgSend(objj_msgSend(reader, 'lastToken'), 'isEqual:', objj_msgSend(objj_msgSend(objj_msgSend(reader, 'context'), 'persistentStoreCoordinator'), 'currentPersistentHistoryTokenFromStores:', null)); })`));
        check("and is kept, archived, in the user defaults", await page.evaluate(`['alice', 'bob'].every(author => { var archive = objj_msgSend(objj_msgSend(CPUserDefaults, 'standardUserDefaults'), 'objectForKey:', 'BLMergedToken.' + author), reader = objj_msgSend(CPApp, 'delegate')[author + 'WindowController']._reader; return typeof archive === 'string' && objj_msgSend(objj_msgSend(CPKeyedUnarchiver, 'unarchiveObjectWithData:', objj_msgSend(CPData, 'dataWithRawString:', archive)), 'isEqual:', objj_msgSend(reader, 'lastToken')); })`));
        check("a fetch after the token has nothing new", await page.evaluate(`objj_msgSend(objj_msgSend(objj_msgSend(${context("alice")}, 'executeRequest:error:', objj_msgSend(CPPersistentHistoryChangeRequest, 'fetchHistoryAfterToken:', objj_msgSend(${reader("alice")}, 'lastToken')), null), 'result'), 'count')`) === 0);

        /* alice deletes bob's post: the tombstone */
        await one.select("alice", 1);
        await page.waitFor(`objj_msgSend(${board("alice")}.deleteButton, 'isEnabled')`, "Delete enabled by the selection");
        await one.press(`${board("alice")}.deleteButton`);
        await one.waitForPosts("alice", 1, "the post gone from alice's board");
        await one.waitForPosts("bob", 1, "the post gone from bob's board");
        await one.waitForLog(3, "the deletion in the log");
        check("a post deleted on one board goes from the other", (await one.posts("bob")) === "alice|Hello from alice", await one.posts("bob"));
        check("the log has the deletion, with the text the tombstone kept", (await one.log()) === "1|alice|+Post\n2|bob|+Post\n3|alice|−Post (was “Hi alice”)", await one.log());
        await one.write("bob", "It was here a moment ago");
        await one.waitForPosts("alice", 2, "bob's second post");
        await one.waitForLog(4, "four transactions");
        await page.screenshot("bulletin.png");

        /* a second tab: two more stacks on the same database */
        const page2 = await openPage(pageURL);

        other = user(page2);
        other.page = page2;
        await other.started();
        await other.waitForPosts("alice", 2, "the posts in the other tab");
        await other.waitForLog(4, "the log in the other tab");
        check("a second tab opens the same database: the posts and the log are there", (await other.posts("bob")) === (await one.posts("bob")) && (await other.log()) === (await one.log()), await other.posts("bob"));
        check("as the same store", await page.evaluate(`objj_msgSend(${store("alice")}, 'identifier')`) === await page2.evaluate(`objj_msgSend(${store("alice")}, 'identifier')`));

        await other.write("bob", "From the other tab");
        await other.waitForPosts("alice", 3, "the post on the other board of the second tab");
        await one.waitForPosts("alice", 3, "the second tab's post on alice's board in the first");
        await one.waitForPosts("bob", 3, "the second tab's post on bob's board in the first");
        await one.waitForLog(5, "the second tab's transaction in the first tab's log");
        check("what is posted in one tab appears in the other, on both boards", (await one.posts("alice")) === "alice|Hello from alice\nbob|It was here a moment ago\nbob|From the other tab" && (await one.posts("bob")) === (await one.posts("alice")), await one.posts("alice"));
        check("the first tab's bob merged it too: it is his author's, of another tab's context", (await one.merged("bob")) === 1 && (await one.merged("alice")) === 1);

        await one.write("alice", "And back");
        await other.waitForPosts("bob", 4, "the first tab's post in the second");
        await other.waitForLog(6, "its transaction in the second tab's log");
        check("and the other way about", (await other.posts("alice")) === (await one.posts("alice")) && (await other.posts("bob")).split("\n")[3] === "alice|And back", await other.posts("bob"));
        check("the transactions have the same numbers in both tabs, for all four stacks", (await one.transactions("alice")) === "1 alice,2 bob,3 alice,4 bob,5 bob,6 alice" && [await one.transactions("bob"), await other.transactions("alice"), await other.transactions("bob")].every(numbers => numbers === "1 alice,2 bob,3 alice,4 bob,5 bob,6 alice"), await other.transactions("bob"));
        check("the logs are the same", (await other.log()) === (await one.log()) && (await one.log()).split("\n")[4] === "5|bob|+Post", await other.log());
        await page2.screenshot("bulletin-2-other-tab.png");

        /* both tabs writing at once: the numbers are the database's */
        await Promise.all([page.evaluate(`objj_msgSend(${board("alice")}.composeField, 'setStringValue:', 'At once, one'), objj_msgSend(${board("alice")}, 'post:', null), 1`), page2.evaluate(`objj_msgSend(${board("bob")}.composeField, 'setStringValue:', 'At once, two'), objj_msgSend(${board("bob")}, 'post:', null), 1`)]);
        await one.waitForPosts("bob", 6, "both posts in the first tab");
        await other.waitForPosts("alice", 6, "both posts in the second tab");
        await one.waitForLog(8, "both transactions in the first tab's log");
        await other.waitForLog(8, "both transactions in the second tab's log");
        const numbers = await one.transactions("alice");
        check("two tabs saving at once do not share a transaction number", /^1 alice,2 bob,3 alice,4 bob,5 bob,6 alice,7 (alice,8 bob|bob,8 alice)$/.test(numbers) && [await one.transactions("bob"), await other.transactions("alice"), await other.transactions("bob")].every(others => others === numbers), numbers);

        /* Compact History */
        await page.sleep(300);
        await one.press(`${history}.compactButton`);
        await one.waitForLog(0, "the log purged");
        check("Compact History purges what every board has merged: all of it", (await one.status(history)) === "Compacted: 8 purged, 0 kept" && await page.evaluate(`objj_msgSend(${history}._log, 'transactionCount')`) === 0, await one.status(history));
        await other.waitForLog(0, "the log purged in the second tab");
        check("and the purge is the other tab's too", (await other.log()) === "" && await page2.evaluate(`objj_msgSend(${history}._log, 'transactionCount')`) === 0);
        check("the posts are not the history's: they stay", (await one.posts("alice")).split("\n").length === 6 && (await other.posts("bob")).split("\n").length === 6);

        await other.write("alice", "After the purge");
        await other.waitForPosts("bob", 7, "a post after the purge on the other board");
        await one.waitForPosts("alice", 7, "a post after the purge in the first tab");
        await one.waitForPosts("bob", 7, "a post after the purge in the first tab, on bob's board");
        await one.waitForLog(1, "the log going on");
        check("after the purge the boards go on merging, and the numbers go on", (await one.log()) === "9|alice|+Post" && (await one.posts("bob")).split("\n")[6] === "alice|After the purge", await one.log());

        /* loaded again */
        await page.navigate(pageURL);
        await page.sleep(500);
        await one.started();
        await one.waitForPosts("alice", 7, "the posts, read again");
        await one.waitForLog(1, "the log, read again");
        check("loaded again, the posts and the log are read from IndexedDB", (await one.posts("bob")) === (await other.posts("bob")) && (await one.log()) === "9|alice|+Post", (await one.posts("bob")) + " / " + (await other.posts("bob")));
        check("and the readers go on from their kept tokens", await page.evaluate(`['alice', 'bob'].every(author => { var reader = objj_msgSend(CPApp, 'delegate')[author + 'WindowController']._reader; return objj_msgSend(objj_msgSend(reader, 'lastToken'), 'isEqual:', objj_msgSend(objj_msgSend(objj_msgSend(reader, 'context'), 'persistentStoreCoordinator'), 'currentPersistentHistoryTokenFromStores:', null)); })`));
        await one.write("bob", "Still here");
        await other.waitForPosts("alice", 8, "a post of the page loaded again, in the other tab");
        check("and write on, to the other tab too", (await other.log()) === "9|alice|+Post\n10|bob|+Post", await other.log());
    }
    catch (error)
    {
        failures++;
        console.log("FAIL  " + error.message);
        await page.screenshot("bulletin-failed.png").catch(() => {});

        if (other)
            await other.page.screenshot("bulletin-failed-other-tab.png").catch(() => {});
    }

    /* Classes/Info.plist is asked for by Objective-J's loader, which looks
       for a bundle where a file is; a browser asks for a favicon. */
    const expected = line => /Classes\/Info\.plist/.test(line) || /favicon\.ico/.test(line);
    const pages = other ? [page, other.page] : [page];

    check("nothing was thrown", pages.every(each => each.exceptions.length === 0), pages.map(each => each.exceptions.join(" | ")).join(" | "));
    check("the console has no errors of the sample's", pages.every(each => each.console.filter(line => !expected(line)).length === 0), pages.map(each => each.console.filter(line => !expected(line)).join(" | ")).join(" | "));
    pages.forEach(each => each.close());
    await closeBrowser();

    console.log(failures ? failures + " failed" : "all passed");
    process.exit(failures ? 1 : 0);
}

main().catch(async function(error)
{
    console.error("check: " + error.message);
    await closeBrowser().catch(() => {});
    process.exit(1);
});
