@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"
@import "VersioningTestModels.j"

// Translated from FreeCoreData's Tests/MappingModelTests.m (MappingModelTest).
/* MappingModelTests - inferred mapping model tests. */



/* A folder of notes: Folder(made) <-> Note(touched, folder); renamed,
   Box(made) <-> Note(edited, box), each renaming identifier the old name. */
function RenamingTestAttribute(name, was)
{
    var a = [[CPAttributeDescription alloc] init];
    [a setName:name];
    [a setAttributeType:CPStringAttributeType];
    [a setOptional:YES];
    if (was != nil)
        [a setRenamingIdentifier:was];
    return a;
}

function RenamingTestModel(renamed)
{
    var note = [[CPEntityDescription alloc] init];
    var folder = [[CPEntityDescription alloc] init];
    var inFolder = [[CPRelationshipDescription alloc] init];
    var notes = [[CPRelationshipDescription alloc] init];

    [note setName:@"Note"];
    [note setManagedObjectClassName:@"CPManagedObject"];
    [folder setName:renamed ? @"Box" : @"Folder"];
    [folder setManagedObjectClassName:@"CPManagedObject"];
    if (renamed)
        [folder setRenamingIdentifier:@"Folder"];
    [inFolder setName:renamed ? @"box" : @"folder"];
    if (renamed)
        [inFolder setRenamingIdentifier:@"folder"];
    [inFolder setDestinationEntity:folder];
    [inFolder setMinCount:0];
    [inFolder setMaxCount:1];
    [inFolder setOptional:YES];
    [notes setName:@"notes"];
    [notes setDestinationEntity:note];
    [notes setMinCount:0];
    [notes setMaxCount:0];
    [notes setOptional:YES];
    [inFolder setInverseRelationship:notes];
    [notes setInverseRelationship:inFolder];
    [note setProperties:[CPArray arrayWithObjects:RenamingTestAttribute(renamed ? @"edited" : @"touched", renamed ? @"touched" : nil),
                                                  RenamingTestAttribute(@"text", nil), inFolder, nil]];
    [folder setProperties:[CPArray arrayWithObjects:RenamingTestAttribute(@"made", nil), notes, nil]];

    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:[CPArray arrayWithObjects:note, folder, nil]];
    return model;
}

/* Hand-translated: FETCH(FUNCTION($manager,
   'fetchRequestForSourceEntityNamed:predicateString:', entity, predicate),
   FUNCTION($manager, 'sourceContext'), NO), built. */
function CDTestSourceExpression(entityName, predicateString)
{
    var manager = [CPExpression expressionForVariable:@"manager"];

    return [CPFetchRequestExpression
        expressionForFetch:[CPExpression expressionForFunction:manager
                                                  selectorName:@"fetchRequestForSourceEntityNamed:predicateString:"
                                                     arguments:[[CPExpression expressionForConstantValue:entityName],
                                                                [CPExpression expressionForConstantValue:predicateString]]]
                   context:[CPExpression expressionForFunction:manager selectorName:@"sourceContext" arguments:[]]
                 countOnly:NO];
}

@implementation MappingModelTest : OJTestCase

- (void)testInferredMappingModel
{
    var error = nil;
    var mapping = [CPMappingModel
        inferredMappingModelForSourceModel:VersioningTestModelV1()
                          destinationModel:VersioningTestModelV2()
                                     error:@ref(error)];
    [self assertNotNull:mapping];

    var byName = [mapping entityMappingsByName];
    [self assert:2 equals:[[mapping entityMappings] count]];

    var employee = [byName objectForKey:@"IEM_Transform_Employee"];
    [self assertNotNull:employee];
    [self assert:CPTransformEntityMappingType equals:[employee mappingType]];
    /* Every destination attribute gets a mapping: name, salary and title. */
    [self assert:3 equals:[[employee attributeMappings] count]];
    [self assert:1 equals:[[employee relationshipMappings] count]];

    var department = [byName objectForKey:@"IEM_Copy_Department"];
    [self assertNotNull:department];
    [self assert:CPCopyEntityMappingType equals:[department mappingType]];
}

/* A mapping model is a keyed archive of its entity mappings, their
   property mappings and the expressions in them - the shape Core Data
   writes, down to the keys, so that what one framework writes the other
   reads.  (What Xcode's own compiler puts in a .cdm is not checked here:
   a mapping model can only be authored in its editor.) */
- (void)testAMappingModelRoundTripsThroughAnArchive
{
    var textMapping = [[CPPropertyMapping alloc] init];
    [textMapping setName:@"text"];
    [textMapping setValueExpression:[CPExpression expressionWithFormat:@"$source.text"]];

    var notes = [[CPEntityMapping alloc] init];
    [notes setName:@"KeepSome"];
    [notes setMappingType:CPTransformEntityMappingType];
    [notes setSourceEntityName:@"Note"];
    [notes setDestinationEntityName:@"Note"];
    [notes setAttributeMappings:[CPArray arrayWithObject:textMapping]];
    [notes setSourceExpression:CDTestSourceExpression(@"Note", @"TRUEPREDICATE")];

    var mapping = [[CPMappingModel alloc] init];
    [mapping setEntityMappings:[CPArray arrayWithObject:notes]];

    var archive = [CPKeyedArchiver archivedDataWithRootObject:mapping];
    var read = [CPKeyedUnarchiver unarchiveObjectWithData:archive];

    [self assert:1 equals:[[read entityMappings] count]];

    var readNotes = [[read entityMappings] lastObject];

    [self assert:@"KeepSome" equals:[readNotes name]];
    [self assert:CPTransformEntityMappingType equals:[readNotes mappingType]];
    [self assert:@"Note" equals:[readNotes sourceEntityName]];
    var readType = [[readNotes sourceExpression] expressionType];

    [self assert:CPFetchRequestExpressionType equals:readType];
    [self assert:@"text" equals:[[[readNotes attributeMappings] lastObject] name]];
}

