@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"

// Translated from FreeCoreData's Tests/NSTransientRelationshipTests.m (CPTransientRelationshipTest).
/* CPTransientRelationshipTests - relationships marked transient: kept
   and tracked in memory (inverse maintenance, change tracking,
   surviving a save), never written to or read from the store, and
   invisible to store compatibility.  These compile on macOS against
   Apple CoreData, so every semantic asserted here is arbitrated by
   Apple's implementation. */



@implementation CPTransientRelationshipTest : OJTestCase
{
    CPManagedObjectModel model @accessors;
    CPPersistentStoreCoordinator psc @accessors;
    CPString storePath @accessors;
    CPManagedObjectContext ctx @accessors;
}

/* Note{text, cachedSummary(TRANSIENT)} <-tags(TRANSIENT, to-many)->
   Tag{label, owner(TRANSIENT, to-one)}.  When includeTransients is NO
   the same entities carry only the persistent attributes, for the
   compatibility test. */
- makeModelIncludingTransients:includeTransients
{
    var text = [[CPAttributeDescription alloc] init];
    [text setName:@"text"];
    [text setAttributeType:CPStringAttributeType];
    [text setOptional:YES];

    var label = [[CPAttributeDescription alloc] init];
    [label setName:@"label"];
    [label setAttributeType:CPStringAttributeType];
    [label setOptional:YES];

    var note = [[CPEntityDescription alloc] init];
    [note setName:@"Note"];
    [note setManagedObjectClassName:@"CPManagedObject"];

    var tag = [[CPEntityDescription alloc] init];
    [tag setName:@"Tag"];
    [tag setManagedObjectClassName:@"CPManagedObject"];

    var noteProperties = [CPMutableArray arrayWithObject:text];
    var tagProperties = [CPMutableArray arrayWithObject:label];

    if (includeTransients) {
        var summary = [[CPAttributeDescription alloc] init];
        [summary setName:@"cachedSummary"];
        [summary setAttributeType:CPStringAttributeType];
        [summary setOptional:YES];
        [summary setTransient:YES];
        [noteProperties addObject:summary];

        var tags = [[CPRelationshipDescription alloc] init];
        [tags setName:@"tags"];
        [tags setDestinationEntity:tag];
        [tags setMaxCount:0];
        [tags setOptional:YES];
        [tags setDeleteRule:CPNullifyDeleteRule];
        [tags setTransient:YES];

        var owner = [[CPRelationshipDescription alloc] init];
        [owner setName:@"owner"];
        [owner setDestinationEntity:note];
        [owner setMaxCount:1];
        [owner setOptional:YES];
        [owner setDeleteRule:CPNullifyDeleteRule];
        [owner setTransient:YES];

        [tags setInverseRelationship:owner];
        [owner setInverseRelationship:tags];
        [noteProperties addObject:tags];
        [tagProperties addObject:owner];
    }

    [note setProperties:noteProperties];
    [tag setProperties:tagProperties];

    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:[CPArray arrayWithObjects:note, tag, nil]];
    return model;
}

- (void)setUp
{
    [self setModel:[self makeModelIncludingTransients:YES]];
    [self setPsc:[[CPPersistentStoreCoordinator alloc]
                   initWithManagedObjectModel:[self model]]];
    [self setStorePath:[CPTemporaryDirectory() stringByAppendingPathComponent:
        [CPString stringWithFormat:@"transient-%@.sqlite",
         [[CPProcessInfo processInfo] globallyUniqueString]]]];
    var err = nil;
    [self assertNotNull:[[self psc]
        addPersistentStoreWithType:CPInMemoryStoreType
                     configuration:nil
                               URL:[CPURL fileURLWithPath:[self storePath]]
                           options:nil
                             error:@ref(err)]];

    [self setCtx:[[CPManagedObjectContext alloc]
        initWithConcurrencyType:CPMainQueueConcurrencyType]];
    [[self ctx] setPersistentStoreCoordinator:[self psc]];
}

- (void)tearDown
{
    [self setCtx:nil];
    for (var store of CDEach([[[self psc] persistentStores] copy]))
        [[self psc] removePersistentStore:store error:nil];
    [self setPsc:nil];
    [self setModel:nil];
    if ([self storePath]) {
        var fm = [CPFileManager defaultManager];
        [fm removeItemAtPath:[self storePath] error:nil];
        [fm removeItemAtPath:[[self storePath] stringByAppendingString:@"-wal"] error:nil];
        [fm removeItemAtPath:[[self storePath] stringByAppendingString:@"-shm"] error:nil];
    }
}

