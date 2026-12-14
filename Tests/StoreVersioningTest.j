@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"
@import "VersioningTestModels.j"

// Translated from FreeCoreData's Tests/StoreVersioningTests.m (StoreVersioningTest).
/* StoreVersioningTests - store metadata stamping, compatibility and migration tests. */



@implementation StoreVersioningTest : OJTestCase
{
    CPURL storeURL @accessors;
}

- (void)setUp
{
    var fileName = [[[CPProcessInfo processInfo] globallyUniqueString]
                             stringByAppendingPathExtension:@"xml"];
    [self setStoreURL:[CPURL fileURLWithPath:
        [CPTemporaryDirectory() stringByAppendingPathComponent:fileName]]];
}

- (void)tearDown
{
    [[CPFileManager defaultManager] removeItemAtURL:[self storeURL] error:nil];
    [self setStoreURL:nil];
}

- openStoreWithModel:model
                                  options:options
                                    error:(@ref)error
                                  context:(@ref)outContext
{
    var psc = [[CPPersistentStoreCoordinator alloc]
        initWithManagedObjectModel:model];
    var store = [psc addPersistentStoreWithType:CDJSONStoreType
                                                 configuration:nil
                                                           URL:[self storeURL]
                                                       options:options
                                                         error:error];
    if (store != nil && outContext != nil) {
        var ctx = [[CPManagedObjectContext alloc] init];
        [ctx setPersistentStoreCoordinator:psc];
        @deref(outContext) = ctx;
    }
    return store;
}

- (void)createV1StoreWithEmployeeNamed:name
{
    var error = nil;
    var ctx = nil;
    var store = [self openStoreWithModel:VersioningTestModelV1()
                                                options:nil
                                                  error:@ref(error)
                                                context:@ref(ctx)];
    [self assertNotNull:store];

    var employee =
        [CPEntityDescription insertNewObjectForEntityForName:@"Employee"
                                      inManagedObjectContext:ctx];
    [employee setValue:name forKey:@"name"];
    [employee setValue:[CPNumber numberWithInt:9] forKey:@"salary"];

    var department =
        [CPEntityDescription insertNewObjectForEntityForName:@"Department"
                                      inManagedObjectContext:ctx];
    [department setValue:@"Engineering" forKey:@"name"];
    [employee setValue:department forKey:@"department"];

    [self assertTrue:[ctx save:@ref(error)]];
}

- (void)testStoreIsStampedWithVersionHashes
{
    [self createV1StoreWithEmployeeNamed:@"Alice"];

    var error = nil;
    var metadata = [CPPersistentStoreCoordinator
        metadataForPersistentStoreOfType:CDJSONStoreType
                                     URL:[self storeURL]
                                   error:@ref(error)];
    [self assertNotNull:metadata];
    [self assert:[VersioningTestModelV1() entityVersionHashesByName] equals:[metadata objectForKey:CPStoreModelVersionHashesKey]];
}

- (void)testReopeningWithCompatibleModelSucceeds
{
    [self createV1StoreWithEmployeeNamed:@"Alice"];

    var error = nil;
    var store = [self openStoreWithModel:VersioningTestModelV1()
                                                options:nil
                                                  error:@ref(error)
                                                context:nil];
    [self assertNotNull:store];
}

- (void)testReopeningWithIncompatibleModelFails
{
    [self createV1StoreWithEmployeeNamed:@"Alice"];

    var error = nil;
    var store = [self openStoreWithModel:VersioningTestModelV2()
                                                options:nil
                                                  error:@ref(error)
                                                context:nil];
    [self assertNull:store];
    [self assertNotNull:error];
    [self assert:CPPersistentStoreIncompatibleVersionHashError equals:[error code]];
}