/* The mapping model in the bundle was authored in Xcode's editor and
   compiled with its mapc: MappingFixture.xcdatamodeld's two versions, and
   between them a NoteToNote mapping whose source expression fetches only
   the notes whose text begins with "keep", an attribute mapping that puts
   the old author in the new writer, relationship mappings that go through
   the migration manager, and an Add mapping for an entity that is new in
   the second version.

   So this is the whole of it: a mapping model this port never wrote,
   read and then followed. */
/* Hand-translated: Tests/Fixtures has them, compiled. */
- fixtureURLNamed:name
{
    return [CPURL URLWithString:@"file://" + encodeURI(process.cwd()) + @"/Tests/Fixtures/" + encodeURIComponent(name)];
}

- fixtureModelNamed:version
{
    var model = [[CPManagedObjectModel alloc] initWithContentsOfURL:
        [CPURL URLWithString:[[self fixtureURLNamed:@"MappingFixture.momd"] absoluteString] + @"/" + encodeURIComponent(version) + @".mom"]];

    [self assertNotNull:model];
    return model;
}

/* And the same mapping model compiled here rather than by Xcode: the
   source says which entity maps to which, the predicate that narrows a
   mapping, and the one value expression written by hand; everything else -
   the kind of each mapping, the version hashes, the expressions nobody
   wrote - is worked out from the two models.  The two compilers should
   agree, so the test is run twice over the same assertions.

   Only where the source is at hand: Xcode's build compiles it rather than
   copying it, so on macOS the bundle holds the compiled one alone. */
- fixtureMappingCompiledHere
{
    var bundle = [CPBundle bundleForClass:[self class]];
    var source = [[bundle resourcePath]
        stringByAppendingPathComponent:@"MappingFixture.xcmappingmodel"];

    if (![[CPFileManager defaultManager] fileExistsAtPath:source])
        return nil;

    var error = nil;
    var mapping = [CDMappingCompiler
        mappingModelAtPath:source
               sourceModel:[self fixtureModelNamed:@"MappingFixture"]
          destinationModel:[self fixtureModelNamed:@"MappingFixture 2"]
                     error:@ref(error)];

    [self assertNotNull:mapping];
    return mapping;
}

/* The store's UUID in a mapping model's source, from its databaseInfo. */
function storeUUIDOf(xml)
{
    var open = xml.indexOf("<UUID>"), close = xml.indexOf("</UUID>");
    if (open === -1 || close === -1) return nil;
    return xml.substring(open + 6, close);
}

/* A file written over is the same store: its UUID is kept, so writing a
   mapping again changes the text only where the mapping changed.  A new
   file gets a UUID of its own. */
- (void)later_testWritingOverAMappingModelKeepsItsStoresUUID
{
    var bundle = [CPBundle bundleForClass:[self class]];
    var original = [[CPMappingModel alloc] initWithContentsOfURL:
        [self fixtureURLNamed:@"MappingFixture.cdm"]];
    var previous = @"<?xml version=\"1.0\" standalone=\"yes\"?>\n<database>\n    <databaseInfo>\n        <version>134481920</version>\n        <UUID>A7AD122D-B3BC-4324-9174-191FA314DAE9</UUID>\n    </databaseInfo>\n</database>\n";
    var error = nil;
    var over = [CDMappingSerializer xcmappingXMLForMappingModel:original
                                                      sourceModelPath:@"A.xcdatamodel"
                                                 destinationModelPath:@"B.xcdatamodel"
                                                        overXMLString:previous
                                                                error:@ref(error)];
    [self assert:@"A7AD122D-B3BC-4324-9174-191FA314DAE9" equals:storeUUIDOf(over)];
    var fresh = [CDMappingSerializer xcmappingXMLForMappingModel:original
                                                       sourceModelPath:@"A.xcdatamodel"
                                                  destinationModelPath:@"B.xcdatamodel"
                                                                 error:@ref(error)];
    [self assert:36 equals:storeUUIDOf(fresh).length];
    [self assert:@"A7AD122D-B3BC-4324-9174-191FA314DAE9" notEqual:storeUUIDOf(fresh)];
}

/* Written back out as a mapping model's source and compiled again: what
   an author chose survives the trip - which entity maps to which, the
   predicate that narrows one, and the one expression written by hand -
   and what the compiler works out for itself is worked out again.
   (Xcode's editor opens such a file: that is what the source form is
   for.) */
