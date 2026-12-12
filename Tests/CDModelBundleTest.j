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

@end
