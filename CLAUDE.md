# FreeCoreData for Cappuccino

A translation of FreeCoreData (`../gnustep-coredata`) into Objective-J, for
Cappuccino applications. `CoreData/` is the framework, `Tests/` its OJTest
suite, `Scripts/` the tooling. `docs/DESIGN.md` has the decisions, the
objects and the order of work; keep it current.

## Translating

- A file here is the translation of the file of the same name (`CP` for
  `NS`) in `../gnustep-coredata/CoreData`. Keep classes, methods and their
  order one to one, so a FreeCoreData commit can be carried over as a diff.
  Say in the commit which FreeCoreData commit the translation is of.
- A class comes with its tests. `Scripts/xctest2ojtest.js` writes the first
  draft of a test file from FreeCoreData's and marks what is left with
  `// TRANSLATE:`.
- FreeCoreData arbitrates: when a translated test is red, the translation
  is wrong, not the test. A deliberate difference is listed in
  `docs/DESIGN.md` under "Differences from FreeCoreData".
- Objective-J has no dot syntax. `object.name = value` sets a JavaScript
  property and says nothing; write `[object setName:value]`.
- A `CPSet` finds a member fast only by its `UID`. A value class whose
  equal instances must be one member (object IDs, UUIDs) answers `UID` with
  its value.

## Cappuccino's gaps

What Cappuccino's Foundation lacks is added in `CoreData/` under
Foundation's name (`CPUUID`) and offered to Cappuccino. A bug in Cappuccino
is fixed there (`../Cappuccino`) and sent upstream, not worked around here.

## Testing

```sh
npx jake test
```