- (void)later_testAMappingModelWrittenHereCompilesBackToWhatItWas
{
    var bundle = [CPBundle bundleForClass:[self class]];
    var original = [[CPMappingModel alloc] initWithContentsOfURL:
        [self fixtureURLNamed:@"MappingFixture.cdm"]];

    [self assertNotNull:original];

    var directory = [CPTemporaryDirectory() stringByAppendingPathComponent:
        [[CPProcessInfo processInfo] globallyUniqueString]];
    var source = [directory stringByAppendingPathComponent:@"Written.xcmappingmodel"];
    var error = nil;

    [self assertTrue:[CDMappingSerializer writeMappingModel:original
                                                  toPath:source
                                         sourceModelPath:@"MappingFixture.xcdatamodeld/MappingFixture.xcdatamodel"
                                    destinationModelPath:@"MappingFixture.xcdatamodeld/MappingFixture 2.xcdatamodel"
                                                   error:@ref(error)]];

    var again = [CDMappingCompiler
        mappingModelAtPath:source
               sourceModel:[self fixtureModelNamed:@"MappingFixture"]
          destinationModel:[self fixtureModelNamed:@"MappingFixture 2"]
                     error:@ref(error)];

    [self assertNotNull:again];
    [self assert:[[original entityMappings] count] equals:[[again entityMappings] count]];

    var byName = [again entityMappingsByName];

    for (var was of CDEach([original entityMappings])) {
        var is = [byName objectForKey:[was name]];

        [self assertNotNull:is];
        [self assert:[was mappingType] equals:[is mappingType]];
        [self assert:[was sourceEntityName] equals:[is sourceEntityName]];
        [self assert:[was destinationEntityName] equals:[is destinationEntityName]];
        [self assert:[[was attributeMappings] count] equals:[[is attributeMappings] count]];
        [self assert:[[was relationshipMappings] count] equals:[[is relationshipMappings] count]];
    }

    /* The predicate an author wrote is the one thing a source file keeps
       that nothing else could put back. */
    var fetch = [[byName objectForKey:@"NoteToNote"] sourceExpression];
    var request = [fetch requestExpression];

    [self assert:@"text BEGINSWITH \"keep\"" equals:[[[request arguments] lastObject] constantValue]];

    /* And it still migrates the same way. */
    [self migrateWithMappingModel:again];

    [[CPFileManager defaultManager] removeItemAtPath:directory error:nil];
}

/* What Xcode's inspector lets an author set, beyond expressions: a mapping's
   own name and policy class, user info on a mapping and on its properties,
   and the key path and mapping a relationship is filled through.  Each
   survives a write and a compile, and the relationship is filled through
   the renamed mapping. */
- (void)later_testWhatTheInspectorSetsSurvivesAWrite
{
    var bundle = [CPBundle bundleForClass:[self class]];
    var original = [[CPMappingModel alloc] initWithContentsOfURL:
        [self fixtureURLNamed:@"MappingFixture.cdm"]];
    var tags = [[original entityMappingsByName] objectForKey:@"TagToTag"];
    var notes = [[original entityMappingsByName] objectForKey:@"NoteToNote"];

    [self assertNotNull:tags];
    [self assertNotNull:notes];

    [tags setName:@"CarryTags"];
    [tags setEntityMigrationPolicyClassName:@"CPEntityMigrationPolicy"];
    [tags setUserInfo:@{ @"why": @"renamed" }];

    for (var property of CDEach([notes relationshipMappings]))
        if ([[property name] isEqualToString:@"tags"]) {
            [property setValueExpression:[CDMappingCompiler valueExpressionForRelationshipKeyPath:@"tags"
                                                                                   throughMapping:@"CarryTags"]];
            [property setUserInfo:@{ @"note": @"through CarryTags" }];
        }

    var directory = [CPTemporaryDirectory() stringByAppendingPathComponent:
        [[CPProcessInfo processInfo] globallyUniqueString]];
    var source = [directory stringByAppendingPathComponent:@"Inspected.xcmappingmodel"];
    var error = nil;

    [self assertTrue:[CDMappingSerializer writeMappingModel:original
                                                  toPath:source
                                         sourceModelPath:@"MappingFixture.xcdatamodeld/MappingFixture.xcdatamodel"
                                    destinationModelPath:@"MappingFixture.xcdatamodeld/MappingFixture 2.xcdatamodel"
                                                   error:@ref(error)]];

    var again = [CDMappingCompiler
        mappingModelAtPath:source
               sourceModel:[self fixtureModelNamed:@"MappingFixture"]
          destinationModel:[self fixtureModelNamed:@"MappingFixture 2"]
                     error:@ref(error)];

    [self assertNotNull:again];

    var carried = [[again entityMappingsByName] objectForKey:@"CarryTags"];

    [self assertNotNull:carried message:@"the mapping keeps its name"];
    [self assert:@"CPEntityMigrationPolicy" equals:[carried entityMigrationPolicyClassName]];
    [self assert:@{ @"why": @"renamed" } equals:[carried userInfo]];

    var filled = nil;

    for (var property of CDEach([[[again entityMappingsByName] objectForKey:@"NoteToNote"] relationshipMappings]))
        if ([[property name] isEqualToString:@"tags"]) filled = property;

    var mappingName = nil, keyPath = nil;

    [self assertTrue:[CDMappingSerializer relationshipExpression:[filled valueExpression]
                                                  mappingName:@ref(mappingName)
                                                      keyPath:@ref(keyPath)]];
    [self assert:@"CarryTags" equals:mappingName];
    [self assert:@"tags" equals:keyPath];
    [self assert:@{ @"note": @"through CarryTags" } equals:[filled userInfo]];

    /* And the notes still arrive with their tags. */
    [self migrateWithMappingModel:again];

    [[CPFileManager defaultManager] removeItemAtPath:directory error:nil];
}

/* A new mapping model starts where Xcode's does: one mapping per
   destination entity, under the names Xcode gives them, of the types that
   follow, with a row for every destination property - and none for the
   entity the new version dropped.  Written and compiled, the rows are
   filled from their names. */
