@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"
@import "VersioningTestModels.j"

// Translated from FreeCoreData's Tests/NSPendingChangesFetchTests.m (CPPendingChangesFetchTest).
/* CPPendingChangesFetchTests - the result-type-aware pending-change
   overlay: the store answers with the last saved state, then the
   context patches membership with this context's unsaved inserts,
   updates and deletes, and emits the answer in the shape resultType
   asked for.  These tests are written against Apple's documented
   behavior so they run identically against Apple's CoreData on macOS
   and against the GNUstep port.

   The fixture mirrors an "unsaved edits vs a filtered fetch" scenario:
   saved rows alpha(22), bravo(25), charlie(10); pending: alpha updated
   to 5 (falls out of `salary > 20`), charlie updated to 21 (falls IN),
   bravo deleted, delta(30) and echo(40) inserted.  The merged
   membership for `salary > 20` is {charlie, delta, echo}; the saved
   membership is {alpha, bravo}.

   Documented Apple behavior encoded here:
   - includesPendingChanges defaults to YES and controls the overlay;
     NO returns only what "matched the predicate in the persistent
     store" (values shown by returned managed objects are still the
     context's in-memory ones - membership and values are separate).
   - CPDictionaryResultType never reflects pending changes: "the array
     returned from the fetch reflects the current state in the
     persistent store" (includesPendingChanges YES is documented as
     unsupported for dictionaries).
   - Counts reflect the same membership the equivalent object fetch
     would return.
   - Sorting and fetchLimit/fetchOffset apply to the merged result. */



@implementation CPPendingChangesFetchTest : OJTestCase
{
    CPURL storeURL @accessors;
    CPManagedObjectContext ctx @accessors;
    CPManagedObject alpha @accessors;
    CPManagedObject bravo @accessors;
    CPManagedObject charlie @accessors;
}

- (void)setUp
{
    var fileName = [[[CPProcessInfo processInfo] globallyUniqueString]
                             stringByAppendingPathExtension:@"store"];
    [self setStoreURL:[CPURL fileURLWithPath:
        [CPTemporaryDirectory() stringByAppendingPathComponent:fileName]]];
}

- (void)tearDown
{
    var fileManager = [CPFileManager defaultManager];

    [fileManager removeItemAtURL:[self storeURL] error:nil];
    [fileManager removeItemAtPath:[[[self storeURL] path]
                                      stringByAppendingString:@"-wal"]
                            error:nil];
    [fileManager removeItemAtPath:[[[self storeURL] path]
                                      stringByAppendingString:@"-shm"]
                            error:nil];
    [self setStoreURL:nil];
    [self setCtx:nil];
    [self setAlpha:nil];
    [self setBravo:nil];
    [self setCharlie:nil];
}

- contextWithStoreType:storeType
{
    var psc = [[CPPersistentStoreCoordinator alloc]
        initWithManagedObjectModel:VersioningTestModelV1()];
    var error = nil;
    var store = [psc addPersistentStoreWithType:storeType
                                                 configuration:nil
                                                           URL:[self storeURL]
                                                       options:nil
                                                         error:@ref(error)];
    [self assertNotNull:store];

    var ctx = [[CPManagedObjectContext alloc] init];
    [ctx setPersistentStoreCoordinator:psc];
    return ctx;
}

- insertEmployeeNamed:name
                                  salary:salary
                               inContext:ctx
{
    var employee =
        [CPEntityDescription insertNewObjectForEntityForName:@"Employee"
                                      inManagedObjectContext:ctx];
    [employee setValue:name forKey:@"name"];
    [employee setValue:[CPNumber numberWithInt:salary] forKey:@"salary"];
    return employee;
}

/* Saves alpha/bravo/charlie, then applies the unsaved edits described
   in the header comment, leaving the context dirty. */
- (void)buildDirtyFixture
{
    [self setCtx:[self contextWithStoreType:CPInMemoryStoreType]];

    [self setAlpha:[self insertEmployeeNamed:@"alpha" salary:22
                                 inContext:[self ctx]]];
    [self setBravo:[self insertEmployeeNamed:@"bravo" salary:25
                                 inContext:[self ctx]]];
    [self setCharlie:[self insertEmployeeNamed:@"charlie" salary:10
                                   inContext:[self ctx]]];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    [[self alpha] setValue:[CPNumber numberWithInt:5] forKey:@"salary"];
    [[self charlie] setValue:[CPNumber numberWithInt:21] forKey:@"salary"];
    [[self ctx] deleteObject:[self bravo]];
    [self insertEmployeeNamed:@"delta" salary:30 inContext:[self ctx]];
    [self insertEmployeeNamed:@"echo" salary:40 inContext:[self ctx]];
}

