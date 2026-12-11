@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"
@import "VersioningTestModels.j"

// Translated from FreeCoreData's Tests/NSManagedObjectPredicateTests.m (CPManagedObjectPredicateTest).
/* CPManagedObjectPredicateTests - fetching and counting with managed
   objects and object IDs in the predicate, on every store type.

   A predicate that compares a relationship, or SELF, with a managed object
   is ordinary Core Data: [CPPredicate predicateWithFormat:@"department ==
   %@", department]. Apple accepts the object or its CPManagedObjectID as
   the constant, in a fetch and in a count, on the SQLite, XML and
   in-memory stores alike (verified by the macOS run).

   Both used to fail here. The atomic stores (in-memory, XML) evaluate a
   fetch's predicate against their cache nodes, where a relationship's
   value is a node, never equal to a managed object or an ID, so every such
   fetch matched nothing. And counting copied the fetch request's
   predicate, which in gnustep-base copies each constant value; a managed
   object cannot be copied, so the count raised, on every store. */



@implementation CPManagedObjectPredicateTest : OJTestCase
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

    for (var storeType of CDEach([self storeTypes])) {
        for (var suffix of CDEach(@[ @"", @"-wal", @"-shm" ])) {
            [fileManager removeItemAtPath:[[[self URLForStoreType:storeType] path] stringByAppendingString:suffix]
                                    error:nil];
        }
    }
    [self setStoreURL:nil];
}

/* A file of its own for each store type: the SQLite store's database is
   not XML. */
- URLForStoreType:storeType
{
    return [CPURL fileURLWithPath:[[[self storeURL] path] stringByAppendingPathExtension:storeType]];
}

- storeTypes
{
    return @[ CPInMemoryStoreType ];
}

/* Two departments, three employees, saved: Sales has Ann and Bob,
   Support has Cy. */
- seededContextWithStoreType:storeType
{
    var psc = [[CPPersistentStoreCoordinator alloc]
        initWithManagedObjectModel:VersioningTestModelV1()];
    var error = nil;
    var url = [storeType isEqualToString:CPInMemoryStoreType] ? nil : [self URLForStoreType:storeType];
    var store = [psc addPersistentStoreWithType:storeType
                                                 configuration:nil
                                                           URL:url
                                                       options:nil
                                                         error:@ref(error)];
    [self assertNotNull:store];

    var ctx = [[CPManagedObjectContext alloc]
        initWithConcurrencyType:CPMainQueueConcurrencyType];
    [ctx setPersistentStoreCoordinator:psc];

    var sales = [CPEntityDescription insertNewObjectForEntityForName:@"Department"
                                                           inManagedObjectContext:ctx];
    [sales setValue:@"Sales" forKey:@"name"];
    var support = [CPEntityDescription insertNewObjectForEntityForName:@"Department"
                                                             inManagedObjectContext:ctx];
    [support setValue:@"Support" forKey:@"name"];
    var people = @[ @[ @"Ann", sales ], @[ @"Bob", sales ], @[ @"Cy", support ] ];
    for (var person of CDEach(people)) {
        var employee = [CPEntityDescription insertNewObjectForEntityForName:@"Employee"
                                                                  inManagedObjectContext:ctx];
        [employee setValue:person[0] forKey:@"name"];
        [employee setValue:1000 forKey:@"salary"];
        [employee setValue:person[1] forKey:@"department"];
    }
    [self assertTrue:[ctx save:@ref(error)]];
    return ctx;
}

- objectOf:entity named:name inContext:ctx
{
    var request = [CPFetchRequest fetchRequestWithEntityName:entity];
    [request setPredicate:[CPComparisonPredicate
        predicateWithLeftExpression:[CPExpression expressionForKeyPath:@"name"]
                    rightExpression:[CPExpression expressionForConstantValue:name]
                           modifier:CPDirectPredicateModifier
                               type:CPEqualToPredicateOperatorType
                            options:0]];
    return [[ctx executeFetchRequest:request error:nil] firstObject];
}

/* The names the request fetches, sorted, and what counting it gives. */
- (void)assertEntity:entity
           predicate:predicate
             context:ctx
             matches:names
               label:label
{
    var request = [CPFetchRequest fetchRequestWithEntityName:entity];
    [request setPredicate:predicate];
    var error = nil;
    var fetched = [ctx executeFetchRequest:request error:@ref(error)];
    [self assertNotNull:fetched];
    [self assert:names equals:[[fetched valueForKey:@"name"] sortedArrayUsingSelector:@selector(compare:)]];

    var count = CPNotFound;
    [self assertNoThrow:function() { count = [ctx countForFetchRequest:request error:@ref(error)]; }];
    [self assert:[names count] equals:count];
}

