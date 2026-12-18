@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"
@import "CDDelayedStore.j"

/* Counts what it is told of a key. */
@implementation CDArrivalObserver : CPObject
{
    int changes @accessors;
}

- (void)observeValueForKeyPath:(CPString)keyPath ofObject:(id)object change:(CPDictionary)change context:(id)context
{
    changes = (changes || 0) + 1;
}

@end

/* The asynchronous edge (port only): a store that takes its time
   (Tests/CDDelayedStore.j), saved to with -saveWithCompletionHandler:,
   fetched from with a CPAsynchronousFetchRequest, and its faults filled
   when their rows arrive. */
@implementation CDAsynchronousStoreTest : OJTestCase
{
    CPPersistentStoreCoordinator coordinator;
    CDDelayedStore               store;
    CPEntityDescription          entity;
    CPManagedObjectContext       context;
    CPArray                      answers;
}

- (void)setUp
{
    [CPPersistentStoreCoordinator registerStoreClass:[CDDelayedStore class] forStoreType:CDDelayedStoreType];

    var model = IncrementalStoreTestModel(),
        error = nil;

    coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    store = [coordinator addPersistentStoreWithType:CDDelayedStoreType configuration:nil
        URL:[CPURL URLWithString:@"memory://" + [[CPProcessInfo processInfo] globallyUniqueString]] options:nil error:@ref(error)];
    [self assertNotNull:store message:[error description]];

    entity = [[model entitiesByName] objectForKey:@"Person"];
    context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [context setPersistentStoreCoordinator:coordinator];
    answers = [];
}

- (CPManagedObject)personNamed:(CPString)name
{
    var person = [[CPManagedObject alloc] initWithEntity:entity insertIntoManagedObjectContext:context];

    [person setValue:name forKey:@"name"];

    return person;
}

/* Saves; the handler's answers are kept: "saved", or the error. */
- (void)save
{
    [context saveWithCompletionHandler:function(error)
    {
        answers.push((error != nil) ? error : @"saved");
    }];
}

- (void)saveAndDeliver
{
    [self save];
    [store deliver];
    [self assert:@"saved" equals:answers[answers.length - 1]];
}

- (CPDictionary)rowOf:(CPManagedObject)object
{
    return [store serverRowOfEntityNamed:@"Person" reference:[store referenceObjectForObjectID:[object objectID]]];
}

/* --- saving ----------------------------------------------------------- */

- (void)testASaveWaitsForItsStore
{
    var person = [self personNamed:@"Ada"];

    [self save];

    [self assert:0 equals:answers.length message:@"the store has not answered"];
    [self assertTrue:[context isSaving]];
    [self assertTrue:[person isInserted]];
    [self assertTrue:[[person objectID] isTemporaryID]];

    [store deliver];

    [self assert:1 equals:answers.length];
    [self assert:@"saved" equals:answers[0]];
    [self assertFalse:[context isSaving]];
    [self assertFalse:[person isInserted]];
    [self assertFalse:[[person objectID] isTemporaryID]];
    [self assertFalse:[context hasChanges]];
    [self assert:@"Ada" equals:[[self rowOf:person] objectForKey:@"name"]];
    [self assert:@"Ada" equals:[person valueForKey:@"name"]];
    [self assert:1 equals:[store saveRequestCount]];
}

- (void)testItTellsOfTheSaveAsSaveDoes
{
    var told = 0,
        center = [CPNotificationCenter defaultCenter],
        observer = [center addObserverForName:CPManagedObjectContextDidSaveNotification object:context queue:nil usingBlock:function(note)
        {
            told += [[[note userInfo] objectForKey:CPInsertedObjectsKey] count];
        }];

    [self personNamed:@"Ada"];
    [self save];
    [self assert:0 equals:told message:@"not before the store answers"];
    [store deliver];
    [self assert:1 equals:told];

    [center removeObserver:observer];
}

