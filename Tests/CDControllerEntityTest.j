@import <Foundation/Foundation.j>
@import <AppKit/AppKit.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreDataAppKit.j"
@import "CDTestSupport.j"
@import "CDDelayedStore.j"

/* Object and array controllers with an entity
   (CoreData/CPObjectController+CoreData.j, CPArrayController+CoreData.j):
   what NSObjectController and NSArrayController do with Core Data, as
   GNUstep's do for FreeCoreData (gnustep-patches,
   libs-gui/controller-entity-mode, whose Tests/gui/NSArrayController/
   entityMode.m these follow), and port only, a store that takes its
   time. */

/* The owner of Tests/Fixtures/EntityControllers.cib. */
@implementation CDControllersOwner : CPObject
{
    CPManagedObjectContext managedObjectContext @accessors;
    @outlet CPArrayController  people @accessors;
    @outlet CPArrayController  managers @accessors;
    @outlet CPObjectController person @accessors;
    @outlet CPArrayController  idle @accessors;
    @outlet CPArrayController  plain @accessors;
}

@end

/* Holds the people a controller's content is bound to. */
@implementation CDPeopleHolder : CPObject
{
    CPArray people @accessors;
}

@end

@implementation CDControllerEntityTest : OJTestCase
{
    CPManagedObjectModel         model;
    CPPersistentStoreCoordinator coordinator;
    CPManagedObjectContext       context;
}

- (void)setUp
{
    model = IncrementalStoreTestModel();
    coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    [self assertNotNull:[coordinator addPersistentStoreWithType:CPInMemoryStoreType configuration:nil URL:nil options:nil error:nil]];
    context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [context setPersistentStoreCoordinator:coordinator];
}

- (CPManagedObject)insert:(CPString)entityName named:(CPString)name aged:(int)age in:(CPManagedObjectContext)aContext
{
    var person = [CPEntityDescription insertNewObjectForEntityForName:entityName inManagedObjectContext:aContext];

    [person setValue:name forKey:@"name"];
    [person setValue:age forKey:@"age"];

    return person;
}

- (CPManagedObject)personNamed:(CPString)name aged:(int)age
{
    return [self insert:@"Person" named:name aged:age in:context];
}

/* Ada 36, Grace 85 and Linus 54, saved. */
- (void)havePeople
{
    [self personNamed:@"Grace" aged:85];
    [self personNamed:@"Ada" aged:36];
    [self personNamed:@"Linus" aged:54];
    [self assertTrue:[context save:nil]];
}

/* One pass of the run loop: what -fetch: left for it is done. */
- (void)turn
{
    [[CPRunLoop mainRunLoop] limitDateForMode:CPDefaultRunLoopMode];
}

/* The end of an event: the context tells of its changes. */
- (void)endEvent
{
    [context processPendingChanges];
}

- (CPArrayController)peopleController
{
    var controller = [[CPArrayController alloc] init];

    [controller setEntityName:@"Person"];
    [controller setManagedObjectContext:context];
    [controller setSortDescriptors:[[CPSortDescriptor sortDescriptorWithKey:@"name" ascending:YES]]];

    return controller;
}

- (CPArrayController)fetchedPeopleController
{
    var controller = [self peopleController];

    [self assertTrue:[controller fetchWithRequest:nil merge:NO error:nil]];

    return controller;
}

- (CPArray)namesIn:(CPArrayController)controller
{
    return [[controller arrangedObjects] valueForKey:@"name"];
}

/* --- the request ------------------------------------------------------- */

- (void)testAControllerHasAContextAndAnEntity
{
    var controller = [[CPObjectController alloc] init];

    [self assertNull:[controller managedObjectContext]];
    [self assertNull:[controller entityName]];
    [controller setManagedObjectContext:context];
    [controller setEntityName:@"Person"];
    [self assert:context same:[controller managedObjectContext]];
    [self assert:@"Person" equals:[controller entityName]];
}

