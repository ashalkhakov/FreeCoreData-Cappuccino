@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"
@import "MemoryIncrementalStore.j"

CDRowCacheTestStoreType = @"CDRowCacheTestStore";

/* A store that reads many rows in one go, as FreeCoreData's SQLite store
   does and a remote store will: the two methods the context asks for,
   -_rowsForObjectIDs: and -_writeGeneration, over MemoryIncrementalStore.
   Its rows are the coordinator's row cache's to keep. */
@implementation CDRowCacheTestStore : MemoryIncrementalStore
{
    int _generation;
    int rowsReadInOneGo @accessors;
}

+ (CPString)type
{
    return CDRowCacheTestStoreType;
}

- (CPString)type
{
    return CDRowCacheTestStoreType;
}

- (BOOL)loadMetadata:(@ref)error
{
    [super loadMetadata:error];

    var metadata = [[self metadata] mutableCopy];

    [metadata setObject:CDRowCacheTestStoreType forKey:CPStoreTypeKey];
    [self setMetadata:metadata];

    return YES;
}

- (int)_writeGeneration
{
    return _generation || 0;
}

- (CDValueMap)_rowsForObjectIDs:(CPArray)objectIDs
{
    var rows = [CDValueMap map],
        asked = [self newValuesCallCount];

    for (var index = 0; index < objectIDs.length; index++)
    {
        var row = [self newValuesForObjectWithID:objectIDs[index] withContext:nil error:nil];

        if (row != nil)
            [rows setObject:row forKey:objectIDs[index]];
    }

    /* Counted apart from the rows asked for one at a time. */
    [self setNewValuesCallCount:asked];
    rowsReadInOneGo = (rowsReadInOneGo || 0) + objectIDs.length;

    return rows;
}

- (id)executeRequest:(CPPersistentStoreRequest)request withContext:(CPManagedObjectContext)context error:(@ref)error
{
    if ([request requestType] == CPSaveRequestType)
        _generation = (_generation || 0) + 1;

    return [super executeRequest:request withContext:context error:error];
}

@end

/* The coordinator's row cache (CoreData/CDRowCache.j): the class by
   itself, and then a context filling its faults from it. */
@implementation CDRowCacheTest : OJTestCase
{
    CPPersistentStoreCoordinator coordinator;
    CDRowCacheTestStore          store;
    CPEntityDescription          entity;
    CDRowCache                   cache;
}

- (CDRowCacheTestStore)addStoreWithOptions:(CPDictionary)options
{
    var error = nil,
        added = [coordinator addPersistentStoreWithType:CDRowCacheTestStoreType configuration:nil
            URL:[CPURL URLWithString:@"memory://" + [[CPProcessInfo processInfo] globallyUniqueString]] options:options error:@ref(error)];

    [self assertNotNull:added message:[error description]];

    return added;
}

- (void)setUp
{
    [CPPersistentStoreCoordinator registerStoreClass:[CDRowCacheTestStore class] forStoreType:CDRowCacheTestStoreType];

    var model = IncrementalStoreTestModel();

    coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    store = [self addStoreWithOptions:nil];
    entity = [[model entitiesByName] objectForKey:@"Person"];
    cache = [[CDRowCache alloc] init];
}

- (CPManagedObjectID)objectIDOf:(CPString)reference in:(CPPersistentStore)aStore
{
    return [aStore newObjectIDForEntity:entity referenceObject:reference];
}

- (CPIncrementalStoreNode)rowOf:(CPManagedObjectID)objectID
{
    return [[CPIncrementalStoreNode alloc] initWithObjectID:objectID withValues:@{ @"name": @"Ada" } version:1];
}

- (void)testTheCoordinatorHasOne
{
    [self assertTrue:[[coordinator _rowCache] isKindOfClass:[CDRowCache class]]];
}