- (void)testAContextWithNothingToWaitForSavesAtOnce
{
    var child = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType],
        answered = nil;

    [child setParentContext:context];
    [[CPManagedObject alloc] initWithEntity:entity insertIntoManagedObjectContext:child];

    [child saveWithCompletionHandler:function(error)
    {
        answered = (error != nil) ? error : @"saved";
    }];

    [self assert:@"saved" equals:answered message:@"a child saves into its parent, which takes no time"];
    [self assert:1 equals:[[context insertedObjects] count]];
}

- (void)testAnObjectChangedMeanwhileIsStillChanged
{
    var person = [self personNamed:@"Ada"];

    [self save];
    [person setValue:@"Grace" forKey:@"name"];
    [person setValue:36 forKey:@"age"];
    [store deliver];

    [self assert:@"saved" equals:answers[0]];
    [self assert:@"Ada" equals:[[self rowOf:person] objectForKey:@"name"] message:@"what was saved is what there was to save when it was asked"];
    [self assertNull:[[self rowOf:person] objectForKey:@"age"]];
    [self assert:@"Grace" equals:[person valueForKey:@"name"]];
    [self assertFalse:[person isInserted]];
    [self assertTrue:[person isUpdated]];
    [self assert:@"Grace" equals:[[person changedValues] objectForKey:@"name"]];
    [self assert:36 equals:[[person changedValues] objectForKey:@"age"]];
    [self assert:@"Ada" equals:[[person committedValuesForKeys:[@"name"]] objectForKey:@"name"]];

    [self saveAndDeliver];
    [self assert:@"Grace" equals:[[self rowOf:person] objectForKey:@"name"]];
    [self assert:36 equals:[[self rowOf:person] objectForKey:@"age"]];
    [self assertFalse:[context hasChanges]];
}

- (void)testAnObjectChangedBackMeanwhileIsNotChanged
{
    var person = [self personNamed:@"Ada"];

    [self saveAndDeliver];

    [person setValue:@"Grace" forKey:@"name"];
    [self save];
    [person setValue:@"Ada" forKey:@"name"];
    [store deliver];

    [self assert:@"Grace" equals:[[self rowOf:person] objectForKey:@"name"]];
    [self assert:@"Ada" equals:[person valueForKey:@"name"] message:@"the context's value is the one set last"];
    [self assertTrue:[person isUpdated]];
    [self assert:@"Ada" equals:[[person changedValues] objectForKey:@"name"]];
}

- (void)testAnObjectInsertedMeanwhileIsStillInserted
{
    var first = [self personNamed:@"Ada"];

    [self save];

    var second = [self personNamed:@"Grace"];

    [store deliver];

    [self assertFalse:[first isInserted]];
    [self assertTrue:[second isInserted]];
    [self assertTrue:[[second objectID] isTemporaryID]];
    [self assert:1 equals:[[context insertedObjects] count]];
    [self assert:1 equals:[store lastInsertedCount]];

    [self saveAndDeliver];
    [self assertFalse:[second isInserted]];
    [self assert:@"Grace" equals:[[self rowOf:second] objectForKey:@"name"]];
}

- (void)testARelationshipToAnObjectInsertedMeanwhile
{
    var manager = [self personNamed:@"Ada"];

    [self save];

    var report = [self personNamed:@"Grace"];

    [report setValue:manager forKey:@"manager"];
    [store deliver];

    [self assertFalse:[manager isInserted]];
    [self assertTrue:[report isInserted]];
    [self assert:manager same:[report valueForKey:@"manager"]];
    [self assertTrue:[[manager valueForKey:@"reports"] containsObject:report] message:@"the inverse set meanwhile is kept"];
    [self assertTrue:[manager isUpdated]];
    /* an empty to-many is saved as empty, not as nothing (FreeCoreData #143) */
    [self assert:0 equals:[[[self rowOf:manager] objectForKey:@"reports"] count] || 0 message:@"and was not saved"];

    [self saveAndDeliver];
    [self assert:[store referenceObjectForObjectID:[manager objectID]] equals:[[self rowOf:report] objectForKey:@"manager"]];
    [self assert:[[store referenceObjectForObjectID:[report objectID]]] equals:[[self rowOf:manager] objectForKey:@"reports"]];
    [self assertFalse:[context hasChanges]];
}

