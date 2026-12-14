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
| Fetched results controller, asynchronous fetch, derived and transformable attributes | translated, second pass |
| Threads, locks, queues | one thread: blocks run in place, the end of an event is the run loop's |
| Compact rows, weak registration | plain JavaScript objects, strong references |
| XML store | `CDJSONPersistentStore` (`CDJSONStoreType`): an atomic store that keeps one JSON document in localStorage, or in a file under Node |
| SQLite store | `CDIndexedDBPersistentStore` (`CDIndexedDBStoreType`), the store nobody named a type for: an atomic store read whole from the browser's IndexedDB when it is added, and written, what each save changed, after the save |
| Persistent container, store description | translated; `-[CPPersistentStoreCoordinator addPersistentStoreWithDescription:completionHandler:]` adds a store as FreeCoreData's does, and a store that takes its time when it has answered |
| Mapping model, entity and property mappings, migration policy, migration manager, the fetch request expression, the inferred mapping model, automatic migration when a store is added | translated; a store's model is kept in the store, the one place a migration finds it |
| SQL backends, persistent history, batch requests, external data | not yet |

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
   `Tests/CDGeneratedClassesTest.j` uses what it made. Still owed: the
   bundle methods.
3. **Context on the in-memory store** (done): object IDs, the stores, the
   coordinator, the managed object, the context with saving, undo,
   validation, delete propagation, merging and parent contexts, the merge
   policies. FreeCoreData's suites for them pass, translated by
   `Scripts/translate-tests.sh`. An asynchronous fetch
   (`CPAsynchronousFetchRequest`, Apple's own form of a fetch that
   answers later) runs as a block of the context's. Not here yet:
   persistent history, batch requests, a fetch read in batches.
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
6. **AppKit**: `CPArrayController` and `CPObjectController` with an entity,
   nib2cib's attributes for them, the fetched results controller, one of
   FreeCoreData's examples as the demonstration.
   `Examples/Notes` is a first application: a XIB's window, a compiled
   model, generated classes, the IndexedDB store through a container,
   undo. It was run in Chromium (store opened, notes added, the page
   loaded again, the notes still there).
7. **Continuous integration** (`.github/workflows/tests.yml`: Foundation
   built from the fork at `Cappuccino.pin`, then every test file under
   Node; its steps were first run in a clean clone), and the differences listed below kept
   complete.

8. **Migration** (done): `CPMappingModel`, `CPEntityMapping`,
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
   (`Tests/CDStoreMigrationTest.j`). Still owed: a mapping model of
   one's own found by itself (`+mappingModelFromBundles:...`), property
   transforms, and mapc's tests, which wait for a mapc.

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
- **Does** merge models, copy itself deeply (through a keyed archive).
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
  written with asked of its class, a mapping model inferred, a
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

### CDIndexedDBPersistentStore — service provider

- **Knows** the database its URL names, once the class has opened and
  read it, and which nodes were added, updated or removed since its last
  save.
- **Decides** nothing of the objects: it is the JSON store with its
  document kept as records, one an object.
- **Does** read the database whole before there is a store (the class's
  `+_prepareStoreAtURL:options:completionHandler:`, which the coordinator
  calls for a description), refuse to load without that, and on a save
  write the changed records, delete the removed ones and write the header
  in one transaction, telling by notification whether it reached the
  database.
- **Collaborates with** the coordinator, IndexedDB, the notification
  centre.

### CPPersistentContainer — coordinator

- **Knows** its name, model, coordinator, view context and the
  descriptions of its stores.
- **Decides** where a store is that nobody placed: under its name.
- **Does** have each described store added, and make contexts for work
  apart from the view's.
- **Collaborates with** the coordinator, `CPPersistentStoreDescription`
  (an information holder: a store's type, URL, options, and whether it is
  added later).

### CDJSONPersistentStore — service provider

- **Knows** its document: the store's UUID and metadata, the next
  reference, and every object's values, a relationship by entity and
  reference.
- **Decides** how a value is written where JSON has no form for it, and
  where the document is kept: local storage under the store's URL, or the
  file of a file URL under Node.
- **Does** reading it whole when added and writing it whole at a save.
  Its class answers for a store that is not open: its metadata, the
  model it was written with, where a migration of it writes, and that
  put in its place.

### CDModelUnarchiver — interfacer

