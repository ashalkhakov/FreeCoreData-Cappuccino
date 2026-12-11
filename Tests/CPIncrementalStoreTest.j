@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"
@import "MemoryIncrementalStore.j"

// Translated from FreeCoreData's Tests/NSIncrementalStoreTests.m (CPIncrementalStoreTest).
/* CPIncrementalStoreTests - CPIncrementalStore contract tests. */



@implementation CPIncrementalStoreTest : OJTestCase
{
    CPManagedObjectModel model @accessors;
    CPPersistentStoreCoordinator psc @accessors;
    CPManagedObjectContext ctx @accessors;
    MemoryIncrementalStore store @accessors;
    CPEntityDescription entity @accessors;
}

- (void)setUp
{
    [CPPersistentStoreCoordinator registerStoreClass:[MemoryIncrementalStore class]
                                        forStoreType:MemoryIncrementalStoreType];
    [self setModel:IncrementalStoreTestModel()];
    [self setPsc:[[CPPersistentStoreCoordinator alloc]
                   initWithManagedObjectModel:[self model]]];
    var url = [CPURL fileURLWithPath:
        [CPTemporaryDirectory() stringByAppendingPathComponent:
            [[CPProcessInfo processInfo] globallyUniqueString]]];
    var error = nil;
    [self setStore:[[self psc] addPersistentStoreWithType:MemoryIncrementalStoreType
                               configuration:nil
                                         URL:url
                                     options:nil
                                       error:@ref(error)]];
    [self setCtx:[[CPManagedObjectContext alloc] init]];
    [[self ctx] setPersistentStoreCoordinator:[self psc]];
    [self setEntity:[[[self model] entitiesByName] objectForKey:@"Person"]];
}

- (void)tearDown
{
    [self setCtx:nil];
    [self setStore:nil];
    [self setPsc:nil];
    [self setModel:nil];
    [self setEntity:nil];
}

- (void)seedRow:row forReference:ref
{
    var table = [[self store] tableForEntityName:@"Person"];
    [table setObject:row forKey:ref];
}

- personFetchRequest
{
    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[self entity]];
    return fetch;
}

/* -- store setup / metadata ------------------------------------------ */

- (void)testAddPersistentStoreCallsLoadMetadata
{
    [self assertNotNull:[self store]];
    [self assertTrue:[[self store] isKindOfClass:[MemoryIncrementalStore class]]];
    [self assertTrue:[[self store] isKindOfClass:[CPIncrementalStore class]]];
    [self assert:1 equals:[[self store] loadMetadataCallCount]];
    [self assert:1 equals:[[[self psc] persistentStores] count]];
}

- (void)testStoreMetadataContainsTypeAndUUID
{
    var metadata = [[self psc] metadataForPersistentStore:[self store]];
    [self assert:MemoryIncrementalStoreType equals:[metadata objectForKey:CPStoreTypeKey]];
    [self assertNotNull:[metadata objectForKey:CPStoreUUIDKey]];
}

- (void)testStoreIdentifierMatchesMetadataUUID
{
    var metadata = [[self psc] metadataForPersistentStore:[self store]];
    [self assert:[metadata objectForKey:CPStoreUUIDKey] equals:[[self store] identifier]];
}

/* -- object IDs and reference objects -------------------------------- */

- (void)testNewObjectIDIsPermanent
{
    var objectID =
        [[self store] newObjectIDForEntity:[self entity] referenceObject:@"r1"];
    [self assertNotNull:objectID];
    [self assertFalse:[objectID isTemporaryID]];
    [self assert:@"Person" equals:[[objectID entity] name]];
    [self assert:[self store] equals:[objectID persistentStore]];
}

- (void)testReferenceObjectRoundTripString
{
    var objectID =
        [[self store] newObjectIDForEntity:[self entity] referenceObject:@"r1"];
    [self assert:@"r1" equals:[[self store] referenceObjectForObjectID:objectID]];
}

- (void)testReferenceObjectRoundTripNumber
{
    var objectID =
        [[self store] newObjectIDForEntity:[self entity]
                         referenceObject:[CPNumber numberWithInt:42]];
    var ref = [[self store] referenceObjectForObjectID:objectID];
    [self assert:[[CPNumber numberWithInt:42] description] equals:[ref description]];
}

- (void)testObjectIDsAreUniquedPerReferenceObject
{
    var first =
        [[self store] newObjectIDForEntity:[self entity] referenceObject:@"r1"];
    var second =
        [[self store] newObjectIDForEntity:[self entity] referenceObject:@"r1"];
    var other =
        [[self store] newObjectIDForEntity:[self entity] referenceObject:@"r2"];
    [self assert:second equals:first];
    [self assertFalse:[first isEqual:other]];
}