- (void)testASavedObjectDeletedMeanwhileIsStillDeleted
{
    var person = [self personNamed:@"Ada"];

    [self saveAndDeliver];

    [person setValue:@"Grace" forKey:@"name"];
    [self save];
    [context deleteObject:person];
    [context processPendingChanges];
    [store deliver];

    [self assert:@"Grace" equals:[[self rowOf:person] objectForKey:@"name"] message:@"the change was saved"];
    [self assertTrue:[person isDeleted]];
    [self assertFalse:[person isUpdated]];
    [self assert:1 equals:[[context deletedObjects] count]];

    var objectID = [person objectID];

    [self saveAndDeliver];
    [self assertNull:[store serverRowOfEntityNamed:@"Person" reference:[store referenceObjectForObjectID:objectID]]];
    [self assert:1 equals:[store lastDeletedCount]];
    [self assertFalse:[context hasChanges]];
}

- (void)testAnInsertedObjectDeletedMeanwhileIsASavedOneToDelete
{
    var person = [self personNamed:@"Ada"];

    [self save];
    [context deleteObject:person];
    [context processPendingChanges];
    [self assertNull:[person managedObjectContext] message:@"inserted and deleted: let go of"];
    [store deliver];

    [self assert:@"saved" equals:answers[0]];
    [self assertFalse:[[person objectID] isTemporaryID]];
    [self assertNotNull:[self rowOf:person] message:@"the store was asked to insert it, and did"];
    [self assertTrue:[person isDeleted]];
    [self assertFalse:[person isInserted]];
    [self assert:context same:[person managedObjectContext]];

    var objectID = [person objectID];

    [self saveAndDeliver];
    [self assertNull:[store serverRowOfEntityNamed:@"Person" reference:[store referenceObjectForObjectID:objectID]]];
    [self assertFalse:[context hasChanges]];
}

- (void)testARefusedSaveLeavesTheChanges
{
    var person = [self personNamed:@"Ada"],
        refusal = [CPError errorWithDomain:@"Test" code:7 userInfo:nil];

    [store setNextError:refusal];
    [self save];
    [person setValue:@"Grace" forKey:@"name"];
    [store deliver];

    [self assert:refusal same:answers[0]];
    [self assertFalse:[context isSaving]];
    [self assertTrue:[person isInserted]];
    [self assertTrue:[[person objectID] isTemporaryID]];
    [self assert:@"Grace" equals:[person valueForKey:@"name"]];

    [self saveAndDeliver];
    [self assert:@"Grace" equals:[[self rowOf:person] objectForKey:@"name"]];
    [self assertFalse:[context hasChanges]];
}

- (void)testAnInvalidSaveIsNotSent
{
    var model = IncrementalStoreTestModel(),
        person = [[model entitiesByName] objectForKey:@"Person"];

    [[[person propertiesByName] objectForKey:@"name"] setOptional:NO];

    var strict = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model],
        strictStore = [strict addPersistentStoreWithType:CDDelayedStoreType configuration:nil URL:[CPURL URLWithString:@"memory://strict"] options:nil error:nil],
        strictContext = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType],
        answered = nil;

    [strictContext setPersistentStoreCoordinator:strict];
    [[CPManagedObject alloc] initWithEntity:person insertIntoManagedObjectContext:strictContext];

    [strictContext saveWithCompletionHandler:function(error)
    {
        answered = error;
    }];

    [self assert:CPValidationMissingMandatoryPropertyError equals:[answered code] message:@"refused at once"];
    [self assert:0 equals:[strictStore waitingCount]];
    [self assertFalse:[strictContext isSaving]];
}