- (void)testARowIsKeptWhileItsObjectIsHeld
{
    var objectID = [self objectIDOf:@"p1" in:store],
        row = [self rowOf:objectID];

    [cache setRow:row forObjectID:objectID];
    [self assert:nil equals:[cache rowForObjectID:objectID staleness:-1] message:@"nobody holds the object: not kept"];

    [cache holdObjectID:objectID];
    [cache holdObjectID:objectID];
    [cache setRow:row forObjectID:objectID];
    [self assertTrue:[cache rowForObjectID:objectID staleness:-1] === row];

    /* Another ID of the same object finds it: an ID is its value. */
    [self assertTrue:[cache rowForObjectID:[self objectIDOf:@"p1" in:store] staleness:-1] === row];

    [cache releaseObjectID:objectID];
    [self assertTrue:[cache rowForObjectID:objectID staleness:-1] === row message:@"one context still holds it"];
    [cache releaseObjectID:objectID];
    [self assert:nil equals:[cache rowForObjectID:objectID staleness:-1]];

    [cache holdObjectID:objectID];
    [self assert:nil equals:[cache rowForObjectID:objectID staleness:-1] message:@"held again, it has no row until one is read"];
}

- (void)testStalenessSaysHowOldARowMayBe
{
    var objectID = [self objectIDOf:@"p1" in:store],
        row = [self rowOf:objectID];

    [cache holdObjectID:objectID];
    [cache setRow:row forObjectID:objectID];

    [self assert:nil equals:[cache rowForObjectID:objectID staleness:0] message:@"0: no row is fresh enough"];
    [self assertTrue:[cache rowForObjectID:objectID staleness:60] === row];

    [CPThread sleepForTimeInterval:0.03];
    [self assert:nil equals:[cache rowForObjectID:objectID staleness:0.01]];
    [self assertTrue:[cache rowForObjectID:objectID staleness:-1] === row message:@"negative: any age"];

    [cache setRow:row forObjectID:objectID];
    [self assertTrue:[cache rowForObjectID:objectID staleness:0.01] === row message:@"read again, it is fresh"];
}

- (void)testAForgottenRowIsReadAgain
{
    var held = [self objectIDOf:@"p1" in:store],
        other = [self objectIDOf:@"p2" in:store];

    [cache holdObjectID:held];
    [cache setRow:[self rowOf:held] forObjectID:held];
    [cache forgetRowForObjectID:held];
    [self assert:nil equals:[cache rowForObjectID:held staleness:-1]];

    /* Its holder is kept: the row read next is the object's. */
    [cache setRow:[self rowOf:held] forObjectID:held];
    [self assertNotNull:[cache rowForObjectID:held staleness:-1]];

    [cache holdObjectID:other];
    [cache setRow:[self rowOf:other] forObjectID:other];
    [cache forgetRowsOfStore:store];
    [self assert:nil equals:[cache rowForObjectID:held staleness:-1]];
    [self assert:nil equals:[cache rowForObjectID:other staleness:-1]];
}

- (void)testAStoresRowsAreRetainedUpToItsLimit
{
    var ids = [];

    [cache retainRowsOfStore:store limit:2 interval:0];

    for (var index = 0; index < 3; index++)
    {
        ids.push([self objectIDOf:@"p" + index in:store]);
        [cache holdObjectID:ids[index]];
        [cache setRow:[self rowOf:ids[index]] forObjectID:ids[index]];
    }

    for (var index = 0; index < 3; index++)
        [cache releaseObjectID:ids[index]];

    [self assert:nil equals:[cache rowForObjectID:ids[0] staleness:-1] message:@"the one let go of first is forgotten"];
    [self assertNotNull:[cache rowForObjectID:ids[1] staleness:-1]];
    [self assertNotNull:[cache rowForObjectID:ids[2] staleness:-1]];

    /* Held again it has its row, and is no longer among the retained:
       two more let go of do not push it out. */
    [cache holdObjectID:ids[1]];
    [self assertNotNull:[cache rowForObjectID:ids[1] staleness:-1]];

    for (var index = 3; index < 5; index++)
    {
        ids.push([self objectIDOf:@"p" + index in:store]);
        [cache holdObjectID:ids[index]];
        [cache setRow:[self rowOf:ids[index]] forObjectID:ids[index]];
        [cache releaseObjectID:ids[index]];
    }

    [self assertNotNull:[cache rowForObjectID:ids[1] staleness:-1]];
    [self assert:nil equals:[cache rowForObjectID:ids[2] staleness:-1]];
    [self assertNotNull:[cache rowForObjectID:ids[3] staleness:-1]];
    [self assertNotNull:[cache rowForObjectID:ids[4] staleness:-1]];
}

