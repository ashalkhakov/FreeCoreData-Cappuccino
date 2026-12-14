@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"

/* The models of a bundle: +mergedModelFromBundles:, its form for a
   store's metadata, and the container that is given only a name.  A
   Cappuccino bundle cannot list its resources, so its Info.plist names
   its models (CPManagedObjectModels).  The bundles are made in the
   temporary directory of FreeCoreData's momc's fixtures and the Notes
   example's model. */

var CDTheMainBundle = nil,
    CDMainBundleOfCappuccino = class_getMethodImplementation(CPBundle.isa, @selector(mainBundle));

/* The main bundle is the one a test says. */
@implementation CPBundle (CDModelBundleTest)

+ (CPBundle)mainBundle
{
    return CDTheMainBundle || CDMainBundleOfCappuccino(self, _cmd);
}

@end

@implementation CDModelBundleTest : OJTestCase
{
    CPString directory;
}

- (Object)fs
{
    return process.mainModule.require("fs");
}

- (void)setUp
{
    directory = [CPTemporaryDirectory() stringByAppendingPathComponent:@"bundles-" + [[CPProcessInfo processInfo] globallyUniqueString]];
    CDTheMainBundle = nil;
}

- (void)tearDown
{
    CDTheMainBundle = nil;
    [self fs].rmSync(directory, { recursive: true, force: true });
}

/* A bundle in the temporary directory: an Info.plist naming the models
   (nil: the key is left out) and the resources copied in. */
- (CPBundle)bundleNamed:(CPString)name listing:(CPArray)listed holding:(CPArray)sources
{
    return [self bundleNamed:name listing:listed mappings:nil holding:sources];
}

/* And its mapping models named (CPMappingModels). */
- (CPBundle)bundleNamed:(CPString)name listing:(CPArray)listed mappings:(CPArray)mappings holding:(CPArray)sources
{
    var fs = [self fs],
        path = directory + @"/" + name,
        plist = @"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<plist version=\"1.0\">\n<dict>\n<key>CPBundleName</key>\n<string>" + name + @"</string>\n";

    fs.mkdirSync(path + @"/Resources", { recursive: true });

    if (listed != nil)
    {
        plist += @"<key>CPManagedObjectModels</key>\n<array>\n";

        for (var index = 0; index < listed.length; index++)
            plist += @"<string>" + listed[index] + @"</string>\n";

        plist += @"</array>\n";
    }

    if (mappings != nil)
    {
        plist += @"<key>CPMappingModels</key>\n<array>\n";

        for (var index = 0; index < mappings.length; index++)
            plist += @"<string>" + mappings[index] + @"</string>\n";

        plist += @"</array>\n";
    }

    fs.writeFileSync(path + @"/Info.plist", plist + @"</dict>\n</plist>\n");

    for (var index = 0; index < sources.length; index++)
        fs.cpSync(process.cwd() + @"/" + sources[index], path + @"/Resources/" + [sources[index] lastPathComponent], { recursive: true });

    return [CPBundle bundleWithPath:path];
}

- (CPBundle)articlesBundle
{
    return [self bundleNamed:@"Articles" listing:[@"MomcFixture.momd"] holding:[@"Tests/Fixtures/FCD/MomcFixture.momd"]];
}

- (CPBundle)notesBundle
{
    return [self bundleNamed:@"Notes" listing:[@"Notes.momd"] holding:[@"Examples/Notes/Resources/Notes.momd"]];
}

- (CPSet)entityNamesOf:(CPManagedObjectModel)model
{
    return [CPSet setWithArray:[[model entitiesByName] allKeys]];
}

/* --- +mergedModelFromBundles: ----------------------------------------- */

- (void)testABundlesModelIsItsCurrentVersion
{
    var model = [CPManagedObjectModel mergedModelFromBundles:[[self articlesBundle]]];

    [self assert:[CPSet setWithArray:[@"Article", @"Author", @"FeaturedArticle"]] equals:[self entityNamesOf:model]];
    /* the second version's own */
    [self assertNotNull:[[[[model entitiesByName] objectForKey:@"Article"] propertiesByName] objectForKey:@"externalID"]];
}

