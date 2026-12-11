@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"

// Translated from FreeCoreData's Tests/NSAsynchronousFetchTests.m (CPAsynchronousFetchTest).
/* CPAsynchronousFetchTests - CPAsynchronousFetchRequest through
   -[CPManagedObjectContext executeRequest:error:]: the immediately
   returned CPAsynchronousFetchResult, completion delivery on the
   context's queue, predicate/sort fidelity, and cancellation.  These
   compile on macOS against Apple CoreData, so every semantic asserted
   here is arbitrated by Apple's implementation. */


/* Spins the calling thread's run loop while polling; the portable
   // TRANSLATE: concurrency
   stand-in for XCTestExpectation (which the GNUstep XCTest port does
   not provide). */
function CDAFWaitFor(timeout, condition)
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


@implementation CPAsynchronousFetchTest : OJTestCase
{
    CPManagedObjectModel model @accessors;
    CPPersistentStoreCoordinator psc @accessors;
    CPString storePath @accessors;
}

- makeModel
{
    var text = [[CPAttributeDescription alloc] init];
    [text setName:@"text"];
    [text setAttributeType:CPStringAttributeType];
    [text setOptional:YES];

    var note = [[CPEntityDescription alloc] init];
    [note setName:@"Note"];
    [note setManagedObjectClassName:@"CPManagedObject"];
    [note setProperties:[CPArray arrayWithObject:text]];

    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:[CPArray arrayWithObject:note]];
    return model;
}

- (void)setUp
{
    [self setModel:[self makeModel]];
    [self setPsc:[[CPPersistentStoreCoordinator alloc]
                   initWithManagedObjectModel:[self model]]];
    [self setStorePath:[CPTemporaryDirectory() stringByAppendingPathComponent:
        [CPString stringWithFormat:@"asyncfetch-%@.sqlite",
         [[CPProcessInfo processInfo] globallyUniqueString]]]];
    var err = nil;
    [self assertNotNull:[[self psc]
        addPersistentStoreWithType:CDJSONStoreType
                     configuration:nil
                               URL:[CPURL fileURLWithPath:[self storePath]]
                           options:nil
                             error:@ref(err)]];
}

- (void)tearDown
{
    /* Close the store before unlinking its file: deleting a live
       SQLite database is an API violation on macOS ("vnode unlinked
       while in use"). */
    for (var store of CDEach([[[self psc] persistentStores] copy]))
        [[self psc] removePersistentStore:store error:nil];
    [self setPsc:nil];
    [self setModel:nil];
    if ([self storePath]) {
        var fm = [CPFileManager defaultManager];
        [fm removeItemAtPath:[self storePath] error:nil];
        [fm removeItemAtPath:[[self storePath] stringByAppendingString:@"-wal"] error:nil];
        [fm removeItemAtPath:[[self storePath] stringByAppendingString:@"-shm"] error:nil];
    }
}

- privateContext
{
    var ctx = [[CPManagedObjectContext alloc]
        initWithConcurrencyType:CPPrivateQueueConcurrencyType];
    [ctx setPersistentStoreCoordinator:[self psc]];
    return ctx;
}

/* Saves one Note per string in the given context, on its queue. */
- (void)seedContext:ctx withTexts:texts
{
    [ctx performBlockAndWait:function()
{
        for (var text of CDEach(texts)) {
            var note = [CPEntityDescription
                insertNewObjectForEntityForName:@"Note"
                         inManagedObjectContext:ctx];
            [note setValue:text forKey:@"text"];
        }
        var err = nil;
        [self assertTrue:[ctx save:@ref(err)]];
    }];
}

/* ---------------------------------------------------------------- */

- (void)testRequestShape
{
    var fetch = [CPFetchRequest fetchRequestWithEntityName:@"Note"];
    var request = [[CPAsynchronousFetchRequest alloc]
        initWithFetchRequest:fetch
             completionBlock:function(result)
{}];

    [self assert:fetch equals:[request fetchRequest] message:@"the wrapped fetch request is held, not copied"];
    [self assertNotNull:[request completionBlock]];
    [self assert:0 equals:([request estimatedResultCount]) || 0];
    [request setEstimatedResultCount:42];
    [self assert:42 equals:[request estimatedResultCount]];
}

- (void)testRequestTypeIsFetch
{
    var fetch = [CPFetchRequest fetchRequestWithEntityName:@"Note"];
    var request = [[CPAsynchronousFetchRequest alloc]
        initWithFetchRequest:fetch completionBlock:nil];

    [self assert:CPFetchRequestType equals:[request requestType]];
}

- (void)testAsynchronousFetchDeliversFinalResult
{
    var ctx = [self privateContext];
    [self seedContext:ctx withTexts:[CPArray arrayWithObjects:@"b", @"a", @"c", nil]];

    var fetch = [CPFetchRequest fetchRequestWithEntityName:@"Note"];
    [fetch setSortDescriptors:[CPArray arrayWithObject:
        [CPSortDescriptor sortDescriptorWithKey:@"text" ascending:YES]]];

    var done = NO;
    var delivered = nil;
    var request = [[CPAsynchronousFetchRequest alloc]
        initWithFetchRequest:fetch
             completionBlock:function(result)
{
                 delivered = result;
                 done = YES;
             }];

    var returned = nil;
    [ctx performBlockAndWait:function()
{
        var err = nil;
        returned = [ctx executeRequest:request error:@ref(err)];
        [self assertNotNull:returned];
        [self assertTrue:[returned isKindOfClass:[CPAsynchronousFetchResult class]]];
    }];

    [self assertTrue:CDAFWaitFor(5.0, function() { return done; }) message:@"the completion block runs"];
    [self assert:returned equals:delivered message:@"the completion block receives the same result executeRequest returned"];
    [self assert:ctx equals:[returned managedObjectContext]];
    [self assertNull:[returned operationError]];

    var rows = [returned finalResult];
    [self assert:3 equals:[rows count]];
    [self assert:@"a" equals:[[rows objectAtIndex:0] valueForKey:@"text"]];
    [self assert:@"b" equals:[[rows objectAtIndex:1] valueForKey:@"text"]];
    [self assert:@"c" equals:[[rows objectAtIndex:2] valueForKey:@"text"]];
    [self assert:ctx equals:[[rows objectAtIndex:0] managedObjectContext] message:@"fetched objects belong to the executing context"];
}

