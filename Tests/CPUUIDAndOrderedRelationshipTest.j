@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"

// Translated from FreeCoreData's Tests/NSUUIDAndOrderedRelationshipTests.m (CPUUIDAndOrderedRelationshipTest).
/* CPUUIDAndOrderedRelationshipTests - CPUUIDAttributeType and
   CPURIAttributeType round-trip as CPUUID/CPURL values, and ordered
   to-many relationships keep their order across saves, stores and
   reopens.  Everything here is documented Apple behavior, so the tests
   run identically against Apple's CoreData on macOS. */



@implementation CPUUIDAndOrderedRelationshipTest : OJTestCase
{
    CPURL storeURL @accessors;
}

- (void)setUp
{
    var fileName = [[[CPProcessInfo processInfo] globallyUniqueString]
                             stringByAppendingPathExtension:@"store"];
    [self setStoreURL:[CPURL fileURLWithPath:
        [CPTemporaryDirectory() stringByAppendingPathComponent:fileName]]];
}

- (void)tearDown
{
    var fileManager = [CPFileManager defaultManager];

    [fileManager removeItemAtURL:[self storeURL] error:nil];
    [fileManager removeItemAtPath:[[[self storeURL] path]
                                      stringByAppendingString:@"-wal"]
                            error:nil];
    [fileManager removeItemAtPath:[[[self storeURL] path]
                                      stringByAppendingString:@"-shm"]
                            error:nil];
    [self setStoreURL:nil];
}

/* Playlist(name, uuid UUID, homepage URI; tracks ordered ->> Track,
   tags ordered <->> Tag), Track(title; playlist -> Playlist),
   Tag(label; playlists ->> Playlist). */
function playlistModel()
{
    var name = [[CPAttributeDescription alloc] init];
    [name setName:@"name"];
    [name setAttributeType:CPStringAttributeType];
    [name setOptional:YES];

    var uuid = [[CPAttributeDescription alloc] init];
    [uuid setName:@"uuid"];
    [uuid setAttributeType:CPUUIDAttributeType];
    [uuid setOptional:YES];

    var homepage = [[CPAttributeDescription alloc] init];
    [homepage setName:@"homepage"];
    [homepage setAttributeType:CPURIAttributeType];
    [homepage setOptional:YES];

    var title = [[CPAttributeDescription alloc] init];
    [title setName:@"title"];
    [title setAttributeType:CPStringAttributeType];
    [title setOptional:YES];

    var label = [[CPAttributeDescription alloc] init];
    [label setName:@"label"];
    [label setAttributeType:CPStringAttributeType];
    [label setOptional:YES];

    var tracks = [[CPRelationshipDescription alloc] init];
    [tracks setName:@"tracks"];
    [tracks setMinCount:0];
    [tracks setMaxCount:0];
    [tracks setOptional:YES];
    [tracks setOrdered:YES];
    [tracks setDeleteRule:CPCascadeDeleteRule];

    var playlist = [[CPRelationshipDescription alloc] init];
    [playlist setName:@"playlist"];
    [playlist setMinCount:0];
    [playlist setMaxCount:1];
    [playlist setOptional:YES];
    [playlist setDeleteRule:CPNullifyDeleteRule];

    var tags = [[CPRelationshipDescription alloc] init];
    [tags setName:@"tags"];
    [tags setMinCount:0];
    [tags setMaxCount:0];
    [tags setOptional:YES];
    [tags setOrdered:YES];
    [tags setDeleteRule:CPNullifyDeleteRule];

    var playlists = [[CPRelationshipDescription alloc] init];
    [playlists setName:@"playlists"];
    [playlists setMinCount:0];
    [playlists setMaxCount:0];
    [playlists setOptional:YES];
    [playlists setDeleteRule:CPNullifyDeleteRule];

    var playlistEntity = [[CPEntityDescription alloc] init];
    [playlistEntity setName:@"Playlist"];
    [playlistEntity setManagedObjectClassName:@"CPManagedObject"];
    [playlistEntity setProperties:
        [CPArray arrayWithObjects:name, uuid, homepage, tracks, tags, nil]];

    var trackEntity = [[CPEntityDescription alloc] init];
    [trackEntity setName:@"Track"];
    [trackEntity setManagedObjectClassName:@"CPManagedObject"];
    [trackEntity setProperties:[CPArray arrayWithObjects:title, playlist, nil]];

    var tagEntity = [[CPEntityDescription alloc] init];
    [tagEntity setName:@"Tag"];
    [tagEntity setManagedObjectClassName:@"CPManagedObject"];
    [tagEntity setProperties:[CPArray arrayWithObjects:label, playlists, nil]];

    [tracks setDestinationEntity:trackEntity];
    [playlist setDestinationEntity:playlistEntity];
    [tags setDestinationEntity:tagEntity];
    [playlists setDestinationEntity:playlistEntity];
    [tracks setInverseRelationship:playlist];
    [playlist setInverseRelationship:tracks];
    [tags setInverseRelationship:playlists];
    [playlists setInverseRelationship:tags];

    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:[CPArray arrayWithObjects:
        playlistEntity, trackEntity, tagEntity, nil]];
    return model;
}

