@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"
@import "CDIndexedDBTestSupport.j"

// Translated from FreeCoreData's Tests/NSBatchRequestTests.m (CPBatchRequestTest).
/* CPBatchRequestTests - CPBatchInsertRequest / CPBatchUpdateRequest /
   CPBatchDeleteRequest through executeRequest:error: on the SQLite
   store, and mergeChangesFromRemoteContextSave:intoContexts:.  These
   compile on macOS against Apple CoreData, so every semantic asserted
   here is arbitrated by Apple's implementation. */



@implementation CPBatchRequestTest : OJTestCase
{
    CPManagedObjectModel model @accessors;
    CPPersistentStoreCoordinator psc @accessors;
    CPString storePath @accessors;
    CPManagedObjectContext ctx @accessors;
}

- makeModel
{
    var text = [[CPAttributeDescription alloc] init];
    [text setName:@"text"];
    [text setAttributeType:CPStringAttributeType];
    [text setOptional:YES];

    var rank = [[CPAttributeDescription alloc] init];
    [rank setName:@"rank"];
    [rank setAttributeType:CPInteger64AttributeType];
    [rank setOptional:YES];
    [rank setDefaultValue:[CPNumber numberWithLongLong:7]];

    var note = [[CPEntityDescription alloc] init];
    [note setName:@"Note"];
    [note setManagedObjectClassName:@"CPManagedObject"];
    [note setProperties:[CPArray arrayWithObjects:text, rank, nil]];

    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:[CPArray arrayWithObject:note]];
    return model;
}

- (void)setUp
{
    [self setModel:[self makeModel]];
    [self setPsc:[[CPPersistentStoreCoordinator alloc]
                   initWithManagedObjectModel:[self model]]];
    [self setStorePath:[CPTemporaryDirectory() stringByAppendingPathComponent:
        [CPString stringWithFormat:@"batch-%@.sqlite",
         [[CPProcessInfo processInfo] globallyUniqueString]]]];
    var err = nil;
    [self assertNotNull:[[self psc]
        addPersistentStoreWithType:CDIDBTestStoreType
                     configuration:nil
                               URL:[CPURL fileURLWithPath:[self storePath]]
                           options:nil
                             error:@ref(err)]];

    /* XCTest runs on the main thread, which is a main-queue context's
       own queue, so the context is used directly (the viewContext
       pattern). */
    [self setCtx:[[CPManagedObjectContext alloc]
        initWithConcurrencyType:CPMainQueueConcurrencyType]];
    [[self ctx] setPersistentStoreCoordinator:[self psc]];
}