- (void)testPredicateAndSortAreHonored
{
    var ctx = [self privateContext];
    [self seedContext:ctx withTexts:[CPArray arrayWithObjects:@"a", @"b", @"c", nil]];

    var fetch = [CPFetchRequest fetchRequestWithEntityName:@"Note"];
    [fetch setPredicate:[CPPredicate predicateWithFormat:@"text != %@", @"b"]];
    [fetch setSortDescriptors:[CPArray arrayWithObject:
        [CPSortDescriptor sortDescriptorWithKey:@"text" ascending:NO]]];

    var done = NO;
    var rows = nil;
    var request = [[CPAsynchronousFetchRequest alloc]
        initWithFetchRequest:fetch
             completionBlock:function(result)
{
                 rows = [result finalResult];
                 done = YES;
             }];

    [ctx performBlockAndWait:function()
{
        var err = nil;
        [self assertNotNull:[ctx executeRequest:request error:@ref(err)]];
    }];

    [self assertTrue:CDAFWaitFor(5.0, function() { return done; })];
    [self assert:2 equals:[rows count]];
    [self assert:@"c" equals:[[rows objectAtIndex:0] valueForKey:@"text"]];
    [self assert:@"a" equals:[[rows objectAtIndex:1] valueForKey:@"text"]];
}

- (void)testCompletionBlockRunsOnTheMainQueueForMainQueueContexts
{
    var background = [self privateContext];
    [self seedContext:background withTexts:[CPArray arrayWithObject:@"hello"]];

    var main = [[CPManagedObjectContext alloc]
        initWithConcurrencyType:CPMainQueueConcurrencyType];
    [main setPersistentStoreCoordinator:[self psc]];

    var done = NO;
    var onMainThread = NO;
    var count = 0;
    var request = [[CPAsynchronousFetchRequest alloc]
        initWithFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Note"]
             completionBlock:function(result)
{
                 onMainThread = [CPThread isMainThread];
                 count = [[result finalResult] count];
                 done = YES;
             }];

    /* the documented viewContext usage: execute directly from the main
       thread, which is a main-queue context's own queue */
    var err = nil;
    [self assertNotNull:[main executeRequest:request error:@ref(err)]];
    [self assertFalse:done message:@"delivery is asynchronous even from the context's own queue"];

    [self assertTrue:CDAFWaitFor(5.0, function() { return done; }) message:@"the completion block is delivered through the main run loop"];
    [self assertTrue:onMainThread message:@"a main-queue context delivers its completion on the main thread"];
    [self assert:1 equals:count];
}

- (void)testCancelBeforeExecutionDeliversEmptyResult
{
    /* Arbitrated on macOS: cancelling the result does NOT surface
       CPUserCancelledError (an earlier version of this test asserted
       that and failed) - the completion arrives with a finalResult and
       a nil operationError.  Whether that result is empty depends on
       whether the cancel reached the fetch in time, which is only
       decidable on one of the two frameworks; see below. */
    var ctx = [self privateContext];
    [self seedContext:ctx withTexts:[CPArray arrayWithObject:@"x"]];

    var done = NO;
    var operationError = nil;
    var rows = nil;
    var request = [[CPAsynchronousFetchRequest alloc]
        initWithFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Note"]
             completionBlock:function(result)
{
                 operationError = [result operationError];
                 rows = [result finalResult];
                 done = YES;
             }];

    [ctx performBlockAndWait:function()
{
        var err = nil;
        var result =
            [ctx executeRequest:request error:@ref(err)];
        [self assertNotNull:result];
        [result cancel];
    }];

    [self assertTrue:CDAFWaitFor(5.0, function() { return done; }) message:@"a cancelled request still delivers its completion"];
    [self assertNotNull:rows message:@"a cancelled request delivers a result, not a nil one"];
    [self assertNull:operationError message:@"cancellation is not an operation error"];

    /* The port runs the fetch as a later event on the context's own
       serial queue, so the cancel above - made from inside a block on
       that queue - precedes it, and the empty result is a fact about
       the cancellation rather than about how fast the two raced.  Apple
       starts the fetch elsewhere: the cancel landed first on every run
       of a workstation and lost on a macOS CI runner, which fetched the
       seeded row.  So only the port can be held to the stronger
       claim, and the weaker one - a completion, a result, no error - is
       what Core Data guarantees on both. */
    [self assert:0 equals:([rows count]) || 0 message:@"the seeded row is not fetched once the request is cancelled"];
}

- (void)testConfinementContextsCannotExecuteAsynchronousFetches
{
    var legacy = [[CPManagedObjectContext alloc] init];
    [legacy setPersistentStoreCoordinator:[self psc]];

    var request = [[CPAsynchronousFetchRequest alloc]
        initWithFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Note"]
             completionBlock:function(result)
{}];

    var err = nil;
    [self assertThrows:function() { [legacy executeRequest:request error:@ref(err)]; }];
}

@end
