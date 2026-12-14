@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"
@import "CDIndexedDBTestSupport.j"

// Translated from FreeCoreData's Tests/NSPersistentHistoryTests.m (CPPersistentHistoryTest).
/* CPPersistentHistoryTests - persistent history tracking on the SQLite
   store: CPPersistentHistoryChangeRequest fetch/purge,
   CPPersistentHistoryTransaction/Change/Token, tombstones, the remote
   change notification and history replay via objectIDNotification.
   These compile on macOS against Apple CoreData, so every semantic
   asserted here is arbitrated by Apple's implementation. */


/* Spins the calling thread's run loop while polling; the portable
   // TRANSLATE: concurrency
   stand-in for XCTestExpectation (which the GNUstep XCTest port does
   not provide). */
function CDWaitFor(timeout, condition)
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


@implementation CPPersistentHistoryTest : OJTestCase
{
    CPManagedObjectModel model @accessors;
    CPPersistentStoreCoordinator psc @accessors;
    CPString storePath @accessors;
    CPManagedObjectContext ctx @accessors;
}

- makeModel
{
    var text = [[CPAttributeDescription alloc] init];
    [text setName:@"text"];
    [text setAttributeType:CPStringAttributeType];
    [text setOptional:YES];

    /* Deletions preserve this attribute's last value in the change's
       tombstone. */
    var title = [[CPAttributeDescription alloc] init];
    [title setName:@"title"];
    [title setAttributeType:CPStringAttributeType];
    [title setOptional:YES];
    [title setPreservesValueInHistoryOnDeletion:YES];

    /* And this one, which no property list holds. */
    var uid = [[CPAttributeDescription alloc] init];
    [uid setName:@"uid"];
    [uid setAttributeType:CPUUIDAttributeType];
    [uid setOptional:YES];
    [uid setPreservesValueInHistoryOnDeletion:YES];

    var note = [[CPEntityDescription alloc] init];
    [note setName:@"Note"];
    [note setManagedObjectClassName:@"CPManagedObject"];
    [note setProperties:[CPArray arrayWithObjects:text, title, uid, nil]];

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
        [CPString stringWithFormat:@"history-%@.sqlite",
         [[CPProcessInfo processInfo] globallyUniqueString]]]];

    var options = [CPDictionary dictionaryWithObjectsAndKeys:
        [CPNumber numberWithBool:YES], CPPersistentHistoryTrackingKey,
        [CPNumber numberWithBool:YES], CPPersistentStoreRemoteChangeNotificationPostOptionKey];
    var err = nil;
    [self assertNotNull:[[self psc]
        addPersistentStoreWithType:CDIDBTestStoreType
                     configuration:nil
                               URL:[CPURL fileURLWithPath:[self storePath]]
                           options:options
                             error:@ref(err)]];

    [self setCtx:[[CPManagedObjectContext alloc]
        initWithConcurrencyType:CPMainQueueConcurrencyType]];
    [[self ctx] setPersistentStoreCoordinator:[self psc]];
}

