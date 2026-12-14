@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"
@import "CDIndexedDBTestSupport.j"

var CDSharedStoreNumber = 0;

/* Two stacks on one database (CoreData/CDIndexedDBPersistentStore.j): two
   coordinators in a page, which is also what two pages of an origin are
   to each other but for the channel their doorbell rings through.  Each
   has its own store, with its own nodes and its own copy of the history;
   what one writes the other reads from the database. */
@implementation CDIndexedDBSharedDatabaseTest : OJTestCase
{
    CPManagedObjectModel model;
    CPURL                url;
    CPArray              told;       /* the coordinators a remote change was told of, in order */
    CPArray              failures;
    Function             whenTold;   /* what is asked at the moment of a notification */
}

- (void)setUp
{
    var title = [[CPAttributeDescription alloc] init];
    [title setName:@"title"];
    [title setAttributeType:CPStringAttributeType];
    [title setOptional:YES];
    [title setPreservesValueInHistoryOnDeletion:YES];

    var text = [[CPAttributeDescription alloc] init];
    [text setName:@"text"];
    [text setAttributeType:CPStringAttributeType];
    [text setOptional:YES];

    var folder = [[CPEntityDescription alloc] init];
    [folder setName:@"Folder"];
    [folder setManagedObjectClassName:@"CPManagedObject"];

    var item = [[CPEntityDescription alloc] init];
    [item setName:@"Item"];
    [item setManagedObjectClassName:@"CPManagedObject"];

    var items = [[CPRelationshipDescription alloc] init];
    [items setName:@"items"];
    [items setDestinationEntity:item];
    [items setMaxCount:0];
    [items setOptional:YES];
    [items setDeleteRule:CPNullifyDeleteRule];

    var owner = [[CPRelationshipDescription alloc] init];
    [owner setName:@"folder"];
    [owner setDestinationEntity:folder];
    [owner setMaxCount:1];
    [owner setOptional:YES];
    [items setInverseRelationship:owner];
    [owner setInverseRelationship:items];

    [folder setProperties:[title, items]];
    [item setProperties:[text, owner]];

    model = [[CPManagedObjectModel alloc] init];
    [model setEntities:[folder, item]];

    url = [CPURL URLWithString:@"coredata://stores/shared-" + (++CDSharedStoreNumber)];
    told = [];
    failures = [];
    whenTold = nil;

    [[CPNotificationCenter defaultCenter] addObserver:self selector:@selector(remoteChange:) name:CPPersistentStoreRemoteChangeNotification object:nil];
    [[CPNotificationCenter defaultCenter] addObserver:self selector:@selector(storeDidFail:) name:CDIndexedDBStoreDidFailToWriteNotification object:nil];
}

- (void)tearDown
{
    [[CPNotificationCenter defaultCenter] removeObserver:self];
    CDIDBSettle();
}

- (void)remoteChange:(CPNotification)note
{
    told.push([note object]);

    if (whenTold != nil)
        whenTold(note);
}

- (void)storeDidFail:(CPNotification)note
{
    failures.push([[note userInfo] objectForKey:CPUnderlyingErrorKey]);
}

/* A stack of its own on the database: a coordinator, its store, a
   context that writes under the author's name. */
- (CPManagedObjectContext)stackOf:(CPString)author
{
    return [self stackOf:author options:@{ CPPersistentHistoryTrackingKey: YES, CPPersistentStoreRemoteChangeNotificationPostOptionKey: YES }];
}

- (CPManagedObjectContext)stackOf:(CPString)author options:(CPDictionary)options
{
    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model],
        description = [CPPersistentStoreDescription persistentStoreDescriptionWithURL:url],
        answered = NO,
        addError = nil,
        keys = [options allKeys];

    for (var index = 0; index < [keys count]; index++)
        [description setOption:[options objectForKey:keys[index]] forKey:keys[index]];

    [description setType:CDIndexedDBStoreType];
    [coordinator addPersistentStoreWithDescription:description completionHandler:function(aDescription, error)
    {
        answered = YES;
        addError = error;
    }];

    [self assertTrue:CDIDBWaitFor(function() { return answered; }) message:@"the handler is called"];
    [self assertNull:addError message:[addError description]];

    var context = [[CPManagedObjectContext alloc] init];

    [context setPersistentStoreCoordinator:coordinator];
    [context setTransactionAuthor:author];

    return context;
}