- (void)testTheModelsOfSeveralBundlesAreMerged
{
    var model = [CPManagedObjectModel mergedModelFromBundles:[[self articlesBundle], [self notesBundle]]];

    [self assert:[CPSet setWithArray:[@"Article", @"Author", @"FeaturedArticle", @"Folder", @"Note"]] equals:[self entityNamesOf:model]];
}

- (void)testTheModelsOfOneBundleAreMerged
{
    var bundle = [self bundleNamed:@"Both" listing:[@"MomcFixture.momd", @"Notes.momd"]
                           holding:[@"Tests/Fixtures/FCD/MomcFixture.momd", @"Examples/Notes/Resources/Notes.momd"]],
        model = [CPManagedObjectModel mergedModelFromBundles:[bundle]];

    [self assert:5 equals:[[model entities] count]];
}

- (void)testAModelByItselfIsNamedWithItsExtension
{
    var bundle = [self bundleNamed:@"Single" listing:[@"MomcFixture.mom"] holding:[@"Tests/Fixtures/FCD/MomcFixture.momd/MomcFixture.mom"]],
        model = [CPManagedObjectModel mergedModelFromBundles:[bundle]];

    [self assert:3 equals:[[model entities] count]];
    /* the first version */
    [self assertNull:[[[[model entitiesByName] objectForKey:@"Article"] propertiesByName] objectForKey:@"externalID"]];
}

- (void)testNoBundlesAreTheMainBundle
{
    CDTheMainBundle = [self notesBundle];

    [self assert:[CPSet setWithArray:[@"Folder", @"Note"]] equals:[self entityNamesOf:[CPManagedObjectModel mergedModelFromBundles:nil]]];
}

/* As FreeCoreData's: a model of no entities, not nil. */
- (void)testABundleThatNamesNoModelsGivesAnEmptyModel
{
    var bundle = [self bundleNamed:@"Silent" listing:nil holding:[@"Examples/Notes/Resources/Notes.momd"]],
        model = [CPManagedObjectModel mergedModelFromBundles:[bundle]];

    [self assertNotNull:model];
    [self assert:0 equals:[[model entities] count]];
}

- (void)testAModelNamedAndMissingIsLeftOut
{
    var bundle = [self bundleNamed:@"Holed" listing:[@"Missing.momd", @"Notes.momd"] holding:[@"Examples/Notes/Resources/Notes.momd"]];

    [self assert:[CPSet setWithArray:[@"Folder", @"Note"]] equals:[self entityNamesOf:[CPManagedObjectModel mergedModelFromBundles:[bundle]]]];
}

/* --- +mergedModelFromBundles:forStoreMetadata: ------------------------- */

- (CPDictionary)metadataOfAStoreOfModel:(CPManagedObjectModel)model
{
    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model],
        store = [coordinator addPersistentStoreWithType:CPInMemoryStoreType configuration:nil URL:nil options:nil error:nil];

    [self assertNotNull:store];

    return [store metadata];
}

- (CPManagedObjectModel)firstVersion
{
    return [[CPManagedObjectModel alloc] initWithContentsOfURL:
        [CPURL URLWithString:@"file://" + encodeURI(process.cwd()) + @"/Tests/Fixtures/FCD/MomcFixture.momd/MomcFixture.mom"]];
}

- (void)testTheVersionAStoreWasMadeWithIsFound
{
    var metadata = [self metadataOfAStoreOfModel:[self firstVersion]],
        model = [CPManagedObjectModel mergedModelFromBundles:[[self notesBundle], [self articlesBundle]] forStoreMetadata:metadata];

    [self assertNotNull:model];
    [self assert:3 equals:[[model entities] count]];
    /* not the current version, which mergedModelFromBundles: reads */
    [self assertNull:[[[[model entitiesByName] objectForKey:@"Article"] propertiesByName] objectForKey:@"externalID"]];
    [self assertTrue:[model isConfiguration:nil compatibleWithStoreMetadata:metadata]];
}

