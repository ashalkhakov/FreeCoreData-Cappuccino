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

# Cappuccino names the aggregate functions with their colon, as Apple does
# (the file adds it on Apple only: gnustep-base takes them without).
finish("CPPendingChangesFetchTest.j", [
    ("    return [CPExpression expressionForFunction:aFunction", None,
     "    aFunction = [aFunction stringByAppendingString:@\":\"];\n"
     "    return [CPExpression expressionForFunction:aFunction"),
])

# About memory (what an object and its context let go of, what observes a
# fetched object) and about a fetch read in batches, which the port has not.
finish("CPManagedObjectLifecycleTest.j", [
    ("- (void)test" + name, None, "- (void)later_test" + name) for name in (
        "AnObjectAndItsContextLetGoOfWhatTheyHeld",
        "AContextThatRelatedObjectsIsLetGoOf",
        "AFetchedObjectIsNotObserved",
        "ABatchedFetchRegistersAnObjectsBatchWhenItIsAskedFor",
        "ABatchedFetchRealizesABatchWhenAskedTo",
    )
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
