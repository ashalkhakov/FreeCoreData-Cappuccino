"""What Scripts/translate-tests.sh finishes by hand in the translated tests."""


def finish(path, changes):
    with open(path) as file:
        text = file.read()
    for start, end, replacement in changes:
        first = text.index(start)
        last = text.index(end, first) if end else first + len(start)
        text = text[:first] + replacement + text[last:]
    with open(path, "w") as file:
        file.write(text)


finish("MemoryIncrementalStore.j", [
    ("@import <OJUnit/OJTestCase.j>\n", None, ""),
    ("/* The coordinator's lock is recursive", "- newValueForRelationship:relationship",
     """/* Hand-translated: there is one thread, so nothing else can hold the
   coordinator and a call into the store is always made under it. */
- coordinatorIsLockedByThisThread
{
    return YES;
}

"""),
])

finish("CPUUIDAndOrderedRelationshipTest.j", [
    ("function compareUUIDBytes", "- namesFetching:fetch",
     """/* Hand-translated: a UUID's bytes order as its string does. */
function compareUUIDBytes(a, b, unused)
{
    return [a compare:b];
}

"""),
    ("        uuid_t bytes;", "        [uuids addObject:uuid];",
     """/* Hand-translated: the first byte's top bit set, or cleared. */
        var string = [[CPUUID UUID] UUIDString];
        if (i % 4 == 0) string = "8" + string.substring(1);
        if (i % 4 == 1) string = "7" + string.substring(1);
        var uuid = [[CPUUID alloc] initWithUUIDString:string];
"""),
])

finish("CPIncrementalStoreTest.j", [
    ("    unsigned char bytes[3] = { 0x01, 0xAB, 0xFF };", None,
     "    var bytes = [0x01, 0xAB, 0xFF];"),
    # About NSData's description, which has its bytes in hex: CPData's has not.
    ("- (void)testDataReferenceObjectURIUsesDescription", None,
     "- (void)foundation_testDataReferenceObjectURIUsesDescription"),
])

finish("CPFetchedResultsControllerTest.j", [
    ("    CPUInteger indexes[2] = {section, row};", None,
     "    var indexes = [section, row];"),
    ("    static CPString *types[] = { @\"?\", @\"insert\", @\"delete\", @\"move\", @\"update\" };", None,
     "    var types = [@\"?\", @\"insert\", @\"delete\", @\"move\", @\"update\"];"),
])

# Cappuccino names the aggregate functions with their colon, as Apple does
# (the file adds it on Apple only: gnustep-base takes them without).
finish("CPPendingChangesFetchTest.j", [
    ("    return [CPExpression expressionForFunction:aFunction", None,
     "    aFunction = [aFunction stringByAppendingString:@\":\"];\n"
     "    return [CPExpression expressionForFunction:aFunction"),
])

# About memory (what an object and its context let go of, what observes a
# fetched object).  A fetch is read in batches from a store that reads many
# rows in one go, as FreeCoreData's SQLite store does: the store these run
# on, the JSON one, is atomic, so the tests of batches get such a store.
BATCHED = ("RegistersAnObjectsBatchWhenItIsAskedFor", "KeepsItsPredicateLimitAndOffset",
           "IncludesPendingChanges", "RealizesABatchWhenAskedTo")
finish("CPManagedObjectLifecycleTest.j", [
    ("- (void)test" + name, None, "- (void)later_test" + name) for name in (
        "AnObjectAndItsContextLetGoOfWhatTheyHeld",
        "AContextThatRelatedObjectsIsLetGoOf",
        "AFetchedObjectIsNotObserved",
    )
] + [
    ('@import "CDTestSupport.j"\n', None, '@import "CDTestSupport.j"\n@import "CDRowCacheTestStore.j"\n'),
    ("- coordinatorWithItems:names url:(@ref)urlOut\n{\n", None,
     """- coordinatorWithItems:names url:(@ref)urlOut
{
    return [self coordinatorOfType:CDJSONStoreType withItems:names url:urlOut];
}

/* Hand-added: the same on a store of another type. */
- coordinatorOfType:type withItems:names url:(@ref)urlOut
{
    [CPPersistentStoreCoordinator registerStoreClass:[CDRowCacheTestStore class] forStoreType:CDRowCacheTestStoreType];
"""),
    ('@"fetched-%@.sqlite", [[CPProcessInfo processInfo] globallyUniqueString]]]];\n    var error = nil;\n    [self assertNotNull:[coordinator addPersistentStoreWithType:CDJSONStoreType', None,
     '@"fetched-%@.sqlite", [[CPProcessInfo processInfo] globallyUniqueString]]]];\n    var error = nil;\n    [self assertNotNull:[coordinator addPersistentStoreWithType:type'),
    ("        // TRANSLATE: dot syntax\n        [self assert:0 equals:([CPFetchRequest fetchRequestWithEntityName:@\"FetchedItem\"].fetchBatchSize) || 0];", None,
     "        [self assert:0 equals:[[CPFetchRequest fetchRequestWithEntityName:@\"FetchedItem\"] fetchBatchSize]];"),
] + [
    ("- (void)testABatchedFetch" + name, "url:@ref(url)];",
     "- (void)testABatchedFetch" + name + """
{
    var url = nil;
    var coordinator = [self coordinatorOfType:CDRowCacheTestStoreType withItems:[self hundredNames] """)
    for name in BATCHED
])