- (void)testTheCurrentVersionIsFoundForItsStore
{
    var current = [CPManagedObjectModel mergedModelFromBundles:[[self articlesBundle]]],
        metadata = [self metadataOfAStoreOfModel:current],
        model = [CPManagedObjectModel mergedModelFromBundles:[[self articlesBundle]] forStoreMetadata:metadata];

    [self assertNotNull:[[[[model entitiesByName] objectForKey:@"Article"] propertiesByName] objectForKey:@"externalID"]];
}

- (void)testNoModelForAStoreOfAnother
{
    var metadata = [self metadataOfAStoreOfModel:[self firstVersion]];

    [self assertNull:[CPManagedObjectModel mergedModelFromBundles:[[self notesBundle]] forStoreMetadata:metadata]];
}

- (void)testTheMainBundleIsSearchedForAStoresModel
{
    var metadata = [self metadataOfAStoreOfModel:[self firstVersion]];

    CDTheMainBundle = [self articlesBundle];

    [self assertNotNull:[CPManagedObjectModel mergedModelFromBundles:nil forStoreMetadata:metadata]];
}

/* --- a container given a name ------------------------------------------ */

- (void)testAContainerFindsTheModelOfItsName
{
    CDTheMainBundle = [self bundleNamed:@"Both" listing:[@"MomcFixture.momd", @"Notes.momd"]
                                holding:[@"Tests/Fixtures/FCD/MomcFixture.momd", @"Examples/Notes/Resources/Notes.momd"]];

    var container = [[CPPersistentContainer alloc] initWithName:@"Notes"];

    [self assert:@"Notes" equals:[container name]];
    [self assert:[CPSet setWithArray:[@"Folder", @"Note"]] equals:[self entityNamesOf:[container managedObjectModel]]];
}

- (void)testAContainerFindsItsModelInABundleThatNamesNone
{
    CDTheMainBundle = [self bundleNamed:@"Silent" listing:nil holding:[@"Examples/Notes/Resources/Notes.momd"]];

    [self assert:[CPSet setWithArray:[@"Folder", @"Note"]]
          equals:[self entityNamesOf:[[CPPersistentContainer persistentContainerWithName:@"Notes"] managedObjectModel]]];
}

- (void)testAContainerFindsAModelByItself
{
    CDTheMainBundle = [self bundleNamed:@"Single" listing:[@"MomcFixture.mom"] holding:[@"Tests/Fixtures/FCD/MomcFixture.momd/MomcFixture.mom"]];

    [self assert:3 equals:[[[[CPPersistentContainer alloc] initWithName:@"MomcFixture"] managedObjectModel] entities].length];
}

/* No model of the name: the bundle's models, merged. */
- (void)testAContainerOfAnotherNameHasTheBundlesModels
{
    CDTheMainBundle = [self bundleNamed:@"Both" listing:[@"MomcFixture.momd", @"Notes.momd"]
                                holding:[@"Tests/Fixtures/FCD/MomcFixture.momd", @"Examples/Notes/Resources/Notes.momd"]];

    [self assert:5 equals:[[[[CPPersistentContainer alloc] initWithName:@"Library"] managedObjectModel] entities].length];
}

- (void)testAContainerWithNoModelToFindIsRefused
{
    CDTheMainBundle = [self bundleNamed:@"Empty" listing:nil holding:[]];

    var raised = NO;

    try
    {
        [[CPPersistentContainer alloc] initWithName:@"Notes"];
    }
    catch (exception)
    {
        raised = YES;
    }

    [self assertTrue:raised];
}

/* --- a bundle's mapping models ------------------------------------------ */

- (CPManagedObjectModel)fixtureVersion:(CPString)version
{
    var model = [[CPManagedObjectModel alloc] initWithContentsOfURL:
        [CPURL URLWithString:@"file://" + encodeURI(process.cwd()) + @"/Tests/Fixtures/MappingFixture.momd/" + encodeURIComponent(version) + @".mom"]];

    [self assertNotNull:model];

    return model;
}