- (void)tearDown
{
    [self setCtx:nil];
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

- insertNoteWithText:text
{
    var note = [CPEntityDescription
        insertNewObjectForEntityForName:@"Note"
                 inManagedObjectContext:[self ctx]];
    [note setValue:text forKey:@"text"];
    return note;
}

/* All transactions recorded so far, with their changes. */
- fetchAllTransactions
{
    var request =
        [CPPersistentHistoryChangeRequest fetchHistoryAfterDate:[CPDate distantPast]];
    var err = nil;
    var result =
        [[self ctx] executeRequest:request error:@ref(err)];
    [self assertNotNull:result];
    [self assertTrue:[result isKindOfClass:[CPPersistentHistoryResult class]]];
    return [result result];
}

- (void)testSaveRecordsTransactionWithInsertChanges
{
    var a = [self insertNoteWithText:@"a"];
    var b = [self insertNoteWithText:@"b"];
    var err = nil;
    [self assertTrue:[[self ctx] save:@ref(err)]];

    var transactions = [self fetchAllTransactions];
    [self assert:[transactions count] equals:1];

    var tx = [transactions objectAtIndex:0];
    [self assertTrue:[tx transactionNumber] > 0];
    [self assertNotNull:[tx timestamp]];
    [self assertTrue:Math.abs([[tx timestamp] timeIntervalSinceNow]) < 60.0];

    var changes = [tx changes];
    [self assert:[changes count] equals:2];

    var changedURIs = [CPMutableSet set];
    for (var change of CDEach(changes)) {
        [self assert:[change changeType] equals:CPPersistentHistoryChangeTypeInsert];
        [self assertNotNull:[change changedObjectID]];
        [changedURIs addObject:[[[change changedObjectID] URIRepresentation] absoluteString]];
    }
    var expected = [CPSet setWithObjects:
        [[[a objectID] URIRepresentation] absoluteString],
        [[[b objectID] URIRepresentation] absoluteString], nil];
    [self assert:changedURIs equals:expected];
}

- (void)testTransactionRecordsAuthorAndContextName
{
    [[self ctx] setTransactionAuthor:@"history-tests"];
    [[self ctx] setName:@"main-context"];

    [self insertNoteWithText:@"authored"];
    var err = nil;
    [self assertTrue:[[self ctx] save:@ref(err)]];

    var transactions = [self fetchAllTransactions];
    [self assert:[transactions count] equals:1];

    var tx = [transactions objectAtIndex:0];
    [self assert:[tx author] equals:@"history-tests"];
    [self assert:[tx contextName] equals:@"main-context"];
}

- (void)testTokenFiltersOutEarlierTransactions
{
    [self insertNoteWithText:@"first"];
    var err = nil;
    [self assertTrue:[[self ctx] save:@ref(err)]];

    var token =
        [[self psc] currentPersistentHistoryTokenFromStores:nil];
    [self assertNotNull:token];

    var second = [self insertNoteWithText:@"second"];
    [self assertTrue:[[self ctx] save:@ref(err)]];

    var request =
        [CPPersistentHistoryChangeRequest fetchHistoryAfterToken:token];
    var result =
        [[self ctx] executeRequest:request error:@ref(err)];
    [self assertNotNull:result];

    var transactions = [result result];
    [self assert:[transactions count] equals:1];

    var tx = [transactions objectAtIndex:0];
    [self assert:[[tx changes] count] equals:1];
    [self assert:[[[[[tx changes] objectAtIndex:0] changedObjectID] URIRepresentation] absoluteString] equals:[[[second objectID] URIRepresentation] absoluteString]];
}

- (void)testUpdateChangeCarriesUpdatedProperties
{
    var note = [self insertNoteWithText:@"before"];
    var err = nil;
    [self assertTrue:[[self ctx] save:@ref(err)]];

    var token =
        [[self psc] currentPersistentHistoryTokenFromStores:nil];

    [note setValue:@"after" forKey:@"text"];
    [self assertTrue:[[self ctx] save:@ref(err)]];

    var request =
        [CPPersistentHistoryChangeRequest fetchHistoryAfterToken:token];
    var result =
        [[self ctx] executeRequest:request error:@ref(err)];
    [self assertNotNull:result];

    var transactions = [result result];
    [self assert:[transactions count] equals:1];

    var changes = [[transactions objectAtIndex:0] changes];
    [self assert:[changes count] equals:1];

    var change = [changes objectAtIndex:0];
    [self assert:[change changeType] equals:CPPersistentHistoryChangeTypeUpdate];

    var names = [CPMutableSet set];
    for (var property of CDEach([change updatedProperties]))
        [names addObject:[property name]];
    [self assertTrue:[names containsObject:@"text"]];
}

- (void)testDeleteChangeCarriesTombstone
{
    var note = [self insertNoteWithText:@"doomed"];
    [note setValue:@"Keep Me" forKey:@"title"];
    var err = nil;
    [self assertTrue:[[self ctx] save:@ref(err)]];

    var token =
        [[self psc] currentPersistentHistoryTokenFromStores:nil];

    [[self ctx] deleteObject:note];
    [self assertTrue:[[self ctx] save:@ref(err)]];

    var request =
        [CPPersistentHistoryChangeRequest fetchHistoryAfterToken:token];
    var result =
        [[self ctx] executeRequest:request error:@ref(err)];
    [self assertNotNull:result];

    var transactions = [result result];
    [self assert:[transactions count] equals:1];

    var changes = [[transactions objectAtIndex:0] changes];
    [self assert:[changes count] equals:1];

    var change = [changes objectAtIndex:0];
    [self assert:[change changeType] equals:CPPersistentHistoryChangeTypeDelete];
    [self assert:[[change tombstone] objectForKey:@"title"] equals:@"Keep Me"];
}

/* A UUID preserved on deletion comes back in the tombstone as the UUID it
   was (as an object's key does, for a sync to send its deletion). */
- (void)testDeleteChangeTombstoneKeepsAUUID
{
    var uid = [CPUUID UUID];
    var note = [self insertNoteWithText:@"doomed"];
    [note setValue:uid forKey:@"uid"];
    var err = nil;
    [self assertTrue:[[self ctx] save:@ref(err)]];

    var token =
        [[self psc] currentPersistentHistoryTokenFromStores:nil];

    [[self ctx] deleteObject:note];
    [self assertTrue:[[self ctx] save:@ref(err)]];

    var result = [[self ctx]
        executeRequest:[CPPersistentHistoryChangeRequest fetchHistoryAfterToken:token] error:@ref(err)];
    [self assertNotNull:result];
    var changes = [[[result result] firstObject] changes];
    [self assert:[changes count] equals:1];
    var tombstone = [[changes firstObject] tombstone];
    [self assertTrue:[[tombstone objectForKey:@"uid"] isKindOfClass:[CPUUID class]]];
    [self assert:[tombstone objectForKey:@"uid"] equals:uid];
}

- (void)testDeleteHistoryBeforeTokenPurgesOlderTransactions
{
    [self insertNoteWithText:@"one"];
    var err = nil;
    [self assertTrue:[[self ctx] save:@ref(err)]];
    [self insertNoteWithText:@"two"];
    [self assertTrue:[[self ctx] save:@ref(err)]];

    var before = [self fetchAllTransactions];
    [self assert:[before count] equals:2];

    var newest = [[before objectAtIndex:1] transactionNumber];

    var token =
        [[self psc] currentPersistentHistoryTokenFromStores:nil];
    var purge =
        [CPPersistentHistoryChangeRequest deleteHistoryBeforeToken:token];
    var result =
        [[self ctx] executeRequest:purge error:@ref(err)];
    [self assertNotNull:result];

    /* Arbitrated on macOS: "before" is strictly exclusive - purging
       before the current token removes older transactions but keeps
       the token's own (newest) transaction, even though a fetch after
       that token would not return it either. */
    var after = [self fetchAllTransactions];
    [self assert:[after count] equals:1];
    [self assert:[[after objectAtIndex:0] transactionNumber] equals:newest];
}

- (void)testBatchInsertIsRecordedInHistory
{
    var rows = [CPArray arrayWithObjects:
        [CPDictionary dictionaryWithObject:@"m1" forKey:@"text"],
        [CPDictionary dictionaryWithObject:@"m2" forKey:@"text"],
        [CPDictionary dictionaryWithObject:@"m3" forKey:@"text"],
        nil];
    var insert = [[CPBatchInsertRequest alloc]
        initWithEntityName:@"Note" objects:rows];
    var err = nil;
    [self assertNotNull:[[self ctx] executeRequest:insert error:@ref(err)]];

    var transactions = [self fetchAllTransactions];
    [self assert:[transactions count] equals:1];

    var changes = [[transactions objectAtIndex:0] changes];
    [self assert:[changes count] equals:3];
    for (var change of CDEach(changes))
        [self assert:[change changeType] equals:CPPersistentHistoryChangeTypeInsert];
}

- (void)testTokenRoundTripsThroughKeyedArchiving
{
    [self insertNoteWithText:@"tokenized"];
    var err = nil;
    [self assertTrue:[[self ctx] save:@ref(err)]];

    var token =
        [[self psc] currentPersistentHistoryTokenFromStores:nil];
    [self assertNotNull:token];

    var data = [CPKeyedArchiver archivedDataWithRootObject:token
                                         requiringSecureCoding:YES
                                                         error:@ref(err)];
    [self assertNotNull:data];

    var decoded =
        [CPKeyedUnarchiver unarchivedObjectOfClass:[CPPersistentHistoryToken class]
                                          fromData:data
                                             error:@ref(err)];
    [self assertNotNull:decoded];
    [self assert:decoded equals:token];
}

- (void)testRemoteChangeNotificationCarriesToken
{
    var delivered = NO;
    var userInfo = nil;
    var observer = [[CPNotificationCenter defaultCenter]
        addObserverForName:CPPersistentStoreRemoteChangeNotification
                    object:nil
                     queue:nil
                usingBlock:function(note)
{
        userInfo = [note userInfo];
        delivered = YES;
    }];

    [self insertNoteWithText:@"remote"];
    var err = nil;
    [self assertTrue:[[self ctx] save:@ref(err)]];

    [self assertTrue:CDWaitFor(5, function()
{ return delivered; }) message:@"remote change notification should be posted"];
    [self assertTrue:[[userInfo objectForKey:CPPersistentHistoryTokenKey]
                      isKindOfClass:[CPPersistentHistoryToken class]]];

    [[CPNotificationCenter defaultCenter] removeObserver:observer];
}

- (void)testObjectIDNotificationReplaysHistoryIntoAnotherContext
{
    var note = [self insertNoteWithText:@"original"];
    var err = nil;
    [self assertTrue:[[self ctx] save:@ref(err)]];

    /* A second context with the object registered and materialized. */
    var other = [[CPManagedObjectContext alloc]
        initWithConcurrencyType:CPMainQueueConcurrencyType];
    [other setPersistentStoreCoordinator:[self psc]];
    var mirror = [other objectWithID:[note objectID]];
    [self assert:[mirror valueForKey:@"text"] equals:@"original"];

    var token =
        [[self psc] currentPersistentHistoryTokenFromStores:nil];

    [note setValue:@"replayed" forKey:@"text"];
    [self assertTrue:[[self ctx] save:@ref(err)]];

    var request =
        [CPPersistentHistoryChangeRequest fetchHistoryAfterToken:token];
    var result =
        [other executeRequest:request error:@ref(err)];
    [self assertNotNull:result];

    var transactions = [result result];
    [self assert:[transactions count] equals:1];

    for (var tx of CDEach(transactions))
        [other mergeChangesFromContextDidSaveNotification:[tx objectIDNotification]];

    [self assert:[mirror valueForKey:@"text"] equals:@"replayed" message:@"replaying history should refresh the registered object"];
}

/* Apple's context-less +entityDescription / +fetchRequest answer nil
   unless a loaded persistent container lets CoreData find "the" model
   (arbitrated on macOS: they were nil under this test's bare
   coordinator), so the portable construction goes through
   entityDescriptionWithContext:. */
- historyFetchRequestWithEntity:entity
{
    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:entity];
    return fetch;
}