- matchingRequestWithResultType:type
{
    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[CPEntityDescription entityForName:@"Employee"
                                 inManagedObjectContext:[self ctx]]];
    [fetch setPredicate:[CPPredicate predicateWithFormat:@"salary > 20"]];
    [fetch setSortDescriptors:[CPArray arrayWithObject:
        [CPSortDescriptor sortDescriptorWithKey:@"name" ascending:YES]]];
    [fetch setResultType:type];
    return fetch;
}

- namesOfObjects:objects
{
    var names = [CPMutableArray array];
    for (var object of CDEach(objects))
        [names addObject:[object valueForKey:@"name"]];
    return names;
}

/* ------------------------------------------------------------------ */
/* ------------------------------------------------------------------ */

- (void)testObjectFetchAppliesPendingOverlay
{
    [self buildDirtyFixture];

    var error = nil;
    var result = [[self ctx] executeFetchRequest:
        [self matchingRequestWithResultType:CPManagedObjectResultType]
                                              error:@ref(error)];
    [self assertNotNull:result];

    /* bravo dropped (deleted), alpha dropped (updated out of the
       predicate), charlie added (updated INTO the predicate), delta and
       echo added (unsaved inserts). */
    [self assert:([CPArray arrayWithObjects:@"charlie", @"delta", @"echo", nil]) equals:[self namesOfObjects:result]];

    /* Values are the in-memory ones. */
    [self assert:21 equals:[[[result objectAtIndex:0] valueForKey:@"salary"]
                       intValue]];
}

- (void)testIncludesPendingChangesNOReturnsSavedMembership
{
    [self buildDirtyFixture];

    var fetch =
        [self matchingRequestWithResultType:CPManagedObjectResultType];
    [fetch setIncludesPendingChanges:NO];

    var error = nil;
    var result = [[self ctx] executeFetchRequest:fetch error:@ref(error)];
    [self assertNotNull:result];

    /* Membership is the store's saved answer... */
    [self assert:([CPArray arrayWithObjects:@"alpha", @"bravo", nil]) equals:[self namesOfObjects:result]];

    /* ...while the returned objects still show this context's unsaved
       values - membership and values are separate questions. */
    [self assert:5 equals:[[[result objectAtIndex:0] valueForKey:@"salary"]
                       intValue]];
}

/* ------------------------------------------------------------------ */
/* ------------------------------------------------------------------ */

- (void)testObjectIDFetchAppliesPendingOverlay
{
    [self buildDirtyFixture];

    var error = nil;
    var result = [[self ctx] executeFetchRequest:
        [self matchingRequestWithResultType:CPManagedObjectIDResultType]
                                              error:@ref(error)];
    [self assertNotNull:result];
    [self assert:3 equals:[result count]];

    for (var entry of CDEach(result))
        [self assertTrue:[entry isKindOfClass:[CPManagedObjectID class]]];

    /* Same membership as the object fetch: charlie's saved ID plus the
       two unsaved inserts, whose IDs are still temporary.  Ordering is
       deliberately not asserted: verified on macOS, Apple does not
       apply the sort descriptors to the overlay-only portion of an ID
       fetch (the saved row's ID came last despite the name sort). */
    [self assertTrue:[result containsObject:[[self charlie] objectID]]];
    [self assertFalse:[result containsObject:[[self alpha] objectID]]];
    [self assertFalse:[result containsObject:[[self bravo] objectID]]];

    var temporary = 0;
    for (var entry of CDEach(result))
        if ([entry isTemporaryID])
            temporary++;
    [self assert:2 equals:temporary message:@"the two unsaved inserts carry temporary IDs"];
}

/* ------------------------------------------------------------------ */
/* ------------------------------------------------------------------ */

- (void)testCountFetchAppliesPendingOverlay
{
    [self buildDirtyFixture];

    var error = nil;
    var result = [[self ctx] executeFetchRequest:
        [self matchingRequestWithResultType:CPCountResultType]
                                              error:@ref(error)];
    [self assertNotNull:result];
    [self assert:1 equals:[result count]];
    [self assert:3 equals:[[result lastObject] unsignedIntegerValue]];

    [self assert:3 equals:[[self ctx] countForFetchRequest:
        [self matchingRequestWithResultType:CPManagedObjectResultType]
                                            error:@ref(error)]];

    /* The saved picture is still one flag away. */
    var savedCount =
        [self matchingRequestWithResultType:CPCountResultType];
    [savedCount setIncludesPendingChanges:NO];
    result = [[self ctx] executeFetchRequest:savedCount error:@ref(error)];
    [self assert:2 equals:[[result lastObject] unsignedIntegerValue]];
}

/* ------------------------------------------------------------------ */
/* ------------------------------------------------------------------ */