/* Xcode's mapping model between the two versions, with the version
   hashes worked out here, as FreeCoreData's mapc writes them: Xcode's own
   are Apple's hashes, which are not FreeCoreData's.  Written into a
   bundle's resources as a keyed archive, which a mapping model is read
   from too. */
- (void)writeMappingModelNamed:(CPString)name intoBundle:(CPBundle)bundle
{
    var mapping = [[CPMappingModel alloc] initWithContentsOfURL:
            [CPURL URLWithString:@"file://" + encodeURI(process.cwd()) + @"/Tests/Fixtures/MappingFixture.cdm"]],
        sourceHashes = [[self fixtureVersion:@"MappingFixture"] entityVersionHashesByName],
        destinationHashes = [[self fixtureVersion:@"MappingFixture 2"] entityVersionHashesByName],
        entityMappings = [mapping entityMappings];

    [self assertNotNull:mapping];

    for (var index = 0; index < entityMappings.length; index++)
    {
        var each = entityMappings[index];

        if ([each sourceEntityName] != nil)
            [each setSourceEntityVersionHash:[sourceHashes objectForKey:[each sourceEntityName]]];

        if ([each destinationEntityName] != nil)
            [each setDestinationEntityVersionHash:[destinationHashes objectForKey:[each destinationEntityName]]];
    }

    [self fs].writeFileSync(directory + @"/" + [[bundle bundlePath] lastPathComponent] + @"/Resources/" + name, [[CPKeyedArchiver archivedDataWithRootObject:mapping] rawString], "utf8");
}

/* Xcode's two versions and the mapping model between them. */
- (CPBundle)mappedBundle
{
    var bundle = [self bundleNamed:@"Mapped" listing:[@"MappingFixture.momd"] mappings:[@"MappingFixture.cdm"]
                           holding:[@"Tests/Fixtures/MappingFixture.momd"]];

    [self writeMappingModelNamed:@"MappingFixture.cdm" intoBundle:bundle];

    return bundle;
}

- (void)testAMappingModelIsFoundForItsTwoModels
{
    var v1 = [self fixtureVersion:@"MappingFixture"],
        v2 = [self fixtureVersion:@"MappingFixture 2"],
        mapping = [CPMappingModel mappingModelFromBundles:[[self notesBundle], [self mappedBundle]] forSourceModel:v1 destinationModel:v2];

    [self assertNotNull:mapping];
    [self assertNotNull:[[mapping entityMappingsByName] objectForKey:@"NoteToNote"]];
    [self assert:3 equals:[[mapping entityMappings] count]];
}

- (void)testNoMappingModelForOtherModels
{
    var v1 = [self fixtureVersion:@"MappingFixture"],
        v2 = [self fixtureVersion:@"MappingFixture 2"],
        bundle = [self mappedBundle];

    /* the other way round */
    [self assertNull:[CPMappingModel mappingModelFromBundles:[bundle] forSourceModel:v2 destinationModel:v1]];
    [self assertNull:[CPMappingModel mappingModelFromBundles:[bundle] forSourceModel:v1 destinationModel:v1]];
    [self assertNull:[CPMappingModel mappingModelFromBundles:[bundle] forSourceModel:[self firstVersion] destinationModel:v2]];
}

/* As in FreeCoreData, where Xcode's mapping model is found on macOS and
   not on GNUstep: a mapping model is told by its version hashes, and what
   Xcode compiled has Apple's. */
- (void)testAMappingModelWithApplesHashesIsNotFound
{
    var bundle = [self bundleNamed:@"Apples" listing:nil mappings:[@"MappingFixture.cdm"] holding:[@"Tests/Fixtures/MappingFixture.cdm"]];

    [self assertNotNull:[[CPMappingModel alloc] initWithContentsOfURL:[CPURL URLWithString:[bundle pathForResource:@"MappingFixture.cdm"]]]];
    [self assertNull:[CPMappingModel mappingModelFromBundles:[bundle]
                                              forSourceModel:[self fixtureVersion:@"MappingFixture"]
                                            destinationModel:[self fixtureVersion:@"MappingFixture 2"]]];
}