- (void)testObjectIDURIRepresentationRoundTrip
{
    var objectID =
        [[self store] newObjectIDForEntity:[self entity] referenceObject:@"r1"];
    var uri = [objectID URIRepresentation];
    [self assertNotNull:uri];
    [self assert:@"x-coredata" equals:[uri scheme]];
    var roundTrip =
        [[self psc] managedObjectIDForURIRepresentation:uri];
    [self assert:objectID equals:roundTrip];
}

/* -- fetching --------------------------------------------------------- */

- (void)testFetchRoutesToExecuteRequest
{
    [self seedRow:[CPDictionary dictionaryWithObjectsAndKeys:
                      @"Alice", @"name",
                      [CPNumber numberWithInt:30], @"age"]
        forReference:@"r1"];
    [self seedRow:[CPDictionary dictionaryWithObjectsAndKeys:
                      @"Bob", @"name",
                      [CPNumber numberWithInt:40], @"age"]
        forReference:@"r2"];

    var error = nil;
    var results = [[self ctx] executeFetchRequest:[self personFetchRequest]
                                               error:@ref(error)];
    [self assert:2 equals:[results count]];
    [self assertTrue:[[self store] fetchRequestCount] >= 1];

    var names = [CPMutableSet set];
    for (var object of CDEach(results)) {
        [self assert:@"Person" equals:[[object entity] name]];
        [names addObject:[object valueForKey:@"name"]];
    }
    [self assert:([CPSet setWithObjects:@"Alice", @"Bob", nil]) equals:names];
}

- (void)testFetchWithPredicate
{
    [self seedRow:[CPDictionary dictionaryWithObjectsAndKeys:
                      @"Alice", @"name",
                      [CPNumber numberWithInt:30], @"age"]
        forReference:@"r1"];
    [self seedRow:[CPDictionary dictionaryWithObjectsAndKeys:
                      @"Bob", @"name",
                      [CPNumber numberWithInt:40], @"age"]
        forReference:@"r2"];

    var fetch = [self personFetchRequest];
    [fetch setPredicate:[CPPredicate predicateWithFormat:@"name == %@", @"Alice"]];

    var error = nil;
    var results = [[self ctx] executeFetchRequest:fetch error:@ref(error)];
    [self assert:1 equals:[results count]];
    [self assert:@"Alice" equals:[[results objectAtIndex:0] valueForKey:@"name"]];
}

- (void)testFetchWithSortDescriptors
{
    [self seedRow:[CPDictionary dictionaryWithObject:@"Bob" forKey:@"name"]
        forReference:@"r1"];
    [self seedRow:[CPDictionary dictionaryWithObject:@"Alice" forKey:@"name"]
        forReference:@"r2"];

    var fetch = [self personFetchRequest];
    [fetch setSortDescriptors:[CPArray arrayWithObject:
        [CPSortDescriptor sortDescriptorWithKey:@"name" ascending:YES]]];

    var error = nil;
    var results = [[self ctx] executeFetchRequest:fetch error:@ref(error)];
    [self assert:2 equals:[results count]];
    [self assert:@"Alice" equals:[[results objectAtIndex:0] valueForKey:@"name"]];
    [self assert:@"Bob" equals:[[results objectAtIndex:1] valueForKey:@"name"]];
}

- (void)testFaultingCallsNewValuesForObject
{
    [self seedRow:[CPDictionary dictionaryWithObjectsAndKeys:
                      @"Alice", @"name",
                      [CPNumber numberWithInt:30], @"age"]
        forReference:@"r1"];

    var error = nil;
    var results = [[self ctx] executeFetchRequest:[self personFetchRequest]
                                               error:@ref(error)];
    [self assert:1 equals:[results count]];

    var person = [results objectAtIndex:0];
    [self assert:@"Alice" equals:[person valueForKey:@"name"]];
    [self assert:[CPNumber numberWithInt:30] equals:[person valueForKey:@"age"]];
    [self assertTrue:[[self store] newValuesCallCount] >= 1];
}

/* -- saving ------------------------------------------------------------ */

- (void)testInsertAndSaveRoutesSaveChangesRequest
{
    var person =
        [CPEntityDescription insertNewObjectForEntityForName:@"Person"
                                      inManagedObjectContext:[self ctx]];
    [person setValue:@"Alice" forKey:@"name"];
    [person setValue:[CPNumber numberWithInt:30] forKey:@"age"];
    [self assertTrue:[[person objectID] isTemporaryID]];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    [self assert:1 equals:[[self store] saveRequestCount]];
    [self assert:1 equals:[[self store] lastInsertedCount]];
    [self assert:0 equals:([[self store] lastUpdatedCount]) || 0];
    [self assert:0 equals:([[self store] lastDeletedCount]) || 0];
    [self assertTrue:[[self store] obtainPermanentIDsCallCount] >= 1];
    [self assertFalse:[[person objectID] isTemporaryID]];

    var table = [[[self store] rows] objectForKey:@"Person"];
    [self assert:1 equals:[table count]];
    var row = [[table allValues] objectAtIndex:0];
    [self assert:@"Alice" equals:[row objectForKey:@"name"]];
}