- contextWithStoreType:storeType
                                     coordinator:(@ref)coordinatorOut
{
    var psc = [[CPPersistentStoreCoordinator alloc]
        initWithManagedObjectModel:playlistModel()];
    var error = nil;
    var store = [psc addPersistentStoreWithType:storeType
                                                 configuration:nil
                                                           URL:[self storeURL]
                                                       options:nil
                                                         error:@ref(error)];
    [self assertNotNull:store];

    var ctx = [[CPManagedObjectContext alloc] init];
    [ctx setPersistentStoreCoordinator:psc];
    if (coordinatorOut != nil)
        @deref(coordinatorOut) = psc;
    return ctx;
}

- insertTrack:title
                       inContext:ctx
{
    var track =
        [CPEntityDescription insertNewObjectForEntityForName:@"Track"
                                      inManagedObjectContext:ctx];
    [track setValue:title forKey:@"title"];
    return track;
}

- titlesOfOrderedSet:tracks
{
    var titles = [CPMutableArray array];

    for (var track of CDEach(tracks))
        [titles addObject:[track valueForKey:@"title"]];
    return titles;
}

/* -- API ------------------------------------------------------------- */

- (void)testIsOrderedDefaultsToNo
{
    var relationship =
        [[CPRelationshipDescription alloc] init];

    [self assertFalse:[relationship isOrdered]];
    [relationship setOrdered:YES];
    [self assertTrue:[relationship isOrdered]];
}

/* -- UUID and URI attributes ----------------------------------------- */

- (void)checkUUIDAndURIRoundTripWithStoreType:storeType
{
    var psc = nil;
    var ctx = [self contextWithStoreType:storeType
                                                 coordinator:@ref(psc)];

    var uuid = [CPUUID UUID];
    var homepage = [CPURL URLWithString:
        @"https://example.org/lists/road%20trip?rev=2"];

    var playlist =
        [CPEntityDescription insertNewObjectForEntityForName:@"Playlist"
                                      inManagedObjectContext:ctx];
    [playlist setValue:@"Road Trip" forKey:@"name"];
    [playlist setValue:uuid forKey:@"uuid"];
    [playlist setValue:homepage forKey:@"homepage"];

    var error = nil;
    [self assertTrue:[ctx save:@ref(error)]];

    /* A fresh context re-reads through the store. */
    var ctx2 = [[CPManagedObjectContext alloc] init];
    [ctx2 setPersistentStoreCoordinator:psc];

    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[CPEntityDescription entityForName:@"Playlist"
                                 inManagedObjectContext:ctx2]];

    var fetched = [ctx2 executeFetchRequest:fetch error:@ref(error)];
    [self assert:1 equals:[fetched count]];

    var reloaded = [fetched lastObject];
    var reloadedUUID = [reloaded valueForKey:@"uuid"];
    var reloadedHomepage = [reloaded valueForKey:@"homepage"];

    [self assertTrue:[reloadedUUID isKindOfClass:[CPUUID class]]];
    [self assert:uuid equals:reloadedUUID];
    [self assertTrue:[reloadedHomepage isKindOfClass:[CPURL class]]];
    [self assert:homepage equals:reloadedHomepage];
}

- (void)testUUIDAndURIRoundTripThroughSQLite
{
    [self checkUUIDAndURIRoundTripWithStoreType:CDJSONStoreType];
}

- (void)fileStore_testUUIDAndURIRoundTripThroughXMLStore
{
    [self checkUUIDAndURIRoundTripWithStoreType:CPXMLStoreType];
}