- (void)testASaveOfNothingAsksTheStoreAsSaveDoes
{
    [self save];
    [self assert:0 equals:answers.length];
    [store deliver];
    [self assert:@"saved" equals:answers[0]];
    [self assert:1 equals:[store saveRequestCount]];
}

- (void)testASecondSaveWaitsForTheFirst
{
    var first = [self personNamed:@"Ada"],
        order = [];

    [context saveWithCompletionHandler:function(error)
    {
        order.push(@"first");
    }];

    var second = [self personNamed:@"Grace"],
        error = nil;

    [context saveWithCompletionHandler:function(error)
    {
        order.push(@"second");
    }];

    [self assertFalse:[context save:@ref(error)] message:@"-save: cannot wait"];
    [self assert:CPPersistentStoreSaveError equals:[error code]];

    [store deliver];
    [self assert:[@"first"] equals:order];
    [self assertFalse:[first isInserted]];
    [self assertTrue:[second isInserted]];
    [self assertTrue:[context isSaving] message:@"the second has begun"];

    [store deliver];
    [self assert:[@"first", @"second"] equals:order];
    [self assertFalse:[second isInserted]];
    [self assertFalse:[context isSaving]];
}

- (void)testConflictsTheStoreFindsAreTheMergePolicysToSettle
{
    var person = [self personNamed:@"Ada"];

    [self saveAndDeliver];

    [context setMergePolicy:CPMergeByPropertyObjectTrumpMergePolicy];
    [person setValue:@"Grace" forKey:@"name"];
    [store setConflictingSaves:1];
    [self save];
    [store deliver];

    [self assert:1 equals:answers.length message:@"settled, and tried again"];
    [self assertTrue:[context isSaving]];

    [store deliver];
    [self assert:@"saved" equals:answers[1]];
    [self assert:@"Grace" equals:[[self rowOf:person] objectForKey:@"name"]];
}

- (void)testConflictsWithTheErrorPolicyFailTheSave
{
    var person = [self personNamed:@"Ada"];

    [self saveAndDeliver];

    [person setValue:@"Grace" forKey:@"name"];
    [store setConflictingSaves:1];
    [self save];
    [store deliver];

    [self assert:CPPersistentStoreSaveConflictsError equals:[answers[1] code]];
    [self assertTrue:[person isUpdated]];
}

- (void)testARollbackMeanwhileLeavesWhatTheStoreSaved
{
    var person = [self personNamed:@"Ada"];

    [self saveAndDeliver];

    [person setValue:@"Grace" forKey:@"name"];
    [self save];
    [context rollback];
    [self assert:@"Ada" equals:[person valueForKey:@"name"]];
    [store deliver];

    [self assert:@"saved" equals:answers[1] message:@"the store was asked, and saved it"];
    [self assert:@"Grace" equals:[person valueForKey:@"name"] message:@"the object is what the store has"];
    [self assertFalse:[context hasChanges]];
}

- (void)testAResetMeanwhile
{
    [self personNamed:@"Ada"];
    [self save];
    [context reset];
    [store deliver];

    [self assert:@"saved" equals:answers[0]];
    [self assert:0 equals:[[context registeredObjects] count]];
    [self assertFalse:[context hasChanges]];
}

/* --- faults ----------------------------------------------------------- */

