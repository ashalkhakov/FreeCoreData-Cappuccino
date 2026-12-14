@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"

// Translated from FreeCoreData's Tests/NSPersistentStoreCoordinatorTests.m (CPPersistentStoreCoordinatorTest).
/* CPPersistentStoreCoordinatorTests - basic coordinator tests. */



@implementation CPPersistentStoreCoordinatorTest : OJTestCase

- (void)fileStore_testRegisteredStoreTypes
{
    var types = [CPPersistentStoreCoordinator registeredStoreTypes];
    [self assertNotNull:types];
    [self assertNotNull:[types objectForKey:CPInMemoryStoreType]];
    [self assertNotNull:[types objectForKey:CPXMLStoreType]];
}

- (void)testInMemoryStore
{
    var model = [[CPManagedObjectModel alloc] init];
    var psc =
        [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    [self assertNotNull:psc];

    var error = nil;
    var store =
        [psc addPersistentStoreWithType:CPInMemoryStoreType
                          configuration:nil
                                    URL:nil
                                options:nil
                                  error:@ref(error)];
    [self assertNotNull:store];
    [self assertNull:error];
    [self assert:1 equals:[[psc persistentStores] count]];
}

- (void)testRemoveStore
{
    var model = [[CPManagedObjectModel alloc] init];
    var psc =
        [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];

    var error = nil;
    var store =
        [psc addPersistentStoreWithType:CPInMemoryStoreType
                          configuration:nil
                                    URL:nil
                                options:nil
                                  error:@ref(error)];
    [self assertNotNull:store];
    var removed = [psc removePersistentStore:store error:@ref(error)];
    [self assertTrue:removed];
    [self assert:0 equals:([[psc persistentStores] count]) || 0];
}

/* --- addPersistentStoreWithDescription:completionHandler: ------------- */

- scratchDirectory
{
    return [CPTemporaryDirectory() stringByAppendingPathComponent:
        [CPString stringWithFormat:@"PSCDescriptionTests-%@",
         [[CPProcessInfo processInfo] globallyUniqueString]]];
}

/* The handler is called before the method returns, with the description;
   the store has the description's migration options, and its file's
   directory is made (addPersistentStoreWithType:... makes none). */
- (void)testADescriptionsStoreIsAddedBeforeItReturns
{
    var directory = [self scratchDirectory];
    var psc = [[CPPersistentStoreCoordinator alloc]
        initWithManagedObjectModel:[self libraryModel]];
    var description = [CPPersistentStoreDescription
        persistentStoreDescriptionWithURL:[CPURL fileURLWithPath:
            [directory stringByAppendingPathComponent:@"not/yet/there.sqlite"]]];
    var called = NO;

    [psc addPersistentStoreWithDescription:description
                         completionHandler:function(added, error)
{
        called = YES;
        [self assert:description equals:added];
        [self assertNull:error];
        [self assertTrue:[CPThread isMainThread]];
    }];

    [self assertTrue:called];
    [self assert:1 equals:[[psc persistentStores] count]];
    var store = [[psc persistentStores] firstObject];
    var options = [store options];
    [self assert:YES equals:[options objectForKey:CPMigratePersistentStoresAutomaticallyOption]];
    [self assert:YES equals:[options objectForKey:CPInferMappingModelAutomaticallyOption]];

    [psc removePersistentStore:store error:nil];
    [[CPFileManager defaultManager] removeItemAtPath:directory error:nil];
}

- (void)testADescriptionsStoreThatCannotBeAddedGivesTheError
{
    var directory = [self scratchDirectory];
    var path = [directory stringByAppendingPathComponent:@"junk.sqlite"];
    [[CPFileManager defaultManager] createDirectoryAtPath:directory
                              withIntermediateDirectories:YES attributes:nil error:nil];
    [@"not a database at all, just some text that is long enough to read"
        writeToFile:path atomically:YES encoding:CPUTF8StringEncoding error:nil];

    var psc = [[CPPersistentStoreCoordinator alloc]
        initWithManagedObjectModel:[self libraryModel]];
    var failure = nil;

    [psc addPersistentStoreWithDescription:[CPPersistentStoreDescription
            persistentStoreDescriptionWithURL:[CPURL fileURLWithPath:path]]
                         completionHandler:function(added, error)
{
        failure = error;
    }];

    [self assertNotNull:failure];
    [self assert:0 equals:([[psc persistentStores] count]) || 0];
    [[CPFileManager defaultManager] removeItemAtPath:directory error:nil];
}

- (void)testAReadOnlyDescriptionsStoreIsReadOnly
{
    var psc = [[CPPersistentStoreCoordinator alloc]
        initWithManagedObjectModel:[self libraryModel]];
    var description = [[CPPersistentStoreDescription alloc] init];
    [description setType:CPInMemoryStoreType];
    [description setReadOnly:YES];

    [psc addPersistentStoreWithDescription:description
                         completionHandler:function(added, error)
{
        [self assertNull:error];
    }];

    var store = [[psc persistentStores] firstObject];
    [self assertTrue:[store isReadOnly]];
}

/* Asked for asynchronously on the main thread: the method returns first,
   and the handler is called on the main thread with the store added. */
- (void)testADescriptionsStoreAddedAsynchronouslyIsReportedOnTheMainThread
{
    var psc = [[CPPersistentStoreCoordinator alloc]
        initWithManagedObjectModel:[self libraryModel]];
    var description = [[CPPersistentStoreDescription alloc] init];
    [description setType:CPInMemoryStoreType];
    [description setShouldAddStoreAsynchronously:YES];
    var called = NO;
    var onMainThread = NO;
    var storesThen = 0;

    [psc addPersistentStoreWithDescription:description
                         completionHandler:function(added, error)
{
        called = YES;
        onMainThread = [CPThread isMainThread];
        storesThen = [[psc persistentStores] count];
    }];
    [self assertFalse:called];

    var deadline = [CPDate dateWithTimeIntervalSinceNow:5];
    while (!called && [deadline timeIntervalSinceNow] > 0)
        [[CPRunLoop currentRunLoop] runMode:CPDefaultRunLoopMode
                                 beforeDate:[CPDate dateWithTimeIntervalSinceNow:0.02]];

    [self assertTrue:called];
    [self assertTrue:onMainThread];
    [self assert:1 equals:storesThen];
}

/* Authors and their books (a novel is a book): attributes, a to-one, a
   to-many, and a subentity. */
- libraryModel
{
    var author = [[CPEntityDescription alloc] init];
    [author setName:@"Author"];
    var book = [[CPEntityDescription alloc] init];
    [book setName:@"Book"];
    var novel = [[CPEntityDescription alloc] init];
    [novel setName:@"Novel"];

    var name = [[CPAttributeDescription alloc] init];
    [name setName:@"name"];
    [name setAttributeType:CPStringAttributeType];
    var title = [[CPAttributeDescription alloc] init];
    [title setName:@"title"];
    [title setAttributeType:CPStringAttributeType];
    var pages = [[CPAttributeDescription alloc] init];
    [pages setName:@"pages"];
    [pages setAttributeType:CPInteger32AttributeType];
    [pages setOptional:YES];
    var genre = [[CPAttributeDescription alloc] init];
    [genre setName:@"genre"];
    [genre setAttributeType:CPStringAttributeType];
    [genre setOptional:YES];

    var books = [[CPRelationshipDescription alloc] init];
    [books setName:@"books"];
    [books setDestinationEntity:book];
    [books setMinCount:0];
    [books setMaxCount:0];
    [books setOptional:YES];
    [books setDeleteRule:CPNullifyDeleteRule];
    var writer = [[CPRelationshipDescription alloc] init];
    [writer setName:@"author"];
    [writer setDestinationEntity:author];
    [writer setMinCount:0];
    [writer setMaxCount:1];
    [writer setOptional:YES];
    [writer setDeleteRule:CPNullifyDeleteRule];
    [books setInverseRelationship:writer];
    [writer setInverseRelationship:books];

    [author setProperties:@[ name, books ]];
    [book setProperties:@[ title, pages, writer ]];
    [novel setProperties:@[ genre ]];
    [book setSubentities:@[ novel ]];

    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:@[ author, book, novel ]];
    return model;
}