- (void)testUUIDEqualityPredicate
{
    var psc = nil;
    var ctx = [self contextWithStoreType:CDJSONStoreType
                                                 coordinator:@ref(psc)];

    var wanted = [CPUUID UUID];
    var first =
        [CPEntityDescription insertNewObjectForEntityForName:@"Playlist"
                                      inManagedObjectContext:ctx];
    [first setValue:@"first" forKey:@"name"];
    [first setValue:wanted forKey:@"uuid"];

    var second =
        [CPEntityDescription insertNewObjectForEntityForName:@"Playlist"
                                      inManagedObjectContext:ctx];
    [second setValue:@"second" forKey:@"name"];
    [second setValue:[CPUUID UUID] forKey:@"uuid"];

    var error = nil;
    [self assertTrue:[ctx save:@ref(error)]];

    var ctx2 = [[CPManagedObjectContext alloc] init];
    [ctx2 setPersistentStoreCoordinator:psc];

    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[CPEntityDescription entityForName:@"Playlist"
                                 inManagedObjectContext:ctx2]];
    [fetch setPredicate:[CPPredicate predicateWithFormat:@"uuid == %@",
                                     wanted]];

    var fetched = [ctx2 executeFetchRequest:fetch error:@ref(error)];
    [self assertNotNull:fetched];
    [self assert:1 equals:[fetched count]];
    [self assert:@"first" equals:[[fetched lastObject] valueForKey:@"name"]];
}

/* -- ordered to-many -------------------------------------------------- */

- (void)checkOrderedTracksWithStoreType:storeType
{
    var psc = nil;
    var ctx = [self contextWithStoreType:storeType
                                                 coordinator:@ref(psc)];

    var playlist =
        [CPEntityDescription insertNewObjectForEntityForName:@"Playlist"
                                      inManagedObjectContext:ctx];
    [playlist setValue:@"mix" forKey:@"name"];

    var charlie = [self insertTrack:@"charlie" inContext:ctx];
    var alpha = [self insertTrack:@"alpha" inContext:ctx];
    var bravo = [self insertTrack:@"bravo" inContext:ctx];

    /* Deliberately NOT alphabetical and NOT insertion order. */
    [playlist setValue:[CPOrderedSet orderedSetWithObjects:
                           charlie, alpha, bravo, nil]
                forKey:@"tracks"];

    var error = nil;
    [self assertTrue:[ctx save:@ref(error)]];

    /* Order must come back from the STORE, not from memory. */
    var ctx2 = [[CPManagedObjectContext alloc] init];
    [ctx2 setPersistentStoreCoordinator:psc];

    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[CPEntityDescription entityForName:@"Playlist"
                                 inManagedObjectContext:ctx2]];

    var fetched = [ctx2 executeFetchRequest:fetch error:@ref(error)];
    [self assert:1 equals:[fetched count]];

    var tracks = [[fetched lastObject] valueForKey:@"tracks"];
    [self assertTrue:[tracks isKindOfClass:[CPOrderedSet class]]];
    [self assert:([CPArray arrayWithObjects:@"charlie", @"alpha", @"bravo", nil]) equals:[self titlesOfOrderedSet:tracks]];

    /* Reorder and save; the new order persists. */
    var reloaded = [fetched lastObject];
    var reversed = [CPMutableOrderedSet orderedSet];

    for (var track of CDEach([[tracks reversedOrderedSet] array]))
        [reversed addObject:track];
    [reloaded setValue:reversed forKey:@"tracks"];
    [self assertTrue:[ctx2 save:@ref(error)]];

    var ctx3 = [[CPManagedObjectContext alloc] init];
    [ctx3 setPersistentStoreCoordinator:psc];

    fetched = [ctx3 executeFetchRequest:fetch error:@ref(error)];
    [self assert:1 equals:[fetched count]];
    [self assert:([CPArray arrayWithObjects:@"bravo", @"alpha", @"charlie", nil]) equals:[self titlesOfOrderedSet:[[fetched lastObject] valueForKey:@"tracks"]]];
}

/* Hand-translated: a UUID's bytes order as its string does. */
function compareUUIDBytes(a, b, unused)
{
    return [a compare:b];
}

- namesFetching:fetch inContext:ctx
{
    var error = nil;
    var page = nil;
    try {
        page = [ctx executeFetchRequest:fetch error:@ref(error)];
    } catch (exception) {
        [self fail];
    }
    [self assertNotNull:page];
    return [page valueForKey:@"name"];
}