# About a SQLite column.
finish("CPDerivedAttributeTest.j", [
    ("- (void)testSameTableCopyUsesGeneratedColumn", None,
     "- (void)fileStore_testSameTableCopyUsesGeneratedColumn"),
])

# About objects a context lets go of: here a context holds its objects.
finish("CPManagedObjectContextTest.j", [
    ("- (void)test" + name, None, "- (void)later_test" + name) for name in (
        "AnUnchangedObjectLetGoIsNoLongerRegistered",
        "AnObjectLetGoIsReadAgain",
        "AContextRetainingItsObjectsKeepsThemRegistered",
        "ItsRetainPolicyCannotChangeWhileObjectsAreRegistered",
        "WhatASaveDeletedOrInsertedIsNotKept",
        "AnObjectARollbackRevertedIsLetGo",
    )
])

# A refresh reads the store's node, where FreeCoreData's atomic stores keep
# an object's transient values (the save's conflict check compares with it):
# only a SQL store's row is without them.
finish("CPTransientRelationshipTest.j", [
    ("- (void)testRefreshResetsTransientValues", None,
     "- (void)fileStore_testRefreshResetsTransientValues"),
])

# The container's store is not SQLite's: its default URL is the container's
# name, its file is written by the first save (so the store of another
# model has to save to be there), and there is one thread.
finish("CPPersistentContainerTest.j", [
    ('[self assert:@"ContainerTests.sqlite" equals:', None, '[self assert:@"ContainerTests" equals:'),
    ("    [self assertTrue:[[CPFileManager defaultManager] fileExistsAtPath:[self storePath]]];\n", None, ""),
    ("    for (var store of CDEach([[writer persistentStores] copy]))", None,
     """    var writing = [[CPManagedObjectContext alloc] init];
    [writing setPersistentStoreCoordinator:writer];
    [CPEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:writing];
    [self assertTrue:[writing save:nil]];
    for (var store of CDEach([[writer persistentStores] copy]))"""),
    ("    [self assertFalse:wasMainThread];\n", None, ""),
])


# Batch requests and history: the store is IndexedDB's, which the support
# file brings; "delete" is a word of JavaScript's.
import re

for name in ("CPBatchRequestTest.j", "CPPersistentHistoryTest.j"):
    finish(name, [
        ('@import "CDTestSupport.j"\n', None, '@import "CDTestSupport.j"\n@import "CDIndexedDBTestSupport.j"\n'),
    ])

with open("CPBatchRequestTest.j") as file:
    text = file.read()
with open("CPBatchRequestTest.j", "w") as file:
    file.write(re.sub(r"(?<=var )delete\b|(?<=\[)delete\b|(?<=executeRequest:)delete\b", "deletion", text))

# Two coordinators on one database: the second's store reads what the first
# wrote from the database, which answers in turns of its own - the test
# waits for them where FreeCoreData's SQLite store reads the file at once.
finish("CPPersistentHistoryTest.j", [
    ("    /* The reader has not heard about it... */", None,
     """    /* Hand-added: the database answers the writer, and then the reader. */
    var readerStore = [[[self psc] persistentStores] objectAtIndex:0];
    [self assertTrue:CDIDBWaitFor(function() { return [readerStore _lastHistoryTransactionNumber] == 2; })];

    /* The reader has not heard about it... */"""),
])


def substitute(path, pairs):
    """Every occurrence of each text, which has to be there."""
    with open(path) as file:
        text = file.read()
    for old, new in pairs:
        if old not in text:
            raise ValueError(path + ": no " + old)
        text = text.replace(old, new)
    with open(path, "w") as file:
        file.write(text)