- temporarySQLiteURL
{
    var name = [CPString stringWithFormat:@"psc-migrate-%@.sqlite", [[CPProcessInfo processInfo] globallyUniqueString]];
    return [CPURL fileURLWithPath:[CPTemporaryDirectory() stringByAppendingPathComponent:name]];
}

- (void)removeSQLiteAt:url
{
    for (var suffix of CDEach(@[ @"", @"-wal", @"-shm" ]))
        [[CPFileManager defaultManager] removeItemAtPath:[[url path] stringByAppendingString:suffix] error:nil];
}

- (void)testMigratePersistentStoreCopiesObjectsRelationshipsAndMetadata
{
    var model = [self libraryModel];
    var from = [self temporarySQLiteURL], to = [self temporarySQLiteURL];
    var psc = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    var error = nil;
    var store = [psc addPersistentStoreWithType:CDJSONStoreType configuration:nil URL:from options:nil error:@ref(error)];
    [self assertNotNull:store];

    var context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [context setPersistentStoreCoordinator:psc];
    var austen = [CPEntityDescription insertNewObjectForEntityForName:@"Author" inManagedObjectContext:context];
    [austen setValue:@"Austen" forKey:@"name"];
    var emma = [CPEntityDescription insertNewObjectForEntityForName:@"Novel" inManagedObjectContext:context];
    [emma setValue:@"Emma" forKey:@"title"];
    [emma setValue:474 forKey:@"pages"];
    [emma setValue:@"comedy" forKey:@"genre"];
    [emma setValue:austen forKey:@"author"];
    var letters = [CPEntityDescription insertNewObjectForEntityForName:@"Book" inManagedObjectContext:context];
    [letters setValue:@"Letters" forKey:@"title"];
    [letters setValue:austen forKey:@"author"];
    var loose = [CPEntityDescription insertNewObjectForEntityForName:@"Book" inManagedObjectContext:context];
    [loose setValue:@"Anonymous" forKey:@"title"];
    [self assertTrue:[context save:@ref(error)]];
    var metadata = [[psc metadataForPersistentStore:store] mutableCopy];
    [metadata setObject:@"yes" forKey:@"Example.kept"];
    [psc setMetadata:metadata forPersistentStore:store];
    [self assertTrue:[context save:@ref(error)]];
    var oldUUID = [[psc metadataForPersistentStore:store] objectForKey:CPStoreUUIDKey];

    var moved = [psc migratePersistentStore:store toURL:to options:nil withType:CDJSONStoreType error:@ref(error)];
    [self assertNotNull:moved];
    [self assert:1 equals:[[psc persistentStores] count]];
    [self assertTrue:[[psc persistentStores] firstObject] == moved];
    [self assert:@"yes" equals:[[psc metadataForPersistentStore:moved] objectForKey:@"Example.kept"]];

    /* Read back from the new file alone, in a coordinator of its own. */
    var other = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    var reopened = [other addPersistentStoreWithType:CDJSONStoreType configuration:nil URL:to options:nil error:@ref(error)];
    [self assertNotNull:reopened];
    [self assert:oldUUID notEqual:[[other metadataForPersistentStore:reopened] objectForKey:CPStoreUUIDKey]];
    var reader = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [reader setPersistentStoreCoordinator:other];
    var authors = [CPFetchRequest fetchRequestWithEntityName:@"Author"];
    var found = [reader executeFetchRequest:authors error:@ref(error)];
    [self assert:1 equals:[found count]];
    var author = [found firstObject];
    [self assert:@"Austen" equals:[author valueForKey:@"name"]];
    var titles = [[author valueForKey:@"books"] valueForKey:@"title"];
    [self assert:([CPSet setWithObjects:@"Emma", @"Letters", nil]) equals:titles];

    var books = [CPFetchRequest fetchRequestWithEntityName:@"Book"];
    [books setSortDescriptors:@[ [CPSortDescriptor sortDescriptorWithKey:@"title" ascending:YES] ]];
    found = [reader executeFetchRequest:books error:@ref(error)];
    [self assert:(@[ @"Anonymous", @"Emma", @"Letters" ]) equals:[found valueForKey:@"title"]];
    var novel = found[1];
    [self assert:@"Novel" equals:[[novel entity] name]];
    [self assert:@"comedy" equals:[novel valueForKey:@"genre"]];
    [self assert:474 equals:[novel valueForKey:@"pages"]];
    [self assert:@"Austen" equals:[[novel valueForKey:@"author"] valueForKey:@"name"]];
    [self assertNull:[found[0] valueForKey:@"author"]];

    /* The old file is left as it was. */
    var old = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    [self assertNotNull:[old addPersistentStoreWithType:CDJSONStoreType configuration:nil URL:from options:nil error:@ref(error)]];
    var oldReader = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [oldReader setPersistentStoreCoordinator:old];
    [self assert:3 equals:[oldReader countForFetchRequest:books error:nil]];

    [self removeSQLiteAt:from];
    [self removeSQLiteAt:to];
}