- (void)later_testANewMappingModelStartsWhereXcodesDoes
{
    var bundle = [CPBundle bundleForClass:[self class]];
    var xcodes = [[CPMappingModel alloc] initWithContentsOfURL:
        [self fixtureURLNamed:@"MappingFixture.cdm"]];
    var source = [self fixtureModelNamed:@"MappingFixture"];
    var destination = [self fixtureModelNamed:@"MappingFixture 2"];
    var started = [CDMappingCompiler startingMappingModelFromSourceModel:source
                                                                   toDestinationModel:destination];

    [self assert:[[[[xcodes entityMappingsByName] allKeys] sortedArrayUsingSelector:@selector(compare:)]
                              componentsJoinedByString:@","] equals:[[[[started entityMappingsByName] allKeys] sortedArrayUsingSelector:@selector(compare:)]
                              componentsJoinedByString:@","] message:@"the mappings Xcode starts with, and no mapping for Obsolete"];

    for (var theirs of CDEach([xcodes entityMappings])) {
        var ours = [[started entityMappingsByName] objectForKey:[theirs name]];

        [self assert:[theirs mappingType] equals:[ours mappingType]];
        [self assert:[[theirs attributeMappings] count] equals:[[ours attributeMappings] count]];
        [self assert:[[theirs relationshipMappings] count] equals:[[ours relationshipMappings] count]];
        [self assert:[theirs sourceExpression] == nil equals:[ours sourceExpression] == nil];
    }

    var directory = [CPTemporaryDirectory() stringByAppendingPathComponent:
        [[CPProcessInfo processInfo] globallyUniqueString]];
    var path = [directory stringByAppendingPathComponent:@"Started.xcmappingmodel"];
    var error = nil;

    [self assertTrue:[CDMappingSerializer writeMappingModel:started
                                                  toPath:path
                                         sourceModelPath:@"MappingFixture.xcdatamodeld/MappingFixture.xcdatamodel"
                                    destinationModelPath:@"MappingFixture.xcdatamodeld/MappingFixture 2.xcdatamodel"
                                                   error:@ref(error)]];

    var compiled = [CDMappingCompiler mappingModelAtPath:path
                                                         sourceModel:source
                                                    destinationModel:destination
                                                               error:@ref(error)];
    var notes = [[compiled entityMappingsByName] objectForKey:@"NoteToNote"];
    var filled = [CPMutableDictionary dictionary];
    var tags = nil;

    for (var property of CDEach([[notes attributeMappings] arrayByAddingObjectsFromArray:[notes relationshipMappings]])) {
        [filled setObject:[[property valueExpression] description] || @"" forKey:[property name]];
        if ([[property name] isEqualToString:@"tags"]) tags = [property valueExpression];
    }

    [self assert:@"$source.text" equals:[filled objectForKey:@"text"]];
    [self assert:@"" equals:[filled objectForKey:@"writer"] message:@"nothing in the source is called writer"];

    var through = nil, keyPath = nil;

    [self assertTrue:[CDMappingSerializer relationshipExpression:tags mappingName:@ref(through) keyPath:@ref(keyPath)]];
    [self assert:@"TagToTag" equals:through];
    [self assert:@"tags" equals:keyPath];

    [[CPFileManager defaultManager] removeItemAtPath:directory error:nil];
}

/* A renaming identifier says what an entity or property was called. */
- (void)later_testANewMappingModelFollowsRenamingIdentifiers
{
    var source = [[CPManagedObjectModel alloc] init];
    var person = [[CPEntityDescription alloc] init];
    var fullName = [[CPAttributeDescription alloc] init];

    [person setName:@"Person"];
    [fullName setName:@"fullName"];
    [fullName setAttributeType:CPStringAttributeType];
    [person setProperties:@[ fullName ]];
    [source setEntities:@[ person ]];

    var destination = [[CPManagedObjectModel alloc] init];
    var human = [[CPEntityDescription alloc] init];
    var name = [[CPAttributeDescription alloc] init];

    [human setName:@"Human"];
    [human setRenamingIdentifier:@"Person"];
    [name setName:@"name"];
    [name setRenamingIdentifier:@"fullName"];
    [name setAttributeType:CPStringAttributeType];
    [human setProperties:@[ name ]];
    [destination setEntities:@[ human ]];

    var started = [CDMappingCompiler startingMappingModelFromSourceModel:source
                                                                   toDestinationModel:destination];
    var mapping = [[started entityMappingsByName] objectForKey:@"PersonToHuman"];

    [self assertNotNull:mapping];
    [self assert:CPTransformEntityMappingType equals:[mapping mappingType]];
    [self assert:@"$source.fullName" equals:[[[[mapping attributeMappings] firstObject] valueExpression] description]];
}

/* A model is recorded by its path in the project, as Xcode records it,
   and outside a project by its path from the nearest directory holding
   both files. */
- (void)later_testAModelIsRecordedByItsPathInTheProject
{
    var files = [CPFileManager defaultManager];
    var root = [CPTemporaryDirectory() stringByAppendingPathComponent:
        [[CPProcessInfo processInfo] globallyUniqueString]];
    var model = [root stringByAppendingPathComponent:@"App/Model.xcdatamodeld/Model 2.xcdatamodel"];
    var mapping = [root stringByAppendingPathComponent:@"App/Mappings/V1toV2.xcmappingmodel"];

    [files createDirectoryAtPath:model withIntermediateDirectories:YES attributes:nil error:nil];
    [files createDirectoryAtPath:[mapping stringByDeletingLastPathComponent]
     withIntermediateDirectories:YES attributes:nil error:nil];

    [self assert:@"Model.xcdatamodeld/Model 2.xcdatamodel" equals:[CDMappingSerializer recordedPathOfModelAtPath:model forMappingModelAtPath:mapping]];

    [files createDirectoryAtPath:[root stringByAppendingPathComponent:@"App.xcodeproj"]
     withIntermediateDirectories:YES attributes:nil error:nil];

    [self assert:@"App/Model.xcdatamodeld/Model 2.xcdatamodel" equals:[CDMappingSerializer recordedPathOfModelAtPath:model forMappingModelAtPath:mapping]];

    [files removeItemAtPath:root error:nil];
}