- (void)testAMappingModelOneNameNamesIsFound
{
    var fs = [self fs],
        bundle = [self bundleNamed:@"One" listing:nil holding:[]],
        path = directory + @"/One/Info.plist";

    [self writeMappingModelNamed:@"MappingFixture.cdm" intoBundle:bundle];

    fs.writeFileSync(path, fs.readFileSync(path, "utf8").replace("</dict>", "<key>CPMappingModels</key>\n<string>MappingFixture.cdm</string>\n</dict>"));

    [self assertNotNull:[CPMappingModel mappingModelFromBundles:[bundle]
                                                 forSourceModel:[self fixtureVersion:@"MappingFixture"]
                                               destinationModel:[self fixtureVersion:@"MappingFixture 2"]]];
}

/* A mapping model that is there and not named is not found: nothing lists
   a bundle.  One named and missing is passed over. */
- (void)testOnlyTheMappingModelsABundleNamesAreSearched
{
    var v1 = [self fixtureVersion:@"MappingFixture"],
        v2 = [self fixtureVersion:@"MappingFixture 2"],
        silent = [self bundleNamed:@"Silent" listing:nil holding:[]],
        holed = [self bundleNamed:@"Holed" listing:nil mappings:[@"Missing.cdm", @"MappingFixture.cdm"] holding:[]];

    [self writeMappingModelNamed:@"MappingFixture.cdm" intoBundle:silent];
    [self writeMappingModelNamed:@"MappingFixture.cdm" intoBundle:holed];

    [self assertNull:[CPMappingModel mappingModelFromBundles:[silent] forSourceModel:v1 destinationModel:v2]];
    [self assertNotNull:[CPMappingModel mappingModelFromBundles:[holed] forSourceModel:v1 destinationModel:v2]];
}

- (void)testTheMainBundleIsSearchedForAMappingModel
{
    var v1 = [self fixtureVersion:@"MappingFixture"],
        v2 = [self fixtureVersion:@"MappingFixture 2"];

    CDTheMainBundle = [self notesBundle];
    [self assertNull:[CPMappingModel mappingModelFromBundles:nil forSourceModel:v1 destinationModel:v2]];

    CDTheMainBundle = [self mappedBundle];
    [self assertNotNull:[CPMappingModel mappingModelFromBundles:nil forSourceModel:v1 destinationModel:v2]];
}

/* --- automatic migration ------------------------------------------------ */

/* A JSON store of the fixture's first version, closed: a note to keep and
   one to drop, as the mapping model's source expression tells them. */
- (CPURL)storeOfTheFirstFixtureVersion
{
    var url = [CPURL fileURLWithPath:directory + @"/store.json"],
        coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:[self fixtureVersion:@"MappingFixture"]],
        context = [[CPManagedObjectContext alloc] init],
        error = nil;

    [self fs].mkdirSync(directory, { recursive: true });
    [self assertNotNull:[coordinator addPersistentStoreWithType:CDJSONStoreType configuration:nil URL:url options:nil error:@ref(error)] message:[error description]];
    [context setPersistentStoreCoordinator:coordinator];

    var kept = [CPEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:context],
        dropped = [CPEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:context];

    [kept setValue:@"keep me" forKey:@"text"];
    [kept setValue:@"Ada" forKey:@"author"];
    [dropped setValue:@"drop him" forKey:@"text"];
    [dropped setValue:@"Bob" forKey:@"author"];

    [self assertTrue:[context save:@ref(error)] message:[error description]];
    [self assertTrue:[coordinator removePersistentStore:[coordinator persistentStores][0] error:nil]];

    return url;
}

/* The notes of the store, opened with the second version and migrated on
   the way; nil, with the error, when it is refused. */
- (CPArray)notesOfStoreAtURL:(CPURL)url inferring:(BOOL)inferring error:(@ref)error
{
    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:[self fixtureVersion:@"MappingFixture 2"]],
        options = @{ CPMigratePersistentStoresAutomaticallyOption: YES, CPInferMappingModelAutomaticallyOption: inferring },
        context = [[CPManagedObjectContext alloc] init];

    if ([coordinator addPersistentStoreWithType:CDJSONStoreType configuration:nil URL:url options:options error:error] == nil)
        return nil;

    [context setPersistentStoreCoordinator:coordinator];

    var request = [CPFetchRequest fetchRequestWithEntityName:@"Note"];

    [request setSortDescriptors:[[CPSortDescriptor sortDescriptorWithKey:@"text" ascending:YES]]];

    return [context executeFetchRequest:request error:nil];
}