/* Playlists of songs, in order, and people who are each other's friends:
   an ordered many-to-many, and a many-to-many that is its own inverse. */
- playlistModel
{
    var playlist = [[CPEntityDescription alloc] init];
    [playlist setName:@"Playlist"];
    var song = [[CPEntityDescription alloc] init];
    [song setName:@"Song"];
    var person = [[CPEntityDescription alloc] init];
    [person setName:@"Person"];

    var text = function(name)
{
        var attribute = [[CPAttributeDescription alloc] init];
        [attribute setName:name];
        [attribute setAttributeType:CPStringAttributeType];
        [attribute setOptional:YES];
        return attribute;
    };
    var toMany = function(name, destination)
{
        var relationship = [[CPRelationshipDescription alloc] init];
        [relationship setName:name];
        [relationship setDestinationEntity:destination];
        [relationship setMinCount:0];
        [relationship setMaxCount:0];
        [relationship setOptional:YES];
        [relationship setDeleteRule:CPNullifyDeleteRule];
        return relationship;
    };

    var songs = toMany(@"songs", song);
    [songs setOrdered:YES];
    var playlists = toMany(@"playlists", playlist);
    [songs setInverseRelationship:playlists];
    [playlists setInverseRelationship:songs];
    var friends = toMany(@"friends", person);
    [friends setInverseRelationship:friends];

    [playlist setProperties:@[ text(@"name"), songs ]];
    [song setProperties:@[ text(@"title"), playlists ]];
    [person setProperties:@[ text(@"name"), friends ]];

    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:@[ playlist, song, person ]];
    return model;
}