- (CDIndexedDBPersistentStore)storeOf:(CPManagedObjectContext)context
{
    return [[context persistentStoreCoordinator] persistentStores][0];
}

- (void)save:(CPManagedObjectContext)context
{
    var error = nil;

    [self assertTrue:[context save:@ref(error)] message:[error description]];
}

/* The database has answered everything asked of it, and what that led
   to. */
- (void)settle
{
    for (var turns = 0; turns < 20; turns++)
    {
        CDIDBSettle();
        [[CPRunLoop mainRunLoop] limitDateForMode:CPDefaultRunLoopMode];
    }

    [self assert:[] equals:failures];
}

- (CPArray)historyOf:(CPManagedObjectContext)context
{
    return [self historyOf:context after:nil];
}

- (CPArray)historyOf:(CPManagedObjectContext)context after:(CPPersistentHistoryToken)token
{
    var error = nil,
        request = (token != nil) ? [CPPersistentHistoryChangeRequest fetchHistoryAfterToken:token]
                                 : [CPPersistentHistoryChangeRequest fetchHistoryAfterDate:[CPDate distantPast]],
        result = [context executeRequest:request error:@ref(error)];

    [self assertNotNull:result message:[error description]];

    return [result result];
}

- (CPArray)titlesIn:(CPManagedObjectContext)context
{
    var request = [CPFetchRequest fetchRequestWithEntityName:@"Folder"];

    [request setSortDescriptors:[[CPSortDescriptor sortDescriptorWithKey:@"title" ascending:YES]]];

    return [[context executeFetchRequest:request error:nil] valueForKey:@"title"];
}

- (CPManagedObject)insertFolder:(CPString)title in:(CPManagedObjectContext)context
{
    var folder = [CPEntityDescription insertNewObjectForEntityForName:@"Folder" inManagedObjectContext:context];

    [folder setValue:title forKey:@"title"];

    return folder;
}

- (CPManagedObject)insertItem:(CPString)text of:(CPManagedObject)folder in:(CPManagedObjectContext)context
{
    var item = [CPEntityDescription insertNewObjectForEntityForName:@"Item" inManagedObjectContext:context];

    [item setValue:text forKey:@"text"];
    [item setValue:folder forKey:@"folder"];

    return item;
}

/* --- what one stack writes, the other reads ------------------------------ */

- (void)testTwoStacksOnADatabaseAreOneStore
{
    var alice = [self stackOf:@"alice"],
        bob = [self stackOf:@"bob"];

    [self assert:[[self storeOf:alice] identifier] equals:[[self storeOf:bob] identifier] message:@"the first to open the database names the store"];
    [self assertFalse:[alice persistentStoreCoordinator] === [bob persistentStoreCoordinator]];
}

/* By the time the notification is posted the other stack's store is
   current: its history answers at once with the transaction, and a fetch
   with the row. */
- (void)testASaveIsReadByTheOtherStackAndThenToldOf
{
    var alice = [self stackOf:@"alice"],
        bob = [self stackOf:@"bob"],
        seen = nil;

    whenTold = function(note)
    {
        if ([note object] !== [bob persistentStoreCoordinator])
            return;

        seen = { history: [self historyOf:bob], titles: [self titlesIn:bob], token: [[note userInfo] objectForKey:CPPersistentHistoryTokenKey] };
    };

    [self insertFolder:@"inbox" in:alice];
    [self save:alice];

    [self assert:[[alice persistentStoreCoordinator]] equals:told message:@"the stack that saved is told at once, as ever"];
    [self assert:[] equals:[self titlesIn:bob] message:@"and the other not before the database has it"];
    [self assert:0 equals:[[self historyOf:bob] count]];

    [self assertTrue:CDIDBWaitFor(function() { return seen != nil; }) message:@"the other stack is told"];
    [self assert:[@"inbox"] equals:seen.titles];
    [self assert:1 equals:[seen.history count]];
    [self assert:@"alice" equals:[seen.history[0] author]];
    [self assert:1 equals:[seen.history[0] transactionNumber]];
    [self assert:[[bob persistentStoreCoordinator] currentPersistentHistoryTokenFromStores:nil] equals:seen.token];

    [self settle];
    [self assert:2 equals:told.length message:@"each stack once"];
}

