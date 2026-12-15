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
- A test that needs a class not translated yet is kept, named
  `later_test…`, and gets its name back when the class arrives. One that
  needs a store kept in a file is `fileStore_test…`, one about
  Foundation's own behaviour `foundation_test…`.
- `Scripts/translate-tests.sh` translates FreeCoreData's suites again
  (`--store=<type>` runs a SQLite suite on another store) and
  `Scripts/finish-tests.py` holds what is finished by hand. Change those,
  not the translated files, or the next translation loses the change.
- A function declared inside a method (`function name() {}`) followed by a
  message send does not compile: write `var name = function() {};`.
- A method is its function: one function added for two selectors carries
  the second's name, and `method_setImplementation()` does not change what
  a message calls. Add a function of its own with `class_addMethod`.
- A `CPDictionary`'s keys are strings. Key by an object with `CDValueMap`.
- `+dictionaryWithObjectsAndKeys:` takes no `nil` at its end.
- Objective-J's `class_addMethod` replaces a method the class has; the
  Objective-C runtime's leaves it. Check before adding.
- A message to nil answers nil, not 0: `[nothing count] == 0` is false.
  Write `![nothing count]`.
- Objective-J has no dot syntax. `object.name = value` sets a JavaScript
  property and says nothing; write `[object setName:value]`.
- A `CPSet` finds a member fast only by its `UID`. A value class whose
  equal instances must be one member (object IDs, UUIDs) answers `UID` with
  its value.

## Cappuccino's gaps

What Cappuccino's Foundation lacks is added in `CoreData/` under
Foundation's name (`CPUUID`) and offered to Cappuccino. A bug in Cappuccino
is not worked around here: it is fixed in the fork
(`../Cappuccino-fork`, `github.com/ashalkhakov/cappuccino`), on a branch
`fix/<name>` off upstream's `main`, in the commit format upstream's
CONTRIBUTING.md asks for and with its test, checked against Apple's
Foundation where Cocoa has the same API. The fork's `PATCHES.md` says how a
fix is added and merged into `patched`; then `Cappuccino.pin` here is moved
to the new commit of `patched`.

## Testing

```sh
Scripts/use-local-foundation.sh   # once, and when Cappuccino.pin moves
npx jake test
Scripts/run-tests.sh [-v] [Tests/SomeTest.j ...]
```

`run-tests.sh` runs each file on its own and prints a line a file (`-v`
adds the failures): `ojtest` on all of them stops at the first that does
not compile.

## Fixtures compiled by FreeCoreData

`Tests/Fixtures/FCD` is what FreeCoreData's own momc makes on GNUstep of
its `Tests/MomcFixture.xcdatamodeld` and `Tests/CodegenFixture.xcdatamodeld`
(`momc --xml`, and `momc --codegen --objj` into `Classes`; `CGBBook.j`
there is written by hand, the class of a Category/Extension entity).
`CompositeFixture.momd` and `CompositeIndexFixture.momd` there are its
momc's (`momc --xml`) of `Tests/Fixtures/CompositeFixture.xcdatamodeld`
and `Tests/Fixtures/CompositeIndexFixture.xcdatamodeld`, which are this
repository's own (the second has indexes of a composite's elements, which
only FreeCoreData's momc compiles); `Tests/Fixtures/CompositeFixture.momd`
is Xcode's momc's of the first.
Make them again when momc's output changes: build FreeCoreData and
`Tools/momc` in the GNUstep container, run the three commands, copy the
results here. `Tests/Fixtures/MomcFixture.momd` is Xcode's momc's, made
by `Scripts/momc-for-cappuccino.sh` on macOS. So is
`Tests/Fixtures/MappingFixture.momd`, of FreeCoreData's
`Tests/MappingFixture.xcdatamodeld`; `Tests/Fixtures/MappingFixture.cdm`
is FreeCoreData's `Tests/MappingFixture.cdm` (Xcode's) after
`plutil -convert xml1`.