- (void)testAFaultIsEmptyUntilItsRowArrives
{
    var objectID = [store serverHas:[CPDictionary dictionaryWithObjectsAndKeys:@"Ada", @"name", 36, @"age"] ofEntity:entity reference:@"ada"],
        person = [context objectWithID:objectID],
        observer = [[CDArrivalObserver alloc] init],
        refreshed = 0,
        center = [CPNotificationCenter defaultCenter],
        token = [center addObserverForName:CPManagedObjectContextObjectsDidChangeNotification object:context queue:nil usingBlock:function(note)
        {
            refreshed += [[[note userInfo] objectForKey:CPRefreshedObjectsKey] count];
        }];

    [person addObserver:observer forKeyPath:@"name" options:0 context:nil];

    [self assertNull:[person valueForKey:@"name"]];
    [self assertTrue:[person isFault] message:@"a fault still"];
    [self assertNull:[person valueForKey:@"age"]];
    [self assert:1 equals:[store waitingCount] message:@"asked for once"];
    [self assert:0 equals:[observer changes] || 0];

    [store deliver];

    [self assert:1 equals:[observer changes] message:@"its observers are told"];
    [self assert:@"Ada" equals:[person valueForKey:@"name"]];
    [self assert:36 equals:[person valueForKey:@"age"]];
    [self assertFalse:[person isFault]];
    [self assertFalse:[person isUpdated] message:@"arriving is no change"];
    [self assertFalse:[context hasChanges]];

    [context processPendingChanges];
    [self assert:1 equals:refreshed message:@"and the context tells of it as of a refresh"];

    [person removeObserver:observer forKeyPath:@"name"];
    [center removeObserver:token];
}

- (void)testAValueSetWhileWaitingIsKept
{
    var objectID = [store serverHas:[CPDictionary dictionaryWithObjectsAndKeys:@"Ada", @"name", 36, @"age"] ofEntity:entity reference:@"ada"],
        person = [context objectWithID:objectID];

    [person valueForKey:@"name"];
    [person setValue:@"Grace" forKey:@"name"];
    [store deliver];

    [self assert:@"Grace" equals:[person valueForKey:@"name"]];
    [self assert:36 equals:[person valueForKey:@"age"]];
    [self assert:@"Ada" equals:[[person committedValuesForKeys:[@"name"]] objectForKey:@"name"]];
    [self assertTrue:[person isUpdated]];
}

- (void)testARowThatDoesNotArrive
{
    var person = [context objectWithID:[store newObjectIDForEntity:entity referenceObject:@"nobody"]];

    [self assertNull:[person valueForKey:@"name"]];
    [store deliver];
    [self assertNull:[person valueForKey:@"name"]];
    [self assert:0 equals:[store waitingCount] message:@"not asked for again"];
}

- (void)testAToManyIsEmptyUntilItArrives
{
    [store serverHas:[CPDictionary dictionaryWithObjectsAndKeys:@"Grace", @"name", @"ada", @"manager"] ofEntity:entity reference:@"grace"];
    [store serverHas:[CPDictionary dictionaryWithObjectsAndKeys:@"Edsger", @"name", @"ada", @"manager"] ofEntity:entity reference:@"edsger"];

    var objectID = [store serverHas:[CPDictionary dictionaryWithObjectsAndKeys:@"Ada", @"name", [@"grace", @"edsger"], @"reports"] ofEntity:entity reference:@"ada"],
        manager = [context objectWithID:objectID],
        observer = [[CDArrivalObserver alloc] init];

    [manager valueForKey:@"name"];
    [store deliver];
    [self assert:@"Ada" equals:[manager valueForKey:@"name"]];

    [manager addObserver:observer forKeyPath:@"reports" options:0 context:nil];
    [self assertFalse:[manager _awaitsRelationshipForKey:@"reports"] message:@"nobody has read it"];
    [self assert:0 equals:[[manager valueForKey:@"reports"] count]];
    [self assertTrue:[manager _awaitsRelationshipForKey:@"reports"] message:@"empty because it is not here yet"];
    [self assert:0 equals:[[manager valueForKey:@"reports"] count]];
    [self assert:1 equals:[store waitingCount] message:@"asked for once"];

    [store deliver];

    [self assert:1 equals:[observer changes]];
    [self assertFalse:[manager _awaitsRelationshipForKey:@"reports"] message:@"it has arrived"];
    [self assert:2 equals:[[manager valueForKey:@"reports"] count]];
    [self assertFalse:[manager isUpdated]];

    var names = [[[[manager valueForKey:@"reports"] allObjects] valueForKey:@"name"] sortedArrayUsingSelector:@selector(compare:)];

    [self assert:[@"Edsger", @"Grace"] equals:names message:@"their rows came with it"];
    [manager removeObserver:observer forKeyPath:@"reports"];
}

