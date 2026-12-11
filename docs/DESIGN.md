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
| XML store | an atomic store that keeps JSON in localStorage |
| SQLite store, SQL backends, migration, persistent history, batch requests, external data | not yet |

## Order of work

1. **Scaffold** (done): build, test runner, `CPUUID`, the test translator,
   and `Tests/CPPredicateAuditTest.j`, which asks of `CPPredicate` every
   form of predicate FreeCoreData's tests use. `CPOrderedSet` waits for
   ordered relationships.
2. **Model** (under way). Translated, with their tests: the property,
   attribute, relationship, fetched property and expression descriptions,
   the fetch index and its element, the entity, the model, the fetch
   request. A version hash is FreeCoreData's byte for byte
   (`Tests/CDVersionDigestTest.j`). Still owed: `FetchIndexTests` and
   `NSFetchRequestTests`, the derived attribute description, `momc`'s
   output for Cappuccino and its loader (`-initWithContentsOfURL:` and
   the bundle methods raise until then). Tests named `later_test…` wait
   for the coordinator and the context.
3. **Context on the in-memory store**: objects, faulting, saving, undo,
   validation, delete propagation, parent contexts.
4. **Incremental store**: its interface and the row cache, tested with the
   translation of `MemoryIncrementalStore`.
5. **The asynchronous edge and the OData store.**
6. **AppKit**: `CPArrayController` and `CPObjectController` with an entity,
   nib2cib's attributes for them, the fetched results controller, one of
   FreeCoreData's examples as the demonstration.
7. **Continuous integration**, and the differences listed below kept
   complete.

## Roles and objects

The roles are Wirfs-Brock's: information holder, structurer, service
provider, coordinator, controller, interfacer. A card is added here with
each main object as it is translated.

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
- Archives are Cappuccino's keyed archives. They carry the same keys as
  FreeCoreData's, but a `.mom` is not read: models come from `momc`'s
  output for Cappuccino.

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
Apple's Foundation or its documentation.

## Risks

- **Predicates.** FreeCoreData leans on `NSExpression`; `CPPredicate` has
  to be shown equal to it, and fixed in Cappuccino where it is not.
- **Collections.** A `CPSet` looks a member up by `UID` and otherwise
  compares with every member, so value classes need a `UID` of their value.
- **Numbers.** JavaScript has one number type: 64-bit integers, decimals
  and dates need rules taken from the attribute's type.
- **Drift.** FreeCoreData moves on; one-to-one names keep its commits
  portable.
