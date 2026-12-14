#!/usr/bin/env node
/*
 * check.js
 * Staffbook, a sample of FreeCoreData for Cappuccino
 *
 * The sample in a browser, used as a person would use it, one feature of
 * the README's table after another: that the cibs load and are connected,
 * that the roster's array controller fetches its entity's objects and the
 * table bound to it shows, sorts and filters them, that the editor is a
 * child context whose employee and reviews are saved together or not at
 * all, that the three batch requests change the store and the merge
 * tells the view context, that the chart is drawn from an asynchronous
 * fetch, and that everything is still there when the page is loaded
 * again.  The browser is a Chromium without a window, driven over its
 * debugging port with Node's own WebSocket; nothing is installed.
 *
 *   Examples/Staffbook/setup.sh
 *   (cd Examples/Staffbook && python3 -m http.server 8645) &
 *   CHROME=/path/to/chrome node Examples/Staffbook/check.js [page, http://127.0.0.1:8645/]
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

const pageURL = process.argv[2] || "http://127.0.0.1:8645/";
const debugPort = Number(process.env.CHECK_DEBUG_PORT || 9369);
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

    const profile = fs.mkdtempSync(path.join(os.tmpdir(), "staffbook-check-"));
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

    console.log((ok ? "ok    " : "FAIL  ") + what + (!ok && detail !== undefined && detail !== "" ? "  (" + detail + ")" : ""));
}

async function main()
{
    const page = await openPage(pageURL);
    const A = "objj_msgSend(CPApp, 'delegate')";                           /* the application's delegate */
    const W = `objj_msgSend(${A}, 'employeeWindowController')`;            /* the roster's controller */
    const E = `${W}._editor`;                                              /* the editor's, while it is open */
    const R = `${W}.employees`;                                            /* the roster's array controller */
    const V = `${E}.reviewsController`;                                    /* the editor's reviews */
    const context = `objj_msgSend(${W}, 'viewContext')`;
    const child = `${E}._childContext`;

    const send = (receiver, ...message) => `objj_msgSend(${receiver}, ${message.join(", ")})`;
    const text = expression => page.evaluate(`String(${expression})`);
    const arranged = (controller, key) => page.evaluate(`objj_msgSend(objj_msgSend(${controller}, 'arrangedObjects'), 'valueForKey:', '${key}').join()`);
    const selected = (controller, key) => page.evaluate(`objj_msgSend(objj_msgSend(${controller}, 'selectedObjects'), 'valueForKey:', '${key}').join()`);
    const count = (entity, inContext) => page.evaluate(`objj_msgSend(${inContext || context}, 'countForFetchRequest:error:', objj_msgSend(CPFetchRequest, 'fetchRequestWithEntityName:', '${entity}'), null)`);
    const status = () => page.evaluate(`objj_msgSend(${W}.statusField, 'stringValue')`);
    const said = () => page.evaluate(`window.__said.splice(0).join(' | ')`);       /* what the status line said since it was last asked */
    const allViews = window => `(function all(view) { return [view].concat(...objj_msgSend(view, 'subviews').map(all)); })(objj_msgSend(${window}, 'contentView'))`;
    const button = (window, title) => `${allViews(window)}.find(view => objj_msgSend(view, 'isKindOfClass:', CPButton) && objj_msgSend(view, 'title') === '${title}')`;
    const rosterWindow = `objj_msgSend(${W}, 'window')`, editorWindow = `objj_msgSend(${E}, 'window')`, modalWindow = `objj_msgSend(CPApp, 'modalWindow')`;
    const centreOf = view => page.evaluate(`(function() { var rect = (${view})._DOMElement.getBoundingClientRect(); return [rect.left + rect.width / 2, rect.top + rect.height / 2]; })()`);
    const press = async view => page.click(...await centreOf(view));
    const pressAt = async (view, fromLeft, fromRight) => page.click(...await page.evaluate(`(function() { var rect = (${view})._DOMElement.getBoundingClientRect(); return [${fromRight === undefined ? `rect.left + ${fromLeft}` : `rect.right - ${fromRight}`}, rect.top + rect.height / 2]; })()`));
    const cell = (view, row, column) => page.evaluate(`(function() { var table = ${view}, rect = table._DOMElement.getBoundingClientRect(), frame = objj_msgSend(table, 'frameOfDataViewAtColumn:row:', ${column || 0}, ${row}); return [rect.left + frame.origin.x + Math.min(frame.size.width / 2, 12), rect.top + frame.origin.y + frame.size.height / 2]; })()`);
    const clickCell = async (view, row, column, clicks) => page.click(...await cell(view, row, column), clicks);
    const shown = (view, column) => page.evaluate(`(function() { var table = ${view}, rows = []; for (var row = 0; row < objj_msgSend(table, 'numberOfRows'); row++) rows.push(objj_msgSend(objj_msgSend(table, 'viewAtColumn:row:makeIfNecessary:', ${column || 0}, row, true), 'stringValue')); return rows.join('; '); })()`);
    const header = async (view, column) => page.click(...await page.evaluate(`(function() { var table = ${view}, head = objj_msgSend(table, 'headerView'), rect = head._DOMElement.getBoundingClientRect(), frame = objj_msgSend(head, 'headerRectOfColumn:', ${column}); return [rect.left + frame.origin.x + frame.size.width / 2, rect.top + frame.size.height / 2]; })()`));
    /* Something the page shows by its words, where no view is at hand: a menu's item. */
    const words = async function(label)
    {
        const [x, y] = await page.evaluate(`(function() { var found = Array.from(document.querySelectorAll('*')).filter(element => element.children.length === 0 && element.textContent.trim() === ${JSON.stringify(label)} && element.getBoundingClientRect().width > 0).pop(), rect = found.getBoundingClientRect(); return [rect.left + rect.width / 2, rect.top + rect.height / 2]; })()`);

        /* a menu follows the mouse to its item before it takes a click there */
        await page.send("Input.dispatchMouseEvent", { type: "mouseMoved", x: x - 5, y: y - 3 });
        await page.sleep(150);
        await page.click(x, y);
    };
    const selectAll = () => page.key("a", "KeyA", 65, { modifiers: process.platform === "darwin" ? 4 : 2, commands: ["selectAll"] });
    const enter = () => page.key("Enter", "Enter", 13, { text: "\r" });
    const fill = async (view, value) => { await press(view); await selectAll(); await page.type(value); };
    const writes = () => page.evaluate("window.__writes");
    const written = (since, what) => page.waitFor(`window.__writes > ${since}`, what + " written to IndexedDB");
    const counted = (number, what) => page.waitFor(`objj_msgSend(objj_msgSend(${R}, 'arrangedObjects'), 'count') === ${number}`, what);
    const charted = (number, what) => page.waitFor(`objj_msgSend(${W}.statusField, 'stringValue') === '${number} employees. Average salary by department:'`, what);
    const bars = () => page.evaluate(`objj_msgSend(${W}.chartView, 'bars').map(bar => objj_msgSend(bar, 'objectForKey:', 'label') + ' ' + Math.round(objj_msgSend(bar, 'objectForKey:', 'value')) + ' (' + objj_msgSend(bar, 'objectForKey:', 'detail') + ')').join(', ')`);
    const editorOpen = what => page.waitFor(`!!(${E}) && objj_msgSend(CPApp, 'modalWindow') === ${editorWindow}`, what);
    const editorClosed = what => page.waitFor(`!(${E}) && !objj_msgSend(CPApp, 'modalWindow')`, what);

    /* The roster is up, with its controller's first fetch and the chart's answered; and the check listens: to what the
       status line is told (the chart's answer follows a batch request's line at once) and to the store's writes. */
    const started = async function()
    {
        await page.waitFor(`typeof CPApp !== 'undefined' && CPApp && ${A} && ${W} && ${W}.statusField && /employees\\. Average/.test(objj_msgSend(${W}.statusField, 'stringValue')) && objj_msgSend(${R}, 'content') !== null`, "the roster");
        await page.evaluate(`(function() {
            var field = ${W}.statusField, setter = sel_getUid('setStringValue:'), original = class_getMethodImplementation(field.isa, setter), listening = objj_allocateClassPair(field.isa, 'SBCheckStatusField');
            window.__said = [];
            objj_registerClassPair(listening);
            class_addMethod(listening, setter, function(self, _cmd, value) { window.__said.push(value); return original(self, _cmd, value); }, []);
            field.isa = listening;

            var listener = objj_allocateClassPair(CPObject, 'SBCheckListener'), center = objj_msgSend(CPNotificationCenter, 'defaultCenter');
            window.__writes = 0;
            window.__failedWrites = 0;
            objj_registerClassPair(listener);
            class_addMethod(listener, sel_getUid('wrote:'), function(self, _cmd, notification) { window.__writes++; }, []);
            class_addMethod(listener, sel_getUid('failed:'), function(self, _cmd, notification) { window.__failedWrites++; }, []);
            window.__listener = objj_msgSend(objj_msgSend(listener, 'alloc'), 'init');
            objj_msgSend(center, 'addObserver:selector:name:object:', window.__listener, sel_getUid('wrote:'), CDIndexedDBStoreDidWriteNotification, null);
            objj_msgSend(center, 'addObserver:selector:name:object:', window.__listener, sel_getUid('failed:'), CDIndexedDBStoreDidFailToWriteNotification, null);
        })()`);
    };

    const roster = `${W}.tableView`, reviews = `${E}.reviewsTable`;
    let before;

    try
    {
        await started();
        await page.sleep(300);

        /* --- the cibs ------------------------------------------------- */
        check("the roster's cib is loaded and its outlets are connected", await page.evaluate(`['employees', 'tableView', 'searchField', 'departmentPopUp', 'addButton', 'editButton', 'deleteButton', 'chartView', 'statusField'].filter(name => !${W}[name]).join()`) === "" && await page.evaluate(`objj_msgSend(${rosterWindow}, 'isVisible') && objj_msgSend(${rosterWindow}, 'title')`) === "Staffbook");
        check("its controller is an array controller with the cib's entity, its context bound to the window controller's", await page.evaluate(`objj_msgSend(${R}, 'className') + ' ' + objj_msgSend(${R}, 'entityName') + ' ' + objj_msgSend(${R}, 'automaticallyPreparesContent') + ' ' + (objj_msgSend(${R}, 'managedObjectContext') === ${context}) + ' ' + (objj_msgSend(objj_msgSend(${R}, 'infoForBinding:', 'managedObjectContext'), 'objectForKey:', CPObservedObjectKey) === ${W})`) === "CPArrayController Employee true true true");
        check("the table's content, selection and sort descriptors are the controller's, and it has no data source", await page.evaluate(`['content', 'selectionIndexes', 'sortDescriptors'].every(binding => objj_msgSend(objj_msgSend(${roster}, 'infoForBinding:', binding), 'objectForKey:', CPObservedObjectKey) === ${R}) && !objj_msgSend(${roster}, 'dataSource')`));
        check("the columns are the cib's, bound to the entity's keys", await page.evaluate(`objj_msgSend(${roster}, 'tableColumns').map(column => objj_msgSend(objj_msgSend(column, 'infoForBinding:', 'value'), 'objectForKey:', CPObservedKeyPathKey).replace('arrangedObjects.', '')).join()`) === "name,department,salary,hireDate,reviewCount");
        const loose = await page.evaluate(`objj_msgSend(objj_msgSend(${rosterWindow}, 'contentView'), 'subviews').filter(view => objj_msgSend(view, 'isKindOfClass:', CPButton) && !objj_msgSend(view, 'isKindOfClass:', CPPopUpButton) || objj_msgSend(view, 'isKindOfClass:', CPSearchField)).filter(view => !objj_msgSend(view, 'action') || objj_msgSend(view, 'target') !== ${W} || !objj_msgSend(${W}, 'respondsToSelector:', objj_msgSend(view, 'action'))).map(view => objj_msgSend(view, 'className') + ' ' + (objj_msgSend(view, 'action') ? sel_getName(objj_msgSend(view, 'action')) : 'no action')).join()`);
        check("every control's action is one the window controller has", loose === "", loose);
        check("Edit and Delete are bound to the controller's canRemove: disabled, nobody being selected", await page.evaluate(`[${W}.editButton, ${W}.deleteButton].every(view => objj_msgSend(objj_msgSend(view, 'infoForBinding:', 'enabled'), 'objectForKey:', CPObservedKeyPathKey) === 'canRemove' && !objj_msgSend(view, 'isEnabled')) && objj_msgSend(${W}.addButton, 'isEnabled')`));
        check("the departments' popup has the model's departments", await page.evaluate(`objj_msgSend(${W}.departmentPopUp, 'itemTitles').join()`) === "Engineering,Design,Sales,Support,Operations");
        const menu = await page.evaluate(`(function() { var titles = []; (function walk(menu) { objj_msgSend(menu, 'itemArray').forEach(function(item) { if (objj_msgSend(item, 'isSeparatorItem')) return; titles.push(objj_msgSend(item, 'title')); if (objj_msgSend(item, 'hasSubmenu')) walk(objj_msgSend(item, 'submenu')); }); })(objj_msgSend(CPApp, 'mainMenu')); return titles.join(); })()`);
        check("the menu is the cib's", menu === "Staffbook,About Staffbook,Edit,Undo,Redo,Cut,Copy,Paste,Select All,Employees,Add Employee,Edit Employee,Delete Employee,Insert Sample Data,Delete Shown,Refresh Chart,Window,Minimize,Close", menu);
        const reached = await page.evaluate(`(function() { var wrong = []; objj_msgSend(objj_msgSend(objj_msgSend(objj_msgSend(CPApp, 'mainMenu'), 'itemWithTitle:', 'Employees'), 'submenu'), 'itemArray').forEach(function(item) { if (!objj_msgSend(item, 'isSeparatorItem') && objj_msgSend(CPApp, 'targetForAction:to:from:', objj_msgSend(item, 'action'), objj_msgSend(item, 'target'), item) !== ${W}) wrong.push(objj_msgSend(item, 'title')); }); return wrong.join(); })()`);
        check("the Employees menu's actions reach the window controller", reached === "", reached);

        /* --- CPPersistentContainer ------------------------------------- */
        check("the container found the model the bundle's Info.plist names", await page.evaluate(`objj_msgSend(objj_msgSend(CPBundle, 'mainBundle'), 'objectForInfoDictionaryKey:', 'CPManagedObjectModels').join() + ' ' + objj_msgSend(objj_msgSend(objj_msgSend(objj_msgSend(objj_msgSend(${A}, 'container'), 'managedObjectModel'), 'entitiesByName'), 'allKeys'), 'sortedArrayUsingSelector:', sel_getUid('compare:')).join()`) === "Staffbook.momd Employee,Review");
        check("its store is IndexedDB's, and the roster's context its viewContext", await page.evaluate(`objj_msgSend(objj_msgSend(objj_msgSend(objj_msgSend(objj_msgSend(${A}, 'container'), 'persistentStoreCoordinator'), 'persistentStores')[0], 'type'), 'description')`) === await page.evaluate("CDIndexedDBStoreType") && await page.evaluate(`${context} === objj_msgSend(objj_msgSend(${A}, 'container'), 'viewContext')`));
        check("the store is empty: nobody listed, and the chart says so", (await count("Employee")) === 0 && (await status()) === "0 employees. Average salary by department:" && (await bars()) === "");

        /* --- CPBatchInsertRequest, and the merge ----------------------- */
        before = await writes();
        await press(button(rosterWindow, "Insert Sample Data"));
        await counted(10, "the sample employees");
        await charted(10, "the chart of ten");
        let lines = await said();
        check("Insert Sample Data: a batch insert added ten rows to the store", /^Batch insert added 10 employees\./.test(lines) && (await count("Employee")) === 10, lines);
        check("the merge told the viewContext, which has nothing to save", await page.evaluate(`!objj_msgSend(${context}, 'hasChanges') && objj_msgSend(objj_msgSend(${context}, 'registeredObjects'), 'count') === 10`));
        check("the controller lists them by name, of the generated class", (await arranged(R, "name")) === "Ada Lovelace,Adele Goldberg,Barbara Liskov,Dennis Ritchie,Donald Knuth,Edsger Dijkstra,Frances Allen,Grace Hopper,Ken Thompson,Radia Perlman" && await page.evaluate(`objj_msgSend(objj_msgSend(${R}, 'arrangedObjects')[0], 'className')`) === "SBEmployee", await arranged(R, "name"));
        check("the table shows them, the salary and the date as the cib's formatters write them", (await shown(roster, 0)).startsWith("Ada Lovelace; Adele Goldberg; ") && (await shown(roster, 1)).startsWith("Engineering; Sales; ") && (await shown(roster, 2)).startsWith("52,000; 54,050; ") && /^\d{4}-\d\d-\d\d; /.test(await shown(roster, 3)) && (await shown(roster, 4)).startsWith("0; 0; "), (await shown(roster, 2)) + " / " + (await shown(roster, 3)) + " / " + (await shown(roster, 4)));
        await written(before, "the batch insert");

        /* --- CPAsynchronousFetchRequest: the chart --------------------- */
        check("the chart has the asynchronous fetch's rows summed up, a bar a department", (await bars()) === "Engineering 69875 (2), Design 77025 (2), Sales 60175 (2), Support 67325 (2), Operations 74475 (2)", await bars());
        check("and draws them", await page.evaluate(`(function() { var canvas = ${W}.chartView._DOMElement.querySelector('canvas'), scale = canvas.width / canvas.getBoundingClientRect().width, pixel = canvas.getContext('2d').getImageData(150 * scale, 20 * scale, 1, 1).data; return pixel[2] > 200 && pixel[0] < 100; })()`));
        await page.evaluate(`objj_msgSend(${rosterWindow}, 'makeKeyAndOrderFront:', null)`);
        await words("Employees");
        await page.sleep(200);
        await words("Refresh Chart");
        await page.waitFor("window.__said.length > 0", "the chart fetched again");
        check("Refresh Chart, from the menu, fetches again", (await said()) === "10 employees. Average salary by department:");

        /* --- list, filtering, sorting ---------------------------------- */
        await header(roster, 2);
        await page.waitFor(`objj_msgSend(objj_msgSend(${R}, 'sortDescriptors')[0], 'key') === 'salary'`, "the roster sorted by salary");
        check("a click on the Salary header sorts through the controller's sort descriptors", (await arranged(R, "salary")) === "52000,54050,59150,61200,66300,68350,73450,80600,87750,94900" && (await shown(roster, 0)).startsWith("Ada Lovelace; Adele Goldberg; Grace Hopper; "), await arranged(R, "salary"));
        await header(roster, 2);
        await page.waitFor(`objj_msgSend(objj_msgSend(${R}, 'sortDescriptors')[0], 'ascending') === false`, "the roster sorted by salary, the highest first");
        check("another turns the order round", (await shown(roster, 0)).startsWith("Ken Thompson; Radia Perlman; "), await shown(roster, 0));
        await header(roster, 0);
        await page.waitFor(`objj_msgSend(objj_msgSend(${R}, 'sortDescriptors')[0], 'key') === 'name'`, "the roster sorted by name");

        await press(`${W}.searchField`);
        await page.type("sal");
        await counted(2, "the employees matching sal");
        check("the search field filters by department: the controller's filter predicate is SBEmployee's", (await shown(roster, 0)) === "Adele Goldberg; Edsger Dijkstra" && /^name CONTAINS\[cd\] "sal" OR department CONTAINS\[cd\] "sal"$/.test(await page.evaluate(`objj_msgSend(objj_msgSend(${R}, 'filterPredicate'), 'predicateFormat')`)), await page.evaluate(`objj_msgSend(objj_msgSend(${R}, 'filterPredicate'), 'predicateFormat')`));
        await press(`${W}.searchField`);
        await selectAll();
        await page.type("HOPP");
        await counted(1, "the employees matching HOPP");
        check("and by name, whatever the case", (await shown(roster, 0)) === "Grace Hopper");
        await press(`${W}.searchField`);
        await selectAll();
        await page.type("sales");
        await counted(2, "the employees of Sales");

        /* --- CPBatchUpdateRequest -------------------------------------- */
        await press(`${W}.departmentPopUp`);
        await page.sleep(300);
        await words("Design");
        await page.waitFor(`objj_msgSend(${W}.departmentPopUp, 'titleOfSelectedItem') === 'Design'`, "Design chosen in the popup");
        before = await writes();
        await said();
        await press(button(rosterWindow, "Move Shown"));
        await page.waitFor(`/Batch update/.test(window.__said.join())`, "the batch update");
        await charted(10, "the chart after the move");
        lines = await said();
        check("Move Shown: a batch update with the table's filter predicate moved the two shown", /^Batch update moved 2 employees to Design\./.test(lines), lines);
        check("the merge refreshed the loaded objects: nobody is of Sales now, and the filter shows nobody", (await arranged(R, "name")) === "" && await page.evaluate(`objj_msgSend(objj_msgSend(${R}, 'content'), 'valueForKey:', 'department').filter(department => department === 'Design').length`) === 4 && await page.evaluate(`!objj_msgSend(${context}, 'hasChanges')`));
        check("and the chart has it", (await bars()) === "Engineering 69875 (2), Design 68600 (4), Support 67325 (2), Operations 74475 (2)", await bars());
        await written(before, "the batch update");
        await press(`${W}.searchField`);
        await selectAll();
        await page.key("Backspace", "Backspace", 8);
        await counted(10, "the filter cleared");
        check("with the filter cleared the table shows the moved in their department", (await shown(roster, 1)).split("; ").filter(department => department === "Design").length === 4, await shown(roster, 1));
        await page.screenshot("staffbook-1-roster.png");

        /* --- parent/child contexts: the editor, cancelled --------------- */
        await press(`${W}.addButton`);
        await editorOpen("the editor");
        await page.sleep(300);
        check("Add opens the editor's cib, modal, its outlets connected", await page.evaluate(`['employeeController', 'reviewsController', 'nameField', 'departmentBox', 'salaryField', 'hireDatePicker', 'reviewDatePicker', 'reviewsTable', 'addReviewButton', 'removeReviewButton', 'saveButton', 'cancelButton'].filter(name => !${E}[name]).join()`) === "" && await page.evaluate(`objj_msgSend(${editorWindow}, 'title')`) === "New Employee");
        check("its context is a child of the viewContext, with a new employee in it and none in the parent", await page.evaluate(`objj_msgSend(${child}, 'parentContext') === ${context} && objj_msgSend(objj_msgSend(${child}, 'insertedObjects'), 'count') === 1 && objj_msgSend(${E}.employeeController, 'content') === ${E}._employee && objj_msgSend(${E}._employee, 'managedObjectContext') === ${child} && !objj_msgSend(${context}, 'hasChanges')`));
        check("the reviews' controller has the cib's entity and the child for its context", await page.evaluate(`objj_msgSend(${V}, 'entityName') + ' ' + (objj_msgSend(${V}, 'managedObjectContext') === ${child}) + ' ' + (objj_msgSend(objj_msgSend(${V}, 'infoForBinding:', 'managedObjectContext'), 'objectForKey:', CPObservedObjectKey) === ${E})`) === "Review true true");
        check("the fields are bound to the employee, the review's date and Remove to the reviews' selection", await page.evaluate(`[[${E}.nameField, 'value'], [${E}.departmentBox, 'value'], [${E}.salaryField, 'value'], [${E}.hireDatePicker, 'value'], [${E}.reviewDatePicker, 'value'], [${E}.reviewDatePicker, 'enabled'], [${E}.removeReviewButton, 'enabled']].map(pair => objj_msgSend(objj_msgSend(pair[0], 'infoForBinding:', pair[1]), 'objectForKey:', CPObservedKeyPathKey)).join()`) === "selection.name,selection.department,selection.salary,selection.hireDate,selection.date,canRemove,canRemove" && await page.evaluate(`!objj_msgSend(${E}.removeReviewButton, 'isEnabled') && !objj_msgSend(${E}.reviewDatePicker, 'isEnabled')`));
        check("they show the model's defaults, and the departments are offered", await page.evaluate(`objj_msgSend(${E}.nameField, 'stringValue') + '|' + objj_msgSend(${E}.departmentBox, 'stringValue') + '|' + objj_msgSend(${E}.salaryField, 'stringValue') + '|' + objj_msgSend(${E}.departmentBox, 'objectValues').join()`) === "|Engineering|0|Engineering,Design,Sales,Support,Operations");

        await fill(`${E}.nameField`, "Nobody Atall");
        await press(`${E}.addReviewButton`);
        await page.waitFor(`objj_msgSend(objj_msgSend(${V}, 'arrangedObjects'), 'count') === 1`, "a review");
        check("typing and Add Review change the child only", await page.evaluate(`objj_msgSend(${E}._employee, 'name') === 'Nobody Atall' && objj_msgSend(objj_msgSend(${child}, 'insertedObjects'), 'count') === 2 && !objj_msgSend(${context}, 'hasChanges')`) && (await count("Employee")) === 10 && (await count("Review")) === 0);
        before = await writes();
        await press(`${E}.cancelButton`);
        await editorClosed("the editor cancelled");
        check("Cancel: the viewContext never learns of it", await page.evaluate(`!objj_msgSend(${context}, 'hasChanges') && objj_msgSend(objj_msgSend(${context}, 'registeredObjects'), 'count') === 10`) && (await count("Employee")) === 10 && (await count("Review")) === 0 && (await writes()) === before && (await arranged(R, "name")).indexOf("Nobody") < 0);

        /* --- the application transaction: an employee and reviews, saved together --- */
        await press(`${W}.addButton`);
        await editorOpen("the editor again");
        await page.sleep(300);
        await press(`${E}.saveButton`);
        await page.waitFor(`objj_msgSend(CPApp, 'modalWindow') !== ${editorWindow} && !!objj_msgSend(CPApp, 'modalWindow')`, "the alert");
        check("Save without a name is refused: an employee needs a name", await page.evaluate(`${allViews(modalWindow)}.some(view => objj_msgSend(view, 'isKindOfClass:', CPTextField) && objj_msgSend(view, 'stringValue') === 'An employee needs a name.')`) && !!(await page.evaluate(`!!(${E})`)));
        await press(button(modalWindow, "OK"));
        await editorOpen("the editor after the alert");

        await fill(`${E}.nameField`, "Margaret Hamilton");
        await pressAt(`${E}.departmentBox`, undefined, 12);
        await page.sleep(300);
        await words("Operations");
        await page.waitFor(`objj_msgSend(${E}._employee, 'department') === 'Operations'`, "the department chosen in the combo box");
        await fill(`${E}.salaryField`, "99000");
        await press(`${E}.nameField`);
        await page.waitFor(`objj_msgSend(${E}._employee, 'salary') === 99000`, "the salary typed");
        check("the fields' bindings set the child's employee: a name, a department of the combo box, a salary that is a number", await page.evaluate(`objj_msgSend(${E}._employee, 'name') + '|' + objj_msgSend(${E}._employee, 'department') + '|' + typeof objj_msgSend(${E}._employee, 'salary')`) === "Margaret Hamilton|Operations|number");

        await press(`${E}.addReviewButton`);
        await page.waitFor(`objj_msgSend(objj_msgSend(${V}, 'arrangedObjects'), 'count') === 1`, "the first review");
        check("Add Review: the employee makes a review, dated today and rated 3, and the controller takes it in, selected", (await shown(reviews, 1)) === "3" && /^\d{4}-\d\d-\d\d$/.test(await shown(reviews, 0)) && await page.evaluate(`objj_msgSend(objj_msgSend(${V}, 'selectedObjects')[0], 'employee') === ${E}._employee && objj_msgSend(objj_msgSend(${E}._employee, 'reviews'), 'count') === 1 && objj_msgSend(${E}.removeReviewButton, 'isEnabled') && objj_msgSend(${E}.reviewDatePicker, 'isEnabled')`));
        await page.sleep(300);
        await clickCell(reviews, 0, 2, 2);
        await page.waitFor(`objj_msgSend(${reviews}, 'editedColumn') === 2`, "the summary's cell being edited");
        await page.type("Flew to the moon");
        await enter();
        await page.waitFor(`objj_msgSend(objj_msgSend(${V}, 'arrangedObjects')[0], 'summary') === 'Flew to the moon'`, "the summary typed in the table");
        await page.sleep(300);
        await clickCell(reviews, 0, 1, 2);
        await page.waitFor(`objj_msgSend(${reviews}, 'editedColumn') === 1`, "the rating's cell being edited");
        await selectAll();
        await page.type("5");
        await enter();
        await page.waitFor(`objj_msgSend(objj_msgSend(${V}, 'arrangedObjects')[0], 'rating') === 5`, "the rating typed in the table");
        check("a review's summary and rating are edited in the table, the rating a number", (await shown(reviews, 1)) === "5" && (await shown(reviews, 2)) === "Flew to the moon" && await page.evaluate(`objj_msgSend(CPApp, 'modalWindow') === ${editorWindow}`));

        await press(`${E}.addReviewButton`);
        await page.waitFor(`objj_msgSend(objj_msgSend(${V}, 'arrangedObjects'), 'count') === 2`, "the second review");
        const today = await page.evaluate(`objj_msgSend(objj_msgSend(${V}, 'selectedObjects')[0], 'date').getFullYear()`);
        await pressAt(`${E}.reviewDatePicker`, 52);            /* the year, which the arrow keys step */
        await page.key("ArrowDown", "ArrowDown", 40);
        await page.waitFor(`objj_msgSend(objj_msgSend(${V}, 'selectedObjects')[0], 'date').getFullYear() === ${today - 1}`, "the review dated a year back with the date picker");
        check("the date picker is bound to the selected review, and the reviews stay in order: the latest first", (await shown(reviews, 1)) === "5; 3" && (await shown(reviews, 0)).split("; ")[1].startsWith(String(today - 1)) && (await selected(V, "rating")) === "3", (await shown(reviews, 0)) + " / " + (await shown(reviews, 1)));
        await page.screenshot("staffbook-2-editor.png");

        check("nothing of it is in the viewContext yet", await page.evaluate(`!objj_msgSend(${context}, 'hasChanges')`) && (await count("Employee")) === 10 && (await count("Review")) === 0 && (await count("Review", child)) === 2);
        before = await writes();
        await said();
        await press(`${E}.saveButton`);
        await editorClosed("the editor saved");
        await counted(11, "the roster with the new employee");
        await charted(11, "the chart of eleven");
        check("Save: one child save and one parent save put the employee and both reviews in the viewContext and the store", (await count("Employee")) === 11 && (await count("Review")) === 2 && await page.evaluate(`!objj_msgSend(${context}, 'hasChanges')`));
        await written(before, "the employee and the reviews");
        check("and they were written together: one write", (await writes()) === before + 1, (await writes()) - before);
        check("the roster lists the employee with the reviews counted, and the chart counts three in Operations", (await shown(roster, 0)).indexOf("Margaret Hamilton") >= 0 && (await shown(roster, 4)) === "0; 0; 0; 0; 0; 0; 0; 0; 0; 2; 0" && /Operations \d+ \(3\)/.test(await bars()), (await shown(roster, 4)) + " / " + (await bars()));

        /* --- edited: the same transaction for one that is there ---------- */
        await clickCell(roster, 9);
        await page.waitFor(`objj_msgSend(objj_msgSend(${R}, 'selectedObjects'), 'valueForKey:', 'name').join() === 'Margaret Hamilton'`, "Margaret Hamilton selected");
        check("with a row selected Edit and Delete are enabled", await page.evaluate(`objj_msgSend(${W}.editButton, 'isEnabled') && objj_msgSend(${W}.deleteButton, 'isEnabled')`));
        await page.screenshot("staffbook-3-employee.png");
        await clickCell(roster, 9, 0, 2);
        await editorOpen("the editor of the row double-clicked");
        await page.waitFor(`objj_msgSend(objj_msgSend(${V}, 'arrangedObjects'), 'count') === 2`, "the employee's reviews");
        check("a double click opens the editor on the child's own instance of the employee, with the reviews fetched in the child", await page.evaluate(`objj_msgSend(${editorWindow}, 'title') + '|' + objj_msgSend(${E}.nameField, 'stringValue') + '|' + objj_msgSend(${E}.departmentBox, 'stringValue') + '|' + objj_msgSend(${E}.salaryField, 'stringValue')`) === "Edit Employee|Margaret Hamilton|Operations|99000" && await page.evaluate(`objj_msgSend(${E}._employee, 'managedObjectContext') === ${child} && ${E}._employee !== objj_msgSend(${R}, 'selectedObjects')[0] && objj_msgSend(objj_msgSend(${E}._employee, 'objectID'), 'isEqual:', objj_msgSend(objj_msgSend(${R}, 'selectedObjects')[0], 'objectID'))`) && (await shown(reviews, 2)) === "Flew to the moon; ");
        await fill(`${E}.nameField`, "Changed Mind");
        await clickCell(reviews, 0);
        await page.waitFor(`objj_msgSend(objj_msgSend(${V}, 'selectedObjects'), 'valueForKey:', 'rating').join() === '5'`, "the first review selected");
        await press(`${E}.removeReviewButton`);
        await page.waitFor(`objj_msgSend(objj_msgSend(${V}, 'arrangedObjects'), 'count') === 1`, "the review removed");
        await page.key("Escape", "Escape", 27);
        await editorClosed("the edit cancelled");
        check("Escape is Cancel's key: it leaves the employee and the reviews as they were", (await arranged(R, "name")).indexOf("Changed Mind") < 0 && (await count("Review")) === 2 && await page.evaluate(`!objj_msgSend(${context}, 'hasChanges')`));

        await press(`${W}.editButton`);
        await editorOpen("the editor, by Edit");
        await page.waitFor(`objj_msgSend(objj_msgSend(${V}, 'arrangedObjects'), 'count') === 2`, "the employee's reviews again");
        await fill(`${E}.salaryField`, "120000");
        await clickCell(reviews, 1);
        await page.waitFor(`objj_msgSend(objj_msgSend(${V}, 'selectedObjects'), 'valueForKey:', 'rating').join() === '3'`, "the older review selected");
        await press(`${E}.removeReviewButton`);
        await page.waitFor(`objj_msgSend(objj_msgSend(${V}, 'arrangedObjects'), 'count') === 1`, "the older review removed");
        check("Remove deletes the selected review in the child, out of the employee's reviews", await page.evaluate(`objj_msgSend(objj_msgSend(${E}._employee, 'reviews'), 'count') === 1 && objj_msgSend(objj_msgSend(${child}, 'deletedObjects'), 'count') === 1`) && (await count("Review")) === 2);
        before = await writes();
        await press(`${E}.saveButton`);
        await editorClosed("the edit saved");
        await written(before, "the edit");
        check("Save: the salary and the removal reach the viewContext and the store together", (await count("Review")) === 1 && (await selected(R, "salary")) === "120000" && (await shown(roster, 2)).indexOf("120,000") >= 0 && (await shown(roster, 4)).split("; ")[9] === "1" && (await writes()) === before + 1, (await shown(roster, 2)) + " / " + (await shown(roster, 4)));

        /* --- loaded again ------------------------------------------------ */
        await page.navigate(pageURL);
        await page.sleep(500);
        await started();
        await counted(11, "the employees, read again");
        await charted(11, "the chart, drawn again");
        await page.sleep(300);
        check("loaded again, the container reads it all from IndexedDB: the sample, the move, the employee and the review", (await arranged(R, "name")).split(",")[9] === "Margaret Hamilton" && (await count("Review")) === 1 && (await bars()) === "Engineering 69875 (2), Design 68600 (4), Support 67325 (2), Operations 89650 (3)" && (await shown(roster, 4)).split("; ")[9] === "1", (await arranged(R, "name")) + " / " + (await bars()));

        /* --- Delete: the classic path, and the cascade -------------------- */
        await clickCell(roster, 9);
        await page.waitFor(`objj_msgSend(objj_msgSend(${R}, 'selectedObjects'), 'valueForKey:', 'name').join() === 'Margaret Hamilton'`, "Margaret Hamilton selected again");
        before = await writes();
        await press(`${W}.deleteButton`);
        await counted(10, "the employee deleted");
        await charted(10, "the chart of ten again");
        await written(before, "the deletion");
        check("Delete deletes the selected employee on the viewContext and saves; the review goes with it", (await count("Employee")) === 10 && (await count("Review")) === 0 && (await arranged(R, "name")).indexOf("Margaret") < 0);

        /* --- CPBatchDeleteRequest ---------------------------------------- */
        await press(`${W}.searchField`);
        await page.type("design");
        await counted(4, "the employees of Design");
        await press(button(rosterWindow, "Delete Shown"));
        await page.waitFor(`!!objj_msgSend(CPApp, 'modalWindow')`, "the alert of Delete Shown");
        check("Delete Shown asks first, of what the table shows", await page.evaluate(`${allViews(modalWindow)}.some(view => objj_msgSend(view, 'isKindOfClass:', CPTextField) && objj_msgSend(view, 'stringValue') === 'Delete the 4 shown employees?')`));
        await press(button(modalWindow, "Cancel"));
        await page.waitFor(`!objj_msgSend(CPApp, 'modalWindow')`, "the alert cancelled");
        check("Cancel deletes nobody", (await count("Employee")) === 10 && (await arranged(R, "name")).split(",").length === 4);
        before = await writes();
        await said();
        await press(button(rosterWindow, "Delete Shown"));
        await page.waitFor(`!!objj_msgSend(CPApp, 'modalWindow')`, "the alert of Delete Shown again");
        await press(button(modalWindow, "Delete"));
        await page.waitFor(`/Batch delete/.test(window.__said.join())`, "the batch delete");
        await charted(6, "the chart of six");
        lines = await said();
        check("Delete: a batch delete of the rows the filter predicate finds removed the four from the store", /^Batch delete removed 4 employees\./.test(lines) && (await count("Employee")) === 6, lines);
        check("the merge marked the loaded four deleted in the viewContext, as Core Data's does", await page.evaluate(`objj_msgSend(objj_msgSend(objj_msgSend(${context}, 'deletedObjects'), 'allObjects'), 'valueForKey:', 'department').join()`) === "Design,Design,Design,Design");
        check("the filter is cleared and the table shows the rest", (await arranged(R, "name")) === "Ada Lovelace,Barbara Liskov,Dennis Ritchie,Donald Knuth,Frances Allen,Radia Perlman" && (await shown(roster, 0)) === "Ada Lovelace; Barbara Liskov; Dennis Ritchie; Donald Knuth; Frances Allen; Radia Perlman" && await page.evaluate(`objj_msgSend(${W}.searchField, 'stringValue') === '' && objj_msgSend(${R}, 'filterPredicate') === null`), await arranged(R, "name"));
        check("and the chart has no Design", (await bars()) === "Engineering 69875 (2), Support 67325 (2), Operations 74475 (2)", await bars());
        await written(before, "the batch delete");

        /* a save after it: the viewContext's own, with the merged deletions in it */
        await press(`${W}.addButton`);
        await editorOpen("the editor, after the batch delete");
        await page.sleep(300);
        await fill(`${E}.nameField`, "Jean Sammet");
        before = await writes();
        await enter();
        await editorClosed("the last employee saved");
        await counted(7, "the roster of seven");
        await written(before, "the last employee");
        check("Return is Save's key; the next save goes through, and the viewContext has nothing left to save", (await count("Employee")) === 7 && await page.evaluate(`!objj_msgSend(${context}, 'hasChanges') && objj_msgSend(objj_msgSend(${context}, 'registeredObjects'), 'count') === 7`), await page.evaluate(`objj_msgSend(objj_msgSend(${context}, 'registeredObjects'), 'count')`));

        await page.navigate(pageURL);
        await page.sleep(500);
        await started();
        await counted(7, "the employees left, read again");
        check("loaded again, the seven are what IndexedDB has", (await count("Employee")) === 7 && (await count("Review")) === 0 && (await shown(roster, 0)).startsWith("Ada Lovelace; Barbara Liskov; "));
        check("no write to IndexedDB failed", (await page.evaluate("window.__failedWrites")) === 0);
    }
    catch (error)
    {
        failures++;
        console.log("FAIL  " + error.message + "  (status: " + await status().catch(() => "?") + ")");
        await page.screenshot("staffbook-failed.png").catch(() => {});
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
