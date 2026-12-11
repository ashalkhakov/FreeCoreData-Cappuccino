@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"
@import "VersioningTestModels.j"

// Translated from FreeCoreData's Tests/NSFetchRequestTests.m (CPFetchRequestTest).
/* CPFetchRequestTests - basic CPFetchRequest tests. */



@implementation CPFetchRequestTest : OJTestCase

- (void)testDefaults
{
    /* Apple's documented defaults. */
    var req = [[CPFetchRequest alloc] init];
    [self assertNull:[req entity]];
    [self assertNull:[req predicate]];
    [self assert:0 equals:[req fetchLimit]];
    [self assert:CPManagedObjectResultType equals:[req resultType]];
    [self assertTrue:[req includesSubentities]];
    [self assertTrue:[req includesPendingChanges]];
    [self assertTrue:[req includesPropertyValues]];
    [self assertTrue:[req returnsObjectsAsFaults]];
    [self assertFalse:[req returnsDistinctResults]];
    [self assertFalse:[req shouldRefreshRefetchedObjects]];
    [self assertNull:[req propertiesToGroupBy]];
    [self assertNull:[req havingPredicate]];
}

- (void)testSettersGetters
{
    var req = [[CPFetchRequest alloc] init];
    [req setFetchLimit:42];
    [self assert:42 equals:[req fetchLimit]];
    [req setFetchOffset:10];
    [self assert:10 equals:[req fetchOffset]];
}

- (void)testCopy
{
    var req = [[CPFetchRequest alloc] init];
    [req setFetchLimit:7];
    var copy = [req copy];
    [self assertNotNull:copy];
    [self assert:7 equals:[copy fetchLimit]];
}

- (void)testCopySharesThePredicate
{
    /* Apple's copy keeps the same predicate object, so a predicate whose
       constants cannot be copied (a managed object) survives the copy
       that -countForFetchRequest:error: makes. */
    var constant = [[CPObject alloc] init];
    var req = [CPFetchRequest fetchRequestWithEntityName:@"Employee"];
    [req setPredicate:[CPComparisonPredicate
        predicateWithLeftExpression:[CPExpression expressionForKeyPath:@"department"]
                    rightExpression:[CPExpression expressionForConstantValue:constant]
                           modifier:CPDirectPredicateModifier
                               type:CPEqualToPredicateOperatorType
                            options:0]];
    var copy = nil;
    [self assertNoThrow:function() { copy = [req copy]; }];
    [self assertTrue:[copy predicate] == [req predicate]];
}

- (void)testFetchRequestWithEntityNameStoresOnlyTheName
{
    var req = [CPFetchRequest fetchRequestWithEntityName:
                                              @"Employee"];

    [self assert:@"Employee" equals:[req entityName]];

    /* Verified against Apple's CoreData: -entity on a name-based request
       raises CPObjectInaccessibleException ("...was created with a
       string name (Employee), and cannot respond to -entity until used
       by an CPManagedObjectContext") until the request is executed. */
    var raised = NO;
    try {
        [req entity];
    }
    catch (e) {
        raised = YES;
        [self assert:CPObjectInaccessibleException equals:[e name]];
    }
    [self assertTrue:raised message:@"-entity must raise before the request has been used"];

    var copy = [req copy];
    [self assert:@"Employee" equals:[copy entityName]];
}

/* Waits for the coordinator and the context: see docs/DESIGN.md. */
- (void)testEntityNameIsResolvedWhenExecuted
{
    var psc = [[CPPersistentStoreCoordinator alloc]
        initWithManagedObjectModel:VersioningTestModelV1()];
    var error = nil;
    var store =
        [psc addPersistentStoreWithType:CPInMemoryStoreType
                          configuration:nil
                                    URL:nil
                                options:nil
                                  error:@ref(error)];
    [self assertNotNull:store];

    var ctx = [[CPManagedObjectContext alloc] init];
    [ctx setPersistentStoreCoordinator:psc];

    var employee =
        [CPEntityDescription insertNewObjectForEntityForName:@"Employee"
                                      inManagedObjectContext:ctx];
    [employee setValue:@"Alice" forKey:@"name"];
    [self assertTrue:[ctx save:@ref(error)]];

    var req = [CPFetchRequest fetchRequestWithEntityName:
                                              @"Employee"];
    var result = [ctx executeFetchRequest:req error:@ref(error)];
    [self assert:1 equals:[result count]];
    [self assert:@"Alice" equals:[[result lastObject] valueForKey:@"name"]];

    /* Once the request has been used by a context, -entity responds
       with the resolved entity ("...until used by an
       CPManagedObjectContext"). */
    [self assert:@"Employee" equals:[[req entity] name]];

    /* An entity name that is not in the model raises. */
    var bogus = [CPFetchRequest fetchRequestWithEntityName:
                                                @"NoSuchEntity"];
    var raised = NO;
    try {
        [ctx executeFetchRequest:bogus error:@ref(error)];
    }
    catch (e) {
        raised = YES;
    }
    [self assertTrue:raised message:@"executing with an unknown entity name must raise"];
}

