@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"
@import "CDRowCacheTestStore.j"

/* A fetch read in batches (CoreData/CDBatchFaultingArray.j), by what its
   store is asked.  FreeCoreData's tests of it are in its lifecycle suite
   (CPManagedObjectLifecycleTest.j, testABatchedFetch...); these are
   written here, about the array as Objective-J reads one. */
@implementation CDBatchFaultingArrayTest : OJTestCase
{
    CPPersistentStoreCoordinator coordinator;
    CDRowCacheTestStore          store;
    CPManagedObjectContext       context;
}

- (void)setUp
{
    [CPPersistentStoreCoordinator registerStoreClass:[CDRowCacheTestStore class] forStoreType:CDRowCacheTestStoreType];

    coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:IncrementalStoreTestModel()];
    store = [coordinator addPersistentStoreWithType:CDRowCacheTestStoreType configuration:nil
        URL:[CPURL URLWithString:@"memory://" + [[CPProcessInfo processInfo] globallyUniqueString]] options:nil error:nil];

    var writer = [[CPManagedObjectContext alloc] init];

    [writer setPersistentStoreCoordinator:coordinator];

    for (var index = 0; index < 25; index++)
        [[CPEntityDescription insertNewObjectForEntityForName:@"Person" inManagedObjectContext:writer]
            setValue:@"p" + (index < 10 ? @"0" : @"") + index forKey:@"name"];

    [self assertTrue:[writer save:nil]];

    context = [[CPManagedObjectContext alloc] init];
    [context setPersistentStoreCoordinator:coordinator];
    [store setRowsReadInOneGo:0];
    [store setNewValuesCallCount:0];
}

- (CPFetchRequest)requestWithBatchSize:(int)size
{
    var request = [CPFetchRequest fetchRequestWithEntityName:@"Person"];

    [request setSortDescriptors:[[CPSortDescriptor sortDescriptorWithKey:@"name" ascending:YES]]];
    [request setFetchBatchSize:size];

    return request;
}

- (void)testItIsAnArrayOfItsOwnClassThatReadsNothingUntilAsked
{
    var found = [context executeFetchRequest:[self requestWithBatchSize:10] error:nil];

    [self assertTrue:[found isKindOfClass:[CDBatchFaultingArray class]]];
    [self assertTrue:[found isKindOfClass:[CPArray class]]];
    [self assertTrue:Array.isArray(found)];
    [self assert:25 equals:[found count]];
    [self assert:25 equals:found.length];
    [self assert:0 equals:[[context registeredObjects] count]];
    [self assert:0 equals:[store rowsReadInOneGo]];
}

- (void)testAMemberAskedForReadsItsBatchInOneGoAndNoOther
{
    var found = [context executeFetchRequest:[self requestWithBatchSize:10] error:nil];

    [self assert:@"p12" equals:[found[12] valueForKey:@"name"]];
    [self assert:10 equals:[[context registeredObjects] count]];
    [self assert:10 equals:[store rowsReadInOneGo]];
    [self assert:0 equals:[store newValuesCallCount] message:@"no row read by itself"];

    [self assert:@"p19" equals:[[found objectAtIndex:19] valueForKey:@"name"]];
    [self assert:10 equals:[store rowsReadInOneGo]];

    [self assert:@"p24" equals:[[found lastObject] valueForKey:@"name"]];
    [self assert:15 equals:[[context registeredObjects] count] message:@"the last batch is the five left"];
    [self assert:15 equals:[store rowsReadInOneGo]];
    [self assertTrue:found[12] === [found objectAtIndex:12]];
}

- (void)testAnIndexBeyondItsCountIsRefused
{
    var found = [context executeFetchRequest:[self requestWithBatchSize:10] error:nil],
        raised = NO;

    try
    {
        [found objectAtIndex:25];
    }
    catch (anException)
    {
        raised = ([anException name] === CPRangeException);
    }

    [self assertTrue:raised];
    [self assert:0 equals:[[context registeredObjects] count]];
}

- (void)testAnObjectIsFoundByItsIDWithoutReadingABatch
{
    var found = [context executeFetchRequest:[self requestWithBatchSize:10] error:nil],
        person = found[3],
        other = [[CPManagedObjectContext alloc] init];

    [other setPersistentStoreCoordinator:coordinator];

    [self assert:3 equals:[found indexOfObject:person]];
    [self assertTrue:[found containsObject:person]];
    [self assert:CPNotFound equals:[found indexOfObject:[other objectWithID:[person objectID]]] message:@"another context's object"];
    [self assert:CPNotFound equals:[found indexOfObject:@"p03"]];
    [self assertFalse:[found containsObject:nil]];
    [self assert:10 equals:[[context registeredObjects] count]];
}

- (void)testEnumeratedOrCopiedItIsReadWhole
{
    var found = [context executeFetchRequest:[self requestWithBatchSize:10] error:nil],
        names = [],
        enumerator = [found objectEnumerator],
        person;

    while ((person = [enumerator nextObject]) != nil)
        names.push([person valueForKey:@"name"]);

    [self assert:25 equals:names.length];
    [self assert:@"p00" equals:names[0]];
    [self assert:@"p24" equals:names[24]];
    [self assert:25 equals:[store rowsReadInOneGo]];

    var copy = [[context executeFetchRequest:[self requestWithBatchSize:10] error:nil] copy];

    [self assertFalse:[copy isKindOfClass:[CDBatchFaultingArray class]]];
    [self assert:found equals:copy];
    [self assert:[] equals:Object.keys(found).filter(function(key) { return isNaN(key); }) message:@"what it holds is not among its members"];
}

- (void)testABatchIsRealizedWhenTheRequestDoesNotReturnFaults
{
    var request = [self requestWithBatchSize:10];

    [request setReturnsObjectsAsFaults:NO];

    var found = [context executeFetchRequest:request error:nil];

    [self assertFalse:[found[0] isFault]];
    [self assert:10 equals:[[context registeredObjects] count]];
}

- (void)testWithoutPropertyValuesNoRowIsReadWithTheBatch
{
    var request = [self requestWithBatchSize:10];

    [request setIncludesPropertyValues:NO];

    var found = [context executeFetchRequest:request error:nil];

    [self assertTrue:[found[0] isFault]];
    [self assert:10 equals:[[context registeredObjects] count]];
    [self assert:0 equals:[store rowsReadInOneGo]];
}

- (void)testAStoreThatDoesNotReadRowsInOneGoAnswersEveryObjectAtOnce
{
    [CPPersistentStoreCoordinator registerStoreClass:[MemoryIncrementalStore class] forStoreType:MemoryIncrementalStoreType];

    var plain = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:IncrementalStoreTestModel()];

    [plain addPersistentStoreWithType:MemoryIncrementalStoreType configuration:nil URL:nil options:nil error:nil];

    var reader = [[CPManagedObjectContext alloc] init];

    [reader setPersistentStoreCoordinator:plain];
    [CPEntityDescription insertNewObjectForEntityForName:@"Person" inManagedObjectContext:reader];
    [self assertTrue:[reader save:nil]];

    var found = [reader executeFetchRequest:[self requestWithBatchSize:10] error:nil];

    [self assertFalse:[found isKindOfClass:[CDBatchFaultingArray class]]];
    [self assert:1 equals:[found count]];
}

@end