- (void)testInsertedObjectCanBeFetchedBack
{
    var person =
        [CPEntityDescription insertNewObjectForEntityForName:@"Person"
                                      inManagedObjectContext:[self ctx]];
    [person setValue:@"Alice" forKey:@"name"];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    var results = [[self ctx] executeFetchRequest:[self personFetchRequest]
                                               error:@ref(error)];
    [self assert:1 equals:[results count]];
    var fetched = [results objectAtIndex:0];
    [self assert:[person objectID] equals:[fetched objectID]];
    [self assert:@"Alice" equals:[fetched valueForKey:@"name"]];
}

- (void)testUpdateAndSave
{
    var person =
        [CPEntityDescription insertNewObjectForEntityForName:@"Person"
                                      inManagedObjectContext:[self ctx]];
    [person setValue:@"Alice" forKey:@"name"];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    [person setValue:@"Carol" forKey:@"name"];
    [self assertTrue:[[self ctx] save:@ref(error)]];

    [self assert:2 equals:[[self store] saveRequestCount]];
    [self assert:1 equals:[[self store] lastUpdatedCount]];
    [self assert:0 equals:([[self store] lastInsertedCount]) || 0];

    var table = [[[self store] rows] objectForKey:@"Person"];
    [self assert:1 equals:[table count]];
    var row = [[table allValues] objectAtIndex:0];
    [self assert:@"Carol" equals:[row objectForKey:@"name"]];
}

- (void)testDeleteAndSave
{
    var person =
        [CPEntityDescription insertNewObjectForEntityForName:@"Person"
                                      inManagedObjectContext:[self ctx]];
    [person setValue:@"Alice" forKey:@"name"];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    [[self ctx] deleteObject:person];
    [self assertTrue:[[self ctx] save:@ref(error)]];

    [self assert:1 equals:[[self store] lastDeletedCount]];
    [self assert:0 equals:([[[[self store] rows] objectForKey:@"Person"] count]) || 0];

    var results = [[self ctx] executeFetchRequest:[self personFetchRequest]
                                               error:@ref(error)];
    [self assert:0 equals:([results count]) || 0];
}

- (void)testSaveWithoutChangesSendsEmptySaveRequest
{
    /* Apple sends a save changes request to the store even when the
       context has no changes; the request's change sets are empty. */
    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];
    [self assert:1 equals:[[self store] saveRequestCount]];
    [self assert:0 equals:([[self store] lastInsertedCount]) || 0];
    [self assert:0 equals:([[self store] lastUpdatedCount]) || 0];
    [self assert:0 equals:([[self store] lastDeletedCount]) || 0];
}

/* -- entity inheritance ------------------------------------------------ */

- (void)testNewObjectIDForSubentityKeepsSubentity
{
    var managerEntity =
        [[[self model] entitiesByName] objectForKey:@"Manager"];
    var objectID =
        [[self store] newObjectIDForEntity:managerEntity referenceObject:@"m1"];
    [self assertNotNull:objectID];
    [self assert:@"Manager" equals:[[objectID entity] name]];
    [self assertFalse:[objectID isTemporaryID]];
}

- (void)testFetchOfParentEntityIncludesSubentityInstances
{
    [self seedRow:[CPDictionary dictionaryWithObject:@"Alice" forKey:@"name"]
        forReference:@"r1"];
    [[[self store] tableForEntityName:@"Manager"]
        setObject:[CPDictionary dictionaryWithObjectsAndKeys:
                      @"Boss", @"name",
                      [CPNumber numberWithInt:3], @"level"]
           forKey:@"m1"];

    /* A fetch of the parent entity includes subentity instances, which
       keep their own entity and their subentity-specific attributes. */
    var error = nil;
    var results = [[self ctx] executeFetchRequest:[self personFetchRequest]
                                               error:@ref(error)];
    [self assert:2 equals:[results count]];

    var boss = nil;
    for (var object of CDEach(results))
        if ([[[object entity] name] isEqualToString:@"Manager"])
            boss = object;
    [self assertNotNull:boss];
    [self assert:@"Boss" equals:[boss valueForKey:@"name"]];
    [self assert:[CPNumber numberWithInt:3] equals:[boss valueForKey:@"level"]];

    /* A fetch of the subentity finds only its own instances. */
    var managerFetch = [[CPFetchRequest alloc] init];
    [managerFetch setEntity:
        [[[self model] entitiesByName] objectForKey:@"Manager"]];
    var managers = [[self ctx] executeFetchRequest:managerFetch
                                                error:@ref(error)];
    [self assert:1 equals:[managers count]];
    [self assert:@"Boss" equals:[[managers objectAtIndex:0] valueForKey:@"name"]];
}