- (void)testIgnoreVersioningOptionSkipsCompatibilityCheck
{
    [self createV1StoreWithEmployeeNamed:@"Alice"];

    var error = nil;
    var options = [CPDictionary
        dictionaryWithObject:[CPNumber numberWithBool:YES]
                      forKey:CPIgnorePersistentStoreVersioningOption];
    var store = [self openStoreWithModel:VersioningTestModelV2()
                                                options:options
                                                  error:@ref(error)
                                                context:nil];
    [self assertNotNull:store];
}

- (void)testModelCompatibilityWithStoreMetadata
{
    [self createV1StoreWithEmployeeNamed:@"Alice"];

    var error = nil;
    var metadata = [CPPersistentStoreCoordinator
        metadataForPersistentStoreOfType:CDJSONStoreType
                                     URL:[self storeURL]
                                   error:@ref(error)];
    [self assertNotNull:metadata];

    [self assertTrue:[VersioningTestModelV1() isConfiguration:nil
                              compatibleWithStoreMetadata:metadata]];
    [self assertFalse:[VersioningTestModelV2() isConfiguration:nil
                               compatibleWithStoreMetadata:metadata]];
    [self assertFalse:[VersioningTestModelV1() isConfiguration:nil
               compatibleWithStoreMetadata:[CPDictionary dictionary]]];
}

- (void)testMigrationManagerMigratesStore
{
    [self createV1StoreWithEmployeeNamed:@"Alice"];

    var sourceModel = VersioningTestModelV1();
    var destinationModel = VersioningTestModelV2();

    var error = nil;
    var mapping = [CPMappingModel
        inferredMappingModelForSourceModel:sourceModel
                          destinationModel:destinationModel
                                     error:@ref(error)];
    [self assertNotNull:mapping];

    var destinationURL = [CPURL fileURLWithPath:
        [[[self storeURL] path] stringByAppendingString:@"-v2"]];

    var manager = [[CPMigrationManager alloc]
        initWithSourceModel:sourceModel destinationModel:destinationModel];
    var ok = [manager migrateStoreFromURL:[self storeURL]
                                      type:CDJSONStoreType
                                   options:nil
                          withMappingModel:mapping
                          toDestinationURL:destinationURL
                           destinationType:CDJSONStoreType
                        destinationOptions:nil
                                     error:@ref(error)];
    [self assertTrue:ok];
    /* Apple resets the migration progress once the migration completes. */
    [self assertTrue:Math.abs(([manager migrationProgress]) - (0.0)) <= (0.001)];

    /* The migrated store opens with the destination model and preserves
       the data and relationships. */
    var psc = [[CPPersistentStoreCoordinator alloc]
        initWithManagedObjectModel:destinationModel];
    var store = [psc addPersistentStoreWithType:CDJSONStoreType
                                                 configuration:nil
                                                           URL:destinationURL
                                                       options:nil
                                                         error:@ref(error)];
    [self assertNotNull:store];

    var ctx = [[CPManagedObjectContext alloc] init];
    [ctx setPersistentStoreCoordinator:psc];

    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[[destinationModel entitiesByName] objectForKey:@"Employee"]];
    var employees = [ctx executeFetchRequest:fetch error:@ref(error)];
    [self assert:1 equals:[employees count]];

    var alice = [employees objectAtIndex:0];
    [self assert:@"Alice" equals:[alice valueForKey:@"name"]];
    [self assert:9 equals:[[alice valueForKey:@"salary"] intValue]];
    [self assertNull:[alice valueForKey:@"title"]];

    var department = [alice valueForKey:@"department"];
    [self assertNotNull:department];
    [self assert:@"Engineering" equals:[department valueForKey:@"name"]];

    [[CPFileManager defaultManager] removeItemAtURL:destinationURL error:nil];
}

/* -- entity inheritance ------------------------------------------------ */

/* Person(name) with subentity Manager.  When `withBudget` is YES the
   Manager subentity carries an extra attribute, producing a different
   version hash for Manager (but not for Person). */
