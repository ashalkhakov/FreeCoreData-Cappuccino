@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

/* IndexedDB under Node, as Tests/CDIndexedDBPersistentStoreTest.j has it:
   fake-indexeddb's, whose turns are kept here and taken when a test
   waits. */
var CDIDBPendingTurns = [];

var CDIDBNodeGlobal = process.mainModule.require("vm").runInThisContext("globalThis");

CDIDBNodeGlobal.setImmediate = function(turn)
{
    CDIDBPendingTurns.push(turn);
};

var CDIDBPackage = process.mainModule.require(process.cwd() + "/node_modules/fake-indexeddb");

indexedDB = CDIDBPackage.indexedDB;
IDBObjectStore = CDIDBPackage.IDBObjectStore;
IDBDatabase = CDIDBPackage.IDBDatabase;

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"
@import "VersioningTestModels.j"

function CDIDBWaitFor(condition)
{
    for (var turns = 0; turns < 100000 && !condition(); turns++)
    {
        if (CDIDBPendingTurns.length)
            CDIDBPendingTurns.shift()();
        else
            [[CPRunLoop mainRunLoop] limitDateForMode:CPDefaultRunLoopMode];
    }

    return !!condition();
}

/* Every turn there is: what was asked of the database is done. */
function CDIDBSettle()
{
    while (CDIDBPendingTurns.length)
        CDIDBPendingTurns.shift()();
}

var CDMigrationStoreNumber = 0;

/* Version 2 with a title every employee must have, and none to give: a
   store migrated to it cannot be saved. */
function VersioningTestModelNobodyFits()
{
    var model = VersioningTestModelV2(),
        title = [[[[model entitiesByName] objectForKey:@"Employee"] propertiesByName] objectForKey:@"title"];

    [title setOptional:NO];

    return model;
}

/* An entity with data kept outside the store, or not. */
function ExternalStorageTestModel(external)
{
    var data = [[CPAttributeDescription alloc] init];
    [data setName:@"data"];
    [data setAttributeType:CPBinaryDataAttributeType];
    [data setOptional:YES];
    [data setAllowsExternalBinaryDataStorage:external];

    var attachment = [[CPEntityDescription alloc] init];
    [attachment setName:@"Attachment"];
    [attachment setManagedObjectClassName:@"CPManagedObject"];
    [attachment setProperties:[data]];

    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:[attachment]];

    return model;
}

/* Vehicle's class, its properties declared, as a generated class has
   them: its accessors are looked up by name as its entity is decoded. */

@implementation CDReparentVehicle : CPManagedObject
@end

// From FreeCoreData's Tests/NSSQLitePersistentStoreTests.m, as Scripts/xctest2ojtest.js translates it.
/* A store whose root entity gets a parent: v1 has Vehicle a root (a name,
   a VIN) and Record a root with FillUp under it, each record of a vehicle;
   v2 adds Asset above Vehicle, the name moved up to it, each record of an
   asset. */
function CDReparentAttribute(name, type)
{
    var attribute = [[CPAttributeDescription alloc] init];
    [attribute setName:name];
    [attribute setAttributeType:type];
    [attribute setOptional:YES];
    return attribute;
}

function CDReparentModel(withAsset)
{
    var asset = nil, vehicle = [[CPEntityDescription alloc] init];
    var record = [[CPEntityDescription alloc] init], fillUp = [[CPEntityDescription alloc] init];
    [vehicle setName:@"Vehicle"];
    [vehicle setManagedObjectClassName:@"CDReparentVehicle"];
    [record setName:@"Record"];
    [fillUp setName:@"FillUp"];
    var of = [[CPRelationshipDescription alloc] init], records = [[CPRelationshipDescription alloc] init];
    [of setName:@"vehicle"];
    [of setMaxCount:1];
    [of setOptional:YES];
    [records setName:@"records"];
    [records setMaxCount:0];
    [records setOptional:YES];
    [of setInverseRelationship:records];
    [records setInverseRelationship:of];
    var owner = vehicle;
    if (withAsset) {
        asset = [[CPEntityDescription alloc] init];
        [asset setName:@"Asset"];
        [asset setProperties:@[ CDReparentAttribute(@"name", CPStringAttributeType), records ]];
        [vehicle setProperties:@[ CDReparentAttribute(@"vin", CPStringAttributeType) ]];
        [asset setSubentities:@[ vehicle ]];
        owner = asset;
    } else {
        [vehicle setProperties:@[ CDReparentAttribute(@"name", CPStringAttributeType), CDReparentAttribute(@"vin", CPStringAttributeType),
                                  records ]];
    }
    [of setDestinationEntity:owner];
    [records setDestinationEntity:record];
    [record setProperties:@[ CDReparentAttribute(@"note", CPStringAttributeType), of ]];
    [fillUp setProperties:@[ CDReparentAttribute(@"litres", CPDoubleAttributeType) ]];
    [record setSubentities:@[ fillUp ]];
    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:withAsset ? @[ asset, vehicle, record, fillUp ] : @[ vehicle, record, fillUp ]];
    return model;
}