- (void)testNoDefaultRequestWithoutAnEntityOrAContext
{
    var controller = [[CPArrayController alloc] init];

    [self assertNull:[controller defaultFetchRequest]];
    [controller setEntityName:@"Person"];
    [self assertNull:[controller defaultFetchRequest]];
    [controller setEntityName:nil];
    [controller setManagedObjectContext:context];
    [self assertNull:[controller defaultFetchRequest]];
    [controller setEntityName:@"Nobody"];
    [self assertNull:[controller defaultFetchRequest] message:@"an entity the model has not"];
    [self assertFalse:[controller fetchWithRequest:nil merge:NO error:nil]];
}

- (void)testTheDefaultRequestIsOfTheEntityWithThePredicate
{
    var controller = [[CPObjectController alloc] init],
        predicate = [CPPredicate predicateWithFormat:@"age > 40"];

    [controller setEntityName:@"Person"];
    [controller setManagedObjectContext:context];
    [controller setFetchPredicate:predicate];

    var request = [controller defaultFetchRequest];

    [self assert:[[model entitiesByName] objectForKey:@"Person"] same:[request entity]];
    [self assert:predicate same:[request predicate]];
    [self assertFalse:[[request sortDescriptors] count] > 0];
}

- (void)testAnArrayControllersRequestHasItsSortDescriptors
{
    var controller = [self peopleController];

    [self assert:[controller sortDescriptors] equals:[[controller defaultFetchRequest] sortDescriptors]];
}

/* --- an object controller ---------------------------------------------- */

- (CPObjectController)personController
{
    var controller = [[CPObjectController alloc] init];

    [controller setEntityName:@"Person"];
    [controller setManagedObjectContext:context];

    return controller;
}

- (void)testAnObjectControllersContentIsTheFirstObjectFetched
{
    var ada = [self personNamed:@"Ada" aged:36],
        controller = [self personController];

    [self assertNull:[controller content]];
    [self assertTrue:[controller fetchWithRequest:nil merge:NO error:nil]];
    [self assert:ada same:[controller content]];
    [self assert:@"Ada" equals:[[controller selection] valueForKey:@"name"]];
}

- (void)testAnObjectControllerFetchesWithARequestOfItsCallers
{
    [self havePeople];

    var controller = [self personController],
        request = [CPFetchRequest fetchRequestWithEntityName:@"Person"];

    [request setPredicate:[CPPredicate predicateWithFormat:@"name == 'Linus'"]];
    [self assertTrue:[controller fetchWithRequest:request merge:NO error:nil]];
    [self assert:@"Linus" equals:[[controller content] valueForKey:@"name"]];

    /* merging leaves the content it has */
    [request setPredicate:[CPPredicate predicateWithFormat:@"name == 'Ada'"]];
    [self assertTrue:[controller fetchWithRequest:request merge:YES error:nil]];
    [self assert:@"Linus" equals:[[controller content] valueForKey:@"name"]];

    /* nothing fetched: no content */
    [request setPredicate:[CPPredicate predicateWithFormat:@"name == 'Nobody'"]];
    [self assertTrue:[controller fetchWithRequest:request merge:NO error:nil]];
    [self assertNull:[controller content]];
}

- (void)testNoFetchWithoutAContext
{
    var controller = [[CPObjectController alloc] init];

    [controller setEntityName:@"Person"];
    [self assertFalse:[controller fetchWithRequest:nil merge:NO error:nil]];
    [self assertFalse:[controller fetchWithRequest:[CPFetchRequest fetchRequestWithEntityName:@"Person"] merge:NO error:nil]];
}

- (void)testFetchIsDoneOnTheNextPassOfTheRunLoop
{
    var ada = [self personNamed:@"Ada" aged:36],
        controller = [self personController];

    [controller fetch:nil];
    [controller fetch:nil];
    [self assertNull:[controller content] message:@"not at once"];
    [self turn];
    [self assert:ada same:[controller content]];
}

