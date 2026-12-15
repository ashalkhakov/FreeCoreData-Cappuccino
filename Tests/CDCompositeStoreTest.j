@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"
@import "CDIndexedDBTestSupport.j"

/* Composite attributes where this framework is on its own: what the JSON
   document and the IndexedDB store keep of one, and a compiled model's
   (Tests/Fixtures/CompositeFixture.momd, which
   Scripts/momc-for-cappuccino.sh made of
   Tests/Fixtures/CompositeFixture.xcdatamodeld with Xcode's momc, and
   Tests/Fixtures/FCD's, which FreeCoreData's momc made of it on GNUstep -
   and of CompositeIndexFixture.xcdatamodeld, the same with indexes of a
   composite's elements, which are FreeCoreData's alone).
   FreeCoreData's own tests of them are Tests/CPCompositeAttributeTest.j. */

function CDCompositeTestAttribute(name, type)
{
    var attribute = [[CPAttributeDescription alloc] init];

    [attribute setName:name];
    [attribute setAttributeType:type];
    [attribute setOptional:YES];

    return attribute;
}

function CDCompositeTestComposite(name, elements)
{
    var composite = [[CPCompositeAttributeDescription alloc] init];

    [composite setName:name];
    [composite setOptional:YES];
    [composite setElements:elements];

    return composite;
}

/* Place(name, location{latitude, when, id, meta{label, notes}}): a date, a
   UUID and - in the composite within - a transformable among the
   elements. */
function CDCompositeTestModel()
{
    var place = [[CPEntityDescription alloc] init],
        model = [[CPManagedObjectModel alloc] init];

    [place setName:@"Place"];
    [place setManagedObjectClassName:@"CPManagedObject"];
    [place setProperties:[
        CDCompositeTestAttribute(@"name", CPStringAttributeType),
        CDCompositeTestComposite(@"location", [
            CDCompositeTestAttribute(@"latitude", CPDoubleAttributeType),
            CDCompositeTestAttribute(@"when", CPDateAttributeType),
            CDCompositeTestAttribute(@"id", CPUUIDAttributeType),
            CDCompositeTestComposite(@"meta", [
                CDCompositeTestAttribute(@"label", CPStringAttributeType),
                CDCompositeTestAttribute(@"notes", CPTransformableAttributeType)])])]];
    [model setEntities:[place]];

    return model;
}

@implementation CDCompositeStoreTest : OJTestCase
{
    CPURL storeURL;
}

- (void)setUp
{
    storeURL = [CPURL fileURLWithPath:[CPTemporaryDirectory() stringByAppendingPathComponent:
        [CPString stringWithFormat:@"composite-store-%@.json", [[CPProcessInfo processInfo] globallyUniqueString]]]];
}

- (void)tearDown
{
    [[CPFileManager defaultManager] removeItemAtURL:storeURL error:nil];
}

- (CPManagedObjectContext)contextWithModel:(CPManagedObjectModel)model storeType:(CPString)type
{
    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model],
        error = nil;

    [self assertNotNull:[coordinator addPersistentStoreWithType:type configuration:nil URL:storeURL options:nil error:@ref(error)]];

    var context = [[CPManagedObjectContext alloc] init];

    [context setPersistentStoreCoordinator:coordinator];

    return context;
}

- (CPManagedObject)insertPlace:(CPString)name location:(CPDictionary)location into:(CPManagedObjectContext)context
{
    var place = [CPEntityDescription insertNewObjectForEntityForName:@"Place" inManagedObjectContext:context];

    [place setValue:name forKey:@"name"];
    [place setValue:location forKey:@"location"];

    return place;
}

