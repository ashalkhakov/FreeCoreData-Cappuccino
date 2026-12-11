/*
 * CDIndexedDBPersistentStore.j
 * FreeCoreData for Cappuccino
 *
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CDJSONPersistentStore.j"

CDIndexedDBStoreType = @"IndexedDB";

/* Posted by a store when what a save changed is in the database, and
   when it could not be put there (the error under CPUnderlyingErrorKey):
   -save: has answered before either. */
CDIndexedDBStoreDidWriteNotification = @"CDIndexedDBStoreDidWriteNotification";
CDIndexedDBStoreDidFailToWriteNotification = @"CDIndexedDBStoreDidFailToWriteNotification";

var CDIndexedDBObjects = "objects",   /* "<Entity>/<reference>" -> { type, id, values } */
    CDIndexedDBInfo = "info",         /* "store" -> the document's header */
    CDIndexedDBHeaderKey = "store";

/* A database that was opened and read, by its URL: what the store at the
   URL starts from, and where it writes. */
var CDIndexedDBConnections = new Map();

var CDIndexedDBError = function(/* int */ code, /* CPString */ description, /* DOMException */ cause)
{
    var userInfo = @{ CPLocalizedDescriptionKey: description + (cause && cause.message ? @": " + cause.message : @"") };

    return [CPError errorWithDomain:CPCocoaErrorDomain code:code userInfo:userInfo];
};

var CDIndexedDBRecordKey = function(/* Object */ record)
{
    return record.type + "/" + record.id;
};

/* An atomic store kept in the browser's IndexedDB: a database named by
   the store's URL.  The core is synchronous and IndexedDB is not, so the
   two meet at the edges.

   The store is added with -[CPPersistentStoreCoordinator
   addPersistentStoreWithDescription:completionHandler:] (or by a
   CPPersistentContainer), which has the database opened and read whole
   before the store is made: from then on every object is in memory, as
   in any atomic store, and fetching and faulting are immediate.  Added
   with -addPersistentStoreWithType:..., which must answer at once, it is
   refused unless the database at its URL was read before.

   -save: answers when the nodes are current, and what it changed - the
   objects inserted, updated and deleted, not the whole store - is
   written in one transaction after it.  CDIndexedDBStoreDidWriteNotification
   says it is in the database; CDIndexedDBStoreDidFailToWriteNotification
   that it is not (over quota, for one), with the store in memory then
   ahead of the database.

   It is the JSON store with its document kept as records: an object's
   record is that document's. */
@implementation CDIndexedDBPersistentStore : CDJSONPersistentStore
{
    Map  _changed;   /* record key -> node, since the last save */
    Map  _removed;   /* record key -> YES */
    BOOL _loaded;
}

+ (CPString)_storeType
{
    return CDIndexedDBStoreType;
}

+ (BOOL)isAvailable
{
    return typeof indexedDB !== "undefined";
}

+ (CPString)_databaseNameForURL:(CPURL)url
{
    return [url absoluteString];
}

/* Opens the database at url and reads it; handler(error) when it is
   done.  What the coordinator calls before it makes the store. */
+ (void)_prepareStoreAtURL:(CPURL)url options:(CPDictionary)options completionHandler:(Function)handler
{
    if (url == nil || ![self isAvailable])
    {
        handler(CDIndexedDBError(CPPersistentStoreOpenError, url == nil ? @"An IndexedDB store needs a URL" : @"There is no IndexedDB here", nil));
        return;
    }

    var name = [self _databaseNameForURL:url],
        connection = CDIndexedDBConnections.get(name),
        read = function(database)
        {
            var transaction = database.transaction([CDIndexedDBObjects, CDIndexedDBInfo], "readonly"),
                objects = transaction.objectStore(CDIndexedDBObjects).getAll(),
                header = transaction.objectStore(CDIndexedDBInfo).get(CDIndexedDBHeaderKey);

            transaction.oncomplete = function()
            {
                CDIndexedDBConnections.set(name, { database: database, header: header.result || nil, objects: objects.result || [] });
                handler(nil);
            };
            transaction.onerror = transaction.onabort = function()
            {
                handler(CDIndexedDBError(CPPersistentStoreOpenError, @"The store's database could not be read", transaction.error));
            };
        };

    /* Read again through the connection there is: the read waits for
       what is still being written. */
    if (connection != nil)
    {
        read(connection.database);
        return;
    }

    var request = indexedDB.open(name, 1);

    request.onupgradeneeded = function()
    {
        request.result.createObjectStore(CDIndexedDBObjects);
        request.result.createObjectStore(CDIndexedDBInfo);
    };
    request.onsuccess = function()
    {
        read(request.result);
    };
    request.onerror = request.onblocked = function()
    {
        handler(CDIndexedDBError(CPPersistentStoreOpenError, @"The store's database could not be opened", request.error));
    };
}

/* The document of a database that was read: its header, and until a
   store has loaded them, its objects.  nil for one that was not read, or
   holds no store yet. */
+ (Object)_readDocumentAtURL:(CPURL)url
{
    var connection = (url != nil) ? CDIndexedDBConnections.get([self _databaseNameForURL:url]) : nil;

    if (connection == nil || connection.header == nil)
        return nil;

    var document = {};

    for (var key in connection.header)
        if (connection.header.hasOwnProperty(key))
            document[key] = connection.header[key];

    document.objects = connection.objects || [];

    return document;
}

/* Only the header is written this way (the metadata of a store that is
   not open): a store's objects are written by its saves. */
