@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"

// Translated from FreeCoreData's Tests/NSManagedObjectContextTests.m (CPManagedObjectContextTest).
/* CPManagedObjectContextTests - basic context tests. */



@implementation CPManagedObjectContextTest : OJTestCase
{
    CPManagedObjectModel model @accessors;
    CPPersistentStoreCoordinator psc @accessors;
    CPManagedObjectContext ctx @accessors;
}

- (void)setUp
{
    [self setModel:[[CPManagedObjectModel alloc] init]];
    [self setPsc:[[CPPersistentStoreCoordinator alloc]
                     initWithManagedObjectModel:[self model]]];
    var err = nil;
    [[self psc] addPersistentStoreWithType:CPInMemoryStoreType
                           configuration:nil URL:nil options:nil error:@ref(err)];
    [self setCtx:[[CPManagedObjectContext alloc] init]];
    [[self ctx] setPersistentStoreCoordinator:[self psc]];
}

- (void)tearDown
{
    [self setCtx:nil];
    [self setPsc:nil];
    [self setModel:nil];
}

- (void)testContextCreation
{
    [self assertNotNull:[self ctx]];
    [self assertNotNull:[[self ctx] persistentStoreCoordinator]];
    [self assertFalse:[[self ctx] hasChanges]];
}

- (void)testRegisteredObjects
{
    [self assertNotNull:[[self ctx] registeredObjects]];
    [self assert:0 equals:([[[self ctx] registeredObjects] count]) || 0];
}

/* The context's sets come as snapshots, as Apple's do: what enumerates one
   may change the context meanwhile (a will-save observer that deletes what
   was inserted), and the snapshot is as it was. */
- (void)testItsSetsAreSnapshotsAChangeMeanwhileLeavesAlone
{
    var note = [[CPEntityDescription alloc] init];
    [note setName:@"Note"];
    var title = [[CPAttributeDescription alloc] init];
    [title setName:@"title"];
    [title setAttributeType:CPStringAttributeType];
    [title setOptional:YES];
    [note setProperties:@[ title ]];
    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:@[ note ]];
    var psc = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    [psc addPersistentStoreWithType:CPInMemoryStoreType configuration:nil URL:nil options:nil error:nil];
    var ctx = [[CPManagedObjectContext alloc] init];
    [ctx setPersistentStoreCoordinator:psc];

    for (var i = 0; i < 3; i++)
        [CPEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:ctx];
    var inserted = [ctx insertedObjects];
    [self assertNoThrow:function() { {
        for (var object of CDEach(inserted)) {
            [CPEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:ctx];
            [ctx deleteObject:object];
            [ctx processPendingChanges];
        }
    }; }];
    [self assert:3 equals:[inserted count] message:@"the snapshot as it was"];
    [self assert:3 equals:[[ctx insertedObjects] count] message:@"the context's now: the three inserted meanwhile"];
    for (var object of CDEach(inserted)) [self assertFalse:[object isInserted]];

    var deleted = nil;
    var gone = [[ctx insertedObjects] anyObject];
    [ctx save:nil];
    [ctx deleteObject:gone];
    deleted = [ctx deletedObjects];
    [self assertTrue:[gone isDeleted] && ![gone isInserted]];
    [self assertNoThrow:function() { {
        for (var object of CDEach(deleted))
            [CPEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:ctx];
    }; }];
}

- (void)testSaveWithNoChanges
{
    var err = nil;
    var ok = [[self ctx] save:@ref(err)];
    [self assertTrue:ok];
    [self assertNull:err];
}

/* A context with a one entity model, used by the change notification
   tests below. */
- contextWithNoteEntity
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

    var psc =
        [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    var err = nil;
    [self assertNotNull:[psc addPersistentStoreWithType:CPInMemoryStoreType
                         configuration:nil URL:nil options:nil error:@ref(err)]];

    var ctx = [[CPManagedObjectContext alloc] init];
    [ctx setPersistentStoreCoordinator:psc];

    /* The receiver keeps the whole stack alive for the test. */
    [self setModel:model];
    [self setPsc:psc];

    return ctx;
}

/* -reset tells its observers, before it returns, that every object it had
   is gone: the IDs of them all - temporary ones for objects never saved -
   under CPInvalidatedAllObjectsKey, and nothing of the changes still
   pending.  An empty context tells them too. */