/* The canonical consumer: what is new, from other writers, merged into
   the context - an insertion, a change, a deletion with its tombstone. */
- (void)testAnotherStacksChangesAreMergedThroughHistory
{
    var alice = [self stackOf:@"alice"],
        bob = [self stackOf:@"bob"],
        folder = [self insertFolder:@"inbox" in:alice],
        item = [self insertItem:@"one" of:folder in:alice],
        token = nil,
        merge = function()
        {
            var request = [CPPersistentHistoryChangeRequest fetchHistoryAfterToken:token],
                others = [CPFetchRequest fetchRequestWithEntityName:@"Transaction"];

            [others setEntity:[CPPersistentHistoryTransaction entityDescriptionWithContext:bob]];
            [others setPredicate:[CPPredicate predicateWithFormat:@"author != %@", @"bob"]];
            [request setFetchRequest:others];

            var transactions = [[bob executeRequest:request error:nil] result];

            for (var index = 0; index < [transactions count]; index++)
                [bob mergeChangesFromContextDidSaveNotification:[transactions[index] objectIDNotification]];

            token = [[bob persistentStoreCoordinator] currentPersistentHistoryTokenFromStores:nil];

            return transactions;
        };

    [bob setStalenessInterval:0];
    [self save:alice];
    [self settle];
    [self assert:1 equals:[merge() count]];

    var bobsFolder = [bob objectWithID:[folder objectID]],
        bobsItem = [bob objectWithID:[item objectID]];

    [self assert:@"inbox" equals:[bobsFolder valueForKey:@"title"]];
    [self assert:[@"one"] equals:[[[bobsFolder valueForKey:@"items"] allObjects] valueForKey:@"text"] message:@"a relationship is read as its rows are"];
    [self assertTrue:[bobsItem valueForKey:@"folder"] === bobsFolder];

    /* a change */
    [folder setValue:@"Inbox" forKey:@"title"];
    [self insertItem:@"two" of:folder in:alice];
    [self save:alice];
    [self assert:@"inbox" equals:[bobsFolder valueForKey:@"title"]];
    [self settle];

    var transactions = merge();

    [self assert:1 equals:[transactions count]];
    [self assert:@"Inbox" equals:[bobsFolder valueForKey:@"title"] message:@"the merge refreshes the registered object"];
    [self assert:2 equals:[[bobsFolder valueForKey:@"items"] count]];

    /* bob's own save is not his to merge, and alice reads it */
    [bobsItem setValue:@"uno" forKey:@"text"];
    [self save:bob];
    [self settle];
    [self assert:0 equals:[merge() count]];
    [alice refreshObject:item mergeChanges:NO];
    [self assert:@"uno" equals:[item valueForKey:@"text"]];
    [self assert:[@"alice", @"alice", @"bob"] equals:[[self historyOf:alice] valueForKey:@"author"]];
    [self assert:[1, 2, 3] equals:[[self historyOf:alice] valueForKey:@"transactionNumber"]];

    /* a deletion, with what the tombstone keeps */
    [alice deleteObject:folder];
    [self save:alice];
    [self settle];
    transactions = merge();
    [self assert:1 equals:[transactions count]];

    var deletion = [[[transactions[0] changes] filteredArrayUsingPredicate:[CPPredicate predicateWithFormat:@"changeType == %d", CPPersistentHistoryChangeTypeDelete]] objectAtIndex:0];

    [self assert:@"Inbox" equals:[[deletion tombstone] objectForKey:@"title"]];
    [self assert:[] equals:[self titlesIn:bob]];
    [self assertNull:[bobsItem valueForKey:@"folder"] message:@"what referred to the deleted object was written with it"];

    /* and all of it is what a store opened afterwards reads */
    var carol = [self stackOf:@"carol"];

    [self assert:[1, 2, 3, 4] equals:[[self historyOf:carol] valueForKey:@"transactionNumber"]];
    [self assert:[] equals:[self titlesIn:carol]];
}

