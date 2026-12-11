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

# Written for a store kept in a file: a second stack over the same file, and
# a refresh that reads the file again.  FreeCoreData's in-memory store keeps
# an object's transient values in its cache node, so they wait for a file
# store as the tests that name one do.
finish("CPTransientRelationshipTest.j", [
    ("- (void)testTransientRelationshipsAreNotPersisted", None,
     "- (void)fileStore_testTransientRelationshipsAreNotPersisted"),
    ("- (void)testRefreshResetsTransientValues", None,
     "- (void)fileStore_testRefreshResetsTransientValues"),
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

# A second stack over the same file, and a SQLite column.
finish("CPDerivedAttributeTest.j", [
    ("- (void)test" + name, None, "- (void)fileStore_test" + name) for name in (
        "DerivedValuesPersistAndAreQueryable",
        "SameTableCopyUsesGeneratedColumn",
    )
])
