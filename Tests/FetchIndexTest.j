@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"

// Translated from FreeCoreData's Tests/FetchIndexTests.m (FetchIndexTest).
/* Fetch indexes: CPFetchIndexDescription and CPFetchIndexElementDescription,
   an entity's indexes and a property's indexed flag, and what an archive
   keeps of them.  Every expectation here was taken from Apple's Core Data
   on macOS, where this suite runs against it.

   Copyright (c) 2026 the GNUstep CoreData port contributors.
   Released under the MIT license. */


@implementation FetchIndexTest : OJTestCase

function attribute(name, type)
{
    var attribute = [[CPAttributeDescription alloc] init];

    [attribute setName:name];
    [attribute setAttributeType:type];
    [attribute setOptional:YES];
    return attribute;
}

function entityWith(name, properties)
{
    var entity = [[CPEntityDescription alloc] init];

    [entity setName:name];
    [entity setProperties:properties];
    return entity;
}

function names(indexes)
{
    return [indexes valueForKey:@"name"];
}

- (void)testAnElementIsAscendingBinaryOrAnRTreeOfNumbers
{
    var title = attribute(@"title", CPStringAttributeType);
    var lat = attribute(@"lat", CPFloatAttributeType);
    var rank = attribute(@"rank", CPInteger16AttributeType);
    var element =
        [[CPFetchIndexElementDescription alloc] initWithProperty:title collationType:CPFetchIndexElementTypeBinary];

    [self assertTrue:[element isAscending] message:@"ascending unless said otherwise"];
    [self assert:@"title" equals:[element propertyName]];
    [self assert:title equals:[element property]];
    [self assert:CPFetchIndexElementTypeBinary equals:[element collationType]];
    [self assertNull:[element indexDescription]];

    [self assertNoThrow:function() { [[CPFetchIndexElementDescription alloc] initWithProperty:lat collationType:CPFetchIndexElementTypeRTree]; }];
    [self assertNoThrow:function() { [[CPFetchIndexElementDescription alloc] initWithProperty:rank collationType:CPFetchIndexElementTypeRTree]; }];
    [self assertThrows:function() { [[CPFetchIndexElementDescription alloc] initWithProperty:title collationType:CPFetchIndexElementTypeRTree]; }];
    /* "rtree indexes can only be created for floats or integers < 32 bit" */
    [self assertNoThrow:function() { [[CPFetchIndexElementDescription alloc] initWithProperty:attribute(@"count", CPInteger32AttributeType)
                                                               collationType:CPFetchIndexElementTypeRTree]; }];
    for (var type of CDEach(@[ (CPDoubleAttributeType), (CPInteger64AttributeType), (CPDateAttributeType) ]))
        [self assertThrows:function() { ([[CPFetchIndexElementDescription alloc] initWithProperty:attribute(@"other", [type unsignedIntegerValue])
                                                                                 collationType:CPFetchIndexElementTypeRTree]); }] /* named CPInvalidArgumentException */;
    [self assertThrows:function() { [[CPFetchIndexElementDescription alloc] initWithProperty:[[CPAttributeDescription alloc] init]
                                                              collationType:CPFetchIndexElementTypeBinary]; }];
}

- (void)testAnIndexHoldsElementsOfOneCollationType
{
    var binary = [[CPFetchIndexElementDescription alloc]
        initWithProperty:attribute(@"title", CPStringAttributeType) collationType:CPFetchIndexElementTypeBinary];
    var rtree = [[CPFetchIndexElementDescription alloc]
        initWithProperty:attribute(@"rank", CPInteger16AttributeType) collationType:CPFetchIndexElementTypeRTree];
    var other = [[CPFetchIndexElementDescription alloc]
        initWithProperty:attribute(@"lat", CPFloatAttributeType) collationType:CPFetchIndexElementTypeRTree];

    [self assertThrows:function() { ([[CPFetchIndexDescription alloc] initWithName:@"mixed" elements:@[ binary, rtree ]]); }] /* named CPInvalidArgumentException */;
    var index = [[CPFetchIndexDescription alloc] initWithName:@"one" elements:@[ binary ]];
    [self assertThrows:function() { ([index setElements:@[ binary, rtree ]]); }] /* named CPInvalidArgumentException */;
    [self assert:1 equals:[[index elements] count] message:@"a refused change changes nothing"];
    [self assertNoThrow:function() { ([[CPFetchIndexDescription alloc] initWithName:@"rtrees" elements:@[ rtree, other ]]); }];
}

