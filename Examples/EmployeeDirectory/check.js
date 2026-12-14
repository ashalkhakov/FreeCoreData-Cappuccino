#!/usr/bin/env node
/*
 * check.js
 * Employee Directory, a sample of FreeCoreData for Cappuccino
 *
 * The sample in a browser, used as a person would use it: that the cib
 * loads and is connected, that the table shows the fetched results
 * controller's sections and objects, and that each scenario's button
 * does what it says - the objects, the table, the sections and the log
 * of the delegate's callbacks, line for line.  The browser is a Chromium
 * without a window, driven over its debugging port with Node's own
 * WebSocket; nothing is installed.
 *
 *   Examples/EmployeeDirectory/setup.sh
 *   (cd Examples/EmployeeDirectory && python3 -m http.server 8644) &
 *   CHROME=/path/to/chrome node Examples/EmployeeDirectory/check.js [page, http://127.0.0.1:8644/]
 *
 * CHROME names a Chrome, Chromium or chrome-headless-shell binary; without
 * it the usual places are tried.  CHECK_SHOTS names a folder for
 * screenshots (CHECK_SCALE=2 for sharp ones).  Each step prints a line;
 * the exit status says whether any failed.
 */

const { spawn } = require("child_process");
const fs = require("fs");
const os = require("os");
const path = require("path");

