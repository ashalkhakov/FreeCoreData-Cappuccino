@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

/* IndexedDB under Node is the fake-indexeddb package's, which answers in
   setImmediate's turns.  A test cannot give its turn up and come back, so
   those turns are kept here and taken when the test waits
   (CDIDBWaitFor): what a browser does between events. */
var CDIDBPendingTurns = [];

/* Objective-J's code runs with a global object of its own under Node:
   the package is loaded with Node's, where it looks for setImmediate, and
   what it defines is brought over. */
var CDIDBNodeGlobal = process.mainModule.require("vm").runInThisContext("globalThis");

CDIDBNodeGlobal.setImmediate = function(turn)
{
    CDIDBPendingTurns.push(turn);
};

var CDIDBPackage = process.mainModule.require(process.cwd() + "/node_modules/fake-indexeddb");

indexedDB = CDIDBPackage.indexedDB;
IDBObjectStore = CDIDBPackage.IDBObjectStore;
IDBDatabase = CDIDBPackage.IDBDatabase;

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"

function CDIDBWaitFor(condition)
{
    for (var turns = 0; turns < 100000 && !condition(); turns++)
    {
        if (CDIDBPendingTurns.length)
            CDIDBPendingTurns.shift()();
        else
            [[CPRunLoop mainRunLoop] limitDateForMode:CPDefaultRunLoopMode];
    }

    return !!condition();
}

/* Every turn there is: what was asked of the database is done. */
function CDIDBSettle()
{
    while (CDIDBPendingTurns.length)
        CDIDBPendingTurns.shift()();
}

var CDIDBStoreNumber = 0;

/* The store a browser keeps (CoreData/CDIndexedDBPersistentStore.j). */
@implementation CDIndexedDBPersistentStoreTest : OJTestCase
{
    CPManagedObjectModel model;
    CPURL                url;
    int                  written;
    CPArray              failures;
}

- (void)setUp
{
    var title = [[CPAttributeDescription alloc] init];
    [title setName:@"title"];
    [title setAttributeType:CPStringAttributeType];
    [title setOptional:YES];

    var made = [[CPAttributeDescription alloc] init];
    [made setName:@"made"];
    [made setAttributeType:CPDateAttributeType];
    [made setOptional:YES];

    var text = [[CPAttributeDescription alloc] init];
    [text setName:@"text"];
    [text setAttributeType:CPStringAttributeType];
    [text setOptional:YES];

    var folder = [[CPEntityDescription alloc] init];
    [folder setName:@"Folder"];
    [folder setManagedObjectClassName:@"CPManagedObject"];

    var item = [[CPEntityDescription alloc] init];
    [item setName:@"Item"];
    [item setManagedObjectClassName:@"CPManagedObject"];

    var items = [[CPRelationshipDescription alloc] init];
    [items setName:@"items"];
    [items setDestinationEntity:item];
    [items setMaxCount:0];
    [items setOptional:YES];
    [items setDeleteRule:CPCascadeDeleteRule];

    var owner = [[CPRelationshipDescription alloc] init];
    [owner setName:@"folder"];
    [owner setDestinationEntity:folder];
    [owner setMaxCount:1];
    [owner setOptional:YES];
    [items setInverseRelationship:owner];
    [owner setInverseRelationship:items];

    [folder setProperties:[title, made, items]];
    [item setProperties:[text, owner]];

    model = [[CPManagedObjectModel alloc] init];
    [model setEntities:[folder, item]];

    url = [CPURL URLWithString:@"coredata://stores/test-" + (++CDIDBStoreNumber)];
    written = 0;
    failures = [];

    [[CPNotificationCenter defaultCenter] addObserver:self selector:@selector(storeDidWrite:) name:CDIndexedDBStoreDidWriteNotification object:nil];
    [[CPNotificationCenter defaultCenter] addObserver:self selector:@selector(storeDidFail:) name:CDIndexedDBStoreDidFailToWriteNotification object:nil];
}

- (void)tearDown
{
    [[CPNotificationCenter defaultCenter] removeObserver:self];
    CDIDBSettle();
}

- (void)storeDidWrite:(CPNotification)note
{
    written++;
}

- (void)storeDidFail:(CPNotification)note
{
    failures.push([[note userInfo] objectForKey:CPUnderlyingErrorKey]);
}