- (void)testFetchWithoutSubentitiesExcludesSubentityInstances
{
    [self seedRow:[CPDictionary dictionaryWithObject:@"Alice" forKey:@"name"]
        forReference:@"r1"];
    [[[self store] tableForEntityName:@"Manager"]
        setObject:[CPDictionary dictionaryWithObject:@"Boss" forKey:@"name"]
           forKey:@"m1"];

    var fetch = [self personFetchRequest];
    [fetch setIncludesSubentities:NO];

    var error = nil;
    var results = [[self ctx] executeFetchRequest:fetch error:@ref(error)];
    [self assert:1 equals:[results count]];
    [self assert:@"Person" equals:[[[results objectAtIndex:0] entity] name]];
}

- (void)testInsertSubentityAndSave
{
    var boss =
        [CPEntityDescription insertNewObjectForEntityForName:@"Manager"
                                      inManagedObjectContext:[self ctx]];
    [boss setValue:@"Boss" forKey:@"name"];
    [boss setValue:[CPNumber numberWithInt:3] forKey:@"level"];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    /* The permanent object ID keeps the subentity, and the row lands in
       the subentity's table with both the inherited and the
       subentity-specific attributes. */
    [self assert:@"Manager" equals:[[[boss objectID] entity] name]];
    var table = [[[self store] rows] objectForKey:@"Manager"];
    [self assert:1 equals:[table count]];
    var row = [[table allValues] objectAtIndex:0];
    [self assert:@"Boss" equals:[row objectForKey:@"name"]];
    [self assert:[CPNumber numberWithInt:3] equals:[row objectForKey:@"level"]];
}

/* -- reference objects and URI representations ----------------------- */

- (void)testNumberReferenceObjectURIRoundTrips
{
    /* Reference objects are not limited to strings.  Verified on macOS:
       the URI component is "p" + the reference's description, so a
       number 42 travels as "p42". */
    var objectID =
        [[self store] newObjectIDForEntity:[self entity]
                         referenceObject:[CPNumber numberWithInt:42]];

    var uri = [objectID URIRepresentation];
    [self assertNotNull:uri];
    [self assert:@"x-coredata" equals:[uri scheme]];
    [self assert:@"p42" equals:[uri lastPathComponent]];

    var back =
        [[self psc] managedObjectIDForURIRepresentation:uri];
    [self assertNotNull:back];
    [self assert:@"Person" equals:[[back entity] name]];
    [self assertTrue:[[[[self store] referenceObjectForObjectID:back]
                       // TRANSLATE: dot syntax
                       description] rangeOfString:@"42"].location
                      != CPNotFound];
}

- (void)foundation_testDataReferenceObjectURIUsesDescription
{
    /* An OData-backed store may key rows by raw data.  Verified on
       macOS: there is no special hex form - the URI carries "p" plus
       the data's escaped -description (whose exact format differs
       between Foundation implementations, but always contains the hex
       bytes). */
    var bytes = [0x01, 0xAB, 0xFF];
    var objectID =
        [[self store] newObjectIDForEntity:[self entity]
                         referenceObject:[CPData dataWithBytes:bytes
                                                        length:3]];

    var uri = [objectID URIRepresentation];
    [self assertNotNull:uri];
    [self assertTrue:[[[uri path] lastPathComponent] hasPrefix:@"p"] ||
                  [[[uri absoluteString]
                       componentsSeparatedByString:@"/"] count] > 4];

    var back =
        [[self psc] managedObjectIDForURIRepresentation:uri];
    [self assertNotNull:back];
    [self assertTrue:[[[[self store] referenceObjectForObjectID:back]
                       description] rangeOfString:@"01abff"
                                         options:CPCaseInsensitiveSearch]
                      .location != CPNotFound message:@"the reference's bytes survive the round trip"];
}

- (void)testStringReferenceObjectURIMatchesAppleEscaping
{
    /* Verified on macOS: the reference is escaped with URL *path* rules
       (space becomes %20 but "/" survives, splitting the reference over
       path components), and the coordinator hands the store the raw
       remainder without decoding - Apple literally returns
       "key%20with/slash" for this reference.  Lossy, but bit-for-bit
       what Apple does. */
    var objectID =
        [[self store] newObjectIDForEntity:[self entity]
                         referenceObject:@"key with/slash"];

    var uri = [objectID URIRepresentation];
    [self assertNotNull:uri];
    [self assertTrue:[[uri absoluteString]
                      // TRANSLATE: dot syntax
                      rangeOfString:@"/pkey%20with/slash"].location
                      != CPNotFound];

    var back =
        [[self psc] managedObjectIDForURIRepresentation:uri];
    [self assert:@"key%20with/slash" equals:[[self store] referenceObjectForObjectID:back]];
}

/* Grouping by a key path through a to-one relationship (manager.name).
   Apple hands a grouped dictionary fetch to an incremental store to
   shape; the port shapes it in the context for a store that does not say
   it does (-_canShapeDictionaryRequest:), and reads the key path on the
   row's related object, not on the object ID the row holds. */