function EntityTestAttribute(name, type)
{
    var attribute = [[CPAttributeDescription alloc] init];
    [attribute setName:name];
    [attribute setAttributeType:type];
    [attribute setOptional:YES];
    return attribute;
}

/* Employee > Manager > Executive; a Department with a head and staff. */
function EntityTestModel()
{
    var employee = [[CPEntityDescription alloc] init];
    [employee setName:@"Employee"];
    var manager = [[CPEntityDescription alloc] init];
    [manager setName:@"Manager"];
    var executive = [[CPEntityDescription alloc] init];
    [executive setName:@"Executive"];
    var department = [[CPEntityDescription alloc] init];
    [department setName:@"Department"];
    for (var entity of CDEach(@[ employee, manager, executive, department ])) {
        [entity setManagedObjectClassName:@"CPManagedObject"];
    }
    var works = [[CPRelationshipDescription alloc] init];
    [works setName:@"department"];
    [works setDestinationEntity:department];
    [works setMaxCount:1];
    [works setOptional:YES];
    var staff = [[CPRelationshipDescription alloc] init];
    [staff setName:@"staff"];
    [staff setDestinationEntity:employee];
    [staff setMaxCount:0];
    [staff setOptional:YES];
    [works setInverseRelationship:staff];
    [staff setInverseRelationship:works];
    var head = [[CPRelationshipDescription alloc] init];
    [head setName:@"head"];
    [head setDestinationEntity:employee];
    [head setMaxCount:1];
    [head setOptional:YES];
    [employee setProperties:@[ EntityTestAttribute(@"name", CPStringAttributeType), works ]];
    [manager setProperties:@[ EntityTestAttribute(@"budget", CPInteger64AttributeType) ]];
    [executive setProperties:@[ EntityTestAttribute(@"bonus", CPInteger64AttributeType) ]];
    [department setProperties:@[ EntityTestAttribute(@"title", CPStringAttributeType), staff, head ]];
    [manager setSubentities:@[ executive ]];
    [employee setSubentities:@[ manager ]];
    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:@[ employee, manager, executive, department ]];
    return model;
}