- (void)testAnIndexOwnsItsElementsAndAnEntityItsIndexes
{
    var title = attribute(@"title", CPStringAttributeType);
    var note = entityWith(@"Note", @[ title ]);
    var element =
        [[CPFetchIndexElementDescription alloc] initWithProperty:title collationType:CPFetchIndexElementTypeBinary];
    var index = [[CPFetchIndexDescription alloc] initWithName:@"byTitle" elements:@[ element ]];

    [self assert:index equals:[element indexDescription]];
    [self assertNull:[index entity]];
    [self assert:@[] equals:[note indexes] message:@"no indexes, not nil"];

    [index setPartialIndexPredicate:[CPPredicate predicateWithFormat:@"title != nil"]];
    [note setIndexes:@[ index ]];

    [self assert:note equals:[index entity]];
    [self assert:@[ @"byTitle" ] equals:names([note indexes])];

    var copy = [index copy];

    [self assertTrue:copy != index message:@"a copy is another index"];
    [self assert:note equals:[copy entity] message:@"of the same entity"];
    [self assert:@"byTitle" equals:[copy name]];
    [self assert:@"title != nil" equals:[[copy partialIndexPredicate] predicateFormat]];
    [self assertTrue:[[copy elements] firstObject] != element message:@"with elements of its own"];
    [self assert:copy equals:[[[copy elements] firstObject] indexDescription]];
}

- (void)testAPropertyIsIndexedByAnIndexOfItAlone
{
    var a = attribute(@"a", CPStringAttributeType);
    var b = attribute(@"b", CPStringAttributeType);
    var c = attribute(@"c", CPStringAttributeType);
    var thing = entityWith(@"Thing", @[ a, b, c ]);

    [self assertFalse:[a isIndexed]];

    /* Marking one indexed makes an index named after it. */
    [a setIndexed:YES];
    [self assertTrue:[a isIndexed]];
    [self assert:@[ @"a" ] equals:names([thing indexes])];

    /* Setting the indexes decides it: only a one-element binary index
       makes its property indexed. */
    var byB = [[CPFetchIndexDescription alloc] initWithName:@"byB" elements:@[
        [[CPFetchIndexElementDescription alloc] initWithProperty:b collationType:CPFetchIndexElementTypeBinary] ]];
    var byAC = [[CPFetchIndexDescription alloc] initWithName:@"byAC" elements:@[
        [[CPFetchIndexElementDescription alloc] initWithProperty:a collationType:CPFetchIndexElementTypeBinary],
        [[CPFetchIndexElementDescription alloc] initWithProperty:c collationType:CPFetchIndexElementTypeBinary] ]];

    [thing setIndexes:@[ byB, byAC ]];
    [self assertTrue:[b isIndexed]];
    [self assertFalse:[a isIndexed] message:@"one element of several"];
    [self assertFalse:[c isIndexed]];

    /* Ascending, that is; partial or not. */
    var down =
        [[CPFetchIndexElementDescription alloc] initWithProperty:c collationType:CPFetchIndexElementTypeBinary];
    var partial = [[CPFetchIndexDescription alloc] initWithName:@"partialA" elements:@[
        [[CPFetchIndexElementDescription alloc] initWithProperty:a collationType:CPFetchIndexElementTypeBinary] ]];

    [down setAscending:NO];
    [partial setPartialIndexPredicate:[CPPredicate predicateWithFormat:@"a != nil"]];
    [thing setIndexes:@[ [[CPFetchIndexDescription alloc] initWithName:@"downC" elements:@[ down ]], partial ]];
    [self assertFalse:[c isIndexed] message:@"a descending index"];
    [self assertTrue:[a isIndexed] message:@"a partial one"];
}

- (void)testARelationshipIsAlwaysIndexed
{
    var folder = entityWith(@"Folder", @[]);
    var toOne = [[CPRelationshipDescription alloc] init];
    var toMany = [[CPRelationshipDescription alloc] init];

    [toOne setName:@"folder"];
    [toOne setDestinationEntity:folder];
    [toOne setMaxCount:1];
    [toMany setName:@"notes"];
    [toMany setMaxCount:0];
    [toOne setInverseRelationship:toMany];
    [toMany setInverseRelationship:toOne];

    var note = entityWith(@"Note", @[ toOne ]);

    [toMany setDestinationEntity:note];
    [folder setProperties:@[ toMany ]];

    [self assertTrue:[toOne isIndexed] message:@"by its foreign key"];
    [self assertTrue:[toMany isIndexed]];
}

/* An archive keeps the indexes and the indexed flag of each attribute;
   reading it back makes an index of every indexed attribute, named after
   it, ahead of the archived ones - Apple's way, and why a compiled model
   has a "b" index beside the "byB" it was given. */
