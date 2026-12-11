@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"

/* A compiled model is read: Tests/Fixtures/MomcFixture.momd, which
   Scripts/momc-for-cappuccino.sh made of FreeCoreData's
   Tests/MomcFixture.xcdatamodeld with Xcode's momc. */
@implementation CDModelUnarchiverTest : OJTestCase
{
    CPManagedObjectModel model;
}

- (CPURL)fixtureURL
{
    return [CPURL URLWithString:@"file://" + encodeURI(process.cwd()) + @"/Tests/Fixtures/MomcFixture.momd"];
}

- (void)setUp
{
    model = [[CPManagedObjectModel alloc] initWithContentsOfURL:[self fixtureURL]];
}

- (void)testABundlesCurrentVersionIsRead
{
    [self assertNotNull:model];
    [self assertTrue:[model isKindOfClass:[CPManagedObjectModel class]]];
    [self assert:[CPSet setWithArray:[@"Article", @"Author", @"FeaturedArticle"]]
          equals:[CPSet setWithArray:[[model entitiesByName] allKeys]]];
    /* the second version's own */
    [self assertNotNull:[[[[model entitiesByName] objectForKey:@"Article"] propertiesByName] objectForKey:@"externalID"]];
    [self assert:[CPSet setWithObject:@"2"] equals:[model versionIdentifiers]];
}

- (void)testAVersionIsReadByItsOwnURL
{
    var first = [[CPManagedObjectModel alloc] initWithContentsOfURL:
        [CPURL URLWithString:[[self fixtureURL] absoluteString] + @"/MomcFixture.mom"]];

    [self assertNotNull:first];
    [self assert:[CPSet setWithObject:@"1"] equals:[first versionIdentifiers]];
    [self assertNull:[[[[first entitiesByName] objectForKey:@"Article"] propertiesByName] objectForKey:@"externalID"]];
    [self assertNotNull:[[[[first entitiesByName] objectForKey:@"Article"] propertiesByName] objectForKey:@"title"]];
}

- (void)testNothingAtTheURLIsNoModel
{
    [self assertNull:[[CPManagedObjectModel alloc] initWithContentsOfURL:
        [CPURL URLWithString:[[self fixtureURL] absoluteString] + @"/Missing.mom"]]];
}

- (void)testEntitiesAndTheirClasses
{
    var article = [[model entitiesByName] objectForKey:@"Article"],
        featured = [[model entitiesByName] objectForKey:@"FeaturedArticle"];

    [self assert:@"CPManagedObject" equals:[article managedObjectClassName]];
    [self assert:article equals:[featured superentity]];
    [self assert:[featured] equals:[article subentities]];
    [self assert:model equals:[article managedObjectModel]];
    [self assertNotNull:[[featured propertiesByName] objectForKey:@"title"] message:@"an inherited property"];
}

- (void)testAttributes
{
    var attributes = [[[model entitiesByName] objectForKey:@"Article"] attributesByName],
        title = [attributes objectForKey:@"title"],
        wordCount = [attributes objectForKey:@"wordCount"];

    [self assert:CPStringAttributeType equals:[title attributeType]];
    [self assertFalse:[title isOptional]];
    [self assert:@"Untitled" equals:[title defaultValue]];
    [self assert:CPInteger32AttributeType equals:[wordCount attributeType]];
    [self assertTrue:[wordCount isOptional]];
    [self assert:0 equals:[wordCount defaultValue]];
    [self assert:CPDateAttributeType equals:[[attributes objectForKey:@"createdAt"] attributeType]];
    [self assert:CPUUIDAttributeType equals:[[attributes objectForKey:@"externalID"] attributeType]];
    [self assert:CPURIAttributeType equals:[[attributes objectForKey:@"homepage"] attributeType]];
    [self assert:CPTransformableAttributeType equals:[[attributes objectForKey:@"payload"] attributeType]];
    [self assert:@"NSSecureUnarchiveFromData" equals:[[attributes objectForKey:@"payload"] valueTransformerName]];
    [self assert:@"tagline" equals:[[attributes objectForKey:@"subtitle"] renamingIdentifier]];
}

- (void)testADerivedAttributeHasItsExpression
{
    var titleUpper = [[[[model entitiesByName] objectForKey:@"Article"] attributesByName] objectForKey:@"titleUpper"],
        nameCopy = [[[[model entitiesByName] objectForKey:@"Author"] attributesByName] objectForKey:@"nameCopy"];

    [self assertTrue:[titleUpper isKindOfClass:[CPDerivedAttributeDescription class]]];
    [self assert:CPFunctionExpressionType equals:[[titleUpper derivationExpression] expressionType]];
    [self assert:@"uppercase:" equals:[[titleUpper derivationExpression] function]];
    [self assert:@"title" equals:[[[titleUpper derivationExpression] arguments][0] keyPath]];
    [self assert:CPKeyPathExpressionType equals:[[nameCopy derivationExpression] expressionType]];
    [self assert:@"name" equals:[[nameCopy derivationExpression] keyPath]];
}