- (void)tearDown
{
    [self setCtx:nil];
    /* Close the store before unlinking its file: deleting a live
       SQLite database is an API violation on macOS ("vnode unlinked
       while in use"). */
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

/* Saves one Note per string through the ordinary context machinery. */
- seedTexts:texts
{
    var objects = [CPMutableArray array];
    for (var text of CDEach(texts)) {
        var note = [CPEntityDescription
            insertNewObjectForEntityForName:@"Note"
                     inManagedObjectContext:[self ctx]];
        [note setValue:text forKey:@"text"];
        [objects addObject:note];
    }
    var err = nil;
    [self assertTrue:[[self ctx] save:@ref(err)]];
    return objects;
}

- fetchTextsSortedInFreshContext
{
    var fresh = [[CPManagedObjectContext alloc]
        initWithConcurrencyType:CPMainQueueConcurrencyType];
    [fresh setPersistentStoreCoordinator:[self psc]];

    var fetch = [CPFetchRequest fetchRequestWithEntityName:@"Note"];
    [fetch setSortDescriptors:[CPArray arrayWithObject:
        [CPSortDescriptor sortDescriptorWithKey:@"text" ascending:YES]]];
    var err = nil;
    var rows = [fresh executeFetchRequest:fetch error:@ref(err)];
    [self assertNotNull:rows];

    var texts = [CPMutableArray array];
    for (var row of CDEach(rows))
        [texts addObject:[row valueForKey:@"text"]];
    return texts;
}

/* ---------------------------------------------------------------- */

- (void)testBatchRequestShapes
{
    var insert = [[CPBatchInsertRequest alloc]
        initWithEntityName:@"Note"
                   objects:[CPArray arrayWithObject:
                               [CPDictionary dictionaryWithObject:@"x" forKey:@"text"]]];
    [self assert:CPBatchInsertRequestType equals:[insert requestType]];
    [self assert:@"Note" equals:[insert entityName]];
    [self assert:CPBatchInsertRequestResultTypeStatusOnly equals:[insert resultType]];

    var update = [[CPBatchUpdateRequest alloc]
        initWithEntityName:@"Note"];
    [self assert:CPBatchUpdateRequestType equals:[update requestType]];
    [self assert:@"Note" equals:[update entityName]];
    [self assert:CPStatusOnlyResultType equals:[update resultType]];

    var deletion = [[CPBatchDeleteRequest alloc]
        initWithFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Note"]];
    [self assert:CPBatchDeleteRequestType equals:[deletion requestType]];
    [self assert:CPBatchDeleteResultTypeStatusOnly equals:[deletion resultType]];
    [self assertNotNull:[deletion fetchRequest]];
}

- (void)testBatchInsertInsertsRowsBypassingTheContext
{
    var dicts = [CPArray arrayWithObjects:
        [CPDictionary dictionaryWithObject:@"a" forKey:@"text"],
        [CPDictionary dictionaryWithObject:@"b" forKey:@"text"],
        [CPDictionary dictionaryWithObject:@"c" forKey:@"text"],
        nil];
    var insert = [[CPBatchInsertRequest alloc]
        initWithEntityName:@"Note" objects:dicts];
    [insert setResultType:CPBatchInsertRequestResultTypeCount];

    var err = nil;
    var result =
        [[self ctx] executeRequest:insert error:@ref(err)];
    [self assertNotNull:result];
    [self assertTrue:[result isKindOfClass:[CPBatchInsertResult class]]];
    [self assert:[CPNumber numberWithUnsignedInteger:3] equals:[result result]];

    /* the context was bypassed entirely */
    [self assert:0 equals:([[[self ctx] insertedObjects] count]) || 0];
    [self assertFalse:[[self ctx] hasChanges]];

    [self assert:([CPArray arrayWithObjects:@"a", @"b", @"c", nil]) equals:[self fetchTextsSortedInFreshContext]];
}

- (void)testBatchInsertAppliesModelDefaultValues
{
    var insert = [[CPBatchInsertRequest alloc]
        initWithEntityName:@"Note"
                   objects:[CPArray arrayWithObject:
                               [CPDictionary dictionaryWithObject:@"defaulted" forKey:@"text"]]];
    var err = nil;
    [self assertNotNull:[[self ctx] executeRequest:insert error:@ref(err)]];

    var fetch = [CPFetchRequest fetchRequestWithEntityName:@"Note"];
    var rows = [[self ctx] executeFetchRequest:fetch error:@ref(err)];
    [self assert:1 equals:[rows count]];
    [self assert:[CPNumber numberWithLongLong:7] equals:[[rows objectAtIndex:0] valueForKey:@"rank"] message:@"attributes absent from the dictionary take the model default"];
}

- (void)testBatchInsertObjectIDResultsAreUsable
{
    var insert = [[CPBatchInsertRequest alloc]
        initWithEntityName:@"Note"
                   objects:[CPArray arrayWithObjects:
                               [CPDictionary dictionaryWithObject:@"one" forKey:@"text"],
                               [CPDictionary dictionaryWithObject:@"two" forKey:@"text"],
                               nil]];
    [insert setResultType:CPBatchInsertRequestResultTypeObjectIDs];

    var err = nil;
    var result =
        [[self ctx] executeRequest:insert error:@ref(err)];
    [self assertNotNull:result];

    var objectIDs = [result result];
    [self assert:2 equals:[objectIDs count]];

    var texts = [CPMutableSet set];
    for (var objectID of CDEach(objectIDs)) {
        [self assertFalse:[objectID isTemporaryID]];
        var object = [[self ctx] existingObjectWithID:objectID error:@ref(err)];
        [self assertNotNull:object];
        [texts addObject:[object valueForKey:@"text"]];
    }
    [self assert:([CPSet setWithObjects:@"one", @"two", nil]) equals:texts];
}

- (void)testBatchInsertDictionaryHandler
{
    var index = 0;
    var insert = [[CPBatchInsertRequest alloc]
        initWithEntityName:@"Note"
         dictionaryHandler:function(obj)
{
             if (index == 2)
                 return YES;   /* done; this dictionary is not inserted */
             [obj setObject:[CPString stringWithFormat:@"row-%d", index]
                     forKey:@"text"];
             index++;
             return NO;
         }];
    [insert setResultType:CPBatchInsertRequestResultTypeCount];

    var err = nil;
    var result =
        [[self ctx] executeRequest:insert error:@ref(err)];
    [self assertNotNull:result];
    [self assert:[CPNumber numberWithUnsignedInteger:2] equals:[result result]];
    [self assert:([CPArray arrayWithObjects:@"row-0", @"row-1", nil]) equals:[self fetchTextsSortedInFreshContext]];
}

- (void)testBatchUpdateUpdatesTheStoreButNotLoadedObjects
{
    var seeded = [self seedTexts:[CPArray arrayWithObjects:@"a", @"b", @"c", nil]];
    var b = [seeded objectAtIndex:1];

    var update = [[CPBatchUpdateRequest alloc]
        initWithEntityName:@"Note"];
    [update setPredicate:[CPPredicate predicateWithFormat:@"text == %@", @"b"]];
    [update setPropertiesToUpdate:[CPDictionary dictionaryWithObject:
        [CPExpression expressionForConstantValue:@"B"] forKey:@"text"]];
    [update setResultType:CPUpdatedObjectsCountResultType];

    var err = nil;
    var result =
        [[self ctx] executeRequest:update error:@ref(err)];
    [self assertNotNull:result];
    [self assertTrue:[result isKindOfClass:[CPBatchUpdateResult class]]];
    [self assert:[CPNumber numberWithUnsignedInteger:1] equals:[result result]];

    /* the store has the new value... */
    [self assert:([CPArray arrayWithObjects:@"B", @"a", @"c", nil]) equals:[self fetchTextsSortedInFreshContext]];

    /* ...but the loaded object was bypassed and is stale */
    [self assert:@"b" equals:[b valueForKey:@"text"] message:@"batch updates bypass loaded contexts"];

    /* refreshing re-reads the row */
    [[self ctx] refreshObject:b mergeChanges:NO];
    [self assert:@"B" equals:[b valueForKey:@"text"]];
}

- (void)testBatchUpdateObjectIDsResult
{
    var seeded = [self seedTexts:[CPArray arrayWithObjects:@"a", @"b", nil]];
    var b = [seeded objectAtIndex:1];

    var update = [[CPBatchUpdateRequest alloc]
        initWithEntityName:@"Note"];
    [update setPredicate:[CPPredicate predicateWithFormat:@"text == %@", @"b"]];
    [update setPropertiesToUpdate:[CPDictionary dictionaryWithObject:@"B" forKey:@"text"]];
    [update setResultType:CPUpdatedObjectIDsResultType];

    var err = nil;
    var result =
        [[self ctx] executeRequest:update error:@ref(err)];
    [self assertNotNull:result];

    var objectIDs = [result result];
    [self assert:1 equals:[objectIDs count]];
    [self assert:[b objectID] equals:[objectIDs objectAtIndex:0]];
}

- (void)testBatchDeleteViaFetchRequest
{
    [self seedTexts:[CPArray arrayWithObjects:@"a", @"b", @"c", nil]];

    var fetch = [CPFetchRequest fetchRequestWithEntityName:@"Note"];
    [fetch setPredicate:[CPPredicate predicateWithFormat:@"text != %@", @"b"]];

    var deletion = [[CPBatchDeleteRequest alloc]
        initWithFetchRequest:fetch];
    [deletion setResultType:CPBatchDeleteResultTypeCount];

    var err = nil;
    var result =
        [[self ctx] executeRequest:deletion error:@ref(err)];
    [self assertNotNull:result];
    [self assertTrue:[result isKindOfClass:[CPBatchDeleteResult class]]];
    [self assert:[CPNumber numberWithUnsignedInteger:2] equals:[result result]];

    [self assert:[CPArray arrayWithObject:@"b"] equals:[self fetchTextsSortedInFreshContext]];
}

- (void)testBatchDeleteViaObjectIDs
{
    var seeded = [self seedTexts:[CPArray arrayWithObjects:@"keep", @"drop", nil]];
    var dropID = [[seeded objectAtIndex:1] objectID];

    var deletion = [[CPBatchDeleteRequest alloc]
        initWithObjectIDs:[CPArray arrayWithObject:dropID]];
    [deletion setResultType:CPBatchDeleteResultTypeCount];

    var err = nil;
    var result =
        [[self ctx] executeRequest:deletion error:@ref(err)];
    [self assertNotNull:result];
    [self assert:[CPNumber numberWithUnsignedInteger:1] equals:[result result]];

    [self assert:[CPArray arrayWithObject:@"keep"] equals:[self fetchTextsSortedInFreshContext]];
}

- (void)testBatchRequestsOnUnsupportedStoresReportAnError
{
    var memory = [[CPPersistentStoreCoordinator alloc]
        initWithManagedObjectModel:[self model]];
    var err = nil;
    [self assertNotNull:[memory addPersistentStoreWithType:CPInMemoryStoreType
                                         configuration:nil
                                                   URL:nil
                                               options:nil
                                                 error:@ref(err)]];

    var ctx = [[CPManagedObjectContext alloc]
        initWithConcurrencyType:CPMainQueueConcurrencyType];
    [ctx setPersistentStoreCoordinator:memory];

    var deletion = [[CPBatchDeleteRequest alloc]
        initWithFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Note"]];

    var batchErr = nil;
    var result = nil;
    try {
        result = [ctx executeRequest:deletion error:@ref(batchErr)];
    }
    catch (e) {
        /* also acceptable: some implementations raise instead */
        return;
    }
    [self assertNull:result message:@"batch requests need a SQLite store"];
    [self assertNotNull:batchErr];
}

- (void)testMergeChangesFromRemoteContextSaveRefreshesUpdates
{
    var seeded = [self seedTexts:[CPArray arrayWithObject:@"old"]];
    var object = [seeded objectAtIndex:0];

    var update = [[CPBatchUpdateRequest alloc]
        initWithEntityName:@"Note"];
    [update setPropertiesToUpdate:[CPDictionary dictionaryWithObject:@"new" forKey:@"text"]];
    [update setResultType:CPUpdatedObjectIDsResultType];

    var err = nil;
    var result =
        [[self ctx] executeRequest:update error:@ref(err)];
    [self assertNotNull:result];
    [self assert:@"old" equals:[object valueForKey:@"text"] message:@"stale before the merge"];

    [CPManagedObjectContext
        mergeChangesFromRemoteContextSave:[CPDictionary dictionaryWithObject:[result result]
                                                                      forKey:CPUpdatedObjectsKey]
                             intoContexts:[CPArray arrayWithObject:[self ctx]]];

    [self assert:@"new" equals:[object valueForKey:@"text"] message:@"the merge refreshes registered objects from the store"];
}

- (void)testMergeChangesFromRemoteContextSaveAppliesDeletes
{
    var seeded = [self seedTexts:[CPArray arrayWithObject:@"doomed"]];
    var object = [seeded objectAtIndex:0];

    var deletion = [[CPBatchDeleteRequest alloc]
        initWithObjectIDs:[CPArray arrayWithObject:[object objectID]]];
    [deletion setResultType:CPBatchDeleteResultTypeObjectIDs];

    var err = nil;
    var result =
        [[self ctx] executeRequest:deletion error:@ref(err)];
    [self assertNotNull:result];
    [self assert:1 equals:[[result result] count]];

    [CPManagedObjectContext
        mergeChangesFromRemoteContextSave:[CPDictionary dictionaryWithObject:[result result]
                                                                      forKey:CPDeletedObjectsKey]
                             intoContexts:[CPArray arrayWithObject:[self ctx]]];

    [self assertTrue:[object isDeleted] message:@"the merge marks registered instances of remotely deleted rows as deleted"];
}

@end