# Mapping models.  "in" is JavaScript's word.  The fixtures are compiled
# beforehand (CLAUDE.md), where FreeCoreData's tests compile them as they
# run.  Cappuccino's predicate format reads no FETCH(...), so a source
# expression is built.  The tests of mapc - the mapping model's source
# written and compiled - wait for a mapc.
substitute("MappingModelTest.j", [
    ("var in = ", "var inFolder = "),
    ("[in set", "[inFolder set"),
    ("[notes setInverseRelationship:in]", "[notes setInverseRelationship:inFolder]"),
    ("RenamingTestAttribute(@\"text\", nil), in, nil]", "RenamingTestAttribute(@\"text\", nil), inFolder, nil]"),
    ("[bundle URLForResource:@\"MappingFixture\" withExtension:@\"cdm\"]", "[self fixtureURLNamed:@\"MappingFixture.cdm\"]"),
    ("[[property valueExpression] description] ?: @\"\"", "[[property valueExpression] description] || @\"\""),
    ("[mapping relationshipMappings] ?: @[]", "[mapping relationshipMappings] || @[]"),
    ("[expression aFunction]", "[expression function]"),
    ('@"%@.%(%@)"', '@"%@.%@(%@)"'),
    ("""            shapes[[CPString stringWithFormat:@"%@.%@", [mapping name], [property name]]] =
                MBExpressionShape([property valueExpression]);""",
     """            [shapes setObject:MBExpressionShape([property valueExpression])
                       forKey:[CPString stringWithFormat:@"%@.%@", [mapping name], [property name]]];"""),
    ("""[CPExpression expressionWithFormat:
        @"FETCH(FUNCTION($manager, 'fetchRequestForSourceEntityNamed:predicateString:', 'Note', 'TRUEPREDICATE'), FUNCTION($manager, 'sourceContext'), NO)"]""",
     "CDTestSourceExpression(@\"Note\", @\"TRUEPREDICATE\")"),
    ("""[CPExpression expressionWithFormat:
        @"FETCH(FUNCTION($manager, 'fetchRequestForSourceEntityNamed:predicateString:', 'Note', 'text BEGINSWITH \\"keep\\"'), FUNCTION($manager, 'sourceContext'), NO)"]""",
     "CDTestSourceExpression(@\"Note\", @\"text BEGINSWITH \\\"keep\\\"\")"),
] + [("- (void)test" + name + "\n", "- (void)later_test" + name + "\n") for name in (
    "WritingOverAMappingModelKeepsItsStoresUUID",
    "AMappingModelWrittenHereCompilesBackToWhatItWas",
    "WhatTheInspectorSetsSurvivesAWrite",
    "ANewMappingModelStartsWhereXcodesDoes",
    "ANewMappingModelFollowsRenamingIdentifiers",
    "AModelIsRecordedByItsPathInTheProject",
    "TheMappingModelCompiledHereIsTheOneXcodeCompiled",
    "AMappingModelCompiledHereIsFollowedTheSameWay",
)])

finish("MappingModelTest.j", [
    ("@implementation MappingModelTest : OJTestCase", None,
     """/* Hand-translated: FETCH(FUNCTION($manager,
   'fetchRequestForSourceEntityNamed:predicateString:', entity, predicate),
   FUNCTION($manager, 'sourceContext'), NO), built. */
function CDTestSourceExpression(entityName, predicateString)
{
    var manager = [CPExpression expressionForVariable:@"manager"];

    return [CPFetchRequestExpression
        expressionForFetch:[CPExpression expressionForFunction:manager
                                                  selectorName:@"fetchRequestForSourceEntityNamed:predicateString:"
                                                     arguments:[[CPExpression expressionForConstantValue:entityName],
                                                                [CPExpression expressionForConstantValue:predicateString]]]
                   context:[CPExpression expressionForFunction:manager selectorName:@"sourceContext" arguments:[]]
                 countOnly:NO];
}

@implementation MappingModelTest : OJTestCase"""),
    ("- fixtureModelNamed:version\n{", "/* And the same mapping model compiled here",
     """/* Hand-translated: Tests/Fixtures has them, compiled. */
- fixtureURLNamed:name
{
    return [CPURL URLWithString:@"file://" + encodeURI(process.cwd()) + @"/Tests/Fixtures/" + encodeURIComponent(name)];
}

- fixtureModelNamed:version
{
    var model = [[CPManagedObjectModel alloc] initWithContentsOfURL:
        [CPURL URLWithString:[[self fixtureURLNamed:@"MappingFixture.momd"] absoluteString] + @"/" + encodeURIComponent(version) + @".mom"]];

    [self assertNotNull:model];
    return model;
}

"""),
    ("function storeUUIDOf(xml)\n{", "/* A file written over is the same store",
     """function storeUUIDOf(xml)
{
    var open = xml.indexOf("<UUID>"), close = xml.indexOf("</UUID>");
    if (open === -1 || close === -1) return nil;
    return xml.substring(open + 6, close);
}

"""),
])