- (void)testANewObjectIsOfTheEntityAndInTheContext
{
    var controller = [self personController],
        object = [controller newObject];

    [self assertTrue:[object isKindOfClass:[CPManagedObject class]]];
    [self assert:@"Person" equals:[[object entity] name]];
    [self assert:context same:[object managedObjectContext]];
    [self assertTrue:[object isInserted]];
}

- (void)testAddMakesAnObjectOfTheEntityTheContent
{
    var controller = [self personController];

    [controller add:nil];
    [self assert:@"Person" equals:[[[controller content] entity] name]];
    [self assertTrue:[[context insertedObjects] containsObject:[controller content]]];
}

- (void)testRemoveDeletesTheContent
{
    [self havePeople];

    var controller = [self personController];

    [controller fetchWithRequest:nil merge:NO error:nil];

    var person = [controller content];

    [controller remove:nil];
    [self assertNull:[controller content]];
    [self assertTrue:[person isDeleted]];
}

- (void)testRemovingAnotherObjectDeletesNothing
{
    [self havePeople];

    var controller = [self personController],
        request = [CPFetchRequest fetchRequestWithEntityName:@"Person"];

    [request setPredicate:[CPPredicate predicateWithFormat:@"name == 'Linus'"]];
    [controller fetchWithRequest:request merge:NO error:nil];

    var other = [self personNamed:@"Other" aged:1];

    [controller removeObject:other];
    [self assertFalse:[other isDeleted]];
    [self assertNotNull:[controller content]];
}

- (void)testAControllerOfAClassIsAsEver
{
    var controller = [[CPObjectController alloc] init];

    [controller setManagedObjectContext:context];
    [controller prepareContent];
    [self assertTrue:[[controller content] isKindOfClass:[CPDictionary class]]];
    [controller remove:nil];
    [self assertNull:[controller content]];
    [self assertFalse:[context hasChanges]];

    var objects = [[CPArrayController alloc] init];

    [objects setManagedObjectContext:context];
    [objects add:nil];
    [objects setAutomaticallyPreparesContent:YES];
    [objects add:nil];
    [self assert:2 equals:[[objects arrangedObjects] count]];
    [self assertTrue:[[objects arrangedObjects][0] isKindOfClass:[CPDictionary class]]];
    [objects remove:nil];
    [objects fetch:nil];
    [self turn];
    [self assert:1 equals:[[objects arrangedObjects] count]];
    [self assertFalse:[context hasChanges]];
}

- (void)testPreparingTheContentOfAControllerWithAnEntityFetchesIt
{
    var ada = [self personNamed:@"Ada" aged:36],
        one = [self personController],
        many = [self peopleController];

    [one prepareContent];
    [many prepareContent];
    [self assertNull:[one content]];
    [self assert:0 equals:[[many arrangedObjects] count] message:@"no object made for it"];
    [self assert:1 equals:[[context insertedObjects] count]];
    [self turn];
    [self assert:ada same:[one content]];
    [self assert:[ada] equals:[many arrangedObjects]];
}

- (void)testAControllerThatPreparesItsContentFetchesFromTheContextItIsGiven
{
    [self havePeople];

    var controller = [[CPArrayController alloc] init];

    [controller setEntityName:@"Person"];
    [controller setAutomaticallyPreparesContent:YES];
    [controller setManagedObjectContext:context];
    [self turn];
    [self assert:3 equals:[[controller arrangedObjects] count]];

    /* one that does not prepare waits to be told */
    var idle = [[CPArrayController alloc] init];

    [idle setEntityName:@"Person"];
    [idle setManagedObjectContext:context];
    [self turn];
    [self assert:0 equals:[[idle arrangedObjects] count]];
}

- (void)testANewFetchPredicateIsFetchedWith
{
    [self havePeople];

    var controller = [self fetchedPeopleController];

    [controller setFetchPredicate:[CPPredicate predicateWithFormat:@"age > 40"]];
    [self assert:3 equals:[[controller arrangedObjects] count] message:@"on the next pass"];
    [self turn];
    [self assert:[@"Grace", @"Linus"] equals:[self namesIn:controller]];
}

/* --- an array controller ----------------------------------------------- */