- (void)testAnArchiveKeepsTheIndexes
{
    var a = attribute(@"a", CPStringAttributeType);
    var b = attribute(@"b", CPStringAttributeType);
    var lat = attribute(@"lat", CPFloatAttributeType);
    var thing = entityWith(@"Thing", @[ a, b, lat ]);
    var descending =
        [[CPFetchIndexElementDescription alloc] initWithProperty:a collationType:CPFetchIndexElementTypeBinary];

    [descending setAscending:NO];

    var byB = [[CPFetchIndexDescription alloc] initWithName:@"byB" elements:@[
        [[CPFetchIndexElementDescription alloc] initWithProperty:b collationType:CPFetchIndexElementTypeBinary] ]];
    var byADown = [[CPFetchIndexDescription alloc] initWithName:@"byADown" elements:@[ descending ]];
    var byPlace = [[CPFetchIndexDescription alloc] initWithName:@"byPlace" elements:@[
        [[CPFetchIndexElementDescription alloc] initWithProperty:lat collationType:CPFetchIndexElementTypeRTree] ]];

    [byADown setPartialIndexPredicate:[CPPredicate predicateWithFormat:@"a != nil"]];
    [thing setIndexes:@[ byB, byADown, byPlace ]];

    var model = [[CPManagedObjectModel alloc] init];

    [model setEntities:@[ thing ]];

    /* The calls gnustep-base has, as the other archive tests use. */
    var back = [CPKeyedUnarchiver unarchiveObjectWithData:
        [CPKeyedArchiver archivedDataWithRootObject:model]];
    var entity = [[back entitiesByName] objectForKey:@"Thing"];
    var byName = [CPMutableDictionary dictionary];

    for (var index of CDEach([entity indexes]))
        [byName setObject:index forKey:[index name]];

    [self assert:(@[ @"b", @"byB", @"byADown", @"byPlace" ]) equals:names([entity indexes])];
    [self assertTrue:[[[entity attributesByName] objectForKey:@"b"] isIndexed]];
    [self assertFalse:[[[entity attributesByName] objectForKey:@"a"] isIndexed]];

    var element = [[[byName objectForKey:@"byADown"] elements] firstObject];

    [self assert:[[entity attributesByName] objectForKey:@"a"] equals:[element property] message:@"found again by name"];
    [self assertFalse:[element isAscending]];
    [self assert:entity equals:[[byName objectForKey:@"byADown"] entity]];
    [self assert:@"a != nil" equals:[[[byName objectForKey:@"byADown"] partialIndexPredicate] predicateFormat]];
    var rtree = [[[byName objectForKey:@"byPlace"] elements] firstObject];

    [self assert:CPFetchIndexElementTypeRTree equals:[rtree collationType]];
}

/* A copy has the model's indexes and no others - unlike an archive read
   back, no index is made of an attribute because it is indexed - so a model
   copied again and again (an app copies its compiled model to add to it)
   keeps what it declared. */
- (void)testACopyKeepsExactlyTheIndexes
{
    var a = attribute(@"a", CPStringAttributeType);
    var b = attribute(@"b", CPStringAttributeType);
    var thing = entityWith(@"Thing", @[ a, b ]);
    var byB = [[CPFetchIndexDescription alloc] initWithName:@"byB" elements:@[
        [[CPFetchIndexElementDescription alloc] initWithProperty:b collationType:CPFetchIndexElementTypeBinary] ]];

    [thing setIndexes:@[ byB ]];

    var model = [[CPManagedObjectModel alloc] init];

    [model setEntities:@[ thing ]];

    var copy = [model copy];
    var entity = [[copy entitiesByName] objectForKey:@"Thing"];

    [self assert:@[ @"byB" ] equals:names([entity indexes])];
    [self assertTrue:[[[entity attributesByName] objectForKey:@"b"] isIndexed] message:@"still indexed, by byB"];
    [self assert:thing notEqual:entity message:@"a copy of its own"];
    [self assert:[[entity attributesByName] objectForKey:@"b"] equals:[[[[[entity indexes] firstObject] elements] firstObject] property]];

    var again = [copy copy];

    [self assert:@[ @"byB" ] equals:names([[[again entitiesByName] objectForKey:@"Thing"] indexes]) message:@"and a copy of the copy"];
}

/* Indexes are no part of the schema a store must migrate. */
- (void)testIndexesLeaveTheVersionHashAlone
{
    var title = attribute(@"title", CPStringAttributeType);
    var note = entityWith(@"Note", @[ title ]);
    var before = [note versionHash];

    [note setIndexes:@[ [[CPFetchIndexDescription alloc] initWithName:@"byTitle" elements:@[
        [[CPFetchIndexElementDescription alloc] initWithProperty:title collationType:CPFetchIndexElementTypeBinary] ]] ]];

    [self assert:before equals:[note versionHash]];
}

/* ------------------------------------------------------------------ */
/* The SQLite store                                                    */
/* ------------------------------------------------------------------ */

/* FreeCoreData's tests of the indexes its SQLite store creates are not
   here: there is no SQLite store. */

@end
