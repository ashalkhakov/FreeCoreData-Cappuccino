# FreeCoreData for Cappuccino

Core Data for [Cappuccino](https://www.cappuccino.dev) applications: a
translation of [FreeCoreData](https://github.com/ashalkhakov/FreeCoreData),
the GNUstep port of Apple's Core Data, into Objective-J.

The model, contexts, the coordinator and the stores are here, with
FreeCoreData's tests translated alongside, and AppKit's object and array
controllers work with an entity. `docs/DESIGN.md` has what is done and
the order of the rest.
[ODataKit for Cappuccino](https://github.com/ashalkhakov/ODataKit-Cappuccino)
is a store over an OData v4 service built on it.

![Notes, the sample application: folders, their notes and a note's text](docs/images/notes.png)

[Examples/Notes](Examples/Notes) is the application in the picture: a
XIB's window and array controllers, each with its entity, the tables and
fields bound to them, a compiled model, generated classes, and the notes
kept in the browser's IndexedDB.

![Bulletin: two boards on one store, and the history between them](docs/images/bulletin.png)

[Examples/Bulletin](Examples/Bulletin) is the persistent history at work:
two stacks on one database, a board each, and what is posted on one
reaching the other - and the same page in another tab - through the
store's transaction log.

![EmployeeDirectory: a fetched results controller's sections and its delegate's log](docs/images/employee-directory.png)

[Examples/EmployeeDirectory](Examples/EmployeeDirectory) is FreeCoreData's
example of that name, translated: entity inheritance, a transient
property, validation, relationships of every kind, and a fetched results
controller whose sections fill a table and whose delegate's callbacks are
logged, with a button a scenario.

![Staffbook: a roster, its editor and a chart](docs/images/staffbook.png)

[Examples/Staffbook](Examples/Staffbook) is FreeCoreData's example of the
same name, translated: a roster through a persistent container, an editor
that is a child context, batch insert, update and delete with the merge
that follows them, and a chart drawn from an asynchronous fetch.

## How it relates to FreeCoreData

Each file in `CoreData/` is the translation of the file of the same name in
FreeCoreData's `CoreData/`, with `CP` for `NS`: the same classes, the same
private methods, the same order. FreeCoreData's behaviour is checked against
Apple's Core Data by its test suite, and that suite is translated along with
the classes, so the chain of authority is Apple, then FreeCoreData, then
this.

Three things differ by design:

- **The core is synchronous, the stores' edge is not.** Local stores answer
  at once, as Core Data's API expects. A remote store is a
  `CPIncrementalStore` over a row cache: its fetches and saves have
  completion handlers, and a fault whose row is not in the cache is empty
  until the row arrives, when it fills and its observers are told.
- **Models are compiled, not parsed in the browser.** FreeCoreData's `momc`
  writes a model the framework loads, with the version hashes worked out,
  and generates the Objective-J classes.
- **One thread.** `performBlock:` runs its block; there are no locks.

## Using it

Compile the model, and put the bundle among the application's resources:

```sh
Scripts/momc-for-cappuccino.sh Model.xcdatamodeld Resources/Model.momd
```

With `MOMC` naming FreeCoreData's momc that is `momc --xml`; without it,
on macOS, Xcode's momc compiles and `plutil` makes its property lists XML.
FreeCoreData's momc also writes the classes of the entities marked for
code generation (Class Definition, Category/Extension), as Xcode does for
Objective-C:

```sh
momc --codegen --objj Model.xcdatamodeld Classes
```

An application imports an entity's `Classes/<Class>+CoreDataProperties.j`,
which imports the class: `<Class>+CoreDataClass.j`, generated once, or the
application's own `<Class>.j` for a Category/Extension entity.

A Cappuccino bundle cannot be asked what its `Resources` hold, so the
application's `Info.plist` names its compiled models:

```xml
<key>CPManagedObjectModels</key>
<array>
    <string>Model.momd</string>
</array>
```

`+[CPManagedObjectModel mergedModelFromBundles:]` reads those (nil: the
main bundle's), `+mergedModelFromBundles:forStoreMetadata:` finds among
them and their versions the one a store was made with, and
`-[CPPersistentContainer initWithName:]` finds the model of its name.

A store added with `CPMigratePersistentStoresAutomaticallyOption` (a
container's are) and written with an older version of the model is
migrated when it is added: from the version the bundle has for it, or
failing that from the model the store itself keeps. The mapping model is
inferred, unless the bundle names one for the two versions, as it names
its models:

```xml
<key>CPMappingModels</key>
<array>
    <string>OneToTwo.cdm</string>
</array>
```

`+[CPMappingModel mappingModelFromBundles:forSourceModel:destinationModel:]`
finds it by the version hashes of its entity mappings, which have to be
FreeCoreData's (as its mapc writes them; Xcode's are Apple's and do not
match). A `.cdm` is the mapping model's keyed archive as an XML property
list (`plutil -convert xml1`), or a Cappuccino keyed archive.

A model is also read by its URL:

```objj
@import <CoreData/CoreData.j>

var model = [[CPManagedObjectModel alloc] initWithContentsOfURL:
        [CPURL URLWithString:[[CPBundle mainBundle] pathForResource:@"Model.momd"]]],
    coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model],
    context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];

[coordinator addPersistentStoreWithType:CPInMemoryStoreType configuration:nil URL:nil options:nil error:nil];
[context setPersistentStoreCoordinator:coordinator];
```

From there it is Core Data: `+[CPEntityDescription
insertNewObjectForEntityForName:inManagedObjectContext:]`, fetch requests
with predicates, `-save:`, undo, child contexts. To keep the objects, use a store the browser
keeps. The one for an application's data is IndexedDB's, which a
container opens:

```objj
var container = [[CPPersistentContainer alloc] initWithName:@"Notes"];   // Notes.momd, by the Info.plist

[container loadPersistentStoresWithCompletionHandler:function(description, error)
{
    // the store is read: [container viewContext] fetches and saves at once
}];
```

An attribute may be a composite (`CPCompositeAttributeDescription`, Xcode's
Composite type): its value is a dictionary of its elements' values,
`location.latitude` is a key path for a predicate and a sort descriptor,
and every store here keeps it. `CDDistanceExpression(@"location", 46.52,
6.63)` is the distance in metres of such a point - a composite with a
latitude and a longitude - from another, to ask in a predicate or to sort
a dictionary request by; it is worked out in memory, there being no SQL
to ask.

`-save:` answers when the objects in memory are saved, and what it
changed is written to the database after it;
`CDIndexedDBStoreDidFailToWriteNotification` says when that could not be
done. Added with `CPPersistentHistoryTrackingKey` the store keeps a
persistent history and shares its database: another coordinator in the
page, or the same application in another tab, reads what this one wrote
and posts `CPPersistentStoreRemoteChangeNotification` (with
`CPPersistentStoreRemoteChangeNotificationPostOptionKey`), after which
its history says what changed. A small store may also be a `CDJSONStoreType` one, added like the
in-memory store with a URL: one JSON document in the browser's local
storage, written whole by each save.

A store whose rows are on a server cannot answer at once, and a browser
cannot wait. With such a store (`CPIncrementalStore.j` says how one is
written) a context fetches and saves with completion handlers, and its
objects fill in when their rows arrive:

```objj
[context executeRequest:[[CPAsynchronousFetchRequest alloc] initWithFetchRequest:request
    completionBlock:function(result)
    {
        // [result finalResult], or [result operationError]
    }] error:nil];

[context saveWithCompletionHandler:function(error)
{
    // nil: saved.  What was changed while it waited is still to save.
}];
```

Both work with every store, at once with those that answer at once.

### Controllers with an entity

`<CoreData/CoreDataAppKit.j>`, imported beside `CoreData.j`, teaches
AppKit's `CPObjectController` and `CPArrayController` what
`NSObjectController` and `NSArrayController` do with Core Data. In a XIB
that is an array controller in entity mode with its context bound, and
table columns bound to it; `nib2cib` needs nothing more:

```xml
<arrayController mode="entity" entityName="Note" automaticallyPreparesContent="YES" id="notes">
    <connections>
        <binding destination="-2" name="managedObjectContext" keyPath="managedObjectContext" id="b1"/>
    </connections>
</arrayController>
```

Such a controller fetches its entity's objects (`-fetch:`,
`-fetchWithRequest:merge:error:`, with its `fetchPredicate` and, an array
controller, its sort descriptors), `add:` and `insert:` insert a new
object into the context, `remove:` deletes from it, and once it has
fetched it follows the context: objects inserted, deleted or changed
elsewhere, by an undo too, come and go in its content. With a store that
takes its time the fetch is an asynchronous one: `-isFetching` says that
it is awaited, `-fetchError` why it failed. A controller that prepares
its content fetches when it is given its context, which in a browser is
often after the cib is loaded.

`docs/DESIGN.md` has what is done and what is next.

## Building and testing

```sh
npm install
git clone -b patched https://github.com/ashalkhakov/cappuccino ../Cappuccino-fork
git -C ../Cappuccino-fork checkout "$(cat Cappuccino.pin)"
Scripts/use-local-foundation.sh   # Foundation with fixes Cappuccino has not released, see docs/DESIGN.md
npx jake test      # the tests, under Node
npx jake release   # the framework, in $CAPP_BUILD or Build/
```

## Licence

MIT, as FreeCoreData and the Cocotron code it descends from: see `LICENSE`
and `LICENSE-Cocotron.txt`.