/* A context on a coordinator whose store at the URL was added, as an
   application opens its store. */
- (CPManagedObjectContext)openedContext
{
    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model],
        description = [CPPersistentStoreDescription persistentStoreDescriptionWithURL:url],
        answered = NO,
        addError = nil;

    [description setType:CDIndexedDBStoreType];
    [coordinator addPersistentStoreWithDescription:description completionHandler:function(aDescription, error)
    {
        answered = YES;
        addError = error;
    }];

    [self assertFalse:answered message:@"the database is not read within the event"];
    [self assertTrue:CDIDBWaitFor(function() { return answered; }) message:@"the handler is called"];
    [self assertNull:addError message:[addError description]];
    [self assert:1 equals:[[coordinator persistentStores] count]];

    var context = [[CPManagedObjectContext alloc] init];

    [context setPersistentStoreCoordinator:coordinator];

    return context;
}

- (void)save:(CPManagedObjectContext)context
{
    var error = nil,
        before = written;

    [self assertTrue:[context save:@ref(error)] message:[error description]];
    [self assert:before equals:written message:@"-save: answers before the database has it"];
    [self assertTrue:CDIDBWaitFor(function() { return written > before || failures.length > 0; })];
    [self assert:[] equals:failures];
}

- (CPArray)fetch:(CPString)entityName in:(CPManagedObjectContext)context
{
    var request = [CPFetchRequest fetchRequestWithEntityName:entityName];

    [request setSortDescriptors:[[CPSortDescriptor sortDescriptorWithKey:(entityName === @"Folder") ? @"title" : @"text" ascending:YES]]];

    return [context executeFetchRequest:request error:nil];
}

- (CPManagedObject)insertFolder:(CPString)title withItems:(CPArray)texts in:(CPManagedObjectContext)context
{
    var folder = [CPEntityDescription insertNewObjectForEntityForName:@"Folder" inManagedObjectContext:context];

    [folder setValue:title forKey:@"title"];

    for (var index = 0; index < texts.length; index++)
    {
        var item = [CPEntityDescription insertNewObjectForEntityForName:@"Item" inManagedObjectContext:context];

        [item setValue:texts[index] forKey:@"text"];
        [item setValue:folder forKey:@"folder"];
    }

    return folder;
}

- (void)testItIsRegisteredAndThereIsADatabase
{
    [self assertTrue:[CDIndexedDBPersistentStore isAvailable]];
    [self assert:[CDIndexedDBPersistentStore class] equals:[[CPPersistentStoreCoordinator registeredStoreTypes] objectForKey:CDIndexedDBStoreType]];
    [self assert:CDIndexedDBStoreType equals:[[CPPersistentStoreDescription persistentStoreDescriptionWithURL:url] type]
         message:@"where there is IndexedDB it is the store nobody named a type for"];
}

- (void)testAddedAtOnceItIsRefused
{
    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model],
        error = nil;

    [self assertNull:[coordinator addPersistentStoreWithType:CDIndexedDBStoreType configuration:nil URL:url options:nil error:@ref(error)]];
    [self assertNotNull:error];
    [self assertTrue:[[error localizedDescription] rangeOfString:@"addPersistentStoreWithDescription"].location !== CPNotFound message:[error localizedDescription]];
    [self assert:0 equals:[[coordinator persistentStores] count]];
}

- (void)testWhatIsSavedIsThereWhenTheStoreIsOpenedAgain
{
    var context = [self openedContext],
        when = [CPDate dateWithTimeIntervalSinceReferenceDate:631152000],
        folder = [self insertFolder:@"inbox" withItems:[@"one", @"two"] in:context];

    [folder setValue:when forKey:@"made"];
    [self insertFolder:@"empty" withItems:[] in:context];
    [self save:context];

    var identifier = [[[context persistentStoreCoordinator] persistentStores][0] identifier],
        again = [self openedContext],
        folders = [self fetch:@"Folder" in:again];

    [self assert:[@"empty", @"inbox"] equals:[folders valueForKey:@"title"]];
    [self assert:when equals:[folders[1] valueForKey:@"made"]];
    [self assert:2 equals:[[folders[1] valueForKey:@"items"] count]];
    [self assert:0 equals:[[folders[0] valueForKey:@"items"] count]];

    var items = [self fetch:@"Item" in:again];

    [self assert:[@"one", @"two"] equals:[items valueForKey:@"text"]];
    [self assertTrue:[items[0] valueForKey:@"folder"] === folders[1]];
    [self assert:[[folder objectID] URIRepresentation] equals:[[folders[1] objectID] URIRepresentation] message:@"an object keeps its ID"];
    [self assert:identifier equals:[[[again persistentStoreCoordinator] persistentStores][0] identifier] message:@"and the store its UUID"];
}