- (void)testDictionaryFetchReflectsStoreOnly
{
    [self buildDirtyFixture];

    /* Documented Apple behavior: dictionary results always reflect the
       persistent store; pending changes are never merged in. */
    var fetch =
        [self matchingRequestWithResultType:CPDictionaryResultType];
    [fetch setPropertiesToFetch:
        [CPArray arrayWithObjects:@"name", @"salary", nil]];

    var error = nil;
    var rows = [[self ctx] executeFetchRequest:fetch error:@ref(error)];
    [self assertNotNull:rows];

    var expected = [CPArray arrayWithObjects:
        [CPDictionary dictionaryWithObjectsAndKeys:
            @"alpha", @"name", [CPNumber numberWithInt:22], @"salary"],
        [CPDictionary dictionaryWithObjectsAndKeys:
            @"bravo", @"name", [CPNumber numberWithInt:25], @"salary"],
        nil];
    [self assert:expected equals:rows];
}

- (void)testDictionaryFetchDefaultKeysAreAllAttributes
{
    /* With no propertiesToFetch, dictionary rows carry every attribute
       of the entity (relationships never appear). */
    [self setCtx:[self contextWithStoreType:CPInMemoryStoreType]];
    var employee = [self insertEmployeeNamed:@"alice"
                                                   salary:9
                                                inContext:[self ctx]];
    [employee setValue:[CPDate dateWithTimeIntervalSinceReferenceDate:1000]
                forKey:@"hireDate"];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[CPEntityDescription entityForName:@"Employee"
                                 inManagedObjectContext:[self ctx]]];
    [fetch setResultType:CPDictionaryResultType];

    var rows = [[self ctx] executeFetchRequest:fetch error:@ref(error)];
    [self assertNotNull:rows];
    [self assert:1 equals:[rows count]];

    var row = [rows lastObject];
    [self assert:@"alice" equals:[row objectForKey:@"name"]];
    [self assert:9 equals:[[row objectForKey:@"salary"] intValue]];
    [self assertTrue:Math.abs(([[row objectForKey:@"hireDate"] timeIntervalSinceReferenceDate]) - (1000.0)) <= (0.001)];
    /* The department relationship must not appear as a key. */
    [self assertNull:[row objectForKey:@"department"]];
}

- (void)testDictionaryFetchOnAtomicStore
{
    /* Atomic stores have no shaping of their own; the context builds
       the rows from the cache-node snapshots. */
    [self setCtx:[self contextWithStoreType:CPInMemoryStoreType]];
    [self insertEmployeeNamed:@"xray" salary:22 inContext:[self ctx]];
    [self insertEmployeeNamed:@"yankee" salary:10 inContext:[self ctx]];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[CPEntityDescription entityForName:@"Employee"
                                 inManagedObjectContext:[self ctx]]];
    [fetch setResultType:CPDictionaryResultType];
    [fetch setPredicate:[CPPredicate predicateWithFormat:@"salary > 20"]];
    [fetch setPropertiesToFetch:[CPArray arrayWithObject:@"name"]];

    var rows = [[self ctx] executeFetchRequest:fetch error:@ref(error)];
    [self assertNotNull:rows];
    [self assert:[CPArray arrayWithObject:
            [CPDictionary dictionaryWithObject:@"xray" forKey:@"name"]] equals:rows];
}

- (void)testDistinctDictionaryRows
{
    [self setCtx:[self contextWithStoreType:CPInMemoryStoreType]];
    [self insertEmployeeNamed:@"dup" salary:1 inContext:[self ctx]];
    [self insertEmployeeNamed:@"dup" salary:2 inContext:[self ctx]];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[CPEntityDescription entityForName:@"Employee"
                                 inManagedObjectContext:[self ctx]]];
    [fetch setResultType:CPDictionaryResultType];
    [fetch setPropertiesToFetch:[CPArray arrayWithObject:@"name"]];
    [fetch setReturnsDistinctResults:YES];

    var rows = [[self ctx] executeFetchRequest:fetch error:@ref(error)];
    [self assertNotNull:rows];
    [self assert:1 equals:[rows count]];
    [self assert:@"dup" equals:[[rows lastObject] objectForKey:@"name"]];
}

/* ------------------------------------------------------------------ */
/* ------------------------------------------------------------------ */

- (void)testSortAndWindowOnCleanContext
{
    /* With nothing pending the window is exact on both platforms: the
       store applies the sort, offset and limit itself. */
    [self setCtx:[self contextWithStoreType:CPInMemoryStoreType]];
    [self insertEmployeeNamed:@"a" salary:5 inContext:[self ctx]];
    [self insertEmployeeNamed:@"b" salary:21 inContext:[self ctx]];
    [self insertEmployeeNamed:@"c" salary:30 inContext:[self ctx]];
    [self insertEmployeeNamed:@"d" salary:40 inContext:[self ctx]];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[CPEntityDescription entityForName:@"Employee"
                                 inManagedObjectContext:[self ctx]]];
    [fetch setSortDescriptors:[CPArray arrayWithObject:
        [CPSortDescriptor sortDescriptorWithKey:@"salary" ascending:YES]]];
    [fetch setFetchOffset:1];
    [fetch setFetchLimit:2];

    var result = [[self ctx] executeFetchRequest:fetch error:@ref(error)];
    [self assertNotNull:result];
    [self assert:([CPArray arrayWithObjects:@"b", @"c", nil]) equals:[self namesOfObjects:result]];
}