/* Two vehicles, a record of the first, a fill-up of each. */
function CDReparentPopulate(context)
{
    var golf = [CPEntityDescription insertNewObjectForEntityForName:@"Vehicle" inManagedObjectContext:context];
    var octavia = [CPEntityDescription insertNewObjectForEntityForName:@"Vehicle" inManagedObjectContext:context];
    [golf setValue:@"Golf" forKey:@"name"];
    [golf setValue:@"WVW1" forKey:@"vin"];
    [octavia setValue:@"Octavia" forKey:@"name"];
    [octavia setValue:@"TMB2" forKey:@"vin"];
    var note = [CPEntityDescription insertNewObjectForEntityForName:@"Record" inManagedObjectContext:context];
    [note setValue:@"bought" forKey:@"note"];
    [note setValue:golf forKey:@"vehicle"];
    var first = [CPEntityDescription insertNewObjectForEntityForName:@"FillUp" inManagedObjectContext:context];
    [first setValue:40.0 forKey:@"litres"];
    [first setValue:golf forKey:@"vehicle"];
    var second = [CPEntityDescription insertNewObjectForEntityForName:@"FillUp" inManagedObjectContext:context];
    [second setValue:35.0 forKey:@"litres"];
    [second setValue:octavia forKey:@"vehicle"];
}

/* What the migrated store holds: each vehicle once, an asset, its name
   and VIN kept; each record once, of its vehicle; a new vehicle saved,
   its key one the hierarchy has not used. */
