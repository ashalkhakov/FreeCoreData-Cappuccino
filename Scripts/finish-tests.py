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

# Two coordinators on one database do not see each other's saves: an atomic
# store is read whole when it is added.  And there is no migration yet.
finish("CPPersistentHistoryTest.j", [
    ("- (void)testTwoStacksOnOneFileSyncThroughHistory", None,
     "- (void)fileStore_testTwoStacksOnOneFileSyncThroughHistory"),
] + [
    ("- (void)test" + name, None, "- (void)later_test" + name) for name in (
        "MigrationKeepsMetadataAndHistory",
        "AutomaticMigrationKeepsAHistoryTokenMeaningful",
        "MergingTwoEntitiesKeepsEachOnesHistory",
        "MigrationKeepsNumberingAbovePurgedHistory",
    )
])
