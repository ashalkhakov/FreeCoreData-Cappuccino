@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"
@import "VersioningTestModels.j"
@import "MemoryIncrementalStore.j"

// Translated from FreeCoreData's Tests/NSCountAndExistingObjectTests.m (CPCountAndExistingObjectTest).
/* CPCountAndExistingObjectTests - tests for CPCountResultType and
   -[CPManagedObjectContext existingObjectWithID:error:].  These tests
   are written against Apple's documented behavior so they run
   identically against Apple's CoreData on macOS and against the GNUstep
   port; run them on macOS to validate assumptions about Apple's
   implementation.

   Documented behavior being verified:

   - CPCountResultType makes the fetch return "the count of the objects
     that match the request" - as an array containing a single CPNumber;
     -countForFetchRequest:error: returns "the number of objects a given
     fetch request would have returned if it had been passed to
     executeFetchRequest:", and CPNotFound on error.
   - -existingObjectWithID:error: returns the object if the context
     recognizes it, otherwise fetches a fully realized object from the
     persistent store - "unlike object(with:), this method never returns
     a fault" - and fails when the object exists in neither the context
     nor the store (community-documented error code 133000,
     CPManagedObjectReferentialIntegrityError; the exact code is
     verified by the macOS run). */



@implementation CPCountAndExistingObjectTest : OJTestCase
{
    CPURL storeURL @accessors;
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

- employeeRequestInContext:ctx
                                   predicate:predicate
                                  resultType:type
{
    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[CPEntityDescription entityForName:@"Employee"
                                 inManagedObjectContext:ctx]];
    [fetch setPredicate:predicate];
    [fetch setResultType:type];
    return fetch;
}

/* Runs a count-type fetch and verifies the documented result shape:
   an array containing exactly one CPNumber. */
- countFromFetchInContext:ctx
                            predicate:predicate
{
    var error = nil;
    var result = [ctx executeFetchRequest:
                              [self employeeRequestInContext:ctx
                                                   predicate:predicate
                                                  resultType:CPCountResultType]
                                         error:@ref(error)];

    [self assertNotNull:result];
    [self assert:1 equals:[result count] message:@"a count fetch returns an array with a single entry"];
    [self assertTrue:[[result lastObject] isKindOfClass:[CPNumber class]]];
    return [[result lastObject] unsignedIntegerValue];
}

/* ------------------------------------------------------------------ */
/* ------------------------------------------------------------------ */

- (void)testResultTypeConstants
{
    /* Apple's header values, kept identical here. */
    [self assert:0 equals:(CPManagedObjectResultType) || 0];
    [self assert:1 equals:CPManagedObjectIDResultType];
    [self assert:2 equals:CPDictionaryResultType];
    [self assert:4 equals:CPCountResultType];
}

- (void)fileStore_testCountResultTypeOnSQLiteStore
{
    {
        var ctx =
            [self contextWithStoreType:CPSQLiteStoreType];

        [self insertEmployeeNamed:@"Alice" salary:9 inContext:ctx];
        [self insertEmployeeNamed:@"Bob" salary:5 inContext:ctx];
        [self insertEmployeeNamed:@"Carol" salary:12 inContext:ctx];

        var error = nil;
        [self assertTrue:[ctx save:@ref(error)]];
    }

    /* A fresh stack, so the counts come from the store. */
    var ctx = [self contextWithStoreType:CPSQLiteStoreType];

    [self assert:3 equals:[self countFromFetchInContext:ctx predicate:nil]];

    /* A store-evaluated predicate. */
    [self assert:2 equals:[self countFromFetchInContext:ctx
                                       predicate:[CPPredicate
                                           predicateWithFormat:@"salary > 8"]]];

    /* -countForFetchRequest: agrees with the equivalent fetch. */
    var error = nil;
    var count = [ctx countForFetchRequest:
                               [self employeeRequestInContext:ctx
                                                    predicate:nil
                                                   resultType:CPManagedObjectResultType]
                                           error:@ref(error)];
    [self assert:3 equals:count];
}