/* A to-many with no members is told from one still awaited. */
- (void)testAnEmptyToManyThatArrivedIsNotAwaited
{
    var objectID = [store serverHas:[CPDictionary dictionaryWithObjectsAndKeys:@"Ada", @"name"] ofEntity:entity reference:@"ada"],
        person = [context objectWithID:objectID];

    [person valueForKey:@"name"];
    [self assertTrue:[person _awaitsRow]];
    [store deliver];
    [self assertFalse:[person _awaitsRow]];

    [self assert:0 equals:[[person valueForKey:@"reports"] count]];
    [self assertTrue:[person _awaitsRelationshipForKey:@"reports"]];
    [self assertFalse:[person _awaitsRelationshipForKey:@"manager"] message:@"another relationship is not"];

    [store deliver];

    [self assert:0 equals:[[person valueForKey:@"reports"] count]];
    [self assertFalse:[person _awaitsRelationshipForKey:@"reports"] message:@"empty, and known to be"];
    [self assert:0 equals:[store waitingCount]];
}

/* Validation reads every property; a relationship nobody has read or
   changed is not asked of the store for it. */
- (void)testASaveDoesNotAskForRelationshipsNobodyRead
{
    [store serverHas:[CPDictionary dictionaryWithObjectsAndKeys:@"Grace", @"name", @"ada", @"manager"] ofEntity:entity reference:@"grace"];

    var objectID = [store serverHas:[CPDictionary dictionaryWithObjectsAndKeys:@"Ada", @"name", [@"grace"], @"reports"] ofEntity:entity reference:@"ada"],
        manager = [context objectWithID:objectID];

    [manager valueForKey:@"name"];

    /* the row, and then what the row did not say (the manager's manager),
       asked for when the row is next read */
    [store deliver];
    [manager valueForKey:@"name"];
    [store deliver];

    var before = [store preparedRelationshipCount] || 0;

    [manager setValue:@"Ada Lovelace" forKey:@"name"];
    [self saveAndDeliver];

    [self assert:before equals:[store preparedRelationshipCount] || 0 message:@"relationships asked for"];
    [self assert:0 equals:[store waitingCount] message:@"waiting"];
}

/* What was saved is known: a store that has to ask for a relationship
   again after a save (ODataKit's forgets them all, as a save may move
   members) does not make it read as empty meanwhile (issue #4). */
- (void)testASavedRelationshipIsAsSavedUntilTheStoreSaysOtherwise
{
    [store setForgetsRelationships:YES];

    var manager = [self personNamed:@"Ada"];

    [self saveAndDeliver];
    [manager valueForKey:@"reports"];
    [manager valueForKey:@"manager"];
    [store deliver];

    var report = [self personNamed:@"Grace"],
        reportsThen = nil,
        managerThen = nil;

    [report setValue:manager forKey:@"manager"];
    [context saveWithCompletionHandler:function(error)
    {
        reportsThen = [[manager valueForKey:@"reports"] allObjects];
        managerThen = [report valueForKey:@"manager"];
    }];
    [store deliver];

    [self assert:[report] equals:reportsThen message:@"in the completion handler"];
    [self assertTrue:managerThen === manager message:@"and the to-one"];
    [self assertFalse:[[report objectID] isTemporaryID]];
    [self assertFalse:[context hasChanges]];
    [self assertTrue:[manager _awaitsRelationshipForKey:@"reports"] message:@"the store is asked all the same"];

    /* And what the store says is what stands: another client's too. */
    var reference = [store referenceObjectForObjectID:[manager objectID]],
        row = [[store serverRowOfEntityNamed:@"Person" reference:reference] mutableCopy];

    [store serverHas:[CPDictionary dictionaryWithObjectsAndKeys:@"Edsger", @"name", reference, @"manager"] ofEntity:entity reference:@"edsger"];
    [row setObject:[[row objectForKey:@"reports"] arrayByAddingObject:@"edsger"] forKey:@"reports"];
    [store serverHas:row ofEntity:entity reference:reference];
    [store deliver];

    [self assertFalse:[manager _awaitsRelationshipForKey:@"reports"]];
    [self assert:2 equals:[[manager valueForKey:@"reports"] count]];
    [self assertTrue:[report valueForKey:@"manager"] === manager];
    [self assertFalse:[context hasChanges]];
}