function InheritanceVersioningModel(withBudget)
{
    var personName = [[CPAttributeDescription alloc] init];
    [personName setName:@"name"];
    [personName setAttributeType:CPStringAttributeType];
    [personName setOptional:YES];

    var reports = [[CPAttributeDescription alloc] init];
    [reports setName:@"reports"];
    [reports setAttributeType:CPInteger32AttributeType];
    [reports setOptional:YES];

    var person = [[CPEntityDescription alloc] init];
    [person setName:@"Person"];
    [person setManagedObjectClassName:@"CPManagedObject"];
    [person setProperties:[CPArray arrayWithObject:personName]];

    var managerProperties =
        [CPMutableArray arrayWithObject:reports];
    if (withBudget) {
        var budget =
            [[CPAttributeDescription alloc] init];
        [budget setName:@"budget"];
        [budget setAttributeType:CPInteger32AttributeType];
        [budget setOptional:YES];
        [managerProperties addObject:budget];
    }

    var manager = [[CPEntityDescription alloc] init];
    [manager setName:@"Manager"];
    [manager setManagedObjectClassName:@"CPManagedObject"];
    [manager setProperties:managerProperties];

    [person setSubentities:[CPArray arrayWithObject:manager]];

    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:[CPArray arrayWithObjects:person, manager, nil]];
    return model;
}

- (void)createInheritanceStore
{
    var error = nil;
    var ctx = nil;
    var store =
        [self openStoreWithModel:InheritanceVersioningModel(NO)
                         options:nil
                           error:@ref(error)
                         context:@ref(ctx)];
    [self assertNotNull:store];

    var boss =
        [CPEntityDescription insertNewObjectForEntityForName:@"Manager"
                                      inManagedObjectContext:ctx];
    [boss setValue:@"Boss" forKey:@"name"];
    [boss setValue:[CPNumber numberWithInt:7] forKey:@"reports"];

    [self assertTrue:[ctx save:@ref(error)]];
}

- (void)testInheritanceStoreIsStampedWithSubentityHashes
{
    [self createInheritanceStore];

    var error = nil;
    var metadata = [CPPersistentStoreCoordinator
        metadataForPersistentStoreOfType:CDJSONStoreType
                                     URL:[self storeURL]
                                   error:@ref(error)];
    [self assertNotNull:metadata];

    /* The version hashes cover the parent and the subentity, and match
       the model's own per-entity hashes. */
    var hashes =
        [metadata objectForKey:CPStoreModelVersionHashesKey];
    [self assertNotNull:[hashes objectForKey:@"Person"]];
    [self assertNotNull:[hashes objectForKey:@"Manager"]];
    [self assert:[InheritanceVersioningModel(NO) entityVersionHashesByName] equals:hashes];
}

- (void)testReopeningWithModifiedSubentityFails
{
    [self createInheritanceStore];

    /* Reopening with an identical model (parent and subentity unchanged)
       succeeds... */
    var error = nil;
    var store =
        [self openStoreWithModel:InheritanceVersioningModel(NO)
                         options:nil
                           error:@ref(error)
                         context:nil];
    [self assertNotNull:store];

    /* ...while a model whose subentity gained an attribute is rejected,
       even though the parent entity is unchanged. */
    error = nil;
    store = [self openStoreWithModel:InheritanceVersioningModel(YES)
                             options:nil
                               error:@ref(error)
                             context:nil];
    [self assertNull:store];
    [self assertNotNull:error];
    [self assert:CPPersistentStoreIncompatibleVersionHashError equals:[error code]];
}

- (void)testModifiedSubentityChangesOnlyItsOwnVersionHash
{
    var v1Hashes =
        [InheritanceVersioningModel(NO) entityVersionHashesByName];
    var v2Hashes =
        [InheritanceVersioningModel(YES) entityVersionHashesByName];

    [self assert:[v2Hashes objectForKey:@"Person"] equals:[v1Hashes objectForKey:@"Person"]];
    [self assert:[v2Hashes objectForKey:@"Manager"] notEqual:[v1Hashes objectForKey:@"Manager"]];
}

@end
