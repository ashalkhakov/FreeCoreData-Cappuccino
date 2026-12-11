@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"

// Translated from FreeCoreData's Tests/NSMergePolicyTests.m (CPMergePolicyTest).
/* CPMergePolicyTests - merging and conflict resolution tests, mirroring
   Apple's "Conflict resolution" Core Data documentation: merge policy
   constants, cross-context change merging, and optimistic-locking
   conflicts resolved per merge policy during -save:. */


/* Model: Person(name, salary). */
function MergeTestModel()
{
    var name = [[CPAttributeDescription alloc] init];
    [name setName:@"name"];
    [name setAttributeType:CPStringAttributeType];

    var salary = [[CPAttributeDescription alloc] init];
    [salary setName:@"salary"];
    [salary setAttributeType:CPInteger32AttributeType];

    var personEntity = [[CPEntityDescription alloc] init];
    [personEntity setName:@"Person"];
    [personEntity setManagedObjectClassName:@"CPManagedObject"];
    [personEntity setProperties:[CPArray arrayWithObjects:name, salary, nil]];

    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:[CPArray arrayWithObject:personEntity]];
    return model;
}


@implementation CPMergePolicyTest : OJTestCase
{
    CPManagedObjectModel model @accessors;
    CPPersistentStoreCoordinator psc @accessors;
    CPManagedObjectContext ctx1 @accessors;
    CPManagedObjectContext ctx2 @accessors;
}

- (void)setUp
{
    [self setModel:MergeTestModel()];
    [self setPsc:[[CPPersistentStoreCoordinator alloc]
                   initWithManagedObjectModel:[self model]]];
    var error = nil;
    [[self psc] addPersistentStoreWithType:CPInMemoryStoreType
                           configuration:nil URL:nil options:nil
                                   error:@ref(error)];
    [self setCtx1:[[CPManagedObjectContext alloc] init]];
    [[self ctx1] setPersistentStoreCoordinator:[self psc]];
    [self setCtx2:[[CPManagedObjectContext alloc] init]];
    [[self ctx2] setPersistentStoreCoordinator:[self psc]];
}

- (void)tearDown
{
    [self setCtx1:nil];
    [self setCtx2:nil];
    [self setPsc:nil];
    [self setModel:nil];
}

- fetchAllPeopleInContext:ctx
{
    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[[[self model] entitiesByName] objectForKey:@"Person"]];
    var error = nil;
    var result = [ctx executeFetchRequest:fetch error:@ref(error)];
    [self assertNotNull:result];
    return result;
}

/* Inserts a person via ctx1, saves, and returns ctx2's fully materialized
   copy so both contexts hold a snapshot of the same row. */
- makeSharedPersonNamed:name
                                    salary:salary
{
    var person =
        [CPEntityDescription insertNewObjectForEntityForName:@"Person"
                                      inManagedObjectContext:[self ctx1]];
    [person setValue:name forKey:@"name"];
    [person setValue:[CPNumber numberWithInt:salary] forKey:@"salary"];

    var error = nil;
    [self assertTrue:[[self ctx1] save:@ref(error)]];

    var people = [self fetchAllPeopleInContext:[self ctx2]];
    [self assert:1 equals:[people count]];
    var other = [people objectAtIndex:0];

    /* Materialize ctx2's snapshot before ctx1 makes conflicting changes. */
    [self assert:name equals:[other valueForKey:@"name"]];
    return other;
}

/* -- merge policy API ----------------------------------------------------- */

- (void)testMergePolicyConstantsExist
{
    [self assertNotNull:CPErrorMergePolicy];
    [self assertNotNull:CPMergeByPropertyStoreTrumpMergePolicy];
    [self assertNotNull:CPMergeByPropertyObjectTrumpMergePolicy];
    [self assertNotNull:CPOverwriteMergePolicy];
    [self assertNotNull:CPRollbackMergePolicy];

    [self assert:CPErrorMergePolicyType equals:[CPErrorMergePolicy mergeType]];
    [self assert:CPMergeByPropertyStoreTrumpMergePolicyType equals:[CPMergeByPropertyStoreTrumpMergePolicy mergeType]];
    [self assert:CPMergeByPropertyObjectTrumpMergePolicyType equals:[CPMergeByPropertyObjectTrumpMergePolicy mergeType]];
    [self assert:CPOverwriteMergePolicyType equals:[CPOverwriteMergePolicy mergeType]];
    [self assert:CPRollbackMergePolicyType equals:[CPRollbackMergePolicy mergeType]];
}