- (void)testResetPostsTheIDsOfEveryObjectItHad
{
    var ctx = [self contextWithNoteEntity];
    var notes = [CPMutableArray array];
    var observer = [[CPNotificationCenter defaultCenter]
        addObserverForName:CPManagedObjectContextObjectsDidChangeNotification
        object:ctx queue:nil usingBlock:function(note)
{
            [notes addObject:[note userInfo]];
        }];

    [ctx reset];
    [self assert:1 equals:[notes count]];
    [self assert:@[] equals:[[notes lastObject] objectForKey:CPInvalidatedAllObjectsKey]];

    var saved = [CPEntityDescription insertNewObjectForEntityForName:@"Note"
                                                           inManagedObjectContext:ctx];
    [saved setValue:@"saved" forKey:@"text"];
    var error = nil;
    [self assertTrue:[ctx save:@ref(error)]];
    [ctx processPendingChanges];

    var fetched = [[ctx executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Note"] error:nil] firstObject];
    [fetched setValue:@"changed" forKey:@"text"];
    var inserted = [CPEntityDescription insertNewObjectForEntityForName:@"Note"
                                                              inManagedObjectContext:ctx];
    var expected = [CPSet setWithObjects:[fetched objectID], [inserted objectID], nil];

    [notes removeAllObjects];
    [ctx reset];
    [self assert:1 equals:[notes count]];
    var userInfo = [notes lastObject];
    [self assertNull:[userInfo objectForKey:CPInsertedObjectsKey]];
    [self assertNull:[userInfo objectForKey:CPUpdatedObjectsKey]];
    var invalidated = [userInfo objectForKey:CPInvalidatedAllObjectsKey];
    [self assertTrue:[invalidated isKindOfClass:[CPArray class]]];
    [self assert:expected equals:[CPSet setWithArray:invalidated]];
    [self assert:0 equals:([[ctx registeredObjects] count]) || 0];

    /* Nothing more comes once the changes it had would have been processed. */
    [ctx processPendingChanges];
    [self assert:1 equals:[notes count]];

    [[CPNotificationCenter defaultCenter] removeObserver:observer];
}

/* A rollback is told of, as on Apple: what was pending is posted first,
   as processing it would; then what the rollback undid - the objects it
   inserted and now has not as deleted, those it deleted and has again as
   inserted, those it changed and has as saved as updated. (Apple's posts
   the second twice.) An array controller showing the context's objects
   drops what was inserted on it. */
- (void)testRollbackPostsWhatItUndid
{
    var ctx = [self contextWithNoteEntity];
    var kept = [CPEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:ctx];
    [kept setValue:@"kept" forKey:@"text"];
    var gone = [CPEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:ctx];
    [gone setValue:@"gone" forKey:@"text"];
    var error = nil;
    [self assertTrue:[ctx save:@ref(error)]];
    [ctx processPendingChanges];

    [kept setValue:@"changed" forKey:@"text"];
    [ctx deleteObject:gone];
    var fresh = [CPEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:ctx];
    [fresh setValue:@"fresh" forKey:@"text"];

    var notes = [CPMutableArray array];
    var observer = [[CPNotificationCenter defaultCenter]
        addObserverForName:CPManagedObjectContextObjectsDidChangeNotification
        object:ctx queue:nil usingBlock:function(note)
{
            [notes addObject:[note userInfo]];
        }];
    [ctx rollback];
    [[CPNotificationCenter defaultCenter] removeObserver:observer];

    [self assertTrue:([notes count]) >= (2)];
    if ([notes count] < 2) return;
    var pending = [notes firstObject];
    [self assert:[CPSet setWithObject:fresh] equals:[pending objectForKey:CPInsertedObjectsKey]];
    [self assert:[CPSet setWithObject:gone] equals:[pending objectForKey:CPDeletedObjectsKey]];
    [self assert:[CPSet setWithObject:kept] equals:[pending objectForKey:CPUpdatedObjectsKey]];
    var undone = [notes objectAtIndex:1];
    [self assert:[CPSet setWithObject:fresh] equals:[undone objectForKey:CPDeletedObjectsKey]];
    [self assert:[CPSet setWithObject:gone] equals:[undone objectForKey:CPInsertedObjectsKey]];
    [self assert:[CPSet setWithObject:kept] equals:[undone objectForKey:CPUpdatedObjectsKey]];
    [self assert:@"kept" equals:[kept valueForKey:@"text"]];
    [self assertFalse:[ctx hasChanges]];
    [self assertFalse:[[ctx registeredObjects] containsObject:fresh]];

    /* Nothing more at the end of the event; a rollback of nothing posts nothing. */
    [notes removeAllObjects];
    observer = [[CPNotificationCenter defaultCenter]
        addObserverForName:CPManagedObjectContextObjectsDidChangeNotification
        object:ctx queue:nil usingBlock:function(note)
{
            [notes addObject:[note userInfo]];
        }];
    [ctx processPendingChanges];
    [ctx rollback];
    [self assert:0 equals:([notes count]) || 0];
    [[CPNotificationCenter defaultCenter] removeObserver:observer];
}

/* An object changed, then deleted: a rollback tells of it as inserted
   again, not as updated too, as on Apple. */
- (void)testRollbackOfAChangedObjectDeletedTellsOfItAsInserted
{
    var ctx = [self contextWithNoteEntity];
    var note = [CPEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:ctx];
    [note setValue:@"saved" forKey:@"text"];
    var error = nil;
    [self assertTrue:[ctx save:@ref(error)]];
    [ctx processPendingChanges];
    [note setValue:@"changed" forKey:@"text"];
    [ctx processPendingChanges];
    [ctx deleteObject:note];

    var notes = [CPMutableArray array];
    var observer = [[CPNotificationCenter defaultCenter]
        addObserverForName:CPManagedObjectContextObjectsDidChangeNotification
        object:ctx queue:nil usingBlock:function(n)
{
            [notes addObject:[n userInfo]];
        }];
    [ctx rollback];
    [[CPNotificationCenter defaultCenter] removeObserver:observer];

    [self assertTrue:([notes count]) >= (2)];
    if ([notes count] < 2) return;
    [self assert:[CPSet setWithObject:note] equals:[[notes firstObject] objectForKey:CPDeletedObjectsKey]];
    var undone = [notes objectAtIndex:1];
    [self assert:[CPSet setWithObject:note] equals:[undone objectForKey:CPInsertedObjectsKey]];
    [self assert:0 equals:([[undone objectForKey:CPUpdatedObjectsKey] count]) || 0];
    [self assert:0 equals:([[undone objectForKey:CPDeletedObjectsKey] count]) || 0];
    [self assert:@"saved" equals:[note valueForKey:@"text"]];
}

/* A merge is told of at once, as on Apple: one objects-did-change
   notification posted before the merge returns, with the merge's
   insertions, deletions and refreshes and whatever the context had
   pending of its own - an object edited here and refreshed by the merge
   is both updated and refreshed.  Nothing is left for the event's end.
   The same for a merge of a save's object IDs into several contexts. */
- (void)testAMergeIsToldOfAtOnce
{
    for (var how of CDEach(@[ @"notification", @"remote" ])) {
        var saving = [self contextWithNoteEntity];
        var merging = [[CPManagedObjectContext alloc] init];
        [merging setPersistentStoreCoordinator:[saving persistentStoreCoordinator]];

        var edited = [CPEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:saving];
        var gone = [CPEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:saving];
        [edited setValue:@"edited" forKey:@"text"];
        [gone setValue:@"gone" forKey:@"text"];
        var error = nil;
        [self assertTrue:[saving save:@ref(error)]];

        var mergingEdited = [merging existingObjectWithID:[edited objectID] error:nil];
        var mergingGone = [merging existingObjectWithID:[gone objectID] error:nil];
        [merging processPendingChanges];

        var notes = [CPMutableArray array];
        var observer = [[CPNotificationCenter defaultCenter]
            addObserverForName:CPManagedObjectContextObjectsDidChangeNotification
            object:merging queue:nil usingBlock:function(note)
{
                [notes addObject:[note userInfo]];
            }];

        var local = [CPEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:merging];
        [local setValue:@"local" forKey:@"text"];
        [mergingEdited setValue:@"edited here" forKey:@"text"];

        var added = [CPEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:saving];
        [added setValue:@"added" forKey:@"text"];
        [edited setValue:@"edited there" forKey:@"text"];
        [saving deleteObject:gone];
        var saved = nil;
        var saveObserver = [[CPNotificationCenter defaultCenter]
            addObserverForName:CPManagedObjectContextDidSaveNotification
            object:saving queue:nil usingBlock:function(note)
{
                saved = [note userInfo];
            }];
        [self assertTrue:[saving save:@ref(error)]];
        [[CPNotificationCenter defaultCenter] removeObserver:saveObserver];

        if ([how isEqualToString:@"notification"])
            [merging mergeChangesFromContextDidSaveNotification:
                [CPNotification notificationWithName:CPManagedObjectContextDidSaveNotification object:saving userInfo:saved]];
        else {
            var ids = [CPMutableDictionary dictionary];
            for (var key of CDEach(@[ CPInsertedObjectsKey, CPUpdatedObjectsKey, CPDeletedObjectsKey ]))
                [ids setObject:[[[saved objectForKey:key] allObjects] valueForKey:@"objectID"] forKey:key];
            [CPManagedObjectContext mergeChangesFromRemoteContextSave:ids intoContexts:@[ merging ]];
        }

        [self assert:1 equals:[notes count]];
        var userInfo = [notes lastObject];
        var inserted = [userInfo objectForKey:CPInsertedObjectsKey];
        [self assert:2 equals:[inserted count]];
        [self assertTrue:[inserted containsObject:local]];
        [self assertTrue:[[userInfo objectForKey:CPUpdatedObjectsKey] containsObject:mergingEdited]];
        [self assertTrue:[[userInfo objectForKey:CPRefreshedObjectsKey] containsObject:mergingEdited]];
        [self assertTrue:[[userInfo objectForKey:CPDeletedObjectsKey] containsObject:mergingGone]];

        [merging processPendingChanges];
        [self assert:1 equals:[notes count]];
        [[CPNotificationCenter defaultCenter] removeObserver:observer];
    }
}

- (void)testProcessPendingChangesPostsObjectsDidChangeNotification
{
    var ctx = [self contextWithNoteEntity];
    var userInfo = nil;
    var observer = [[CPNotificationCenter defaultCenter]
        addObserverForName:CPManagedObjectContextObjectsDidChangeNotification
        object:ctx queue:nil usingBlock:function(note)
{
            userInfo = [note userInfo];
        }];

    var inserted =
        [CPEntityDescription insertNewObjectForEntityForName:@"Note"
                             inManagedObjectContext:ctx];
    [inserted setValue:@"hello" forKey:@"text"];

    [ctx processPendingChanges];

    [self assertNotNull:userInfo];
    [self assertTrue:[[userInfo objectForKey:CPInsertedObjectsKey] containsObject:inserted]];

    /* Changes are reported only once. */
    userInfo = nil;
    [ctx processPendingChanges];
    [self assertNull:userInfo];

    /* Updating a registered object reports it as updated. */
    [inserted setValue:@"goodbye" forKey:@"text"];
    [ctx processPendingChanges];
    [self assertNotNull:userInfo];
    [self assertTrue:[[userInfo objectForKey:CPUpdatedObjectsKey] containsObject:inserted]];

    /* Deleting it reports it as deleted. */
    userInfo = nil;
    [ctx deleteObject:inserted];
    [ctx processPendingChanges];
    [self assertNotNull:userInfo];
    [self assertTrue:[[userInfo objectForKey:CPDeletedObjectsKey] containsObject:inserted]];

    [[CPNotificationCenter defaultCenter] removeObserver:observer];
}

/* Category <-> products (one-to-many), person <-> partner (one-to-one). */
function InverseTestContext()
{
    var category = [[CPEntityDescription alloc] init];
    [category setName:@"InverseCategory"];
    [category setManagedObjectClassName:@"CPManagedObject"];
    var product = [[CPEntityDescription alloc] init];
    [product setName:@"InverseProduct"];
    [product setManagedObjectClassName:@"CPManagedObject"];
    var person = [[CPEntityDescription alloc] init];
    [person setName:@"InversePerson"];
    [person setManagedObjectClassName:@"CPManagedObject"];
    var names = [CPMutableArray array];
    for (var i = 0; i < 3; i++) {
        var name = [[CPAttributeDescription alloc] init];
        [name setName:@"name"];
        [name setAttributeType:CPStringAttributeType];
        [name setOptional:YES];
        [names addObject:name];
    }
    var products = [[CPRelationshipDescription alloc] init];
    [products setName:@"products"];
    [products setDestinationEntity:product];
    [products setMaxCount:0];
    [products setOptional:YES];
    var owner = [[CPRelationshipDescription alloc] init];
    [owner setName:@"category"];
    [owner setDestinationEntity:category];
    [owner setMaxCount:1];
    [owner setOptional:YES];
    [products setInverseRelationship:owner];
    [owner setInverseRelationship:products];
    var partner = [[CPRelationshipDescription alloc] init];
    [partner setName:@"partner"];
    [partner setDestinationEntity:person];
    [partner setMaxCount:1];
    [partner setOptional:YES];
    [partner setInverseRelationship:partner];
    [category setProperties:@[ names[0], products ]];
    [product setProperties:@[ names[1], owner ]];
    [person setProperties:@[ names[2], partner ]];
    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:@[ category, product, person ]];
    var psc = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    [psc addPersistentStoreWithType:CPInMemoryStoreType configuration:nil URL:nil options:nil error:nil];
    var context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [context setPersistentStoreCoordinator:psc];
    return context;
}

function InverseTestObject(context, entity, name)
{
    var object = [CPEntityDescription insertNewObjectForEntityForName:entity inManagedObjectContext:context];
    [object setValue:name forKey:@"name"];
    return object;
}

function InverseTestNames(objects)
{
    return [[[objects valueForKey:@"name"] allObjects] sortedArrayUsingSelector:@selector(compare:)];
}

/* A to-many of an object just made is an empty set, not nil, as on
   Apple, and reading it is no change. */
- (void)testANewObjectsToManyIsEmpty
{
    var context = InverseTestContext();
    var category = InverseTestObject(context, @"InverseCategory", @"C");
    [context processPendingChanges];

    var products = [category valueForKey:@"products"];
    [self assertNotNull:products];
    [self assertTrue:[products isKindOfClass:[CPSet class]]];
    [self assert:0 equals:([products count]) || 0];
    [self assert:[CPSet setWithObject:@"x"] equals:[products setByAddingObject:@"x"]];
    [self assertNotNull:[category primitiveValueForKey:@"products"]];
    [self assertNull:[[category changedValues] objectForKey:@"products"]];

    var loose = [[CPManagedObject alloc]
        initWithEntity:[category entity] insertIntoManagedObjectContext:nil];
    [self assert:0 equals:([[loose valueForKey:@"products"] count]) || 0];
    [self assertNotNull:[loose valueForKey:@"products"] message:@"one in no context too"];
}

- (void)testAnObjectAddedToAToManyLeavesItsOldOwner
{
    /* Apple: a product added to a category's products, by setting the set
       or through -mutableSetValueForKey:, is no longer among the products
       of the category it had, before a save and after it. */
    for (var how of CDEach(@[ @"set", @"mutable" ])) {
        var context = InverseTestContext();
        var drinks = InverseTestObject(context, @"InverseCategory", @"drinks");
        var sauces = InverseTestObject(context, @"InverseCategory", @"sauces");
        var chai = InverseTestObject(context, @"InverseProduct", @"chai");
        var syrup = InverseTestObject(context, @"InverseProduct", @"syrup");
        [chai setValue:drinks forKey:@"category"];
        [syrup setValue:sauces forKey:@"category"];
        var error = nil;
        [self assertTrue:[context save:@ref(error)]];

        if ([how isEqualToString:@"set"])
            [drinks setValue:[CPSet setWithObjects:chai, syrup, nil] forKey:@"products"];
        else
            [[drinks mutableSetValueForKey:@"products"] addObject:syrup];
        [self assert:drinks equals:[syrup valueForKey:@"category"]];
        [self assert:@[] equals:InverseTestNames([sauces valueForKey:@"products"])];
        [self assertTrue:[[context updatedObjects] containsObject:sauces]];

        [self assertTrue:[context save:@ref(error)]];
        [context reset];
        var request = [CPFetchRequest fetchRequestWithEntityName:@"InverseCategory"];
        [request setPredicate:[CPPredicate predicateWithFormat:@"name == 'sauces'"]];
        var saved = [[context executeFetchRequest:request error:nil] firstObject];
        [self assert:@[] equals:InverseTestNames([saved valueForKey:@"products"])];
    }
}

- (void)testAToOneSetToWhatItIsChangesNothingOfItsOwner
{
    /* Apple: a product's category set to the category it has (as a pop-up
       sets what it shows) adds nothing to the category's products; saved,
       the category has nothing changed, so read again keeping its changes
       (as after another context's save) it has what that context added.
       The check for "already there" must not leave a pending copy of the
       products behind, which no save clears and every refresh keeps. */
    var context = InverseTestContext();
    var drinks = InverseTestObject(context, @"InverseCategory", @"drinks");
    var chai = InverseTestObject(context, @"InverseProduct", @"chai");
    [chai setValue:drinks forKey:@"category"];
    var error = nil;
    [self assertTrue:[context save:@ref(error)]];
    [self assert:@[ @"chai" ] equals:InverseTestNames([drinks valueForKey:@"products"])];

    [chai setValue:drinks forKey:@"category"];
    [self assertTrue:[context save:@ref(error)]];
    [self assertFalse:[drinks hasChanges]];
    [self assert:0 equals:([[drinks changedValues] count]) || 0];

    var other = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [other setPersistentStoreCoordinator:[context persistentStoreCoordinator]];
    var drinksThere = [other existingObjectWithID:[drinks objectID] error:@ref(error)];
    var tea = InverseTestObject(other, @"InverseProduct", @"tea");
    [tea setValue:drinksThere forKey:@"category"];
    [self assertTrue:[other save:@ref(error)]];

    [context refreshObject:drinks mergeChanges:YES];
    [self assert:(@[ @"chai", @"tea" ]) equals:InverseTestNames([drinks valueForKey:@"products"]) message:@"read again: what the other context added"];
}

- (void)testAOneToOnePartnersOldPartnerHasNone
{
    var context = InverseTestContext();
    var ann = InverseTestObject(context, @"InversePerson", @"ann");
    var bob = InverseTestObject(context, @"InversePerson", @"bob");
    var cy = InverseTestObject(context, @"InversePerson", @"cy");
    [ann setValue:bob forKey:@"partner"];
    [cy setValue:bob forKey:@"partner"];
    [self assert:cy equals:[bob valueForKey:@"partner"]];
    [self assertNull:[ann valueForKey:@"partner"]];
}

/* Every string constant has the value Apple's Core Data gives it (as
   printed on macOS 15), not its own name: code that matches a notification
   or a key by string, such as gnustep-gui's controllers, which cannot link
   Core Data, then works with both. */
/* A SQLite store of count items (name "item <i>"), and a context on it with
   nothing registered. */
function RegistrationTestContext(count)
{
    var item = [[CPEntityDescription alloc] init];
    [item setName:@"RegisteredItem"];
    [item setManagedObjectClassName:@"CPManagedObject"];
    var name = [[CPAttributeDescription alloc] init];
    [name setName:@"name"];
    [name setAttributeType:CPStringAttributeType];
    [name setOptional:YES];
    [item setProperties:@[ name ]];
    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:@[ item ]];
    var psc = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    var path = [CPTemporaryDirectory() stringByAppendingPathComponent:
                      [CPString stringWithFormat:@"registration-%@.sqlite", [[CPUUID UUID] UUIDString]]];
    var error = nil;
    if ([psc addPersistentStoreWithType:CDJSONStoreType configuration:nil
                                    URL:[CPURL fileURLWithPath:path] options:nil error:@ref(error)] == nil)
        return nil;
    var context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [context setPersistentStoreCoordinator:psc];
    {
        for (var i = 0; i < count; i++)
            [[CPEntityDescription insertNewObjectForEntityForName:@"RegisteredItem" inManagedObjectContext:context]
                setValue:[CPString stringWithFormat:@"item %d", i] forKey:@"name"];
        [context save:nil];
        [context reset];
    }
    return context;
}