const pageURL = process.argv[2] || "http://127.0.0.1:8644/";
const debugPort = Number(process.env.CHECK_DEBUG_PORT || 9374);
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

    const profile = fs.mkdtempSync(path.join(os.tmpdir(), "employee-directory-check-"));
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
    const table = `${C}.tableView`;
    const frc = `${C}._controller`;
    const context = `${C}._context`;
    const store = "IndexedDB database coredata://stores/EmployeeDirectory";

    /* The table as it is shown, a row a line: a section's row is marked with #. */
    const shown = () => page.evaluate(`(function() { var table = ${table}, rows = []; for (var row = 0; row < objj_msgSend(table, 'numberOfRows'); row++) { var cells = []; for (var column = 0; column < 3; column++) cells.push(String(objj_msgSend(objj_msgSend(table, 'viewAtColumn:row:makeIfNecessary:', column, row, true), 'objectValue'))); rows.push((objj_msgSend(table, '_sendDelegateIsGroupRow:', row) ? '#' : '') + cells.join('|').replace(/[|]+$/, '')); } return rows.join('\\n'); })()`);
    /* The controller's sections: name(count): last names. */
    const sections = () => page.evaluate(`objj_msgSend(${frc}, 'sections').map(section => objj_msgSend(section, 'name') + '(' + objj_msgSend(section, 'numberOfObjects') + '): ' + objj_msgSend(section, 'objects').map(object => objj_msgSend(object, 'lastName')).join(' ')).join('; ')`);
    const logLines = async () => (await page.evaluate(`objj_msgSend(${C}.logView, 'string')`)).split("\n");
    const selected = () => page.evaluate(`(function() { var employee = objj_msgSend(${C}, 'selectedEmployee'); return employee ? objj_msgSend(employee, 'fullName') : ''; })()`);
    const count = entity => page.evaluate(`objj_msgSend(${context}, 'countForFetchRequest:error:', objj_msgSend(CPFetchRequest, 'fetchRequestWithEntityName:', '${entity}'), null)`);
    const status = () => page.evaluate(`objj_msgSend(${C}.statusLabel, 'stringValue')`);
    const views = `(function all(view) { return [view].concat(...objj_msgSend(view, 'subviews').map(all)); })(objj_msgSend(${C}.theWindow, 'contentView'))`;
    const button = action => `${views}.find(view => objj_msgSend(view, 'isKindOfClass:', CPButton) && objj_msgSend(view, 'action') && sel_getName(objj_msgSend(view, 'action')) === '${action}' && objj_msgSend(view, 'target') === ${C})`;
    const centreOf = view => page.evaluate(`(function() { var rect = (${view})._DOMElement.getBoundingClientRect(); return [rect.left + rect.width / 2, rect.top + rect.height / 2]; })()`);
    const cell = row => page.evaluate(`(function() { var table = ${table}, rect = table._DOMElement.getBoundingClientRect(), frame = objj_msgSend(table, 'frameOfDataViewAtColumn:row:', 0, ${row}); return [rect.left + frame.origin.x + 12, rect.top + frame.origin.y + frame.size.height / 2]; })()`);
    const clickRow = async row => page.click(...await cell(row));
    const rowOf = async name => (await shown()).split("\n").findIndex(line => line.split("|")[0] === name);
    const select = async name => { await clickRow(await rowOf(name)); return (await selected()) === name; };
    const settled = what => page.waitFor(`objj_msgSend(${C}.statusLabel, 'stringValue') === 'Saved in IndexedDB' && !objj_msgSend(${context}, 'hasChanges')`, what + " written to IndexedDB");
    const started = () => page.waitFor(`typeof CPApp !== 'undefined' && CPApp && ${C} && ${frc} && objj_msgSend(${table}, 'numberOfRows') > 0`, "the directory");

    /* A scenario's button pressed with the mouse: what it added to the log. */
    let read = 0;
    const logged = async () => { const lines = await logLines(), added = lines.slice(read, lines.length - 1); read = lines.length - 1; return added; };
    const press = async action => { await logged(); await page.click(...await centreOf(button(action))); return logged(); };
    const same = (lines, expected) => lines.join("\n") === expected.join("\n");
    const said = lines => lines.join(" / ");
    const D = "[delegate] ", will = D + "will change content", did = D + "did change content";

    try
    {
        await started();
        await page.sleep(300);

        /* the cib */
        check("the cib's outlets are connected", await page.evaluate(`['theWindow', 'tableView', 'logView', 'statusLabel'].filter(name => !${C}[name]).join()`) === "");
        check("the table and the log are the cib's: a table view and a text view that is not editable", await page.evaluate(`objj_msgSend(${table}, 'className') + ' ' + objj_msgSend(${C}.logView, 'className') + ' ' + objj_msgSend(${C}.logView, 'isEditable')`) === "CPTableView CPTextView false");
        check("the table's data source and delegate are the controller, in the cib", await page.evaluate(`objj_msgSend(${table}, 'dataSource') === ${C} && objj_msgSend(${table}, 'delegate') === ${C}`));
        const columns = await page.evaluate(`objj_msgSend(${table}, 'tableColumns').map(column => objj_msgSend(column, 'identifier') + '=' + objj_msgSend(objj_msgSend(column, 'headerView'), 'stringValue')).join()`);
        check("the columns are the cib's, each named by the key it shows", columns === "fullName=Employee,salary=Salary,projectsDescription=Projects", columns);
        const buttons = await page.evaluate(`objj_msgSend(objj_msgSend(${C}.theWindow, 'contentView'), 'subviews').filter(view => objj_msgSend(view, 'isKindOfClass:', CPButton)).map(view => objj_msgSend(view, 'title') + '=' + (objj_msgSend(view, 'action') && objj_msgSend(view, 'target') === ${C} && objj_msgSend(${C}, 'respondsToSelector:', objj_msgSend(view, 'action')) ? sel_getName(objj_msgSend(view, 'action')) : '?')).join()`);
        check("there is a button a scenario, each with an action the controller has", buttons === "Add Employee=addEmployee:,Move Department=moveDepartment:,Give Raise=giveRaise:,Delete Employee=deleteEmployee:,Validation Demo=runValidationDemo:,Save=saveContext:,Reload From Store=reloadFromStore:,List People=showPeople:,List Projects=showProjects:", buttons);
        const menu = await page.evaluate(`(function() { var titles = [], wrong = []; (function walk(menu) { objj_msgSend(menu, 'itemArray').forEach(function(item) { if (objj_msgSend(item, 'isSeparatorItem')) return; titles.push(objj_msgSend(item, 'title')); if (objj_msgSend(item, 'hasSubmenu')) return walk(objj_msgSend(item, 'submenu')); var action = objj_msgSend(item, 'action'), target = objj_msgSend(item, 'target') || CPApp; if (!action || !objj_msgSend(target, 'respondsToSelector:', action)) wrong.push(objj_msgSend(item, 'title')); }); })(objj_msgSend(CPApp, 'mainMenu')); return titles.join() + ' / ' + wrong.join(); })()`);
        check("the menu is the cib's, and its items' actions are ones their targets have", menu === "Employee Directory,About Employee Directory,Directory,Add Employee,Move Department,Give Raise,Delete Employee,Validation Demo,Save,Reload From Store,List People,List Projects / ", menu);

        /* the model and the store */
        const model = `objj_msgSend(objj_msgSend(${context}, 'persistentStoreCoordinator'), 'managedObjectModel')`;
        const entity = name => `objj_msgSend(objj_msgSend(${model}, 'entitiesByName'), 'objectForKey:', '${name}')`;
        check("the model is the one the bundle's Info.plist names", await page.evaluate(`objj_msgSend(objj_msgSend(CPBundle, 'mainBundle'), 'objectForInfoDictionaryKey:', 'CPManagedObjectModels').join() + ' ' + objj_msgSend(objj_msgSend(objj_msgSend(${model}, 'entitiesByName'), 'allKeys'), 'sortedArrayUsingSelector:', sel_getUid('compare:')).join()`) === "EmployeeDirectory.momd Contractor,Department,Employee,Person,Project");
        check("Person is abstract, and Employee and Contractor are its subentities", await page.evaluate(`objj_msgSend(${entity("Person")}, 'isAbstract') && objj_msgSend(objj_msgSend(${entity("Person")}, 'subentities'), 'valueForKey:', 'name').sort().join() === 'Contractor,Employee' && objj_msgSend(${entity("Employee")}, 'superentity') === ${entity("Person")}`));
        check("fullName is transient, and an employee has it from its class", await page.evaluate(`objj_msgSend(objj_msgSend(objj_msgSend(${entity("Employee")}, 'attributesByName'), 'objectForKey:', 'fullName'), 'isTransient') && objj_msgSend(objj_msgSend(${frc}, 'fetchedObjects')[0], 'className') === 'EDEmployee' && objj_msgSend(objj_msgSend(${frc}, 'fetchedObjects')[0], 'valueForKey:', 'fullName') === 'Alice Anderson'`));
        check("the store is IndexedDB's, the container's", await page.evaluate(`objj_msgSend(objj_msgSend(objj_msgSend(${C}._container, 'persistentStoreCoordinator'), 'persistentStores')[0], 'type') === CDIndexedDBStoreType && objj_msgSend(${C}._container, 'viewContext') === ${context}`));

        /* what is shown at first */
        const first = ["#Engineering (2)", "Alice Anderson|5000|Apollo, Gemini", "Bob Brown|4000|Apollo", "#Sales (1)", "Carol Clarke|4500|Gemini"];
        check("the table shows the employees under their departments' sections, with their projects", (await shown()) === first.join("\n"), (await shown()).replace(/\n/g, " / "));
        check("the sections are the fetched results controller's", (await sections()) === "Engineering(2): Anderson Brown; Sales(1): Clarke" && await page.evaluate(`objj_msgSend(${frc}, 'delegate') === ${C} && objj_msgSend(${frc}, 'sectionNameKeyPath') === 'department.name'`), await sections());
        check("the page draws them", await page.evaluate(`['Engineering (2)', 'Alice Anderson', 'Sales (1)', 'Employee', 'Projects', 'Validation Demo'].every(word => document.body.innerText.indexOf(word) >= 0)`));
        const opening = await logged();
        check("the log starts with the store, every Person and the projects' members", same(opening, ["Employee directory stored in " + store, "", "== every Person (inheritance) ==", "  Alice Anderson (Employee)", "  Bob Brown (Employee)", "  Carol Clarke (Employee)", "  Dave Doyle (Contractor)", "", "== many-to-many ==", "  Apollo: Alice Anderson, Bob Brown", "  Gemini: Alice Anderson, Carol Clarke"]), said(opening));
        check("the page draws the log", await page.evaluate(`['== every Person (inheritance) ==', 'Dave Doyle (Contractor)', 'Gemini: Alice Anderson, Carol Clarke'].every(line => document.body.innerText.indexOf(line) >= 0)`));
        await settled("the first directory");
        await page.screenshot("directory-1-first.png");

        /* nothing selected */
        let lines = await press("moveDepartment:");
        check("Move Department with no employee selected only says so", same(lines, ["", "select an employee first"]), said(lines));
        await clickRow(0);
        check("a section's row is not selected by a click", (await selected()) === "" && await page.evaluate(`objj_msgSend(${table}, 'selectedRow')`) === -1);

        /* Add Employee: an insertion */
        lines = await press("addEmployee:");
        check("Add Employee: the delegate is told of an insertion at the end of Engineering", same(lines, ["", "-- Frank Fisher joins Engineering --", will, D + "object Fisher insert (- -> 0.2)", did]), said(lines));
        check("and the table shows the new employee on the starting salary", (await shown()) === ["#Engineering (3)", first[1], first[2], "Frank Fisher|3900", first[3], first[4]].join("\n") && (await count("Employee")) === 4, (await shown()).replace(/\n/g, " / "));

        /* Move Department: a move across sections */
        check("an employee's row is selected by a click", await select("Bob Brown"), await selected());
        lines = await press("moveDepartment:");
        check("Move Department: the delegate is told of a move to the other section, and of those whose place changed with it", same(lines, ["", "-- Bob Brown moves to Sales --", will, D + "object Fisher move (0.2 -> 0.1)", D + "object Brown move (0.1 -> 1.0)", D + "object Clarke move (1.0 -> 1.1)", did]), said(lines));
        check("the sections follow, and the employee is still the selected one", (await sections()) === "Engineering(2): Anderson Fisher; Sales(2): Brown Clarke" && (await selected()) === "Bob Brown" && (await shown()).split("\n")[3] === "#Sales (2)", (await sections()) + " / " + (await selected()));
        check("the to-many relationship follows its inverse", await page.evaluate(`objj_msgSend(objj_msgSend(objj_msgSend(EDDepartment, 'departmentNamed:inContext:', 'Sales', ${context}), 'employees'), 'allObjects').map(employee => objj_msgSend(employee, 'lastName')).sort().join()`) === "Brown,Clarke");

        /* Give Raise: an update */
        lines = await press("giveRaise:");
        check("Give Raise: the delegate is told of an update where the employee is", same(lines, ["", "-- Bob Brown gets a raise --", will, D + "object Brown update (1.0 -> -)", did]), said(lines));
        check("and the table shows the salary", (await shown()).split("\n")[4] === "Bob Brown|4100|Apollo", (await shown()).split("\n")[4]);

        /* a section goes with its last employee, and comes back */
        await select("Carol Clarke");
        lines = await press("moveDepartment:");
        check("moving one of two out of Sales is a move", same(lines, ["", "-- Carol Clarke moves to Engineering --", will, D + "object Clarke move (1.1 -> 0.1)", D + "object Fisher move (0.1 -> 0.2)", did]), said(lines));
        await select("Bob Brown");
        lines = await press("moveDepartment:");
        check("moving the last one out: the delegate is told the section is deleted", same(lines, ["", "-- Bob Brown moves to Engineering --", will, D + "section 'Sales' delete at 1", D + "object Brown move (1.0 -> 0.1)", D + "object Clarke move (0.1 -> 0.2)", D + "object Fisher move (0.2 -> 0.3)", did]), said(lines));
        check("and the table has one section", (await shown()).split("\n").filter(line => line[0] === "#").join() === "#Engineering (4)" && (await sections()) === "Engineering(4): Anderson Brown Clarke Fisher", await sections());
        lines = await press("moveDepartment:");
        check("moving one back: the delegate is told the section is inserted", same(lines, ["", "-- Bob Brown moves to Sales --", will, D + "section 'Sales' insert at 1", D + "object Clarke move (0.2 -> 0.1)", D + "object Fisher move (0.3 -> 0.2)", D + "object Brown move (0.1 -> 1.0)", did]), said(lines));
        await select("Carol Clarke");
        await press("moveDepartment:");
        check("the directory is as it was, with the new employee", (await sections()) === "Engineering(2): Anderson Fisher; Sales(2): Brown Clarke", await sections());
        await page.screenshot("directory-2-moved.png");

        /* Delete Employee */
        await select("Frank Fisher");
        lines = await press("deleteEmployee:");
        check("Delete Employee: the delegate is told of a deletion", same(lines, ["", "-- Frank Fisher leaves the company --", will, D + "object Fisher delete (0.1 -> -)", did]), said(lines));
        check("the employee is gone from the table and the context, and nobody is selected", (await sections()) === "Engineering(1): Anderson; Sales(2): Brown Clarke" && (await count("Employee")) === 3 && (await selected()) === "", (await sections()) + " / " + (await count("Employee")));

        /* Validation Demo */
        lines = await press("runValidationDemo:");
        check("Validation Demo: a missing value and the model's predicate reject a save", lines.indexOf("rejected (missing lastName, negative salary): Multiple validation errors occurred.") >= 0, said(lines));
        check("then the class's own validator does, with its message", lines.indexOf("rejected (custom -validateSalary:error:): salaries must be a multiple of 100") >= 0, said(lines));
        check("and the fixed values are accepted", lines[lines.length - 1] === "accepted after fixing the values", lines[lines.length - 1]);
        check("the delegate saw the employee come into a section of no department, be updated there, then move to Sales", same(lines.filter(line => line.indexOf(D) === 0), [will, D + "section '' insert at 0", D + "object null insert (- -> 0.0)", D + "object Anderson move (0.0 -> 1.0)", D + "object Brown move (1.0 -> 2.0)", D + "object Clarke move (1.1 -> 2.1)", did, will, D + "object Evans update (0.0 -> -)", did, will, D + "section '' delete at 0", D + "object Anderson move (1.0 -> 0.0)", D + "object Brown move (2.0 -> 1.0)", D + "object Clarke move (2.1 -> 1.1)", D + "object Evans move (0.0 -> 1.2)", did]), said(lines.filter(line => line.indexOf(D) === 0)));
        check("the table shows the accepted employee", (await shown()).split("\n").slice(-4).join(" / ") === "#Sales (3) / Bob Brown|4100|Apollo / Carol Clarke|4500|Gemini / Eve Evans|4300", (await shown()).replace(/\n/g, " / "));
        await settled("the accepted employee");
        check("the accepted save left nothing to save", !(await page.evaluate(`objj_msgSend(${context}, 'hasChanges')`)));

        /* Save */
        await select("Carol Clarke");
        await press("giveRaise:");
        lines = await press("saveContext:");
        check("Save: the context is saved to the store", same(lines, ["", "saved to " + store]), said(lines));
        await settled("the raise");
        check("and the store says when IndexedDB has it", (await status()) === "Saved in IndexedDB", await status());

        /* List People, List Projects */
        lines = await press("showPeople:");
        check("List People: a fetch of the abstract Person answers employees and the contractor, with the transient full name", same(lines, ["", "== every Person (inheritance) ==", "  Alice Anderson (Employee)", "  Bob Brown (Employee)", "  Carol Clarke (Employee)", "  Dave Doyle (Contractor)", "  Eve Evans (Employee)"]), said(lines));
        lines = await press("showProjects:");
        check("List Projects: the many-to-many relationship from the projects' end, without the employee who left", same(lines, ["", "== many-to-many ==", "  Apollo: Alice Anderson, Bob Brown", "  Gemini: Alice Anderson, Carol Clarke"]), said(lines));

        /* Reload From Store: what was not saved is not there */
        await press("addEmployee:");
        await select("Alice Anderson");
        await press("deleteEmployee:");
        check("unsaved: an employee added and one deleted", (await sections()) === "Engineering(1): Green; Sales(3): Brown Clarke Evans", await sections());
        await page.evaluate(`window.checkOldContext = ${context}, window.checkOldController = ${frc}, 0`);
        await logged();
        await page.click(...await centreOf(button("reloadFromStore:")));
        await page.waitFor(`${context} !== window.checkOldContext && ${frc} !== window.checkOldController`, "the store read again");
        await page.sleep(200);
        lines = await logged();
        check("Reload From Store: the database is read into a new context, and every Person is listed from it", same(lines, ["", "== reopening the store ==", "", "== every Person (inheritance) ==", "  Alice Anderson (Employee)", "  Bob Brown (Employee)", "  Carol Clarke (Employee)", "  Dave Doyle (Contractor)", "  Eve Evans (Employee)"]), said(lines));
        check("the table shows what was saved, the raise too, and not what was not", (await shown()) === ["#Engineering (1)", "Alice Anderson|5000|Apollo, Gemini", "#Sales (3)", "Bob Brown|4100|Apollo", "Carol Clarke|4600|Gemini", "Eve Evans|4300"].join("\n"), (await shown()).replace(/\n/g, " / "));
        check("its objects are the new context's", await page.evaluate(`objj_msgSend(${frc}, 'fetchedObjects').every(object => objj_msgSend(object, 'managedObjectContext') === ${context}) && !objj_msgSend(${context}, 'hasChanges')`));
        await page.evaluate(`objj_msgSend(window.checkOldContext, 'processPendingChanges'), objj_msgSend(objj_msgSend(window.checkOldContext, 'registeredObjects'), 'allObjects').filter(object => objj_msgSend(object, 'isKindOfClass:', EDEmployee)).forEach(object => objj_msgSend(object, 'giveRaise')), objj_msgSend(window.checkOldContext, 'processPendingChanges'), 0`);
        lines = await logged();
        check("the controller of the context left behind was told to stop: its changes are not logged", lines.length === 0, said(lines));

        /* the new controller follows the new context; a scenario from the menu */
        await select("Eve Evans");
        await logged();
        await page.evaluate(`(function() { var menu = objj_msgSend(objj_msgSend(objj_msgSend(CPApp, 'mainMenu'), 'itemWithTitle:', 'Directory'), 'submenu'); objj_msgSend(menu, 'performActionForItemAtIndex:', objj_msgSend(menu, 'indexOfItemWithTitle:', 'Move Department')); })()`);
        lines = await logged();
        check("after the reload the delegate is told of the new context's changes (Move Department, from the menu)", same(lines, ["", "-- Eve Evans moves to Engineering --", will, D + "object Evans move (1.2 -> 0.1)", did]), said(lines));
        await page.screenshot("directory-3-reloaded.png");
    }
    catch (error)
    {
        failures++;
        console.log("FAIL  " + error.message + "  (status: " + await status().catch(() => "?") + ")");
        await page.screenshot("directory-failed.png").catch(() => {});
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