- (void)testASaveWritesWhatItChangedAndNoMore
{
    var context = [self openedContext],
        folder = [self insertFolder:@"inbox" withItems:[@"one", @"two", @"three"] in:context];

    [self insertFolder:@"other" withItems:[@"four"] in:context];
    [self save:context];

    var store = [[context persistentStoreCoordinator] persistentStores][0],
        puts = [],
        deletes = [],
        put = IDBObjectStore.prototype.put,
        remove = IDBObjectStore.prototype.delete;

    IDBObjectStore.prototype.put = function(value, key)
    {
        puts.push(key);
        return put.apply(this, arguments);
    };
    IDBObjectStore.prototype.delete = function(key)
    {
        deletes.push(key);
        return remove.apply(this, arguments);
    };

    try
    {
        var one = [[self fetch:@"Item" in:context] filteredArrayUsingPredicate:[CPPredicate predicateWithFormat:@"text == 'one'"]][0];

        [one setValue:@"uno" forKey:@"text"];
        [self save:context];
        [self assert:2 equals:puts.length message:@"the item, and the store's header: " + puts.join(", ")];
        [self assertTrue:puts.indexOf("Item/" + [store referenceObjectForObjectID:[one objectID]]) !== -1 message:puts.join(", ")];
        [self assert:[] equals:deletes];

        /* A deleted object's record goes, and its folder's is written
           without it. */
        puts.length = 0;
        [context deleteObject:one];
        [self save:context];
        [self assert:["Item/" + [store referenceObjectForObjectID:[one objectID]]] equals:deletes];
        [self assert:2 equals:puts.length message:@"the folder and the header: " + puts.join(", ")];
        [self assertTrue:puts.indexOf("Folder/" + [store referenceObjectForObjectID:[folder objectID]]) !== -1 message:puts.join(", ")];
    }
    finally
    {
        IDBObjectStore.prototype.put = put;
        IDBObjectStore.prototype.delete = remove;
    }

    var again = [self openedContext];

    [self assert:[@"four", @"three", @"two"] equals:[[self fetch:@"Item" in:again] valueForKey:@"text"]];
    [self assert:2 equals:[[[self fetch:@"Folder" in:again][0] valueForKey:@"items"] count]];
}

- (void)testADeleteCascadesInTheDatabaseToo
{
    var context = [self openedContext],
        folder = [self insertFolder:@"inbox" withItems:[@"one", @"two"] in:context];

    [self insertFolder:@"kept" withItems:[@"three"] in:context];
    [self save:context];
    [context deleteObject:folder];
    [self save:context];

    var again = [self openedContext];

    [self assert:[@"kept"] equals:[[self fetch:@"Folder" in:again] valueForKey:@"title"]];
    [self assert:[@"three"] equals:[[self fetch:@"Item" in:again] valueForKey:@"text"]];
}

- (void)testAStoresMetadataIsKept
{
    var context = [self openedContext],
        coordinator = [context persistentStoreCoordinator],
        store = [coordinator persistentStores][0],
        metadata = [[coordinator metadataForPersistentStore:store] mutableCopy];

    [metadata setObject:@"mine" forKey:@"owner"];
    [coordinator setMetadata:metadata forPersistentStore:store];
    [self insertFolder:@"inbox" withItems:[] in:context];
    [self save:context];

    var again = [self openedContext],
        kept = [[again persistentStoreCoordinator] metadataForPersistentStore:[[again persistentStoreCoordinator] persistentStores][0]];

    [self assert:@"mine" equals:[kept objectForKey:@"owner"]];
    [self assert:CDIndexedDBStoreType equals:[kept objectForKey:CPStoreTypeKey]];
    [self assertNotNull:[kept objectForKey:CPStoreModelVersionHashesKey]];

    /* Once its database was read, the class answers for the URL too. */
    [self assert:@"mine" equals:[[CDIndexedDBPersistentStore metadataForPersistentStoreWithURL:url error:nil] objectForKey:@"owner"]];
}