- (void)testRelationships
{
    var author = [[[[model entitiesByName] objectForKey:@"Article"] relationshipsByName] objectForKey:@"author"],
        articles = [[[[model entitiesByName] objectForKey:@"Author"] relationshipsByName] objectForKey:@"articles"];

    [self assert:[[model entitiesByName] objectForKey:@"Author"] equals:[author destinationEntity]];
    [self assert:articles equals:[author inverseRelationship]];
    [self assert:author equals:[articles inverseRelationship]];
    [self assertFalse:[author isToMany]];
    [self assertTrue:[articles isToMany]];
    [self assertTrue:[articles isOrdered]];
    [self assert:CPNullifyDeleteRule equals:[author deleteRule]];
    [self assert:CPCascadeDeleteRule equals:[articles deleteRule]];
    [self assert:@"writer" equals:[author renamingIdentifier]];
}

- (void)testIndexes
{
    var article = [[model entitiesByName] objectForKey:@"Article"],
        byName = {},
        indexes = [article indexes];

    for (var index = 0; index < indexes.length; index++)
        byName[[indexes[index] name]] = indexes[index];

    [self assertNotNull:byName["byTitle"]];
    [self assertNotNull:byName["byAuthorNewest"]];

    var elements = [byName["byAuthorNewest"] elements];

    [self assert:2 equals:[elements count]];
    [self assert:@"author" equals:[[elements[0] property] name]];
    [self assertTrue:[elements[0] isAscending]];
    [self assert:@"createdAt" equals:[[elements[1] property] name]];
    [self assertFalse:[elements[1] isAscending]];
    [self assertNotNull:[byName["byAuthorNewest"] partialIndexPredicate]];
}

- (void)testConfigurationsAndFetchRequestTemplates
{
    [self assert:[@"Publishing"] equals:[model configurations]];
    [self assert:3 equals:[[model entitiesForConfiguration:@"Publishing"] count]];

    var template = [model fetchRequestTemplateForName:@"LongArticles"];

    [self assertNotNull:template];
    [self assert:[[model entitiesByName] objectForKey:@"Article"] equals:[template entity]];
    [self assertTrue:[[template predicate] evaluateWithObject:@{ @"wordCount": 101 }]];
    [self assertFalse:[[template predicate] evaluateWithObject:@{ @"wordCount": 100 }]];
}

/* The model serves a store: objects are made, saved and fetched with its
   fetch request, and its derived attributes are derived. */
- (void)testTheModelServesAStore
{
    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model],
        error = nil;

    [self assertNotNull:[coordinator addPersistentStoreWithType:CPInMemoryStoreType configuration:nil URL:nil options:nil error:@ref(error)]
                message:[error description]];

    var context = [[CPManagedObjectContext alloc] init];

    [context setPersistentStoreCoordinator:coordinator];

    var author = [CPEntityDescription insertNewObjectForEntityForName:@"Author" inManagedObjectContext:context],
        short = [CPEntityDescription insertNewObjectForEntityForName:@"Article" inManagedObjectContext:context],
        long = [CPEntityDescription insertNewObjectForEntityForName:@"FeaturedArticle" inManagedObjectContext:context];

    [author setValue:@"Ada" forKey:@"name"];
    [self assert:@"Untitled" equals:[short valueForKey:@"title"]];
    [long setValue:@"Engines" forKey:@"title"];
    [long setValue:500 forKey:@"wordCount"];
    [[author mutableOrderedSetValueForKey:@"articles"] addObject:short];
    [[author mutableOrderedSetValueForKey:@"articles"] addObject:long];

    [self assertTrue:[context save:@ref(error)] message:[error description]];

    var reading = [[CPManagedObjectContext alloc] init];

    [reading setPersistentStoreCoordinator:coordinator];

    var found = [reading executeFetchRequest:[model fetchRequestTemplateForName:@"LongArticles"] error:@ref(error)];

    [self assert:1 equals:[found count]];
    [self assert:@"ENGINES" equals:[found[0] valueForKey:@"titleUpper"]];
    [self assert:@"Ada" equals:[[found[0] valueForKey:@"author"] valueForKey:@"nameCopy"]];
    [self assert:[@"Untitled", @"Engines"] equals:[[[[found[0] valueForKey:@"author"] valueForKey:@"articles"] array] valueForKey:@"title"]];
}

@end