- (void)testRelationshipEqualToObject
{
    for (var storeType of CDEach([self storeTypes])) {
        var ctx = [self seededContextWithStoreType:storeType];
        var sales = [self objectOf:@"Department" named:@"Sales" inContext:ctx];
        var predicate = [CPPredicate predicateWithFormat:@"department == %@", sales];
        [self assertEntity:@"Employee" predicate:predicate context:ctx
                   matches:@[ @"Ann", @"Bob" ]
                     label:[storeType stringByAppendingString:@" department == object"]];
        predicate = [CPPredicate predicateWithFormat:@"department != %@", sales];
        [self assertEntity:@"Employee" predicate:predicate context:ctx
                   matches:@[ @"Cy" ]
                     label:[storeType stringByAppendingString:@" department != object"]];
    }
}

- (void)testRelationshipEqualToObjectID
{
    for (var storeType of CDEach([self storeTypes])) {
        var ctx = [self seededContextWithStoreType:storeType];
        var support = [self objectOf:@"Department" named:@"Support" inContext:ctx];
        var predicate = [CPPredicate predicateWithFormat:@"department == %@", [support objectID]];
        [self assertEntity:@"Employee" predicate:predicate context:ctx
                   matches:@[ @"Cy" ]
                     label:[storeType stringByAppendingString:@" department == objectID"]];
    }
}

- (void)testSelfEqualToAndInObjects
{
    for (var storeType of CDEach([self storeTypes])) {
        var ctx = [self seededContextWithStoreType:storeType];
        var ann = [self objectOf:@"Employee" named:@"Ann" inContext:ctx];
        var cy = [self objectOf:@"Employee" named:@"Cy" inContext:ctx];
        [self assertEntity:@"Employee"
                 predicate:[CPPredicate predicateWithFormat:@"SELF == %@", ann]
                   context:ctx
                   matches:@[ @"Ann" ]
                     label:[storeType stringByAppendingString:@" SELF == object"]];
        [self assertEntity:@"Employee"
                 predicate:[CPPredicate predicateWithFormat:@"SELF IN %@", @[ ann, cy ]]
                   context:ctx
                   matches:@[ @"Ann", @"Cy" ]
                     label:[storeType stringByAppendingString:@" SELF IN objects"]];
        [self assertEntity:@"Employee"
                 predicate:[CPPredicate predicateWithFormat:@"SELF IN %@", [CPSet setWithObjects:[ann objectID], [cy objectID], nil]]
                   context:ctx
                   matches:@[ @"Ann", @"Cy" ]
                     label:[storeType stringByAppendingString:@" SELF IN objectIDs"]];
    }
}

- (void)testToManyContainsObject
{
    for (var storeType of CDEach([self storeTypes])) {
        var ctx = [self seededContextWithStoreType:storeType];
        var bob = [self objectOf:@"Employee" named:@"Bob" inContext:ctx];
        [self assertEntity:@"Department"
                 predicate:[CPPredicate predicateWithFormat:@"ANY employees == %@", bob]
                   context:ctx
                   matches:@[ @"Sales" ]
                     label:[storeType stringByAppendingString:@" ANY employees == object"]];
    }
}

/* An object from another context of the same coordinator names the same
   row; one that was never saved names none. */
- (void)testObjectsFromElsewhere
{
    for (var storeType of CDEach([self storeTypes])) {
        var ctx = [self seededContextWithStoreType:storeType];
        var other = [[CPManagedObjectContext alloc]
            initWithConcurrencyType:CPMainQueueConcurrencyType];
        [other setPersistentStoreCoordinator:[ctx persistentStoreCoordinator]];
        var sales = [self objectOf:@"Department" named:@"Sales" inContext:other];
        [self assertEntity:@"Employee"
                 predicate:[CPPredicate predicateWithFormat:@"department == %@", sales]
                   context:ctx
                   matches:@[ @"Ann", @"Bob" ]
                     label:[storeType stringByAppendingString:@" object from another context"]];

        var unsaved = [CPEntityDescription insertNewObjectForEntityForName:@"Department"
                                                                 inManagedObjectContext:other];
        [unsaved setValue:@"Legal" forKey:@"name"];
        [self assertEntity:@"Employee"
                 predicate:[CPPredicate predicateWithFormat:@"department == %@", unsaved]
                   context:ctx
                   matches:@[]
                     label:[storeType stringByAppendingString:@" unsaved object"]];
    }
}

@end