- (void)testSortAndWindowWithPendingChanges
{
    [self buildDirtyFixture];

    /* In-memory salaries: alpha 5, charlie 21, delta 30, echo 40 (bravo
       deleted).  Sorted ascending, offset 1 and limit 2 over the MERGED
       set would be [charlie, delta].

       Apple documents fetchLimit combined with pending changes as
       unreliable, and indeed returns [alpha, charlie] here (verified on
       macOS: the window is applied in the store against saved values,
       the overlay is folded into that windowed result, and only the
       limit is re-applied).  So only the limit is asserted portably;
       the port's stronger post-merge windowing is asserted on GNUstep,
       where it is a deliberate improvement inside Apple's documented
       undefined zone. */
    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[CPEntityDescription entityForName:@"Employee"
                                 inManagedObjectContext:[self ctx]]];
    [fetch setSortDescriptors:[CPArray arrayWithObject:
        [CPSortDescriptor sortDescriptorWithKey:@"salary" ascending:YES]]];
    [fetch setFetchOffset:1];
    [fetch setFetchLimit:2];

    var error = nil;
    var result = [[self ctx] executeFetchRequest:fetch error:@ref(error)];
    [self assertNotNull:result];
    [self assert:2 equals:[result count] message:@"the limit applies even with pending changes"];

    [self assert:([CPArray arrayWithObjects:@"charlie", @"delta", nil]) equals:[self namesOfObjects:result]];
}

/* ------------------------------------------------------------------ */
/* ------------------------------------------------------------------ */

- (void)testOverlayOnAtomicStore
{
    /* The overlay is context work, so it behaves identically for an
       atomic store. */
    [self setCtx:[self contextWithStoreType:CPInMemoryStoreType]];

    var xray = [self insertEmployeeNamed:@"xray" salary:22
                                            inContext:[self ctx]];
    var yankee = [self insertEmployeeNamed:@"yankee" salary:10
                                              inContext:[self ctx]];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    [yankee setValue:[CPNumber numberWithInt:21] forKey:@"salary"];
    [[self ctx] deleteObject:xray];
    [self insertEmployeeNamed:@"zulu" salary:30 inContext:[self ctx]];

    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[CPEntityDescription entityForName:@"Employee"
                                 inManagedObjectContext:[self ctx]]];
    [fetch setPredicate:[CPPredicate predicateWithFormat:@"salary > 20"]];
    [fetch setSortDescriptors:[CPArray arrayWithObject:
        [CPSortDescriptor sortDescriptorWithKey:@"name" ascending:YES]]];

    var result = [[self ctx] executeFetchRequest:fetch error:@ref(error)];
    [self assertNotNull:result];
    [self assert:([CPArray arrayWithObjects:@"yankee", @"zulu", nil]) equals:[self namesOfObjects:result]];

    [self assert:2 equals:[[self ctx] countForFetchRequest:fetch error:@ref(error)]];
}

/* ------------------------------------------------------------------ */
/* ------------------------------------------------------------------ */

/* Person(name) with subentity Manager(level). */
function inheritancePendingModel()
{
    var personName = [[CPAttributeDescription alloc] init];
    [personName setName:@"name"];
    [personName setAttributeType:CPStringAttributeType];
    [personName setOptional:YES];

    var level = [[CPAttributeDescription alloc] init];
    [level setName:@"level"];
    [level setAttributeType:CPInteger32AttributeType];
    [level setOptional:YES];

    var person = [[CPEntityDescription alloc] init];
    [person setName:@"Person"];
    [person setManagedObjectClassName:@"CPManagedObject"];
    [person setProperties:[CPArray arrayWithObject:personName]];

    var manager = [[CPEntityDescription alloc] init];
    [manager setName:@"Manager"];
    [manager setManagedObjectClassName:@"CPManagedObject"];
    [manager setProperties:[CPArray arrayWithObject:level]];

    [person setSubentities:[CPArray arrayWithObject:manager]];

    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:[CPArray arrayWithObjects:person, manager, nil]];
    return model;
}

- inheritanceContextWithStoreType:storeType
{
    var psc = [[CPPersistentStoreCoordinator alloc]
        initWithManagedObjectModel:inheritancePendingModel()];
    var error = nil;
    var store = [psc addPersistentStoreWithType:storeType
                                                 configuration:nil
                                                           URL:[self storeURL]
                                                       options:nil
                                                         error:@ref(error)];
    [self assertNotNull:store];

    var ctx = [[CPManagedObjectContext alloc] init];
    [ctx setPersistentStoreCoordinator:psc];
    return ctx;
}