function RegistrationTestFetch(context)
{
    var request = [CPFetchRequest fetchRequestWithEntityName:@"RegisteredItem"];
    [request setSortDescriptors:@[ [CPSortDescriptor sortDescriptorWithKey:@"name" ascending:YES] ]];
    return [context executeFetchRequest:request error:nil];
}

/* As Apple's: a context keeps the objects it has changes of, and lets go
   of the others when nothing else holds them - with their rows. */
- (void)later_testAnUnchangedObjectLetGoIsNoLongerRegistered
{
    var context = RegistrationTestContext(10);
    [self assertNotNull:context];
    var unchangedID = nil, changedID = nil;
    {
        var items = RegistrationTestFetch(context);
        for (var item of CDEach(items)) [item valueForKey:@"name"];
        [self assert:10 equals:[[context registeredObjects] count]];
        unchangedID = [items[0] objectID];
        changedID = [items[1] objectID];
        [items[1] setValue:@"changed" forKey:@"name"];
    }
    [self assert:1 equals:[[context registeredObjects] count] message:@"the changed one only"];
    [self assertNull:[context objectRegisteredForID:unchangedID]];
    var changed = [context objectRegisteredForID:changedID];
    [self assert:@"changed" equals:[changed valueForKey:@"name"]];
    [self assertTrue:[changed hasChanges]];
}

