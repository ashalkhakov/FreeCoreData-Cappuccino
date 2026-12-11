@import "CDModelUnarchiverTest.j"

/* The same model compiled by FreeCoreData's own momc on GNUstep
   (momc --xml): Tests/Fixtures/FCD/MomcFixture.momd.  What is true of
   Xcode's is true of it. */
@implementation CDModelUnarchiverFCDTest : CDModelUnarchiverTest

- (CPURL)fixtureURL
{
    return [CPURL URLWithString:@"file://" + encodeURI(process.cwd()) + @"/Tests/Fixtures/FCD/MomcFixture.momd"];
}

/* momc writes each entity's version hash beside the models, worked out by
   FreeCoreData; the model read here works out the same bytes.  (Not of
   Article and what inherits from it: a derived attribute's hash is made
   of its expression's description, which is Foundation's own wording.) */
- (void)testAVersionHashIsTheOneTheCompilerWrote
{
    var path = process.cwd() + @"/Tests/Fixtures/FCD/MomcFixture.momd/VersionInfo.plist",
        info = [CPPropertyListSerialization propertyListFromData:
            [CPData dataWithRawString:process.mainModule.require("fs").readFileSync(path, "utf8")] format:nil],
        written = [[info objectForKey:@"NSManagedObjectModel_VersionHashes"]
            objectForKey:[info objectForKey:@"NSManagedObjectModel_CurrentVersionName"]];

    [self assertNotNull:[written objectForKey:@"Author"]];
    [self assert:[written objectForKey:@"Author"] equals:[[model entityVersionHashesByName] objectForKey:@"Author"]];
}

@end