/* Waits for the coordinator and the context: see docs/DESIGN.md. */
/* Waits for a store kept in a file. */
- (void)fileStore_testPredicatesTestAnObjectsEntityInEveryStore
{
    /* Apple's stores all answer "entity" in a predicate, of the fetched
       object or one it reaches, so a fetch can pick objects by type; with
       it first, a subentity's property can follow it in an AND. */
    var model = EntityTestModel();
    var entities = [model entitiesByName];
    var managers = @[ [entities objectForKey:@"Manager"], [entities objectForKey:@"Executive"] ];
    var probes = @[
        @[ @"Employee", [CPPredicate predicateWithFormat:@"entity == %@", [entities objectForKey:@"Manager"]], @"m" ],
        @[ @"Employee", [CPPredicate predicateWithFormat:@"entity IN %@", managers], @"m,x" ],
        @[ @"Employee", [CPPredicate predicateWithFormat:@"name == 'e' OR (entity IN %@ AND budget > 15)", managers], @"e,x" ],
        @[ @"Department", [CPPredicate predicateWithFormat:@"head.entity IN %@", managers], @"D" ],
        @[ @"Department", [CPPredicate predicateWithFormat:@"head.entity IN %@ AND head.budget > 5", managers], @"D" ],
        @[ @"Department", [CPPredicate predicateWithFormat:@"SUBQUERY(staff, $s, $s.entity IN %@ AND $s.budget > 15).@count > 0", managers], @"D2" ],
        @[ @"Department", [CPPredicate predicateWithFormat:@"SUBQUERY(staff, $s, $s.entity == %@).@count > 0", [entities objectForKey:@"Executive"]], @"D2" ],
    ];
    for (var type of CDEach(@[ CPInMemoryStoreType, NSXMLStoreType, NSSQLiteStoreType ])) {
        var path = [CPTemporaryDirectory() stringByAppendingPathComponent:[[CPProcessInfo processInfo] globallyUniqueString]];
        var psc = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
        var error = nil;
        [self assertNotNull:[psc addPersistentStoreWithType:type configuration:nil URL:[NSURL fileURLWithPath:path] options:nil error:@ref(error)]];
        var context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPPrivateQueueConcurrencyType];
        [context setPersistentStoreCoordinator:psc];
        [context performBlockAndWait:function()
{
            var d = [CPEntityDescription insertNewObjectForEntityForName:@"Department" inManagedObjectContext:context];
            [d setValue:@"D" forKey:@"title"];
            var d2 = [CPEntityDescription insertNewObjectForEntityForName:@"Department" inManagedObjectContext:context];
            [d2 setValue:@"D2" forKey:@"title"];
            var e = [CPEntityDescription insertNewObjectForEntityForName:@"Employee" inManagedObjectContext:context];
            [e setValue:@"e" forKey:@"name"];
            [e setValue:d forKey:@"department"];
            var m = [CPEntityDescription insertNewObjectForEntityForName:@"Manager" inManagedObjectContext:context];
            [m setValue:@"m" forKey:@"name"];
            [m setValue:10 forKey:@"budget"];
            [m setValue:d forKey:@"department"];
            var x = [CPEntityDescription insertNewObjectForEntityForName:@"Executive" inManagedObjectContext:context];
            [x setValue:@"x" forKey:@"name"];
            [x setValue:20 forKey:@"budget"];
            [x setValue:d2 forKey:@"department"];
            [d setValue:m forKey:@"head"];
            [d2 setValue:e forKey:@"head"];
            var saveError = nil;
            [self assertTrue:[context save:@ref(saveError)]];
            [context reset];
        }];
        /* Then again from the file, but for the in-memory store: a store
           that loads a head before its element must know it as a Manager. */
        var rounds = [type isEqualToString:CPInMemoryStoreType] ? 1 : 2;
        for (var round = 0; round < rounds; round++) {
            if (round == 1) {
                psc = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
                [self assertNotNull:[psc addPersistentStoreWithType:type configuration:nil URL:[NSURL fileURLWithPath:path] options:nil error:@ref(error)]];
                context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPPrivateQueueConcurrencyType];
                [context setPersistentStoreCoordinator:psc];
            }
            [context performBlockAndWait:function()
{
                for (var probe of CDEach(probes)) {
                    var request = [CPFetchRequest fetchRequestWithEntityName:probe[0]];
                    [request setPredicate:probe[1]];
                    var fetchError = nil;
                    var found = [context executeFetchRequest:request error:@ref(fetchError)];
                    var key = [probe[0] isEqualToString:@"Department"] ? @"title" : @"name";
                    var names = [[found valueForKey:key] sortedArrayUsingSelector:@selector(compare:)];
                    var joined = [names componentsJoinedByString:@","];
                    [self assert:probe[2] equals:joined];
                }
            }];
        }
        [[CPFileManager defaultManager] removeItemAtPath:path error:nil];
    }
}

/* A key path to prefetch that names a subentity's relationship: Apple
   prefetches it for the objects of that subentity and passes over the
   others, whose entity has no such relationship; a fetch of a sibling
   with it is answered as without. (Apple prefetches, deleting an object,
   the relationships of every kind of its root entity so.) */
