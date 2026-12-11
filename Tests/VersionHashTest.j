@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"
@import "VersioningTestModels.j"

// Translated from FreeCoreData's Tests/VersionHashTests.m (VersionHashTest).
/* VersionHashTests - entity/property version hash tests. */



@implementation VersionHashTest : OJTestCase

- (void)testIdenticalModelsHaveEqualEntityVersionHashes
{
    var a = VersioningTestModelV1();
    var b = VersioningTestModelV1();
    var hashesA = [a entityVersionHashesByName];
    var hashesB = [b entityVersionHashesByName];
    [self assert:2 equals:[hashesA count]];
    [self assert:hashesB equals:hashesA];
}

- (void)testDifferentModelsHaveDifferentEntityVersionHashes
{
    var hashesV1 = [VersioningTestModelV1() entityVersionHashesByName];
    var hashesV2 = [VersioningTestModelV2() entityVersionHashesByName];
    [self assert:[hashesV2 objectForKey:@"Employee"] notEqual:[hashesV1 objectForKey:@"Employee"]];
    /* Department is unchanged between the versions. */
    [self assert:[hashesV2 objectForKey:@"Department"] equals:[hashesV1 objectForKey:@"Department"]];
}

- (void)testAttributeTypeAffectsVersionHash
{
    var a = [[CPAttributeDescription alloc] init];
    [a setName:@"value"];
    [a setAttributeType:CPStringAttributeType];

    var b = [[CPAttributeDescription alloc] init];
    [b setName:@"value"];
    [b setAttributeType:CPInteger32AttributeType];

    [self assert:[b versionHash] notEqual:[a versionHash]];
}

- (void)testVersionHashModifierAffectsHashes
{
    var entity = [[CPEntityDescription alloc] init];
    [entity setName:@"Thing"];
    var before = [entity versionHash];
    [entity setVersionHashModifier:@"v2"];
    [self assert:@"v2" equals:[entity versionHashModifier]];
    [self assert:[entity versionHash] notEqual:before];

    var attribute = [[CPAttributeDescription alloc] init];
    [attribute setName:@"value"];
    var attributeBefore = [attribute versionHash];
    [attribute setVersionHashModifier:@"v2"];
    [self assert:[attribute versionHash] notEqual:attributeBefore];
}

- (void)testVersionIdentifiers
{
    var model = VersioningTestModelV1();
    [self assert:0 equals:[[model versionIdentifiers] count]];
    [model setVersionIdentifiers:[CPSet setWithObject:@"2"]];
    [self assert:[CPSet setWithObject:@"2"] equals:[model versionIdentifiers]];
}

@end