- (void)testAnArrayControllersContentIsEveryObjectFetched
{
    [self havePeople];
    [self insert:@"Manager" named:@"Margaret" aged:88 in:context];

    var controller = [self fetchedPeopleController];

    [self assert:[@"Ada", @"Grace", @"Linus", @"Margaret"] equals:[self namesIn:controller] message:@"subentities too, arranged"];
}

- (void)testMergingAddsWhatIsNotThere
{
    [self havePeople];

    var controller = [self peopleController],
        request = [CPFetchRequest fetchRequestWithEntityName:@"Person"];

    [request setPredicate:[CPPredicate predicateWithFormat:@"age > 40"]];
    [self assertTrue:[controller fetchWithRequest:request merge:NO error:nil]];
    [self assert:[@"Grace", @"Linus"] equals:[self namesIn:controller]];

    [request setPredicate:[CPPredicate predicateWithFormat:@"age < 60"]];
    [self assertTrue:[controller fetchWithRequest:request merge:YES error:nil]];
    [self assert:[@"Ada", @"Grace", @"Linus"] equals:[self namesIn:controller]];

    [self assertTrue:[controller fetchWithRequest:request merge:NO error:nil]];
    [self assert:[@"Ada", @"Linus"] equals:[self namesIn:controller]];
}

- (void)testAddAndInsertMakeObjectsOfTheEntity
{
    [self havePeople];

    var controller = [self fetchedPeopleController];

    [controller add:nil];
    [controller setAutomaticallyPreparesContent:YES];
    [controller insert:nil];

    [self assert:5 equals:[[controller arrangedObjects] count]];
    [self assert:2 equals:[[context insertedObjects] count]];

    var inserted = [[context insertedObjects] allObjects];

    for (var index = 0; index < inserted.length; index++)
    {
        [self assert:@"Person" equals:[[inserted[index] entity] name]];
        [self assertTrue:[[controller content] containsObject:inserted[index]]];
    }

    /* the context tells of them: they are not added again */
    [self endEvent];
    [self assert:5 equals:[[controller arrangedObjects] count]];
}

- (void)testRemoveDeletesTheSelection
{
    [self havePeople];

    var controller = [self fetchedPeopleController],
        grace = [controller arrangedObjects][1];

    [controller setSelectionIndex:1];
    [controller remove:nil];

    [self assertTrue:[grace isDeleted]];
    [self assert:[@"Ada", @"Linus"] equals:[self namesIn:controller]];
    [self assert:1 equals:[[context deletedObjects] count]];
    [self endEvent];
    [self assert:[@"Ada", @"Linus"] equals:[self namesIn:controller]];
}