/* One note with two tags wired through the transient relationship. */
- makeTaggedNote
{
    var note = [CPEntityDescription
        insertNewObjectForEntityForName:@"Note" inManagedObjectContext:[self ctx]];
    [note setValue:@"body" forKey:@"text"];

    for (var label of CDEach(@[ @"red", @"blue" ])) {
        var tag = [CPEntityDescription
            insertNewObjectForEntityForName:@"Tag" inManagedObjectContext:[self ctx]];
        [tag setValue:label forKey:@"label"];
        [[note mutableSetValueForKey:@"tags"] addObject:tag];
    }
    return note;
}

/* ---------------------------------------------------------------- */

- (void)testInverseMaintenanceWorksInMemory
{
    var note = [self makeTaggedNote];
    var tags = [note valueForKey:@"tags"];

    [self assert:2 equals:[tags count]];
    for (var tag of CDEach(tags))
        [self assert:note equals:[tag valueForKey:@"owner"] message:@"the transient inverse is maintained like any other"];

    var red = nil;
    for (var tag of CDEach(tags))
        if ([[tag valueForKey:@"label"] isEqual:@"red"])
            red = tag;
    [[note mutableSetValueForKey:@"tags"] removeObject:red];
    [self assertNull:[red valueForKey:@"owner"] message:@"removal clears the transient inverse"];
    [self assert:1 equals:[[note valueForKey:@"tags"] count]];
}

- (void)testTransientValuesSurviveASave
{
    var note = [self makeTaggedNote];
    [note setValue:@"two colors" forKey:@"cachedSummary"];

    var err = nil;
    [self assertTrue:[[self ctx] save:@ref(err)]];

    [self assert:2 equals:[[note valueForKey:@"tags"] count] message:@"a transient relationship keeps its value across a save"];
    [self assert:@"two colors" equals:[note valueForKey:@"cachedSummary"] message:@"a transient attribute keeps its value across a save"];
    [self assertFalse:[note hasChanges] message:@"the save cleaned the object"];

    /* And across a second save touching something persistent. */
    [note setValue:@"edited" forKey:@"text"];
    [self assertTrue:[[self ctx] save:@ref(err)]];
    [self assert:2 equals:[[note valueForKey:@"tags"] count]];
    [self assert:@"two colors" equals:[note valueForKey:@"cachedSummary"]];
}

- (void)testTransientChangesCountAsChanges
{
    var note = [self makeTaggedNote];
    var err = nil;
    [self assertTrue:[[self ctx] save:@ref(err)]];
    [self assertFalse:[[self ctx] hasChanges]];

    [note setValue:@"a summary" forKey:@"cachedSummary"];
    [self assertTrue:[note hasChanges] message:@"changing a transient property dirties the object"];
    /* Arbitrated on macOS: -changedValues reports PERSISTENT
       properties only (as its documentation says) - the transient
       change dirties the object without ever appearing there. */
    [self assertNull:[[note changedValues] objectForKey:@"cachedSummary"]];
    [self assertTrue:[[self ctx] save:@ref(err)]];
    [self assertFalse:[note hasChanges]];
}

- (void)fileStore_testTransientRelationshipsAreNotPersisted
{
    [self makeTaggedNote];
    var err = nil;
    [self assertTrue:[[self ctx] save:@ref(err)]];

    /* A separate stack over the same file: the rows are there, the
       transient wiring is not. */
    var psc2 = [[CPPersistentStoreCoordinator alloc]
        initWithManagedObjectModel:[self model]];
    [self assertNotNull:[psc2 addPersistentStoreWithType:CPInMemoryStoreType
                                       configuration:nil
                                                 URL:[CPURL fileURLWithPath:[self storePath]]
                                             options:nil
                                               error:@ref(err)]];
    var fresh = [[CPManagedObjectContext alloc]
        initWithConcurrencyType:CPMainQueueConcurrencyType];
    [fresh setPersistentStoreCoordinator:psc2];

    var notes = [fresh executeFetchRequest:
        [CPFetchRequest fetchRequestWithEntityName:@"Note"] error:@ref(err)];
    var tags = [fresh executeFetchRequest:
        [CPFetchRequest fetchRequestWithEntityName:@"Tag"] error:@ref(err)];
    [self assert:1 equals:[notes count]];
    [self assert:2 equals:[tags count] message:@"the tag OBJECTS are persistent; only the relationship is transient"];

    [self assert:0 equals:([[[notes objectAtIndex:0] valueForKey:@"tags"] count]) || 0 message:@"the transient relationship does not come back from the store"];
    [self assertNull:[[tags objectAtIndex:0] valueForKey:@"owner"]];
    [self assertNull:[[notes objectAtIndex:0] valueForKey:@"cachedSummary"]];

    for (var store of CDEach([[psc2 persistentStores] copy]))
        [psc2 removePersistentStore:store error:nil];
}