- (void)testGroupingThroughAToOneRelationship
{
    [self seedRow:[CPDictionary dictionaryWithObject:@"Boss" forKey:@"name"]
        forReference:@"p1"];
    [self seedRow:[CPDictionary dictionaryWithObjectsAndKeys:
                      @"Worker", @"name", @"p1", @"manager"]
        forReference:@"p2"];
    [self seedRow:[CPDictionary dictionaryWithObjectsAndKeys:
                      @"Helper", @"name", @"p1", @"manager"]
        forReference:@"p3"];

    var headcount = [[CPExpressionDescription alloc] init];
    [headcount setName:@"headcount"];
    [headcount setExpression:[CPExpression expressionForFunction:@"count:"
        arguments:[CPArray arrayWithObject:[CPExpression expressionForKeyPath:@"name"]]]];
    [headcount setExpressionResultType:CPInteger64AttributeType];

    var fetch = [self personFetchRequest];
    [fetch setResultType:CPDictionaryResultType];
    [fetch setPropertiesToFetch:[CPArray arrayWithObjects:@"manager.name", headcount, nil]];
    [fetch setPropertiesToGroupBy:[CPArray arrayWithObject:@"manager.name"]];
    [fetch setSortDescriptors:[CPArray arrayWithObject:
        [CPSortDescriptor sortDescriptorWithKey:@"headcount" ascending:YES]]];

    var error = nil;
    var rows = [[self ctx] executeFetchRequest:fetch error:@ref(error)];

    [self assertNotNull:rows];
    [self assert:2 equals:[rows count]];
    [self assertNull:[[rows objectAtIndex:0] objectForKey:@"manager.name"] message:@"Boss has no manager"];
    [self assert:1 equals:[[[rows objectAtIndex:0] objectForKey:@"headcount"] intValue]];
    [self assert:@"Boss" equals:[[rows objectAtIndex:1] objectForKey:@"manager.name"]];
    [self assert:2 equals:[[[rows objectAtIndex:1] objectForKey:@"headcount"] intValue]];
}

/* A store that finds a row changed under a save reports the conflict
   (CPPersistentStoreSaveConflictsError); the context's merge policy
   settles it and the save is tried again. With the error policy, the
   conflicts are the save's error. */
- (void)testStoreReportedConflictsGoThroughTheMergePolicy
{
    [self seedRow:[CPDictionary dictionaryWithObjectsAndKeys:
                      @"Alice", @"name", [CPNumber numberWithInt:30], @"age"]
        forReference:@"a"];
    var aliceID =
        [[self store] newObjectIDForEntity:[self entity] referenceObject:@"a"];
    var alice = [[self ctx] objectWithID:aliceID];
    [self assert:@"Alice" equals:[alice valueForKey:@"name"]];

    [alice setValue:@"Alicia" forKey:@"name"];
    [[self store] setConflictingSaves:1];
    var error = nil;
    [self assertFalse:[[self ctx] save:@ref(error)] message:@"the error policy"];
    [self assert:CPCocoaErrorDomain equals:[error domain]];
    // The store's error, or on some Apple releases the error policy's
    // CPManagedObjectMergeError; both carry the conflicts under one key.
    [self assertTrue:[error code] == CPPersistentStoreSaveConflictsError
                  || [error code] == CPManagedObjectMergeError];
    var conflicts = [[error userInfo] objectForKey:CPPersistentStoreSaveConflictsErrorKey];
    [self assert:1 equals:[conflicts count]];
    [self assert:alice equals:[[conflicts lastObject] sourceObject]];

    [[self ctx] setMergePolicy:CPMergeByPropertyObjectTrumpMergePolicy];
    [[self store] setConflictingSaves:1];
    var savesBefore = [[self store] saveRequestCount];
    error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];
    [self assert:savesBefore + 2 equals:[[self store] saveRequestCount]];
    var row = [[[self store] tableForEntityName:@"Person"] objectForKey:@"a"];
    [self assert:@"Alicia" equals:[row objectForKey:@"name"]];
}

/* A save the merge policy settles and tries again still inserts what it
   inserts, as on Apple: the retry's request has the new objects among its
   inserted ones, not its updated ones. */