/* An expression's structure, printed the same on both platforms: a
   variable as $name, a constant as its value, a function call as
   operand.function(arguments). */
function MBExpressionShape(expression)
{
    if (expression == nil) return @"nil";
    switch ([expression expressionType]) {
        case CPVariableExpressionType:
            return [@"$" stringByAppendingString:[expression variable]];
        case CPConstantValueExpressionType:
            return [[expression constantValue] description];
        case CPFunctionExpressionType: {
            var arguments = [CPMutableArray array];
            for (var argument of CDEach([expression arguments]))
                [arguments addObject:MBExpressionShape(argument)];
            return [CPString stringWithFormat:@"%@.%@(%@)", MBExpressionShape([expression operand]),
                    [expression function], [arguments componentsJoinedByString:@", "]];
        }
        default:
            return [expression description];
    }
}

/* An inferred mapping fills every property as Apple's does: an attribute
   the source has is read from it by valueForKey:, a new one is left to
   its default, and every relationship the source has goes through the
   manager by the source relationship's name. */
- (void)testAnInferredMappingFillsEveryPropertyAsApplesDoes
{
    var error = nil;
    var inferred = [CPMappingModel
        inferredMappingModelForSourceModel:[self fixtureModelNamed:@"MappingFixture"]
                          destinationModel:[self fixtureModelNamed:@"MappingFixture 2"]
                                     error:@ref(error)];

    [self assertNotNull:inferred];

    var shapes = [CPMutableDictionary dictionary];

    for (var mapping of CDEach([inferred entityMappings]))
        for (var property of CDEach([[mapping attributeMappings] arrayByAddingObjectsFromArray:
                                                [mapping relationshipMappings] || @[]]))
            [shapes setObject:MBExpressionShape([property valueExpression])
                       forKey:[CPString stringWithFormat:@"%@.%@", [mapping name], [property name]]];

    [self assert:@"$source.valueForKey:(text)" equals:[shapes objectForKey:@"IEM_Transform_Note.text"]];
    [self assert:@"nil" equals:[shapes objectForKey:@"IEM_Transform_Note.writer"] message:@"new: left to its default"];
    [self assert:@"$manager.destinationInstancesForSourceRelationshipNamed:sourceInstances:(tags, $source.valueForKey:(tags))" equals:[shapes objectForKey:@"IEM_Transform_Note.tags"]];
    [self assert:@"$source.valueForKey:(label)" equals:[shapes objectForKey:@"IEM_Copy_Tag.label"]];
    [self assert:@"$manager.destinationInstancesForSourceRelationshipNamed:sourceInstances:(notes, $source.valueForKey:(notes))" equals:[shapes objectForKey:@"IEM_Copy_Tag.notes"]];
}

- (void)later_testTheMappingModelCompiledHereIsTheOneXcodeCompiled
{
    var ours = [self fixtureMappingCompiledHere];

    if (ours == nil) return;

    var bundle = [CPBundle bundleForClass:[self class]];
    var theirs = [[CPMappingModel alloc] initWithContentsOfURL:
        [self fixtureURLNamed:@"MappingFixture.cdm"]];

    [self assertNotNull:theirs];
    [self assert:[[theirs entityMappings] count] equals:[[ours entityMappings] count]];

    var oursByName = [ours entityMappingsByName];
    var theirsByName = [theirs entityMappingsByName];

    [self assert:[[[theirsByName allKeys] sortedArrayUsingSelector:@selector(compare:)]
                             componentsJoinedByString:@","] equals:[[[oursByName allKeys] sortedArrayUsingSelector:@selector(compare:)]
                             componentsJoinedByString:@","] message:@"the same mappings, under the same names"];

    for (var name of CDEach(oursByName)) {
        var mine = [oursByName objectForKey:name];
        var theirMapping = [theirsByName objectForKey:name];

        [self assert:[theirMapping mappingType] equals:[mine mappingType]];
        [self assert:[theirMapping sourceEntityName] equals:[mine sourceEntityName]];
        [self assert:[theirMapping destinationEntityName] equals:[mine destinationEntityName]];
        [self assert:[[theirMapping attributeMappings] count] equals:[[mine attributeMappings] count]];
        [self assert:[[theirMapping relationshipMappings] count] equals:[[mine relationshipMappings] count]];
        [self assert:[theirMapping sourceExpression] == nil equals:[mine sourceExpression] == nil];

        /* User info, set in Xcode's inspector, on the mapping and on each
           property mapping alike. */
        [self assert:[theirMapping userInfo] equals:[mine userInfo]];
        for (var key of CDEach(@[ @"attributeMappings", @"relationshipMappings" ]))
            for (var property of CDEach([theirMapping valueForKey:key])) {
                var matching = nil;

                for (var candidate of CDEach([mine valueForKey:key]))
                    if ([[candidate name] isEqualToString:[property name]]) matching = candidate;
                [self assert:[property userInfo] equals:[matching userInfo]];
            }
    }

    /* The fixture has some, so the comparison above is not of nothing. */
    [self assert:@{ @"testkey": @"testvalue" } equals:[[theirsByName objectForKey:@"Fresh"] userInfo]];
}