/* One let go is made again when asked for, with its values. */
- (void)later_testAnObjectLetGoIsReadAgain
{
    var context = RegistrationTestContext(3);
    var objectID = nil;
    {
        var item = RegistrationTestFetch(context)[2];
        [self assert:@"item 2" equals:[item valueForKey:@"name"]];
        objectID = [item objectID];
    }
    [self assertNull:[context objectRegisteredForID:objectID]];
    var again = [context objectWithID:objectID];
    [self assert:@"item 2" equals:[again valueForKey:@"name"]];
    [self assert:again equals:[context objectRegisteredForID:objectID]];
    [self assert:again equals:[RegistrationTestFetch(context) objectAtIndex:2] message:@"a fetch finds the one registered"];
}

- (void)later_testAContextRetainingItsObjectsKeepsThemRegistered
{
    var context = RegistrationTestContext(5);
    [context setRetainsRegisteredObjects:YES];
    [self assertTrue:[context retainsRegisteredObjects]];
    {
        RegistrationTestFetch(context);
    }
    [self assert:5 equals:[[context registeredObjects] count]];
}

- (void)later_testItsRetainPolicyCannotChangeWhileObjectsAreRegistered
{
    var context = RegistrationTestContext(2);
    var items = RegistrationTestFetch(context);
    [self assertThrows:function() { [context setRetainsRegisteredObjects:YES]; }] /* named CPInternalInconsistencyException */;
    [self assertFalse:[context retainsRegisteredObjects]];
    items = nil;
    [context reset];
    [self assertNoThrow:function() { [context setRetainsRegisteredObjects:YES]; }];
}