/* The store's answer may not come: what was saved still stands. */
- (void)testASavedRelationshipStandsWhenItsStoreDoesNotAnswer
{
    [store setForgetsRelationships:YES];

    var manager = [self personNamed:@"Ada"],
        report = [self personNamed:@"Grace"];

    [report setValue:manager forKey:@"manager"];
    [self saveAndDeliver];
    [self assert:1 equals:[[manager valueForKey:@"reports"] count]];

    while ([store waitingCount] > 0)
    {
        [store setNextError:[CPError errorWithDomain:CPCocoaErrorDomain code:CPPersistentStoreOperationError userInfo:nil]];
        [store deliver];
    }

    [self assert:1 equals:[[manager valueForKey:@"reports"] count]];
}

/* Saved as none: none, and not the members there were. */
- (void)testASavedRelationshipTakenAwayIsGone
{
    [store setForgetsRelationships:YES];

    var manager = [self personNamed:@"Ada"],
        report = [self personNamed:@"Grace"];

    [report setValue:manager forKey:@"manager"];
    [self saveAndDeliver];
    [report setValue:nil forKey:@"manager"];
    [self saveAndDeliver];

    [self assert:0 equals:[[manager valueForKey:@"reports"] count]];
    [self assertNull:[report valueForKey:@"manager"]];
}

/* Taken out before the store has answered: the answer, which has it, does
   not put it back. */
- (void)testAMemberTakenOutWhileAToManyIsAskedForAgainStaysOut
{
    [store setForgetsRelationships:YES];

    var manager = [self personNamed:@"Ada"],
        first = [self personNamed:@"Grace"],
        second = [self personNamed:@"Edsger"];

    [first setValue:manager forKey:@"manager"];
    [second setValue:manager forKey:@"manager"];
    [self saveAndDeliver];
    [first setValue:nil forKey:@"manager"];
    [self assert:[second] equals:[[manager valueForKey:@"reports"] allObjects]];

    [store deliver];
    [self assert:[second] equals:[[manager valueForKey:@"reports"] allObjects]];
    [self assertNull:[first valueForKey:@"manager"]];

    [context rollback];
    [self assert:2 equals:[[manager valueForKey:@"reports"] count]];
    [self assertTrue:[first valueForKey:@"manager"] === manager];
}

/* What was changed since the save was asked for is not what was saved:
   rolled back, it is not taken for it. */
- (void)testAMemberAddedWhileASaveWaitedIsNotTakenForASavedOne
{
    [store setForgetsRelationships:YES];

    var manager = [self personNamed:@"Ada"],
        first = [self personNamed:@"Grace"];

    [first setValue:manager forKey:@"manager"];
    [self save];

    var second = [self personNamed:@"Edsger"];

    [second setValue:manager forKey:@"manager"];
    [store deliver];

    [self assert:2 equals:[[manager valueForKey:@"reports"] count]];
    [self assertTrue:[manager isUpdated]];
    [context rollback];
    [self assertFalse:[[manager valueForKey:@"reports"] containsObject:second]];
    [store deliver];
    [self assert:[first] equals:[[manager valueForKey:@"reports"] allObjects]];
}