- (void)testAMappingModelMadeInXcodeIsReadAndFollowed
{
    var bundle = [CPBundle bundleForClass:[self class]];
    var cdm = [self fixtureURLNamed:@"MappingFixture.cdm"];

    [self assertNotNull:cdm message:@"MappingFixture.cdm missing from the test bundle"];
    [self migrateWithMappingModel:[[CPMappingModel alloc] initWithContentsOfURL:cdm]];
}

/* The same migration, driven by the mapping model this project compiled. */
- (void)later_testAMappingModelCompiledHereIsFollowedTheSameWay
{
    var ours = [self fixtureMappingCompiledHere];

    if (ours != nil)
        [self migrateWithMappingModel:ours];
}

- (void)migrateWithMappingModel:mapping
{
    var error = nil;

    [self assertNotNull:mapping message:@"a mapping model to migrate with"];
    [self assert:3 equals:[[mapping entityMappings] count]];

    var notes = [[mapping entityMappingsByName] objectForKey:@"NoteToNote"];

    [self assertNotNull:notes];
    [self assert:CPTransformEntityMappingType equals:[notes mappingType]];
    [self assertNotNull:[notes sourceExpression] message:@"the mapping says what to fetch"];

    /* An attribute that changed its name, and one entity added whole. */
    var byDestination = [CPMutableDictionary dictionary];

    for (var property of CDEach([notes attributeMappings]))
        [byDestination setObject:property forKey:[property name]];

    [self assertNotNull:[byDestination objectForKey:@"writer"]];
    [self assertNotNull:[[byDestination objectForKey:@"writer"] valueExpression]];
    [self assert:CPAddEntityMappingType equals:[[[mapping entityMappingsByName] objectForKey:@"Fresh"] mappingType]];

    /* Now migrate a store with it. */
    var v1 = [self fixtureModelNamed:@"MappingFixture"];
    var v2 = [self fixtureModelNamed:@"MappingFixture 2"];
    var directory = [CPTemporaryDirectory() stringByAppendingPathComponent:
        [[CPProcessInfo processInfo] globallyUniqueString]];

    [[CPFileManager defaultManager] createDirectoryAtPath:directory
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:nil];

    var sourceURL = [CPURL fileURLWithPath:
        [directory stringByAppendingPathComponent:@"source.sqlite"]];
    var sourcePSC = [[CPPersistentStoreCoordinator alloc]
                                                  initWithManagedObjectModel:v1];

    [self assertNotNull:[sourcePSC addPersistentStoreWithType:CDJSONStoreType configuration:nil
                                                      URL:sourceURL options:nil error:@ref(error)]];

    var sourceCtx = [[CPManagedObjectContext alloc] init];
    [sourceCtx setPersistentStoreCoordinator:sourcePSC];

    var red = [CPEntityDescription insertNewObjectForEntityForName:@"Tag"
                                                        inManagedObjectContext:sourceCtx];
    [red setValue:@"red" forKey:@"label"];

    var kept = [CPEntityDescription insertNewObjectForEntityForName:@"Note"
                                                         inManagedObjectContext:sourceCtx];
    [kept setValue:@"keep me" forKey:@"text"];
    [kept setValue:@"Ada" forKey:@"author"];
    [[kept mutableSetValueForKey:@"tags"] addObject:red];

    var dropped = [CPEntityDescription insertNewObjectForEntityForName:@"Note"
                                                            inManagedObjectContext:sourceCtx];
    [dropped setValue:@"drop him" forKey:@"text"];
    [dropped setValue:@"Bob" forKey:@"author"];

    var obsolete = [CPEntityDescription insertNewObjectForEntityForName:@"Obsolete"
                                                             inManagedObjectContext:sourceCtx];
    [obsolete setValue:@"junk" forKey:@"junk"];

    [self assertTrue:[sourceCtx save:@ref(error)]];
    [self assertTrue:[sourcePSC removePersistentStore:[[sourcePSC persistentStores] lastObject]
                                             error:@ref(error)]];

    var destinationURL = [CPURL fileURLWithPath:
        [directory stringByAppendingPathComponent:@"destination.sqlite"]];
    var manager = [[CPMigrationManager alloc] initWithSourceModel:v1
                                                                destinationModel:v2];

    [self assertTrue:[manager migrateStoreFromURL:sourceURL type:CDJSONStoreType options:nil
                              withMappingModel:mapping toDestinationURL:destinationURL
                               destinationType:CDJSONStoreType destinationOptions:nil
                                         error:@ref(error)]];
    [manager reset];

    var psc = [[CPPersistentStoreCoordinator alloc]
                                            initWithManagedObjectModel:v2];

    [self assertNotNull:[psc addPersistentStoreWithType:CDJSONStoreType configuration:nil
                                                URL:destinationURL options:nil error:@ref(error)]];

    var ctx = [[CPManagedObjectContext alloc] init];
    [ctx setPersistentStoreCoordinator:psc];

    /* The predicate in the mapping chose one of the two notes. */
    var fetch = [CPFetchRequest fetchRequestWithEntityName:@"Note"];
    var migrated = [ctx executeFetchRequest:fetch error:@ref(error)];

    [self assert:1 equals:[migrated count]];

    var note = [migrated lastObject];

    [self assert:@"keep me" equals:[note valueForKey:@"text"]];
    [self assert:@"Ada" equals:[note valueForKey:@"writer"] message:@"the attribute mapping put the author in the writer"];

    /* The relationship was rebuilt through the manager, both ways. */
    var tags = [note valueForKey:@"tags"];

    [self assert:1 equals:[tags count]];
    [self assert:@"red" equals:[[tags anyObject] valueForKey:@"label"]];
    [self assert:@"keep me" equals:[[[[tags anyObject] valueForKey:@"notes"] anyObject] valueForKey:@"text"] message:@"and the inverse came with it"];

    /* The entity added in the second version is there, and empty; the one
       the second version drops has no mapping, so nothing of it came. */
    [self assertNotNull:[[v2 entitiesByName] objectForKey:@"Fresh"]];
    [self assert:0 equals:([ctx countForFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Fresh"]
                                       error:nil]) || 0];
    [self assertNull:[[v2 entitiesByName] objectForKey:@"Obsolete"]];

    [psc removePersistentStore:[[psc persistentStores] lastObject] error:nil];
    [[CPFileManager defaultManager] removeItemAtPath:directory error:nil];
}