/* Waits for the coordinator and the context: see docs/DESIGN.md. */
- (void)testPrefetchingASubentitysRelationship
{
    var record = [[CPEntityDescription alloc] init];
    var reading = [[CPEntityDescription alloc] init];
    var inspection = [[CPEntityDescription alloc] init];
    var answer = [[CPEntityDescription alloc] init];
    [record setName:@"Record"];
    [reading setName:@"MeterReading"];
    [inspection setName:@"Inspection"];
    [answer setName:@"Answer"];
    for (var e of CDEach(@[ record, reading, inspection, answer ]))
        [e setManagedObjectClassName:@"CPManagedObject"];
    var note = [[CPAttributeDescription alloc] init];
    [note setName:@"note"];
    [note setAttributeType:CPStringAttributeType];
    [note setOptional:YES];
    var text = [[CPAttributeDescription alloc] init];
    [text setName:@"text"];
    [text setAttributeType:CPStringAttributeType];
    [text setOptional:YES];
    var answers = [[CPRelationshipDescription alloc] init];
    [answers setName:@"answers"];
    [answers setDestinationEntity:answer];
    [answers setMaxCount:0];
    [answers setOptional:YES];
    [answers setDeleteRule:CPCascadeDeleteRule];
    var of = [[CPRelationshipDescription alloc] init];
    [of setName:@"inspection"];
    [of setDestinationEntity:inspection];
    [of setMaxCount:1];
    [of setOptional:YES];
    [answers setInverseRelationship:of];
    [of setInverseRelationship:answers];
    /* A log of records of every kind: a key path through it reaches the
       subentity's relationship at its second step. */
    var log = [[CPEntityDescription alloc] init];
    [log setName:@"Log"];
    [log setManagedObjectClassName:@"CPManagedObject"];
    var logged = [[CPRelationshipDescription alloc] init];
    [logged setName:@"records"];
    [logged setDestinationEntity:record];
    [logged setMaxCount:0];
    [logged setOptional:YES];
    var inLog = [[CPRelationshipDescription alloc] init];
    [inLog setName:@"log"];
    [inLog setDestinationEntity:log];
    [inLog setMaxCount:1];
    [inLog setOptional:YES];
    [logged setInverseRelationship:inLog];
    [inLog setInverseRelationship:logged];
    [log setProperties:@[ logged ]];
    [record setProperties:@[ note, inLog ]];
    [inspection setProperties:@[ answers ]];
    [answer setProperties:@[ text, of ]];
    [record setSubentities:@[ reading, inspection ]];
    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:@[ record, reading, inspection, answer, log ]];
    var coordinator =
        [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    var error = nil;
    [self assertNotNull:[coordinator addPersistentStoreWithType:CPInMemoryStoreType
                                              configuration:nil URL:nil
                                                    options:nil error:@ref(error)]];
    var seed = [[CPManagedObjectContext alloc]
        initWithConcurrencyType:CPMainQueueConcurrencyType];
    [seed setPersistentStoreCoordinator:coordinator];
    var pump = [CPEntityDescription insertNewObjectForEntityForName:@"MeterReading"
                                                          inManagedObjectContext:seed];
    [pump setValue:@"At the pump" forKey:@"note"];
    var monthly = [CPEntityDescription insertNewObjectForEntityForName:@"Inspection"
                                                             inManagedObjectContext:seed];
    [monthly setValue:@"Monthly" forKey:@"note"];
    var yes = [CPEntityDescription insertNewObjectForEntityForName:@"Answer"
                                                         inManagedObjectContext:seed];
    [yes setValue:@"Yes" forKey:@"text"];
    [yes setValue:monthly forKey:@"inspection"];
    var book = [CPEntityDescription insertNewObjectForEntityForName:@"Log"
                                                          inManagedObjectContext:seed];
    [pump setValue:book forKey:@"log"];
    [monthly setValue:book forKey:@"log"];
    [self assertTrue:[seed save:@ref(error)]];

    var context = [[CPManagedObjectContext alloc]
        initWithConcurrencyType:CPMainQueueConcurrencyType];
    [context setPersistentStoreCoordinator:coordinator];
    var fetch = [CPFetchRequest fetchRequestWithEntityName:@"Record"];
    [fetch setRelationshipKeyPathsForPrefetching:@[ @"answers" ]];
    var records = nil;
    [self assertNoThrow:function() { records = [context executeFetchRequest:fetch error:@ref(error)]; }];
    [self assert:2 equals:[records count]];
    for (var each of CDEach(records)) {
        if ([[[each entity] name] isEqualToString:@"Inspection"])
            [self assert:@"Yes" equals:[[[each valueForKey:@"answers"] anyObject] valueForKey:@"text"]];
    }

    fetch = [CPFetchRequest fetchRequestWithEntityName:@"MeterReading"];
    [fetch setRelationshipKeyPathsForPrefetching:@[ @"answers" ]];
    var readings = nil;
    [self assertNoThrow:function() { readings = [context executeFetchRequest:fetch error:@ref(error)]; }];
    [self assert:1 equals:[readings count]];

    fetch = [CPFetchRequest fetchRequestWithEntityName:@"Log"];
    [fetch setRelationshipKeyPathsForPrefetching:@[ @"records.answers" ]];
    var logs = nil;
    [self assertNoThrow:function() { logs = [context executeFetchRequest:fetch error:@ref(error)]; }];
    [self assert:1 equals:[logs count]];
    [self assert:2 equals:[[[logs firstObject] valueForKey:@"records"] count]];
}

@end