- (void)testFetchRequestFlavorEchoesRequest
{
    var txEntity =
        [CPPersistentHistoryTransaction entityDescriptionWithContext:[self ctx]];
    var changeEntity =
        [CPPersistentHistoryChange entityDescriptionWithContext:[self ctx]];
    [self assertNotNull:txEntity];
    [self assertNotNull:changeEntity];
    [self assert:[txEntity name] equals:@"Transaction"];
    [self assert:[changeEntity name] equals:@"Change"];

    var fetch = [self historyFetchRequestWithEntity:txEntity];

    var request =
        [CPPersistentHistoryChangeRequest fetchHistoryWithFetchRequest:fetch];
    [self assert:[request fetchRequest] equals:fetch];
    [self assert:[request resultType] equals:CPPersistentHistoryResultTypeTransactionsAndChanges];
}

/* The canonical multi-writer merge filter: each writer sets a distinct
   transactionAuthor and merges only the other writers' transactions. */
- (void)testAuthorPredicateFiltersTransactions
{
    [[self ctx] setTransactionAuthor:@"writer-a"];
    [self insertNoteWithText:@"from a"];
    var err = nil;
    [self assertTrue:[[self ctx] save:@ref(err)]];

    [[self ctx] setTransactionAuthor:@"writer-b"];
    var fromB = [self insertNoteWithText:@"from b"];
    [self assertTrue:[[self ctx] save:@ref(err)]];

    var fetch = [self historyFetchRequestWithEntity:
        [CPPersistentHistoryTransaction entityDescriptionWithContext:[self ctx]]];
    [fetch setPredicate:[CPPredicate predicateWithFormat:@"author != %@",
                                                         @"writer-a"]];

    var request =
        [CPPersistentHistoryChangeRequest fetchHistoryWithFetchRequest:fetch];
    var result =
        [[self ctx] executeRequest:request error:@ref(err)];
    [self assertNotNull:result];

    var transactions = [result result];
    [self assert:[transactions count] equals:1];

    var tx = [transactions objectAtIndex:0];
    [self assert:[tx author] equals:@"writer-b"];
    [self assert:[[tx changes] count] equals:1];
    [self assert:[[[[[tx changes] objectAtIndex:0] changedObjectID] URIRepresentation] absoluteString] equals:[[[fromB objectID] URIRepresentation] absoluteString]];
}

- (void)testTransactionNumberPredicateFiltersTransactions
{
    [self insertNoteWithText:@"first"];
    var err = nil;
    [self assertTrue:[[self ctx] save:@ref(err)]];
    [self insertNoteWithText:@"second"];
    [self assertTrue:[[self ctx] save:@ref(err)]];

    var firstNumber =
        [[[self fetchAllTransactions] objectAtIndex:0] transactionNumber];

    var fetch = [self historyFetchRequestWithEntity:
        [CPPersistentHistoryTransaction entityDescriptionWithContext:[self ctx]]];
    [fetch setPredicate:[CPPredicate predicateWithFormat:@"transactionNumber > %@",
        [CPNumber numberWithLongLong:firstNumber]]];

    var request =
        [CPPersistentHistoryChangeRequest fetchHistoryWithFetchRequest:fetch];
    var result =
        [[self ctx] executeRequest:request error:@ref(err)];
    [self assertNotNull:result];

    var transactions = [result result];
    [self assert:[transactions count] equals:1];
    [self assertTrue:[[transactions objectAtIndex:0] transactionNumber] > firstNumber];
}

- (void)testChangeEntityPredicateFiltersChanges
{
    var tracked = [self insertNoteWithText:@"tracked"];
    [self insertNoteWithText:@"noise"];
    var err = nil;
    [self assertTrue:[[self ctx] save:@ref(err)]];

    [tracked setValue:@"tracked v2" forKey:@"text"];
    [self assertTrue:[[self ctx] save:@ref(err)]];

    var fetch = [self historyFetchRequestWithEntity:
        [CPPersistentHistoryChange entityDescriptionWithContext:[self ctx]]];
    [fetch setPredicate:[CPPredicate predicateWithFormat:@"changedObjectID == %@",
                                                         [tracked objectID]]];

    var request =
        [CPPersistentHistoryChangeRequest fetchHistoryWithFetchRequest:fetch];
    var result =
        [[self ctx] executeRequest:request error:@ref(err)];
    [self assertNotNull:result];

    /* Arbitrated on macOS: a Change-entity fetch request answers the
       matching changes themselves, not transactions.  The tracked
       object was touched twice (insert, then update); the first save's
       "noise" insert is filtered out. */
    var changes = [result result];
    [self assert:[changes count] equals:2];

    var trackedURI = [[[tracked objectID] URIRepresentation] absoluteString];
    var changeTypes = [CPMutableSet set];
    for (var change of CDEach(changes)) {
        [self assert:[[[change changedObjectID] URIRepresentation] absoluteString] equals:trackedURI];
        [changeTypes addObject:[CPNumber numberWithInteger:[change changeType]]];
    }
    [self assertTrue:[changeTypes containsObject:
        [CPNumber numberWithInteger:CPPersistentHistoryChangeTypeInsert]]];
    [self assertTrue:[changeTypes containsObject:
        [CPNumber numberWithInteger:CPPersistentHistoryChangeTypeUpdate]]];
}