- (void)testARetriedSaveStillInsertsItsNewObjects
{
    [self seedRow:[CPDictionary dictionaryWithObjectsAndKeys:
                      @"Alice", @"name", [CPNumber numberWithInt:30], @"age"]
        forReference:@"a"];
    var alice = [[self ctx] objectWithID:
        [[self store] newObjectIDForEntity:[self entity] referenceObject:@"a"]];
    [self assert:@"Alice" equals:[alice valueForKey:@"name"]];
    [[self ctx] setMergePolicy:CPMergeByPropertyObjectTrumpMergePolicy];

    [alice setValue:@"Alicia" forKey:@"name"];
    for (var name of CDEach(@[ @"Bob", @"Carol" ])) {
        var boss = [CPEntityDescription insertNewObjectForEntityForName:@"Person"
                                                              inManagedObjectContext:[self ctx]];
        [boss setValue:[name stringByAppendingString:@"'s boss"] forKey:@"name"];
        var worker = [CPEntityDescription insertNewObjectForEntityForName:@"Person"
                                                                inManagedObjectContext:[self ctx]];
        [worker setValue:name forKey:@"name"];
        [worker setValue:boss forKey:@"manager"];
    }

    [[self store] setConflictingSaves:1];
    var savesBefore = [[self store] saveRequestCount];
    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];
    [self assert:savesBefore + 2 equals:[[self store] saveRequestCount]];
    [self assert:4 equals:[[self store] lastInsertedCount] message:@"the retry inserts the new objects"];
    [self assert:1 equals:[[self store] lastUpdatedCount] message:@"and updates only Alice"];
    [self assertFalse:[[self ctx] hasChanges]];
    [self assert:5 equals:[[[self store] tableForEntityName:@"Person"] count]];
}

- (void)testDictionaryFetchIsShapedByTheStore
{
    /* On a clean context the store itself answers a dictionary fetch,
       building rows from its persisted state. */
    [self seedRow:[CPDictionary dictionaryWithObjectsAndKeys:
                      @"Alice", @"name",
                      [CPNumber numberWithInt:30], @"age"]
        forReference:@"r1"];

    var fetch = [self personFetchRequest];
    [fetch setResultType:CPDictionaryResultType];
    [fetch setPropertiesToFetch:[CPArray arrayWithObject:@"name"]];

    var error = nil;
    var fetchesBefore = [[self store] fetchRequestCount];
    var rows = [[self ctx] executeFetchRequest:fetch error:@ref(error)];

    [self assertNotNull:rows];
    [self assert:[CPArray arrayWithObject:
            [CPDictionary dictionaryWithObject:@"Alice" forKey:@"name"]] equals:rows];
    [self assertTrue:[[self store] fetchRequestCount] > fetchesBefore];
}

/* -- relationship faulting ------------------------------------------- */

- (void)seedManagedPair
{
    /* p1 is the manager of p2; p1's reports contain p2. */
    [self seedRow:[CPDictionary dictionaryWithObjectsAndKeys:
                      @"Boss", @"name",
                      [CPArray arrayWithObject:@"p2"], @"reports"]
        forReference:@"p1"];
    [self seedRow:[CPDictionary dictionaryWithObjectsAndKeys:
                      @"Worker", @"name",
                      @"p1", @"manager"]
        forReference:@"p2"];
}

- (void)testToOneRelationshipIsSatisfiedFromTheNode
{
    [self seedManagedPair];

    var workerID =
        [[self store] newObjectIDForEntity:[self entity] referenceObject:@"p2"];
    var worker = [[self ctx] objectWithID:workerID];

    /* Fire the row fault first (which may fetch to-many relationships,
       depending on the implementation's laziness), then measure: the
       to-one must be satisfied from the CPManagedObjectID the node
       supplied, without an additional newValueForRelationship: round
       trip. */
    [self assert:@"Worker" equals:[worker valueForKey:@"name"]];

    var callsBefore = [[self store] relationshipCallCount];
    var boss = [worker valueForKey:@"manager"];

    [self assertNotNull:boss];
    [self assert:callsBefore equals:[[self store] relationshipCallCount] message:@"the to-one must be satisfied from the node"];
    [self assert:@"Boss" equals:[boss valueForKey:@"name"]];
}

/* A to-one the node gives as CPNull is the store saying there is none:
   firing the row fault asks nothing more for it, as on Apple (checked on
   macOS 15), and it reads as nil.  Only a to-one the node leaves out is
   asked for. */
- (void)testAToOneTheNodeGivesAsNullIsNotAskedFor
{
    [self seedRow:[CPDictionary dictionaryWithObjectsAndKeys:
                      @"Loner", @"name",
                      [CPNull null], @"manager"]
        forReference:@"p3"];

    var loner = [[self ctx] objectWithID:
        [[self store] newObjectIDForEntity:[self entity] referenceObject:@"p3"]];
    var callsBefore = [[self store] relationshipCallCount];

    [self assert:@"Loner" equals:[loner valueForKey:@"name"]];
    [self assertNull:[loner valueForKey:@"manager"]];
    [self assert:callsBefore equals:[[self store] relationshipCallCount] message:@"no newValueForRelationship for a to-one the node gives as CPNull"];
}

/* To-many relationships are lazy: firing the row fault does not fetch
   them; the newValueForRelationship: round trip happens on first
   access and is cached.  Verified against Apple 2026-08-22: firing
   p1's row fault cost exactly ONE relationship call - Apple resolving
   the to-one ("manager") that the node did not include, NOT the
   to-many - and accessing the to-many added exactly one more.  The
   port does the same. */