- (void)testMembersAddedWhileAToManyWasNotHereAreAddedToThoseThatCame
{
    [store serverHas:[CPDictionary dictionaryWithObjectsAndKeys:@"Grace", @"name", @"ada", @"manager"] ofEntity:entity reference:@"grace"];

    var objectID = [store serverHas:[CPDictionary dictionaryWithObjectsAndKeys:@"Ada", @"name", [@"grace"], @"reports"] ofEntity:entity reference:@"ada"],
        manager = [context objectWithID:objectID];

    [manager valueForKey:@"name"];
    [store deliver];
    [self assert:0 equals:[[manager valueForKey:@"reports"] count]];

    var added = [self personNamed:@"Edsger"];

    [added setValue:manager forKey:@"manager"];
    [self assert:1 equals:[[manager valueForKey:@"reports"] count]];

    [store deliver];
    [self assert:2 equals:[[manager valueForKey:@"reports"] count]];
    [self assertTrue:[[manager valueForKey:@"reports"] containsObject:added]];
}

/* --- fetching --------------------------------------------------------- */

- (void)testAnAsynchronousFetchWaitsForItsStore
{
    [store serverHas:[CPDictionary dictionaryWithObjectsAndKeys:@"Ada", @"name", 36, @"age"] ofEntity:entity reference:@"ada"];
    [store serverHas:[CPDictionary dictionaryWithObjectsAndKeys:@"Grace", @"name", 85, @"age"] ofEntity:entity reference:@"grace"];

    var fetch = [CPFetchRequest fetchRequestWithEntityName:@"Person"],
        found = nil;

    [fetch setPredicate:[CPPredicate predicateWithFormat:@"age > 50"]];

    [self assert:0 equals:[[context executeFetchRequest:fetch error:nil] count] message:@"at once: what the store has read, which is nothing"];

    var request = [[CPAsynchronousFetchRequest alloc] initWithFetchRequest:fetch completionBlock:function(result)
        {
            found = [result finalResult];
        }],
        result = [context executeRequest:request error:nil];

    [self assertNull:found];
    [self assertNull:[result finalResult]];

    [store deliver];

    [self assert:1 equals:[found count]];
    [self assert:@"Grace" equals:[found[0] valueForKey:@"name"] message:@"its row came with the fetch"];
    [self assert:0 equals:[store waitingCount]];
    [self assert:found same:[result finalResult]];

    [self assert:1 equals:[[context executeFetchRequest:fetch error:nil] count] message:@"and the store has it now"];
}

- (void)testAnAsynchronousFetchSeesPendingChanges
{
    [store serverHas:[CPDictionary dictionaryWithObjectsAndKeys:@"Grace", @"name", 85, @"age"] ofEntity:entity reference:@"grace"];

    var pending = [self personNamed:@"Edsger"],
        found = nil,
        fetch = [CPFetchRequest fetchRequestWithEntityName:@"Person"];

    [fetch setSortDescriptors:[[CPSortDescriptor sortDescriptorWithKey:@"name" ascending:YES]]];
    [context executeRequest:[[CPAsynchronousFetchRequest alloc] initWithFetchRequest:fetch completionBlock:function(result)
    {
        found = [result finalResult];
    }] error:nil];
    [store deliver];

    [self assert:[@"Edsger", @"Grace"] equals:[found valueForKey:@"name"]];
}

- (void)testAnAsynchronousFetchTheStoreRefuses
{
    var refusal = [CPError errorWithDomain:@"Test" code:7 userInfo:nil],
        answered = nil;

    [store setNextError:refusal];
    [context executeRequest:[[CPAsynchronousFetchRequest alloc] initWithFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Person"] completionBlock:function(result)
    {
        answered = result;
    }] error:nil];
    [store deliver];

    [self assert:refusal same:[answered operationError]];
    [self assertNull:[answered finalResult]];
}

@end