- (void)testAStoreOfAnotherModelIsRefused
{
    [self insertFolder:@"inbox" withItems:[] in:[self openedContext]];

    var context = [self openedContext];

    [self insertFolder:@"inbox" withItems:[] in:context];
    [self save:context];

    var extra = [[CPAttributeDescription alloc] init];
    [extra setName:@"extra"];
    [extra setAttributeType:CPStringAttributeType];
    [extra setOptional:YES];

    var folder = [[CPEntityDescription alloc] init];
    [folder setName:@"Folder"];
    [folder setManagedObjectClassName:@"CPManagedObject"];
    [folder setProperties:[extra]];

    var otherModel = [[CPManagedObjectModel alloc] init];
    [otherModel setEntities:[folder]];

    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:otherModel],
        description = [CPPersistentStoreDescription persistentStoreDescriptionWithURL:url],
        answered = NO,
        addError = nil;

    [description setType:CDIndexedDBStoreType];
    [description setShouldMigrateStoreAutomatically:NO];
    [coordinator addPersistentStoreWithDescription:description completionHandler:function(aDescription, error)
    {
        answered = YES;
        addError = error;
    }];
    [self assertTrue:CDIDBWaitFor(function() { return answered; })];
    [self assertNotNull:addError message:@"the model is not the one the store was made with"];
    [self assert:0 equals:[[coordinator persistentStores] count]];
}

- (void)testAWriteThatFailsIsToldLater
{
    var context = [self openedContext],
        open = IDBDatabase.prototype.transaction,
        transactions = [];

    [self insertFolder:@"inbox" withItems:[@"one"] in:context];
    [self save:context];

    IDBDatabase.prototype.transaction = function()
    {
        var transaction = open.apply(this, arguments);

        transactions.push(transaction);

        return transaction;
    };

    try
    {
        [self insertFolder:@"lost" withItems:[] in:context];
        [self assertTrue:[context save:nil] message:@"the save itself has answered"];
        [self assert:1 equals:transactions.length];
        transactions[0].abort();
    }
    finally
    {
        IDBDatabase.prototype.transaction = open;
    }

    [self assertTrue:CDIDBWaitFor(function() { return failures.length > 0; })];
    [self assert:1 equals:failures.length];
    [self assert:CPPersistentStoreSaveError equals:[failures[0] code]];
    [self assert:1 equals:written message:@"only the first save reached the database"];
    failures = [];

    /* The store in memory is ahead of the database, which has the first
       save alone. */
    [self assert:2 equals:[[self fetch:@"Folder" in:context] count]];
    [self assert:[@"inbox"] equals:[[self fetch:@"Folder" in:[self openedContext]] valueForKey:@"title"]];
}

- (void)testADestroyedStoreIsEmptyWhenOpenedAgain
{
    var context = [self openedContext],
        coordinator = [context persistentStoreCoordinator],
        error = nil;

    [self insertFolder:@"inbox" withItems:[@"one"] in:context];
    [self save:context];

    [self assertTrue:[coordinator destroyPersistentStoreAtURL:url withType:CDIndexedDBStoreType options:nil error:@ref(error)] message:[error description]];
    [self assert:0 equals:[[self fetch:@"Folder" in:[self openedContext]] count]];
}

- (void)testAContainerKeepsItsStoreInIndexedDB
{
    var container = [[CPPersistentContainer alloc] initWithName:@"Notes " + CDIDBStoreNumber managedObjectModel:model],
        answered = NO,
        loadError = nil;

    [container loadPersistentStoresWithCompletionHandler:function(description, error)
    {
        answered = YES;
        loadError = error;
    }];
    [self assertTrue:CDIDBWaitFor(function() { return answered; })];
    [self assertNull:loadError message:[loadError description]];

    var store = [[container persistentStoreCoordinator] persistentStores][0];

    [self assert:CDIndexedDBStoreType equals:[store type]];
    [self insertFolder:@"inbox" withItems:[@"one"] in:[container viewContext]];
    [self save:[container viewContext]];

    url = [store URL];
    [self assert:[@"inbox"] equals:[[self fetch:@"Folder" in:[self openedContext]] valueForKey:@"title"]];
}

@end
