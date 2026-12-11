# FreeCoreData for Cappuccino

Core Data for [Cappuccino](https://www.cappuccino.dev) applications: a
translation of [FreeCoreData](https://github.com/ashalkhakov/gnustep-coredata),
the GNUstep port of Apple's Core Data, into Objective-J.

It is at its beginning. What is here today is the build, the test runner
and the first class; `docs/DESIGN.md` has the plan and the order of work.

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
with predicates, `-save:`, undo, child contexts. To keep the objects, add
a store of `CDJSONStoreType` with a URL instead: it keeps them in the
browser's local storage under that URL. `docs/DESIGN.md` has what is done
and what is next.

## Building and testing

```sh
npm install
Scripts/use-local-foundation.sh   # while Cappuccino's fixes are unreleased, see docs/DESIGN.md
npx jake test      # the tests, under Node
npx jake release   # the framework, in $CAPP_BUILD or Build/
```

## Licence

MIT, as FreeCoreData and the Cocotron code it descends from: see `LICENSE`
and `LICENSE-Cocotron.txt`.
