#!/usr/bin/env node
/*
 * check.js
 * Notes, a sample of FreeCoreData for Cappuccino
 *
 * The sample in a browser, used as a person would use it: that the cib
 * loads and is connected, that its array controllers fetch their
 * entities' objects and the tables bound to them show them, that what is
 * done in the window makes, changes and deletes managed objects, and
 * that they are still there when the page is loaded again.  The browser
 * is a Chromium without a window, driven over its debugging port with
 * Node's own WebSocket; nothing is installed.
 *
 *   Examples/Notes/setup.sh
 *   (cd Examples/Notes && python3 -m http.server 8643) &
 *   CHROME=/path/to/chrome node Examples/Notes/check.js [page, http://127.0.0.1:8643/]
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

const pageURL = process.argv[2] || "http://127.0.0.1:8643/";
const debugPort = Number(process.env.CHECK_DEBUG_PORT || 9367);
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

async function openPage(url)
{
    const binary = findBrowser();

    if (!binary)
        throw new Error("no Chromium found: name one with CHROME");

    const profile = fs.mkdtempSync(path.join(os.tmpdir(), "notes-check-"));
    const browser = spawn(binary, ["--headless=new", "--remote-debugging-port=" + debugPort, "--user-data-dir=" + profile, "--window-size=1100,700", "--hide-scrollbars", "--no-first-run", "about:blank"], { stdio: "ignore" });
    let targets = null;

    for (let tries = 0; tries < 50 && !targets; tries++)
    {
        try
        {
            targets = await (await fetch("http://127.0.0.1:" + debugPort + "/json")).json();
        }
        catch (error)
        {
            await new Promise(resolve => setTimeout(resolve, 200));
        }
    }

    if (!targets)
    {
        browser.kill();
        throw new Error(binary + " did not open its debugging port " + debugPort);
    }

    const socket = new WebSocket(targets.find(target => target.type === "page").webSocketDebuggerUrl);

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
        fs.writeFileSync(path.join(shots, name), Buffer.from((await page.send("Page.captureScreenshot", { format: "png" })).data, "base64"));
    };

    page.close = async function()
    {
        try
        {
            socket.close();
        }
        catch (error)
        {
        }

        await new Promise(function(resolve)
        {
            browser.on("exit", resolve);
            browser.kill();
        });

        fs.rmSync(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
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

async function main()
{
    const page = await openPage(pageURL);
    const C = "objj_msgSend(CPApp, 'delegate')";   /* the application's controller */
    const F = `${C}.foldersController`;
    const N = `${C}.notesController`;
    const context = `objj_msgSend(${C}, 'managedObjectContext')`;

    /* What a controller has arranged, what is selected in it, and the window's views, where they are on the page. */
    const arranged = (controller, key) => page.evaluate(`objj_msgSend(objj_msgSend(${controller}, 'arrangedObjects'), 'valueForKey:', '${key}').join()`);
    const selected = (controller, key) => page.evaluate(`objj_msgSend(objj_msgSend(${controller}, 'selectedObjects'), 'valueForKey:', '${key}').join()`);
    const count = entity => page.evaluate(`objj_msgSend(${context}, 'countForFetchRequest:error:', objj_msgSend(CPFetchRequest, 'fetchRequestWithEntityName:', '${entity}'), null)`);
    const status = () => page.evaluate(`objj_msgSend(${C}.statusLabel, 'stringValue')`);
    const views = `(function all(view) { return [view].concat(...objj_msgSend(view, 'subviews').map(all)); })(objj_msgSend(${C}.theWindow, 'contentView'))`;
    const table = controller => `${views}.find(view => objj_msgSend(view, 'isKindOfClass:', CPTableView) && objj_msgSend(objj_msgSend(view, 'infoForBinding:', 'content'), 'objectForKey:', CPObservedObjectKey) === ${controller})`;
    const field = keyPath => `${views}.find(view => objj_msgSend(view, 'isKindOfClass:', CPTextField) && objj_msgSend(objj_msgSend(view, 'infoForBinding:', 'value'), 'objectForKey:', CPObservedKeyPathKey) === '${keyPath}')`;
    const button = (action, target) => `${views}.find(view => objj_msgSend(view, 'isKindOfClass:', CPButton) && objj_msgSend(view, 'action') && sel_getName(objj_msgSend(view, 'action')) === '${action}' && objj_msgSend(view, 'target') === ${target})`;
    const centreOf = view => page.evaluate(`(function() { var rect = (${view})._DOMElement.getBoundingClientRect(); return [rect.left + rect.width / 2, rect.top + rect.height / 2]; })()`);
    const press = async view => page.click(...await centreOf(view));
    const cell = (view, row, column) => page.evaluate(`(function() { var table = ${view}, rect = table._DOMElement.getBoundingClientRect(), frame = objj_msgSend(table, 'frameOfDataViewAtColumn:row:', ${column || 0}, ${row}); return [rect.left + frame.origin.x + Math.min(frame.size.width / 2, 12), rect.top + frame.origin.y + frame.size.height / 2]; })()`);
    const clickCell = async (view, row, column, clicks) => page.click(...await cell(view, row, column), clicks);
    const shown = view => page.evaluate(`(function() { var table = ${view}, rows = []; for (var row = 0; row < objj_msgSend(table, 'numberOfRows'); row++) rows.push(objj_msgSend(objj_msgSend(table, 'viewAtColumn:row:makeIfNecessary:', 0, row, true), 'stringValue')); return rows.join(); })()`);
    const selectAll = () => page.key("a", "KeyA", 65, { modifiers: process.platform === "darwin" ? 4 : 2, commands: ["selectAll"] });
    const enter = () => page.key("Enter", "Enter", 13, { text: "\r" });
    const fill = async (view, value) => { await press(view); await selectAll(); await page.type(value); };
    const settled = what => page.waitFor(`objj_msgSend(${C}.statusLabel, 'stringValue') === 'Saved in IndexedDB' && !objj_msgSend(${context}, 'hasChanges')`, what + " written to IndexedDB");
    const started = () => page.waitFor(`typeof CPApp !== 'undefined' && CPApp && ${C} && ${context} && objj_msgSend(objj_msgSend(${F}, 'arrangedObjects'), 'count') > 0 && objj_msgSend(objj_msgSend(${N}, 'arrangedObjects'), 'count') > 0`, "the first folder and its notes");

    const folders = table(F), notes = table(N), title = field("selection.title"), text = field("selection.text");

    try
    {
        await started();
        await page.sleep(300);

        /* the cib */
        check("the cib's outlets are connected", await page.evaluate(`['theWindow', 'foldersController', 'notesController', 'searchField', 'titleField', 'statusLabel'].filter(name => !${C}[name]).join()`) === "");
        check("its controllers are array controllers with the cib's entities", await page.evaluate(`[${F}, ${N}].map(controller => objj_msgSend(controller, 'className') + ' ' + objj_msgSend(controller, 'entityName') + ' ' + objj_msgSend(controller, 'automaticallyPreparesContent')).join()`) === "CPArrayController Folder true,CPArrayController Note true");
        check("their context is the one bound in the cib", await page.evaluate(`[${F}, ${N}].every(controller => objj_msgSend(controller, 'managedObjectContext') === ${context} && objj_msgSend(objj_msgSend(controller, 'infoForBinding:', 'managedObjectContext'), 'objectForKey:', CPObservedObjectKey) === ${C})`));
        check("each table is bound to its controller", await page.evaluate(`!!(${folders}) && !!(${notes}) && [[${folders}, ${F}], [${notes}, ${N}]].every(pair => objj_msgSend(objj_msgSend(pair[0], 'infoForBinding:', 'selectionIndexes'), 'objectForKey:', CPObservedObjectKey) === pair[1] && !objj_msgSend(pair[0], 'dataSource'))`));
        check("the columns are the cib's, bound to the entities' keys", await page.evaluate(`[${folders}, ${notes}].map(table => objj_msgSend(table, 'tableColumns').map(column => objj_msgSend(objj_msgSend(column, 'infoForBinding:', 'value'), 'objectForKey:', CPObservedKeyPathKey)).join()).join(' / ')`) === "arrangedObjects.name / arrangedObjects.title,arrangedObjects.modifiedDescription");
        check("the fields are bound to the selected note", await page.evaluate(`!!(${title}) && !!(${text}) && ${title} === ${C}.titleField`));
        const loose = await page.evaluate(`objj_msgSend(objj_msgSend(${C}.theWindow, 'contentView'), 'subviews').filter(view => objj_msgSend(view, 'isKindOfClass:', CPButton) || objj_msgSend(view, 'isKindOfClass:', CPSearchField)).filter(view => !objj_msgSend(view, 'action') || !objj_msgSend(view, 'target') || !objj_msgSend(objj_msgSend(view, 'target'), 'respondsToSelector:', objj_msgSend(view, 'action'))).map(view => objj_msgSend(view, 'className') + ' ' + (objj_msgSend(view, 'action') ? sel_getName(objj_msgSend(view, 'action')) : 'no action')).join()`);
        check("every control's action is one its target has", loose === "", loose);
        const menu = await page.evaluate(`(function() { var titles = [], wrong = []; (function walk(menu) { objj_msgSend(menu, 'itemArray').forEach(function(item) { if (objj_msgSend(item, 'isSeparatorItem')) return; titles.push(objj_msgSend(item, 'title')); if (objj_msgSend(item, 'hasSubmenu')) return walk(objj_msgSend(item, 'submenu')); var action = objj_msgSend(item, 'action'), target = objj_msgSend(item, 'target') || CPApp; if (!action || !objj_msgSend(target, 'respondsToSelector:', action)) wrong.push(objj_msgSend(item, 'title')); }); })(objj_msgSend(CPApp, 'mainMenu')); return titles.join() + ' / ' + wrong.join(); })()`);
        check("the menu is the cib's, and its items' actions are ones their targets have", menu === "Notes,About Notes,File,New Note,New Folder,Edit,Undo,Redo / ", menu);

        /* the model and the store */
        check("the model is the one the bundle's Info.plist names", await page.evaluate(`objj_msgSend(objj_msgSend(CPBundle, 'mainBundle'), 'objectForInfoDictionaryKey:', 'CPManagedObjectModels').join() + ' ' + objj_msgSend(objj_msgSend(objj_msgSend(objj_msgSend(objj_msgSend(${context}, 'persistentStoreCoordinator'), 'managedObjectModel'), 'entitiesByName'), 'allKeys'), 'sortedArrayUsingSelector:', sel_getUid('compare:')).join()`) === "Notes.momd Folder,Note");
        check("the store is IndexedDB's", await page.evaluate(`objj_msgSend(objj_msgSend(objj_msgSend(objj_msgSend(${context}, 'persistentStoreCoordinator'), 'persistentStores')[0], 'type'), 'description')`) === await page.evaluate("CDIndexedDBStoreType"));

        /* what the controllers fetched */
        check("the folders' controller fetched the first folder, and selected it", (await arranged(F, "name")) === "Inbox" && (await selected(F, "name")) === "Inbox", await arranged(F, "name"));
        check("the notes' controller fetched its notes", (await arranged(N, "title")) === "Welcome" && (await selected(N, "title")) === "Welcome", await arranged(N, "title"));
        check("the tables show them", (await shown(folders)) === "Inbox" && (await shown(notes)) === "Welcome", (await shown(folders)) + " / " + (await shown(notes)));
        check("the fields show the selected note", await page.evaluate(`objj_msgSend(${title}, 'stringValue') + '|' + objj_msgSend(${text}, 'stringValue').substring(0, 11)`) === "Welcome|These notes");
        check("the page draws them", await page.evaluate(`['Inbox', 'Welcome', 'Folders', 'Changed'].every(word => document.body.innerText.indexOf(word) >= 0)`));
        await page.screenshot("notes-1-first.png");

        /* a folder: the controller's add: makes a managed object */
        await press(button("add:", F));
        await page.waitFor(`objj_msgSend(objj_msgSend(${F}, 'arrangedObjects'), 'count') === 2`, "the new folder");
        check("+ makes a folder in the context, with the model's default name, selected", (await count("Folder")) === 2 && (await selected(F, "name")) === "New folder" && await page.evaluate(`objj_msgSend(objj_msgSend(${F}, 'selectedObjects')[0], 'className')`) === "NTFolder", await selected(F, "name"));
        await page.waitFor(`objj_msgSend(objj_msgSend(${N}, 'arrangedObjects'), 'count') === 0`, "the new folder's notes: none");
        check("its notes are shown: none, and the fields are disabled", (await shown(notes)) === "" && await page.evaluate(`!objj_msgSend(${title}, 'isEnabled') && !objj_msgSend(${text}, 'isEnabled') && !objj_msgSend(${button("remove:", N)}, 'isEnabled')`));
        await settled("the new folder");

        /* renamed in the table: the column's binding sets the name, the controller arranges again */
        await clickCell(folders, 1, 0, 2);
        await page.sleep(300);
        await selectAll();
        await page.type("Errands");
        await enter();
        await page.waitFor(`objj_msgSend(objj_msgSend(${F}, 'arrangedObjects'), 'valueForKey:', 'name').join() === 'Errands,Inbox'`, "the folder renamed and the folders in order");
        check("a folder renamed in the table is arranged by its new name, still selected", (await shown(folders)) === "Errands,Inbox" && (await selected(F, "name")) === "Errands", (await shown(folders)) + " / " + (await selected(F, "name")));
        await settled("the name");

        /* notes: made by their folder, taken in by the controller */
        await press(button("addNote:", C));
        await page.waitFor(`objj_msgSend(objj_msgSend(${N}, 'arrangedObjects'), 'count') === 1`, "the new note");
        check("+ makes a note of the selected folder, selected", (await selected(N, "title")) === "New note" && await page.evaluate(`objj_msgSend(objj_msgSend(objj_msgSend(${N}, 'selectedObjects')[0], 'folder'), 'name')`) === "Errands");
        await fill(title, "Bread");
        await enter();
        await fill(text, "Rye, two loaves");
        await press(title);
        await page.waitFor(`objj_msgSend(objj_msgSend(${N}, 'selectedObjects')[0], 'text') === 'Rye, two loaves'`, "the note's text");
        check("the fields' bindings set the note's title and text", (await arranged(N, "title")) === "Bread" && (await shown(notes)) === "Bread", await arranged(N, "title"));
        check("and the note says when it was changed", /^\d{4}-\d\d-\d\d \d\d:\d\d$/.test(await page.evaluate(`objj_msgSend(objj_msgSend(${notes}, 'viewAtColumn:row:makeIfNecessary:', 1, 0, true), 'stringValue')`)));

        await press(button("addNote:", C));
        await page.waitFor(`objj_msgSend(objj_msgSend(${N}, 'arrangedObjects'), 'count') === 2`, "a second note");
        await fill(title, "Stamps");
        await enter();
        await page.waitFor(`objj_msgSend(objj_msgSend(${N}, 'arrangedObjects'), 'valueForKey:', 'title').join() === 'Stamps,Bread'`, "the notes, the one changed last first");
        check("the notes are arranged by when they were changed", (await shown(notes)) === "Stamps,Bread", await shown(notes));
        await settled("the notes");
        await page.screenshot("notes-2-notes.png");

        /* another folder's notes: the fetch predicate */
        await clickCell(folders, 1);
        await page.waitFor(`objj_msgSend(objj_msgSend(${N}, 'arrangedObjects'), 'valueForKey:', 'title').join() === 'Welcome'`, "the notes of Inbox");
        check("selecting a folder fetches its notes", (await shown(notes)) === "Welcome" && /^folder == /.test(await page.evaluate(`objj_msgSend(objj_msgSend(${N}, 'fetchPredicate'), 'predicateFormat')`)), await page.evaluate(`objj_msgSend(objj_msgSend(${N}, 'fetchPredicate'), 'predicateFormat')`));
        await clickCell(folders, 0);
        await page.waitFor(`objj_msgSend(objj_msgSend(${N}, 'arrangedObjects'), 'count') === 2`, "the notes of Errands");

        /* the search */
        await press(`${C}.searchField`);
        await page.type("rye");
        await page.waitFor(`objj_msgSend(objj_msgSend(${N}, 'arrangedObjects'), 'valueForKey:', 'title').join() === 'Bread'`, "the notes matching rye");
        check("the search fetches the notes with the words", (await shown(notes)) === "Bread", await shown(notes));
        await press(`${C}.searchField`);
        await selectAll();
        await page.key("Backspace", "Backspace", 8);
        await page.waitFor(`objj_msgSend(objj_msgSend(${N}, 'arrangedObjects'), 'count') === 2`, "the search cleared");

        /* remove: deletes; undo brings back, and the controller follows the context */
        await clickCell(notes, 1);
        await page.waitFor(`objj_msgSend(objj_msgSend(${N}, 'selectedObjects'), 'valueForKey:', 'title').join() === 'Bread'`, "Bread selected");
        await page.screenshot("notes-3-selected.png");
        await press(button("remove:", N));
        await page.waitFor(`objj_msgSend(objj_msgSend(${N}, 'arrangedObjects'), 'count') === 1`, "the note removed");
        await settled("the removal");
        check("− deletes the selected note", (await count("Note")) === 2 && (await shown(notes)) === "Stamps", (await count("Note")) + " notes: " + (await shown(notes)));
        await press(button("undo:", C));
        await page.waitFor(`objj_msgSend(objj_msgSend(${N}, 'arrangedObjects'), 'count') === 2`, "the note back");
        check("Undo brings it back, and the controller takes it in", (await count("Note")) === 3 && (await shown(notes)).split(",").sort().join() === "Bread,Stamps", await shown(notes));
        await settled("the undo");

        /* loaded again */
        await page.navigate(pageURL);
        await page.sleep(500);
        await started();
        await page.sleep(300);
        check("loaded again, the folders are fetched from IndexedDB", (await arranged(F, "name")) === "Errands,Inbox" && (await shown(folders)) === "Errands,Inbox", await arranged(F, "name"));
        await page.waitFor(`objj_msgSend(objj_msgSend(${N}, 'arrangedObjects'), 'count') === 2`, "the notes of Errands, read again");
        check("and the first folder's notes, with their text", (await arranged(N, "title")).split(",").sort().join() === "Bread,Stamps" && await page.evaluate(`objj_msgSend(objj_msgSend(${N}, 'arrangedObjects'), 'valueForKey:', 'text').indexOf('Rye, two loaves') >= 0`), await arranged(N, "title"));
        await page.screenshot("notes-4-again.png");

        /* a folder goes with its notes */
        await press(button("remove:", F));
        await page.waitFor(`objj_msgSend(objj_msgSend(${F}, 'arrangedObjects'), 'count') === 1`, "the folder removed");
        await page.waitFor(`objj_msgSend(objj_msgSend(${N}, 'arrangedObjects'), 'valueForKey:', 'title').join() === 'Welcome'`, "the notes of the folder left");
        await settled("the folder's removal");
        check("− deletes the selected folder and its notes", (await count("Folder")) === 1 && (await count("Note")) === 1 && (await selected(F, "name")) === "Inbox", (await count("Folder")) + " folders, " + (await count("Note")) + " notes");
    }
    catch (error)
    {
        failures++;
        console.log("FAIL  " + error.message + "  (status: " + await status().catch(() => "?") + ")");
        await page.screenshot("notes-failed.png").catch(() => {});
    }

    /* Classes/Info.plist is asked for by Objective-J's loader, which looks
       for a bundle where a file is; a browser asks for a favicon. */
    const expected = line => /Classes\/Info\.plist/.test(line) || /favicon\.ico/.test(line);

    check("nothing was thrown", page.exceptions.length === 0, page.exceptions.join(" | "));
    check("the console has no errors of the sample's", page.console.filter(line => !expected(line)).length === 0, page.console.filter(line => !expected(line)).join(" | "));
    await page.close();

    console.log(failures ? failures + " failed" : "all passed");
    process.exit(failures ? 1 : 0);
}

main().catch(function(error)
{
    console.error("check: " + error.message);
    process.exit(1);
});