/* --- numbers -------------------------------------------------------------- */

/* Each numbers its transaction after the last it knows, which is the
   same; the second to reach the database takes the next number there. */
- (void)testTwoStacksSavingAtOnceDoNotShareANumber
{
    var alice = [self stackOf:@"alice"],
        bob = [self stackOf:@"bob"];

    [self insertFolder:@"first" in:alice];
    [self save:alice];
    [self settle];

    var before = [[bob persistentStoreCoordinator] currentPersistentHistoryTokenFromStores:nil];

    [self insertFolder:@"alices" in:alice];
    [self insertFolder:@"bobs" in:bob];
    [self save:alice];
    [self save:bob];

    /* what each was given at once */
    [self assert:[1, 2] equals:[[self historyOf:alice] valueForKey:@"transactionNumber"]];
    [self assert:[1, 2] equals:[[self historyOf:bob] valueForKey:@"transactionNumber"]];

    var provisional = [[bob persistentStoreCoordinator] currentPersistentHistoryTokenFromStores:nil];

    [self settle];

    var alices = [self historyOf:alice],
        bobs = [self historyOf:bob];

    [self assert:[1, 2, 3] equals:[alices valueForKey:@"transactionNumber"]];
    [self assert:[1, 2, 3] equals:[bobs valueForKey:@"transactionNumber"]];
    [self assert:[@"alice", @"alice", @"bob"] equals:[alices valueForKey:@"author"] message:@"in the order they reached the database"];
    [self assert:[@"alice", @"alice", @"bob"] equals:[bobs valueForKey:@"author"]];
    [self assert:[@"alices", @"bobs", @"first"] equals:[self titlesIn:alice]];
    [self assert:[@"alices", @"bobs", @"first"] equals:[self titlesIn:bob]];

    /* the changes' numbers are the database's too */
    var changeIDs = [];

    for (var index = 0; index < [bobs count]; index++)
        changeIDs = changeIDs.concat([[bobs[index] changes] valueForKey:@"changeID"]);

    [self assert:[1, 2, 3] equals:changeIDs];

    /* A token bob took of his own transaction while it was still
       numbered 2 stands before it now: alice's 2 is not passed over. */
    [self assert:[@"alice", @"bob"] equals:[[self historyOf:bob after:provisional] valueForKey:@"author"]];
    [self assert:[@"alice", @"bob"] equals:[[self historyOf:bob after:before] valueForKey:@"author"]];
    [self assert:[] equals:[[self historyOf:bob after:[[bob persistentStoreCoordinator] currentPersistentHistoryTokenFromStores:nil]] valueForKey:@"author"]];

    /* the database has what both have, and says of the numbers that
       changed to a store opened later */
    var carol = [self stackOf:@"carol"];

    [self assert:[@"alice", @"alice", @"bob"] equals:[[self historyOf:carol] valueForKey:@"author"]];
    [self assert:[@"alices", @"bobs", @"first"] equals:[self titlesIn:carol]];
    [self assert:[@"alice", @"bob"] equals:[[self historyOf:carol after:provisional] valueForKey:@"author"]];

    /* and the numbers go on from the database's last, for each */
    [self insertFolder:@"later" in:alice];
    [self save:alice];
    [self settle];
    [self insertFolder:@"latest" in:bob];
    [self save:bob];
    [self settle];
    [self assert:[1, 2, 3, 4, 5] equals:[[self historyOf:carol] valueForKey:@"transactionNumber"]];
    [self assert:[@"alice", @"alice", @"bob", @"alice", @"bob"] equals:[[self historyOf:alice] valueForKey:@"author"]];
}