/* Arbitrated on macOS: sort descriptors on a history fetch raise for
   every public keypath (Apple resolves them against its internal
   TRANSACTION entity, whose attribute names differ from the public
   accessors - transactionNumber and timestamp both threw "keypath not
   found in entity TRANSACTION"), even though the same keypaths work in
   a predicate.  History results are consumed in transaction order. */
- (void)testSortDescriptorsAreRejectedOnHistoryFetches
{
    [self insertNoteWithText:@"unsortable"];
    var err = nil;
    [self assertTrue:[[self ctx] save:@ref(err)]];

    var fetch = [self historyFetchRequestWithEntity:
        [CPPersistentHistoryTransaction entityDescriptionWithContext:[self ctx]]];
    [fetch setSortDescriptors:[CPArray arrayWithObject:
        [CPSortDescriptor sortDescriptorWithKey:@"timestamp"
                                      ascending:NO]]];

    var request =
        [CPPersistentHistoryChangeRequest fetchHistoryWithFetchRequest:fetch];
    [self assertThrows:function() { [[self ctx] executeRequest:request error:nil]; }] /* named CPInvalidArgumentException */;
}

/* The arrangement the Bulletin example is built on: a second, fully
   independent stack (its own coordinator, its own context) on the SAME
   store file, whose saves the first stack replays via the canonical
   token-anchored, author-filtered history fetch. */
- (void)testTwoStacksOnOneFileSyncThroughHistory
{
    /* Arbitrated on macOS: without this, the final assertion reads the
       OLD value.  Apple caches fetched rows per coordinator, and a
       refresh refetches through that cache; with the default (infinite)
       staleness interval, a row written by ANOTHER coordinator stays
       invisible to this stack forever, merge or no merge.  A history
       consumer that shares its store file with other writers sets the
       staleness interval to 0 so every refresh goes back to the store.
       (FreeCoreData reads the store on every refresh regardless, so
       this is a no-op there.) */
    [[self ctx] setStalenessInterval:0];

    /* The mirror object exists first, so the first stack has something
       registered to refresh. */
    var note = [self insertNoteWithText:@"v1"];
    [[self ctx] setTransactionAuthor:@"reader"];
    var err = nil;
    [self assertTrue:[[self ctx] save:@ref(err)]];

    var token =
        [[self psc] currentPersistentHistoryTokenFromStores:nil];

    /* An independent writer stack on the same file. */
    var writerPSC = [[CPPersistentStoreCoordinator alloc]
        initWithManagedObjectModel:[self model]];
    var options = [CPDictionary dictionaryWithObjectsAndKeys:
        [CPNumber numberWithBool:YES], CPPersistentHistoryTrackingKey];
    [self assertNotNull:[writerPSC addPersistentStoreWithType:CDIDBTestStoreType
                                            configuration:nil
                                                      URL:[CPURL fileURLWithPath:[self storePath]]
                                                  options:options
                                                    error:@ref(err)]];

    var writerCtx = [[CPManagedObjectContext alloc]
        initWithConcurrencyType:CPMainQueueConcurrencyType];
    [writerCtx setPersistentStoreCoordinator:writerPSC];
    [writerCtx setTransactionAuthor:@"writer"];

    var writerNote = [writerCtx objectWithID:[note objectID]];
    [self assert:[writerNote valueForKey:@"text"] equals:@"v1"];
    [writerNote setValue:@"v2" forKey:@"text"];
    [self assertTrue:[writerCtx save:@ref(err)]];

    /* Hand-added: the database answers the writer, and then the reader. */
    var readerStore = [[[self psc] persistentStores] objectAtIndex:0];
    [self assertTrue:CDIDBWaitFor(function() { return [readerStore _lastHistoryTransactionNumber] == 2; })];

    /* The reader has not heard about it... */
    [self assert:[note valueForKey:@"text"] equals:@"v1"];

    /* ...until it runs the canonical merge against its own stack. */
    var request =
        [CPPersistentHistoryChangeRequest fetchHistoryAfterToken:token];
    var othersOnly = [self historyFetchRequestWithEntity:
        [CPPersistentHistoryTransaction entityDescriptionWithContext:[self ctx]]];
    [othersOnly setPredicate:[CPPredicate predicateWithFormat:@"author != %@", @"reader"]];
    [request setFetchRequest:othersOnly];

    var result =
        [[self ctx] executeRequest:request error:@ref(err)];
    [self assertNotNull:result];

    var transactions = [result result];
    [self assert:[transactions count] equals:1];
    [self assert:[[transactions objectAtIndex:0] author] equals:@"writer"];

    for (var tx of CDEach(transactions))
        [[self ctx] mergeChangesFromContextDidSaveNotification:[tx objectIDNotification]];

    [self assert:[note valueForKey:@"text"] equals:@"v2" message:@"the merge should refresh the reader's registered object"];

    for (var store of CDEach([[writerPSC persistentStores] copy]))
        [writerPSC removePersistentStore:store error:nil];
}

- (void)testResultTypeVariants
{
    [self insertNoteWithText:@"variant"];
    var err = nil;
    [self assertTrue:[[self ctx] save:@ref(err)]];

    /* Count: the number of matching transactions, as an CPNumber. */
    var countRequest =
        [CPPersistentHistoryChangeRequest fetchHistoryAfterDate:[CPDate distantPast]];
    [countRequest setResultType:CPPersistentHistoryResultTypeCount];
    var countResult =
        [[self ctx] executeRequest:countRequest error:@ref(err)];
    [self assertNotNull:countResult];
    [self assert:[countResult result] equals:[CPNumber numberWithUnsignedInteger:1]];

    /* TransactionsOnly: transactions whose changes are nil. */
    var txOnlyRequest =
        [CPPersistentHistoryChangeRequest fetchHistoryAfterDate:[CPDate distantPast]];
    [txOnlyRequest setResultType:CPPersistentHistoryResultTypeTransactionsOnly];
    var txOnlyResult =
        [[self ctx] executeRequest:txOnlyRequest error:@ref(err)];
    [self assertNotNull:txOnlyResult];

    var transactions = [txOnlyResult result];
    [self assert:[transactions count] equals:1];
    [self assertNull:[[transactions objectAtIndex:0] changes]];
}