- (void)testUUIDOrderingPredicateAndSortInSQLite
{
    var psc = nil;
    var ctx = [self contextWithStoreType:CDJSONStoreType
                                                 coordinator:@ref(psc)];
    var uuids = [CPMutableArray array];
    for (var i = 0; i < 40; i++) {
/* Hand-translated: the first byte's top bit set, or cleared. */
        var string = [[CPUUID UUID] UUIDString];
        if (i % 4 == 0) string = "8" + string.substring(1);
        if (i % 4 == 1) string = "7" + string.substring(1);
        var uuid = [[CPUUID alloc] initWithUUIDString:string];
        [uuids addObject:uuid];
        var playlist =
            [CPEntityDescription insertNewObjectForEntityForName:@"Playlist"
                                          inManagedObjectContext:ctx];
        [playlist setValue:[uuid UUIDString] forKey:@"name"];
        [playlist setValue:uuid forKey:@"uuid"];
    }
    var error = nil;
    [self assertTrue:[ctx save:@ref(error)]];

    var sorted = [uuids sortedArrayUsingFunction:compareUUIDBytes context:nil];
    var after = [sorted objectAtIndex:11];
    var expected = [CPMutableArray array];
    for (var i = 12; i < 22; i++)
        [expected addObject:[[sorted objectAtIndex:i] UUIDString]];

    var ctx2 = [[CPManagedObjectContext alloc] init];
    [ctx2 setPersistentStoreCoordinator:psc];
    var fetch = [CPFetchRequest fetchRequestWithEntityName:@"Playlist"];
    [fetch setPredicate:[CPPredicate predicateWithFormat:@"uuid > %@", after]];
    [fetch setSortDescriptors:[CPArray arrayWithObject:
        [CPSortDescriptor sortDescriptorWithKey:@"uuid" ascending:YES]]];
    [fetch setFetchLimit:10];
    [self assert:expected equals:[self namesFetching:fetch inContext:ctx2]];

    [fetch setPredicate:[CPPredicate predicateWithFormat:@"uuid <= %@", after]];
    [fetch setSortDescriptors:[CPArray arrayWithObject:
        [CPSortDescriptor sortDescriptorWithKey:@"uuid" ascending:NO]]];
    [fetch setFetchLimit:3];
    [self assert:([CPArray arrayWithObjects:[[sorted objectAtIndex:11] UUIDString],
                                   [[sorted objectAtIndex:10] UUIDString],
                                   [[sorted objectAtIndex:9] UUIDString], nil]) equals:[self namesFetching:fetch inContext:ctx2]];
}

- (void)testOrderedTracksPersistOrderInSQLite
{
    [self checkOrderedTracksWithStoreType:CDJSONStoreType];
}

- (void)fileStore_testOrderedTracksPersistOrderInXMLStore
{
    [self checkOrderedTracksWithStoreType:CPXMLStoreType];
}

- (void)testOrderedTracksPersistOrderInMemoryStore
{
    [self checkOrderedTracksWithStoreType:CPInMemoryStoreType];
}

/* An ordered to-many of an object just made is an empty ordered set,
   not nil, as on Apple. */
- (void)testANewObjectsOrderedToManyIsEmpty
{
    var ctx = [self contextWithStoreType:CPInMemoryStoreType
                                                 coordinator:nil];
    var playlist =
        [CPEntityDescription insertNewObjectForEntityForName:@"Playlist"
                                      inManagedObjectContext:ctx];
    var tracks = [playlist valueForKey:@"tracks"];

    [self assertNotNull:tracks];
    [self assertTrue:[tracks isKindOfClass:[CPOrderedSet class]]];
    [self assert:0 equals:([tracks count]) || 0];
}

- (void)testMutableOrderedSetValueForKey
{
    var psc = nil;
    var ctx = [self contextWithStoreType:CDJSONStoreType
                                                 coordinator:@ref(psc)];

    var playlist =
        [CPEntityDescription insertNewObjectForEntityForName:@"Playlist"
                                      inManagedObjectContext:ctx];
    var one = [self insertTrack:@"one" inContext:ctx];
    var two = [self insertTrack:@"two" inContext:ctx];

    var tracks =
        [playlist mutableOrderedSetValueForKey:@"tracks"];

    [tracks addObject:one];
    [tracks addObject:two];
    [self assert:2 equals:[tracks count]];

    [tracks insertObject:[self insertTrack:@"zero" inContext:ctx] atIndex:0];

    var error = nil;
    [self assertTrue:[ctx save:@ref(error)]];

    var ctx2 = [[CPManagedObjectContext alloc] init];
    [ctx2 setPersistentStoreCoordinator:psc];

    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[CPEntityDescription entityForName:@"Playlist"
                                 inManagedObjectContext:ctx2]];

    var fetched = [ctx2 executeFetchRequest:fetch error:@ref(error)];
    [self assert:([CPArray arrayWithObjects:@"zero", @"one", @"two", nil]) equals:[self titlesOfOrderedSet:[[fetched lastObject] valueForKey:@"tracks"]]];
}