- (void)testToManyRelationshipFaultIsLazy
{
    [self seedManagedPair];

    var bossID =
        [[self store] newObjectIDForEntity:[self entity] referenceObject:@"p1"];
    var boss = [[self ctx] objectWithID:bossID];

    var callsBefore = [[self store] relationshipCallCount];

    /* Fire the row fault: the node-omitted to-one is resolved as part
       of the row snapshot (one call); the to-many stays a fault. */
    [self assert:@"Boss" equals:[boss valueForKey:@"name"]];
    [self assert:callsBefore + 1 equals:[[self store] relationshipCallCount] message:@"row loading resolves the missing to-one and nothing else"];

    /* First to-many access pays exactly one round trip... */
    var reports = [boss valueForKey:@"reports"];
    [self assert:1 equals:[reports count]];
    [self assert:callsBefore + 2 equals:[[self store] relationshipCallCount]];

    /* ...and the resolved value is cached. */
    reports = [boss valueForKey:@"reports"];
    [self assert:1 equals:[reports count]];
    [self assert:callsBefore + 2 equals:[[self store] relationshipCallCount]];
}

/* Firing a row fault resolves a to-one the node left out through the
   store, and that round trip is serialized like every other: a context
   on another queue may be using the store at the same moment, and a
   store with one connection to a server cannot take two requests at
   once. */
- (void)testResolvingAMissingToOneHoldsTheCoordinatorLock
{
    [self seedManagedPair];

    var bossID =
        [[self store] newObjectIDForEntity:[self entity] referenceObject:@"p1"];
    var boss = [[self ctx] objectWithID:bossID];

    [self assert:@"Boss" equals:[boss valueForKey:@"name"]];
    [self assertTrue:[[self store] relationshipCallCount] > 0];

    /* How the round trip is serialized is the framework's own business,
       and only this one's is observable from here: Apple's coordinator
       serializes store access on a queue of its own, where -lock and
       -tryLock are legacy API that nothing takes, so the probe sees an
       unlocked coordinator however careful the framework is being
       (checked on macOS 2026-09-30).  The deadlock this guards against
       is real on either, but only here can a test say so. */
    [self assert:0 equals:([[self store] unlockedRelationshipCallCount]) || 0];
}

- (void)testToManyRelationshipGoesThroughNewValueForRelationship
{
    [self seedManagedPair];

    var bossID =
        [[self store] newObjectIDForEntity:[self entity] referenceObject:@"p1"];
    var boss = [[self ctx] objectWithID:bossID];

    var callsBefore = [[self store] relationshipCallCount];
    var reports = [boss valueForKey:@"reports"];

    [self assert:1 equals:[reports count]];
    [self assert:@"Worker" equals:[[reports anyObject] valueForKey:@"name"]];
    [self assertTrue:[[self store] relationshipCallCount] > callsBefore message:@"a to-many fault is satisfied by the store"];
}

/* relationshipKeyPathsForPrefetching on a fetch that takes the pending
   overlay path: the context fulfills the prefetch itself, driving the
   store's newValueForRelationship during the fetch, so later access
   does not go back to the store. */
- (void)testPrefetchKeyPathsFulfilledOnOverlayRows
{
    [self seedManagedPair];

    /* A pending insert keeps the context dirty so the fetch merges. */
    var extra =
        [CPEntityDescription insertNewObjectForEntityForName:@"Person"
                                      inManagedObjectContext:[self ctx]];
    [extra setValue:@"Extra" forKey:@"name"];

    var fetch = [self personFetchRequest];
    [fetch setPredicate:[CPPredicate predicateWithFormat:@"name == %@",
                                     @"Boss"]];
    [fetch setRelationshipKeyPathsForPrefetching:
        [CPArray arrayWithObject:@"reports"]];

    var error = nil;
    var result = [[self ctx] executeFetchRequest:fetch error:@ref(error)];

    [self assertNotNull:result];
    [self assert:1 equals:[result count]];

    /* The port fulfills the hint during the fetch; whether Apple
       prefetches through a custom incremental store here is not
       something it documents, so the round-trip accounting is
       port-only. */
    var callsAfterFetch = [[self store] relationshipCallCount];

    var reports = [[result lastObject] valueForKey:@"reports"];

    [self assert:1 equals:[reports count]];
    [self assert:@"Worker" equals:[[reports anyObject] valueForKey:@"name"]];
    [self assert:callsAfterFetch equals:[[self store] relationshipCallCount] message:@"prefetched relationship must not hit the store again"];
}