/* A token names a place in the history, and a purge can take that place
   away: the consumer then cannot be told what it missed, so the fetch
   fails with CPPersistentHistoryTokenExpiredError rather than quietly
   answering from wherever is left.  Arbitrated on macOS: purging
   everything before the third transaction expires the tokens at 1 and 2
   and leaves the one at 3 working. */
- (void)testATokenWhoseTransactionWasPurgedIsExpired
{
    var err = nil;
    var tokens = [CPMutableArray array];

    for (var i = 0; i < 3; i++) {
        [self insertNoteWithText:[CPString stringWithFormat:@"n%d", i]];
        [self assertTrue:[[self ctx] save:@ref(err)]];
        [tokens addObject:[[self psc] currentPersistentHistoryTokenFromStores:nil]];
    }

    [self assertNotNull:[[self ctx] executeRequest:
        [CPPersistentHistoryChangeRequest deleteHistoryBeforeToken:[tokens objectAtIndex:2]]
                                        error:@ref(err)]];

    var surviving = [self fetchAllTransactions];

    [self assert:1 equals:[surviving count]];

    for (var i = 0; i < 2; i++) {
        err = nil;
        var result = [[self ctx] executeRequest:
            [CPPersistentHistoryChangeRequest fetchHistoryAfterToken:[tokens objectAtIndex:i]]
                                       error:@ref(err)];

        [self assertNull:result];
        [self assert:CPPersistentHistoryTokenExpiredError equals:[err code]];
    }

    /* The one that still names a transaction it has seen goes on working. */
    err = nil;
    var result = [[self ctx] executeRequest:
        [CPPersistentHistoryChangeRequest fetchHistoryAfterToken:[tokens lastObject]] error:@ref(err)];

    [self assertNotNull:result];
    [self assert:0 equals:([[result result] count]) || 0];
}


/* The model a migration goes to: a Note with one attribute more. */
- makeModelWithMood
{
    var model = [self makeModel];
    var note = [[model entitiesByName] objectForKey:@"Note"];
    var mood = [[CPAttributeDescription alloc] init];
    [mood setName:@"mood"];
    [mood setAttributeType:CPStringAttributeType];
    [mood setOptional:YES];
    [note setProperties:[[note properties] arrayByAddingObject:mood]];
    return model;
}

function CDChangeCount(transactions)
{
    var count = 0;
    for (var transaction of CDEach(transactions))
        count += [[transaction changes] count];
    return count;
}

/* Migrated by CPMigrationManager, a store stays the store it was: its
   metadata and UUID, and its history under the same transaction numbers -
   a token taken before the migration reads nothing new after it - with one
   transaction more, marking the migration. Its changes name the migrated
   objects; a deleted one's names none. */
- (void)testMigrationKeepsMetadataAndHistory
{
    var err = nil;
    var kept = [self insertNoteWithText:@"kept"];
    [kept setValue:@"Kept" forKey:@"title"];
    var gone = [self insertNoteWithText:@"gone"];
    [gone setValue:@"Gone" forKey:@"title"];
    [self assertTrue:[[self ctx] save:@ref(err)]];
    [kept setValue:@"kept, changed" forKey:@"text"];
    [[self ctx] deleteObject:gone];

    var store = [[[self psc] persistentStores] lastObject];
    var metadata = [[[self psc] metadataForPersistentStore:store] mutableCopy];
    [metadata setObject:@"kept across" forKey:@"CDTestApplicationKey"];
    [[self psc] setMetadata:metadata forPersistentStore:store];
    [self assertTrue:[[self ctx] save:@ref(err)]];

    var uuid = [metadata objectForKey:CPStoreUUIDKey];
    var before = [[self psc] currentPersistentHistoryTokenFromStores:nil];
    var sourceTransactions = [self fetchAllTransactions];
    var sourceURL = [store URL];
    [self setCtx:nil];
    [self assertTrue:[[self psc] removePersistentStore:store error:@ref(err)]];

    var migratedModel = [self makeModelWithMood];
    var mapping = [CPMappingModel inferredMappingModelForSourceModel:[self model]
                                                               destinationModel:migratedModel
                                                                          error:@ref(err)];
    [self assertNotNull:mapping];
    var destinationPath = [[self storePath] stringByAppendingString:@"-migrated"];
    var destinationURL = [CPURL fileURLWithPath:destinationPath];
    var options = [CPDictionary dictionaryWithObject:[CPNumber numberWithBool:YES]
                                                        forKey:CPPersistentHistoryTrackingKey];
    var manager = [[CPMigrationManager alloc] initWithSourceModel:[self model]
                                                                 destinationModel:migratedModel];
    [self assertTrue:[manager migrateStoreFromURL:sourceURL type:CDIDBTestStoreType options:options
                              withMappingModel:mapping toDestinationURL:destinationURL
                               destinationType:CDIDBTestStoreType destinationOptions:options error:@ref(err)]];

    var psc = [[CPPersistentStoreCoordinator alloc]
                                            initWithManagedObjectModel:migratedModel];
    var migrated = [psc addPersistentStoreWithType:CDIDBTestStoreType configuration:nil
                                                              URL:destinationURL options:options error:@ref(err)];
    [self assertNotNull:migrated];
    var after = [psc metadataForPersistentStore:migrated];
    [self assert:@"kept across" equals:[after objectForKey:@"CDTestApplicationKey"] message:@"what the application kept in the metadata"];
    [self assert:uuid equals:[after objectForKey:CPStoreUUIDKey] message:@"the same store"];
    [self assertTrue:[migratedModel isConfiguration:nil compatibleWithStoreMetadata:after] message:@"stamped with the model migrated to"];

    var ctx = [[CPManagedObjectContext alloc]
                                      initWithConcurrencyType:CPMainQueueConcurrencyType];
    [ctx setPersistentStoreCoordinator:psc];
    var all = [CPPersistentHistoryChangeRequest fetchHistoryAfterDate:[CPDate distantPast]];
    var transactions = [[ctx executeRequest:all error:@ref(err)] result];
    [self assert:[sourceTransactions count] + 1 equals:[transactions count]];
    [self assert:CDChangeCount(sourceTransactions) equals:CDChangeCount(transactions)];
    var marker = [transactions lastObject];
    [self assertTrue:[[marker author] hasPrefix:@"com.apple.coredata.schemamigrator"]];
    [self assert:0 equals:([[marker changes] count]) || 0];

    var since = [CPPersistentHistoryChangeRequest fetchHistoryAfterToken:before];
    var newer = [[ctx executeRequest:since error:@ref(err)] result];
    [self assert:0 equals:(CDChangeCount(newer)) || 0 message:@"a token from before reads nothing new"];

    for (var transaction of CDEach(transactions)) {
        for (var change of CDEach([transaction changes])) {
            var object = [ctx existingObjectWithID:[change changedObjectID] error:nil];
            if ([change changeType] == CPPersistentHistoryChangeTypeDelete) {
                [self assertNull:object message:@"a deleted object's change names no migrated one"];
                [self assert:@"Gone" equals:[[change tombstone] objectForKey:@"title"]];
            } else if (object != nil) {
                [self assert:@"kept, changed" equals:[object valueForKey:@"text"]];
            }
        }
    }
    var notes = [CPFetchRequest fetchRequestWithEntityName:@"Note"];
    [self assert:1 equals:[ctx countForFetchRequest:notes error:nil]];

    /* And it goes on recording. */
    var fresh = [CPEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:ctx];
    [fresh setValue:@"fresh" forKey:@"text"];
    [self assertTrue:[ctx save:@ref(err)]];
    newer = [[ctx executeRequest:[CPPersistentHistoryChangeRequest fetchHistoryAfterToken:before] error:@ref(err)] result];
    [self assert:1 equals:CDChangeCount(newer) message:@"the insert after the migration"];

    [psc removePersistentStore:migrated error:nil];
    var fm = [CPFileManager defaultManager];
    for (var suffix of CDEach([CPArray arrayWithObjects:@"", @"-wal", @"-shm", nil]))
        [fm removeItemAtPath:[destinationPath stringByAppendingString:suffix] error:nil];
}