/* A deletion saved leaves its object unregistered, with no context, even
   held; an insertion saved and let go is let go of. */
- (void)later_testWhatASaveDeletedOrInsertedIsNotKept
{
    var context = RegistrationTestContext(3);
    var deleted = nil;
    var insertedID = nil;
    {
        deleted = RegistrationTestFetch(context)[0];
        [context deleteObject:deleted];
        var inserted = [CPEntityDescription insertNewObjectForEntityForName:@"RegisteredItem"
                                                                  inManagedObjectContext:context];
        [inserted setValue:@"new" forKey:@"name"];
        var error = nil;
        [self assertTrue:[context save:@ref(error)]];
        insertedID = [inserted objectID];
    }
    [self assertFalse:[[context registeredObjects] containsObject:deleted]];
    [self assertNull:[deleted managedObjectContext]];
    [self assertNull:[context objectRegisteredForID:insertedID]];
    [self assert:0 equals:([[context registeredObjects] count]) || 0];
}

- (void)later_testAnObjectARollbackRevertedIsLetGo
{
    var context = RegistrationTestContext(3);
    var revertedID = nil;
    {
        var item = RegistrationTestFetch(context)[0];
        [item setValue:@"changed" forKey:@"name"];
        revertedID = [item objectID];
        [context rollback];
    }
    [self assertNull:[context objectRegisteredForID:revertedID]];
    [self assert:0 equals:([[context registeredObjects] count]) || 0];
    [self assert:@"item 0" equals:[[context objectWithID:revertedID] valueForKey:@"name"]];
}