- (CPDictionary)locationsIn:(CPManagedObjectContext)context
{
    var places = [context executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Place"] error:nil],
        locations = @{};

    for (var index = 0; index < places.length; index++)
        [locations setObject:[places[index] valueForKey:@"location"] || [CPNull null] forKey:[places[index] valueForKey:@"name"]];

    return locations;
}

/* The values the tests keep: every element, some, none, and no
   dictionary. */
- (CPDictionary)fill:(CPManagedObjectContext)context
{
    var when = [CPDate dateWithTimeIntervalSinceReferenceDate:1000],
        identifier = [[CPUUID alloc] initWithUUIDString:@"00000000-0000-0000-0000-00000000000A"],
        whole = @{ @"latitude": 46.5, @"when": when, @"id": identifier, @"meta": @{ @"label": @"x", @"notes": [@"a", 2, when] } },
        partial = @{ @"when": when, @"meta": @{ @"label": @"y" } };

    [self insertPlace:@"whole" location:whole into:context];
    [self insertPlace:@"partial" location:partial into:context];
    [self insertPlace:@"stray" location:@{ @"latitude": 1, @"elsewhere": @"not an element", @"meta": @{} } into:context];
    [self insertPlace:@"empty" location:@{} into:context];
    [self insertPlace:@"hollow" location:@{ @"meta": @{} } into:context];
    [self insertPlace:@"none" location:nil into:context];
    [self assertTrue:[context save:nil]];

    return @{ @"whole": whole, @"partial": partial, @"stray": @{ @"latitude": 1 },
              @"empty": [CPNull null], @"hollow": [CPNull null], @"none": [CPNull null] };
}

/* An element is kept as an attribute of its type is, a composite within
   as one; what the dictionary leaves out is left out, what is no element
   is not kept, and a dictionary with no element's value is no value. */
- (void)testTheJSONDocumentKeepsACompositeByItsElements
{
    var model = CDCompositeTestModel(),
        expected = [self fill:[self contextWithModel:model storeType:CDJSONStoreType]],
        document = JSON.parse(process.mainModule.require("fs").readFileSync(decodeURIComponent([storeURL path]), "utf8")),
        records = {};

    for (var index = 0; index < document.objects.length; index++)
        records[document.objects[index].values.name] = document.objects[index].values.location;

    var whole = records["whole"]["$composite"];

    [self assert:46.5 equals:whole.latitude];
    [self assert:[CPDate dateWithTimeIntervalSinceReferenceDate:1000].getTime() equals:whole.when["$date"]];
    [self assert:@"00000000-0000-0000-0000-00000000000A" equals:whole.id["$uuid"]];
    [self assert:@"x" equals:whole.meta["$composite"].label];
    [self assertTrue:typeof whole.meta["$composite"].notes["$transformed"] === "string"];

    [self assert:JSON.stringify({ "$composite": { when: whole.when, meta: { "$composite": { label: "y" } } } }) equals:JSON.stringify(records["partial"])];
    [self assert:JSON.stringify({ "$composite": { latitude: 1 } }) equals:JSON.stringify(records["stray"])];
    [self assertTrue:records["empty"] === undefined];
    [self assertTrue:records["hollow"] === undefined];
    [self assertTrue:records["none"] === undefined];

    [self assert:expected equals:[self locationsIn:[self contextWithModel:model storeType:CDJSONStoreType]]];
}

/* The IndexedDB store's rows are the JSON document's records. */
- (void)testTheIndexedDBStoreKeepsComposites
{
    storeURL = [CPURL URLWithString:@"indexeddb://composite-store-" + [[CPProcessInfo processInfo] globallyUniqueString]];

    var model = CDCompositeTestModel(),
        context = [self contextWithModel:model storeType:CDIDBTestStoreType],
        expected = [self fill:context];

    var reader = [self contextWithModel:model storeType:CDIDBTestStoreType];

    [self assert:expected equals:[self locationsIn:reader]];

    var request = [CPFetchRequest fetchRequestWithEntityName:@"Place"];

    [request setPredicate:[CPPredicate predicateWithFormat:@"location.meta.label != nil"]];
    [request setSortDescriptors:[[CPSortDescriptor sortDescriptorWithKey:@"location.meta.label" ascending:NO]]];
    [self assert:[@"partial", @"whole"] equals:[[reader executeFetchRequest:request error:nil] valueForKey:@"name"]];

    /* changed, and taken away */
    var places = [context executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Place"] error:nil];

    for (var index = 0; index < places.length; index++)
    {
        if ([places[index] valueForKey:@"name"] === @"whole")
            [places[index] setValue:nil forKey:@"location"];

        if ([places[index] valueForKey:@"name"] === @"none")
            [places[index] setValue:@{ @"latitude": -3 } forKey:@"location"];
    }

    [self assertTrue:[context save:nil]];

    var again = [self locationsIn:[self contextWithModel:model storeType:CDIDBTestStoreType]];

    [self assert:[CPNull null] equals:[again objectForKey:@"whole"]];
    [self assert:@{ @"latitude": -3 } equals:[again objectForKey:@"none"]];
    [self assert:[expected objectForKey:@"partial"] equals:[again objectForKey:@"partial"]];
}

/* A composite's value is part of what an undo puts back. */
- (void)testAnUndoPutsACompositeBack
{
    var context = [self contextWithModel:CDCompositeTestModel() storeType:CPInMemoryStoreType],
        place = [self insertPlace:@"here" location:@{ @"latitude": 1 } into:context];

    [context setUndoManager:[[CPUndoManager alloc] init]];
    [self assertTrue:[context save:nil]];
    [context processPendingChanges];

    [place setValue:@{ @"latitude": 2 } forKey:@"location"];
    [context processPendingChanges];
    [self assert:@{ @"latitude": 1 } equals:[[place committedValuesForKeys:[@"location"]] objectForKey:@"location"]];
    [self assert:@{ @"latitude": 2 } equals:[[place changedValues] objectForKey:@"location"]];

    [[context undoManager] undo];
    [self assert:@{ @"latitude": 1 } equals:[place valueForKey:@"location"]];

    [[context undoManager] redo];
    [self assert:@{ @"latitude": 2 } equals:[place valueForKey:@"location"]];
}

/* -- a compiled model --------------------------------------------------- */

- (CPManagedObjectModel)modelAt:(CPString)path
{
    return [[CPManagedObjectModel alloc] initWithContentsOfURL:
        [CPURL URLWithString:@"file://" + encodeURI(process.cwd()) + @"/Tests/Fixtures/" + path]];
}

- (CPManagedObjectModel)compiledModel
{
    return [self modelAt:@"CompositeFixture.momd"];
}

- (void)testACompiledModelHasItsComposites
{
    [self assertCompositesOf:[self compiledModel]];
}

- (void)testAModelFreeCoreDataCompiledHasItsComposites
{
    [self assertCompositesOf:[self modelAt:@"FCD/CompositeFixture.momd"]];
}

- (void)assertCompositesOf:(CPManagedObjectModel)model
{
    var location = [[[[model entitiesByName] objectForKey:@"Place"] attributesByName] objectForKey:@"location"];

    [self assertTrue:[location isKindOfClass:[CPCompositeAttributeDescription class]]];
    [self assert:CPCompositeAttributeType equals:[location attributeType]];
    [self assert:[@"latitude", @"longitude", @"source"] equals:[[location elements] valueForKey:@"name"]];
    [self assert:CPDoubleAttributeType equals:[[[location elements] objectAtIndex:0] attributeType]];

    var source = [[location elements] lastObject];

    [self assertTrue:[source isKindOfClass:[CPCompositeAttributeDescription class]]];
    [self assert:[@"label", @"when"] equals:[[source elements] valueForKey:@"name"]];
    [self assert:CPDateAttributeType equals:[[[source elements] lastObject] attributeType]];
}

- (void)testACompiledModelsCompositesAreKept
{
    var model = [self compiledModel],
        context = [self contextWithModel:model storeType:CDJSONStoreType],
        when = [CPDate dateWithTimeIntervalSinceReferenceDate:2000],
        value = @{ @"latitude": 46.52, @"longitude": 6.63, @"source": @{ @"label": @"survey", @"when": when } };

    [self insertPlace:@"lausanne" location:value into:context];
    [self assertTrue:[context save:nil]];

    var reader = [self contextWithModel:[self compiledModel] storeType:CDJSONStoreType],
        request = [CPFetchRequest fetchRequestWithEntityName:@"Place"];

    [request setPredicate:[CPPredicate predicateWithFormat:@"location.source.when == %@ AND location.latitude > 46", when]];

    var found = [reader executeFetchRequest:request error:nil];

    [self assert:1 equals:[found count]];
    [self assert:value equals:[[found firstObject] valueForKey:@"location"]];
}

/* momc writes each entity's version hash beside the model, worked out by
   FreeCoreData; the model read here works out the same bytes, a
   composite's elements in them. */
- (void)testACompositesVersionHashIsTheOneTheCompilerWrote
{
    var path = process.cwd() + @"/Tests/Fixtures/FCD/CompositeFixture.momd/VersionInfo.plist",
        info = [CPPropertyListSerialization propertyListFromData:
            [CPData dataWithRawString:process.mainModule.require("fs").readFileSync(path, "utf8")] format:nil],
        written = [[info objectForKey:@"NSManagedObjectModel_VersionHashes"]
            objectForKey:[info objectForKey:@"NSManagedObjectModel_CurrentVersionName"]],
        model = [self modelAt:@"FCD/CompositeFixture.momd"];

    [self assertNotNull:[written objectForKey:@"Place"]];
    [self assert:[written objectForKey:@"Place"] equals:[[model entityVersionHashesByName] objectForKey:@"Place"]];
}

/* FreeCoreData's own: an index of a composite's elements, by their key
   paths. */
- (void)testACompiledIndexOfElementsNamesThemByKeyPath
{
    var model = [self modelAt:@"FCD/CompositeIndexFixture.momd"],
        place = [[model entitiesByName] objectForKey:@"Place"],
        byName = @{};

    for (var index = 0; index < [[place indexes] count]; index++)
        [byName setObject:[place indexes][index] forKey:[[place indexes][index] name]];

    var byPoint = [[byName objectForKey:@"byPoint"] elements],
        byLabel = [[byName objectForKey:@"byLabel"] elements];

    [self assert:[@"location.latitude", @"location.longitude"] equals:[byPoint valueForKey:@"propertyName"]];
    [self assert:CPFetchIndexElementTypeRTree equals:[byPoint[0] collationType]];
    [self assert:@"latitude" equals:[[byPoint[0] property] name]];
    [self assert:CPDoubleAttributeType equals:[[byPoint[1] property] attributeType]];
    [self assert:[@"location.source.label"] equals:[byLabel valueForKey:@"propertyName"]];
    [self assert:@"label" equals:[[byLabel[0] property] name]];
    [self assertFalse:[byLabel[0] isAscending]];
}

@end