/* Several saves of each before the database answers any. */
- (void)testManySavesOfTwoStacksAreAllKeptInOneOrder
{
    var alice = [self stackOf:@"alice"],
        bob = [self stackOf:@"bob"],
        expected = [];

    for (var round = 0; round < 3; round++)
    {
        for (var index = 0; index < 3; index++)
        {
            [self insertFolder:@"a" + round + index in:alice];
            [self save:alice];
            [self insertFolder:@"b" + round + index in:bob];
            [self save:bob];
            expected.push(@"a" + round + index, @"b" + round + index);
        }

        [self settle];
    }

    expected.sort();

    var carol = [self stackOf:@"carol"],
        numbers = [[self historyOf:carol] valueForKey:@"transactionNumber"];

    [self assert:18 equals:[numbers count]];
    [self assert:numbers equals:[[self historyOf:alice] valueForKey:@"transactionNumber"]];
    [self assert:numbers equals:[[self historyOf:bob] valueForKey:@"transactionNumber"]];
    [self assert:[[self historyOf:carol] valueForKey:@"author"] equals:[[self historyOf:alice] valueForKey:@"author"]];
    [self assert:[[self historyOf:carol] valueForKey:@"author"] equals:[[self historyOf:bob] valueForKey:@"author"]];

    for (var index = 0; index < [numbers count]; index++)
        [self assert:index + 1 equals:numbers[index]];

    [self assert:expected equals:[self titlesIn:alice]];
    [self assert:expected equals:[self titlesIn:bob]];
    [self assert:expected equals:[self titlesIn:carol]];
}

/* Neither can ask the other, and a reference is for good. */
- (void)testTwoStacksDoNotGiveTheSameReference
{
    var alice = [self stackOf:@"alice"],
        bob = [self stackOf:@"bob"],
        alices = [self insertFolder:@"alices" in:alice],
        bobs = [self insertFolder:@"bobs" in:bob];

    [self save:alice];
    [self save:bob];
    [self assertFalse:[[alices objectID] isEqual:[bobs objectID]] message:[[[alices objectID] URIRepresentation] absoluteString]];
    [self assertFalse:[[[alices objectID] URIRepresentation] isEqual:[[bobs objectID] URIRepresentation]]];

    [self settle];
    [self assert:[@"alices", @"bobs"] equals:[self titlesIn:[self stackOf:@"carol"]]];
}

/* --- purging -------------------------------------------------------------- */

- (void)testAPurgeIsTheOtherStacksToo
{
    var alice = [self stackOf:@"alice"],
        bob = [self stackOf:@"bob"];

    [self insertFolder:@"one" in:alice];
    [self save:alice];
    [self settle];

    var first = [[bob persistentStoreCoordinator] currentPersistentHistoryTokenFromStores:nil];

    [self insertFolder:@"two" in:bob];
    [self save:bob];
    [self insertFolder:@"three" in:bob];
    [self save:bob];
    [self settle];

    var last = [[bob persistentStoreCoordinator] currentPersistentHistoryTokenFromStores:nil],
        error = nil;

    [self assert:3 equals:[[self historyOf:alice] count]];
    told = [];
    [self assertNotNull:[bob executeRequest:[CPPersistentHistoryChangeRequest deleteHistoryBeforeToken:last] error:@ref(error)] message:[error description]];
    [self assert:[3] equals:[[self historyOf:bob] valueForKey:@"transactionNumber"]];
    [self assert:3 equals:[[self historyOf:alice] count] message:@"not before the database has it"];

    [self settle];
    [self assert:[3] equals:[[self historyOf:alice] valueForKey:@"transactionNumber"]];
    [self assert:[[alice persistentStoreCoordinator]] equals:told message:@"and the other stack is told that its history changed"];

    /* a token of what was purged has expired, for both */
    [self assertNull:[alice executeRequest:[CPPersistentHistoryChangeRequest fetchHistoryAfterToken:first] error:@ref(error)]];
    [self assert:CPPersistentHistoryTokenExpiredError equals:[error code]];

    /* and the numbers are spent for both */
    [self insertFolder:@"four" in:alice];
    [self save:alice];
    [self settle];
    [self assert:[3, 4] equals:[[self historyOf:bob] valueForKey:@"transactionNumber"]];
    [self assert:[3, 4] equals:[[self historyOf:[self stackOf:@"carol"]] valueForKey:@"transactionNumber"]];
}

/* What was written and purged before the other stack read it: the
   history cannot say what changed, so the rows are all read. */
