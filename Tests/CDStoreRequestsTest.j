@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"
@import "CDIndexedDBTestSupport.j"

CDRequestKeepingStoreType = @"CDRequestKeepingStore";

/* An incremental store that keeps the requests it is handed. */
@implementation CDRequestKeepingStore : CPIncrementalStore
{
    CPArray requests @accessors;
    CPArray contexts @accessors;
}

- (CPString)type
{
    return CDRequestKeepingStoreType;
}

- (BOOL)loadMetadata:(@ref)error
{
    [self setMetadata:@{ CPStoreUUIDKey: [[CPUUID UUID] UUIDString], CPStoreTypeKey: CDRequestKeepingStoreType }];
    requests = [];
    contexts = [];

    return YES;
}

- (id)executeRequest:(CPPersistentStoreRequest)request withContext:(CPManagedObjectContext)context error:(@ref)error
{
    requests.push(request);
    contexts.push(context);

    if ([request requestType] === CPBatchUpdateRequestType)
        return [[CPBatchUpdateResult alloc] _initWithResult:4 resultType:CPUpdatedObjectsCountResultType];

    if ([request requestType] === CPPersistentHistoryRequestType)
    {
        var change = [CPPersistentHistoryChange changeWithID:1 type:CPPersistentHistoryChangeTypeInsert objectID:nil updatedProperties:nil tombstone:nil],
            transaction = [CPPersistentHistoryTransaction transactionWithNumber:7 timestamp:[CPDate date] author:@"elsewhere" contextName:nil
                                                                      processID:nil bundleID:nil storeIdentifier:[self identifier] changes:[change]];

        return [[CPPersistentHistoryResult alloc] _initWithResult:[transaction] resultType:[request resultType]];
    }

    if (error)
        @deref(error) = [CPError errorWithDomain:CPCocoaErrorDomain code:CPPersistentStoreUnsupportedRequestTypeError userInfo:nil];

    return nil;
}

@end

/* The same store, taking its time: it is asked to prepare a request and
   answers when the test says. */
@implementation CDRequestPreparingStore : CDRequestKeepingStore
{
    CPArray  prepared @accessors;
    Function answer @accessors;
    CPError  refusal @accessors;
}

- (CPString)type
{
    return @"CDRequestPreparingStore";
}

- (void)prepareRequest:(CPPersistentStoreRequest)request withContext:(CPManagedObjectContext)context completionHandler:(Function)handler
{
    if (prepared == nil)
        prepared = [];

    prepared.push(request);
    answer = function()
    {
        handler(refusal);
    };
}

@end

/* Who is given a request that is neither a fetch nor a save (port only:
   FreeCoreData's suites for batch requests and history are
   Tests/CPBatchRequestTest.j and Tests/CPPersistentHistoryTest.j), and
   -refreshAllObjects. */
@implementation CDStoreRequestsTest : OJTestCase
{
    CPManagedObjectModel model;
}

- (void)setUp
{
    var text = [[CPAttributeDescription alloc] init];
    [text setName:@"text"];
    [text setAttributeType:CPStringAttributeType];
    [text setOptional:YES];

    var rank = [[CPAttributeDescription alloc] init];
    [rank setName:@"rank"];
    [rank setAttributeType:CPInteger64AttributeType];
    [rank setOptional:YES];

    var note = [[CPEntityDescription alloc] init];
    [note setName:@"Note"];
    [note setManagedObjectClassName:@"CPManagedObject"];
    [note setProperties:[text, rank]];

    model = [[CPManagedObjectModel alloc] init];
    [model setEntities:[note]];

    [CPPersistentStoreCoordinator registerStoreClass:[CDRequestKeepingStore class] forStoreType:CDRequestKeepingStoreType];
}

- (CPManagedObjectContext)contextOnStoreOfType:(CPString)type
{
    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model],
        url = [CPURL fileURLWithPath:[CPTemporaryDirectory() stringByAppendingPathComponent:@"requests-" + [[CPProcessInfo processInfo] globallyUniqueString]]],
        error = nil;

    [self assertNotNull:[coordinator addPersistentStoreWithType:type configuration:nil URL:url options:nil error:@ref(error)] message:[error description]];

    var context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];

    [context setPersistentStoreCoordinator:coordinator];

    return context;
}

- (void)testAnIncrementalStoreIsHandedTheRequest
{
    var context = [self contextOnStoreOfType:CDRequestKeepingStoreType],
        store = [[context persistentStoreCoordinator] persistentStores][0],
        update = [CPBatchUpdateRequest batchUpdateRequestWithEntityName:@"Note"],
        error = nil;

    [update setPropertiesToUpdate:@{ @"text": @"new" }];
    [update setResultType:CPUpdatedObjectsCountResultType];

    var result = [context executeRequest:update error:@ref(error)];

    [self assertTrue:[result isKindOfClass:[CPBatchUpdateResult class]] message:[error description]];
    [self assert:4 equals:[result result]];
    [self assertTrue:[store requests][0] === update];
    [self assertTrue:[store contexts][0] === context];

    var history = [context executeRequest:[CPPersistentHistoryChangeRequest fetchHistoryAfterDate:[CPDate distantPast]] error:@ref(error)];

    [self assertTrue:[history isKindOfClass:[CPPersistentHistoryResult class]] message:[error description]];
    [self assert:@"elsewhere" equals:[[history result][0] author]];
    [self assertTrue:[[[history result][0] changes][0] transaction] === [history result][0] message:@"a change a store made knows its transaction"];
    [self assert:7 equals:[[[history result][0] token] transactionNumberForStoreIdentifier:[store identifier]]];
    [self assert:2 equals:[[store requests] count]];
}

