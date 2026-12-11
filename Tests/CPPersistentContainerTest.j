@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"

// Translated from FreeCoreData's Tests/NSPersistentContainerTests.m (CPPersistentContainerTest).
/* CPPersistentContainerTests - the modern container stack: store
   descriptions, synchronous and asynchronous loading, the main-queue
   view context, newBackgroundContext and performBackgroundTask:.
   On macOS these run against Apple's real CPPersistentContainer, so
   every shared assertion is Apple-arbitrated. */


function CDCWaitFor(timeout, condition)
{
    var deadline = [CPDate dateWithTimeIntervalSinceNow:timeout];
    while (!condition()) {
        if ([deadline timeIntervalSinceNow] < 0)
            return NO;
        [[CPRunLoop currentRunLoop] runMode:CPDefaultRunLoopMode
                                 beforeDate:[CPDate dateWithTimeIntervalSinceNow:0.02]];
    }
    return YES;
}


@implementation CPPersistentContainerTest : OJTestCase
{
    CPManagedObjectModel model @accessors;
    CPString storePath @accessors;
}

- (void)setUp
{
    var text = [[CPAttributeDescription alloc] init];
    [text setName:@"text"];
    [text setAttributeType:CPStringAttributeType];
    [text setOptional:YES];

    var note = [[CPEntityDescription alloc] init];
    [note setName:@"Note"];
    [note setManagedObjectClassName:@"CPManagedObject"];
    [note setProperties:[CPArray arrayWithObject:text]];

    [self setModel:[[CPManagedObjectModel alloc] init]];
    [[self model] setEntities:[CPArray arrayWithObject:note]];

    [self setStorePath:[CPTemporaryDirectory() stringByAppendingPathComponent:
        [CPString stringWithFormat:@"container-%@.sqlite",
         [[CPProcessInfo processInfo] globallyUniqueString]]]];
}

- (void)tearDown
{
    [self setModel:nil];
    if ([self storePath]) {
        var fm = [CPFileManager defaultManager];
        [fm removeItemAtPath:[self storePath] error:nil];
        [fm removeItemAtPath:[[self storePath] stringByAppendingString:@"-wal"] error:nil];
        [fm removeItemAtPath:[[self storePath] stringByAppendingString:@"-shm"] error:nil];
    }
}

/* a container pointed at this test's temporary store, stores loaded */
- loadedContainer
{
    var container = [[CPPersistentContainer alloc]
        initWithName:@"ContainerTests" managedObjectModel:[self model]];
    var description =
        [CPPersistentStoreDescription persistentStoreDescriptionWithURL:
            [CPURL fileURLWithPath:[self storePath]]];
    [container setPersistentStoreDescriptions:
        [CPArray arrayWithObject:description]];

    var loadError = nil;
    [container loadPersistentStoresWithCompletionHandler:
        function(loaded, error)
{
        loadError = error;
    }];
    [self assertNull:loadError];
    return container;
}

/* ---------------------------------------------------------------- */

- (void)testStoreDescriptionDefaults
{
    var url = [CPURL fileURLWithPath:[self storePath]];
    var description =
        [CPPersistentStoreDescription persistentStoreDescriptionWithURL:url];

    [self assert:CDJSONStoreType equals:[description type]];
    [self assert:[url path] equals:[[description URL] path]];
    [self assertNull:[description configuration]];
    [self assertFalse:[description isReadOnly]];
    [self assertFalse:[description shouldAddStoreAsynchronously] message:@"stores load synchronously by default"];
    [self assertTrue:[description shouldMigrateStoreAutomatically]];
    [self assertTrue:[description shouldInferMappingModelAutomatically]];
}

- (void)testContainerWiring
{
    var container = [[CPPersistentContainer alloc]
        initWithName:@"ContainerTests" managedObjectModel:[self model]];

    [self assert:@"ContainerTests" equals:[container name]];
    [self assert:[self model] equals:[container managedObjectModel]];
    [self assertNotNull:[container persistentStoreCoordinator]];
    [self assert:[self model] equals:[[container persistentStoreCoordinator] managedObjectModel]];

    var view = [container viewContext];
    [self assert:CPMainQueueConcurrencyType equals:[view concurrencyType]];
    [self assert:[container persistentStoreCoordinator] equals:[view persistentStoreCoordinator]];
    [self assertNull:[view parentContext] message:@"the view context sits directly on the coordinator"];

    /* the default description points at <name>.sqlite */
    [self assert:1 equals:[[container persistentStoreDescriptions] count]];
    var description =
        [[container persistentStoreDescriptions] lastObject];
    [self assert:@"ContainerTests" equals:[[[description URL] path] lastPathComponent]];
    [self assertNotNull:[CPPersistentContainer defaultDirectoryURL]];
}

- (void)testSynchronousLoadAddsTheStore
{
    var container = [self loadedContainer];

    /* handler already ran (helper asserted no error); the store is up */
    [self assert:1 equals:[[[container persistentStoreCoordinator] persistentStores] count]];
}

