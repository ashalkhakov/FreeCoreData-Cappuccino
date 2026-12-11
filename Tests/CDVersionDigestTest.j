@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"

/*
    A version hash is FreeCoreData's, byte for byte: the expected values
    here were computed by its C (CoreDataVersioning-Private.h).
*/
@implementation CDVersionDigestTest : OJTestCase

- (CPString)hexOf:(CPData)aData
{
    var bytes = [aData bytes],
        hex = @"";

    for (var index = 0; index < bytes.length; index++)
        hex += (bytes[index] < 16 ? "0" : "") + bytes[index].toString(16);

    return hex;
}

- (void)testDigestOfNothing
{
    [self assert:@"25232284e49cf2cbe49cf2cb25232284" equals:[self hexOf:_CPCoreDataDigestForComponents([@""])]];
}

- (void)testDigestReadsUTF8
{
    [self assert:@"dea0ba4fb2dd9ccf9d0b57b7afbecc93" equals:[self hexOf:_CPCoreDataDigestForComponents([@"Café", @"€"])]];
}

- (void)testAnAttributeHashesUnderFreeCoreDatasClassName
{
    var attribute = [[CPAttributeDescription alloc] init];

    [attribute setName:@"name"];
    [attribute setAttributeType:CPStringAttributeType];

    /* NSAttributeDescription, name, optional, 700, no value class */
    [self assert:@"15c405fb15ded693109b969bb92f881c" equals:[self hexOf:[attribute versionHash]]];
}

@end