- (void)testDefaultMergePolicyIsErrorPolicy
{
    [self assert:CPErrorMergePolicy equals:[[self ctx1] mergePolicy]];
}

- (void)testSetMergePolicy
{
    [[self ctx1] setMergePolicy:CPOverwriteMergePolicy];
    [self assert:CPOverwriteMergePolicy equals:[[self ctx1] mergePolicy]];
}

/* -- did-save notification and cross-context merging ---------------------- */

- (void)testDidSaveNotificationContainsChangeSets
{
    var received = nil;
    var observer = [[CPNotificationCenter defaultCenter]
        addObserverForName:CPManagedObjectContextDidSaveNotification
                    object:[self ctx1]
                     queue:nil
                usingBlock:function(note)
{ received = note; }];

    var person =
        [CPEntityDescription insertNewObjectForEntityForName:@"Person"
                                      inManagedObjectContext:[self ctx1]];
    [person setValue:@"Alice" forKey:@"name"];

    var error = nil;
    [self assertTrue:[[self ctx1] save:@ref(error)]];

    [self assertNotNull:received];
    var inserted =
        [[received userInfo] objectForKey:CPInsertedObjectsKey];
    [self assert:1 equals:[inserted count]];
    [self assertTrue:[inserted containsObject:person]];

    [person setValue:@"Alicia" forKey:@"name"];
    received = nil;
    [self assertTrue:[[self ctx1] save:@ref(error)]];

    var updated = [[received userInfo] objectForKey:CPUpdatedObjectsKey];
    [self assert:1 equals:[updated count]];
    [self assertTrue:[updated containsObject:person]];

    [[self ctx1] deleteObject:person];
    received = nil;
    [self assertTrue:[[self ctx1] save:@ref(error)]];

    var deleted = [[received userInfo] objectForKey:CPDeletedObjectsKey];
    [self assert:1 equals:[deleted count]];

    [[CPNotificationCenter defaultCenter] removeObserver:observer];
}

- (void)testMergeChangesPropagatesUpdatesToOtherContext
{
    var other = [self makeSharedPersonNamed:@"Alice" salary:10];

    var received = nil;
    var observer = [[CPNotificationCenter defaultCenter]
        addObserverForName:CPManagedObjectContextDidSaveNotification
                    object:[self ctx1]
                     queue:nil
                usingBlock:function(note)
{ received = note; }];

    var person =
        [[self fetchAllPeopleInContext:[self ctx1]] objectAtIndex:0];
    [person setValue:@"Alicia" forKey:@"name"];
    var error = nil;
    [self assertTrue:[[self ctx1] save:@ref(error)]];

    [self assertNotNull:received];
    [[self ctx2] mergeChangesFromContextDidSaveNotification:received];

    [self assert:@"Alicia" equals:[other valueForKey:@"name"]];

    [[CPNotificationCenter defaultCenter] removeObserver:observer];
}

- (void)testMergeChangesRemovesDeletedObjectsFromOtherContext
{
    var other = [self makeSharedPersonNamed:@"Alice" salary:10];
    var objectID = [other objectID];

    var received = nil;
    var observer = [[CPNotificationCenter defaultCenter]
        addObserverForName:CPManagedObjectContextDidSaveNotification
                    object:[self ctx1]
                     queue:nil
                usingBlock:function(note)
{ received = note; }];

    var person =
        [[self fetchAllPeopleInContext:[self ctx1]] objectAtIndex:0];
    [[self ctx1] deleteObject:person];
    var error = nil;
    [self assertTrue:[[self ctx1] save:@ref(error)]];

    [self assertNotNull:received];
    [[self ctx2] mergeChangesFromContextDidSaveNotification:received];

    /* Apple keeps the (still referenced) local instance registered and
       materialized, but marks it deleted; the row is gone, so fetches no
       longer return it. */
    var local = [[self ctx2] objectRegisteredForID:objectID];
    [self assertNotNull:local];
    [self assertFalse:[local isFault]];
    [self assertTrue:[local isDeleted]];
    [self assert:@"Alice" equals:[local valueForKey:@"name"]];
    [self assert:0 equals:([[self fetchAllPeopleInContext:[self ctx2]] count]) || 0];

    [[CPNotificationCenter defaultCenter] removeObserver:observer];
}