- (void)testAsynchronousLoad
{
    var container = [[CPPersistentContainer alloc]
        initWithName:@"ContainerTests" managedObjectModel:[self model]];
    var description =
        [CPPersistentStoreDescription persistentStoreDescriptionWithURL:
            [CPURL fileURLWithPath:[self storePath]]];
    [description setShouldAddStoreAsynchronously:YES];
    [container setPersistentStoreDescriptions:
        [CPArray arrayWithObject:description]];

    var loaded = NO;
    var loadError = nil;
    [container loadPersistentStoresWithCompletionHandler:
        function(done, error)
{
        loadError = error;
        loaded = YES;
    }];

    [self assertTrue:CDCWaitFor(5, function()
{ return loaded; })];
    [self assertNull:loadError];
    [self assert:1 equals:[[[container persistentStoreCoordinator] persistentStores] count]];
}

- (void)testLoadReportsErrors
{
    /* Arbitrated on macOS: an impossible file path did NOT surface an
       error through the handler there (an earlier version of this test
       asserted that and failed), so the error path is provoked with
       something both implementations definitely refuse at add time: a
       store written under a DIFFERENT model, loaded with automatic
       migration disabled. */
    var extra = [[CPAttributeDescription alloc] init];
    [extra setName:@"extra"];
    [extra setAttributeType:CPStringAttributeType];
    [extra setOptional:YES];
    var text = [[CPAttributeDescription alloc] init];
    [text setName:@"text"];
    [text setAttributeType:CPStringAttributeType];
    [text setOptional:YES];
    var note = [[CPEntityDescription alloc] init];
    [note setName:@"Note"];
    [note setManagedObjectClassName:@"CPManagedObject"];
    [note setProperties:[CPArray arrayWithObjects:text, extra, nil]];
    var otherModel = [[CPManagedObjectModel alloc] init];
    [otherModel setEntities:[CPArray arrayWithObject:note]];

    var writer = [[CPPersistentStoreCoordinator alloc]
        initWithManagedObjectModel:otherModel];
    [self assertNotNull:[writer addPersistentStoreWithType:CDJSONStoreType
                                         configuration:nil
                                                   URL:[CPURL fileURLWithPath:[self storePath]]
                                               options:nil
                                                 error:nil]];
    var writing = [[CPManagedObjectContext alloc] init];
    [writing setPersistentStoreCoordinator:writer];
    [CPEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:writing];
    [self assertTrue:[writing save:nil]];
    for (var store of CDEach([[writer persistentStores] copy]))
        [writer removePersistentStore:store error:nil];

    var container = [[CPPersistentContainer alloc]
        initWithName:@"ContainerTests" managedObjectModel:[self model]];
    var description =
        [CPPersistentStoreDescription persistentStoreDescriptionWithURL:
            [CPURL fileURLWithPath:[self storePath]]];
    [description setShouldMigrateStoreAutomatically:NO];
    [container setPersistentStoreDescriptions:
        [CPArray arrayWithObject:description]];

    var called = NO;
    var loadError = nil;
    [container loadPersistentStoresWithCompletionHandler:
        function(done, error)
{
        called = YES;
        loadError = error;
    }];
    [self assertTrue:called];
    [self assertNotNull:loadError message:@"an incompatible store with migration disabled surfaces through the handler"];
}

- (void)testNewBackgroundContext
{
    var container = [self loadedContainer];
    var background = [container newBackgroundContext];

    [self assert:CPPrivateQueueConcurrencyType equals:[background concurrencyType]];
    [self assert:[container persistentStoreCoordinator] equals:[background persistentStoreCoordinator]];
    [self assertNull:[background parentContext] message:@"background contexts sit directly on the coordinator"];
}

- (void)testPerformBackgroundTask
{
    var container = [self loadedContainer];

    var ran = NO;
    var wasMainThread = YES;
    var type = CPConfinementConcurrencyType;
    [container performBackgroundTask:function(context)
{
        type = [context concurrencyType];
        wasMainThread = [CPThread isMainThread];
        ran = YES;
    }];

    [self assertTrue:CDCWaitFor(5, function()
{ return ran; })];
    [self assert:CPPrivateQueueConcurrencyType equals:type];
}

- (void)testBackgroundSaveReachesTheViewContext
{
    var container = [self loadedContainer];
    var view = [container viewContext];
    [view setAutomaticallyMergesChangesFromParent:YES];

    var merged = NO;
    var observer = [[CPNotificationCenter defaultCenter]
        addObserverForName:CPManagedObjectContextObjectsDidChangeNotification
                    object:view
                     queue:nil
                usingBlock:function(note)
{ merged = YES; }];

    [container performBackgroundTask:function(context)
{
        var note = [CPEntityDescription
            insertNewObjectForEntityForName:@"Note" inManagedObjectContext:context];
        [note setValue:@"container round trip" forKey:@"text"];
        [context save:nil];
    }];

    [self assertTrue:CDCWaitFor(5, function()
{ return merged; }) message:@"a background save surfaces in the auto-merging view context"];
    [[CPNotificationCenter defaultCenter] removeObserver:observer];

    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[[[self model] entitiesByName] objectForKey:@"Note"]];
    var count = 0;
    [view performBlockAndWait:function()
{
        count = [[view executeFetchRequest:fetch error:nil] count];
    }];
    [self assert:1 equals:count];
}

@end
