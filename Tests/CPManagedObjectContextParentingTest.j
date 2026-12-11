@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"

// Translated from FreeCoreData's Tests/NSManagedObjectContextParentingTests.m (CPManagedObjectContextParentingTest).
/* CPManagedObjectContextParentingTests - nested contexts: a child
   saves into its parent instead of the store, fetches through the
   parent's current state, IDs stay temporary until the root saves,
   and automaticallyMergesChangesFromParent.  Compiled against Apple
   CoreData on macOS, so every shared assertion is Apple-arbitrated. */


function CDPWaitFor(timeout, condition)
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

/* What a parent's objects' observers hear: "name.key kind" lines, and the
   names of the objects a to-many change carried. */

@implementation CDPChangeLog : CPObject
{
    CPMutableArray lines @accessors;
}
- (instancetype)init
{
    if ((self = [super init]) != nil)
        lines = [CPMutableArray array];
    return self;
}
- (void)observeValueForKeyPath:keyPath ofObject:object change:change context:context
{
    if ([[change objectForKey:CPKeyValueChangeNotificationIsPriorKey] boolValue])
        return;
    var carried = [change objectForKey:CPKeyValueChangeNewKey];
    if (carried == nil || carried == [CPNull null])
        carried = [change objectForKey:CPKeyValueChangeOldKey];
    var what = @"";
    if ([carried isKindOfClass:[CPSet class]])
        what = [[[[carried valueForKey:@"name"] allObjects] sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@","];
    [[self lines] addObject:[CPString stringWithFormat:@"%@ %@ %@", keyPath, [change objectForKey:CPKeyValueChangeKindKey], what]];
}
@end


@implementation CPManagedObjectContextParentingTest : OJTestCase
{
    CPManagedObjectModel model @accessors;
    CPPersistentStoreCoordinator psc @accessors;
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

    [self setPsc:[[CPPersistentStoreCoordinator alloc]
                   initWithManagedObjectModel:[self model]]];
    [self setStorePath:[CPTemporaryDirectory() stringByAppendingPathComponent:
        [CPString stringWithFormat:@"parenting-%@.sqlite",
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

- rootContext
{
    var root = [[CPManagedObjectContext alloc]
        initWithConcurrencyType:CPPrivateQueueConcurrencyType];
    [root setPersistentStoreCoordinator:[self psc]];
    return root;
}

- childOf:parent
{
    var child = [[CPManagedObjectContext alloc]
        initWithConcurrencyType:CPPrivateQueueConcurrencyType];
    [child setParentContext:parent];
    return child;
}

- noteFetch
{
    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[[[self model] entitiesByName] objectForKey:@"Note"]];
    return fetch;
}

/* ---------------------------------------------------------------- */

/* Owners with items, in a store of their own. */
function CDPOwnerModel()
{
    var owner = [[CPEntityDescription alloc] init];
    [owner setName:@"Owner"];
    var item = [[CPEntityDescription alloc] init];
    [item setName:@"Item"];
    var ownerName = [[CPAttributeDescription alloc] init];
    [ownerName setName:@"name"];
    [ownerName setAttributeType:CPStringAttributeType];
    [ownerName setOptional:YES];
    var count = [[CPAttributeDescription alloc] init];
    [count setName:@"count"];
    [count setAttributeType:CPInteger32AttributeType];
    [count setOptional:YES];
    var itemName = [[CPAttributeDescription alloc] init];
    [itemName setName:@"name"];
    [itemName setAttributeType:CPStringAttributeType];
    [itemName setOptional:YES];
    var items = [[CPRelationshipDescription alloc] init];
    var back = [[CPRelationshipDescription alloc] init];
    [items setName:@"items"];
    [items setDestinationEntity:item];
    [items setMaxCount:0];
    [items setOptional:YES];
    [back setName:@"owner"];
    [back setDestinationEntity:owner];
    [back setMaxCount:1];
    [back setOptional:YES];
    [items setInverseRelationship:back];
    [back setInverseRelationship:items];
    [owner setProperties:@[ ownerName, count, items ]];
    [item setProperties:@[ itemName, back ]];
    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:@[ owner, item ]];
    return model;
}

/* A child's save tells the parent's objects' observers what it changed,
   as Apple's does: an attribute set, a to-many's members added and taken
   away (an item moved to another owner, one added, one deleted) - and
   nothing of a value set to the one it had.  A binding to the parent
   sees a sheet's child context saved. */
- (void)testAChildsSaveTellsTheParentsObserversWhatChanged
{
    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:CDPOwnerModel()];
    [self assertNotNull:[coordinator addPersistentStoreWithType:CPInMemoryStoreType configuration:nil URL:nil options:nil error:nil]];
    var parent = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [parent setPersistentStoreCoordinator:coordinator];
    var a = [CPEntityDescription insertNewObjectForEntityForName:@"Owner" inManagedObjectContext:parent];
    [a setValue:@"A" forKey:@"name"];
    [a setValue:1 forKey:@"count"];
    var b = [CPEntityDescription insertNewObjectForEntityForName:@"Owner" inManagedObjectContext:parent];
    [b setValue:@"B" forKey:@"name"];
    var moved = [CPEntityDescription insertNewObjectForEntityForName:@"Item" inManagedObjectContext:parent];
    [moved setValue:@"moved" forKey:@"name"];
    [moved setValue:a forKey:@"owner"];
    var gone = [CPEntityDescription insertNewObjectForEntityForName:@"Item" inManagedObjectContext:parent];
    [gone setValue:@"gone" forKey:@"name"];
    [gone setValue:b forKey:@"owner"];
    [self assertTrue:[parent save:nil]];

    var aLog = [[CDPChangeLog alloc] init], bLog = [[CDPChangeLog alloc] init], movedLog = [[CDPChangeLog alloc] init];
    var options = CPKeyValueObservingOptionNew | CPKeyValueObservingOptionOld;
    for (var key of CDEach(@[ @"name", @"count", @"items" ])) {
        [a addObserver:aLog forKeyPath:key options:options context:nil];
        [b addObserver:bLog forKeyPath:key options:options context:nil];
    }
    [moved addObserver:movedLog forKeyPath:@"owner" options:options context:nil];

    var child = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [child setParentContext:parent];
    var childA = [child objectWithID:[a objectID]];
    [childA setValue:@"A2" forKey:@"name"];
    [childA setValue:1 forKey:@"count"];
    [[child objectWithID:[moved objectID]] setValue:[child objectWithID:[b objectID]] forKey:@"owner"];
    var added = [CPEntityDescription insertNewObjectForEntityForName:@"Item" inManagedObjectContext:child];
    [added setValue:@"added" forKey:@"name"];
    [[childA mutableSetValueForKey:@"items"] addObject:added];
    [child deleteObject:[child objectWithID:[gone objectID]]];
    var error = nil;
    [self assertTrue:[child save:@ref(error)]];

    var setting = [CPString stringWithFormat:@"%d", CPKeyValueChangeSetting];
    var insertion = [CPString stringWithFormat:@"%d", CPKeyValueChangeInsertion];
    var removal = [CPString stringWithFormat:@"%d", CPKeyValueChangeRemoval];
    var nameSet = [CPString stringWithFormat:@"name %@ ", setting];
    var addedToA = [CPString stringWithFormat:@"items %@ added", insertion];
    var movedFromA = [CPString stringWithFormat:@"items %@ moved", removal];
    var movedToB = [CPString stringWithFormat:@"items %@ moved", insertion];
    var goneFromB = [CPString stringWithFormat:@"items %@ gone", removal];
    [self assertTrue:[[aLog lines] containsObject:nameSet]];
    [self assertTrue:[[aLog lines] containsObject:addedToA]];
    [self assertTrue:[[aLog lines] containsObject:movedFromA]];
    [self assertFalse:[[[aLog lines] componentsJoinedByString:@"|"] containsString:@"count"]];
    [self assertTrue:[[bLog lines] containsObject:movedToB]];
    [self assertTrue:[[bLog lines] containsObject:goneFromB]];
    [self assertTrue:([[movedLog lines] count]) > (0)];

    [self assert:@"A2" equals:[a valueForKey:@"name"]];
    [self assert:@[ @"added" ] equals:[[[[a valueForKey:@"items"] valueForKey:@"name"] allObjects] sortedArrayUsingSelector:@selector(compare:)]];
    [self assert:@[ @"moved" ] equals:[[[[b valueForKey:@"items"] valueForKey:@"name"] allObjects] sortedArrayUsingSelector:@selector(compare:)]];
    [self assert:@"B" equals:[[moved valueForKey:@"owner"] valueForKey:@"name"]];

    for (var key of CDEach(@[ @"name", @"count", @"items" ])) {
        [a removeObserver:aLog forKeyPath:key];
        [b removeObserver:bLog forKeyPath:key];
    }
    [moved removeObserver:movedLog forKeyPath:@"owner"];
}

/* A to-many changed only as the inverse of another object's change - an
   item moved to another owner - is a change of its own: its saved value
   stays what was saved, and a rollback brings the item back. */
- (void)testAnInverseChangeLeavesTheSavedValueAsItWas
{
    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:CDPOwnerModel()];
    [self assertNotNull:[coordinator addPersistentStoreWithType:CPInMemoryStoreType configuration:nil URL:nil options:nil error:nil]];
    var context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [context setPersistentStoreCoordinator:coordinator];
    var a = [CPEntityDescription insertNewObjectForEntityForName:@"Owner" inManagedObjectContext:context];
    var b = [CPEntityDescription insertNewObjectForEntityForName:@"Owner" inManagedObjectContext:context];
    var item = [CPEntityDescription insertNewObjectForEntityForName:@"Item" inManagedObjectContext:context];
    [item setValue:a forKey:@"owner"];
    [self assertTrue:[context save:nil]];

    [item setValue:b forKey:@"owner"];
    [self assert:0 equals:([[a valueForKey:@"items"] count]) || 0];
    [self assert:1 equals:[[[a committedValuesForKeys:@[ @"items" ]] objectForKey:@"items"] count] message:@"a's saved items are as saved"];
    [self assert:0 equals:([[[b committedValuesForKeys:@[ @"items" ]] objectForKey:@"items"] count]) || 0 message:@"b's saved items are as saved"];

    [context rollback];
    [self assert:a equals:[item valueForKey:@"owner"]];
    [self assert:[CPSet setWithObject:item] equals:[a valueForKey:@"items"]];
    [self assert:0 equals:([[b valueForKey:@"items"] count]) || 0];
}

- (void)testCoordinatorWalksTheChain
{
    var root = [self rootContext];
    var child = [self childOf:root];
    var grandchild = [self childOf:child];

    [self assert:root equals:[child parentContext]];
    [self assert:[self psc] equals:[child persistentStoreCoordinator]];
    [self assert:[self psc] equals:[grandchild persistentStoreCoordinator]];
}

- (void)testConfinementContextsMayJoinAChain
{
    /* Arbitrated on macOS: setting a parent on a legacy thread-confined
       context does NOT throw (an earlier version of this test asserted
       a throw and failed against Apple).  The legacy context behaves as
       a normal child: it saves into its parent. */
    var legacy = [[CPManagedObjectContext alloc] init];
    var root = [self rootContext];
    [self assertNoThrow:function() { [legacy setParentContext:root]; }];
    [self assert:root equals:[legacy parentContext]];

    var note = [CPEntityDescription
        insertNewObjectForEntityForName:@"Note" inManagedObjectContext:legacy];
    [note setValue:@"via a legacy child" forKey:@"text"];
    [self assertTrue:[legacy save:nil]];

    var parentCount = 0;
    [root performBlockAndWait:function()
{
        parentCount = [[root executeFetchRequest:[self noteFetch] error:nil] count];
    }];
    [self assert:1 equals:parentCount];
}

- (void)testChildSavePushesIntoParentWithoutTouchingTheStore
{
    var root = [self rootContext];
    var child = [self childOf:root];

    var childSaved = NO;
    [child performBlockAndWait:function()
{
        var note = [CPEntityDescription
            insertNewObjectForEntityForName:@"Note" inManagedObjectContext:child];
        [note setValue:@"from the child" forKey:@"text"];
        var err = nil;
        childSaved = [child save:@ref(err)];
        [self assertNull:err];
    }];
    [self assertTrue:childSaved];

    /* the child is clean, the parent is dirty */
    var childHasChanges = YES, parentHasChanges = NO;
    [child performBlockAndWait:function()
{ childHasChanges = [child hasChanges]; }];
    [root performBlockAndWait:function()
{ parentHasChanges = [root hasChanges]; }];
    [self assertFalse:childHasChanges message:@"a saved child context is clean"];
    [self assertTrue:parentHasChanges message:@"...its parent now carries the changes"];

    /* the parent sees the object with its values */
    var parentCount = 0;
    var parentText = nil;
    [root performBlockAndWait:function()
{
        var found = [root executeFetchRequest:[self noteFetch] error:nil];
        parentCount = [found count];
        parentText = [[found lastObject] valueForKey:@"text"];
    }];
    [self assert:1 equals:parentCount];
    [self assert:@"from the child" equals:parentText];

    /* the store has NOT been written: an independent context sees nothing */
    var reader = [self rootContext];
    var storeCount = 42;
    [reader performBlockAndWait:function()
{
        storeCount = [[reader executeFetchRequest:[self noteFetch] error:nil] count];
    }];
    [self assert:0 equals:(storeCount) || 0 message:@"only the root of the chain writes to disk"];

    /* the root save lands it */
    var rootSaved = NO;
    [root performBlockAndWait:function()
{ rootSaved = [root save:nil]; }];
    [self assertTrue:rootSaved];
    [reader performBlockAndWait:function()
{
        storeCount = [[reader executeFetchRequest:[self noteFetch] error:nil] count];
    }];
    [self assert:1 equals:storeCount];
}

- (void)testIDsStayTemporaryUntilTheRootSaves
{
    var root = [self rootContext];
    var child = [self childOf:root];

    var note = nil;
    [child performBlockAndWait:function()
{
        note = [CPEntityDescription insertNewObjectForEntityForName:@"Note"
                                             inManagedObjectContext:child];
        [child save:nil];
    }];

    var temporaryAfterChildSave = NO;
    [child performBlockAndWait:function()
{
        temporaryAfterChildSave = [[note objectID] isTemporaryID];
    }];
    [self assertTrue:temporaryAfterChildSave message:@"a child save does not mint permanent IDs"];

    /* Capture the permanent ID by fetching it back - NOT via
       registeredObjects: on macOS nothing retains the absorbed object
       in the parent (retainsRegisteredObjects is off), so the
       registered set is empty again after the save.  An earlier
       version of this test tripped over exactly that. */
    var parentID = nil;
    [root performBlockAndWait:function()
{
        [root save:nil];
        var found = [root executeFetchRequest:[self noteFetch] error:nil];
        parentID = [[found lastObject] objectID];
    }];
    [self assertNotNull:parentID];
    [self assertFalse:[parentID isTemporaryID] message:@"the root save mints the permanent ID"];

    /* As on Apple, the child's object keeps the temporary ID it has: the
       root's save gives the root's object its permanent ID, and a fetch in
       the child finds the object the child has. */
    var childTemporary = NO;
    [child performBlockAndWait:function()
{
        [child executeFetchRequest:[self noteFetch] error:nil];
        childTemporary = [[note objectID] isTemporaryID];
    }];
    [self assertTrue:childTemporary];
}

- (void)testChildFetchSeesParentsUnsavedChanges
{
    var root = [self rootContext];
    var child = [self childOf:root];

    [root performBlockAndWait:function()
{
        var note = [CPEntityDescription
            insertNewObjectForEntityForName:@"Note" inManagedObjectContext:root];
        [note setValue:@"unsaved in the parent" forKey:@"text"];
        /* NOT saved */
    }];

    var count = 0;
    var text = nil;
    [child performBlockAndWait:function()
{
        var found = [child executeFetchRequest:[self noteFetch] error:nil];
        count = [found count];
        text = [[found lastObject] valueForKey:@"text"];
    }];
    [self assert:1 equals:count message:@"the parent's CURRENT state is the child's baseline"];
    [self assert:@"unsaved in the parent" equals:text];
}

- (void)testChildFetchSeesStoreDataThroughTheChain
{
    /* a saved row, then a fresh two-level chain reads it */
    var writer = [self rootContext];
    [writer performBlockAndWait:function()
{
        var note = [CPEntityDescription
            insertNewObjectForEntityForName:@"Note" inManagedObjectContext:writer];
        [note setValue:@"on disk" forKey:@"text"];
        [writer save:nil];
    }];

    var root = [self rootContext];
    var child = [self childOf:root];
    var grandchild = [self childOf:child];

    var count = 0;
    var text = nil;
    [grandchild performBlockAndWait:function()
{
        var found = [grandchild executeFetchRequest:[self noteFetch] error:nil];
        count = [found count];
        text = [[found lastObject] valueForKey:@"text"];
    }];
    [self assert:1 equals:count];
    [self assert:@"on disk" equals:text message:@"values realize through every level of the chain"];
}

- (void)testChildOverlaysItsOwnPendingChanges
{
    var writer = [self rootContext];
    [writer performBlockAndWait:function()
{
        var note = [CPEntityDescription
            insertNewObjectForEntityForName:@"Note" inManagedObjectContext:writer];
        [note setValue:@"saved" forKey:@"text"];
        [writer save:nil];
    }];

    var root = [self rootContext];
    var child = [self childOf:root];

    var count = 0;
    [child performBlockAndWait:function()
{
        /* one unsaved child insert alongside the stored row */
        [CPEntityDescription insertNewObjectForEntityForName:@"Note"
                                      inManagedObjectContext:child];
        count = [[child executeFetchRequest:[self noteFetch] error:nil] count];
    }];
    [self assert:2 equals:count message:@"child pending inserts overlay the parent's answer"];

    [child performBlockAndWait:function()
{
        var fetch = [self noteFetch];
        [fetch setPredicate:[CPPredicate predicateWithFormat:@"text == %@", @"saved"]];
        var stored = [[child executeFetchRequest:fetch error:nil] lastObject];
        [child deleteObject:stored];
        count = [[child executeFetchRequest:[self noteFetch] error:nil] count];
    }];
    [self assert:1 equals:count message:@"child pending deletes drop out of the answer"];
}

- (void)testUpdateAndDeleteFlowUpTheChain
{
    var writer = [self rootContext];
    [writer performBlockAndWait:function()
{
        var a = [CPEntityDescription
            insertNewObjectForEntityForName:@"Note" inManagedObjectContext:writer];
        [a setValue:@"keep me" forKey:@"text"];
        var b = [CPEntityDescription
            insertNewObjectForEntityForName:@"Note" inManagedObjectContext:writer];
        [b setValue:@"delete me" forKey:@"text"];
        [writer save:nil];
    }];

    var root = [self rootContext];
    var child = [self childOf:root];

    [child performBlockAndWait:function()
{
        var keep = [self noteFetch];
        [keep setPredicate:[CPPredicate predicateWithFormat:@"text == %@", @"keep me"]];
        var kept = [[child executeFetchRequest:keep error:nil] lastObject];
        [kept setValue:@"updated in the child" forKey:@"text"];

        var doomed = [self noteFetch];
        [doomed setPredicate:[CPPredicate predicateWithFormat:@"text == %@", @"delete me"]];
        var gone = [[child executeFetchRequest:doomed error:nil] lastObject];
        [child deleteObject:gone];

        [child save:nil];
    }];

    /* visible in the parent, not yet on disk */
    var parentCount = 0;
    var parentText = nil;
    [root performBlockAndWait:function()
{
        var found = [root executeFetchRequest:[self noteFetch] error:nil];
        parentCount = [found count];
        parentText = [[found lastObject] valueForKey:@"text"];
        [root save:nil];
    }];
    [self assert:1 equals:parentCount];
    [self assert:@"updated in the child" equals:parentText];

    /* after the root save, on disk */
    var reader = [self rootContext];
    var storeCount = 0;
    var storeText = nil;
    [reader performBlockAndWait:function()
{
        var found = [reader executeFetchRequest:[self noteFetch] error:nil];
        storeCount = [found count];
        storeText = [[found lastObject] valueForKey:@"text"];
    }];
    [self assert:1 equals:storeCount];
    [self assert:@"updated in the child" equals:storeText];
}

- (void)testAutomaticallyMergesChangesFromParent
{
    var root = [self rootContext];
    var child = [self childOf:root];
    [child setAutomaticallyMergesChangesFromParent:YES];

    var childNotified = NO;
    var observer = [[CPNotificationCenter defaultCenter]
        addObserverForName:CPManagedObjectContextObjectsDidChangeNotification
                    object:child
                     queue:nil
                usingBlock:function(note)
{
        if ([[[note userInfo] objectForKey:CPInsertedObjectsKey] count] > 0 ||
            [[[note userInfo] objectForKey:CPUpdatedObjectsKey] count] > 0 ||
            [[[note userInfo] objectForKey:CPRefreshedObjectsKey] count] > 0)
            childNotified = YES;
    }];

    [root performBlock:function()
{
        [CPEntityDescription insertNewObjectForEntityForName:@"Note"
                                      inManagedObjectContext:root];
        [root save:nil];
    }];

    [self assertTrue:CDPWaitFor(5, function()
{ return childNotified; }) message:@"the parent's save surfaces in the child automatically"];
    [[CPNotificationCenter defaultCenter] removeObserver:observer];
}

- (void)testAutomaticallyMergesFromCoordinatorSiblings
{
    var receiver = [self rootContext];
    [receiver setAutomaticallyMergesChangesFromParent:YES];
    var sibling = [self rootContext];

    var notified = NO;
    var observer = [[CPNotificationCenter defaultCenter]
        addObserverForName:CPManagedObjectContextObjectsDidChangeNotification
                    object:receiver
                     queue:nil
                usingBlock:function(note)
{ notified = YES; }];

    [sibling performBlock:function()
{
        [CPEntityDescription insertNewObjectForEntityForName:@"Note"
                                      inManagedObjectContext:sibling];
        [sibling save:nil];
    }];

    [self assertTrue:CDPWaitFor(5, function()
{ return notified; }) message:@"for a coordinator-backed context, 'parent' means the coordinator: sibling saves merge in automatically"];
    [[CPNotificationCenter defaultCenter] removeObserver:observer];
}

/* Regression: a child-context transaction that inserts RELATED objects
   (owner + member of a to-many with an inverse) must survive the child
   save, the root save, and a fetch from the store, with the
   relationship intact in both directions.  (The parent-side absorb
   path once stored resolved objects where the internal representation
   keeps object IDs, and the root save crashed writing the inverse.) */
- (void)testChildSaveCarriesRelationshipsToTheStore
{
    [self checkChildSaveCarriesRelationshipsToAStoreOfType:CDJSONStoreType];
}

/* An atomic store gets a node for each inserted object: one that came
   from a child is filled as one inserted here is. */
- (void)testChildSaveCarriesRelationshipsToAnInMemoryStore
{
    [self checkChildSaveCarriesRelationshipsToAStoreOfType:CPInMemoryStoreType];
}

- (void)checkChildSaveCarriesRelationshipsToAStoreOfType:storeType
{
    /* A two-entity model of its own: the shared fixture has none. */
    var title = [[CPAttributeDescription alloc] init];
    [title setName:@"title"];
    [title setAttributeType:CPStringAttributeType];
    [title setOptional:YES];

    var itemText = [[CPAttributeDescription alloc] init];
    [itemText setName:@"text"];
    [itemText setAttributeType:CPStringAttributeType];
    [itemText setOptional:YES];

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
    [items setDeleteRule:CPCascadeDeleteRule];

    var owner = [[CPRelationshipDescription alloc] init];
    [owner setName:@"folder"];
    [owner setDestinationEntity:folder];
    [owner setMaxCount:1];
    [owner setOptional:YES];
    [owner setDeleteRule:CPNullifyDeleteRule];

    [items setInverseRelationship:owner];
    [owner setInverseRelationship:items];
    [folder setProperties:[CPArray arrayWithObjects:title, items, nil]];
    [item setProperties:[CPArray arrayWithObjects:itemText, owner, nil]];

    var relModel = [[CPManagedObjectModel alloc] init];
    [relModel setEntities:[CPArray arrayWithObjects:folder, item, nil]];

    var relPsc = [[CPPersistentStoreCoordinator alloc]
        initWithManagedObjectModel:relModel];
    var relStorePath = [CPTemporaryDirectory() stringByAppendingPathComponent:
        [CPString stringWithFormat:@"parenting-rel-%@.sqlite",
         [[CPProcessInfo processInfo] globallyUniqueString]]];
    var err = nil;
    [self assertNotNull:[relPsc addPersistentStoreWithType:storeType
                                         configuration:nil
                                                   URL:[storeType isEqualToString:CPInMemoryStoreType]
                                                       ? nil : [CPURL fileURLWithPath:relStorePath]
                                               options:nil
                                                 error:@ref(err)]];

    var root = [[CPManagedObjectContext alloc]
        initWithConcurrencyType:CPMainQueueConcurrencyType];
    [root setPersistentStoreCoordinator:relPsc];

    var child = [[CPManagedObjectContext alloc]
        initWithConcurrencyType:CPMainQueueConcurrencyType];
    [child setParentContext:root];

    var newFolder = [CPEntityDescription
        insertNewObjectForEntityForName:@"Folder" inManagedObjectContext:child];
    [newFolder setValue:@"inbox" forKey:@"title"];
    var newItem = [CPEntityDescription
        insertNewObjectForEntityForName:@"Item" inManagedObjectContext:child];
    [newItem setValue:@"hello" forKey:@"text"];
    [[newFolder mutableSetValueForKey:@"items"] addObject:newItem];

    [self assertTrue:[child save:@ref(err)]];
    [self assertTrue:[root save:@ref(err)]];

    /* The saving context's own object reads its values back as saved. */
    var rootFolder = [[root executeFetchRequest:
        [CPFetchRequest fetchRequestWithEntityName:@"Folder"] error:@ref(err)] lastObject];
    [root refreshObject:rootFolder mergeChanges:NO];
    [self assert:@"inbox" equals:[rootFolder valueForKey:@"title"]];

    /* A fresh context reads it back from the store, both directions. */
    var reader = [[CPManagedObjectContext alloc]
        initWithConcurrencyType:CPMainQueueConcurrencyType];
    [reader setPersistentStoreCoordinator:relPsc];

    var folders = [reader executeFetchRequest:
        [CPFetchRequest fetchRequestWithEntityName:@"Folder"] error:@ref(err)];
    [self assert:1 equals:[folders count]];

    var fetchedFolder = [folders objectAtIndex:0];
    var fetchedItems = [fetchedFolder valueForKey:@"items"];
    [self assert:1 equals:[fetchedItems count]];

    var fetchedItem = [fetchedItems anyObject];
    [self assert:@"inbox" equals:[fetchedFolder valueForKey:@"title"]];
    [self assert:@"hello" equals:[fetchedItem valueForKey:@"text"]];
    [self assert:[fetchedFolder objectID] equals:[[fetchedItem valueForKey:@"folder"] objectID] message:@"the inverse survives the trip through the chain and the store"];

    for (var store of CDEach([[relPsc persistentStores] copy]))
        [relPsc removePersistentStore:store error:nil];
    var fm = [CPFileManager defaultManager];
    [fm removeItemAtPath:relStorePath error:nil];
    [fm removeItemAtPath:[relStorePath stringByAppendingString:@"-wal"] error:nil];
    [fm removeItemAtPath:[relStorePath stringByAppendingString:@"-shm"] error:nil];
}

@end