/* includesSubentities NO must exclude subentity instances from BOTH
   layers of the fetch - the store's saved membership AND the pending
   overlay (a pending Manager insert must not leak into a Person-only
   fetch). */
- (void)checkSubentityOverlayWithStoreType:storeType
{
    var ctx =
        [self inheritanceContextWithStoreType:storeType];

    var pat =
        [CPEntityDescription insertNewObjectForEntityForName:@"Person"
                                      inManagedObjectContext:ctx];
    [pat setValue:@"pat" forKey:@"name"];
    var mia =
        [CPEntityDescription insertNewObjectForEntityForName:@"Manager"
                                      inManagedObjectContext:ctx];
    [mia setValue:@"mia" forKey:@"name"];

    var error = nil;
    [self assertTrue:[ctx save:@ref(error)]];

    /* Pending: a Manager insert and a Person update keep the context
       dirty so the overlay runs. */
    var max =
        [CPEntityDescription insertNewObjectForEntityForName:@"Manager"
                                      inManagedObjectContext:ctx];
    [max setValue:@"max" forKey:@"name"];
    [pat setValue:@"patricia" forKey:@"name"];

    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[CPEntityDescription entityForName:@"Person"
                                 inManagedObjectContext:ctx]];

    var everyone = [ctx executeFetchRequest:fetch error:@ref(error)];
    [self assertNotNull:everyone];
    [self assert:3 equals:[everyone count] message:@"subentities included by default, pending insert merged"];

    [fetch setIncludesSubentities:NO];

    var personsOnly = [ctx executeFetchRequest:fetch error:@ref(error)];
    [self assertNotNull:personsOnly];
    [self assert:1 equals:[personsOnly count]];
    [self assert:@"patricia" equals:[[personsOnly lastObject] valueForKey:@"name"]];
}

- (void)testPendingSubentityInsertHonorsIncludesSubentities
{
    [self checkSubentityOverlayWithStoreType:CPInMemoryStoreType];
}

- (void)testPendingSubentityInsertHonorsIncludesSubentitiesOnAtomicStore
{
    [self checkSubentityOverlayWithStoreType:CPInMemoryStoreType];
}

/* ------------------------------------------------------------------ */
/* ------------------------------------------------------------------ */

/* NO realizes the returned objects ("you know you will need to access
   the property values"); the default YES leaves them as faults. */
- (void)testReturnsObjectsAsFaultsControlsRealization
{
    [self setCtx:[self contextWithStoreType:CPInMemoryStoreType]];
    [self insertEmployeeNamed:@"alpha" salary:22 inContext:[self ctx]];
    [self insertEmployeeNamed:@"bravo" salary:25 inContext:[self ctx]];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    var psc = [[self ctx] persistentStoreCoordinator];

    /* Fresh context, default request: faults. */
    var ctx2 = [[CPManagedObjectContext alloc] init];
    [ctx2 setPersistentStoreCoordinator:psc];

    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[CPEntityDescription entityForName:@"Employee"
                                 inManagedObjectContext:ctx2]];

    var asFaults = [ctx2 executeFetchRequest:fetch error:@ref(error)];
    [self assert:2 equals:[asFaults count]];

    /* Fresh context, returnsObjectsAsFaults NO: realized objects. */
    var ctx3 = [[CPManagedObjectContext alloc] init];
    [ctx3 setPersistentStoreCoordinator:psc];

    var realized = [[CPFetchRequest alloc] init];
    [realized setEntity:[CPEntityDescription entityForName:@"Employee"
                                    inManagedObjectContext:ctx3]];
    [realized setReturnsObjectsAsFaults:NO];

    var asObjects = [ctx3 executeFetchRequest:realized error:@ref(error)];
    [self assert:2 equals:[asObjects count]];
    for (var object of CDEach(asObjects))
        [self assertFalse:[object isFault]];

    /* And with the overlay running (a pending change in the fetching
       context): store-sourced rows are still realized. */
    var ctx4 = [[CPManagedObjectContext alloc] init];
    [ctx4 setPersistentStoreCoordinator:psc];
    [self insertEmployeeNamed:@"charlie" salary:10 inContext:ctx4];

    var merged = [[CPFetchRequest alloc] init];
    [merged setEntity:[CPEntityDescription entityForName:@"Employee"
                                  inManagedObjectContext:ctx4]];
    [merged setReturnsObjectsAsFaults:NO];

    var mergedResult = [ctx4 executeFetchRequest:merged error:@ref(error)];
    [self assert:3 equals:[mergedResult count]];
    for (var object of CDEach(mergedResult))
        [self assertFalse:[object isFault]];
}

/* ------------------------------------------------------------------ */
/* ------------------------------------------------------------------ */

function aggregateExpression(aFunction, keyPath)
{
    aFunction = [aFunction stringByAppendingString:@":"];
    return [CPExpression expressionForFunction:aFunction
                                     arguments:[CPArray arrayWithObject:
        [CPExpression expressionForKeyPath:keyPath]]];
}

