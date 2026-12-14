# Staffbook

A small employee roster whose entire point is to exercise Core Data's
modern API, one feature a place. It is the translation of FreeCoreData's
`Examples/Staffbook` into Objective-J: the same application, its XIBs
compiled by `nib2cib`, running in a browser on FreeCoreData for
Cappuccino with the employees kept in IndexedDB.

![Staffbook in a browser](../../docs/images/staffbook.png)

| Feature | Where |
| --- | --- |
| `CPPersistentContainer` | `SBAppDelegate.j` stands up the whole stack in two calls; the store is the browser's IndexedDB, and the application goes on in the completion handler |
| List, filtering, sorting | `SBEmployeeWindowController.j` - one `CPArrayController` declared in `Resources/EmployeeWindow.xib` with its entity and the bindings (its context to the window controller's, columns to `arrangedObjects`, button enabling to `canRemove`); the filter is `+[SBEmployee predicateForEmployeesMatching:]`, the column headers sort |
| Parent/child contexts | `SBEmployeeEditorController.j` - the editor is a child context; Save is one child save + one parent save, Cancel discards everything |
| Application transaction | Reviews added under an employee in the editor (`-[SBEmployee addReview]`, listed by an array controller with the Review entity in `Resources/EmployeeEditor.xib`) ride in the same child save - they reach the parent and the store together with the employee, or not at all |
| `CPBatchInsertRequest` | Insert Sample Data: `+[SBEmployee batchInsertRequestForSampleEmployeesAfter:]` (the dictionary-handler flavour), executed by `-[SBEmployeeWindowController insertSampleData:]` |
| `CPBatchUpdateRequest` | Move Shown: `+[SBEmployee batchUpdateRequestMovingEmployeesMatching:toDepartment:]` - the table's filter predicate *is* the request's predicate (`-moveShownToDepartment:`) |
| `CPBatchDeleteRequest` | Delete Shown: `+[SBEmployee batchDeleteRequestForEmployeesMatching:]` (`-deleteShown:`) |
| `mergeChangesFromRemoteContextSave:intoContexts:` | `-[SBEmployeeWindowController mergeObjectIDs:forKey:]`, after every batch action, so the bypassed viewContext catches up |
| `CPAsynchronousFetchRequest` | the department chart, `-[SBEmployeeWindowController reloadChart]`: the fetch (`+[SBEmployee fetchRequestForSalaries]`) runs as its own event on the viewContext's queue and the completion block has `SBChartView.j` redraw |

## Running

```sh
Scripts/use-local-foundation.sh      # once, from the repository's root
Examples/Staffbook/setup.sh          # builds the framework, fills Frameworks/
(cd Examples/Staffbook && python3 -m http.server 8645)
```

and open <http://localhost:8645/>. It has to be served: a browser gives a
page opened from a file no IndexedDB and no requests. To start over,
delete the site's data in the browser (the database is
`coredata://stores/Staffbook`).

## What is where

- `Resources/Staffbook.xcdatamodeld` is FreeCoreData's model of the
  example, with both entities marked for code generation.
  `Resources/Staffbook.momd` is compiled from it (`momc --xml`) and
  `Classes/SB*+CoreData*.j` are generated from it
  (`momc --codegen --objj`); `MOMC=/path/to/momc
  Examples/Staffbook/setup.sh` makes both again. `Info.plist` names the
  model (`CPManagedObjectModels`), so the container finds it by its name.
- `Classes/SBEmployee+Staffbook.j` and `Classes/SBReview+Staffbook.j` are
  the application's own: the departments, the roster's order and filter,
  the three batch requests and the sample rows, the chart's fetch and its
  sums, whether an employee has a name, an employee making its review.
  The controllers ask there and decide nothing.
- `Resources/MainMenu.xib`, `EmployeeWindow.xib` and `EmployeeEditor.xib`
  are the example's own XIBs, and `nib2cib` makes the `.cib` files the
  application loads. The formatters of the salary and the dates are in
  them too. `SBChartView.j` is the one view drawn in code.
- `SBValueTransformers.j` has the transformer the XIB names for the two
  number fields that are typed into.

`check.js` uses the application in a Chromium without a window, one
feature of the table after another, and says what works:

```sh
(cd Examples/Staffbook && python3 -m http.server 8645) &
node Examples/Staffbook/check.js
```

## What differs from the Objective-C example

- **Nothing waits.** The store is read from IndexedDB before it is added,
  so the roster opens in the container's completion handler. A modal
  window and an alert do not hold up the code that opened them: the
  editor is run with `-runModalWithCompletionHandler:`, and Delete Shown
  goes on in the alert's block.
- **The store is IndexedDB's**, not SQLite: `-save:` answers when the
  objects in memory are saved and the database is written after it. The
  store answers a batch request at once, so `-executeRequest:error:` is
  what executes it.
- **The controllers have their entities.** The roster's array controller
  fetches Employee objects itself from the context the XIB binds it to
  (`-reloadEmployees` is its `-fetchWithRequest:merge:error:`), where the
  original is handed an array. The reviews' controller has the Review
  entity, the child context, and `+[SBReview
  predicateForReviewsOfEmployee:]` for its fetch predicate, where the
  original binds `contentSet` to `selection.reviews`: the released
  AppKit's `contentSet` binding copies the set, so a review added through
  it would not reach the employee. Remove is the controller's `remove:`,
  which deletes from the child.
- **The classes are generated** by momc, and what the original has in its
  controllers that is the model's to know is in categories on them.
- **Dates read `yyyy-MM-dd`** in the tables, by a date formatter in the
  XIB; the date pickers write theirs as Cappuccino's do.
- **The menu** has no Hide, Hide Others, Show All and Quit: a page has
  none of them.
- Marked `CAPPUCCINO:` where they are worked around, all in the released
  AppKit and Foundation (1.3.1):
  - `nib2cib` stops at a XIB's double action (`<action
    trigger="doubleAction">`): the roster's table is given its in
    `-windowDidLoad`.
  - A table whose `content` is bound in the XIB shows the row's object in
    every cell, whatever its columns are bound to, and reads past its
    content when that changes. The tables' own `content`,
    `selectionIndexes` and `sortDescriptors` bindings are left out, and
    the table makes the same three itself from its columns' bindings.
  - A `CPNumberFormatter` out of a cib makes `CPDecimalNumber`s of what
    is typed and does not read its own grouping separator back
    (`61,000` is not a number to it): the salary's field and the rating's column have a
    value transformer in their bindings where a number formatter would
    be. The roster's salary column, which is only shown, has the
    formatter.
  - The Return that ends the editing of a table's cell also presses the
    window's default button: the editor says the key is spent
    (`-controlTextDidEndEditing:`), or it would save.