+ (BOOL)_writeDocument:(Object)document atURL:(CPURL)url
{
    var connection = (url != nil) ? CDIndexedDBConnections.get([self _databaseNameForURL:url]) : nil;

    if (connection == nil)
        return NO;

    var header = {};

    for (var key in document)
        if (document.hasOwnProperty(key) && key !== "objects")
            header[key] = document[key];

    connection.header = header;
    connection.database.transaction([CDIndexedDBInfo], "readwrite").objectStore(CDIndexedDBInfo).put(header, CDIndexedDBHeaderKey);

    return YES;
}

+ (BOOL)_removeDocumentAtURL:(CPURL)url
{
    if (url == nil || ![self isAvailable])
        return YES;

    var name = [self _databaseNameForURL:url],
        connection = CDIndexedDBConnections.get(name);

    if (connection != nil)
        connection.database.close();

    CDIndexedDBConnections.delete(name);
    indexedDB.deleteDatabase(name);

    return YES;
}

- (id)initWithPersistentStoreCoordinator:(CPPersistentStoreCoordinator)coordinator configurationName:(CPString)configurationName URL:(CPURL)url options:(CPDictionary)options
{
    if ([super initWithPersistentStoreCoordinator:coordinator configurationName:configurationName URL:url options:options] == nil)
        return nil;

    _changed = new Map();
    _removed = new Map();
    _loaded = NO;

    return self;
}

- (Object)_connection
{
    return ([self URL] != nil) ? (CDIndexedDBConnections.get([[self class] _databaseNameForURL:[self URL]]) || nil) : nil;
}

- (BOOL)load:(@ref)error
{
    var connection = [self _connection];

    if (connection == nil)
    {
        if (error)
            @deref(error) = CDIndexedDBError(CPPersistentStoreOpenError,
                @"An IndexedDB store is added with -addPersistentStoreWithDescription:completionHandler:, which reads its database first", nil);

        return NO;
    }

    if (![super load:error])
        return NO;

    /* The objects are the store's nodes now. */
    connection.objects = nil;
    _changed.clear();
    _removed.clear();
    _loaded = YES;

    return YES;
}

/* --- what a save has to write --------------------------------------- */

- (CPString)_recordKeyOfNode:(CPAtomicStoreCacheNode)node
{
    var objectID = [node objectID];

    return [[objectID entity] name] + "/" + [self referenceObjectForObjectID:objectID];
}

- (void)_noteChangedNodes:(CPArray)nodes
{
    for (var index = 0; index < nodes.length; index++)
    {
        var key = [self _recordKeyOfNode:nodes[index]];

        _removed.delete(key);
        _changed.set(key, nodes[index]);
    }
}

- (void)addCacheNodes:(CPSet)values
{
    [super addCacheNodes:values];
    [self _noteChangedNodes:[values allObjects]];
}

- (void)updateCacheNode:(CPAtomicStoreCacheNode)node fromManagedObject:(CPManagedObject)managedObject
{
    [super updateCacheNode:node fromManagedObject:managedObject];
    [self _noteChangedNodes:[node]];
}

- (void)willRemoveCacheNodes:(CPSet)cacheNodes
{
    var nodes = [cacheNodes allObjects];

    for (var index = 0; index < nodes.length; index++)
    {
        var key = [self _recordKeyOfNode:nodes[index]];

        _changed.delete(key);
        _removed.set(key, YES);
    }

    [super willRemoveCacheNodes:cacheNodes];
}

- (BOOL)save:(@ref)error
{
    var connection = [self _connection];

    if (connection == nil)
    {
        if (error)
            @deref(error) = CDIndexedDBError(CPPersistentStoreSaveError, @"The store's database is gone", nil);

        return NO;
    }

    /* The records as they are now: the nodes may change again before the
       transaction runs. */
    var puts = [],
        deletes = Array.from(_removed.keys()),
        header = [self _documentHeader],
        store = self;

    _changed.forEach(function(node, key)
    {
        puts.push([key, [store _recordOfNode:node]]);
    });

    _changed.clear();
    _removed.clear();
    connection.header = header;

    var center = [CPNotificationCenter defaultCenter],
        transaction;

    try
    {
        transaction = connection.database.transaction([CDIndexedDBObjects, CDIndexedDBInfo], "readwrite");

        var objects = transaction.objectStore(CDIndexedDBObjects),
            index;

        for (index = 0; index < deletes.length; index++)
            objects.delete(deletes[index]);

        for (index = 0; index < puts.length; index++)
            objects.put(puts[index][1], puts[index][0]);

        transaction.objectStore(CDIndexedDBInfo).put(header, CDIndexedDBHeaderKey);
    }
    catch (exception)
    {
        /* A value that cannot be kept, or a database that was closed. */
        if (error)
            @deref(error) = CDIndexedDBError(CPPersistentStoreSaveError, @"The store's changes could not be written", exception);

        return NO;
    }

    transaction.oncomplete = function()
    {
        [center postNotificationName:CDIndexedDBStoreDidWriteNotification object:store];
    };
    transaction.onerror = transaction.onabort = function(event)
    {
        if (event && event.preventDefault)
            event.preventDefault();

        if (transaction.CDReported)
            return;

        transaction.CDReported = YES;
        [center postNotificationName:CDIndexedDBStoreDidFailToWriteNotification object:store
            userInfo:@{ CPUnderlyingErrorKey: CDIndexedDBError(CPPersistentStoreSaveError, @"The store's changes could not be written", transaction.error) }];
    };

    return YES;
}

@end