- (void)testMergeChangesRegistersInsertedObjectsInOtherContext
{
    var received = nil;
    var observer = [[CPNotificationCenter defaultCenter]
        addObserverForName:CPManagedObjectContextDidSaveNotification
                    object:[self ctx1]
                     queue:nil
                usingBlock:function(note)
{ received = note; }];

    var person =
        [CPEntityDescription insertNewObjectForEntityForName:@"Person"
                                      inManagedObjectContext:[self ctx1]];
    [person setValue:@"Alice" forKey:@"name"];
    var error = nil;
    [self assertTrue:[[self ctx1] save:@ref(error)]];

    [[self ctx2] mergeChangesFromContextDidSaveNotification:received];

    var other =
        [[self ctx2] objectRegisteredForID:[person objectID]];
    [self assertNotNull:other];
    [self assert:@"Alice" equals:[other valueForKey:@"name"]];

    [[CPNotificationCenter defaultCenter] removeObserver:observer];
}

/* -- optimistic locking conflicts during -save: ---------------------------- */

- (void)testErrorMergePolicyFailsSaveOnConflict
{
    var other = [self makeSharedPersonNamed:@"Alice" salary:10];

    var person =
        [[self fetchAllPeopleInContext:[self ctx1]] objectAtIndex:0];
    [person setValue:@"FromCtx1" forKey:@"name"];
    var error = nil;
    [self assertTrue:[[self ctx1] save:@ref(error)]];

    [other setValue:@"FromCtx2" forKey:@"name"];
    error = nil;
    [self assertFalse:[[self ctx2] save:@ref(error)]];
    [self assertNotNull:error];
    [self assert:CPCocoaErrorDomain equals:[error domain]];
    [self assert:CPManagedObjectMergeError equals:[error code]];

    var conflicts =
        [[error userInfo] objectForKey:CPPersistentStoreSaveConflictsErrorKey];
    [self assert:1 equals:[conflicts count]];

    /* Context-versus-row-cache conflict: objectSnapshot holds the committed
       values ctx2 last read, cachedSnapshot holds the newer row cache
       values, persistedSnapshot is nil. */
    var conflict = [conflicts objectAtIndex:0];
    [self assert:other equals:[conflict sourceObject]];
    [self assert:@"FromCtx1" equals:[[conflict cachedSnapshot] objectForKey:@"name"]];
    [self assertNull:[conflict persistedSnapshot]];
    [self assert:@"Alice" equals:[[conflict objectSnapshot] objectForKey:@"name"]];
}

- (void)testStoreTrumpMergePolicyKeepsPersistedConflictingValues
{
    var other = [self makeSharedPersonNamed:@"Alice" salary:10];

    var person =
        [[self fetchAllPeopleInContext:[self ctx1]] objectAtIndex:0];
    [person setValue:@"FromCtx1" forKey:@"name"];
    var error = nil;
    [self assertTrue:[[self ctx1] save:@ref(error)]];

    [[self ctx2] setMergePolicy:CPMergeByPropertyStoreTrumpMergePolicy];
    [other setValue:@"FromCtx2" forKey:@"name"];
    [other setValue:[CPNumber numberWithInt:99] forKey:@"salary"];
    error = nil;
    [self assertTrue:[[self ctx2] save:@ref(error)]];

    /* The store's change to `name' trumps; the non-conflicting local
       change to `salary' is preserved. */
    [self assert:@"FromCtx1" equals:[other valueForKey:@"name"]];
    [self assert:99 equals:[[other valueForKey:@"salary"] intValue]];

    [[self ctx1] refreshObject:person mergeChanges:NO];
    [self assert:@"FromCtx1" equals:[person valueForKey:@"name"]];
    [self assert:99 equals:[[person valueForKey:@"salary"] intValue]];
}