/* A mapping model written in Xcode says which objects a mapping applies to
   in the mapping's source expression - a fetch request this manager builds,
   narrowed by a predicate, run against the source context.  That is how a
   mapping takes a subset of an entity, and ignoring it migrates everybody.

   The mapping model is built here rather than inferred: an inferred one
   describes a whole-store migration, and Apple's migration takes its own
   way through that whichever expressions it is given. */
- (void)testSourceExpressionChoosesWhatIsMigrated
{
    var error = nil;
    var textAttribute = function()
{
        var text = [[CPAttributeDescription alloc] init];
        [text setName:@"text"];
        [text setAttributeType:CPStringAttributeType];
        [text setOptional:YES];
        return text;
    };
    var noteModel = function()
{
        var note = [[CPEntityDescription alloc] init];
        [note setName:@"Note"];
        [note setManagedObjectClassName:@"CPManagedObject"];
        [note setProperties:[CPArray arrayWithObject:textAttribute()]];
        var model = [[CPManagedObjectModel alloc] init];
        [model setEntities:[CPArray arrayWithObject:note]];
        return model;
    };

    var sourceModel = noteModel();
    var destinationModel = noteModel();
    var directory = [CPTemporaryDirectory() stringByAppendingPathComponent:
        [[CPProcessInfo processInfo] globallyUniqueString]];

    [[CPFileManager defaultManager] createDirectoryAtPath:directory
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:nil];

    var sourceURL = [CPURL fileURLWithPath:
        [directory stringByAppendingPathComponent:@"source.sqlite"]];
    var sourcePSC = [[CPPersistentStoreCoordinator alloc]
                                                  initWithManagedObjectModel:sourceModel];

    [self assertNotNull:[sourcePSC addPersistentStoreWithType:CDJSONStoreType configuration:nil
                                                      URL:sourceURL options:nil error:@ref(error)]];

    var sourceCtx = [[CPManagedObjectContext alloc] init];
    [sourceCtx setPersistentStoreCoordinator:sourcePSC];

    for (var text of CDEach([CPArray arrayWithObjects:@"keep me", @"keep her", @"drop him", nil])) {
        var note = [CPEntityDescription insertNewObjectForEntityForName:@"Note"
                                                             inManagedObjectContext:sourceCtx];
        [note setValue:text forKey:@"text"];
    }
    [self assertTrue:[sourceCtx save:@ref(error)]];
    [self assertTrue:[sourcePSC removePersistentStore:[[sourcePSC persistentStores] lastObject]
                                             error:@ref(error)]];

    var textMapping = [[CPPropertyMapping alloc] init];
    [textMapping setName:@"text"];
    [textMapping setValueExpression:[CPExpression expressionWithFormat:@"$source.text"]];

    var notes = [[CPEntityMapping alloc] init];
    [notes setName:@"KeepSome"];
    [notes setMappingType:CPTransformEntityMappingType];
    [notes setSourceEntityName:@"Note"];
    [notes setSourceEntityVersionHash:[[[sourceModel entitiesByName] objectForKey:@"Note"] versionHash]];
    [notes setDestinationEntityName:@"Note"];
    [notes setDestinationEntityVersionHash:[[[destinationModel entitiesByName] objectForKey:@"Note"] versionHash]];
    [notes setAttributeMappings:[CPArray arrayWithObject:textMapping]];
    [notes setSourceExpression:CDTestSourceExpression(@"Note", @"text BEGINSWITH \"keep\"")];

    var mapping = [[CPMappingModel alloc] init];
    [mapping setEntityMappings:[CPArray arrayWithObject:notes]];

    var destinationURL = [CPURL fileURLWithPath:
        [directory stringByAppendingPathComponent:@"destination.sqlite"]];
    var manager = [[CPMigrationManager alloc] initWithSourceModel:sourceModel
                                                                destinationModel:destinationModel];

    [self assertTrue:[manager migrateStoreFromURL:sourceURL type:CDJSONStoreType options:nil
                              withMappingModel:mapping toDestinationURL:destinationURL
                               destinationType:CDJSONStoreType destinationOptions:nil
                                         error:@ref(error)]];
    [manager reset];

    var psc = [[CPPersistentStoreCoordinator alloc]
                                            initWithManagedObjectModel:destinationModel];

    [self assertNotNull:[psc addPersistentStoreWithType:CDJSONStoreType configuration:nil
                                                URL:destinationURL options:nil error:@ref(error)]];

    var ctx = [[CPManagedObjectContext alloc] init];
    [ctx setPersistentStoreCoordinator:psc];

    var fetch = [CPFetchRequest fetchRequestWithEntityName:@"Note"];
    [fetch setSortDescriptors:[CPArray arrayWithObject:
        [CPSortDescriptor sortDescriptorWithKey:@"text" ascending:YES]]];

    [self assert:([CPArray arrayWithObjects:@"keep her", @"keep me", nil]) equals:[[ctx executeFetchRequest:fetch error:@ref(error)] valueForKey:@"text"]];

    [psc removePersistentStore:[[psc persistentStores] lastObject] error:nil];
    [[CPFileManager defaultManager] removeItemAtPath:directory error:nil];
}