- (void)testOrderedManyToManyPersistsOrder
{
    var psc = nil;
    var ctx = [self contextWithStoreType:CDJSONStoreType
                                                 coordinator:@ref(psc)];

    var playlist =
        [CPEntityDescription insertNewObjectForEntityForName:@"Playlist"
                                      inManagedObjectContext:ctx];
    [playlist setValue:@"mix" forKey:@"name"];

    var tags = [CPMutableArray array];

    for (var label of CDEach([CPArray arrayWithObjects:
                                @"rock", @"calm", @"summer", nil])) {
        var tag =
            [CPEntityDescription insertNewObjectForEntityForName:@"Tag"
                                          inManagedObjectContext:ctx];
        [tag setValue:label forKey:@"label"];
        [tags addObject:tag];
    }

    /* summer, rock, calm - neither insertion nor alphabetical order. */
    [playlist setValue:[CPOrderedSet orderedSetWithObjects:
                           [tags objectAtIndex:2], [tags objectAtIndex:0],
                           [tags objectAtIndex:1], nil]
                forKey:@"tags"];

    var error = nil;
    [self assertTrue:[ctx save:@ref(error)]];

    var ctx2 = [[CPManagedObjectContext alloc] init];
    [ctx2 setPersistentStoreCoordinator:psc];

    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[CPEntityDescription entityForName:@"Playlist"
                                 inManagedObjectContext:ctx2]];

    var fetched = [ctx2 executeFetchRequest:fetch error:@ref(error)];
    [self assert:1 equals:[fetched count]];

    var reloadedTags = [[fetched lastObject] valueForKey:@"tags"];
    var labels = [CPMutableArray array];

    for (var tag of CDEach(reloadedTags))
        [labels addObject:[tag valueForKey:@"label"]];
    [self assert:([CPArray arrayWithObjects:@"summer", @"rock", @"calm", nil]) equals:labels];
}


/* The ordered collection returned by -valueForKey: is a live mutable
   view, mirroring the unordered CPManagedObjectSet: in-place mutation
   (GNUstep's CPArrayController mutates bound collections in place)
   must edit the relationship - order preserved, change tracked,
   inverse maintained - never a detached snapshot whose edits are
   silently lost. */
- (void)testOrderedRelationshipValueIsMutable
{
    var psc = nil;
    var ctx = [self contextWithStoreType:CDJSONStoreType
                                                 coordinator:@ref(psc)];

    var playlist =
        [CPEntityDescription insertNewObjectForEntityForName:@"Playlist"
                                      inManagedObjectContext:ctx];
    var one = [self insertTrack:@"one" inContext:ctx];
    var two = [self insertTrack:@"two" inContext:ctx];
    [playlist setValue:[CPOrderedSet orderedSetWithObjects:one, two, nil]
                forKey:@"tracks"];
    var error = nil;
    [self assertTrue:[ctx save:@ref(error)]];

    var tracks =
        [playlist valueForKey:@"tracks"];
    [self assertTrue:[tracks isKindOfClass:[CPMutableOrderedSet class]]];
    [self assert:([CPArray arrayWithObjects:@"one", @"two", nil]) equals:[self titlesOfOrderedSet:tracks]];

    var zero = [self insertTrack:@"zero" inContext:ctx];

    /* The port routes in-place mutation through the model. */
    [tracks insertObject:zero atIndex:0];
    [self assert:3 equals:[tracks count]];
    [self assert:([CPArray arrayWithObjects:@"zero", @"one", @"two", nil]) equals:[self titlesOfOrderedSet:tracks]];
    [self assert:playlist equals:[zero valueForKey:@"playlist"]];

    [tracks removeObjectAtIndex:1];
    [self assert:([CPArray arrayWithObjects:@"zero", @"two", nil]) equals:[self titlesOfOrderedSet:tracks]];
    [self assertNull:[one valueForKey:@"playlist"]];
    [ctx deleteObject:one];

    [self assertTrue:[ctx save:@ref(error)]];

    var ctx2 = [[CPManagedObjectContext alloc] init];
    [ctx2 setPersistentStoreCoordinator:psc];

    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[CPEntityDescription entityForName:@"Playlist"
                                 inManagedObjectContext:ctx2]];

    var fetched = [ctx2 executeFetchRequest:fetch error:@ref(error)];
    [self assert:([CPArray arrayWithObjects:@"zero", @"two", nil]) equals:[self titlesOfOrderedSet:[[fetched lastObject] valueForKey:@"tracks"]]];
}

@end