/* The entity a batch delete names is found before the store is asked. */
- (void)testABatchDeletesEntityIsResolvedForTheStore
{
    var context = [self contextOnStoreOfType:CDRequestKeepingStoreType],
        store = [[context persistentStoreCoordinator] persistentStores][0],
        deletion = [[CPBatchDeleteRequest alloc] initWithFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Note"]],
        error = nil;

    [self assertNull:[context executeRequest:deletion error:@ref(error)]];
    [self assert:CPPersistentStoreUnsupportedRequestTypeError equals:[error code] message:@"the store's own error"];
    [self assertTrue:[[deletion fetchRequest] entity] === [[model entitiesByName] objectForKey:@"Note"]];

    var unknown = [[CPBatchDeleteRequest alloc] initWithFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Nothing"]],
        raised = NO;

    try
    {
        [context executeRequest:unknown error:nil];
    }
    catch (exception)
    {
        raised = [exception name] === CPInvalidArgumentException;
    }

    [self assertTrue:raised];
    [self assert:1 equals:[[store requests] count]];
}

/* As in FreeCoreData, where only the SQLite store takes them: the stores
   that keep their objects whole - in memory, in a JSON document - do
   not. */
- (void)testTheOtherAtomicStoresRefuseThem
{
    var types = [CPInMemoryStoreType, CDJSONStoreType];

    for (var index = 0; index < types.length; index++)
    {
        var context = [self contextOnStoreOfType:types[index]],
            requests = [
                [CPBatchInsertRequest batchInsertRequestWithEntityName:@"Note" objects:[@{ @"text": @"a" }]],
                [CPBatchUpdateRequest batchUpdateRequestWithEntityName:@"Note"],
                [[CPBatchDeleteRequest alloc] initWithFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Note"]],
                [CPPersistentHistoryChangeRequest fetchHistoryAfterDate:[CPDate distantPast]]];

        for (var each = 0; each < requests.length; each++)
        {
            var error = nil;

            [self assertNull:[context executeRequest:requests[each] error:@ref(error)] message:types[index]];
            [self assert:CPPersistentStoreUnsupportedRequestTypeError equals:[error code]];
        }

        [self assertNull:[[context persistentStoreCoordinator] currentPersistentHistoryTokenFromStores:nil]];
        [self assert:0 equals:[context countForFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Note"] error:nil]];
    }
}

- (void)testARequestCopiesWithWhatItAsksFor
{
    var insert = [[CPBatchInsertRequest alloc] initWithEntity:[[model entitiesByName] objectForKey:@"Note"] objects:[@{ @"text": @"a" }]];

    [insert setResultType:CPBatchInsertRequestResultTypeObjectIDs];

    var copy = [insert copy];

    [self assert:@"Note" equals:[copy entityName]];
    [self assertTrue:[copy entity] === [insert entity]];
    [self assert:[insert objectsToInsert] equals:[copy objectsToInsert]];
    [self assert:CPBatchInsertRequestResultTypeObjectIDs equals:[copy resultType]];

    var update = [CPBatchUpdateRequest batchUpdateRequestWithEntityName:@"Note"];

    [update setPredicate:[CPPredicate predicateWithFormat:@"rank > 1"]];
    [update setIncludesSubentities:NO];
    [update setPropertiesToUpdate:@{ @"rank": 2 }];
    copy = [update copy];
    [self assertTrue:[copy predicate] === [update predicate]];
    [self assertFalse:[copy includesSubentities]];
    [self assert:[update propertiesToUpdate] equals:[copy propertiesToUpdate]];

    var purge = [CPPersistentHistoryChangeRequest deleteHistoryBeforeDate:[CPDate distantPast]];

    copy = [purge copy];
    [self assertTrue:[copy isPurgeRequest]];
    [self assert:[CPDate distantPast] equals:[copy anchorDate]];
    [self assert:-1 equals:[copy anchorTransactionNumber]];
    [self assert:CPPersistentHistoryResultTypeStatusOnly equals:[copy resultType]];
    [self assertFalse:[[CPPersistentHistoryChangeRequest fetchHistoryAfterDate:[CPDate distantPast]] isPurgeRequest]];
}

/* What a batch request changed behind a context's back the context sees
   when it refreshes all its objects; what it had changed itself it
   keeps. */
- (void)testRefreshAllObjects
{
    var context = [self contextOnStoreOfType:CDIDBTestStoreType],
        first = [CPEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:context],
        second = [CPEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:context],
        error = nil;

    [first setValue:@"one" forKey:@"text"];
    [second setValue:@"two" forKey:@"text"];
    [self assertTrue:[context save:@ref(error)] message:[error description]];

    var update = [CPBatchUpdateRequest batchUpdateRequestWithEntityName:@"Note"];

    [update setPropertiesToUpdate:@{ @"rank": [CPExpression expressionForConstantValue:9], @"text": @"batched" }];
    [self assertNotNull:[context executeRequest:update error:@ref(error)] message:[error description]];

    [second setValue:@"mine" forKey:@"text"];
    [self assertNull:[first valueForKey:@"rank"] message:@"not told"];

    var refreshed = 0,
        center = [CPNotificationCenter defaultCenter],
        token = [center addObserverForName:CPManagedObjectContextObjectsDidChangeNotification object:context queue:nil usingBlock:function(note)
        {
            refreshed += [[[note userInfo] objectForKey:CPRefreshedObjectsKey] count];
        }];

    [context refreshAllObjects];
    [context processPendingChanges];
    [center removeObserver:token];

    [self assert:2 equals:refreshed];
    [self assert:9 equals:[first valueForKey:@"rank"]];
    [self assert:@"batched" equals:[first valueForKey:@"text"]];
    [self assert:9 equals:[second valueForKey:@"rank"]];
    [self assert:@"mine" equals:[second valueForKey:@"text"] message:@"its own change is kept"];
    [self assertTrue:[second isUpdated]];
    [self assertFalse:[first isUpdated]];

    CDIDBSettle();
}

/* -executeRequest:completionHandler: (port only). */
- (void)testAStoreThatTakesItsTimePreparesABatchRequestFirst
{
    [CPPersistentStoreCoordinator registerStoreClass:[CDRequestPreparingStore class] forStoreType:@"CDRequestPreparingStore"];

    var context = [self contextOnStoreOfType:@"CDRequestPreparingStore"],
        store = [[[context persistentStoreCoordinator] persistentStores] firstObject],
        request = [CPBatchUpdateRequest batchUpdateRequestWithEntityName:@"Note"],
        answers = [];

    [request setPropertiesToUpdate:@{ @"rank": 1 }];
    [request setResultType:CPUpdatedObjectsCountResultType];

    [context executeRequest:request completionHandler:function(result, error)
    {
        answers.push([result, error]);
    }];

    [self assert:1 equals:[store prepared].length];
    [self assertTrue:[store prepared][0] === request];
    [self assert:0 equals:[store requests].length message:@"not executed before it is prepared"];
    [self assert:0 equals:answers.length];

    [store answer]();

    [self assert:1 equals:[store requests].length];
    [self assertTrue:[store requests][0] === request];
    [self assert:1 equals:answers.length];
    [self assert:4 equals:[answers[0][0] result]];
    [self assertNull:answers[0][1]];
}

- (void)testARequestTheStoreCouldNotPrepareIsNotExecuted
{
    [CPPersistentStoreCoordinator registerStoreClass:[CDRequestPreparingStore class] forStoreType:@"CDRequestPreparingStore"];

    var context = [self contextOnStoreOfType:@"CDRequestPreparingStore"],
        store = [[[context persistentStoreCoordinator] persistentStores] firstObject],
        request = [CPBatchUpdateRequest batchUpdateRequestWithEntityName:@"Note"],
        refusal = [CPError errorWithDomain:@"Test" code:7 userInfo:nil],
        answers = [];

    [request setPropertiesToUpdate:@{ @"rank": 1 }];
    [store setRefusal:refusal];

    [context executeRequest:request completionHandler:function(result, error)
    {
        answers.push([result, error]);
    }];
    [store answer]();

    [self assert:0 equals:[store requests].length];
    [self assert:1 equals:answers.length];
    [self assertNull:answers[0][0]];
    [self assertTrue:answers[0][1] === refusal];
}

- (void)testAStoreThatAnswersAtOnceIsAskedAtOnce
{
    var context = [self contextOnStoreOfType:CDRequestKeepingStoreType],
        request = [CPBatchUpdateRequest batchUpdateRequestWithEntityName:@"Note"],
        answers = [];

    [request setPropertiesToUpdate:@{ @"rank": 1 }];

    [context executeRequest:request completionHandler:function(result, error)
    {
        answers.push([result, error]);
    }];

    [self assert:1 equals:answers.length message:@"before it returns"];
    [self assert:4 equals:[answers[0][0] result]];
}

- (void)testAFetchOrASaveIsNotItsBusiness
{
    var context = [self contextOnStoreOfType:CDRequestKeepingStoreType],
        raised = NO;

    try
    {
        [context executeRequest:[CPFetchRequest fetchRequestWithEntityName:@"Note"] completionHandler:function() { }];
    }
    catch (exception)
    {
        raised = YES;
    }

    [self assertTrue:raised];
}

@end