- (void)testRemovingObjectsDeletesThem
{
    [self havePeople];

    var controller = [self fetchedPeopleController],
        people = [[controller arrangedObjects] copy];

    [controller removeObject:people[0]];
    [self assertTrue:[people[0] isDeleted]];
    [controller removeObjects:[people[1], people[2]]];
    [self assertTrue:[people[1] isDeleted]];
    [self assertTrue:[people[2] isDeleted]];
    [self assert:0 equals:[[controller arrangedObjects] count]];

    [self assertTrue:[context save:nil]];
    [self assert:0 equals:[context countForFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Person"] error:nil]];
}

- (void)testAnObjectOfAnotherContextIsNotDeleted
{
    [self havePeople];

    var other = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];

    [other setPersistentStoreCoordinator:coordinator];

    var stranger = [self insert:@"Person" named:@"Stranger" aged:1 in:other],
        controller = [self fetchedPeopleController];

    [controller addObject:stranger];
    [controller removeObject:stranger];
    [self assertFalse:[stranger isDeleted]];
    [self assertFalse:[context hasChanges]];
}

/* --- following the context --------------------------------------------- */

- (void)testInsertedObjectsOfTheEntityAreAdded
{
    [self havePeople];

    var controller = [self fetchedPeopleController];

    [controller setSelectionIndex:2];
    [self personNamed:@"Barbara" aged:80];
    [self insert:@"Manager" named:@"Margaret" aged:88 in:context];
    [self assert:3 equals:[[controller arrangedObjects] count] message:@"when the context tells"];
    [self endEvent];

    [self assert:[@"Ada", @"Barbara", @"Grace", @"Linus", @"Margaret"] equals:[self namesIn:controller]];
    [self assert:[@"Linus"] equals:[[controller selectedObjects] valueForKey:@"name"] message:@"the selection is kept"];
}

- (void)testAControllerOfASubentityLeavesItsParentsObjects
{
    var controller = [[CPArrayController alloc] init];

    [controller setEntityName:@"Manager"];
    [controller setManagedObjectContext:context];
    [controller fetchWithRequest:nil merge:NO error:nil];

    [self personNamed:@"Ada" aged:36];
    [self insert:@"Manager" named:@"Margaret" aged:88 in:context];
    [self endEvent];
    [self assert:[@"Margaret"] equals:[self namesIn:controller]];
}

- (void)testInsertedObjectsTheFetchPredicateRefusesAreNotAdded
{
    var controller = [self peopleController];

    [controller setFetchPredicate:[CPPredicate predicateWithFormat:@"age > 40"]];
    [self turn];

    [self personNamed:@"Ada" aged:36];
    [self personNamed:@"Grace" aged:85];
    [self endEvent];
    [self assert:[@"Grace"] equals:[self namesIn:controller]];
}

- (void)testDeletedObjectsAreDropped
{
    [self havePeople];

    var controller = [self fetchedPeopleController];

    [controller setSelectionIndex:2];
    [context deleteObject:[controller arrangedObjects][0]];
    [self endEvent];
    [self assert:[@"Grace", @"Linus"] equals:[self namesIn:controller]];
    [self assert:[@"Linus"] equals:[[controller selectedObjects] valueForKey:@"name"]];
}

/* An object deleted is told of as deleted, and as updated too when the
   deletion changed it (its relationships are emptied, at the save as
   well): it does not come back. */
- (void)testAnObjectDeletedAndChangedIsNotAddedAgain
{
    [self havePeople];

    var controller = [self fetchedPeopleController],
        ada = [controller arrangedObjects][0],
        grace = [controller arrangedObjects][1];

    [grace setValue:ada forKey:@"manager"];
    [self assertTrue:[context save:nil]];

    [controller setSelectionIndex:0];
    [controller remove:nil];
    [self endEvent];
    [self assert:[@"Grace", @"Linus"] equals:[self namesIn:controller]];

    /* nor does the save bring it back (it once told of it again, as updated: FreeCoreData #139) */
    [self assertTrue:[context save:nil]];
    [self endEvent];
    [self assert:[@"Grace", @"Linus"] equals:[self namesIn:controller]];

    /* nor one that was no member, changed to match and deleted at once */
    [controller setFetchPredicate:[CPPredicate predicateWithFormat:@"age > 60"]];
    [self turn];
    [self assert:[@"Grace"] equals:[self namesIn:controller]];

    var linus = [[context executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Person"] error:nil]
        filteredArrayUsingPredicate:[CPPredicate predicateWithFormat:@"name == 'Linus'"]][0];

    [linus setValue:70 forKey:@"age"];
    [context deleteObject:linus];
    [self endEvent];
    [self assert:[@"Grace"] equals:[self namesIn:controller]];
}

- (void)testUpdatedObjectsComeAndGoWithTheFetchPredicate
{
    [self havePeople];

    var controller = [self peopleController];

    [controller setFetchPredicate:[CPPredicate predicateWithFormat:@"age > 40"]];
    [self turn];
    [self assert:[@"Grace", @"Linus"] equals:[self namesIn:controller]];

    var linus = [controller arrangedObjects][1],
        ada = [[context executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Person"] error:nil]
            filteredArrayUsingPredicate:[CPPredicate predicateWithFormat:@"name == 'Ada'"]][0];

    [linus setValue:30 forKey:@"age"];
    [ada setValue:41 forKey:@"age"];
    [self endEvent];
    [self assert:[@"Ada", @"Grace"] equals:[self namesIn:controller]];
}

- (void)testUpdatedMembersAreArrangedAgainWhenTheControllerIsToldTo
{
    [self havePeople];

    var controller = [self fetchedPeopleController],
        ada = [controller arrangedObjects][0];

    [ada setValue:@"Zoe" forKey:@"name"];
    [self endEvent];
    [self assert:[@"Zoe", @"Grace", @"Linus"] equals:[self namesIn:controller] message:@"as AppKit's: not unless told"];

    [controller setAutomaticallyRearrangesObjects:YES];
    [ada setValue:@"Zed" forKey:@"name"];
    [self endEvent];
    [self assert:[@"Grace", @"Linus", @"Zed"] equals:[self namesIn:controller]];
}

- (void)testNothingIsFollowedBeforeTheFirstFetch
{
    var controller = [self peopleController];

    [self personNamed:@"Ada" aged:36];
    [self endEvent];
    [self assert:0 equals:[[controller arrangedObjects] count]];
}

- (void)testUndoneChangesAreFollowed
{
    [self havePeople];
    [context setUndoManager:[[CPUndoManager alloc] init]];
    [self endEvent];

    var controller = [self fetchedPeopleController];

    [context deleteObject:[controller arrangedObjects][0]];
    [self endEvent];
    [self assert:[@"Grace", @"Linus"] equals:[self namesIn:controller]];

    [[context undoManager] undo];
    [self endEvent];
    [self assert:[@"Ada", @"Grace", @"Linus"] equals:[self namesIn:controller]];
}

- (void)testAResetContextEmptiesTheContent
{
    [self havePeople];

    var controller = [self fetchedPeopleController];

    [context reset];
    [self endEvent];
    [self assert:0 equals:[[controller arrangedObjects] count]];
}

- (void)testANewContextIsFollowedInPlaceOfTheOld
{
    [self havePeople];

    var controller = [self fetchedPeopleController],
        other = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];

    [other setPersistentStoreCoordinator:coordinator];
    [controller setManagedObjectContext:other];

    [self personNamed:@"Old" aged:1];
    [self endEvent];
    [self insert:@"Person" named:@"New" aged:2 in:other];
    [other processPendingChanges];

    [self assert:[@"Ada", @"Grace", @"Linus", @"New"] equals:[self namesIn:controller]];
}

- (void)testAnObjectControllerWhoseContentGoesTakesTheNextThatComes
{
    var ada = [self personNamed:@"Ada" aged:36],
        controller = [self personController];

    [controller fetchWithRequest:nil merge:NO error:nil];
    [self endEvent];

    var grace = [self personNamed:@"Grace" aged:85];

    [self endEvent];
    [self assert:ada same:[controller content] message:@"it has its content"];

    [context deleteObject:ada];
    [self endEvent];
    [self assertNull:[controller content]];

    var linus = [self personNamed:@"Linus" aged:54];

    [self endEvent];
    [self assert:linus same:[controller content]];
}

/* --- content that is bound ---------------------------------------------- */

- (CPArrayController)controllerBoundTo:(CDPeopleHolder)holder options:(CPDictionary)options
{
    var controller = [[CPArrayController alloc] init];

    [controller setEntityName:@"Person"];
    [controller setManagedObjectContext:context];
    [controller bind:@"contentArray" toObject:holder withKeyPath:@"people" options:options];

    return controller;
}

- (void)testAControllerWhoseContentIsBoundLeavesDeletingToItsOwner
{
    var holder = [[CDPeopleHolder alloc] init],
        ada = [self personNamed:@"Ada" aged:36];

    [holder setPeople:[ada, [self personNamed:@"Grace" aged:85]]];

    var controller = [self controllerBoundTo:holder options:nil];

    [controller setSelectionIndex:0];
    [controller remove:nil];
    [self assert:1 equals:[[holder people] count]];
    [self assertFalse:[ada isDeleted]];

    /* and follows nothing */
    [self personNamed:@"Linus" aged:54];
    [self endEvent];
    [self assert:1 equals:[[controller arrangedObjects] count]];
}

- (void)testABindingMayAskThatRemovedObjectsBeDeleted
{
    var holder = [[CDPeopleHolder alloc] init],
        ada = [self personNamed:@"Ada" aged:36];

    [holder setPeople:[ada, [self personNamed:@"Grace" aged:85]]];

    var controller = [self controllerBoundTo:holder options:@{ CPDeletesObjectsOnRemoveBindingsOption: YES }];

    [controller setSelectionIndex:0];
    [controller remove:nil];
    [self assert:1 equals:[[holder people] count]];
    [self assertTrue:[ada isDeleted]];
}

/* --- a store that takes its time --------------------------------------- */

- (CDDelayedStore)useADelayedStore
{
    [CPPersistentStoreCoordinator registerStoreClass:[CDDelayedStore class] forStoreType:CDDelayedStoreType];

    coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];

    var store = [coordinator addPersistentStoreWithType:CDDelayedStoreType configuration:nil
        URL:[CPURL URLWithString:@"memory://" + [[CPProcessInfo processInfo] globallyUniqueString]] options:nil error:nil];

    [self assertNotNull:store];
    context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [context setPersistentStoreCoordinator:coordinator];

    var entity = [[model entitiesByName] objectForKey:@"Person"];

    [store serverHas:@{ @"name": @"Ada", @"age": 36 } ofEntity:entity reference:@"1"];
    [store serverHas:@{ @"name": @"Grace", @"age": 85 } ofEntity:entity reference:@"2"];

    return store;
}

- (void)testAFetchOfAStoreThatTakesItsTimeAnswersLater
{
    var store = [self useADelayedStore],
        controller = [self peopleController];

    [self assertFalse:[controller isFetching]];
    [self assertTrue:[controller fetchWithRequest:nil merge:NO error:nil] message:@"it was begun"];
    [self assertTrue:[controller isFetching]];
    [self assert:0 equals:[[controller arrangedObjects] count] message:@"the store has not answered"];

    [store deliver];

    [self assertFalse:[controller isFetching]];
    [self assertNull:[controller fetchError]];
    [self assert:[@"Ada", @"Grace"] equals:[self namesIn:controller]];

    /* and the context is followed from then */
    [self personNamed:@"Linus" aged:54];
    [self endEvent];
    [self assert:[@"Ada", @"Grace", @"Linus"] equals:[self namesIn:controller]];
}

- (void)testAControllerThatPreparesItsContentWaitsForSuchAStore
{
    var store = [self useADelayedStore],
        controller = [[CPArrayController alloc] init];

    [controller setEntityName:@"Person"];
    [controller setAutomaticallyPreparesContent:YES];
    [controller setManagedObjectContext:context];
    [self turn];
    [self assertTrue:[controller isFetching]];
    [store deliver];
    [self assert:2 equals:[[controller arrangedObjects] count]];
}

- (void)testAnObjectControllerWaitsForSuchAStore
{
    var store = [self useADelayedStore],
        controller = [self personController];

    [self assertTrue:[controller fetchWithRequest:nil merge:NO error:nil]];
    [self assertNull:[controller content]];
    [store deliver];
    [self assertNotNull:[controller content]];
}

- (void)testAFetchTheStoreRefusesLeavesTheContentAndSaysWhy
{
    var store = [self useADelayedStore],
        controller = [self peopleController];

    [controller fetchWithRequest:nil merge:NO error:nil];
    [store deliver];
    [self assert:2 equals:[[controller arrangedObjects] count]];

    [store setNextError:[CPError errorWithDomain:@"CDTest" code:7 userInfo:nil]];
    [self assertTrue:[controller fetchWithRequest:nil merge:NO error:nil]];
    [store deliver];

    [self assertFalse:[controller isFetching]];
    [self assert:7 equals:[[controller fetchError] code]];
    [self assert:2 equals:[[controller arrangedObjects] count]];

    [controller fetchWithRequest:nil merge:NO error:nil];
    [store deliver];
    [self assertNull:[controller fetchError]];
}

- (void)testALaterFetchTakesThePlaceOfOneAwaited
{
    var store = [self useADelayedStore],
        controller = [self peopleController],
        first = [CPFetchRequest fetchRequestWithEntityName:@"Person"],
        second = [CPFetchRequest fetchRequestWithEntityName:@"Person"];

    [first setPredicate:[CPPredicate predicateWithFormat:@"name == 'Ada'"]];
    [second setPredicate:[CPPredicate predicateWithFormat:@"name == 'Grace'"]];

    [controller fetchWithRequest:first merge:NO error:nil];
    [controller fetchWithRequest:second merge:NO error:nil];
    [store deliver];

    [self assertFalse:[controller isFetching]];
    [self assert:[@"Grace"] equals:[self namesIn:controller]];
}

/* --- from a XIB --------------------------------------------------------- */

/* Tests/Fixtures/EntityControllers.xib, which nib2cib compiled: array
   and object controllers with mode="entity" entityName="…" and their
   context bound to the file's owner. */
- (CDControllersOwner)ownerOfTheCib
{
    var owner = [[CDControllersOwner alloc] init],
        cib = [[CPCib alloc] initWithContentsOfURL:[CPURL URLWithString:@"file://" + encodeURI(process.cwd()) + @"/Tests/Fixtures/EntityControllers.cib"]];

    [owner setManagedObjectContext:context];
    [self assertTrue:[cib instantiateCibWithExternalNameTable:@{ CPCibOwner: owner }]];

    return owner;
}

- (void)testAXIBsControllersHaveTheirEntities
{
    var owner = [self ownerOfTheCib];

    [self assert:@"Person" equals:[[owner people] entityName]];
    [self assert:@"Manager" equals:[[owner managers] entityName]];
    [self assert:@"Person" equals:[[owner person] entityName]];
    [self assertNull:[[owner plain] entityName]];

    [self assertTrue:[[owner people] automaticallyPreparesContent]];
    [self assertTrue:[[owner people] automaticallyRearrangesObjects]];
    [self assertFalse:[[owner idle] automaticallyPreparesContent]];
    [self assertTrue:[[owner managers] usesLazyFetching]];
    [self assertFalse:[[owner people] usesLazyFetching]];

    [self assert:context same:[[owner people] managedObjectContext] message:@"the binding gave it"];
    [self assert:context same:[[owner person] managedObjectContext]];
}

- (void)testAXIBsControllersFetchWhenTheyPrepareTheirContent
{
    [self havePeople];
    [self insert:@"Manager" named:@"Margaret" aged:88 in:context];

    var owner = [self ownerOfTheCib];

    [self assert:1 equals:[[context insertedObjects] count] message:@"no object was made to prepare the content"];
    [self turn];

    [self assert:4 equals:[[[owner people] arrangedObjects] count]];
    [self assert:[@"Margaret"] equals:[self namesIn:[owner managers]]];
    [self assertNotNull:[[owner person] content]];
    [self assert:0 equals:[[[owner idle] arrangedObjects] count] message:@"it does not prepare its content"];

    /* a controller of a class prepares an object of it */
    [self assert:1 equals:[[[owner plain] arrangedObjects] count]];
    [self assertTrue:[[[owner plain] arrangedObjects][0] isKindOfClass:[CPDictionary class]]];

    [[owner people] add:nil];
    [self assert:2 equals:[[context insertedObjects] count]];
}

- (void)testAXIBsControllersFetchWhenTheirOwnerHasItsContext
{
    [self havePeople];

    var mine = context;

    context = nil;

    var owner = [self ownerOfTheCib];

    [self turn];
    [self assert:0 equals:[[[owner people] arrangedObjects] count]];

    [owner setManagedObjectContext:mine];
    [self turn];
    [self assert:3 equals:[[[owner people] arrangedObjects] count]];
    [self assert:0 equals:[[[owner idle] arrangedObjects] count]];
}

@end