function expressionColumn(name, expression, resultType)
{
    var column = [[CPExpressionDescription alloc] init];
    [column setName:name];
    [column setExpression:expression];
    [column setExpressionResultType:resultType];
    return column;
}

/* Saves alpha(22)/bravo(25)/charlie(10) and returns a clean context. */
- savedEmployeesContext
{
    [self setCtx:[self contextWithStoreType:CPInMemoryStoreType]];
    [self insertEmployeeNamed:@"alpha" salary:22 inContext:[self ctx]];
    [self insertEmployeeNamed:@"bravo" salary:25 inContext:[self ctx]];
    [self insertEmployeeNamed:@"charlie" salary:10 inContext:[self ctx]];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];
    return [self ctx];
}

/* An aggregate column with no propertiesToGroupBy collapses everything
   into a single row, keyed by the expression description's name. */
- (void)testAggregateExpressionWithoutGroupBy
{
    var ctx = [self savedEmployeesContext];

    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[CPEntityDescription entityForName:@"Employee"
                                 inManagedObjectContext:ctx]];
    [fetch setResultType:CPDictionaryResultType];
    [fetch setPropertiesToFetch:[CPArray arrayWithObject:
        expressionColumn(@"total", aggregateExpression(@"sum", @"salary"),
                         CPInteger64AttributeType)]];

    var error = nil;
    var rows = [ctx executeFetchRequest:fetch error:@ref(error)];

    [self assertNotNull:rows];
    [self assert:1 equals:[rows count]];
    [self assert:57 equals:[[[rows lastObject] objectForKey:@"total"] intValue]];
}

/* propertiesToGroupBy groups the rows, aggregates compute per group,
   and havingPredicate "will be run after" against the grouped rows. */
- (void)testGroupByWithHavingPredicate
{
    [self setCtx:[self contextWithStoreType:CPInMemoryStoreType]];
    [self insertEmployeeNamed:@"amy" salary:10 inContext:[self ctx]];
    [self insertEmployeeNamed:@"ben" salary:10 inContext:[self ctx]];
    [self insertEmployeeNamed:@"cal" salary:20 inContext:[self ctx]];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[CPEntityDescription entityForName:@"Employee"
                                 inManagedObjectContext:[self ctx]]];
    [fetch setResultType:CPDictionaryResultType];
    [fetch setPropertiesToFetch:[CPArray arrayWithObjects:
        @"salary",
        expressionColumn(@"headcount", aggregateExpression(@"count", @"name"),
                         CPInteger64AttributeType),
        nil]];
    [fetch setPropertiesToGroupBy:[CPArray arrayWithObject:@"salary"]];

    var rows = [[self ctx] executeFetchRequest:fetch error:@ref(error)];
    [self assertNotNull:rows];
    [self assert:2 equals:[rows count]];

    /* havingPredicate over an attribute-grouped request is a port
       capability Apple does not deliver: on macOS (observed
       2026-08-22) BOTH spellings raise CPInvalidArgumentException at
       execute - the alias form ("keypath headcount not found in
       entity Employee") and the SQL-style aggregate-expression form
       ("Unsupported function expression count:(name)").  The port
       supports both; Apple's rejection of the expression form is
       encoded below as observed behavior. */
    var countHaving = [CPComparisonPredicate
        predicateWithLeftExpression:aggregateExpression(@"count", @"name")
                    rightExpression:[CPExpression expressionForConstantValue:
                                        [CPNumber numberWithInt:1]]
                           modifier:CPDirectPredicateModifier
                               type:CPGreaterThanPredicateOperatorType
                            options:0];

    [fetch setHavingPredicate:countHaving];

    rows = [[self ctx] executeFetchRequest:fetch error:@ref(error)];
    [self assertNotNull:rows];
    [self assert:1 equals:[rows count]];
    [self assert:10 equals:[[[rows lastObject] objectForKey:@"salary"] intValue]];
    [self assert:2 equals:[[[rows lastObject] objectForKey:@"headcount"] intValue]];

    /* The alias form works too. */
    [fetch setHavingPredicate:
        [CPPredicate predicateWithFormat:@"headcount > 1"]];

    rows = [[self ctx] executeFetchRequest:fetch error:@ref(error)];
    [self assert:1 equals:[rows count]];
    [self assert:10 equals:[[[rows lastObject] objectForKey:@"salary"] intValue]];
}

/* Sorting a grouped request by the aggregate's own name.  The name
   belongs to the row, not to any object, so the ordering can only be
   taken once the rows exist - the context used to sort the objects
   first and raise CPUnknownKeyException on "headcount". */