/* Opening a store with a newer model and
   CPMigratePersistentStoresAutomaticallyOption migrates it in place, and
   the store keeps its UUID through that - so a token taken before it is
   still this store's token, and has to go on meaning the same place in
   the history.  It only does if the migration carries the history over,
   which is why the store's own options, CPPersistentHistoryTrackingKey
   among them, travel with it.

   The model to migrate from is found in the store itself, as Apple finds
   it in its Z_MODELCACHE: this model is built in code and is in no
   bundle, so looking only there - which is what this port did - left it
   unmigratable. */
- (void)testAutomaticMigrationKeepsAHistoryTokenMeaningful
{
    var err = nil;

    /* Three transactions, so a token from here is well above the number a
       store that started over would hand out next. */
    [self insertNoteWithText:@"one"];
    [self assertTrue:[[self ctx] save:@ref(err)]];
    [self insertNoteWithText:@"two"];
    [self assertTrue:[[self ctx] save:@ref(err)]];
    [self insertNoteWithText:@"three"];
    [self assertTrue:[[self ctx] save:@ref(err)]];

    var before = [[self psc] currentPersistentHistoryTokenFromStores:nil];
    var uuid = [[[self psc] metadataForPersistentStore:
        [[[self psc] persistentStores] lastObject]] objectForKey:CPStoreUUIDKey];

    [self assertNotNull:before];
    [self setCtx:nil];
    [self assertTrue:[[self psc] removePersistentStore:[[[self psc] persistentStores] lastObject] error:@ref(err)]];

    /* Reopened with one attribute more, and told to migrate itself. */
    var migratedModel = [self makeModelWithMood];
    var psc = [[CPPersistentStoreCoordinator alloc]
                                            initWithManagedObjectModel:migratedModel];
    var options = [CPDictionary dictionaryWithObjectsAndKeys:
        [CPNumber numberWithBool:YES], CPPersistentHistoryTrackingKey,
        [CPNumber numberWithBool:YES], CPMigratePersistentStoresAutomaticallyOption,
        [CPNumber numberWithBool:YES], CPInferMappingModelAutomaticallyOption];
    var migrated = [psc addPersistentStoreWithType:CDIDBTestStoreType
                                                    configuration:nil
                                                              URL:[CPURL fileURLWithPath:[self storePath]]
                                                          options:options
                                                            error:@ref(err)];

    [self assertNotNull:migrated];
    [self assert:uuid equals:[[psc metadataForPersistentStore:migrated] objectForKey:CPStoreUUIDKey] message:@"still the same store, which is what makes the token ours"];

    var ctx = [[CPManagedObjectContext alloc] init];
    [ctx setPersistentStoreCoordinator:psc];

    var notes = [CPFetchRequest fetchRequestWithEntityName:@"Note"];
    [self assert:3 equals:[ctx countForFetchRequest:notes error:nil] message:@"the objects came over"];

    /* The token still points behind everything that has happened since. */
    var fresh = [CPEntityDescription insertNewObjectForEntityForName:@"Note"
                                                          inManagedObjectContext:ctx];
    [fresh setValue:@"after the migration" forKey:@"text"];
    [self assertTrue:[ctx save:@ref(err)]];

    var newer = [[ctx executeRequest:
        [CPPersistentHistoryChangeRequest fetchHistoryAfterToken:before] error:@ref(err)] result];

    [self assert:1 equals:CDChangeCount(newer)];

    [psc removePersistentStore:migrated error:nil];
}

/* Two source entities mapped into one destination entity - a merge, which
   no inferred mapping model produces, so this one is built by hand.  Each
   source entity counts its primary keys from 1, so the history's keys only
   mean anything together with the entity they came from: carried over by
   the destination entity's name, the two key spaces would be one and each
   entity's history would land on the other's objects. */