- (void)testRelationshipsSurviveSaveAndRefetch
{
    var boss =
        [CPEntityDescription insertNewObjectForEntityForName:@"Person"
                                      inManagedObjectContext:[self ctx]];
    [boss setValue:@"Boss" forKey:@"name"];
    var worker =
        [CPEntityDescription insertNewObjectForEntityForName:@"Person"
                                      inManagedObjectContext:[self ctx]];
    [worker setValue:@"Worker" forKey:@"name"];
    [worker setValue:boss forKey:@"manager"];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    /* A second context resolves the persisted relationship rows. */
    var ctx2 = [[CPManagedObjectContext alloc] init];
    [ctx2 setPersistentStoreCoordinator:[self psc]];

    var fetch = [self personFetchRequest];
    [fetch setPredicate:[CPPredicate predicateWithFormat:@"name == %@",
                                     @"Worker"]];
    var workers = [ctx2 executeFetchRequest:fetch error:@ref(error)];
    [self assert:1 equals:[workers count]];
    [self assert:@"Boss" equals:[[[workers lastObject] valueForKey:@"manager"]
                              valueForKey:@"name"]];
}

- (void)testAStoresSaveErrorIsTheSavesError
{
    /* Apple's -save: gives the error the store failed with, as it is,
       when one store fails: the application reads its domain, code and
       userInfo (a validation failure's object and key, say). */
    var person = [[CPManagedObject alloc] initWithEntity:[self entity] insertIntoManagedObjectContext:[self ctx]];
    [person setValue:@"Ann" forKey:@"name"];
    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    var refusal = [CPError errorWithDomain:@"org.example.store" code:42 userInfo:@{ CPLocalizedDescriptionKey: @"Refused" }];
    [[self store] setSaveError:refusal];
    [person setValue:@"Bob" forKey:@"name"];
    error = nil;
    [self assertFalse:[[self ctx] save:@ref(error)]];
    [self assert:@"org.example.store" equals:[error domain]];
    [self assert:42 equals:[error code]];
    [[self store] setSaveError:nil];
    [[self ctx] rollback];

    [[self store] setPermanentIDsError:refusal];
    var cy = [[CPManagedObject alloc] initWithEntity:[self entity] insertIntoManagedObjectContext:[self ctx]];
    [cy setValue:@"Cy" forKey:@"name"];
    error = nil;
    [self assertFalse:[[self ctx] save:@ref(error)]];
    [self assert:@"org.example.store" equals:[error domain]];
    [self assert:42 equals:[error code]];
}

- (void)testObjectIDsAreEqualByWhatTheyName
{
    /* Apple: permanent IDs of one row are equal (and hash alike) whatever
       instance a store gave; a temporary one is equal only to itself; a
       saved object has the permanent ID its store gave, and the objects
       related to it name it by that ID. */
    var ann = [[CPManagedObject alloc] initWithEntity:[self entity] insertIntoManagedObjectContext:[self ctx]];
    [ann setValue:@"Ann" forKey:@"name"];
    var temporary = [ann objectID];
    [self assertTrue:[temporary isTemporaryID]];
    [self assert:temporary equals:temporary];
    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];
    var permanent = [ann objectID];
    [self assertFalse:[permanent isTemporaryID]];
    [self assertTrue:[temporary isTemporaryID] message:@"the temporary ID stays temporary"];
    [self assertFalse:[temporary isEqual:permanent]];

    var again = [[self psc] managedObjectIDForURIRepresentation:[permanent URIRepresentation]];
    [self assert:permanent equals:again];
    [self assert:[permanent hash] equals:[again hash]];
    [self assertTrue:[[CPSet setWithObject:permanent] containsObject:again]];
    [self assert:ann equals:[[self ctx] objectWithID:again] message:@"one object for the row"];
}

/* Apple's coordinator keeps rows for its own SQLite store only: an
   incremental store of one's own is asked for its row by every fault and
   every refresh, whichever context holds the object and whatever the
   stalenessInterval (-1, as for any context). */
- (void)testAnIncrementalStoreIsAskedForEveryFaultAndRefresh
{
    [self seedRow:@{ @"name" : @"v1", @"age" : 1 } forReference:@"r1"];
    var one = [[[self ctx] executeFetchRequest:[self personFetchRequest] error:nil] firstObject];
    [self assert:@"v1" equals:[one valueForKey:@"name"]];
    [self assert:-1 equals:[[self ctx] stalenessInterval]];

    [self seedRow:@{ @"name" : @"v2", @"age" : 1 } forReference:@"r1"];
    var other = [[CPManagedObjectContext alloc] init];
    [other setPersistentStoreCoordinator:[self psc]];
    var two = [other objectWithID:[one objectID]];
    [self assert:@"v2" equals:[two valueForKey:@"name"] message:@"another context, while one holds the object"];

    [[self ctx] refreshObject:one mergeChanges:NO];
    [self assert:@"v2" equals:[one valueForKey:@"name"] message:@"refreshed"];

    [self seedRow:@{ @"name" : @"v3", @"age" : 1 } forReference:@"r1"];
    [[self ctx] refreshObject:one mergeChanges:YES];
    [self assert:@"v3" equals:[one valueForKey:@"name"] message:@"refreshed, merging"];
}

@end