- (void)testGroupBySortedByAggregateName
{
    [self setCtx:[self contextWithStoreType:CPInMemoryStoreType]];
    [self insertEmployeeNamed:@"amy" salary:10 inContext:[self ctx]];
    [self insertEmployeeNamed:@"ben" salary:10 inContext:[self ctx]];
    [self insertEmployeeNamed:@"cal" salary:20 inContext:[self ctx]];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[CPEntityDescription entityForName:@"Employee"
                                 inManagedObjectContext:[self ctx]]];
    [fetch setResultType:CPDictionaryResultType];
    [fetch setPropertiesToFetch:[CPArray arrayWithObjects:
        @"salary",
        expressionColumn(@"headcount", aggregateExpression(@"count", @"name"),
                         CPInteger64AttributeType),
        nil]];
    [fetch setPropertiesToGroupBy:[CPArray arrayWithObject:@"salary"]];
    [fetch setSortDescriptors:[CPArray arrayWithObject:
        [CPSortDescriptor sortDescriptorWithKey:@"headcount" ascending:NO]]];

    var rows = [[self ctx] executeFetchRequest:fetch error:@ref(error)];

    [self assertNotNull:rows];
    [self assert:2 equals:[rows count]];
    [self assert:2 equals:[[[rows objectAtIndex:0] objectForKey:@"headcount"] intValue]];
    [self assert:10 equals:[[[rows objectAtIndex:0] objectForKey:@"salary"] intValue]];
    [self assert:1 equals:[[[rows objectAtIndex:1] objectForKey:@"headcount"] intValue]];

    /* Ascending is the other way round, so the order is the sort's and
       not the order the groups happened to be built in. */
    [fetch setSortDescriptors:[CPArray arrayWithObject:
        [CPSortDescriptor sortDescriptorWithKey:@"headcount" ascending:YES]]];

    rows = [[self ctx] executeFetchRequest:fetch error:@ref(error)];

    [self assertNotNull:rows];
    [self assert:1 equals:[[[rows objectAtIndex:0] objectForKey:@"headcount"] intValue]];
}

/* An aggregate whose key path crosses a relationship counts the rows it
   reaches, not the collections it passes through.  The snapshot a row is
   shaped from answers a to-many with an unfired fault, so the relationship
   an aggregate names is resolved from the object - which is also why two
   employees on the same salary count twice rather than folding into one
   value, as -valueForKeyPath: over a set would. */
- (void)testAggregatesAcrossARelationship
{
    [self setCtx:[self contextWithStoreType:CPInMemoryStoreType]];

    var engineering =
        [CPEntityDescription insertNewObjectForEntityForName:@"Department"
                                      inManagedObjectContext:[self ctx]];
    var sales =
        [CPEntityDescription insertNewObjectForEntityForName:@"Department"
                                      inManagedObjectContext:[self ctx]];
    var empty =
        [CPEntityDescription insertNewObjectForEntityForName:@"Department"
                                      inManagedObjectContext:[self ctx]];

    [engineering setValue:@"Engineering" forKey:@"name"];
    [sales setValue:@"Sales" forKey:@"name"];
    [empty setValue:@"Empty" forKey:@"name"];

    [[self insertEmployeeNamed:@"amy" salary:10 inContext:[self ctx]]
        setValue:engineering forKey:@"department"];
    [[self insertEmployeeNamed:@"ben" salary:10 inContext:[self ctx]]
        setValue:engineering forKey:@"department"];
    [[self insertEmployeeNamed:@"cal" salary:25 inContext:[self ctx]]
        setValue:sales forKey:@"department"];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    var grouped = function(columns)
{
        var request = [[CPFetchRequest alloc] init];

        [request setEntity:[CPEntityDescription entityForName:@"Department"
                                      inManagedObjectContext:[self ctx]]];
        [request setResultType:CPDictionaryResultType];
        [request setPropertiesToFetch:columns];
        [request setPropertiesToGroupBy:[CPArray arrayWithObject:@"name"]];
        [request setSortDescriptors:[CPArray arrayWithObject:
            [CPSortDescriptor sortDescriptorWithKey:@"name" ascending:YES]]];

        return request;
    };

    /* Counting what a to-many reaches. */
    var rows = [[self ctx] executeFetchRequest:grouped([CPArray arrayWithObjects:
        @"name",
        expressionColumn(@"headcount", aggregateExpression(@"count", @"employees"),
                         CPInteger64AttributeType),
        nil]) error:@ref(error)];

    [self assertNotNull:rows];
    [self assert:3 equals:[rows count]];

    /* Empty, Engineering, Sales. */
    [self assert:@"Empty" equals:[[rows objectAtIndex:0] objectForKey:@"name"]];
    [self assert:0 equals:([[[rows objectAtIndex:0] objectForKey:@"headcount"] intValue]) || 0];
    [self assert:@"Engineering" equals:[[rows objectAtIndex:1] objectForKey:@"name"]];
    [self assert:2 equals:[[[rows objectAtIndex:1] objectForKey:@"headcount"] intValue]];
    [self assert:@"Sales" equals:[[rows objectAtIndex:2] objectForKey:@"name"]];
    [self assert:1 equals:[[[rows objectAtIndex:2] objectForKey:@"headcount"] intValue]];

    /* Summing an attribute beyond it.  Both engineers earn ten, and the
       two are added rather than folded into one value, which is what
       -valueForKeyPath: over a set would have done. */
    rows = [[self ctx] executeFetchRequest:grouped([CPArray arrayWithObjects:
        @"name",
        expressionColumn(@"payroll", aggregateExpression(@"sum", @"employees.salary"),
                         CPInteger64AttributeType),
        nil]) error:@ref(error)];

    [self assertNotNull:rows];
    [self assert:20 equals:[[[rows objectAtIndex:1] objectForKey:@"payroll"] intValue]];
    [self assert:25 equals:[[[rows objectAtIndex:2] objectForKey:@"payroll"] intValue]];

    /* Both at once.  Apple's SQLite store joins the relationship once per
       aggregate - two LEFT OUTER JOINs of ZEMPLOYEE onto ZDEPARTMENT -
       so its rows multiply and Engineering comes back as four employees
       earning forty (observed on macOS 2026-09-24).  The port shapes the
       rows from the objects and counts each employee once; the SQL
       backends in Backends/ share one join between the aggregates and
       agree with the port. */
    rows = [[self ctx] executeFetchRequest:grouped([CPArray arrayWithObjects:
        @"name",
        expressionColumn(@"headcount", aggregateExpression(@"count", @"employees"),
                         CPInteger64AttributeType),
        expressionColumn(@"payroll", aggregateExpression(@"sum", @"employees.salary"),
                         CPInteger64AttributeType),
        nil]) error:@ref(error)];

    [self assertNotNull:rows];

    [self assert:2 equals:[[[rows objectAtIndex:1] objectForKey:@"headcount"] intValue]];
    [self assert:20 equals:[[[rows objectAtIndex:1] objectForKey:@"payroll"] intValue]];

    [self assert:1 equals:[[[rows objectAtIndex:2] objectForKey:@"headcount"] intValue]];
    [self assert:25 equals:[[[rows objectAtIndex:2] objectForKey:@"payroll"] intValue]];
}