- (void)testMergingTwoEntitiesKeepsEachOnesHistory
{
    var err = nil;

    /* The source: two entities that know nothing of each other. */
    var sourceModel = [[CPManagedObjectModel alloc] init];
    var sourceEntities = [CPMutableArray array];

    for (var name of CDEach([CPArray arrayWithObjects:@"Employee", @"Contractor", nil])) {
        var who = [[CPAttributeDescription alloc] init];
        [who setName:@"name"];
        [who setAttributeType:CPStringAttributeType];
        [who setOptional:YES];
        var entity = [[CPEntityDescription alloc] init];
        [entity setName:name];
        [entity setManagedObjectClassName:@"CPManagedObject"];
        [entity setProperties:[CPArray arrayWithObject:who]];
        [sourceEntities addObject:entity];
    }
    [sourceModel setEntities:sourceEntities];

    /* The destination: one entity for both. */
    var who = [[CPAttributeDescription alloc] init];
    [who setName:@"name"];
    [who setAttributeType:CPStringAttributeType];
    [who setOptional:YES];
    var person = [[CPEntityDescription alloc] init];
    [person setName:@"Person"];
    [person setManagedObjectClassName:@"CPManagedObject"];
    [person setProperties:[CPArray arrayWithObject:who]];
    var destinationModel = [[CPManagedObjectModel alloc] init];
    [destinationModel setEntities:[CPArray arrayWithObject:person]];

    /* One of each, so both are row 1 of their own table, then both
       changed - whichever way round a collision fell, one of these two
       changes would name the wrong object. */
    var sourcePath = [[self storePath] stringByAppendingString:@"-merge-source"];
    var sourceURL = [CPURL fileURLWithPath:sourcePath];
    var options = [CPDictionary dictionaryWithObject:[CPNumber numberWithBool:YES]
                                                        forKey:CPPersistentHistoryTrackingKey];
    var sourcePSC = [[CPPersistentStoreCoordinator alloc]
                                                  initWithManagedObjectModel:sourceModel];

    [self assertNotNull:[sourcePSC addPersistentStoreWithType:CDIDBTestStoreType configuration:nil
                                                      URL:sourceURL options:options error:@ref(err)]];

    var sourceCtx = [[CPManagedObjectContext alloc] init];
    [sourceCtx setPersistentStoreCoordinator:sourcePSC];

    var employee = [CPEntityDescription insertNewObjectForEntityForName:@"Employee"
                                                             inManagedObjectContext:sourceCtx];
    [employee setValue:@"Ada" forKey:@"name"];
    var contractor = [CPEntityDescription insertNewObjectForEntityForName:@"Contractor"
                                                               inManagedObjectContext:sourceCtx];
    [contractor setValue:@"Grace" forKey:@"name"];
    [self assertTrue:[sourceCtx save:@ref(err)]];

    [employee setValue:@"Ada, employed" forKey:@"name"];
    [contractor setValue:@"Grace, contracted" forKey:@"name"];
    [self assertTrue:[sourceCtx save:@ref(err)]];

    /* The mapping model: one entity mapping per source entity, both
       landing in Person. */
    var entityMappings = [CPMutableArray array];

    for (var name of CDEach([CPArray arrayWithObjects:@"Employee", @"Contractor", nil])) {
        var nameMapping = [[CPPropertyMapping alloc] init];
        [nameMapping setName:@"name"];
        [nameMapping setValueExpression:[CPExpression expressionWithFormat:@"$source.name"]];

        var mapping = [[CPEntityMapping alloc] init];
        [mapping setName:[@"Merge" stringByAppendingString:name]];
        [mapping setMappingType:CPTransformEntityMappingType];
        [mapping setSourceEntityName:name];
        [mapping setSourceEntityVersionHash:[[[sourceModel entitiesByName] objectForKey:name] versionHash]];
        [mapping setDestinationEntityName:@"Person"];
        [mapping setDestinationEntityVersionHash:[[[destinationModel entitiesByName] objectForKey:@"Person"] versionHash]];
        [mapping setAttributeMappings:[CPArray arrayWithObject:nameMapping]];
        [entityMappings addObject:mapping];
    }

    var mapping = [[CPMappingModel alloc] init];
    [mapping setEntityMappings:entityMappings];

    [self setCtx:nil];
    [self assertTrue:[sourcePSC removePersistentStore:[[sourcePSC persistentStores] lastObject] error:@ref(err)]];

    var destinationPath = [[self storePath] stringByAppendingString:@"-merge"];
    var destinationURL = [CPURL fileURLWithPath:destinationPath];
    var manager = [[CPMigrationManager alloc] initWithSourceModel:sourceModel
                                                                destinationModel:destinationModel];

    [self assertTrue:[manager migrateStoreFromURL:sourceURL type:CDIDBTestStoreType options:options
                              withMappingModel:mapping toDestinationURL:destinationURL
                               destinationType:CDIDBTestStoreType destinationOptions:options error:@ref(err)]];
    [manager reset];

    var psc = [[CPPersistentStoreCoordinator alloc]
                                            initWithManagedObjectModel:destinationModel];

    [self assertNotNull:[psc addPersistentStoreWithType:CDIDBTestStoreType configuration:nil
                                                URL:destinationURL options:options error:@ref(err)]];

    var ctx = [[CPManagedObjectContext alloc] init];
    [ctx setPersistentStoreCoordinator:psc];

    var people = [CPFetchRequest fetchRequestWithEntityName:@"Person"];
    [self assert:2 equals:[ctx countForFetchRequest:people error:nil] message:@"both came over"];

    /* Every change that names an object must name the one it belonged to:
       the names travelled with the objects, so each change's object
       carries the name whose entity the change came from. */
    var changed = [CPMutableSet set];
    var transactions = [[ctx executeRequest:
        [CPPersistentHistoryChangeRequest fetchHistoryAfterDate:[CPDate distantPast]] error:@ref(err)] result];

    [self assertNotNull:transactions];
    for (var transaction of CDEach(transactions)) {
        for (var change of CDEach([transaction changes])) {
            var object = [ctx existingObjectWithID:[change changedObjectID] error:nil];

            if (object != nil)
                [changed addObject:[object valueForKey:@"name"]];
        }
    }

    [self assert:([CPSet setWithObjects:@"Ada, employed", @"Grace, contracted", nil]) equals:changed message:@"each entity's history landed on its own objects"];

    [psc removePersistentStore:[[psc persistentStores] lastObject] error:nil];

    var fm = [CPFileManager defaultManager];
    for (var suffix of CDEach([CPArray arrayWithObjects:@"", @"-wal", @"-shm", nil])) {
        [fm removeItemAtPath:[sourcePath stringByAppendingString:suffix] error:nil];
        [fm removeItemAtPath:[destinationPath stringByAppendingString:suffix] error:nil];
    }
}

/* History that has been purged leaves its numbering spent: the rows are
   gone, but the numbers are not to be handed out again, since a consumer
   may still hold a token naming one of them.  Arbitrated on macOS, where
   a store purged of transactions 1 to 3 and then migrated goes on at 4 -
   so the source's sequence, and not just its surviving rows, has to come
   over.  (Apple also answers a token from before the purge with
   CPPersistentHistoryTokenExpiredError, 134301, which this port does not
   have; the numbering is what is checked here.) */