/* What a save deleted it lets go of, and does not tell of again: no
   objects-did-change notification follows the save, as on Apple.  (An
   observer that takes updated objects in was handed the deleted ones,
   with no context.) */
- (void)testASavesDeletionsAreNotToldOfAfterwardsAsUpdated
{
    var folder = [[CPEntityDescription alloc] init];
    [folder setName:@"Folder"];
    [folder setManagedObjectClassName:@"CPManagedObject"];
    var note = [[CPEntityDescription alloc] init];
    [note setName:@"Note"];
    [note setManagedObjectClassName:@"CPManagedObject"];
    var folderName = [[CPAttributeDescription alloc] init];
    [folderName setName:@"name"];
    [folderName setAttributeType:CPStringAttributeType];
    [folderName setOptional:YES];
    var noteName = [folderName copy];
    var notes = [[CPRelationshipDescription alloc] init];
    [notes setName:@"notes"];
    [notes setDestinationEntity:note];
    [notes setMaxCount:0];
    [notes setOptional:YES];
    [notes setDeleteRule:CPCascadeDeleteRule];
    var inFolder = [[CPRelationshipDescription alloc] init];
    [inFolder setName:@"folder"];
    [inFolder setDestinationEntity:folder];
    [inFolder setMaxCount:1];
    [inFolder setOptional:YES];
    [inFolder setDeleteRule:CPNullifyDeleteRule];
    [notes setInverseRelationship:inFolder];
    [inFolder setInverseRelationship:notes];
    [folder setProperties:@[ folderName, notes ]];
    [note setProperties:@[ noteName, inFolder ]];
    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:@[ folder, note ]];
    var psc = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    [psc addPersistentStoreWithType:CPInMemoryStoreType configuration:nil URL:nil options:nil error:nil];
    var context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [context setPersistentStoreCoordinator:psc];

    var f = [CPEntityDescription insertNewObjectForEntityForName:@"Folder" inManagedObjectContext:context];
    [f setValue:@"F" forKey:@"name"];
    var n = [CPEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:context];
    [n setValue:@"N" forKey:@"name"];
    [n setValue:f forKey:@"folder"];
    var error = nil;
    [self assertTrue:[context save:@ref(error)]];

    [context deleteObject:f];
    [context processPendingChanges];

    var posted = [CPMutableArray array];
    var observer = [[CPNotificationCenter defaultCenter]
        addObserverForName:CPManagedObjectContextObjectsDidChangeNotification
                    object:context
                     queue:nil
                usingBlock:function(notification)
{
        [posted addObject:[notification userInfo]];
    }];

    [self assertTrue:[context save:@ref(error)]];
    [self assertNull:[f managedObjectContext]];
    [self assertNull:[n managedObjectContext]];
    [context processPendingChanges];

    [self assert:0 equals:([posted count]) || 0];
    [self assert:0 equals:([[context updatedObjects] count]) || 0];
    [self assertFalse:[context hasChanges]];
    [[CPNotificationCenter defaultCenter] removeObserver:observer];
}

