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

/* A hash is data, archived with what holds it (a model in a store, a
   mapping model): by Foundation, and read as well from an archive written
   when this framework archived data itself, in base64. */
- (void)testAHashIsArchived
{
    var digest = _CPCoreDataDigestForComponents([@"Caf\u00e9"]),
        unarchived = [CPKeyedUnarchiver unarchiveObjectWithData:[CPKeyedArchiver archivedDataWithRootObject:@{ @"Entity": digest }]];

    [self assert:[self hexOf:digest] equals:[self hexOf:[unarchived objectForKey:@"Entity"]]];
}

- (void)testAHashArchivedInBase64IsRead
{
    var digest = _CPCoreDataDigestForComponents([@"Caf\u00e9"]),
        data = [CPData data],
        archiver = [[CPKeyedArchiver alloc] initForWritingWithMutableData:data];

    [archiver setClassName:@"CPData" forClass:[CDDataArchivedInBase64 class]];
    [archiver encodeObject:[[CDDataArchivedInBase64 alloc] initWithData:digest] forKey:@"root"];
    [archiver finishEncoding];

    var unarchived = [CPKeyedUnarchiver unarchiveObjectWithData:data];

    [self assertTrue:[unarchived isKindOfClass:[CPData class]]];
    [self assert:[self hexOf:digest] equals:[self hexOf:unarchived]];
}

@end

/* Data as this framework archived it before Foundation did. */
@implementation CDDataArchivedInBase64 : CPObject
{
    CPData _data;
}

- (id)initWithData:(CPData)aData
{
    if (self = [super init])
        _data = aData;

    return self;
}

- (void)encodeWithCoder:(CPCoder)coder
{
    [coder encodeObject:[CPData dataWithBytes:[[_data bytes] copy]].base64() forKey:@"CP.base64"];
}

@end
