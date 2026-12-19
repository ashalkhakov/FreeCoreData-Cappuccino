# Design

## Decisions

1. **A translation of FreeCoreData**, file by file, not a new design and not
   a growth of the older CoreData-Cappuccino, which this replaces.
2. **A synchronous core with an asynchronous edge.** Core Data fires a fault
   inside `valueForKey:`, and a browser cannot wait for the network there.
   Local stores are synchronous. A remote store is a `CPIncrementalStore`
   over the row cache; fetching and saving have completion-handler forms,
   and a fault that misses the cache is empty until its row arrives, then
   fills and tells its observers. This is the one deliberate difference
   from Apple.
3. **`momc` compiles the model** to a form the framework loads (version
   hashes included) and generates the Objective-J classes. Both are
   additions to FreeCoreData's `momc`.
4. **OData is the first remote store**, against ODataKit's server.

## Scope

| Part of FreeCoreData | Here |
|---|---|
| Model descriptions, object ID, managed object, context, coordinator, merge policies, undo, the fetch overlay and shaping | translated |
| Atomic store, in-memory store, incremental store, its node, the row cache | translated |
| Fetched results controller, fetch request expression, a fetch read in batches, asynchronous fetch, derived and transformable attributes | translated (the expression is the framework's own: Cappuccino's Foundation has none, nor `FETCH(...)` in a predicate's format) |
| Threads, locks, queues | one thread: blocks run in place, the end of an event is the run loop's |
| Compact rows, weak registration | plain JavaScript objects, strong references |
| XML store | `CDJSONPersistentStore` (`CDJSONStoreType`): an atomic store that keeps one JSON document in localStorage, or in a file under Node |
| SQLite store | `CDIndexedDBPersistentStore` (`CDIndexedDBStoreType`), the store nobody named a type for: an atomic store read whole from the browser's IndexedDB when it is added, and written, what each save changed, after the save |
| Persistent container, store description | translated; `-[CPPersistentStoreCoordinator addPersistentStoreWithDescription:completionHandler:]` adds a store as FreeCoreData's does, and a store that takes its time when it has answered |
| Batch requests (insert, update, delete) and their results | translated; the context hands them to an incremental store, as FreeCoreData's does, and to `CDIndexedDBPersistentStore`, which does them on its nodes where the SQLite store does them in SQL. The other stores refuse them, as FreeCoreData's do |
| Persistent history (token, change, transaction, change request, `NSPersistentHistoryTrackingKey`, the remote change notification) | translated; recorded by `CDIndexedDBPersistentStore` and kept in its database, which the stacks that keep a history share: two coordinators in a page, two tabs of an origin |
| Composite attributes (`NSCompositeAttributeDescription`), their migration, an index of their elements, distances from a point (`CDDistance`) | translated; every store keeps them, the JSON and IndexedDB stores an element at a time. A predicate, a sort and a distance are answered in memory: there are no columns, no R-tree and no SQL |
| Arrays of values asked inside by SQL, text ordered by code point, a SUBQUERY over nil, `count:(...)` of a relationship and counts compared as in memory (the SQL stores') | nothing to translate: an array is a transformable attribute's value and every predicate is `CPPredicate`'s, in memory. `Tests/CDStoreAnswersTest.j` asks the same of the JSON store; where Cappuccino's Foundation answers otherwise is under "What is owed by Cappuccino" |
| External data (`allowsExternalBinaryDataStorage`, `CDExternalDataStore`) | the attribute's flag is kept and hashed; its data stays with its object: a browser has no files |
| Mapping model, entity and property mappings, migration policy, migration manager, the fetch request expression, the inferred mapping model, automatic migration when a store is added | translated; the model a store was written with and a mapping model of one's own are looked for in the bundles (`CPManagedObjectModels`, `CPMappingModels` in the Info.plist), and the store keeps its model for when no bundle has it |
| SQL backends | not yet |

## Order of work

1. **Scaffold** (done): build, test runner, `CPUUID`, the test translator,
   and `Tests/CPPredicateAuditTest.j`, which asks of `CPPredicate` every
   form of predicate FreeCoreData's tests use. `CPOrderedSet` waits for
   ordered relationships.
2. **Model** (done). Translated, with their tests: the property,
   attribute, derived attribute, relationship, fetched property and
   expression descriptions, the fetch index and its element, the entity,
   the model, the fetch request. A version hash is FreeCoreData's byte
   for byte (`Tests/CDVersionDigestTest.j`). A compiled model is read
   (`-initWithContentsOfURL:`, `CDModelUnarchiver`): momc's bundle with
   its property lists as XML, which `Scripts/momc-for-cappuccino.sh`
   makes with FreeCoreData's momc (`momc --xml`, which writes them so
   itself) or, on macOS, with Xcode's and `plutil`. Both compilers'
   output is read by the same tests (`Tests/CDModelUnarchiverTest.j`,
   `Tests/CDModelUnarchiverFCDTest.j`). FreeCoreData's momc generates
   the entities' classes in Objective-J (`momc --codegen --objj`):
   `Tests/CDGeneratedClassesTest.j` uses what it made. A bundle's
   models are those its Info.plist names (`CPManagedObjectModels`):
   `+mergedModelFromBundles:`, `+mergedModelFromBundles:forStoreMetadata:`
   and the container given only a name read them
   (`Tests/CDModelBundleTest.j`).
3. **Context on the in-memory store** (done): object IDs, the stores, the
   coordinator, the managed object, the context with saving, undo,
   validation, delete propagation, merging and parent contexts, the merge
   policies. FreeCoreData's suites for them pass, translated by
   `Scripts/translate-tests.sh`. An asynchronous fetch
   (`CPAsynchronousFetchRequest`, Apple's own form of a fetch that
   answers later) runs as a block of the context's. A fetch with a
   `fetchBatchSize` is read a batch at a time (`CDBatchFaultingArray`)
   from a store that reads many rows in one go, and
   `CPFetchRequestExpression` is the expression that fetches.
4. **Incremental store** (done): its interface, tested with the
   translation of `MemoryIncrementalStore`, and the coordinator's row
   cache (`CDRowCache`), which keeps the rows of a store that reads many
   in one go (`-_rowsForObjectIDs:` and `-_writeGeneration`, as
   FreeCoreData's SQLite store has and a remote store will).
   `Tests/CDRowCacheTest.j` has such a store and a context filling its
   faults from the cache.
5. **The asynchronous edge** (done) **and the OData store.** A store
   that takes its time says so by implementing
   `-prepareRequest:withContext:completionHandler:` and its two
   companions for a row and a relationship (`CPIncrementalStore.j` has
   the contract): it is asked to prepare, and when it has, the request is
   made as ever and answered at once. So a `CPAsynchronousFetchRequest`
   waits for it, `-saveWithCompletionHandler:` saves through it
   (`CDAsynchronousSave.j`), and an object whose row it has not read is
   empty until the row arrives (`CDAwaitedValues.j`).
   `Tests/CDDelayedStore.j` is such a store, whose network answers when
   a test says; `Tests/CDAsynchronousStoreTest.j` uses it. The OData
   client is a repository of its own (ODataKit is LGPL), on this one.
6. **Batch requests and persistent history** (done).
   `CPBatchInsertRequest`, `CPBatchUpdateRequest`, `CPBatchDeleteRequest`
   and their results; `CPPersistentHistoryToken`, `-Change`,
   `-Transaction`, `-ChangeRequest` and `CPPersistentHistoryResult`; the
   coordinator's `-currentPersistentHistoryTokenFromStores:`.
   FreeCoreData's SQLite store runs them, and here the store that stands
   for it does: `CDIndexedDBPersistentStore` changes its nodes for a
   batch request and, added with `CPPersistentHistoryTrackingKey`,
   records a transaction for every save and batch request, which it
   keeps in its database, answers history requests from and purges.
   FreeCoreData's two suites run on it
   (`Tests/CPBatchRequestTest.j`, `Tests/CPPersistentHistoryTest.j`),
   added at once by `Tests/CDIndexedDBTestSupport.j`; what is the port's
   own is in `Tests/CDIndexedDBPersistentStoreTest.j` and
   `Tests/CDStoreRequestsTest.j`. A migration carries the history over
   (`-[CPMigrationManager _carryOverHistoryWithError:]`, the store's
   `-_adoptHistoryOfStore:entityNames:references:author:error:`): the
   source's transactions under their own numbers, their changes naming
   the destination's entities and objects, and a transaction that marks
   the migration.
   A database is shared by the stores that keep a history on it - another
   coordinator's in the page, another tab's (the store's card says how) -
   which is what FreeCoreData's test of two stacks on one file asks for,
   and what `Tests/CDIndexedDBSharedDatabaseTest.j` asks of two stacks in
   one page. `Examples/Bulletin` is that as an application: two stacks,
   a board each, a save by one reaching the other through the history,
   the log in a window of its own; `Examples/Bulletin/check.js` uses it
   in a Chromium without a window, in two tabs.
7. **AppKit** (done):
   `CPObjectController` and `CPArrayController` with an entity
   (`CoreData/CPObjectController+CoreData.j`,
   `CPArrayController+CoreData.j`, imported with
   `<CoreData/CoreDataAppKit.j>`; `CoreData.j` stays Foundation's only
   and runs under Node). They are categories on AppKit's classes, with
   what is added to AppKit's own methods wrapped around them, so that a
   XIB's own controllers are the ones that work. The behaviour is that of
   GNUstep's controllers as FreeCoreData uses them (gnustep-patches,
   `libs-gui/controller-entity-mode`, checked there against AppKit), and
   `Tests/CDControllerEntityTest.j` follows that patch's test, under Node
   with AppKit loaded. nib2cib needed nothing: it reads `mode="entity"`,
   `entityName`, `usesLazyFetching` and the `managedObjectContext`
   binding already (`Tests/Fixtures/EntityControllers.xib` and its cib).
   `Examples/Notes` is the demonstration: a XIB's window and two array
   controllers with their entities, tables and fields bound to them, a
   compiled model found through the bundle, generated classes, the
   IndexedDB store through a container, undo. `Examples/Notes/check.js`
   uses it in a Chromium without a window (controllers fetched, folders
   and notes added, renamed, searched, removed and brought back by undo,
   the page loaded again and everything still there). The fetched results
   controller (`CPFetchedResultsController`, with FreeCoreData's tests of
   it) needs no AppKit: a table's or a collection view's data source is
   its delegate. Not here: one of FreeCoreData's own examples translated.
   `Examples/EmployeeDirectory` is FreeCoreData's example of that name,
   translated (inheritance, a transient property, validation, every kind
   of relationship, a fetched results controller's sections as a table's
   group rows and its delegate's callbacks logged); its `check.js`
   presses every scenario's button. It showed that what the IndexedDB
   store's database calls must turn the run loop, or a table reloaded in
   a store's completion handler waits for the next event.
   `Examples/Staffbook` is FreeCoreData's Staffbook translated, its three
   XIBs with it: a container, an editor in a child context, the three
   batch requests with `mergeChangesFromRemoteContextSave:`, a chart from
   an asynchronous fetch; `Examples/Staffbook/check.js` goes through
   each, and its README lists what differs from the original.
8. **Continuous integration** (`.github/workflows/tests.yml`: Foundation
   built from the fork at `Cappuccino.pin`, then every test file under
   Node; its steps were first run in a clean clone), and the differences listed below kept
   complete.

9. **Migration** (done): `CPMappingModel`, `CPEntityMapping`,
   `CPPropertyMapping`, `CPEntityMigrationPolicy`, `CPMigrationManager`
   and `CPFetchRequestExpression`, with FreeCoreData's
   `MappingModelTests` and `StoreVersioningTests`
   (`Tests/MappingModelTest.j`, `Tests/StoreVersioningTest.j`). A
   mapping model is inferred (lightweight migration), built in code, or
   read compiled (`.cdm`, as an XML property list:
   `Tests/Fixtures/MappingFixture.cdm` is Xcode's). The coordinator
   migrates a store of another model when it is added with
   `CPMigratePersistentStoresAutomaticallyOption` (a description asks
   for it), on both stores that keep data
   (`Tests/CDStoreMigrationTest.j`): from the model a bundle has for the
   store's metadata, or the one the store keeps, and with the mapping
   model a bundle names for the two models
   (`+mappingModelFromBundles:forSourceModel:destinationModel:`, the
   Info.plist's `CPMappingModels`) before one is inferred
   (`Tests/CDModelBundleTest.j`). Still owed: property transforms, and
   mapc's tests, which wait for a mapc.

10. **Composite attributes** (done, FreeCoreData #150-#156):
    `CPCompositeAttributeDescription` and `CDDistance`, with
    FreeCoreData's `NSCompositeAttributeTests`
    (`Tests/CPCompositeAttributeTest.j`, on the JSON store; its tests of
    SQLite's columns, indexes and R-tree are the file store's, not run),
    what the JSON and IndexedDB stores keep of one and a compiled
    model's (`Tests/CDCompositeStoreTest.j`), and what the SQL stores'
    new tests say of every store (`Tests/CDStoreAnswersTest.j`).

## Roles and objects

The roles are Wirfs-Brock's: information holder, structurer, service
provider, coordinator, controller, interfacer. A card is added here with
each main object as it is translated.

### CDRowCache — structurer

- **Knows** the rows read of the objects some context holds, each with
  when it was read, and for a store asked to retain rows, those no
  context holds any longer, in the order they were let go of.
- **Decides** whether a row is fresh enough for the staleness a context
  allows, and which retained rows to forget: beyond the store's limit the
  one let go of first, and any read longer ago than its interval.
- **Does** count the holders of an object ID, take a row read, forget
  one, or a store's.
- **Collaborates with** the coordinator, which owns it; contexts, which
  hold and let go of IDs as they register objects; managed objects,
  which ask it for their row before asking the store.

### CPUUID — information holder

- **Knows** its 16 bytes, as their canonical string.
- **Decides** whether a string is a UUID, whether another UUID is equal,
  and which of two comes first (by the bytes, as `-[NSUUID compare:]`).
- **Does** make a random one.
- **Collaborates with** nobody.

### CPManagedObjectModel — structurer

- **Knows** its entities by name, its configurations, its fetch request
  templates, its version identifiers.
- **Decides** whether it is compatible with a store's metadata (by the
  entities' version hashes).
- **Does** merge models, read those a bundle's Info.plist names, find
  among them the one a store was made with, copy itself deeply (through a
  keyed archive).
- **Collaborates with** CPEntityDescription.

### CPEntityDescription — structurer

- **Knows** its name, class name, properties (own and inherited, in the
  order given), sub- and superentities, indexes, uniqueness constraints,
  and whether it is in use.
- **Decides** its version hash, whether it is a kind of another entity,
  which property an accessor's selector stands for, whether a property is
  indexed, which properties its class sets with a setter of its own.
- **Does** install the generated accessors on its class, refuse changes
  once in use, find an entity and make an object of it for a context.
- **Collaborates with** CPPropertyDescription and its subclasses,
  CPFetchIndexDescription, CPManagedObjectModel.

### CPPropertyDescription and its subclasses — information holders

- **Know** their name, entity, optionality, transience, validation
  predicates; an attribute its type, default and transformer; a
  relationship its destination, inverse, counts and delete rule.
- **Decide** their version hash; a relationship whether it is to-many; an
  attribute how a transformable value becomes data and back.
- **Collaborate with** their entity, which they tell of a new name.

### CPCompositeAttributeDescription — information holder

- **Knows** its elements: attribute descriptions, composites among them,
  which belong to no entity. Its type is `CPCompositeAttributeType`, its
  value a dictionary of the elements' values by their names, nil when it
  has none.
- **Decides** that its default is a dictionary and nothing else, and its
  version hash, which the elements' hashes are part of.
- **Collaborates with** its elements; `CPMappingModel`, which maps it an
  element at a time by key path (`location.latitude`), and
  `CPEntityMigrationPolicy`, which puts the elements together again;
  `CPFetchIndexElementDescription`, which refuses it and takes an element
  of it by key path (`+cd_indexElementWithKeyPath:ofComposite:collationType:`,
  FreeCoreData's own); a store, which keeps it.

### CDDistance — service provider

- **Knows** the Earth's mean radius and the name of the function an
  expression has (`cd_distanceToLatitude:longitude:`).
- **Does** the distance in metres between two points given in degrees
  (`CDDistanceBetween`, the haversine formula), the expression for the
  distance of a composite with a latitude and a longitude from a point
  (`CDDistanceExpression`), and, of a dictionary, its distance to a point
  (a category of `CPDictionary`, which a predicate or an expression
  description evaluates).
- **Collaborates with** `CPExpression`; the context, which sorts a
  dictionary request by an expression description's name once the rows
  exist.

### CPFetchRequest — information holder

- **Knows** what to fetch: entity (or its name until a context resolves
  it), predicate, sort descriptors, limits, result type, what to prefetch.
- **Decides** that a dictionary request does not include pending changes.

### CDValueMap — structurer

- **Knows** values by a key that is an object ID, a reference object or
  any object: what FreeCoreData keeps in an `NSDictionary` or an
  `NSMapTable` keyed by something other than a string, which a
  `CPDictionary` cannot be.
- **Decides** when two keys are one (`CDValueMapKey`): strings and numbers
  by their value, objects by their `UID`.

### CPManagedObjectID — information holder

- **Knows** its entity, its store and its reference object, and whether it
  is temporary.
- **Decides** its identity: a permanent ID's `UID` is made of its store,
  entity and reference, so equal IDs are one key; a temporary one is
  itself. Its URI representation, and reading one back, are its own and
  the coordinator's.

### CPPersistentStore and its subclasses — service providers

- `CPAtomicStore` **knows** its cache nodes by object ID and gives an
  entity's reference objects their IDs; `CPInMemoryPersistentStore`
  numbers its references. `CPIncrementalStore` **does** what the context
  asks through requests and answers with `CPIncrementalStoreNode`s.
- A store **decides** what its metadata is and whether it may be destroyed
  or replaced at a URL.

### CPPersistentStoreCoordinator — coordinator

- **Knows** the model, the stores and the store classes registered by
  type.
- **Decides** whether a store's model is the coordinator's, whether one
  that is not is refused or migrated (the options it is added with), and
  which store serves an object.
- **Does** the migration of such a store in place: the model it was
  written with looked for in the bundles and then asked of its class, a
  mapping model looked for in the bundles and then inferred, a
  `CPMigrationManager` set to work, and the store's class told to put
  the result in the store's place, or to forget it.
- **Collaborates with** the stores and their classes, the contexts that
  save through it, `CPMappingModel`, `CPMigrationManager`.

### CPManagedObject — information holder

- **Knows** its ID, context, committed and changed values, and whether it
  is a fault, inserted, updated or deleted.
- **Decides** what a value is by key (relationships are kept by ID and
  answered as objects), what is valid (`validate<Key>:error:`, the
  property's rules), and how an inverse is kept in step, whether the
  setter is generated or the class's own.
- **Collaborates with** its entity for accessors and its context for
  faulting and change tracking.

### CPManagedObjectContext — coordinator

- **Knows** its registered, inserted, updated and deleted objects, its
  parent or coordinator, its undo manager and merge policy.
- **Decides** what a fetch answers once pending changes are laid over the
  store's rows, what a save writes and in what order, what conflicts and
  how the merge policy settles it, what a delete propagates to.
- **Does** fetching, saving, rollback, refresh, merging of other contexts'
  saves, undo and redo, nested saves into a parent.

### CDSaveInFlight — information holder

- **Knows** the changes a save gave its store to write, as they stood
  then; which keys of those objects have been changed since; whether the
  context was rolled back or reset meanwhile.
- **Decides** whether an object is one the save writes.
- **Collaborates with** the context, which tells it of every change while
  it waits and, when the store answers, closes its books on those changes
  and no others (`-_writeSaveInFlight:error:`).

### CPObjectController and CPArrayController, with an entity — controllers

- **Know** their entity's name, fetch predicate and context, whether a
  fetch is awaited and why the last one failed; and, as ever, their
  content, and an array controller its arrangement and selection.
- **Decide** which of the objects a context tells of belong in the
  content: those of the entity or a subentity that the fetch predicate
  accepts and that are not deleted; and that content which is bound is
  its owner's, neither followed nor deleted unless the binding says so.
- **Do** fetching (at once, or through an asynchronous fetch when a store
  takes its time), inserting a new object for `add:` and `insert:`,
  deleting what is removed, following the context once they have fetched.
- **Collaborate with** the context, `CPFetchRequest`,
  `CPAsynchronousFetchRequest`, the views bound to them. Nothing of the
  application's is decided there: in `Examples/Notes` which notes a list
  is of is `NTNote`'s predicate, and a note is made by its folder.

### CDIndexedDBPersistentStore — service provider

- **Knows** the database its URL names, once the class has opened and
  read it, and which nodes were added, updated or removed since its last
  save.
  When it tracks history, its transactions too: each one's number, time,
  author and context name, and its changes (the object, the kind of
  change, the properties updated, a deleted object's tombstone), and how
  far the numbers have got. Then it shares its database with the other
  stacks on it, and knows which of its transactions the database has,
  which are still to be written, how far the database's numbers had got
  when it last looked, and which rows it is itself still writing.
- **Decides** nothing of the objects a context saves: it is the JSON
  store with its document kept as records, one an object. It does decide
  which nodes a batch request is of (its entity, its
  predicate over the node's attributes), whether a history token has
  expired (it names a transaction older than the oldest there is), which
  transactions and changes a history request asks for. Of a shared
  database it decides, inside its write's own transaction of the
  database's, the numbers its transactions have there: after the
  database's last, whoever wrote that. And what a token means that names
  a number given before that was known.
- **Does** read the database whole before there is a store (the class's
  `+_prepareStoreAtURL:options:completionHandler:`, which the coordinator
  calls for a description), refuse to load without that, and on a save
  write the changed records, delete the removed ones and write the header
  in one transaction, telling by notification whether it reached the
  database. A batch request it does on its nodes, sweeping what referred
  to a node that is gone, and writes the same way; a save and a batch
  request it records as a transaction, written with what it records.
  After a migration it adopts the source store's history: the
  transactions copied with their changes renamed, its own of the
  migration dropped, and one that marks the migration added.
  With a history it rings the database's doorbell when a write is in the
  database, and when it hears the bell it reads what it has not got -
  the transactions, and the rows they changed - makes its nodes and its
  history current in one event, and posts the notification of a remote
  change.
- **Collaborates with** the coordinator, IndexedDB, the notification
  centre; the context, which tells it whose save it is about to write
  and hands it the requests that are neither fetches nor saves; the
  page's other stores on the database, which it tells directly, and the
  origin's other pages, through a `BroadcastChannel`.

### CPBatchInsertRequest, CPBatchUpdateRequest, CPBatchDeleteRequest — information holders

- **Know** what to change in a store without a context: the entity and
  the rows (or the function that gives them) to insert; the entity, the
  predicate and the values to set; the fetch request, or the object IDs,
  of what to delete; and what the result is to carry.
- **Collaborate with** `CPBatchInsertResult`, `CPBatchUpdateResult`,
  `CPBatchDeleteResult`, which hold a status, a count or the object IDs.

### CPPersistentHistoryChangeRequest — information holder

- **Knows** whether history is to be fetched or purged, its anchor (a
  date, a token or a transaction's number), an optional fetch request
  over the Transaction or the Change entity, and the result's shape.
- **Collaborates with** the store that answers it with a
  `CPPersistentHistoryResult`.

### CPPersistentHistoryTransaction and CPPersistentHistoryChange — information holders

- **Know** one recorded save or batch request (number, time, author,
  context name, store, changes) and one change of it (the object's ID,
  insert, update or delete, the updated properties, the tombstone).
- **Decide** the entity a history fetch request is built on, and how a
  transaction is told to a context
  (`-objectIDNotification`, which
  `-mergeChangesFromContextDidSaveNotification:` takes); a change how a
  tombstone is kept by a store (a keyed archive).
- **Do** make themselves for a store outside the framework
  (`+transactionWithNumber:…`, `+changeWithID:…`).

### CPPersistentHistoryToken — information holder

- **Knows** a transaction number for each store's identifier.
- **Decides** whether another token is equal; archives itself.

### CPPersistentContainer — coordinator

- **Knows** its name, model, coordinator, view context and the
  descriptions of its stores.
- **Decides** where a store is that nobody placed: under its name; and
  which model is its own: the one of its name in the main bundle, else
  the bundle's models merged.
- **Does** have each described store added, and make contexts for work
  apart from the view's.
- **Collaborates with** the coordinator, `CPPersistentStoreDescription`
  (an information holder: a store's type, URL, options, and whether it is
  added later).

### CDJSONPersistentStore — service provider

- **Knows** its document: the store's UUID and metadata, the next
  reference, and every object's values, a relationship by entity and
  reference.
- **Decides** how a value is written where JSON has no form for it - a
  composite attribute's an element at a time, each as an attribute of
  its type is (`{"$composite": {...}}`), a dictionary with no element's
  value as no value - and where the document is kept: local storage under the store's URL, or the
  file of a file URL under Node.
- **Does** reading it whole when added and writing it whole at a save.
  Its class answers for a store that is not open: its metadata, the
  model it was written with, where a migration of it writes, and that
  put in its place.

### CDModelUnarchiver — interfacer

- **Knows** how `NSKeyedArchiver` wrote Foundation's objects (arrays,
  dictionaries, sets, dates, URLs, UUIDs, decimal numbers, sort
  descriptors, predicates and expressions), also under a class name of
  macOS's own whose superclass is one of them (`NSDecimalNumberPlaceholder`,
  `Tests/CDArchivedDecimalNumberTest.j`), and which Cappuccino class stands
  for a class of the model's.
- **Does** the reading of a compiled model's archive into Cappuccino's
  objects; the model's own classes decode themselves from the keys their
  FreeCoreData classes wrote.
- **Collaborates with** `CPKeyedUnarchiver`, whose delegate it is.

### CPFetchedResultsController — coordinator

- **Knows** its fetch request, context, section key path and delegate;
  the objects its fetch found, in the request's order, and their
  sections (`CPFetchedResultsSection`, an information holder: a name, an
  index title, its objects).
- **Decides** whether a changed object belongs to its fetch (the
  request's entity and predicate), where it stands (the sort
  descriptors), which section it is in (runs of one name), a section's
  index title unless the delegate has one, and what each change of the
  context comes to: an insertion, a deletion, a move or an update, of an
  object or of a section.
- **Does** the fetch, and follow the context's changes from then on
  until told to stop, telling its delegate of each once it is in its new
  state.
- **Collaborates with** the context (its fetch, its
  objects-did-change notification), the fetch request, its delegate.

### CDBatchFaultingArray — structurer

- **Knows** the IDs a fetch with a batch size found, in order, its
  context, store and request, and the objects of the batches read so
  far.
- **Decides** which batch an index is in, and where an object is by its
  ID, without reading a batch.
- **Does** register a batch's objects in the context when one of them is
  first asked for, have their rows read in one go, and have the context
  apply the request's options to that batch.
- **Collaborates with** the context, which makes it of a store's answer
  and finalizes its batches; the store, through the context's prefetch.

### CPFetchRequestExpression — service provider

- **Knows** the expression that answers a fetch request, the one that
  answers a context, and whether only the count is asked for.
- **Decides** whether it is equal to another, and how it is written
  (`FETCH(request, context, NO)`).
- **Does** evaluate both and answer with what the context fetches, or
  counts.
- **Collaborates with** `CPExpression`, whose subclass it is, the
  context and the fetch request.

### CPMappingModel — structurer

- **Knows** its entity mappings, in the order they are migrated, and by
  name.
- **Decides** what the mapping between two models is when nobody wrote
  one (`+inferredMappingModelForSourceModel:destinationModel:error:`):
  which entity was which (renaming identifiers), which is added, removed,
  copied or transformed, how each property is read from the source, and
  what it will not infer (data moved out of external storage).
- **Does** read a compiled mapping model, archive itself, and find
  among the mapping models the bundles name the one whose entity
  mappings have the version hashes of two models.
- **Collaborates with** `CPEntityMapping`, `CPPropertyMapping`, the two
  models, `CDModelUnarchiver`.

### CPEntityMapping, CPPropertyMapping — information holders

- An entity mapping **knows** its name, its kind, the source and
  destination entities by name and version hash, its attribute and
  relationship mappings, the expression that says which source objects it
  takes, the class of its policy, its user info; and **decides** its name
  when nobody gave it one.
- A property mapping **knows** the destination property it fills and the
  expression that gives its value.

### CPEntityMigrationPolicy — service provider

- **Decides** how one source object becomes destination objects and how
  their relationships are filled: by default one object of the mapping's
  destination entity, each attribute its mapping's expression (or the
  source's of that name), each relationship what the expression answers
  or the source's related objects carried over. A subclass named by a
  mapping decides otherwise.
- **Collaborates with** the manager, which calls it at each stage and
  keeps what it associates.

### CPMigrationManager — coordinator

- **Knows** the two models, the mapping model, a coordinator and a
  context at each end, which destination object was made of which source
  object under which mapping, its progress, and whether it was cancelled.
- **Decides** the order of a migration: every mapping's objects made,
  then every mapping's relationships, validation, the source's metadata
  and UUID carried over, one save.
- **Does** the requests and the look-ups a mapping's expressions ask of
  `$manager`, and after the save hand the destination store what the
  source's history needs to follow the objects: which entity became
  which, and which object which.
- **Collaborates with** the policies, the two coordinators, the stores'
  classes (which empty the destination).

### CPOrderedSet — structurer

- **Knows** its members in order, each once: the value of an ordered
  to-many. Foundation's in name; Cappuccino has none.

## Differences from FreeCoreData

- `CPUUID` answers `UID` with its string, so that equal UUIDs are one
  member of a `CPSet`.
- One generated getter and one setter, where FreeCoreData has a pair for
  every scalar type: JavaScript has one kind of value.
- A version hash's class-name component is FreeCoreData's (`NS…`), so the
  hash is the same on both.
- An entity's selector map is a plain object and is changed in place:
  there is one thread, so nothing is copied or locked.
- A relationship's to-many placeholder is made without atomics.
- `CDValueMap` stands where FreeCoreData keys a dictionary or a map table
  by an object; rows are plain `CPMutableDictionary`s, not compact rows.
- A context holds its objects strongly: there is no weak registration and
  no retain policy to choose. The tests about what is let go are not run.
- One thread: the coordinator's lock does nothing, `-performBlockAndWait:`
  runs its block in place, `-performBlock:` leaves it on the run loop (a
  timeout turns the loop when no event does), and pending changes are
  processed by a perform on the main run loop.
- Each generated accessor is a function of its own, marked as generated:
  in Objective-J a method is its function, so one function cannot serve
  two selectors. A relationship's custom setter is wrapped by putting the
  wrapper in the class's method table.
- Validating an object for a save does not read a relationship that was
  neither read nor changed when its store takes its time: reading would
  ask the store for it, and it is as the store has it.
- Validation calls `validate<Key>:error:` itself: Cappuccino's key-value
  coding has no `-validateValue:forKey:error:`. A managed object answers
  NO to `+accessInstanceVariablesDirectly`.
- `-executeRequest:error:` takes a fetch request too. A batch or history
  request goes to the first affected store if it is an incremental one,
  as in FreeCoreData, or any other that implements
  `-executeRequest:withContext:error:`: the store that stands for SQLite
  here, `CDIndexedDBPersistentStore`, is an atomic store.
- That store does a batch request on its nodes. A batch update's or
  delete's predicate is evaluated against a node's attributes only
  (FreeCoreData does the same with one it cannot put in SQL; here that is
  every predicate, so a relationship reads as nil to it). A batch delete takes the deleted
  nodes out of the relationships that held them, where SQLite's deletes
  the join rows. A derived attribute of a batch-inserted row is not
  worked out. The answer comes before the database has the change, as a
  save's does.
- History is kept in the IndexedDB database beside the store's header, a
  record a transaction, read whole with the store and written with the
  save or batch request it records. A transaction's `processID` is
  Node's process, or "0" in a page; a tombstone is a Cappuccino keyed
  archive. An atomic store's `-save:` is not given the context, so the
  context tells the store first whose save it is
  (`-_willSaveChangesOfContext:`).
- A database is shared by the stores that keep a history on it, as a
  SQLite file is by Core Data's stacks: another coordinator's store in
  the page, and the stores of the origin's other pages (two tabs). The
  core stays synchronous, so what SQLite does at once is done at the
  edge and later. Each store has its own nodes and its own copy of the
  history. When a write is in the database its store rings the
  database's doorbell - the page's other stores are told directly, other
  pages through a `BroadcastChannel` (where there is none, and under
  Node, the page's own stores still hear each other) - and a store that
  hears it reads, in one transaction of the database's, the transactions
  it has not got and the rows they changed; then it posts
  `CPPersistentStoreRemoteChangeNotification`, if it was added with the
  option, with its own coordinator as the object. So a stack is told of
  its own save at once and of another's when it can read it, and a
  history fetch then answers at once, as ever. FreeCoreData's test of
  two stacks on one file waits for that where SQLite's has nothing to
  wait for. What a context had read of a changed row it reads again when
  the history is merged into it, as with Core Data.
- A transaction's number is given at once, after the last the store
  knows, and is the database's only when the write's own transaction of
  the database's has run: that reads the header first - one write at a
  time has the database, whichever page it is of - and if another stack
  has written since the store last looked, it reads what that wrote and
  numbers its own unwritten transactions, and their changes, after the
  database's last. No number is two transactions' in the database, and
  they stand there in the order they were written; but a transaction
  fetched between a save and its write may show a number that changes,
  and so may a token taken then. The numbers that were given and then
  changed are kept in the header (`historyRenumbered`), and a token
  within them reads as standing before the first: its holder is told
  again of a transaction it has seen rather than not at all of the other
  stack's. Core Data's numbers never change, SQLite giving them inside
  the save.
- An object's reference in a store that keeps a history ends in the
  store's own tag (`z12_k3x9q2a`): two stacks give references at the
  same time, at once and for good, and cannot ask each other. The first
  stack to open an empty database with the option writes the store's
  UUID there, so that every stack's object IDs and tokens are one
  store's; a store alone on its database writes it at its first save.
  `-[CPManagedObjectID UID]` names the store by its identifier, as
  `-isEqual:` does, so that an ID another coordinator gave finds the
  object here.
- Not shared: a store added without `CPPersistentHistoryTrackingKey`
  neither rings nor reads, and two of those on a database still do not
  see each other's saves. When two stacks change one object, the row
  written last is the row. A transaction purged before another stack
  read it has that stack read every row again, with no history to say
  what changed. A migration is of a database no other stack has open,
  and so is destroying a store. A store taken from its coordinator hears
  nothing more; one whose coordinator is merely dropped goes on reading.
- External binary data stays with its object: an attribute's
  `allowsExternalBinaryDataStorage` is kept, archived and part of its
  version hash, and no store acts on it. `CDExternalDataStore` and
  `CDExternalDataStoreOption` are not translated.
- `-refreshAllObjects` is Apple's and FreeCoreData has none: every
  registered object is refreshed, its changes kept.
- `-[CPManagedObject _awaitsRow]` and `-_awaitsRelationshipForKey:` say
  whether what reads as empty is still on its way from a store that
  takes its time.
- A context's save is in two halves (`-_coordinatorLocked_prepareSave:`,
  what is decided before anything is written, and
  `-_coordinatorLocked_writeSave:`), one method in FreeCoreData.
  `-saveWithCompletionHandler:` runs the first, has the stores that take
  their time prepare, and runs the second when they answer; what was
  changed in the context meanwhile is put aside for it and is pending
  after. Not kept across such a save: a deletion undone while its save
  was waiting (the object is deleted), and the undo of what was saved
  meanwhile is as after any save.
- `-[CPManagedObjectContext executeRequest:completionHandler:]` is the
  port's: a batch or a history request of a store that takes its time is
  prepared by the store, then executed as ever, and the handler has the
  result or the error. Core Data has only `-executeRequest:error:` for
  them, which is to answer at once.
- A store that takes its time answers nil for a row or a relationship it
  has not read. The object is then a fault that reads as empty, and
  wakes (`-awakeFromFetch`) when the row arrives; its observers are told
  of every property then, and the context tells of it as refreshed.
  After a save, such a store may have to ask for a relationship again
  (ODataKit's forgets them all, as a save may move members): until it
  answers, the relationship is as it was saved, not empty, and what the
  store answers stands from then on. Members added to a to-many or taken
  out of it meanwhile stay added and taken out. A
  to-many not yet here is empty, so a delete rule applies to the members
  that have arrived. A child context reads through its parent and is not
  told when the parent's row arrives. `-save:`, `-executeFetchRequest:`
  and `-existingObjectWithID:` do not wait: they are answered from what
  the store has read, or refused by it.
- The store kept in a file is the JSON store, and FreeCoreData's suites
  written for SQLite run on it. Like FreeCoreData's atomic stores it keeps
  an object's transient values in its node until the store is opened
  again.
- A relationship's members are told apart by their keys
  (`CDDistinctMembers`, `CPOrderedSet`'s index), where FreeCoreData
  searches an array: in JavaScript that search made every addition to an
  ordered to-many as slow as the relationship is long, squared.
- The IndexedDB store's `-save:` answers before its changes are in the
  database: IndexedDB answers later, and a save cannot wait. A failure
  to write is a notification, with the store in memory then ahead of the
  database. Added with `-addPersistentStoreWithType:...` it is refused,
  unless its database was read before; a description adds it. Two
  coordinators on one database see each other's saves when their stores
  keep a history, and not otherwise (above).
- A container's default store is the IndexedDB one where there is
  IndexedDB (the JSON one under Node), at `coredata://stores/<name>`:
  there are no directories and no SQLite.
- A bundle's models are those its Info.plist names under
  `CPManagedObjectModels` (resource names such as `Notes.momd`, or one
  name): a Cappuccino bundle is a URL that knows its Info.plist and
  cannot list its resources, where FreeCoreData asks the bundle for every
  `.mom` and `.momd`. The versions of a `.momd` that
  `+mergedModelFromBundles:forStoreMetadata:` tries are those its
  `VersionInfo.plist` has hashes of. Its compiled mapping models are
  named the same way, under `CPMappingModels` (`OneToTwo.cdm`), and
  `+[CPMappingModel mappingModelFromBundles:forSourceModel:destinationModel:]`
  goes through those where FreeCoreData's goes through every `.cdm`. As
  there, a mapping model is told by its entity mappings' version hashes,
  which are FreeCoreData's and not Apple's: one Xcode compiled is not
  found (it is read and given to a `CPMigrationManager`), one written
  with the hashes worked out here is. A bundle that was not loaded has its
  Info.plist read with a synchronous request, as a model is. A container
  given a name asks a bundle that names no models for `<name>.momd` and
  `<name>.mom`, and is refused when there is neither, where FreeCoreData's
  would have the empty model that merging nothing gives.
- The controllers' entity mode is in categories on AppKit's
  `CPObjectController` and `CPArrayController`
  (`<CoreData/CoreDataAppKit.j>`), where GNUstep has it in AppKit itself;
  what a category cannot hold as an instance variable is a property of
  the object. Port only: with a store that takes its time
  `-fetchWithRequest:merge:error:` answers YES when the fetch is begun
  and the content comes later (`-isFetching`, `-fetchError`); a
  controller that prepares its content fetches when it is given a
  context, because a browser's context is often there only after the cib
  is loaded; a binding's `CPDeletesObjectsOnRemoveBindingsOption` has
  removed objects of bound content deleted; updated members are arranged
  again when the controller `automaticallyRearrangesObjects`; and an
  object the context tells of as updated after it was deleted (its
  relationships emptied by the deletion, at the save too) is not taken
  in. `add:` is done at once, as Cappuccino's is, not on the next pass of
  the run loop. `usesLazyFetching` is AppKit's own property, read from
  the cib and kept, and changes nothing, as in GNUstep's controllers
  (the patch does nothing with it either). A fetch read in batches
  (`fetchBatchSize`, `CDBatchFaultingArray`) would not make it mean
  more: the controller arranges what it fetched, which reads every
  batch, and the stores a page has (IndexedDB, JSON, memory) are atomic
  and never read in batches.
- An entity whose class a compiled model names `NSManagedObject` is of
  the default class, `CPManagedObject`: FreeCoreData's momc writes the
  name the model's source has, where Xcode's leaves it out.
- A derived attribute's version hash is made of its expression's
  description, as in FreeCoreData, and so is Cappuccino's wording of it:
  such an entity's hash is not the one FreeCoreData works out (the hash
  of every other entity is, byte for byte).
- A model archived here is a Cappuccino keyed archive with FreeCoreData's
  keys. A compiled model is momc's keyed archive as an XML property list,
  not the binary one: Cappuccino reads no binary property list. A bundle
  is told by its `.momd` name and must have its `VersionInfo.plist`:
  there is no listing a directory, nor asking what a URL holds.
- A model is read with a synchronous request, as everything in the core
  is synchronous.
- Subquery, set and conditional expressions in a compiled model are not
  read yet (`CDModelUnarchiver` knows the forms FreeCoreData's tests and
  fixtures use).

- A composite attribute is kept by every store, as FreeCoreData's are:
  the in-memory store keeps the dictionary, and the JSON and IndexedDB
  stores keep what FreeCoreData's SQLite store keeps in a column an
  element (`CDJSONPersistentStore.j`): the elements that have a value,
  each as its type is kept, composites within too. What is no element is
  not kept, and a dictionary without an element's value reads back as
  nil. `-attributeValueClassName` is `CPDictionary`. There are no
  columns, no R-tree and no SQL, so FreeCoreData's tests of those are
  not run, an index of elements is kept in the model and builds nothing,
  and a distance (`CDDistance.j`) is always the dictionary's method. Its
  version hash is FreeCoreData's on GNUstep, byte for byte
  (`Tests/Fixtures/FCD/CompositeFixture.momd`): an element's hash goes
  into it as gnustep-base describes data, `<xxxxxxxx xxxxxxxx ...>`.
- Every store answers a predicate in memory, so one answers as
  FreeCoreData's atomic stores do where its SQLite store answers as SQL
  does: `NOT (location.latitude < 47)` holds for an object without a
  location (nil < 47 is false, not unknown). Text is ordered and
  compared by `-[CPString compare:]`, which is by code point, as
  FreeCoreData's SQL stores order it - and not as Apple's `-compare:`
  orders it in memory, which decomposes first (é before f).
- A compiled model's bundle whose `VersionInfo.plist` names no current
  version (Xcode's momc names none for a model of one version) is read
  as its first version by name, of those the info has hashes of.
- `CPFetchedResultsController` has `-stopObserving`, which does what
  FreeCoreData's `-dealloc` does: nothing is deallocated here and the
  notification centre holds its observers, so a controller that has
  fetched follows its context, and is kept, until it is told to stop. Its
  lookup tables are `CDValueMap`s, keyed by the object.
- `CDBatchFaultingArray` is a JavaScript array of its class
  (a subclass of `_CPJavaScriptArray`), not an array class of its own
  with a C array behind it: an array is read as JavaScript's here
  (`found[15]`, `.length`, Foundation's methods over both). A member is
  a property that reads its batch when first asked for and is a plain
  member after; `-count` and `-objectAtIndex:` are the superclass's. A
  copy of it, and any method of Foundation's that goes over the members
  (`-indexOfObjectIdenticalTo:`, an enumerator), reads every batch. As
  in FreeCoreData only a store that reads many rows in one go
  (`-_rowsForObjectIDs:`, `-_writeGeneration`) is read in batches: an
  atomic store's fetch, and one with changes pending, registers every
  object at once. FreeCoreData's tests of batches therefore run on such
  a store (`Tests/CDRowCacheTestStore.j`), not on the JSON store the
  rest of their suite runs on.
- `CPFetchRequestExpression` is the expression, where FreeCoreData's is
  the name Core Data gives to one Foundation makes
  (`+[NSExpression expressionForFetch:context:countOnly:]`, GNUstep's):
  Cappuccino's Foundation has none. It evaluates, compares, describes
  and archives itself with Core Data's keys, so a compiled mapping
  model's is read. `FETCH(...)` is not read in a predicate's format: one
  is made with `+expressionForFetch:context:countOnly:`.
- A store keeps the model it was written with (the JSON document's and
  the IndexedDB header's `model`, the model's keyed archive), as
  FreeCoreData's SQLite store does and its XML store does not. An
  automatic migration looks for the model to migrate from in the main
  bundle first (`+mergedModelFromBundles:forStoreMetadata:`), as
  FreeCoreData's does, and then asks the store's class for the one it
  keeps; and for a mapping model in the main bundle before it infers
  one. Both are found only if the Info.plist names them. A store written
  before the model was kept, whose model no bundle has, is refused
  (`CPMigrationMissingSourceModelError`) until it has been opened with
  its own model and saved.
- `CPData` is archived by Foundation (the fork's), by its raw string: a
  mapping model's version hashes are data. An archive written when this
  framework archived data itself, by its bytes in base64 under
  `CP.base64`, is still read (`CoreData/CoreDataUtilities.j`).
- What FreeCoreData's migration does with the file manager a store's
  class does (`CDJSONPersistentStore.j`): `+_emptyStoreAtURL:options:`
  before a manager writes into a destination,
  `+_migrationDestinationURLForStoreAtURL:`,
  `+_replaceStoreAtURL:withMigratedStoreAtURL:error:` and
  `+_abandonMigrationOfStoreAtURL:toURL:` for the coordinator. A store
  class without them is not migrated in place.
- The IndexedDB store is migrated into memory (a connection with no
  database) and its database given the result in one transaction, which
  like a save's ends after the store was added: the class posts the
  store's two notifications for it. A migration that fails lets go of
  the database's connection, so the store is read again before it is
  added. A `CPMigrationManager` used directly on IndexedDB stores wants
  both databases read first (`+_prepareStoreAtURL:...`).
- A compiled mapping model is its keyed archive as an XML property list
  (`plutil -convert xml1`), as a compiled model is.
- Persistent history is carried through a migration between two IndexedDB
  stores, as FreeCoreData's is between two SQLite stores. The destination
  adopts it from the source store itself, still open in the manager's
  source coordinator (`-_adoptHistoryOfStore:...`), where SQLite's
  attaches the source's file by its URL; and a change's object is told by
  its reference object, which the manager maps from source to
  destination, where SQLite's maps primary keys. The history a migration
  in place wrote into memory goes to the database with the migrated
  records, in the one transaction.

## What is owed by Cappuccino

Fixes to Cappuccino live in a fork, `github.com/ashalkhakov/cappuccino`:
a branch a fix off upstream's `main`, written to be sent upstream, and
`patched`, which is `main` with all of them merged. Its `PATCHES.md` has
the list and the state of each. `Cappuccino.pin` here names the commit of
`patched` this repository is tested with, and
`Scripts/use-local-foundation.sh` builds Foundation from it. When a fix is
in a Cappuccino release the pin and the script go.

What this framework needs from there today: in `CPPredicate`, `.@count`
in a format, BETWEEN including its bounds, `==[c]`, SUBQUERY evaluating
its predicate with the outer object, `+[CPExpression
expressionWithFormat:]`; `-[CPData isEqual:]` by the bytes; a
`CPKeyedArchiver` answering `-allowsKeyedCoding`. Each was checked against
Apple's Foundation or its documentation. And a `CPSet` that does not
compare an absent object with every member when the object's `UID` tells
whether it is equal to another (it has a `UID` of its own, or
`CPObject`'s `-isEqual:`): without it every insertion into a context
cost as much as the context held, and 2500 objects inserted and related
took 11 seconds, not half of one. And, found here and fixed there since:
`-[CPEnumerator allObjects]` for an enumerator that has only
`-nextObject`; the archiving of `CPData`; the archiving of a built-in
function's expression, whose operand is the class `CPPredicateUtilities`
(a constant that is a class is archived by its name); and the functions
`uppercase:` and `lowercase:`, which this framework no longer adds
(`canonical:` it still does, in
`CoreData/CPDerivedAttributeDescription.j`).

The pin also carries what the OData client (`../ODataKit-Cappuccino`)
needs: requests that copy with their own headers and have a timeout,
predicate formats that keep a dotted key path and a collection operator
whole, MATCHES matching the whole string, `-[CPNumber decimalValue]`,
numeric string comparison, `-[CPURL query]`, functions that compute with
a `CPDecimalNumber`'s value, LIKE as NSPredicate reads it, a decimal
equal to a plain number of its value, 0 - 0 among decimals that is 0,
not a negative zero ordered below 0 (found by ORMKit-Cappuccino),
sorting that asks a sort descriptor to compare, `CPCountedSet` in
`Foundation.j`. The fixes to
`CFDictionary` (the key `__proto__`), `CFData` (empty data) and `CFURL`
(an `@` in a path) do not reach a test run under Node, whose runtime
package has its own copy of those files.

Found with the controllers, and fixed in the fork's AppKit, which does
not reach this repository (it takes AppKit from npm), so the
workarounds stay: `-[CPArrayController add:]` and `-insert:` ask for
`-newObject` only when the controller prepares its content, and for
`-_defaultNewObject` otherwise, so that is the method the entity mode
is wrapped around (with the fix `-newObject` is always asked, and
`CPObjectController`'s asks for `-_defaultNewObject`: the object is
still made once); an array controller's `contentSet` binding copies the
set, so objects added through the controller do not reach a to-many
relationship it is bound to (why Notes fetches a folder's notes with a
predicate). Not fixed there: `automaticallyRearrangesObjects` is kept
and not used.

Found asking the JSON store what FreeCoreData's SQL stores were taught
to answer as memory does (`Tests/CDStoreAnswersTest.j`), and fixed in the
fork, each as Apple's Foundation answers: `ANY`, `ALL` and `NONE` over
nil, which raised, are ANY false and ALL and NONE true, so an optional
attribute that holds an array can be asked inside; `ANY flags == YES`
compares a collection's Boolean members as it compares a Boolean value,
and so do `IN` and `CONTAINS` (`flag IN {NO, YES}` was never true; found
by ODataKit-Cappuccino);
a SUBQUERY over nil is nil, not an empty array (`@count != 0` holds for
it, `== 0` does not); a function expression describes its selector
quoted (`FUNCTION($source, "valueForKey:" , "name")`), which a format
reads back; and `-[CPString compare:]` orders a character past the BMP
by code point, after U+E000-U+FFFF.

Not in the fork yet, and worked around here until they are:
`FETCH(...)` in an expression's format and a fetch expression
(`CoreData/CPFetchRequestExpression.j`, which is Core Data's and stays
here), `CPOrderedSet` (`CoreData/CPOrderedSet.j`), `CPProgress`
(`CoreData/CPProgress.j`, what an asynchronous result has of it), key-value validation
(`-validateValue:forKey:error:`), and the runtime's
`method_setImplementation()`, which changes the method's record but not
the function a message is sent to. The runtime comes from npm, not from
the fork, so a fix there needs the fork's Objective-J built too.

## Risks

- **Predicates.** FreeCoreData leans on `NSExpression`; `CPPredicate` has
  to be shown equal to it, and fixed in Cappuccino where it is not.
- **Collections.** A `CPSet` looks a member up by `UID` and otherwise
  compares with every member, unless its class has a `UID` of its own or
  `CPObject`'s `-isEqual:`: so value classes need a `UID` of their value.
- **Numbers.** JavaScript has one number type: 64-bit integers, decimals
  and dates need rules taken from the attribute's type.
- **Drift.** FreeCoreData moves on; one-to-one names keep its commits
  portable.