- (void)fileStore_testStringConstantsHaveCoreDataValues
{
    var expected = @{
        @"CPAddedPersistentStoresKey": @"added",
        @"CPAffectedStoresErrorKey": @"CPAffectedStoresErrorKey",
        @"CPDeletedObjectIDsKey": @"deleted_objectIDs",
        @"CPDeletedObjectsKey": @"deleted",
        @"CPDetailedErrorsKey": @"CPDetailedErrors",
        @"CPIgnorePersistentStoreVersioningOption": @"CPIgnorePersistentStoreVersioningOption",
        @"CPInMemoryStoreType": @"InMemory",
        @"CPInferMappingModelAutomaticallyOption": @"CPInferMappingModelAutomaticallyOption",
        @"CPInsertedObjectIDsKey": @"inserted_objectIDs",
        @"CPInsertedObjectsKey": @"inserted",
        @"CPInvalidatedAllObjectsKey": @"invalidatedAll",
        @"CPInvalidatedObjectsKey": @"invalidated",
        @"CPManagedObjectContextDidSaveNotification": @"CPManagingContextDidSaveChangesNotification",
        @"CPManagedObjectContextDidSaveObjectIDsNotification": @"CPManagedObjectContextDidSaveObjectIDsNotification",
        @"CPManagedObjectContextObjectsDidChangeNotification": @"CPObjectsChangedInManagingContextNotification",
        @"CPManagedObjectContextWillSaveNotification": @"CPManagingContextWillSaveChangesNotification",
        @"CPMigratePersistentStoresAutomaticallyOption": @"CPMigratePersistentStoresAutomaticallyOption",
        @"CPMigrationDestinationObjectKey": @"destination",
        @"CPMigrationEntityMappingKey": @"entityMapping",
        @"CPMigrationEntityPolicyKey": @"entityPolicy",
        @"CPMigrationManagerKey": @"manager",
        @"CPMigrationPropertyMappingKey": @"propertyMapping",
        @"CPMigrationSourceObjectKey": @"source",
        @"CPPersistentHistoryTokenKey": @"historyToken",
        @"CPPersistentHistoryTrackingKey": @"CPPersistentHistoryTrackingKey",
        @"CPPersistentStoreCoordinatorStoresDidChangeNotification": @"CPPersistentStoreCoordinatorStoresDidChangeNotification",
        @"CPPersistentStoreRemoteChangeNotification": @"CPPersistentStoreRemoteChangeNotification",
        @"CPPersistentStoreRemoteChangeNotificationPostOptionKey": @"CPPersistentStoreRemoteChangeNotificationOptionKey",
        @"CPPersistentStoreSaveConflictsErrorKey": @"conflictList",
        @"CPReadOnlyPersistentStoreOption": @"CPReadOnlyPersistentStoreOption",
        @"CPRefreshedObjectsKey": @"refreshed",
        @"CPRemovedPersistentStoresKey": @"removed",
        @"CPSQLiteErrorDomain": @"CPSQLiteErrorDomain",
        @"CPSQLiteManualVacuumOption": @"CPSQLiteManualVacuumOption",
        @"CPSQLiteStoreType": @"SQLite",
        @"CPStoreModelVersionHashesKey": @"CPStoreModelVersionHashes",
        @"CPStoreModelVersionIdentifiersKey": @"CPStoreModelVersionIdentifiers",
        @"CPStoreTypeKey": @"CPStoreType",
        @"CPStoreUUIDKey": @"CPStoreUUID",
        @"CPUUIDChangedPersistentStoresKey": @"changedUUID",
        @"CPUpdatedObjectIDsKey": @"updated_objectIDs",
        @"CPUpdatedObjectsKey": @"updated",
        @"CPValidationKeyErrorKey": @"CPValidationErrorKey",
        @"CPValidationObjectErrorKey": @"CPValidationErrorObject",
        @"CPValidationPredicateErrorKey": @"CPValidationErrorPredicate",
        @"CPValidationValueErrorKey": @"CPValidationErrorValue",
        @"CPXMLStoreType": @"XML",
    };
    var actual = @{
        @"CPAddedPersistentStoresKey": CPAddedPersistentStoresKey,
        @"CPAffectedStoresErrorKey": CPAffectedStoresErrorKey,
        @"CPDeletedObjectIDsKey": CPDeletedObjectIDsKey,
        @"CPDeletedObjectsKey": CPDeletedObjectsKey,
        @"CPDetailedErrorsKey": CPDetailedErrorsKey,
        @"CPIgnorePersistentStoreVersioningOption": CPIgnorePersistentStoreVersioningOption,
        @"CPInMemoryStoreType": CPInMemoryStoreType,
        @"CPInferMappingModelAutomaticallyOption": CPInferMappingModelAutomaticallyOption,
        @"CPInsertedObjectIDsKey": CPInsertedObjectIDsKey,
        @"CPInsertedObjectsKey": CPInsertedObjectsKey,
        @"CPInvalidatedAllObjectsKey": CPInvalidatedAllObjectsKey,
        @"CPInvalidatedObjectsKey": CPInvalidatedObjectsKey,
        @"CPManagedObjectContextDidSaveNotification": CPManagedObjectContextDidSaveNotification,
        @"CPManagedObjectContextDidSaveObjectIDsNotification": CPManagedObjectContextDidSaveObjectIDsNotification,
        @"CPManagedObjectContextObjectsDidChangeNotification": CPManagedObjectContextObjectsDidChangeNotification,
        @"CPManagedObjectContextWillSaveNotification": CPManagedObjectContextWillSaveNotification,
        @"CPMigratePersistentStoresAutomaticallyOption": CPMigratePersistentStoresAutomaticallyOption,
        @"CPMigrationDestinationObjectKey": CPMigrationDestinationObjectKey,
        @"CPMigrationEntityMappingKey": CPMigrationEntityMappingKey,
        @"CPMigrationEntityPolicyKey": CPMigrationEntityPolicyKey,
        @"CPMigrationManagerKey": CPMigrationManagerKey,
        @"CPMigrationPropertyMappingKey": CPMigrationPropertyMappingKey,
        @"CPMigrationSourceObjectKey": CPMigrationSourceObjectKey,
        @"CPPersistentHistoryTokenKey": CPPersistentHistoryTokenKey,
        @"CPPersistentHistoryTrackingKey": CPPersistentHistoryTrackingKey,
        @"CPPersistentStoreCoordinatorStoresDidChangeNotification": CPPersistentStoreCoordinatorStoresDidChangeNotification,
        @"CPPersistentStoreRemoteChangeNotification": CPPersistentStoreRemoteChangeNotification,
        @"CPPersistentStoreRemoteChangeNotificationPostOptionKey": CPPersistentStoreRemoteChangeNotificationPostOptionKey,
        @"CPPersistentStoreSaveConflictsErrorKey": CPPersistentStoreSaveConflictsErrorKey,
        @"CPReadOnlyPersistentStoreOption": CPReadOnlyPersistentStoreOption,
        @"CPRefreshedObjectsKey": CPRefreshedObjectsKey,
        @"CPRemovedPersistentStoresKey": CPRemovedPersistentStoresKey,
        @"CPSQLiteErrorDomain": CPSQLiteErrorDomain,
        @"CPSQLiteManualVacuumOption": CPSQLiteManualVacuumOption,
        @"CPSQLiteStoreType": CDJSONStoreType,
        @"CPStoreModelVersionHashesKey": CPStoreModelVersionHashesKey,
        @"CPStoreModelVersionIdentifiersKey": CPStoreModelVersionIdentifiersKey,
        @"CPStoreTypeKey": CPStoreTypeKey,
        @"CPStoreUUIDKey": CPStoreUUIDKey,
        @"CPUUIDChangedPersistentStoresKey": CPUUIDChangedPersistentStoresKey,
        @"CPUpdatedObjectIDsKey": CPUpdatedObjectIDsKey,
        @"CPUpdatedObjectsKey": CPUpdatedObjectsKey,
        @"CPValidationKeyErrorKey": CPValidationKeyErrorKey,
        @"CPValidationObjectErrorKey": CPValidationObjectErrorKey,
        @"CPValidationPredicateErrorKey": CPValidationPredicateErrorKey,
        @"CPValidationValueErrorKey": CPValidationValueErrorKey,
        @"CPXMLStoreType": CPXMLStoreType,
    };
    for (var name of CDEach(expected))
        [self assert:[expected objectForKey:name] equals:[actual objectForKey:name]];
}

@end