/* The bundle's mapping model is the one a store is migrated with: it
   takes only the notes to keep and puts the author in the writer, which
   an inferred one would not. */
- (void)testAStoreIsMigratedWithTheBundlesMappingModel
{
    var url = [self storeOfTheFirstFixtureVersion],
        error = nil;

    CDTheMainBundle = [self mappedBundle];

    var notes = [self notesOfStoreAtURL:url inferring:NO error:@ref(error)];

    [self assertNotNull:notes message:[error description]];
    [self assert:1 equals:notes.length];
    [self assert:@"keep me" equals:[notes[0] valueForKey:@"text"]];
    [self assert:@"Ada" equals:[notes[0] valueForKey:@"writer"]];
}

/* And before one is inferred. */
- (void)testTheBundlesMappingModelComesBeforeAnInferredOne
{
    var url = [self storeOfTheFirstFixtureVersion];

    CDTheMainBundle = [self mappedBundle];

    var notes = [self notesOfStoreAtURL:url inferring:YES error:nil];

    [self assert:1 equals:notes.length];
    [self assert:@"Ada" equals:[notes[0] valueForKey:@"writer"]];
}

/* Without one in the bundle the mapping model is inferred, which keeps
   every note and knows nothing of a writer; and is missing when it may
   not be inferred. */
- (void)testWithoutABundlesMappingModelOneIsInferred
{
    var url = [self storeOfTheFirstFixtureVersion],
        error = nil;

    CDTheMainBundle = [self bundleNamed:@"Unmapped" listing:[@"MappingFixture.momd"] holding:[@"Tests/Fixtures/MappingFixture.momd"]];
    [self writeMappingModelNamed:@"MappingFixture.cdm" intoBundle:CDTheMainBundle];

    [self assertNull:[self notesOfStoreAtURL:url inferring:NO error:@ref(error)]];
    [self assert:CPMigrationMissingMappingModelError equals:[error code]];

    var notes = [self notesOfStoreAtURL:url inferring:YES error:@ref(error)];

    [self assert:2 equals:notes.length];
    [self assertNull:[notes[0] valueForKey:@"writer"]];
}

/* The model to migrate from is looked for in the bundle first: a store
   that does not keep its model is migrated when the bundle has it, and
   refused when it has not. */
- (void)testTheSourceModelOfAMigrationIsFoundInTheBundle
{
    var url = [self storeOfTheFirstFixtureVersion],
        fs = [self fs],
        path = decodeURIComponent([url path]),
        document = JSON.parse(fs.readFileSync(path, "utf8")),
        error = nil;

    [self assertTrue:typeof document.model === "string" message:@"the document has the model"];
    delete document.model;
    fs.writeFileSync(path, JSON.stringify(document), "utf8");

    CDTheMainBundle = [self notesBundle];
    [self assertNull:[self notesOfStoreAtURL:url inferring:YES error:@ref(error)]];
    [self assert:CPMigrationMissingSourceModelError equals:[error code]];

    CDTheMainBundle = [self mappedBundle];

    var notes = [self notesOfStoreAtURL:url inferring:YES error:@ref(error)];

    [self assertNotNull:notes message:[error description]];
    [self assert:1 equals:notes.length];
    [self assert:@"Ada" equals:[notes[0] valueForKey:@"writer"]];
}

/* The model a store keeps is the one it is migrated from when no bundle
   has it. */
- (void)testTheModelAStoreKeepsIsUsedWhenNoBundleHasIt
{
    var url = [self storeOfTheFirstFixtureVersion];

    CDTheMainBundle = [self notesBundle];

    [self assert:2 equals:[self notesOfStoreAtURL:url inferring:YES error:nil].length];
}

@end