# Composite attributes.  The helpers that read the SQLite file are C, and
# the tests that use them are the file store's already; what asks whether a
# fetch was answered in SQL is asked of no store here, where every fetch is
# answered in memory.  Cappuccino's format reads no FETCH(...) and no
# $source.name, so those expressions are built.
finish("CPCompositeAttributeTest.j", [
    ("@implementation CPCompositeAttributeTest : OJTestCase", None,
     """/* Hand-translated: FETCH(FUNCTION($manager,
   'fetchRequestForSourceEntityNamed:predicateString:', entity, predicate),
   FUNCTION($manager, 'sourceContext'), NO), built. */
function CDTestSourceExpression(entityName, predicateString)
{
    var manager = [CPExpression expressionForVariable:@"manager"];

    return [CPFetchRequestExpression
        expressionForFetch:[CPExpression expressionForFunction:manager
                                                  selectorName:@"fetchRequestForSourceEntityNamed:predicateString:"
                                                     arguments:[[CPExpression expressionForConstantValue:entityName],
                                                                [CPExpression expressionForConstantValue:predicateString]]]
                   context:[CPExpression expressionForFunction:manager selectorName:@"sourceContext" arguments:[]]
                 countOnly:NO];
}

@implementation CPCompositeAttributeTest : OJTestCase"""),
    ("/* The columns of a table of the store, by name: their declared types. */",
     "- (void)testACompositeIsAnAttributeOfItsOwnType", ""),
    ("    BOOL flags[2] = { NO, YES };", None, "    var flags = [NO, YES];"),
    ("""[CPExpression expressionWithFormat:
                @"FETCH(FUNCTION($manager, 'fetchRequestForSourceEntityNamed:predicateString:', 'Place', 'TRUEPREDICATE'), FUNCTION($manager, 'sourceContext'), NO)"]""", None,
     "CDTestSourceExpression(@\"Place\", @\"TRUEPREDICATE\")"),
    ("[CPExpression expressionWithFormat:[@\"$source.\" stringByAppendingString:name]]", None,
     "[CPExpression expressionForFunction:[CPExpression expressionForVariable:@\"source\"] selectorName:@\"valueForKeyPath:\" arguments:[[CPExpression expressionForConstantValue:name]]]"),
    ("/* name -> sql of the store's schema objects of a type. */",
     "- (void)fileStore_testABinaryIndexOfElementsIsOfTheirColumns", ""),
    ("    var store = [[[context persistentStoreCoordinator] persistentStores] firstObject];\n"
     "    [self assertTrue:[store _answersFetchRequestInDatabase:request]];\n", None, ""),
    # Cappuccino's wording of a function expression: the selector unquoted.
    ('@"FUNCTION($source, \\"valueForKey:\\" , \\"location.latitude\\")"', None,
     '@"FUNCTION($source, valueForKey:, \\"location.latitude\\")"'),
    # NOT over a comparison with nil: SQL's unknown stays unknown, and a
    # predicate asked in memory - every store's here, as FreeCoreData's
    # atomic stores' - has nil < 47 false and its negation true.
    ('[self assert:[CPArray arrayWithObject:@"zurich"] equals:[self namesOf:@"Place" matching:@"NOT (location.latitude < 47)" in:reader] message:@"as SQL has it: nil < 47 is unknown, and so is its negation"];', None,
     '[self assert:[CPArray arrayWithObjects:@"nowhere", @"zurich", nil] equals:[self namesOf:@"Place" matching:@"NOT (location.latitude < 47)" in:reader] message:@"as memory has it: nil < 47 is false, and its negation true"];'),
])

# Fetch indexes.  FreeCoreData's tests of the indexes its SQLite store
# creates read the file with sqlite3: there is no SQLite store here.
finish("FetchIndexTest.j", [
    ("    // TRANSLATE: dot syntax\n    [self assert:[[entity attributesByName] objectForKey:@\"b\"] equals:[[[[entity indexes] firstObject] elements].firstObject property]];", None,
     "    [self assert:[[entity attributesByName] objectForKey:@\"b\"] equals:[[[[[entity indexes] firstObject] elements] firstObject] property]];"),
    ("function element(property, ascending)", "@end\n",
     """/* FreeCoreData's tests of the indexes its SQLite store creates are not
   here: there is no SQLite store. */

"""),
])