- (void)testObjectTrumpMergePolicyKeepsInMemoryConflictingValues
{
    var other = [self makeSharedPersonNamed:@"Alice" salary:10];

    var person =
        [[self fetchAllPeopleInContext:[self ctx1]] objectAtIndex:0];
    [person setValue:@"FromCtx1" forKey:@"name"];
    [person setValue:[CPNumber numberWithInt:50] forKey:@"salary"];
    var error = nil;
    [self assertTrue:[[self ctx1] save:@ref(error)]];

    [[self ctx2] setMergePolicy:CPMergeByPropertyObjectTrumpMergePolicy];
    [other setValue:@"FromCtx2" forKey:@"name"];
    error = nil;
    [self assertTrue:[[self ctx2] save:@ref(error)]];

    /* The in-memory change to `name' trumps; the store's change to
       `salary' is preserved. */
    [self assert:@"FromCtx2" equals:[other valueForKey:@"name"]];
    [self assert:50 equals:[[other valueForKey:@"salary"] intValue]];
}

- (void)testOverwriteMergePolicySavesEntireObject
{
    var other = [self makeSharedPersonNamed:@"Alice" salary:10];

    var person =
        [[self fetchAllPeopleInContext:[self ctx1]] objectAtIndex:0];
    [person setValue:[CPNumber numberWithInt:77] forKey:@"salary"];
    [person setValue:@"FromCtx1" forKey:@"name"];
    var error = nil;
    [self assertTrue:[[self ctx1] save:@ref(error)]];

    [[self ctx2] setMergePolicy:CPOverwriteMergePolicy];
    [other setValue:@"FromCtx2" forKey:@"name"];
    error = nil;
    [self assertTrue:[[self ctx2] save:@ref(error)]];

    /* The whole in-memory object is written over the persisted version,
       reverting ctx1's salary change too. */
    [[self ctx1] refreshObject:person mergeChanges:NO];
    [self assert:@"FromCtx2" equals:[person valueForKey:@"name"]];
    [self assert:10 equals:[[person valueForKey:@"salary"] intValue]];
}

- (void)testRollbackMergePolicyDiscardsInMemoryChanges
{
    var other = [self makeSharedPersonNamed:@"Alice" salary:10];

    var person =
        [[self fetchAllPeopleInContext:[self ctx1]] objectAtIndex:0];
    [person setValue:@"FromCtx1" forKey:@"name"];
    var error = nil;
    [self assertTrue:[[self ctx1] save:@ref(error)]];

    [[self ctx2] setMergePolicy:CPRollbackMergePolicy];
    [other setValue:@"FromCtx2" forKey:@"name"];
    error = nil;
    [self assertTrue:[[self ctx2] save:@ref(error)]];

    /* The in-memory change was discarded; the persisted version wins. */
    [self assert:@"FromCtx1" equals:[other valueForKey:@"name"]];
    [self assert:0 equals:([[other changedValues] count]) || 0];

    [[self ctx1] refreshObject:person mergeChanges:NO];
    [self assert:@"FromCtx1" equals:[person valueForKey:@"name"]];
}

- (void)testNoConflictWhenDifferentObjectsAreChanged
{
    [self makeSharedPersonNamed:@"Alice" salary:10];

    var bob =
        [CPEntityDescription insertNewObjectForEntityForName:@"Person"
                                      inManagedObjectContext:[self ctx2]];
    [bob setValue:@"Bob" forKey:@"name"];

    var error = nil;
    [self assertTrue:[[self ctx2] save:@ref(error)]];
    [self assert:2 equals:[[self fetchAllPeopleInContext:[self ctx1]] count]];
}

- (void)testConflictAndConstraintErrorCodes
{
    /* Apple's CoreDataErrors.h values, relevant to stores backed by
       optimistically locked services. */
    [self assert:133020 equals:CPManagedObjectMergeError];
    [self assert:133021 equals:CPManagedObjectConstraintMergeError];
    [self assert:1551 equals:CPManagedObjectConstraintValidationError];
    [self assert:134050 equals:CPPersistentStoreSaveConflictsError];
}

@end
