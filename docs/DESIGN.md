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

1. **Scaffold** (done): build, test runner, `CPUUID`, the test translator.
   `Tests/CPPredicateAuditTest.j` asks of `CPPredicate` every form of
   predicate FreeCoreData's tests use. Still owed: `CPOrderedSet`.
2. **Model**: the descriptions, `momc`'s output for Cappuccino, its loader,
   the model and version-hash tests.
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

## Differences from FreeCoreData

- `CPUUID` answers `UID` with its string, so that equal UUIDs are one
  member of a `CPSet`.

## What is owed by Cappuccino

Fixes to Cappuccino live in a fork, `github.com/ashalkhakov/cappuccino`:
a branch a fix off upstream's `main`, written to be sent upstream, and
`patched`, which is `main` with all of them merged. Its `PATCHES.md` has
the list and the state of each. `Cappuccino.pin` here names the commit of
`patched` this repository is tested with, and
`Scripts/use-local-foundation.sh` builds Foundation from it. When a fix is
in a Cappuccino release the pin and the script go.

What this framework needs from there today: `.@count` in a predicate
format, BETWEEN including its bounds, `==[c]`, SUBQUERY evaluating its
predicate with the outer object, `+[CPExpression expressionWithFormat:]`.
Each was checked against Apple's Foundation.

## Risks

- **Predicates.** FreeCoreData leans on `NSExpression`; `CPPredicate` has
  to be shown equal to it, and fixed in Cappuccino where it is not.
- **Collections.** A `CPSet` looks a member up by `UID` and otherwise
  compares with every member, so value classes need a `UID` of their value.
- **Numbers.** JavaScript has one number type: 64-bit integers, decimals
  and dates need rules taken from the attribute's type.
- **Drift.** FreeCoreData moves on; one-to-one names keep its commits
  portable.