- **Knows** how `NSKeyedArchiver` wrote Foundation's objects (arrays,
  dictionaries, sets, dates, URLs, UUIDs, decimal numbers, sort
  descriptors, predicates and expressions) and which Cappuccino class
  stands for a class of the model's.
- **Does** the reading of a compiled model's archive into Cappuccino's
  objects; the model's own classes decode themselves from the keys their
  FreeCoreData classes wrote.
- **Collaborates with** `CPKeyedUnarchiver`, whose delegate it is.

### CPMappingModel — structurer

- **Knows** its entity mappings, in the order they are migrated, and by
  name.
- **Decides** what the mapping between two models is when nobody wrote
  one (`+inferredMappingModelForSourceModel:destinationModel:error:`):
  which entity was which (renaming identifiers), which is added, removed,
  copied or transformed, how each property is read from the source, and
  what it will not infer (data moved out of external storage).
- **Does** read a compiled mapping model, archive itself.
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

### CPFetchRequestExpression — service provider

- **Knows** the expressions that give a fetch request and a context, and
  whether the count is wanted.
- **Does** the fetch when it is evaluated: a mapping's source expression.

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
  `$manager`.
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
- `-executeRequest:error:` takes fetch requests only.
- A context's save is in two halves (`-_coordinatorLocked_prepareSave:`,
  what is decided before anything is written, and
  `-_coordinatorLocked_writeSave:`), one method in FreeCoreData.
  `-saveWithCompletionHandler:` runs the first, has the stores that take
  their time prepare, and runs the second when they answer; what was
  changed in the context meanwhile is put aside for it and is pending
  after. Not kept across such a save: a deletion undone while its save
  was waiting (the object is deleted), and the undo of what was saved
  meanwhile is as after any save.
- A store that takes its time answers nil for a row or a relationship it
  has not read. The object is then a fault that reads as empty, and
  wakes (`-awakeFromFetch`) when the row arrives; its observers are told
  of every property then, and the context tells of it as refreshed. A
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
  coordinators in a page on one database do not see each other's saves,
  as with any atomic store opened twice.
- A container's default store is the IndexedDB one where there is
  IndexedDB (the JSON one under Node), at `coredata://stores/<name>`:
  there are no directories and no SQLite. A model is looked for as
  `<name>.momd` in the main bundle only.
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

- A store keeps the model it was written with (the JSON document's and
  the IndexedDB header's `model`, the model's keyed archive), as
  FreeCoreData's SQLite store does and its XML store does not: it is the
  only place an automatic migration looks for the model to migrate from,
  where FreeCoreData looks through the bundles first. A bundle cannot be
  listed, so `+mergedModelFromBundles:forStoreMetadata:` is not asked and
  `+[CPMappingModel mappingModelFromBundles:...]` finds none: an
  automatic migration is an inferred one, and a mapping model of one's
  own is given to a `CPMigrationManager`. A store written before the
  model was kept is refused (`CPMigrationMissingSourceModelError`) until
  it has been opened with its own model and saved.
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
- `CPFetchRequestExpression` is the expression itself, which in
  FreeCoreData is Foundation's: Cappuccino has none, and its predicate
  format reads no `FETCH(...)`, so one is made with
  `+expressionForFetch:context:countOnly:` or read from an archive.
- A compiled mapping model is its keyed archive as an XML property list
  (`plutil -convert xml1`), as a compiled model is.
- Persistent history is not carried through a migration: there is none.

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
took 11 seconds, not half of one.

The pin also carries what the OData client (`../ODataKit-Cappuccino`)
needs: requests that copy with their own headers and have a timeout,
predicate formats that keep a dotted key path and a collection operator
whole, MATCHES matching the whole string, `-[CPNumber decimalValue]`,
numeric string comparison, `-[CPURL query]`. The fixes to `CFDictionary`
(the key `__proto__`) and `CFData` (empty data) do not reach a test run
under Node, whose runtime package has its own copy of both files.

Not in the fork yet, and worked around here until they are:
`FETCH(...)` in an expression's format and a fetch expression
(`CoreData/CPFetchRequestExpression.j`), `-[CPEnumerator allObjects]`,
which answers nothing for an enumerator that has only `-nextObject`,
`CPOrderedSet` (`CoreData/CPOrderedSet.j`), `CPProgress`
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