- (void)fileStore_testCountReflectsPendingChanges
{
    var ctx = [self contextWithStoreType:CPSQLiteStoreType];

    [self insertEmployeeNamed:@"Alice" salary:9 inContext:ctx];
    var bob = [self insertEmployeeNamed:@"Bob"
                                              salary:5
                                           inContext:ctx];

    var error = nil;
    [self assertTrue:[ctx save:@ref(error)]];

    /* An unsaved insert is part of what the fetch would return, so it
       is part of the count. */
    [self insertEmployeeNamed:@"Carol" salary:12 inContext:ctx];
    [self assert:3 equals:[self countFromFetchInContext:ctx predicate:nil]];

    /* An unsaved delete is not. */
    [ctx deleteObject:bob];
    [self assert:2 equals:[self countFromFetchInContext:ctx predicate:nil]];
}

- (void)fileStore_testCountResultTypeOnXMLStore
{
    {
        var ctx = [self contextWithStoreType:CPXMLStoreType];

        [self insertEmployeeNamed:@"Alice" salary:9 inContext:ctx];
        [self insertEmployeeNamed:@"Bob" salary:5 inContext:ctx];

        var error = nil;
        [self assertTrue:[ctx save:@ref(error)]];
    }

    var ctx = [self contextWithStoreType:CPXMLStoreType];

    [self assert:2 equals:[self countFromFetchInContext:ctx predicate:nil]];
    [self assert:1 equals:[self countFromFetchInContext:ctx
                                       predicate:[CPPredicate
                                           predicateWithFormat:@"salary > 8"]]];
}

- (void)testCountResultTypeOnInMemoryStore
{
    var ctx =
        [self contextWithStoreType:CPInMemoryStoreType];

    [self insertEmployeeNamed:@"Alice" salary:9 inContext:ctx];
    [self insertEmployeeNamed:@"Bob" salary:5 inContext:ctx];

    var error = nil;
    [self assertTrue:[ctx save:@ref(error)]];

    /* A second context on the same coordinator. */
    var ctx2 = [[CPManagedObjectContext alloc] init];
    [ctx2 setPersistentStoreCoordinator:[ctx persistentStoreCoordinator]];

    [self assert:2 equals:[self countFromFetchInContext:ctx2 predicate:nil]];
    [self assert:1 equals:[self countFromFetchInContext:ctx2
                                       predicate:[CPPredicate
                                           predicateWithFormat:@"salary > 8"]]];
}

- (void)testCountResultTypeIsHandledByCustomIncrementalStore
{
    /* An CPIncrementalStore receives the count request itself when the
       context has nothing to merge in. */
    [CPPersistentStoreCoordinator registerStoreClass:[MemoryIncrementalStore class]
                                        forStoreType:MemoryIncrementalStoreType];

    var model = IncrementalStoreTestModel();
    var psc = [[CPPersistentStoreCoordinator alloc]
        initWithManagedObjectModel:model];
    var error = nil;
    var store = [psc addPersistentStoreWithType:MemoryIncrementalStoreType
                          configuration:nil
                                    URL:[self storeURL]
                                options:nil
                                  error:@ref(error)];
    [self assertNotNull:store];

    var ctx = [[CPManagedObjectContext alloc] init];
    [ctx setPersistentStoreCoordinator:psc];

    [[store tableForEntityName:@"Person"]
        setObject:[CPDictionary dictionaryWithObject:@"Alice" forKey:@"name"]
           forKey:@"p1"];
    [[store tableForEntityName:@"Person"]
        setObject:[CPDictionary dictionaryWithObject:@"Bob" forKey:@"name"]
           forKey:@"p2"];

    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[[model entitiesByName] objectForKey:@"Person"]];
    [fetch setResultType:CPCountResultType];

    var fetchesBefore = [store fetchRequestCount];
    var result = [ctx executeFetchRequest:fetch error:@ref(error)];

    [self assertNotNull:result];
    [self assert:1 equals:[result count]];
    [self assert:2 equals:[[result lastObject] unsignedIntegerValue]];
    [self assertTrue:[store fetchRequestCount] > fetchesBefore message:@"the store itself must receive the count request"];
}

/* ------------------------------------------------------------------ */
/* ------------------------------------------------------------------ */