- (void)testARetainedRowIsForgottenWhenItIsTooOld
{
    var objectID = [self objectIDOf:@"p1" in:store];

    [cache retainRowsOfStore:store limit:10 interval:0.01];
    [cache holdObjectID:objectID];
    [cache setRow:[self rowOf:objectID] forObjectID:objectID];
    [cache releaseObjectID:objectID];
    [self assertNotNull:[cache rowForObjectID:objectID staleness:-1]];

    [CPThread sleepForTimeInterval:0.03];
    [cache holdObjectID:objectID];
    [self assert:nil equals:[cache rowForObjectID:objectID staleness:-1] message:@"held again too late"];
}

/* --- a context and the cache ---------------------------------------- */

- (CPManagedObjectContext)context
{
    var context = [[CPManagedObjectContext alloc] init];

    [context setPersistentStoreCoordinator:coordinator];

    return context;
}

- (CPManagedObject)savedPersonNamed:(CPString)name
{
    var writer = [self context],
        person = [CPEntityDescription insertNewObjectForEntityForName:@"Person" inManagedObjectContext:writer],
        error = nil;

    [person setValue:name forKey:@"name"];
    [self assertTrue:[writer save:@ref(error)] message:[error description]];

    return person;
}

- (void)testAFetchsRowsFillItsFaultsWithoutAskingTheStoreAgain
{
    [self savedPersonNamed:@"Ada"];

    var reader = [self context],
        found = [reader executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Person"] error:nil],
        asked = [store newValuesCallCount];

    [self assert:1 equals:[found count]];
    [self assertTrue:[store rowsReadInOneGo] > 0 message:@"the fetch read its rows in one go"];
    [self assert:@"Ada" equals:[found[0] valueForKey:@"name"]];
    [self assert:asked equals:[store newValuesCallCount] message:@"filled from the row the fetch read"];
}

- (void)testAFaultIsFilledFromTheCacheWhileStalenessAllows
{
    [self savedPersonNamed:@"Ada"];

    var reader = [self context],
        person = [reader executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Person"] error:nil][0];

    [self assert:@"Ada" equals:[person valueForKey:@"name"]];

    var asked = [store newValuesCallCount];

    /* The default interval is negative: a row of any age will do. */
    [reader refreshObject:person mergeChanges:NO];
    [self assertTrue:[person isFault]];
    [self assert:@"Ada" equals:[person valueForKey:@"name"]];
    [self assert:asked equals:[store newValuesCallCount] message:@"the coordinator's row"];

    /* With an interval of 0 none will, and the store is asked. */
    [reader setStalenessInterval:0];
    [reader refreshObject:person mergeChanges:NO];
    [self assert:@"Ada" equals:[person valueForKey:@"name"]];
    [self assert:asked + 1 equals:[store newValuesCallCount]];
}

- (void)testAnotherContextsFaultTakesTheRowASaveReadBack
{
    var written = [self savedPersonNamed:@"Ada"],
        reader = [self context],
        person = [reader objectWithID:[written objectID]],
        asked = [store newValuesCallCount];

    /* The writer holds the object, and its save read the row back. */
    [self assertTrue:[person isFault]];
    [self assert:@"Ada" equals:[person valueForKey:@"name"]];
    [self assert:asked equals:[store newValuesCallCount]];

    [written setValue:@"Ada L." forKey:@"name"];
    [self assertTrue:[[written managedObjectContext] save:nil]];
    [reader refreshObject:person mergeChanges:NO];
    [self assert:@"Ada L." equals:[person valueForKey:@"name"] message:@"the row as saved, not the one read before"];
    [self assert:asked equals:[store newValuesCallCount]];
}

- (void)testAStoreRemovedTakesItsRowsWithIt
{
    var written = [self savedPersonNamed:@"Ada"],
        objectID = [written objectID],
        rowCache = [coordinator _rowCache];

    [self assertNotNull:[rowCache rowForObjectID:objectID staleness:-1]];
    [self assertTrue:[coordinator removePersistentStore:store error:nil]];
    [self assert:nil equals:[rowCache rowForObjectID:objectID staleness:-1]];
}

@end