- (void)testMigrationKeepsNumberingAbovePurgedHistory
{
    var err = nil;

    [self insertNoteWithText:@"one"];
    [self assertTrue:[[self ctx] save:@ref(err)]];
    [self insertNoteWithText:@"two"];
    [self assertTrue:[[self ctx] save:@ref(err)]];
    [self insertNoteWithText:@"three"];
    [self assertTrue:[[self ctx] save:@ref(err)]];

    /* How far the numbering had got when the purge took it all away. */
    var purgedThrough = [[[self fetchAllTransactions] lastObject] transactionNumber];

    [self assert:3 equals:purgedThrough];

    /* Every transaction so far goes; their numbers do not come back. */
    var purge =
        [CPPersistentHistoryChangeRequest deleteHistoryBeforeDate:[CPDate distantFuture]];

    [self assertNotNull:[[self ctx] executeRequest:purge error:@ref(err)]];
    [self assert:0 equals:([[self fetchAllTransactions] count]) || 0];

    var store = [[[self psc] persistentStores] lastObject];
    var sourceURL = [store URL];

    [self setCtx:nil];
    [self assertTrue:[[self psc] removePersistentStore:store error:@ref(err)]];

    var migratedModel = [self makeModelWithMood];
    var mapping = [CPMappingModel inferredMappingModelForSourceModel:[self model]
                                                                destinationModel:migratedModel
                                                                           error:@ref(err)];
    [self assertNotNull:mapping];

    var destinationPath = [[self storePath] stringByAppendingString:@"-purged"];
    var destinationURL = [CPURL fileURLWithPath:destinationPath];
    var options = [CPDictionary dictionaryWithObject:[CPNumber numberWithBool:YES]
                                                        forKey:CPPersistentHistoryTrackingKey];
    var manager = [[CPMigrationManager alloc] initWithSourceModel:[self model]
                                                                destinationModel:migratedModel];

    [self assertTrue:[manager migrateStoreFromURL:sourceURL type:CDIDBTestStoreType options:options
                              withMappingModel:mapping toDestinationURL:destinationURL
                               destinationType:CDIDBTestStoreType destinationOptions:options error:@ref(err)]];

    var psc = [[CPPersistentStoreCoordinator alloc]
                                            initWithManagedObjectModel:migratedModel];
    var migrated = [psc addPersistentStoreWithType:CDIDBTestStoreType configuration:nil
                                                              URL:destinationURL options:options error:@ref(err)];

    [self assertNotNull:migrated];

    var ctx = [[CPManagedObjectContext alloc] init];
    [ctx setPersistentStoreCoordinator:psc];

    var fresh = [CPEntityDescription insertNewObjectForEntityForName:@"Note"
                                                          inManagedObjectContext:ctx];
    [fresh setValue:@"after the migration" forKey:@"text"];
    [self assertTrue:[ctx save:@ref(err)]];

    var transactions = [[ctx executeRequest:
        [CPPersistentHistoryChangeRequest fetchHistoryAfterDate:[CPDate distantPast]] error:@ref(err)] result];

    [self assert:2 equals:[transactions count]];
    for (var transaction of CDEach(transactions))
        [self assertTrue:([transaction transactionNumber]) > (purgedThrough)];

    [psc removePersistentStore:migrated error:nil];
    var fm = [CPFileManager defaultManager];
    for (var suffix of CDEach([CPArray arrayWithObjects:@"", @"-wal", @"-shm", nil]))
        [fm removeItemAtPath:[destinationPath stringByAppendingString:suffix] error:nil];
}

/* An atomic store writes its metadata as part of saving, so a migration
   into one has to carry the metadata over before that save: afterwards it
   would live in the store object and never reach the file. */
- (void)fileStore_testMigrationIntoAnAtomicStoreWritesTheCarriedMetadata
{
    var err = nil;
    var sourcePath = [[self storePath] stringByAppendingString:@"-atomic-source.xml"];
    var sourceURL = [CPURL fileURLWithPath:sourcePath];
    var sourcePSC = [[CPPersistentStoreCoordinator alloc]
                                                  initWithManagedObjectModel:[self model]];
    var source = [sourcePSC addPersistentStoreWithType:CPXMLStoreType configuration:nil
                                                                 URL:sourceURL options:nil error:@ref(err)];

    [self assertNotNull:source];

    var sourceCtx = [[CPManagedObjectContext alloc] init];
    [sourceCtx setPersistentStoreCoordinator:sourcePSC];
    var note = [CPEntityDescription insertNewObjectForEntityForName:@"Note"
                                                         inManagedObjectContext:sourceCtx];
    [note setValue:@"carried" forKey:@"text"];

    var metadata = [[sourcePSC metadataForPersistentStore:source] mutableCopy];
    [metadata setObject:@"kept across" forKey:@"CDTestApplicationKey"];
    [sourcePSC setMetadata:metadata forPersistentStore:source];
    [self assertTrue:[sourceCtx save:@ref(err)]];

    var uuid = [[sourcePSC metadataForPersistentStore:source] objectForKey:CPStoreUUIDKey];

    [self assertNotNull:uuid];
    [self assertTrue:[sourcePSC removePersistentStore:source error:@ref(err)]];

    var migratedModel = [self makeModelWithMood];
    var mapping = [CPMappingModel inferredMappingModelForSourceModel:[self model]
                                                                destinationModel:migratedModel
                                                                           error:@ref(err)];
    [self assertNotNull:mapping];

    var destinationPath = [[self storePath] stringByAppendingString:@"-atomic.xml"];
    var destinationURL = [CPURL fileURLWithPath:destinationPath];
    var manager = [[CPMigrationManager alloc] initWithSourceModel:[self model]
                                                                destinationModel:migratedModel];

    [self assertTrue:[manager migrateStoreFromURL:sourceURL type:CPXMLStoreType options:nil
                              withMappingModel:mapping toDestinationURL:destinationURL
                               destinationType:CPXMLStoreType destinationOptions:nil error:@ref(err)]];
    [manager reset];

    /* Read from the file, not from the store object that was just written. */
    var onDisk = [CPPersistentStoreCoordinator
        metadataForPersistentStoreOfType:CPXMLStoreType URL:destinationURL error:@ref(err)];

    [self assert:@"kept across" equals:[onDisk objectForKey:@"CDTestApplicationKey"]];
    [self assert:uuid equals:[onDisk objectForKey:CPStoreUUIDKey] message:@"the same store, on disk"];
    [self assertTrue:[migratedModel isConfiguration:nil compatibleWithStoreMetadata:onDisk] message:@"stamped with the model migrated to"];

    var fm = [CPFileManager defaultManager];

    [fm removeItemAtPath:sourcePath error:nil];
    [fm removeItemAtPath:destinationPath error:nil];
}

@end