/* A to-one relationship in propertiesToFetch puts the related object's
   ID in the row. */
- (void)testToOneRelationshipColumnYieldsObjectID
{
    [self setCtx:[self contextWithStoreType:CPInMemoryStoreType]];

    var engineering =
        [CPEntityDescription insertNewObjectForEntityForName:@"Department"
                                      inManagedObjectContext:[self ctx]];
    [engineering setValue:@"Engineering" forKey:@"name"];

    var alpha = [self insertEmployeeNamed:@"alpha" salary:22
                                             inContext:[self ctx]];
    [alpha setValue:engineering forKey:@"department"];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[CPEntityDescription entityForName:@"Employee"
                                 inManagedObjectContext:[self ctx]]];
    [fetch setResultType:CPDictionaryResultType];
    [fetch setPropertiesToFetch:
        [CPArray arrayWithObjects:@"name", @"department", nil]];

    var rows = [[self ctx] executeFetchRequest:fetch error:@ref(error)];
    [self assertNotNull:rows];
    [self assert:1 equals:[rows count]];
    [self assert:@"alpha" equals:[[rows lastObject] objectForKey:@"name"]];
    [self assert:[engineering objectID] equals:[[rows lastObject] objectForKey:@"department"]];
}

/* A to-many relationship is not a valid dictionary column.  Apple's
   validation ("Invalid to-many relationship in setPropertiesToFetch:")
   fires for property DESCRIPTIONS; a plain string naming a to-many
   slipped past the setter and crashed with EXC_BAD_ACCESS inside
   CoreData (observed on macOS 2026-08-22), so the string form is
   exercised on the port only - the port raises for both forms. */
- (void)testToManyRelationshipInPropertiesToFetchThrows
{
    var ctx = [self savedEmployeesContext];
    var department =
        [CPEntityDescription entityForName:@"Department"
                    inManagedObjectContext:ctx];
    var employees =
        [[department relationshipsByName] objectForKey:@"employees"];
    var error = nil;

    [self assertNotNull:employees];
    [self assertThrows:function() { 
        var fetch = [[CPFetchRequest alloc] init];
        [fetch setEntity:department];
        [fetch setResultType:CPDictionaryResultType];
        [fetch setPropertiesToFetch:[CPArray arrayWithObject:employees]];
        [ctx executeFetchRequest:fetch error:@ref(error)];
    ; }];

    [self assertThrows:function() { 
        var fetch = [[CPFetchRequest alloc] init];
        [fetch setEntity:department];
        [fetch setResultType:CPDictionaryResultType];
        [fetch setPropertiesToFetch:[CPArray arrayWithObject:@"employees"]];
        [ctx executeFetchRequest:fetch error:@ref(error)];
    ; }];
}

@end