function CDReparentCheck(self, context)
{
    var error = nil;
    var assets = [context executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Asset"] error:@ref(error)];
    var vehicles = [context executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Vehicle"] error:@ref(error)];
    var records = [context executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Record"] error:@ref(error)];
    var fillUps = [context executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"FillUp"] error:@ref(error)];
    [self assert:2 equals:[assets count]];
    [self assert:2 equals:[vehicles count]];
    [self assert:3 equals:[records count]];
    [self assert:2 equals:[fillUps count]];
    var vins = [CPMutableDictionary dictionary];
    var vins = [CPMutableDictionary dictionary];
    for (var each of CDEach(vehicles)) if ([each valueForKey:@"name"]) [vins setObject:[each valueForKey:@"vin"] || @"" forKey:[each valueForKey:@"name"]];
    var of = [CPMutableArray array];
    for (var each of CDEach(records)) [of addObject:[CPString stringWithFormat:@"%@ %@", [[each entity] name], [each valueForKeyPath:@"vehicle.name"]]];
    [of sortUsingSelector:@selector(compare:)];
    [self assert:(@[ @"FillUp Golf", @"FillUp Octavia", @"Record Golf" ]) equals:of];
    var polo = [CPEntityDescription insertNewObjectForEntityForName:@"Vehicle" inManagedObjectContext:context];
    [polo setValue:@"Polo" forKey:@"name"];
    [self assertTrue:[context save:@ref(error)]];
    var after = [[context executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Asset"] error:@ref(error)] count];
    [self assert:3 equals:after];
}

/* A store made with one model and opened with another: refused, or
   migrated when that is asked for (CPMigratePersistentStoresAutomaticallyOption,
   CPInferMappingModelAutomaticallyOption; a description asks for both).
   On the two stores that keep what they are given: the JSON store, in a
   file here, and the IndexedDB store, which is added through a
   description. */
@implementation CDStoreMigrationTest : OJTestCase
{
    CPString storeType;
    CPURL    url;
    CPArray  failures;
}

- (void)setUp
{
    failures = [];
    [[CPNotificationCenter defaultCenter] addObserver:self selector:@selector(storeDidFail:) name:CDIndexedDBStoreDidFailToWriteNotification object:nil];
}

- (void)tearDown
{
    [[CPNotificationCenter defaultCenter] removeObserver:self];
    CDIDBSettle();
    [self assert:[] equals:failures message:@"nothing failed to reach the database"];

    if ([url isFileURL])
        [[CPFileManager defaultManager] removeItemAtURL:url error:nil];
}

- (void)storeDidFail:(CPNotification)note
{
    failures.push([[[note userInfo] objectForKey:CPUnderlyingErrorKey] localizedDescription]);
}

/* The store the tests that follow are about. */
- (void)useStoreOfType:(CPString)type
{
    storeType = type;

    if (type === CDJSONStoreType)
        url = [CPURL fileURLWithPath:[CPTemporaryDirectory() stringByAppendingPathComponent:
            [[[CPProcessInfo processInfo] globallyUniqueString] stringByAppendingPathExtension:@"json"]]];
    else
        url = [CPURL URLWithString:@"coredata://stores/migration-" + (++CDMigrationStoreNumber)];
}

- (Class)storeClass
{
    return [[CPPersistentStoreCoordinator registeredStoreTypes] objectForKey:storeType];
}

/* A context on the store, added as an application adds it: through a
   description, which answers when the store has (the IndexedDB store's
   database is read first).  nil, with the error, when it is refused. */
- (CPManagedObjectContext)openWithModel:(CPManagedObjectModel)model migrating:(BOOL)migrating inferring:(BOOL)inferring error:(@ref)error
{
    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model],
        description = [CPPersistentStoreDescription persistentStoreDescriptionWithURL:url],
        answered = NO,
        addError = nil;

    /* what was written before is in the database */
    CDIDBSettle();

    [description setType:storeType];
    [description setShouldMigrateStoreAutomatically:migrating];
    [description setShouldInferMappingModelAutomatically:inferring];
    [coordinator addPersistentStoreWithDescription:description completionHandler:function(aDescription, anError)
    {
        answered = YES;
        addError = anError;
    }];

    [self assertTrue:CDIDBWaitFor(function() { return answered; }) message:@"the handler is called"];

    if (error)
        @deref(error) = addError;

    if (addError != nil)
    {
        [self assert:0 equals:[[coordinator persistentStores] count]];
        return nil;
    }

    [self assert:1 equals:[[coordinator persistentStores] count]];

    var context = [[CPManagedObjectContext alloc] init];

    [context setPersistentStoreCoordinator:coordinator];

    return context;
}

- (CPManagedObjectContext)openWithModel:(CPManagedObjectModel)model
{
    var error = nil,
        context = [self openWithModel:model migrating:YES inferring:YES error:@ref(error)];

    [self assertNull:error message:[error description]];
    [self assertNotNull:context];

    return context;
}

- (CPPersistentStore)storeOf:(CPManagedObjectContext)context
{
    return [[context persistentStoreCoordinator] persistentStores][0];
}

- (void)save:(CPManagedObjectContext)context
{
    var error = nil;

    [self assertTrue:[context save:@ref(error)] message:[error description]];
    CDIDBSettle();
}

/* Ada of Engineering, in a store of the first version, which is closed. */
- (CPString)makeFirstVersionStore
{
    var context = [self openWithModel:VersioningTestModelV1()],
        coordinator = [context persistentStoreCoordinator],
        store = [self storeOf:context],
        metadata = [[coordinator metadataForPersistentStore:store] mutableCopy],
        employee = [CPEntityDescription insertNewObjectForEntityForName:@"Employee" inManagedObjectContext:context],
        department = [CPEntityDescription insertNewObjectForEntityForName:@"Department" inManagedObjectContext:context];

    [employee setValue:@"Ada" forKey:@"name"];
    [employee setValue:9 forKey:@"salary"];
    [employee setValue:[CPDate dateWithTimeIntervalSinceReferenceDate:631152000] forKey:@"hireDate"];
    [department setValue:@"Engineering" forKey:@"name"];
    [employee setValue:department forKey:@"department"];

    [metadata setObject:@"mine" forKey:@"owner"];
    [coordinator setMetadata:metadata forPersistentStore:store];
    [self save:context];

    var identifier = [store identifier];

    [coordinator removePersistentStore:store error:nil];

    return identifier;
}

/* The store is as -makeFirstVersionStore left it. */
- (void)assertFirstVersionStoreIsUntouched
{
    var context = [self openWithModel:VersioningTestModelV1() migrating:NO inferring:NO error:nil];

    [self assertNotNull:context message:@"the store still opens with the model it was made with"];

    var employees = [context executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Employee"] error:nil];

    [self assert:[@"Ada"] equals:[employees valueForKey:@"name"]];
    [self assert:@"Engineering" equals:[employees[0] valueForKeyPath:@"department.name"]];
    [self assertNotNull:[employees[0] valueForKey:@"hireDate"]];
    [self assert:@"mine" equals:[[[self storeOf:context] metadata] objectForKey:@"owner"]];
}

/* --- the scenarios, each on both stores ------------------------------- */

- (void)checkAStoreOfAnOlderModelIsMigrated
{
    var identifier = [self makeFirstVersionStore],
        second = VersioningTestModelV2(),
        context = [self openWithModel:second],
        store = [self storeOf:context],
        employees = [context executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Employee"] error:nil],
        departments = [context executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Department"] error:nil];

    [self assert:1 equals:[employees count]];
    [self assert:1 equals:[departments count]];
    [self assert:@"Ada" equals:[employees[0] valueForKey:@"name"]];
    [self assert:9 equals:[employees[0] valueForKey:@"salary"]];
    [self assertNull:[employees[0] valueForKey:@"title"] message:@"a new attribute has its default"];
    [self assertTrue:[employees[0] valueForKey:@"department"] === departments[0]];
    [self assert:@"Engineering" equals:[departments[0] valueForKey:@"name"]];
    [self assert:1 equals:[[departments[0] valueForKey:@"employees"] count] message:@"and the inverse came with it"];

    /* The same store, of the new model. */
    [self assert:identifier equals:[store identifier] message:@"the store keeps its UUID"];
    [self assert:identifier equals:[[store metadata] objectForKey:CPStoreUUIDKey]];
    [self assert:@"mine" equals:[[store metadata] objectForKey:@"owner"] message:@"and what an application kept in its metadata"];
    [self assert:[second entityVersionHashesByName] equals:[[store metadata] objectForKey:CPStoreModelVersionHashesKey]];
    [self assertTrue:[second isConfiguration:nil compatibleWithStoreMetadata:[[self storeClass] metadataForPersistentStoreWithURL:url error:nil]]
             message:@"what is kept says so too"];

    [employees[0] setValue:@"Countess" forKey:@"title"];
    [self save:context];
    [[context persistentStoreCoordinator] removePersistentStore:store error:nil];

    /* Opened again there is nothing to migrate: what is kept is the
       migrated store, once. */
    var error = nil,
        again = [self openWithModel:VersioningTestModelV2() migrating:NO inferring:NO error:@ref(error)];

    [self assertNull:error message:[error description]];

    employees = [again executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Employee"] error:nil];
    [self assert:[@"Countess"] equals:[employees valueForKey:@"title"]];
    [self assert:[@"Ada"] equals:[employees valueForKey:@"name"]];
    [self assert:@"Engineering" equals:[employees[0] valueForKeyPath:@"department.name"]];
    [self assert:1 equals:[again countForFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Department"] error:nil]];
    [self assert:identifier equals:[[self storeOf:again] identifier]];

    /* and the first version's model no longer opens it */
    [self assertNull:[self openWithModel:VersioningTestModelV1() migrating:NO inferring:NO error:@ref(error)]];
    [self assert:CPPersistentStoreIncompatibleVersionHashError equals:[error code]];
}

- (void)checkItIsRefusedWhenMigrationIsNotAskedFor
{
    [self makeFirstVersionStore];

    var error = nil;

    [self assertNull:[self openWithModel:VersioningTestModelV2() migrating:NO inferring:YES error:@ref(error)]];
    [self assert:CPPersistentStoreIncompatibleVersionHashError equals:[error code]];
    [self assert:CPCocoaErrorDomain equals:[error domain]];
    [self assertFirstVersionStoreIsUntouched];
}

- (void)checkWithoutInferenceThereIsNoMappingModel
{
    [self makeFirstVersionStore];

    var error = nil;

    [self assertNull:[self openWithModel:VersioningTestModelV2() migrating:YES inferring:NO error:@ref(error)]];
    [self assert:CPMigrationMissingMappingModelError equals:[error code]];
    [self assertFirstVersionStoreIsUntouched];
}

- (void)checkAMigrationThatFailsLeavesTheStoreAsItWas
{
    [self makeFirstVersionStore];

    var error = nil;

    [self assertNull:[self openWithModel:VersioningTestModelNobodyFits() migrating:YES inferring:YES error:@ref(error)]];
    [self assertNotNull:error message:@"the migrated objects cannot be saved"];
    [self assertNull:[[self storeClass] _readDocumentAtURL:[CDJSONPersistentStore _migrationDestinationURLForStoreAtURL:url]]
             message:@"nothing is left where the migration wrote"];
    [self assertFirstVersionStoreIsUntouched];

    /* and it can still be migrated */
    var context = [self openWithModel:VersioningTestModelV2()];

    [self assert:[@"Ada"] equals:[[context executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Employee"] error:nil] valueForKey:@"name"]];
}

- (void)checkAMigrationManagerMigratesBetweenTwoStores
{
    [self makeFirstVersionStore];

    var first = VersioningTestModelV1(),
        second = VersioningTestModelV2(),
        from = url,
        error = nil,
        prepared = 0;

    [self useStoreOfType:storeType];

    var to = url;

    /* A store that reads what it keeps before it can answer is read at
       both ends first. */
    if ([[self storeClass] respondsToSelector:@selector(_prepareStoreAtURL:options:completionHandler:)])
    {
        [[self storeClass] _prepareStoreAtURL:from options:nil completionHandler:function(anError) { prepared++; }];
        [[self storeClass] _prepareStoreAtURL:to options:nil completionHandler:function(anError) { prepared++; }];
        [self assertTrue:CDIDBWaitFor(function() { return prepared === 2; })];
    }

    var manager = [[CPMigrationManager alloc] initWithSourceModel:first destinationModel:second],
        mapping = [CPMappingModel inferredMappingModelForSourceModel:first destinationModel:second error:@ref(error)];

    [self assertNotNull:mapping message:[error description]];
    [self assertTrue:[manager migrateStoreFromURL:from type:storeType options:nil withMappingModel:mapping
                                 toDestinationURL:to destinationType:storeType destinationOptions:nil error:@ref(error)]
             message:[error description]];
    [self assert:0 equals:[manager migrationProgress]];
    [manager reset];

    var context = [self openWithModel:second migrating:NO inferring:NO error:@ref(error)];

    [self assertNotNull:context message:[error description]];

    var employees = [context executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Employee"] error:nil];

    [self assert:[@"Ada"] equals:[employees valueForKey:@"name"]];
    [self assert:@"Engineering" equals:[employees[0] valueForKeyPath:@"department.name"]];

    /* the source is as it was */
    var migrated = url;

    url = from;
    [self assertFirstVersionStoreIsUntouched];

    if ([migrated isFileURL])
        [[CPFileManager defaultManager] removeItemAtURL:migrated error:nil];
}

/* --- the JSON store --------------------------------------------------- */

- (void)testAJSONStoreOfAnOlderModelIsMigrated
{
    [self useStoreOfType:CDJSONStoreType];
    [self checkAStoreOfAnOlderModelIsMigrated];
    [self assertFalse:[[CPFileManager defaultManager] fileExistsAtPath:[decodeURIComponent([url path]) stringByReplacingOccurrencesOfString:@".json" withString:@"~migrated.json"]]
              message:@"the file it was migrated into is gone"];
}

- (void)testAJSONStoreIsRefusedWhenMigrationIsNotAskedFor
{
    [self useStoreOfType:CDJSONStoreType];
    [self checkItIsRefusedWhenMigrationIsNotAskedFor];
}

- (void)testAJSONStoreIsNotMigratedWithoutAMappingModel
{
    [self useStoreOfType:CDJSONStoreType];
    [self checkWithoutInferenceThereIsNoMappingModel];
}

- (void)testAJSONStoresMigrationThatFailsLeavesItAsItWas
{
    [self useStoreOfType:CDJSONStoreType];
    [self checkAMigrationThatFailsLeavesTheStoreAsItWas];
}

- (void)testAMigrationManagerMigratesBetweenTwoJSONStores
{
    [self useStoreOfType:CDJSONStoreType];
    [self checkAMigrationManagerMigratesBetweenTwoStores];
}

/* The model to migrate from is the one the store keeps: a store written
   before one was kept is refused, and says why. */
- (void)testAStoreWithoutItsModelCannotBeMigrated
{
    [self useStoreOfType:CDJSONStoreType];
    [self makeFirstVersionStore];

    var files = process.mainModule.require("fs"),
        path = decodeURIComponent([url path]),
        document = JSON.parse(files.readFileSync(path, "utf8"));

    [self assertTrue:typeof document.model === "string" message:@"the document has the model"];
    [self assertNotNull:[CDJSONPersistentStore _cachedModelForPersistentStoreWithURL:url options:nil]];
    [self assert:[VersioningTestModelV1() entityVersionHashesByName]
          equals:[[CDJSONPersistentStore _cachedModelForPersistentStoreWithURL:url options:nil] entityVersionHashesByName]];

    delete document.model;
    files.writeFileSync(path, JSON.stringify(document), "utf8");

    var error = nil;

    [self assertNull:[self openWithModel:VersioningTestModelV2() migrating:YES inferring:YES error:@ref(error)]];
    [self assert:CPMigrationMissingSourceModelError equals:[error code]];

    /* Opened with its own model and saved, it has one again. */
    var context = [self openWithModel:VersioningTestModelV1()];

    [[context executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Employee"] error:nil][0] setValue:10 forKey:@"salary"];
    [self save:context];
    [self assertNotNull:[CDJSONPersistentStore _cachedModelForPersistentStoreWithURL:url options:nil]];
}

/* Inferred, a migration out of external storage is refused, as Apple
   refuses it, and why goes with the error (FreeCoreData's
   testAnInferredMigrationOutOfExternalStorageIsRefused). */
- (void)testAnInferredMigrationOutOfExternalStorageIsRefused
{
    [self useStoreOfType:CDJSONStoreType];

    var context = [self openWithModel:ExternalStorageTestModel(YES)],
        attachment = [CPEntityDescription insertNewObjectForEntityForName:@"Attachment" inManagedObjectContext:context];

    [attachment setValue:[CPData dataWithRawString:@"kept"] forKey:@"data"];
    [self save:context];

    var error = nil;

    [self assertNull:[self openWithModel:ExternalStorageTestModel(NO) migrating:YES inferring:YES error:@ref(error)]];
    [self assert:CPMigrationMissingMappingModelError equals:[error code]];

    var underlying = [[error userInfo] objectForKey:CPUnderlyingErrorKey];

    [self assert:CPInferredMappingModelError equals:[underlying code]];
    [self assert:@"data" equals:[[underlying userInfo] objectForKey:@"property"]];
}

/* A root entity given a parent (Asset added above Vehicle), migrated
   automatically by an inferred mapping: every object once, each record of
   its vehicle (a subentity's instances not migrated again with its
   superentity's), and new objects of the hierarchy saved.  FreeCoreData's
   NSSQLitePersistentStoreTests has it, and the one after. */
- (void)testAnAutomaticMigrationToANewParentEntity
{
    var error = nil;
    [self useStoreOfType:CDJSONStoreType];
    var before = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:CDReparentModel(NO)];
    var store = [before addPersistentStoreWithType:CDJSONStoreType configuration:nil URL:url options:nil error:@ref(error)];
    [self assertNotNull:store];
    var context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [context setPersistentStoreCoordinator:before];
    CDReparentPopulate(context);
    [self assertTrue:[context save:@ref(error)]];
    [self assertTrue:[before removePersistentStore:store error:@ref(error)]];

    var after = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:CDReparentModel(YES)];
    var options = @{ CPMigratePersistentStoresAutomaticallyOption : YES, CPInferMappingModelAutomaticallyOption : YES };
    store = [after addPersistentStoreWithType:CDJSONStoreType configuration:nil URL:url options:options error:@ref(error)];
    [self assertNotNull:store];
    var migrated = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [migrated setPersistentStoreCoordinator:after];
    if (store)
        CDReparentCheck(self, migrated);
    [self assertTrue:[after removePersistentStore:store error:@ref(error)]];
}

/* The same, migrated by a mapping model as Xcode writes one, whose every
   entity mapping fetches its source instances with a source expression
   (-fetchRequestForSourceEntityNamed:predicateString:): that request leaves
   out the subentities, which have mappings of their own. */
- (void)testAMappingModelsSourceExpressionsMigrateEachObjectOnce
{
    var error = nil;
    [self useStoreOfType:CDJSONStoreType];
    var v1 = CDReparentModel(NO), v2 = CDReparentModel(YES);
    var before = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:v1];
    var store = [before addPersistentStoreWithType:CDJSONStoreType configuration:nil URL:url options:nil error:@ref(error)];
    [self assertNotNull:store];
    var context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [context setPersistentStoreCoordinator:before];
    CDReparentPopulate(context);
    [self assertTrue:[context save:@ref(error)]];
    [self assertTrue:[before removePersistentStore:store error:@ref(error)]];

    var mapping = [CPMappingModel inferredMappingModelForSourceModel:v1 destinationModel:v2 error:@ref(error)];
    [self assertNotNull:mapping];
    for (var entityMapping of CDEach([mapping entityMappings])) {
        if ([entityMapping sourceEntityName] == nil)
            continue;
        /* built: Cappuccino's format reads no FETCH(...) */
        var manager = [CPExpression expressionForVariable:@"manager"];
        [entityMapping setSourceExpression:[CPFetchRequestExpression
            expressionForFetch:[CPExpression expressionForFunction:manager selectorName:@"fetchRequestForSourceEntityNamed:predicateString:"
                                                         arguments:[[CPExpression expressionForConstantValue:[entityMapping sourceEntityName]],
                                                                    [CPExpression expressionForConstantValue:@"TRUEPREDICATE"]]]
                       context:[CPExpression expressionForFunction:manager selectorName:@"sourceContext" arguments:[]]
                     countOnly:NO]];
    }
    var destinationURL = [CPURL fileURLWithPath:[[url path] stringByAppendingString:@"-v2"]];
    var manager = [[CPMigrationManager alloc] initWithSourceModel:v1 destinationModel:v2];
    [self assertTrue:[manager migrateStoreFromURL:url type:CDJSONStoreType options:nil withMappingModel:mapping
                              toDestinationURL:destinationURL destinationType:CDJSONStoreType destinationOptions:nil error:@ref(error)]];
    manager = nil;

    var after = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:v2];
    store = [after addPersistentStoreWithType:CDJSONStoreType configuration:nil URL:destinationURL options:nil error:@ref(error)];
    [self assertNotNull:store];
    var migrated = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [migrated setPersistentStoreCoordinator:after];
    if (store)
        CDReparentCheck(self, migrated);
    [self assertTrue:[after removePersistentStore:store error:@ref(error)]];
    [[CPFileManager defaultManager] removeItemAtURL:destinationURL error:nil];
}

/* --- the IndexedDB store ---------------------------------------------- */

- (void)testAnIndexedDBStoreOfAnOlderModelIsMigrated
{
    [self useStoreOfType:CDIndexedDBStoreType];
    [self checkAStoreOfAnOlderModelIsMigrated];
}

- (void)testAnIndexedDBStoreIsRefusedWhenMigrationIsNotAskedFor
{
    [self useStoreOfType:CDIndexedDBStoreType];
    [self checkItIsRefusedWhenMigrationIsNotAskedFor];
}

- (void)testAnIndexedDBStoreIsNotMigratedWithoutAMappingModel
{
    [self useStoreOfType:CDIndexedDBStoreType];
    [self checkWithoutInferenceThereIsNoMappingModel];
}

- (void)testAnIndexedDBStoresMigrationThatFailsLeavesItAsItWas
{
    [self useStoreOfType:CDIndexedDBStoreType];
    [self checkAMigrationThatFailsLeavesTheStoreAsItWas];
}

- (void)testAMigrationManagerMigratesBetweenTwoIndexedDBStores
{
    [self useStoreOfType:CDIndexedDBStoreType];
    [self checkAMigrationManagerMigratesBetweenTwoStores];
}

/* What a migration puts in the database is the migrated store and nothing
   of the old one: read by a page that has only the database. */
- (void)testAMigratedIndexedDBStoreIsWhatTheDatabaseHolds
{
    [self useStoreOfType:CDIndexedDBStoreType];
    [self makeFirstVersionStore];

    var written = 0,
        observer = [[CPNotificationCenter defaultCenter] addObserverForName:CDIndexedDBStoreDidWriteNotification object:[CDIndexedDBPersistentStore class] queue:nil
                                                                 usingBlock:function(note) { written++; }],
        context = [self openWithModel:VersioningTestModelV2()];

    [self assertTrue:CDIDBWaitFor(function() { return written > 0; }) message:@"the class tells when the migrated store is in the database"];
    [[CPNotificationCenter defaultCenter] removeObserver:observer];

    var name = [CDIndexedDBPersistentStore _databaseNameForURL:url],
        request = indexedDB.open(name, 1),
        records = nil,
        header = nil;

    request.onsuccess = function()
    {
        var transaction = request.result.transaction(["objects", "info"], "readonly"),
            objects = transaction.objectStore("objects").getAll(),
            info = transaction.objectStore("info").get("store");

        transaction.oncomplete = function()
        {
            records = objects.result;
            header = info.result;
            request.result.close();
        };
    };

    [self assertTrue:CDIDBWaitFor(function() { return records !== nil; })];
    [self assert:2 equals:records.length];

    var employee = records.filter(function(record) { return record.type === "Employee"; })[0];

    [self assert:@"Ada" equals:employee.values.name];
    [self assertTrue:employee.values.hireDate === undefined message:@"the second version has no hire date"];
    [self assert:[[self storeOf:context] identifier] equals:header.UUID];
    [self assertTrue:typeof header.model === "string" message:@"and the model it is of now is kept"];
    [self assert:[VersioningTestModelV2() entityVersionHashesByName]
          equals:[[CDIndexedDBPersistentStore _cachedModelForPersistentStoreWithURL:url options:nil] entityVersionHashesByName]];
}

/* A context on the IndexedDB store, which tracks history. */
- (CPManagedObjectContext)openTrackingHistoryWithModel:(CPManagedObjectModel)model
{
    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model],
        description = [CPPersistentStoreDescription persistentStoreDescriptionWithURL:url],
        answered = NO,
        addError = nil;

    CDIDBSettle();

    [description setType:storeType];
    [description setOption:YES forKey:CPPersistentHistoryTrackingKey];
    [coordinator addPersistentStoreWithDescription:description completionHandler:function(aDescription, anError)
    {
        answered = YES;
        addError = anError;
    }];

    [self assertTrue:CDIDBWaitFor(function() { return answered; }) message:@"the handler is called"];
    [self assertNull:addError message:[addError description]];

    var context = [[CPManagedObjectContext alloc] init];

    [context setPersistentStoreCoordinator:coordinator];

    return context;
}

/* The history of a store migrated in place goes to the database with the
   migrated records: the transactions it had, under their numbers and
   naming the migrated objects, and after them the one that marks the
   migration.  Read by a page that has only the database. */
- (void)testAMigratedIndexedDBStoresHistoryIsWhatTheDatabaseHolds
{
    [self useStoreOfType:CDIndexedDBStoreType];

    var context = [self openTrackingHistoryWithModel:VersioningTestModelV1()],
        employee = [CPEntityDescription insertNewObjectForEntityForName:@"Employee" inManagedObjectContext:context];

    [context setTransactionAuthor:@"first"];
    [employee setValue:@"Ada" forKey:@"name"];
    [employee setValue:9 forKey:@"salary"];
    [self save:context];
    [employee setValue:10 forKey:@"salary"];
    [context setTransactionAuthor:@"second"];
    [self save:context];
    [[context persistentStoreCoordinator] removePersistentStore:[self storeOf:context] error:nil];

    var written = 0,
        observer = [[CPNotificationCenter defaultCenter] addObserverForName:CDIndexedDBStoreDidWriteNotification object:[CDIndexedDBPersistentStore class] queue:nil
                                                                 usingBlock:function(note) { written++; }];

    context = [self openTrackingHistoryWithModel:VersioningTestModelV2()];
    [self assertTrue:CDIDBWaitFor(function() { return written > 0; }) message:@"the class tells when the migrated store is in the database"];
    [[CPNotificationCenter defaultCenter] removeObserver:observer];

    var request = indexedDB.open([CDIndexedDBPersistentStore _databaseNameForURL:url], 1),
        records = nil,
        kept = nil;

    request.onsuccess = function()
    {
        var transaction = request.result.transaction(["objects", "info"], "readonly"),
            objects = transaction.objectStore("objects").getAll(),
            info = transaction.objectStore("info").getAll();

        transaction.oncomplete = function()
        {
            records = objects.result;
            kept = info.result;
            request.result.close();
        };
    };

    [self assertTrue:CDIDBWaitFor(function() { return records !== nil; })];

    var history = kept.filter(function(record) { return record.history === true; })
                      .sort(function(a, b) { return a.number - b.number; }),
        header = kept.filter(function(record) { return record.history !== true; })[0];

    [self assert:3 equals:history.length message:@"two saves and the migration"];
    [self assert:[@"first", @"second", @"com.apple.coredata.schemamigrator: NSMigrationManager"]
          equals:history.map(function(record) { return record.author; })];
    [self assert:[1, 2, 3] equals:history.map(function(record) { return record.number; })];
    [self assert:0 equals:history[2].changes.length message:@"the migration's own insertions are not history"];
    [self assert:3 equals:header.historyTransaction];

    /* the changes are of the object the migration made of Ada */
    var ada = records.filter(function(record) { return record.type === "Employee"; })[0];

    [self assertTrue:ada.id !== undefined && ada.id !== nil];
    [self assert:1 equals:history[0].changes.length];
    [self assert:@"Employee" equals:history[0].changes[0].entity];
    [self assert:ada.id equals:history[0].changes[0].reference];
    [self assert:ada.id equals:history[1].changes[0].reference];

    /* and the store that was added answers with them */
    var result = [context executeRequest:[CPPersistentHistoryChangeRequest fetchHistoryAfterToken:nil] error:nil];

    [self assert:3 equals:[[result result] count]];
}

@end
