# Bulletin

The **persistent history** example of FreeCoreData for Cappuccino: a
message board written twice. It is FreeCoreData's `Examples/Bulletin`,
translated.

![Bulletin in a browser: alice's board, bob's board and the History window](../../docs/images/bulletin.png)

Bulletin runs *two complete Core Data stacks in one page* — two
`CPPersistentContainer`s, two coordinators, two view contexts — on the
**same store**, a database in the browser's IndexedDB. Each stack has its
own window and its own `transactionAuthor` (`alice`, `bob`). A save by one
stack is invisible to the other's contexts until the other stack notices
it and merges it. Type a post in alice's window and watch it appear in
bob's; the History window shows the transaction log driving it, live.

**Open the page in a second tab** and it shows the same thing across
tabs: there are then four stacks on the database, two in each page, and a
post written in one tab appears on both boards of the other, with its
transaction in the other's History window. A page is to Core Data what a
process is, and this is the arrangement persistent history was designed
for — an application and its extension, or here an application in two
tabs. Compact History in one tab empties the log in the other too.

```sh
Scripts/use-local-foundation.sh      # once, from the repository's root
Examples/Bulletin/setup.sh           # builds the framework, fills Frameworks/
(cd Examples/Bulletin && python3 -m http.server 8646)
```

and open <http://localhost:8646/>. It has to be served: a browser gives a
page opened from a file no IndexedDB and no requests.

## The API tour

Every part of the persistent-history API has one home here:

| API | Where |
| --- | ----- |
| `CPPersistentHistoryTrackingKey`, `CPPersistentStoreRemoteChangeNotificationPostOptionKey` | [`AppController.j`](AppController.j) sets both options on the container's store description; the first also has the stacks share the database |
| `CPPersistentStoreRemoteChangeNotification` | [`BLBoardWindowController.j`](BLBoardWindowController.j) and [`BLHistoryWindowController.j`](BLHistoryWindowController.j) listen, each for its own stack's coordinator; it is a contentless doorbell — *schedule* work from the handler (`-performBlock:`) |
| `transactionAuthor`, the context's `name` | `-[BLHistoryReader initWithContainer:author:]` in [`Classes/BLHistoryReader.j`](Classes/BLHistoryReader.j); a stack's identity in the log |
| `fetchHistoryAfterToken:` + settable `fetchRequest` with `author != %@ OR contextName != %@` | `-[BLHistoryReader mergeNewHistory:]` — the canonical consumer: "only what is new, only from other writers" |
| `CPPersistentHistoryTransaction`'s `objectIDNotification` → `mergeChangesFromContextDidSaveNotification:` | same method — how history is replayed into a context |
| `currentPersistentHistoryTokenFromStores:` | `-[BLHistoryReader _advance]` — advancing the merge position |
| `CPPersistentHistoryTokenExpiredError` | `-mergeNewHistory:` — a token whose history was purged: the reader reads everything again and starts from the store's current token |
| `CPPersistentHistoryToken` as `CPCoding` | `-saveMergePosition` / `-restoreMergePosition` archive it to the user defaults (the browser's local storage), so the page loaded again resumes where it stopped |
| `fetchHistoryAfterDate:`, transactions + changes | `-[BLHistoryLog transactions:]` in [`Classes/BLHistoryLog.j`](Classes/BLHistoryLog.j); the History window's table is bound to them |
| `changeType`, `updatedProperties`, tombstones (Preserve After Deletion on `Post.text`) | `-[CPPersistentHistoryChange summary]` in [`Classes/CPPersistentHistory+Bulletin.j`](Classes/CPPersistentHistory+Bulletin.j) — delete a post, then look at its row in the log: the text survives in the tombstone |
| `CPPersistentHistoryResultTypeCount` | `-[BLHistoryLog transactionCount]` |
| `deleteHistoryBeforeDate:` | `-[BLHistoryLog compactWhatReadersHaveMerged:error:]` — **Compact History**, and the *safe purge floor*: only history that every consumer has merged may go, so the floor is `+[BLHistoryReader oldestMergedThroughDateOfReaders:]` |

Notes a porter should not have to rediscover:

- Build history fetch requests from `entityDescriptionWithContext:`.
- A `Change`-entity fetch request answers the matching changes
  themselves, not transactions.
- Sort descriptors on a history fetch **raise**, as on Apple; history
  arrives in transaction order.
- Another stack's save reaches this one *later*: the store reads it from
  the database, which answers in an event of its own, and then posts the
  notification with this stack's coordinator as its object. Its own save
  it is told of at once. By the time of the notification a history fetch
  answers at once and the store's rows are current.
- A transaction's number is the database's once its write is there. Two
  stacks that save in the same instant are each given the next number at
  once, and the one that reaches the database second is numbered after
  the other; a token is safe to keep either way (`docs/DESIGN.md`,
  "Differences from FreeCoreData").
- After a purge that leaves nothing, every token has expired: a consumer
  has to expect `CPPersistentHistoryTokenExpiredError`.

## What is where

- `Resources/Bulletin.xcdatamodeld` is the model: one entity, `Post`,
  its `text` marked Preserve After Deletion. `Resources/Bulletin.momd` is
  compiled from it (`momc --xml`), and `Classes/BLPost+CoreData*.j` are
  generated from it (`momc --codegen --objj`);
  `MOMC=/path/to/momc Examples/Bulletin/setup.sh` makes both again.
  `Info.plist` names the model (`CPManagedObjectModels`).
- `Classes/` is what the application's objects know and do:
  `BLPost+Bulletin.j` (when there is a post, the order of a board, how a
  post's time is shown), `BLHistoryReader.j` (a stack's consumer of the
  history: the merge, its token, how far it has merged),
  `BLHistoryLog.j` (the log read, counted and compacted) and
  `CPPersistentHistory+Bulletin.j` (how a transaction and a change are
  shown).
- `Resources/BoardWindow.xib` is a board — loaded twice, once a stack —
  with an array controller in entity mode (`Post`), its context bound to
  the window's controller, the table's columns bound to its arranged
  objects and Delete's enabling to its `canRemove`.
  `Resources/HistoryWindow.xib` is the log, its columns bound to the
  transactions. `Resources/MainMenu.xib` is the menu. `nib2cib` makes the
  `.cib`s the application loads.
- `AppController.j` opens the two stacks and shows the three windows;
  `BLBoardWindowController.j` and `BLHistoryWindowController.j` listen
  for the doorbell, have the reader merge or the log read, and show what
  there is.

## Checking it

`check.js` uses the application in a Chromium without a window, in two
tabs, and says what works:

```sh
(cd Examples/Bulletin && python3 -m http.server 8646) &
node Examples/Bulletin/check.js
```

To start over, delete the site's data in the browser (the database is
`coredata://stores/Bulletin`; the merge tokens are in local storage).

## What differs from FreeCoreData's Bulletin

- The store is IndexedDB's, which stands where SQLite does, and is opened
  later: the application starts in the completion handlers.
- The merge and the purge floor are `BLHistoryReader`'s and
  `BLHistoryLog`'s, where the Objective-C example has them in its window
  controllers; a post is made by `BLPost`.
- The merge leaves out what *this context* wrote (`author != %@ OR
  contextName != %@`), where the original leaves out the author: in two
  tabs there are two stacks of each author, and alice's board in one tab
  has to merge what alice's board in the other wrote.
- The merge position is kept after every merge, there being no moment at
  which a page is told it is about to go.
- An expired token starts the reader over, where the original logs the
  failed fetch: Compact History leaves nothing here, the boards having
  merged everything, and every token expires with it.
- The boards' posts are an entity-mode array controller's, which fetches
  them; the original fetches and sets the controller's content.
- The menu has what a page can do: About, and History's two commands,
  which go to the application's controller.