/* An ordered relationship keeps its order through a migration - between
   SQLite files and memory - however the songs were inserted; friends stay
   each other's. */
- (void)testMigratePersistentStoreKeepsOrderAndBothSides
{
    var model = [self playlistModel];

    /* SQLite to SQLite, SQLite to memory, and memory to SQLite. */
    for (var types of CDEach(@[ @[ CDJSONStoreType, CDJSONStoreType ], @[ CDJSONStoreType, CPInMemoryStoreType ],
                              @[ CPInMemoryStoreType, CDJSONStoreType ] ])) {
        var source = types[0], type = types[1];
        var from = [self temporarySQLiteURL], to = [self temporarySQLiteURL];
        var psc = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
        var error = nil;
        var store = [psc addPersistentStoreWithType:source configuration:nil
                                                               URL:[source isEqualToString:CPInMemoryStoreType] ? nil : from
                                                           options:nil error:@ref(error)];
        [self assertNotNull:store];

        var context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
        [context setPersistentStoreCoordinator:psc];
        var mix = [CPEntityDescription insertNewObjectForEntityForName:@"Playlist" inManagedObjectContext:context];
        [mix setValue:@"mix" forKey:@"name"];
        var order = @[ @"third", @"first", @"second", @"fourth" ];
        for (var title of CDEach(order)) {
            var track = [CPEntityDescription insertNewObjectForEntityForName:@"Song" inManagedObjectContext:context];
            [track setValue:title forKey:@"title"];
            [[mix mutableOrderedSetValueForKey:@"songs"] addObject:track];
        }
        var ann = [CPEntityDescription insertNewObjectForEntityForName:@"Person" inManagedObjectContext:context];
        [ann setValue:@"ann" forKey:@"name"];
        var bob = [CPEntityDescription insertNewObjectForEntityForName:@"Person" inManagedObjectContext:context];
        [bob setValue:@"bob" forKey:@"name"];
        [[ann mutableSetValueForKey:@"friends"] addObject:bob];
        [self assertTrue:[context save:@ref(error)]];

        var moved = [psc migratePersistentStore:store
                                                         toURL:[type isEqualToString:CPInMemoryStoreType] ? nil : to
                                                       options:nil
                                                      withType:type
                                                         error:@ref(error)];
        [self assertNotNull:moved];

        /* Read through the coordinator that now has only the new store. */
        var reader = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
        [reader setPersistentStoreCoordinator:psc];
        var list = [[reader executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Playlist"] error:@ref(error)] firstObject];
        [self assert:order equals:[[[list valueForKey:@"songs"] array] valueForKey:@"title"]];

        var people = [CPFetchRequest fetchRequestWithEntityName:@"Person"];
        [people setSortDescriptors:@[ [CPSortDescriptor sortDescriptorWithKey:@"name" ascending:YES] ]];
        var found = [reader executeFetchRequest:people error:@ref(error)];
        [self assert:2 equals:[found count]];
        [self assert:[CPSet setWithObject:@"bob"] equals:[[found[0] valueForKey:@"friends"] valueForKey:@"name"]];
        [self assert:[CPSet setWithObject:@"ann"] equals:[[found[1] valueForKey:@"friends"] valueForKey:@"name"]];

        [self removeSQLiteAt:from];
        [self removeSQLiteAt:to];
    }
}


/* More songs than one batch of a migration holds, in one playlist: all of
   them arrive, in order. */
- (void)testMigratingALargeStoreKeepsEverythingInOrder
{
    var model = [self playlistModel];
    var from = [self temporarySQLiteURL], to = [self temporarySQLiteURL];
    var psc = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    var error = nil;
    var store = [psc addPersistentStoreWithType:CDJSONStoreType configuration:nil URL:from options:nil error:@ref(error)];
    var context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [context setPersistentStoreCoordinator:psc];
    var all = [CPEntityDescription insertNewObjectForEntityForName:@"Playlist" inManagedObjectContext:context];
    [all setValue:@"all" forKey:@"name"];
    var order = [CPMutableArray array];
    for (var n = 0; n < 2500; n++) {
        var title = [CPString stringWithFormat:@"%04lu", ((n * 7919) % 2500)];
        var track = [CPEntityDescription insertNewObjectForEntityForName:@"Song" inManagedObjectContext:context];
        [track setValue:title forKey:@"title"];
        [[all mutableOrderedSetValueForKey:@"songs"] addObject:track];
        [order addObject:title];
    }
    [self assertTrue:[context save:@ref(error)]];

    [self assertNotNull:[psc migratePersistentStore:store toURL:to options:nil withType:CDJSONStoreType error:@ref(error)]];

    var other = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    [self assertNotNull:[other addPersistentStoreWithType:CDJSONStoreType configuration:nil URL:to options:nil error:@ref(error)]];
    var reader = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [reader setPersistentStoreCoordinator:other];
    [self assert:2500 equals:[reader countForFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Song"] error:nil]];
    var list = [[reader executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Playlist"] error:@ref(error)] firstObject];
    [self assert:order equals:[[[list valueForKey:@"songs"] array] valueForKey:@"title"]];

    [self removeSQLiteAt:from];
    [self removeSQLiteAt:to];
}

/* Things whose names a stricter version of the model refuses: a store
   holds them under the lax one, and the strict one - with the same version
   hash - opens it, but cannot save copies of them. */
- thingModelStrict:strict
{
    var name = [[CPAttributeDescription alloc] init];
    [name setName:@"name"];
    [name setAttributeType:CPStringAttributeType];
    [name setOptional:YES];
    if (strict)
        [name setValidationPredicates:@[ [CPPredicate predicateWithFormat:@"length > 3"] ]
               withValidationWarnings:@[ @"too short" ]];
    var thing = [[CPEntityDescription alloc] init];
    [thing setName:@"Thing"];
    [thing setProperties:@[ name ]];
    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:@[ thing ]];
    return model;
}

- (void)putThingsNamed:names inStoreAt:url
{
    var psc = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:[self thingModelStrict:NO]];
    var error = nil;
    [self assertNotNull:[psc addPersistentStoreWithType:CDJSONStoreType configuration:nil URL:url options:nil error:@ref(error)]];
    var context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [context setPersistentStoreCoordinator:psc];
    for (var name of CDEach(names))
        [[CPEntityDescription insertNewObjectForEntityForName:@"Thing" inManagedObjectContext:context] setValue:name forKey:@"name"];
    [self assertTrue:[context save:@ref(error)]];
    [self assertTrue:[psc removePersistentStore:[[psc persistentStores] firstObject] error:@ref(error)]];
}

- namesOfThingsAt:url
{
    var psc = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:[self thingModelStrict:NO]];
    var error = nil;
    [self assertNotNull:[psc addPersistentStoreWithType:CDJSONStoreType configuration:nil URL:url options:nil error:@ref(error)]];
    var context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [context setPersistentStoreCoordinator:psc];
    var fetch = [CPFetchRequest fetchRequestWithEntityName:@"Thing"];
    [fetch setSortDescriptors:@[ [CPSortDescriptor sortDescriptorWithKey:@"name" ascending:YES] ]];
    var names = [[context executeFetchRequest:fetch error:@ref(error)] valueForKey:@"name"];
    [psc removePersistentStore:[[psc persistentStores] firstObject] error:nil];
    return names;
}

/* A migration that cannot save the copies fails, and the old store stays
   in the coordinator; a store that was there already is left as it was,
   and a new one holds nothing. */
- (void)testAFailedMigrationChangesNothing
{
    for (var targetExisted of CDEach(@[ NO, YES ])) {
        var from = [self temporarySQLiteURL], to = [self temporarySQLiteURL];
        [self putThingsNamed:@[ @"long enough", @"ab" ] inStoreAt:from];
        if ([targetExisted boolValue])
            [self putThingsNamed:@[ @"already here" ] inStoreAt:to];

        var psc = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:[self thingModelStrict:YES]];
        var error = nil;
        var store = [psc addPersistentStoreWithType:CDJSONStoreType configuration:nil URL:from options:nil error:@ref(error)];
        [self assertNotNull:store];

        error = nil;
        [self assertNull:[psc migratePersistentStore:store toURL:to options:nil withType:CDJSONStoreType error:@ref(error)]];
        [self assertNotNull:error];
        [self assert:@[ store ] equals:[psc persistentStores] message:@"the old store is still the coordinator's"];
        [psc removePersistentStore:store error:nil];

        [self assert:[targetExisted boolValue] ? @[ @"already here" ] : @[] equals:[self namesOfThingsAt:to]];
        [self assert:2 equals:[[self namesOfThingsAt:from] count]];

        [self removeSQLiteAt:from];
        [self removeSQLiteAt:to];
    }
}

@end