- (void)testATransactionPurgedBeforeItWasReadStillChangesTheRows
{
    var alice = [self stackOf:@"alice"],
        bob = [self stackOf:@"bob"],
        kept = [self insertFolder:@"kept" in:alice],
        gone = [self insertFolder:@"gone" in:alice],
        error = nil;

    [self save:alice];
    [self settle];
    [self assert:[@"gone", @"kept"] equals:[self titlesIn:bob]];

    [kept setValue:@"changed" forKey:@"title"];
    [alice deleteObject:gone];
    [self insertFolder:@"new" in:alice];
    [self save:alice];
    [self assertNotNull:[alice executeRequest:[CPPersistentHistoryChangeRequest deleteHistoryBeforeDate:[CPDate dateWithTimeIntervalSinceNow:60]] error:@ref(error)] message:[error description]];
    [self settle];

    [self assert:0 equals:[[self historyOf:bob] count]];

    /* no history to merge: what the context had read it reads again */
    [bob refreshAllObjects];
    [self assert:[@"changed", @"new"] equals:[self titlesIn:bob]];

    [self insertFolder:@"bobs" in:bob];
    [self save:bob];
    [self settle];
    [self assert:[3] equals:[[self historyOf:alice] valueForKey:@"transactionNumber"]];
    [self assert:[@"bobs", @"changed", @"new"] equals:[self titlesIn:alice]];
}

/* --- batch requests ------------------------------------------------------- */

/* A batch delete takes the deleted rows out of the rows that referred to
   them, which are no change of its transaction: they are read with it. */
- (void)testABatchRequestIsTheOtherStacksToo
{
    var alice = [self stackOf:@"alice"],
        bob = [self stackOf:@"bob"],
        folder = [self insertFolder:@"inbox" in:alice],
        error = nil;

    [self insertItem:@"one" of:folder in:alice];
    [self insertItem:@"two" of:folder in:alice];
    [self save:alice];
    [self settle];

    var bobsFolder = [bob objectWithID:[folder objectID]];

    [self assert:2 equals:[[bobsFolder valueForKey:@"items"] count]];

    var fetch = [CPFetchRequest fetchRequestWithEntityName:@"Item"];

    [fetch setPredicate:[CPPredicate predicateWithFormat:@"text == 'one'"]];
    [self assertNotNull:[alice executeRequest:[[CPBatchDeleteRequest alloc] initWithFetchRequest:fetch] error:@ref(error)] message:[error description]];
    [self assertNotNull:[alice executeRequest:[[CPBatchInsertRequest alloc] initWithEntityName:@"Folder" objects:[@{ @"title": @"batched" }]] error:@ref(error)] message:[error description]];
    [self settle];

    [bob refreshObject:bobsFolder mergeChanges:NO];
    [self assert:[@"two"] equals:[[[bobsFolder valueForKey:@"items"] allObjects] valueForKey:@"text"]];
    [self assert:[@"batched", @"inbox"] equals:[self titlesIn:bob]];
    [self assert:[@"alice", @"alice", @"alice"] equals:[[self historyOf:bob] valueForKey:@"author"]];
}

/* --- who is told ---------------------------------------------------------- */

/* The option asks for the notification; the history is what has a store
   read the others' writes. */
- (void)testAStoreThatDoesNotPostIsCurrentAllTheSame
{
    var alice = [self stackOf:@"alice"],
        quiet = [self stackOf:@"quiet" options:@{ CPPersistentHistoryTrackingKey: YES }];

    [self insertFolder:@"inbox" in:alice];
    [self save:alice];
    [self settle];

    [self assert:[[alice persistentStoreCoordinator]] equals:told];
    [self assert:[@"inbox"] equals:[self titlesIn:quiet]];
    [self assert:1 equals:[[self historyOf:quiet] count]];
}

/* A store that was removed hears nothing more, and is not in the way. */
- (void)testARemovedStoreIsNotToldAnyMore
{
    var alice = [self stackOf:@"alice"],
        bob = [self stackOf:@"bob"],
        coordinator = [bob persistentStoreCoordinator];

    [self assertTrue:[coordinator removePersistentStore:[self storeOf:bob] error:nil]];
    [self insertFolder:@"inbox" in:alice];
    [self save:alice];
    [self settle];
    [self assert:[[alice persistentStoreCoordinator]] equals:told];
    [self assert:[@"inbox"] equals:[self titlesIn:[self stackOf:@"carol"]]];
}

@end