- (void)testInferredMappingModelAddsAndRemovesEntities
{
    var added = [[CPEntityDescription alloc] init];
    [added setName:@"Added"];
    var destination = [[CPManagedObjectModel alloc] init];
    [destination setEntities:[CPArray arrayWithObject:added]];

    var removed = [[CPEntityDescription alloc] init];
    [removed setName:@"Removed"];
    var source = [[CPManagedObjectModel alloc] init];
    [source setEntities:[CPArray arrayWithObject:removed]];

    var error = nil;
    var mapping = [CPMappingModel
        inferredMappingModelForSourceModel:source
                          destinationModel:destination
                                     error:@ref(error)];
    [self assertNotNull:mapping];
    [self assert:2 equals:[[mapping entityMappings] count]];

    for (var entityMapping of CDEach([mapping entityMappings])) {
        if ([[entityMapping destinationEntityName] isEqualToString:@"Added"])
            [self assert:CPAddEntityMappingType equals:[entityMapping mappingType]];
        else
            [self assert:CPRemoveEntityMappingType equals:[entityMapping mappingType]];
    }
}

/* An entity, an attribute and a relationship renamed (Xcode's Renaming
   ID): the inferred mapping reads each from its old name, as Apple's does,
   and nothing is lost. */
- (void)testAnInferredMappingFollowsRenamingIdentifiers
{
    var error = nil;
    var sourceModel = RenamingTestModel(NO);
    var destinationModel = RenamingTestModel(YES);
    var directory = [CPTemporaryDirectory() stringByAppendingPathComponent:
        [[CPProcessInfo processInfo] globallyUniqueString]];

    [[CPFileManager defaultManager] createDirectoryAtPath:directory withIntermediateDirectories:YES
                                               attributes:nil error:nil];

    var sourceURL = [CPURL fileURLWithPath:[directory stringByAppendingPathComponent:@"source.sqlite"]];
    var sourcePSC = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:sourceModel];

    [self assertNotNull:[sourcePSC addPersistentStoreWithType:CDJSONStoreType configuration:nil
                                                      URL:sourceURL options:nil error:@ref(error)]];
    var sourceCtx = [[CPManagedObjectContext alloc] init];
    [sourceCtx setPersistentStoreCoordinator:sourcePSC];
    var folder = [CPEntityDescription insertNewObjectForEntityForName:@"Folder" inManagedObjectContext:sourceCtx];
    var note = [CPEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:sourceCtx];
    [folder setValue:@"monday" forKey:@"made"];
    [note setValue:@"tuesday" forKey:@"touched"];
    [note setValue:@"milk" forKey:@"text"];
    [note setValue:folder forKey:@"folder"];
    [self assertTrue:[sourceCtx save:@ref(error)]];
    [self assertTrue:[sourcePSC removePersistentStore:[[sourcePSC persistentStores] lastObject] error:@ref(error)]];

    var mapping = [CPMappingModel inferredMappingModelForSourceModel:sourceModel
                                                                 destinationModel:destinationModel error:@ref(error)];
    [self assertNotNull:mapping];
    var boxes = nil;
    for (var m of CDEach([mapping entityMappings]))
        if ([[m destinationEntityName] isEqualToString:@"Box"])
            boxes = m;
    [self assert:@"Folder" equals:[boxes sourceEntityName] message:@"Box was Folder"];
    [self assert:@"IEM_Transform_Folder" equals:[boxes name]];
    [self assert:2 equals:[[mapping entityMappings] count]];

    var destinationURL = [CPURL fileURLWithPath:[directory stringByAppendingPathComponent:@"destination.sqlite"]];
    var manager = [[CPMigrationManager alloc] initWithSourceModel:sourceModel destinationModel:destinationModel];

    [self assertTrue:[manager migrateStoreFromURL:sourceURL type:CDJSONStoreType options:nil
                              withMappingModel:mapping toDestinationURL:destinationURL
                               destinationType:CDJSONStoreType destinationOptions:nil
                                         error:@ref(error)]];
    [manager reset];

    var psc = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:destinationModel];
    [self assertNotNull:[psc addPersistentStoreWithType:CDJSONStoreType configuration:nil
                                                URL:destinationURL options:nil error:@ref(error)]];
    var ctx = [[CPManagedObjectContext alloc] init];
    [ctx setPersistentStoreCoordinator:psc];
    var migrated = [ctx executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Note"] error:@ref(error)];

    [self assert:1 equals:[migrated count]];
    var moved = [migrated lastObject];
    [self assert:@"tuesday" equals:[moved valueForKey:@"edited"] message:@"touched, renamed edited"];
    [self assert:@"milk" equals:[moved valueForKey:@"text"]];
    [self assert:@"monday" equals:[[moved valueForKey:@"box"] valueForKey:@"made"] message:@"folder, renamed box, to Folder renamed Box"];
    [self assert:1 equals:[[[moved valueForKey:@"box"] valueForKey:@"notes"] count]];

    [psc removePersistentStore:[[psc persistentStores] lastObject] error:nil];
    [[CPFileManager defaultManager] removeItemAtPath:directory error:nil];
}

@end