- (void)fileStore_testRefreshResetsTransientValues
{
    var note = [self makeTaggedNote];
    [note setValue:@"summary" forKey:@"cachedSummary"];
    var err = nil;
    [self assertTrue:[[self ctx] save:@ref(err)]];

    [[self ctx] refreshObject:note mergeChanges:NO];

    [self assert:0 equals:([[note valueForKey:@"tags"] count]) || 0 message:@"a refresh re-faults from the store, which has no transient values"];
    [self assertNull:[note valueForKey:@"cachedSummary"]];
    [self assert:@"body" equals:[note valueForKey:@"text"] message:@"persistent values come back"];
}

- (void)testTransientValuesRideAChildSave
{
    var child = [[CPManagedObjectContext alloc]
        initWithConcurrencyType:CPMainQueueConcurrencyType];
    [child setParentContext:[self ctx]];

    var note = [CPEntityDescription
        insertNewObjectForEntityForName:@"Note" inManagedObjectContext:child];
    [note setValue:@"from child" forKey:@"text"];
    var tag = [CPEntityDescription
        insertNewObjectForEntityForName:@"Tag" inManagedObjectContext:child];
    [tag setValue:@"green" forKey:@"label"];
    [[note mutableSetValueForKey:@"tags"] addObject:tag];

    var err = nil;
    [self assertTrue:[child save:@ref(err)]];

    var parentNotes = [[self ctx] executeFetchRequest:
        [CPFetchRequest fetchRequestWithEntityName:@"Note"] error:@ref(err)];
    [self assert:1 equals:[parentNotes count]];

    var parentTags = [[parentNotes objectAtIndex:0] valueForKey:@"tags"];
    [self assert:1 equals:[parentTags count] message:@"the transient relationship rides the child save into the parent"];
    [self assert:@"green" equals:[[parentTags anyObject] valueForKey:@"label"]];

    [self assertTrue:[[self ctx] save:@ref(err)]];
    [self assert:1 equals:[[[parentNotes objectAtIndex:0] valueForKey:@"tags"] count] message:@"and survives the root save too"];
}

- (void)testTransientPropertiesDoNotAffectStoreCompatibility
{
    /* The same two entities without any transient properties hash and
       open identically: adding transients never demands a migration. */
    var bare = [self makeModelIncludingTransients:NO];

    [self assert:[[[[bare entitiesByName] objectForKey:@"Note"] versionHash] description] equals:[[[[[self model] entitiesByName] objectForKey:@"Note"] versionHash] description] message:@"transient properties are not part of the entity version hash"];

    /* A store written by the transient-free model opens under the
       transient-bearing one with migration disabled. */
    var barePath = [CPTemporaryDirectory() stringByAppendingPathComponent:
        [CPString stringWithFormat:@"transient-bare-%@.sqlite",
         [[CPProcessInfo processInfo] globallyUniqueString]]];
    var writer = [[CPPersistentStoreCoordinator alloc]
        initWithManagedObjectModel:bare];
    var err = nil;
    [self assertNotNull:[writer addPersistentStoreWithType:CPInMemoryStoreType
                                         configuration:nil
                                                   URL:[CPURL fileURLWithPath:barePath]
                                               options:nil
                                                 error:@ref(err)]];
    for (var store of CDEach([[writer persistentStores] copy]))
        [writer removePersistentStore:store error:nil];

    var reader = [[CPPersistentStoreCoordinator alloc]
        initWithManagedObjectModel:[self model]];
    var noMigration = [CPDictionary
        dictionaryWithObject:[CPNumber numberWithBool:NO]
                      forKey:CPMigratePersistentStoresAutomaticallyOption];
    [self assertNotNull:[reader addPersistentStoreWithType:CPInMemoryStoreType
                                         configuration:nil
                                                   URL:[CPURL fileURLWithPath:barePath]
                                               options:noMigration
                                                 error:@ref(err)]];

    for (var store of CDEach([[reader persistentStores] copy]))
        [reader removePersistentStore:store error:nil];
    var fm = [CPFileManager defaultManager];
    [fm removeItemAtPath:barePath error:nil];
    [fm removeItemAtPath:[barePath stringByAppendingString:@"-wal"] error:nil];
    [fm removeItemAtPath:[barePath stringByAppendingString:@"-shm"] error:nil];
}

@end