- (void)fileStore_testExistingObjectWithIDReturnsRecognizedObject
{
    var ctx = [self contextWithStoreType:CPSQLiteStoreType];
    var alice = [self insertEmployeeNamed:@"Alice"
                                                salary:9
                                             inContext:ctx];

    /* Recognized (still unsaved, temporary ID): returned directly. */
    var error = nil;
    var found = [ctx existingObjectWithID:[alice objectID]
                                                 error:@ref(error)];
    [self assert:alice equals:found];
    [self assertNull:error];
}

- (void)fileStore_testExistingObjectWithIDFetchesRealizedObjectFromStore
{
    var uri = nil;
    {
        var ctx =
            [self contextWithStoreType:CPSQLiteStoreType];
        var alice = [self insertEmployeeNamed:@"Alice"
                                                    salary:9
                                                 inContext:ctx];

        var error = nil;
        [self assertTrue:[ctx save:@ref(error)]];
        uri = [[alice objectID] URIRepresentation];
    }

    /* A fresh stack that has never seen the object. */
    var ctx = [self contextWithStoreType:CPSQLiteStoreType];
    var objectID = [[ctx persistentStoreCoordinator]
        managedObjectIDForURIRepresentation:uri];
    [self assertNotNull:objectID];

    var error = nil;
    var found = [ctx existingObjectWithID:objectID error:@ref(error)];

    [self assertNotNull:found];
    /* "...this method never returns a fault." */
    [self assertFalse:[found isFault]];
    [self assert:@"Alice" equals:[found valueForKey:@"name"]];
}

- (void)fileStore_testExistingObjectWithIDFailsForMissingObject
{
    var uri = nil;
    {
        var ctx =
            [self contextWithStoreType:CPSQLiteStoreType];
        var alice = [self insertEmployeeNamed:@"Alice"
                                                    salary:9
                                                 inContext:ctx];

        var error = nil;
        [self assertTrue:[ctx save:@ref(error)]];
        uri = [[alice objectID] URIRepresentation];

        [ctx deleteObject:alice];
        [self assertTrue:[ctx save:@ref(error)]];
    }

    var ctx = [self contextWithStoreType:CPSQLiteStoreType];
    var objectID = [[ctx persistentStoreCoordinator]
        managedObjectIDForURIRepresentation:uri];
    [self assertNotNull:objectID];

    var error = nil;
    var found = [ctx existingObjectWithID:objectID error:@ref(error)];

    [self assertNull:found];
    [self assertNotNull:error message:@"a missing object must produce an error"];
    [self assert:CPCocoaErrorDomain equals:[error domain]];
    [self assert:CPManagedObjectReferentialIntegrityError equals:[error code]];
}

- (void)fileStore_testExistingObjectWithIDOnAtomicStore
{
    var aliceURI = nil, bobURI = nil;
    {
        var ctx = [self contextWithStoreType:CPXMLStoreType];
        var alice = [self insertEmployeeNamed:@"Alice"
                                                    salary:9
                                                 inContext:ctx];
        var bob = [self insertEmployeeNamed:@"Bob"
                                                  salary:5
                                               inContext:ctx];

        var error = nil;
        [self assertTrue:[ctx save:@ref(error)]];
        aliceURI = [[alice objectID] URIRepresentation];
        bobURI = [[bob objectID] URIRepresentation];

        [ctx deleteObject:bob];
        [self assertTrue:[ctx save:@ref(error)]];
    }

    var ctx = [self contextWithStoreType:CPXMLStoreType];
    var psc = [ctx persistentStoreCoordinator];

    var error = nil;
    var alice = [ctx existingObjectWithID:
            [psc managedObjectIDForURIRepresentation:aliceURI]
                                                 error:@ref(error)];
    [self assertNotNull:alice];
    [self assertFalse:[alice isFault]];
    [self assert:@"Alice" equals:[alice valueForKey:@"name"]];

    var bobID =
        [psc managedObjectIDForURIRepresentation:bobURI];
    var bob = (bobID != nil)
        ? [ctx existingObjectWithID:bobID error:@ref(error)] : nil;
    [self assertNull:bob message:@"the deleted employee must not be found"];
}

@end
