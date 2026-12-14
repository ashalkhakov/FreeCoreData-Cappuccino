/*
 * CDIndexedDBPersistentStore.j
 * FreeCoreData for Cappuccino
 *
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CDJSONPersistentStore.j"
@import "CPPersistentStoreRequest.j"
@import "CPPersistentStoreResult.j"
@import "CPFetchRequest.j"
@import "CPBatchInsertRequest.j"
@import "CPBatchUpdateRequest.j"
@import "CPBatchDeleteRequest.j"
@import "CPPersistentHistoryToken.j"
@import "CPPersistentHistoryChange.j"
@import "CPPersistentHistoryTransaction.j"
@import "CPPersistentHistoryChangeRequest.j"

@global CPPersistentHistoryTrackingKey
@global CPPersistentStoreRemoteChangeNotificationPostOptionKey
@global CPPersistentStoreRemoteChangeNotification
@global CPPersistentHistoryTokenKey

CDIndexedDBStoreType = @"IndexedDB";

/* Posted by a store when what a save changed is in the database, and
   when it could not be put there (the error under CPUnderlyingErrorKey):
   -save: has answered before either. */
CDIndexedDBStoreDidWriteNotification = @"CDIndexedDBStoreDidWriteNotification";
CDIndexedDBStoreDidFailToWriteNotification = @"CDIndexedDBStoreDidFailToWriteNotification";

var CDIndexedDBObjects = "objects",   /* "<Entity>/<reference>" -> { type, id, values } */
    CDIndexedDBInfo = "info",         /* "store" -> the document's header; "transaction/<number>" -> a history transaction */
    CDIndexedDBHeaderKey = "store",
    CDIndexedDBTransactionKeyPrefix = "transaction/";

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

/* Whether an option's value says yes: a number or a boolean that is. */
var CDIndexedDBOptionIsSet = function(/* id */ option)
{
    if (option == nil)
        return NO;

    return !!([option respondsToSelector:@selector(boolValue)] ? [option boolValue] : option);
};

/* Where a reference stands among those the store gave: "z12" is 12. */
var CDIndexedDBReferenceOrder = function(/* id */ reference)
{
    return parseInt(String(reference).substring(1), 10) || 0;
};

/* The database answers outside an event, and nothing turns the run loop
   after it: what the answer's handler or a notification's observers ask
   of the loop - a view to lay itself out and draw, a controller to
   fetch - would wait for the user's next event.  So what the database
   calls turns the loop when it is done, as CPURLConnection does after
   its delegate's. */
var CDIndexedDBAnswer = function(/* Function */ answer)
{
    return function(event)
    {
        try
        {
            answer(event);
        }
        finally
        {
            [[CPRunLoop mainRunLoop] limitDateForMode:CPDefaultRunLoopMode];
        }
    };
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
   record is that document's.

   It stands where FreeCoreData has its SQLite store, and so it is the
   store that takes batch requests (CPBatchInsertRequest,
   CPBatchUpdateRequest, CPBatchDeleteRequest: done on its nodes, with no
   object made and no context told) and, added with
   CPPersistentHistoryTrackingKey, keeps a persistent history: a
   transaction for every save and batch request, kept in the database
   beside the header and read with it, fetched and purged with a
   CPPersistentHistoryChangeRequest.  The translation of those parts of
   FreeCoreData's NSSQLitePersistentStore.m, on nodes where that has
   rows. */
@implementation CDIndexedDBPersistentStore : CDJSONPersistentStore
{
    Map  _changed;   /* record key -> node, since the last save */
    Map  _removed;   /* record key -> YES */
    BOOL _loaded;

    /* What a context's save is changing, until -save: (the nodes are
       changed one message at a time, and the history's transaction is
       all of them). */
    CPManagedObjectContext _savingContext;
    Map   _savedInserts;   /* record key -> node */
    Map   _savedUpdates;   /* record key -> { node, updatedProperties } */
    Array _savedDeletes;   /* { objectID, tombstone } */
    BOOL  _changesDirectly;   /* a batch request records its own */

    /* Persistent history (CPPersistentHistoryTrackingKey): saves and
       batch operations are recorded as transactions, each with its
       changes, as plain records:
         { history: true, number, timestamp, author, contextName,
           processID, bundleID,
           changes: [ { id, type, entity, reference, updated, tombstone } ] } */
    BOOL  _historyTracking;
    BOOL  _postsRemoteChangeNotification;
    Array _history;                    /* the transactions there are, in order */
    int   _historyTransactionNumber;   /* the last number given: a purge does not give it back */
    int   _historyChangeID;
    Map   _historyChanged;             /* transaction's key -> record, since the last write */
    Map   _historyPurged;              /* transaction's key -> YES */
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
                header = transaction.objectStore(CDIndexedDBInfo).get(CDIndexedDBHeaderKey),
                info = transaction.objectStore(CDIndexedDBInfo).getAll();

            transaction.oncomplete = CDIndexedDBAnswer(function()
            {
                /* The history's transactions are kept beside the header. */
                var history = (info.result || []).filter(function(record)
                {
                    return record != nil && record.history === true;
                });

                CDIndexedDBConnections.set(name, { database: database, header: header.result || nil, objects: objects.result || [], history: history });
                handler(nil);
            });
            transaction.onerror = transaction.onabort = CDIndexedDBAnswer(function()
            {
                handler(CDIndexedDBError(CPPersistentStoreOpenError, @"The store's database could not be read", transaction.error));
            });
        };

    /* A migration's destination, kept in memory: there is nothing to
       read. */
    if (connection != nil && connection.database == nil)
    {
        handler(nil);
        return;
    }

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
    request.onerror = request.onblocked = CDIndexedDBAnswer(function()
    {
        handler(CDIndexedDBError(CPPersistentStoreOpenError, @"The store's database could not be opened", request.error));
    });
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
    document.history = connection.history || [];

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
        if (document.hasOwnProperty(key) && key !== "objects" && key !== "history")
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

    if (connection != nil && connection.database != nil)
        connection.database.close();

    CDIndexedDBConnections.delete(name);
    indexedDB.deleteDatabase(name);

    return YES;
}

/* --- migration (see CDJSONPersistentStore.j) -------------------------- */

/* A database that was read is emptied, in memory now and in the database
   after; one that was not is left to -load:, which refuses it. */
+ (void)_emptyStoreAtURL:(CPURL)url options:(CPDictionary)options
{
    var connection = (url != nil) ? CDIndexedDBConnections.get([self _databaseNameForURL:url]) : nil;

    if (connection == nil)
        return;

    connection.header = nil;
    connection.objects = [];
    connection.history = [];

    if (connection.database == nil)
        return;

    var transaction = connection.database.transaction([CDIndexedDBObjects, CDIndexedDBInfo], "readwrite");

    transaction.objectStore(CDIndexedDBObjects).clear();
    transaction.objectStore(CDIndexedDBInfo).clear();
}

/* An automatic migration has to answer at once, and a second database
   cannot be opened at once: the migrated store is kept in memory, a
   connection with no database, until it is put in the store's place. */
+ (CPURL)_migrationDestinationURLForStoreAtURL:(CPURL)url
{
    var migratedURL = [super _migrationDestinationURLForStoreAtURL:url];

    CDIndexedDBConnections.set([self _databaseNameForURL:migratedURL], { database: nil, header: nil, objects: [], history: [] });

    return migratedURL;
}

/* The store's database is given the migrated store's records in one
   transaction, which like a save's is over after this has answered: the
   class tells of it as a store tells of a save (there is no store yet). */
+ (BOOL)_replaceStoreAtURL:(CPURL)url withMigratedStoreAtURL:(CPURL)migratedURL error:(@ref)error
{
    var migratedName = [self _databaseNameForURL:migratedURL],
        migrated = CDIndexedDBConnections.get(migratedName),
        connection = CDIndexedDBConnections.get([self _databaseNameForURL:url]),
        center = [CPNotificationCenter defaultCenter],
        storeClass = self,
        transaction = nil;

    CDIndexedDBConnections.delete(migratedName);

    try
    {
        if (migrated == nil || migrated.header == nil || connection == nil || connection.database == nil)
            throw new Error("the migrated store, or the store's database, is gone");

        transaction = connection.database.transaction([CDIndexedDBObjects, CDIndexedDBInfo], "readwrite");

        var objects = transaction.objectStore(CDIndexedDBObjects),
            records = migrated.objects || [];

        objects.clear();

        for (var index = 0; index < records.length; index++)
            objects.put(records[index], CDIndexedDBRecordKey(records[index]));

        /* And its history, which is the store's own carried over. */
        var info = transaction.objectStore(CDIndexedDBInfo),
            history = migrated.history || [];

        info.clear();

        for (var index = 0; index < history.length; index++)
            info.put(history[index], CDIndexedDBTransactionKeyPrefix + history[index].number);

        info.put(migrated.header, CDIndexedDBHeaderKey);
    }
    catch (exception)
    {
        if (error)
            @deref(error) = CDIndexedDBError(CPMigrationError, @"The migrated store could not be put in the store's place", exception);

        return NO;
    }

    connection.header = migrated.header;
    connection.objects = migrated.objects || [];
    connection.history = migrated.history || [];

    transaction.oncomplete = CDIndexedDBAnswer(function()
    {
        [center postNotificationName:CDIndexedDBStoreDidWriteNotification object:storeClass];
    });
    transaction.onerror = transaction.onabort = CDIndexedDBAnswer(function(event)
    {
        if (event && event.preventDefault)
            event.preventDefault();

        if (transaction.CDReported)
            return;

        transaction.CDReported = YES;
        [center postNotificationName:CDIndexedDBStoreDidFailToWriteNotification object:storeClass
            userInfo:@{ CPUnderlyingErrorKey: CDIndexedDBError(CPMigrationError, @"The migrated store could not be written", transaction.error) }];
    });

    return YES;
}

/* The store's objects were read to be migrated and are the database's
   only now: the connection is let go of, and the store is read again
   before it is added. */
+ (void)_abandonMigrationOfStoreAtURL:(CPURL)url toURL:(CPURL)migratedURL
{
    var name = [self _databaseNameForURL:url],
        connection = CDIndexedDBConnections.get(name);

    CDIndexedDBConnections.delete([self _databaseNameForURL:migratedURL]);

    if (connection != nil && connection.database != nil)
        connection.database.close();

    CDIndexedDBConnections.delete(name);
}

- (id)initWithPersistentStoreCoordinator:(CPPersistentStoreCoordinator)coordinator configurationName:(CPString)configurationName URL:(CPURL)url options:(CPDictionary)options
{
    if ([super initWithPersistentStoreCoordinator:coordinator configurationName:configurationName URL:url options:options] == nil)
        return nil;

    _changed = new Map();
    _removed = new Map();
    _loaded = NO;

    _savingContext = nil;
    _savedInserts = new Map();
    _savedUpdates = new Map();
    _savedDeletes = [];
    _changesDirectly = NO;

    _historyTracking = CDIndexedDBOptionIsSet([[self options] objectForKey:CPPersistentHistoryTrackingKey]);
    _postsRemoteChangeNotification = CDIndexedDBOptionIsSet([[self options] objectForKey:CPPersistentStoreRemoteChangeNotificationPostOptionKey]);
    _history = [];
    _historyTransactionNumber = 0;
    _historyChangeID = 0;
    _historyChanged = new Map();
    _historyPurged = new Map();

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

    /* The history the database has, whether it is added to or not: its
       numbers are not given again. */
    var history = (_document != nil && _document.history) ? _document.history.slice() : [];

    _historyTransactionNumber = (_document != nil && _document.historyTransaction) || 0;
    _historyChangeID = (_document != nil && _document.historyChange) || 0;

    if (![super load:error])
        return NO;

    history.sort(function(first, second)
    {
        return first.number - second.number;
    });

    _history = history;

    /* The objects are the store's nodes now. */
    connection.objects = nil;
    connection.history = nil;
    _changed.clear();
    _removed.clear();
    _loaded = YES;

    return YES;
}

/* What the document says of the store itself, and how far its history's
   numbers have got. */
- (Object)_documentHeader
{
    var header = [super _documentHeader];

    if (_historyTransactionNumber > 0)
    {
        header.historyTransaction = _historyTransactionNumber;
        header.historyChange = _historyChangeID;
    }

    return header;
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

/* A context's save changes the nodes one message at a time (the three
   below) and then has the store save: what it inserted, updated and
   deleted is kept until then, for the history's transaction and for the
   notification of a change. */
- (void)addCacheNodes:(CPSet)values
{
    var nodes = [values allObjects];

    [super addCacheNodes:values];
    [self _noteChangedNodes:nodes];

    if (!_loaded || _changesDirectly)
        return;

    for (var index = 0; index < nodes.length; index++)
        _savedInserts.set([self _recordKeyOfNode:nodes[index]], nodes[index]);
}

- (void)updateCacheNode:(CPAtomicStoreCacheNode)node fromManagedObject:(CPManagedObject)managedObject
{
    var key = [self _recordKeyOfNode:node];

    /* Before the node has them: what the object changed. */
    if (_loaded && !_changesDirectly && !_savedInserts.has(key) && !_savedUpdates.has(key))
    {
        var changedKeys = [[managedObject _changedPersistentKeys] sortedArrayUsingSelector:@selector(compare:)];

        _savedUpdates.set(key, { node: node, updatedProperties: ([changedKeys count] > 0) ? [changedKeys componentsJoinedByString:@","] : nil });
    }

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

        if (!_loaded || _changesDirectly)
            continue;

        /* A tombstone reads the node's values, which are gone once the
           node is. */
        _savedInserts.delete(key);
        _savedUpdates.delete(key);
        _savedDeletes.push({ objectID: [nodes[index] objectID],
                             tombstone: _historyTracking ? [self _tombstoneForEntity:[[nodes[index] objectID] entity] values:[nodes[index] propertyCache]] : nil });
    }

    [super willRemoveCacheNodes:cacheNodes];
}

/* Port only: the context whose save this is, told before -save: - an
   atomic store's -save: is not given it, and the history's transaction
   has the context's author and name. */
- (void)_willSaveChangesOfContext:(CPManagedObjectContext)context
{
    _savingContext = context;
}

/* What a context's save changed is recorded as one transaction - the
   inserts, the updates, the deletions, as FreeCoreData's SQLite store
   records a save - and written with it. */
- (BOOL)save:(@ref)error
{
    var context = _savingContext,
        inserts = Array.from(_savedInserts.values()),
        updates = Array.from(_savedUpdates.values()),
        deletes = _savedDeletes,
        changeCount = inserts.length + updates.length + deletes.length,
        index;

    _savingContext = nil;
    _savedInserts = new Map();
    _savedUpdates = new Map();
    _savedDeletes = [];

    if (_historyTracking && changeCount > 0)
    {
        var transaction = [self _recordHistoryTransactionWithContext:context];

        for (index = 0; index < inserts.length; index++)
            [self _recordHistoryChangeInTransaction:transaction type:CPPersistentHistoryChangeTypeInsert objectID:[inserts[index] objectID] updatedProperties:nil tombstone:nil];

        for (index = 0; index < updates.length; index++)
            [self _recordHistoryChangeInTransaction:transaction type:CPPersistentHistoryChangeTypeUpdate objectID:[updates[index].node objectID] updatedProperties:updates[index].updatedProperties tombstone:nil];

        for (index = 0; index < deletes.length; index++)
            [self _recordHistoryChangeInTransaction:transaction type:CPPersistentHistoryChangeTypeDelete objectID:deletes[index].objectID updatedProperties:nil tombstone:deletes[index].tombstone];
    }

    if (![self _writeChanges:error])
        return NO;

    if (changeCount > 0)
        [self _postRemoteChangeNotificationIfEnabled];

    return YES;
}

/* The nodes changed and removed since the last time, the history's
   transactions made and purged, and the header: one transaction of the
   database's, which answers later. */
- (BOOL)_writeChanges:(@ref)error
{
    var connection = [self _connection];

    if (connection == nil)
    {
        if (error)
            @deref(error) = CDIndexedDBError(CPPersistentStoreSaveError, @"The store's database is gone", nil);

        return NO;
    }

    /* A migration's destination, kept in memory: all of it, as the JSON
       store's document. */
    if (connection.database == nil)
    {
        var nodes = [[self cacheNodes] allObjects];

        connection.header = [self _documentHeader];
        connection.objects = [];

        for (var each = 0; each < nodes.length; each++)
            connection.objects.push([self _recordOfNode:nodes[each]]);

        connection.history = _history.slice();

        _changed.clear();
        _removed.clear();
        _historyChanged.clear();
        _historyPurged.clear();

        return YES;
    }

    /* The records as they are now: the nodes may change again before the
       transaction runs. */
    var puts = [],
        deletes = Array.from(_removed.keys()),
        historyPuts = Array.from(_historyChanged.entries()),
        historyDeletes = Array.from(_historyPurged.keys()),
        header = [self _documentHeader],
        store = self;

    _changed.forEach(function(node, key)
    {
        puts.push([key, [store _recordOfNode:node]]);
    });

    _changed.clear();
    _removed.clear();
    _historyChanged.clear();
    _historyPurged.clear();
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

        var info = transaction.objectStore(CDIndexedDBInfo);

        for (index = 0; index < historyDeletes.length; index++)
            info.delete(historyDeletes[index]);

        for (index = 0; index < historyPuts.length; index++)
            info.put(historyPuts[index][1], historyPuts[index][0]);

        info.put(header, CDIndexedDBHeaderKey);
    }
    catch (exception)
    {
        /* A value that cannot be kept, or a database that was closed. */
        if (error)
            @deref(error) = CDIndexedDBError(CPPersistentStoreSaveError, @"The store's changes could not be written", exception);

        return NO;
    }

    transaction.oncomplete = CDIndexedDBAnswer(function()
    {
        [center postNotificationName:CDIndexedDBStoreDidWriteNotification object:store];
    });
    transaction.onerror = transaction.onabort = CDIndexedDBAnswer(function(event)
    {
        if (event && event.preventDefault)
            event.preventDefault();

        if (transaction.CDReported)
            return;

        transaction.CDReported = YES;
        [center postNotificationName:CDIndexedDBStoreDidFailToWriteNotification object:store
            userInfo:@{ CPUnderlyingErrorKey: CDIndexedDBError(CPPersistentStoreSaveError, @"The store's changes could not be written", transaction.error) }];
    });

    return YES;
}

/* ------------------------------------------------------------------ */
/* Persistent history */
/* ------------------------------------------------------------------ */

- (BOOL)_historyTrackingEnabled
{
    return _historyTracking;
}

/* The number of the newest transaction there is; 0 with none. */
- (int)_lastHistoryTransactionNumber
{
    if (!_historyTracking || !_history.length)
        return 0;

    return _history[_history.length - 1].number;
}

- (CPString)_keyOfHistoryTransaction:(Object)transaction
{
    return CDIndexedDBTransactionKeyPrefix + transaction.number;
}

/* Opens a transaction, to be written with what it records, and answers
   it. */
- (Object)_recordHistoryTransactionWithContext:(CPManagedObjectContext)context
{
    var environment = (typeof globalThis !== "undefined") ? globalThis : window,
        bundleID = nil;

    try
    {
        bundleID = [[CPBundle mainBundle] bundleIdentifier] || nil;
    }
    catch (exception)
    {
        bundleID = nil;
    }

    var transaction = {
        "history": true,
        "number": ++_historyTransactionNumber,
        "timestamp": Date.now(),
        "author": [context transactionAuthor] || null,
        "contextName": [context name] || null,
        /* A page has no process: under Node it is Node's. */
        "processID": String((environment.process && environment.process.pid) || 0),
        "bundleID": bundleID,
        "changes": []
    };

    _history.push(transaction);
    _historyChanged.set([self _keyOfHistoryTransaction:transaction], transaction);

    return transaction;
}

- (void)_recordHistoryChangeInTransaction:(Object)transaction type:(int)changeType objectID:(CPManagedObjectID)objectID updatedProperties:(CPString)updatedProperties tombstone:(CPData)tombstone
{
    transaction.changes.push({
        "id": ++_historyChangeID,
        "type": changeType,
        "entity": [[objectID entity] name],
        "reference": [self referenceObjectForObjectID:objectID],
        "updated": updatedProperties || null,
        "tombstone": (tombstone != nil) ? [tombstone rawString] : null
    });
}

/* The source store's history, adopted by this one (just made by
   CPMigrationManager, which recorded its copying as a transaction of
   inserts): what this store recorded is dropped, the source's transactions
   come over under their own numbers - a history token taken from the
   source reads the same here - with each change's entity and reference
   made this store's, and a transaction marks the migration, as Apple's
   does.

   entityNames: source entity name to destination entity name;
   references: source entity name to {source reference: destination
   reference}.  A change of an entity the destination has not is left
   out; one of an object not migrated (deleted since, say) gets a
   reference no object of the destination has.

   FreeCoreData's store reads the source's database by its URL; here the
   source is the store the migration has open, which has its history in
   memory. */
- (BOOL)_adoptHistoryOfStore:(CDIndexedDBPersistentStore)source entityNames:(CPDictionary)entityNames references:(CPDictionary)references author:(CPString)author error:(@ref)error
{
    if (!_historyTracking)
        return YES;

    var entities = [[[self persistentStoreCoordinator] managedObjectModel] entitiesByName],
        orphans = {},
        index;

    for (index = 0; index < _history.length; index++)
    {
        var key = [self _keyOfHistoryTransaction:_history[index]];

        _historyChanged.delete(key);
        _historyPurged.set(key, YES);
    }

    _history = [];
    _historyTransactionNumber = 0;
    _historyChangeID = 0;

    var sourceHistory = source._history || [];

    for (index = 0; index < sourceHistory.length; index++)
    {
        var old = sourceHistory[index],
            transaction = {
                "history": true,
                "number": old.number,
                "timestamp": old.timestamp,
                "author": old.author,
                "contextName": old.contextName,
                "processID": old.processID,
                "bundleID": old.bundleID,
                "changes": []
            },
            changes = old.changes || [];

        for (var each = 0; each < changes.length; each++)
        {
            var sourceName = changes[each].entity || @"",
                name = [entityNames objectForKey:sourceName],
                entity = (name != nil) ? [entities objectForKey:name] : nil;

            /* An entity the destination has not: its history goes with it. */
            if (entity == nil)
                continue;

            /* Keyed by the source entity, whose references this one is
               among: two source entities mapped into one destination
               entity may both have given the same, and keying by the
               destination would make one's objects the other's. */
            var sourceReference = changes[each].reference,
                reference = [[references objectForKey:sourceName] objectForKey:sourceReference];

            /* An object not migrated (deleted before): a reference of its
               own, never one a migrated object has, the same for each of
               its changes. */
            if (reference == nil)
            {
                var mine = orphans[sourceName] || (orphans[sourceName] = {});

                reference = mine[sourceReference] || (mine[sourceReference] = [self newReferenceObjectForManagedObject:nil]);
            }

            transaction.changes.push({
                "id": changes[each].id,
                "type": changes[each].type,
                "entity": name,
                "reference": reference,
                "updated": changes[each].updated,
                "tombstone": changes[each].tombstone
            });

            _historyChangeID = Math.max(_historyChangeID, changes[each].id || 0);
        }

        var key = [self _keyOfHistoryTransaction:transaction];

        _history.push(transaction);
        _historyPurged.delete(key);
        _historyChanged.set(key, transaction);
        _historyTransactionNumber = Math.max(_historyTransactionNumber, transaction.number);
    }

    /* The number the migration's own transaction takes, and with it every
       number this store hands out afterwards: above every number the
       source ever gave out, not merely above the transactions it still
       has.  A purge leaves the numbers it took spent, and a token taken
       before the purge still names one of them - numbering from 1 again
       would put new transactions behind such a token, where nothing would
       ever read them.  (Arbitrated on macOS: a store purged of
       transactions 1 to 3 and then migrated goes on at 4.) */
    _historyTransactionNumber = Math.max(_historyTransactionNumber, source._historyTransactionNumber || 0);
    _historyChangeID = Math.max(_historyChangeID, source._historyChangeID || 0);

    /* The migration itself: a transaction of its own, with no changes. */
    var marker = [self _recordHistoryTransactionWithContext:nil];

    marker.author = author;

    return [self _writeChanges:error];
}

/* The tombstone for a deletion: the last values of the entity's
   attributes marked preservesValueInHistoryOnDeletion, as an archive
   keyed by attribute name; nil when the entity flags none. */
- (CPData)_tombstoneForEntity:(CPEntityDescription)entity values:(CPDictionary)values
{
    var tombstone = nil,
        attributes = [entity attributesByName],
        names = [attributes allKeys];

    for (var index = 0; index < names.length; index++)
    {
        if (![[attributes objectForKey:names[index]] preservesValueInHistoryOnDeletion])
            continue;

        var value = [values objectForKey:names[index]];

        if (value == nil || value === [CPNull null])
            continue;

        if (tombstone == nil)
            tombstone = [CPMutableDictionary dictionary];

        [tombstone setObject:value forKey:names[index]];
    }

    if (tombstone == nil)
        return nil;

    return [CPPersistentHistoryChange tombstoneDataWithValues:tombstone];
}

/* Posted after a save or batch operation when the store was added with
   CPPersistentStoreRemoteChangeNotificationPostOptionKey.  The signal
   itself is contentless, as on Apple; with history tracking also on,
   the userInfo carries the store's new token. */
- (void)_postRemoteChangeNotificationIfEnabled
{
    if (!_postsRemoteChangeNotification)
        return;

    var userInfo = [CPMutableDictionary dictionary];

    if (_historyTracking)
    {
        var positions = [CPDictionary dictionaryWithObject:[self _lastHistoryTransactionNumber] forKey:[self identifier]];

        [userInfo setObject:[[CPPersistentHistoryToken alloc] _initWithPositions:positions] forKey:CPPersistentHistoryTokenKey];
    }

    if ([self URL] != nil)
        [userInfo setObject:[self URL] forKey:@"NSPersistentStoreURL"];

    [[CPNotificationCenter defaultCenter] postNotificationName:CPPersistentStoreRemoteChangeNotification object:[self persistentStoreCoordinator] userInfo:userInfo];
}

/* ------------------------------------------------------------------ */
/* Batch requests */
/* ------------------------------------------------------------------ */

/* Batch requests are done on the store's nodes: no CPManagedObjects
   are materialized, no validation or delete rules run (beyond the
   store's own sweep of what referred to a node that is gone), and loaded
   contexts are not notified. */

- (CPError)_batchErrorWithDescription:(CPString)description
{
    return [CPError errorWithDomain:CPCocoaErrorDomain code:CPPersistentStoreOperationError
                           userInfo:[CPDictionary dictionaryWithObject:description forKey:CPLocalizedDescriptionKey]];
}

- (CPEntityDescription)_batchEntityForName:(CPString)name entity:(CPEntityDescription)entity error:(@ref)error
{
    if (entity != nil)
        return entity;

    var named = [[[[self persistentStoreCoordinator] managedObjectModel] entitiesByName] objectForKey:name];

    if (named == nil && error)
        @deref(error) = [self _batchErrorWithDescription:[CPString stringWithFormat:@"batch request: no entity named '%@' in this model", name]];

    return named;
}

/* The nodes a batch update or delete is of, in the order their
   references were given.  The predicate is evaluated against each
   node's attributes, as FreeCoreData evaluates one it has no SQL for. */
// LATER: a batch request's predicate over a relationship (FreeCoreData's SQLite store translates those to SQL)
- (CPArray)_batchTargetNodesForEntity:(CPEntityDescription)entity predicate:(CPPredicate)predicate includesSubentities:(BOOL)includesSubentities
{
    var nodes = [[self cacheNodes] allObjects],
        result = [];

    for (var index = 0; index < nodes.length; index++)
    {
        var nodeEntity = [[nodes[index] objectID] entity];

        if (includesSubentities ? ![nodeEntity _isKindOfEntity:entity] : nodeEntity !== entity)
            continue;

        if (predicate != nil)
        {
            var row = [CPMutableDictionary dictionary],
                names = [[nodeEntity attributesByName] allKeys],
                matches = NO;

            for (var each = 0; each < names.length; each++)
            {
                var value = [nodes[index] valueForKey:names[each]];

                if (value != nil && value !== [CPNull null])
                    [row setObject:value forKey:names[each]];
            }

            try
            {
                matches = [predicate evaluateWithObject:row];
            }
            catch (exception)
            {
                matches = NO;
            }

            if (!matches)
                continue;
        }

        result.push(nodes[index]);
    }

    var store = self;

    result.sort(function(first, second)
    {
        return CDIndexedDBReferenceOrder([store referenceObjectForObjectID:[first objectID]]) - CDIndexedDBReferenceOrder([store referenceObjectForObjectID:[second objectID]]);
    });

    return result;
}

- (CPArray)_objectIDsOfNodes:(CPArray)nodes
{
    var result = [];

    for (var index = 0; index < nodes.length; index++)
        result.push([nodes[index] objectID]);

    return result;
}

- (id)_executeBatchInsertRequest:(CPBatchInsertRequest)request withContext:(CPManagedObjectContext)context error:(@ref)error
{
    var entity = [self _batchEntityForName:[request entityName] entity:[request entity] error:error];

    if (entity == nil)
        return nil;

    var rows = [],
        index;

    if ([request dictionaryHandler] != nil)
    {
        var handler = [request dictionaryHandler];

        for (;;)
        {
            var row = [CPMutableDictionary dictionary];

            /* YES means "done"; the dictionary from that final call is not
               inserted. */
            if (handler(row))
                break;

            rows.push(row);
        }
    }
    else if ([request objectsToInsert] != nil)
        rows = [[request objectsToInsert] copy];

    var attributes = [entity attributesByName],
        names = [[attributes allKeys] sortedArrayUsingSelector:@selector(compare:)],
        derivedClass = CPClassFromString(@"CPDerivedAttributeDescription"),
        inserted = [],
        insertedIDs = [];

    for (index = 0; index < rows.length; index++)
    {
        var objectID = [self objectIDForEntity:entity referenceObject:[self newReferenceObjectForManagedObject:nil]],
            node = [[CPAtomicStoreCacheNode alloc] initWithObjectID:objectID];

        /* relationships cannot be batch inserted */
        for (var each = 0; each < names.length; each++)
        {
            var attribute = [attributes objectForKey:names[each]];

            // LATER: a derived attribute of a batch-inserted row (it is worked out from an object, at a save)
            if (derivedClass && [attribute isKindOfClass:derivedClass])
                continue;

            var value = [rows[index] objectForKey:names[each]];

            if (value == nil)
                value = [attribute defaultValue];

            if (value == nil || value === [CPNull null])
                continue;

            [node setValue:value forKey:names[each]];
        }

        inserted.push(node);
        insertedIDs.push(objectID);
    }

    _changesDirectly = YES;

    try
    {
        if (inserted.length)
            [self addCacheNodes:[CPSet setWithArray:inserted]];
    }
    finally
    {
        _changesDirectly = NO;
    }

    if (_historyTracking && insertedIDs.length > 0)
    {
        var transaction = [self _recordHistoryTransactionWithContext:context];

        for (index = 0; index < insertedIDs.length; index++)
            [self _recordHistoryChangeInTransaction:transaction type:CPPersistentHistoryChangeTypeInsert objectID:insertedIDs[index] updatedProperties:nil tombstone:nil];
    }

    if (![self _writeChanges:error])
        return nil;

    if (insertedIDs.length > 0)
        [self _postRemoteChangeNotificationIfEnabled];

    switch ([request resultType])
    {
        case CPBatchInsertRequestResultTypeObjectIDs:
            return [[CPBatchInsertResult alloc] _initWithResult:insertedIDs resultType:CPBatchInsertRequestResultTypeObjectIDs];
        case CPBatchInsertRequestResultTypeCount:
            return [[CPBatchInsertResult alloc] _initWithResult:insertedIDs.length resultType:CPBatchInsertRequestResultTypeCount];
        default:
            return [[CPBatchInsertResult alloc] _initWithResult:YES resultType:CPBatchInsertRequestResultTypeStatusOnly];
    }
}

- (id)_executeBatchUpdateRequest:(CPBatchUpdateRequest)request withContext:(CPManagedObjectContext)context error:(@ref)error
{
    var entity = [self _batchEntityForName:[request entityName] entity:[request entity] error:error];

    if (entity == nil)
        return nil;

    var targets = [self _batchTargetNodesForEntity:entity predicate:[request predicate] includesSubentities:[request includesSubentities]],
        targetIDs = [self _objectIDsOfNodes:targets],
        attributes = [entity attributesByName],
        updates = [request propertiesToUpdate],
        keys = [updates allKeys],
        names = [],
        values = [],
        index;

    for (index = 0; index < keys.length; index++)
    {
        var name = [keys[index] isKindOfClass:[CPPropertyDescription class]] ? [keys[index] name] : keys[index];

        if ([attributes objectForKey:name] == nil)
        {
            if (error)
                @deref(error) = [self _batchErrorWithDescription:[CPString stringWithFormat:@"batch update: '%@' is not an attribute of %@", name, [entity name]]];

            return nil;
        }

        var value = [updates objectForKey:keys[index]];

        if ([value isKindOfClass:[CPExpression class]])
            value = [value expressionValueWithObject:nil context:nil];

        names.push(name);
        values.push((value === [CPNull null]) ? nil : value);
    }

    for (index = 0; index < targets.length; index++)
        for (var each = 0; each < names.length; each++)
            [targets[index] setValue:values[each] forKey:names[each]];

    [self _noteChangedNodes:targets];

    if (_historyTracking && targets.length > 0)
    {
        var sorted = [names sortedArrayUsingSelector:@selector(compare:)],
            updatedProperties = (sorted.length > 0) ? [sorted componentsJoinedByString:@","] : nil,
            transaction = [self _recordHistoryTransactionWithContext:context];

        for (index = 0; index < targetIDs.length; index++)
            [self _recordHistoryChangeInTransaction:transaction type:CPPersistentHistoryChangeTypeUpdate objectID:targetIDs[index] updatedProperties:updatedProperties tombstone:nil];
    }

    if (![self _writeChanges:error])
        return nil;

    if (targets.length > 0)
        [self _postRemoteChangeNotificationIfEnabled];

    switch ([request resultType])
    {
        case CPUpdatedObjectIDsResultType:
            return [[CPBatchUpdateResult alloc] _initWithResult:targetIDs resultType:CPUpdatedObjectIDsResultType];
        case CPUpdatedObjectsCountResultType:
            return [[CPBatchUpdateResult alloc] _initWithResult:targets.length resultType:CPUpdatedObjectsCountResultType];
        default:
            return [[CPBatchUpdateResult alloc] _initWithResult:YES resultType:CPStatusOnlyResultType];
    }
}

/* What referred to the nodes that are gone refers to them no longer:
   the store's own cleanup, where FreeCoreData's deletes a row's join
   rows.  No delete rule is applied. */
- (void)_removeReferencesToNodes:(CPSet)removed
{
    var nodes = [[self cacheNodes] allObjects],
        touched = [];

    for (var index = 0; index < nodes.length; index++)
    {
        var relationships = [[[nodes[index] objectID] entity] relationshipsByName],
            names = [relationships allKeys],
            changed = NO;

        for (var each = 0; each < names.length; each++)
        {
            var value = [nodes[index] valueForKey:names[each]];

            if (value == nil)
                continue;

            if (![[relationships objectForKey:names[each]] isToMany])
            {
                if ([removed containsObject:value])
                {
                    [nodes[index] setValue:nil forKey:names[each]];
                    changed = YES;
                }

                continue;
            }

            var members = [value isKindOfClass:[CPArray class]] ? [value copy] : [value allObjects];

            for (var member = 0; member < members.length; member++)
            {
                if ([removed containsObject:members[member]])
                {
                    [value removeObject:members[member]];
                    changed = YES;
                }
            }
        }

        if (changed)
            touched.push(nodes[index]);
    }

    [self _noteChangedNodes:touched];
}

- (id)_executeBatchDeleteRequest:(CPBatchDeleteRequest)request withContext:(CPManagedObjectContext)context error:(@ref)error
{
    var explicitIDs = [request _objectIDsToDelete],
        targets = nil,
        index;

    if (explicitIDs != nil)
    {
        /* Keep only IDs whose nodes actually exist in this store. */
        targets = [];

        for (index = 0; index < explicitIDs.length; index++)
        {
            if ([explicitIDs[index] isTemporaryID])
                continue;

            var node = [self cacheNodeForObjectID:explicitIDs[index]];

            if (node != nil && targets.indexOf(node) === -1)
                targets.push(node);
        }
    }
    else
    {
        var fetch = [request fetchRequest],
            entity = [fetch _entityIfResolved];

        if (entity == nil)
        {
            if (error)
                @deref(error) = [self _batchErrorWithDescription:@"batch delete: the fetch request has no entity"];

            return nil;
        }

        targets = [self _batchTargetNodesForEntity:entity predicate:[fetch predicate] includesSubentities:[fetch includesSubentities]];
    }

    var targetIDs = [self _objectIDsOfNodes:targets];

    /* History records first: a deletion's tombstone reads the node's
       current values, which are gone once the node is. */
    if (_historyTracking && targets.length > 0)
    {
        var transaction = [self _recordHistoryTransactionWithContext:context];

        for (index = 0; index < targets.length; index++)
            [self _recordHistoryChangeInTransaction:transaction type:CPPersistentHistoryChangeTypeDelete objectID:targetIDs[index] updatedProperties:nil
                                          tombstone:[self _tombstoneForEntity:[targetIDs[index] entity] values:[targets[index] propertyCache]]];
    }

    if (targets.length > 0)
    {
        var removed = [CPSet setWithArray:targets];

        _changesDirectly = YES;

        try
        {
            [self willRemoveCacheNodes:removed];
            [self _removeCacheNodes:removed];
        }
        finally
        {
            _changesDirectly = NO;
        }

        [self _removeReferencesToNodes:removed];
    }

    if (![self _writeChanges:error])
        return nil;

    if (targets.length > 0)
        [self _postRemoteChangeNotificationIfEnabled];

    switch ([request resultType])
    {
        case CPBatchDeleteResultTypeObjectIDs:
            return [[CPBatchDeleteResult alloc] _initWithResult:targetIDs resultType:CPBatchDeleteResultTypeObjectIDs];
        case CPBatchDeleteResultTypeCount:
            return [[CPBatchDeleteResult alloc] _initWithResult:targets.length resultType:CPBatchDeleteResultTypeCount];
        default:
            return [[CPBatchDeleteResult alloc] _initWithResult:YES resultType:CPBatchDeleteResultTypeStatusOnly];
    }
}

/* ------------------------------------------------------------------ */
/* History requests */
/* ------------------------------------------------------------------ */

/* Both anchor directions are exclusive (verified on macOS): a fetch
   "after" an anchor returns strictly newer transactions, and a purge
   "before" an anchor removes strictly older ones - the anchor's own
   transaction survives the purge, even though an "after" fetch does
   not return it either. */
- (id)_executeHistoryRequest:(CPPersistentHistoryChangeRequest)request error:(@ref)error
{
    if (!_historyTracking)
    {
        if (error)
            @deref(error) = [self _batchErrorWithDescription:@"Persistent history tracking is not enabled on this store (CPPersistentHistoryTrackingKey)."];

        return nil;
    }

    /* Resolve the anchor to either a transaction number or a timestamp. */
    var anchorNumber = 0,
        anchorDate = [request _anchorDate],
        byDate = (anchorDate != nil),
        anchorTime = byDate ? anchorDate.getTime() : 0,
        index;

    if (!byDate)
    {
        if ([request _anchorTransactionNumber] >= 0)
            anchorNumber = [request _anchorTransactionNumber];
        else if ([request _anchorToken] != nil)
            anchorNumber = [[request _anchorToken] _transactionNumberForStoreIdentifier:[self identifier]];
    }

    /* A token whose transaction has been purged is expired: the history it
       names is gone, so the consumer cannot be told what it missed and has
       to start again.  Arbitrated on macOS, where a purge through
       transaction 4 expires the tokens at 1, 2 and 3 and leaves the one at
       4 - that is, a token is expired exactly when it stands below the
       oldest transaction the store still has. */
    if (!byDate && [request _anchorToken] != nil && anchorNumber > 0 && ![request _isPurge])
    {
        var oldest = _history.length ? _history[0].number : 0;

        if (anchorNumber < oldest || oldest == 0)
        {
            if (error)
            {
                var userInfo = [CPMutableDictionary dictionary],
                    message = [CPString stringWithFormat:@"Persistent History Token is expired for store at %@", [self URL]];

                [userInfo setObject:message forKey:@"message"];
                [userInfo setObject:message forKey:CPLocalizedDescriptionKey];

                if ([self identifier] != nil)
                    [userInfo setObject:[self identifier] forKey:CPStoreUUIDKey];

                @deref(error) = [CPError errorWithDomain:CPCocoaErrorDomain code:CPPersistentHistoryTokenExpiredError userInfo:userInfo];
            }

            return nil;
        }
    }

    if ([request _isPurge])
    {
        var kept = [];

        for (index = 0; index < _history.length; index++)
        {
            if (byDate ? (_history[index].timestamp < anchorTime) : (_history[index].number < anchorNumber))
            {
                var key = [self _keyOfHistoryTransaction:_history[index]];

                _historyChanged.delete(key);
                _historyPurged.set(key, YES);
            }
            else
                kept.push(_history[index]);
        }

        _history = kept;

        if (![self _writeChanges:error])
            return nil;

        return [[CPPersistentHistoryResult alloc] _initWithResult:YES resultType:CPPersistentHistoryResultTypeStatusOnly];
    }

    /* The predicate-filtered flavor: the attached fetch request names
       one of the two synthetic history entities, and its predicate is
       evaluated against the transaction/change objects (their accessors
       are the entity's property names, so KVC resolves the key paths
       exactly). */
    var filter = [request fetchRequest],
        filtersTransactions = NO,
        filtersChanges = NO;

    if (filter != nil)
    {
        var filterEntity = [filter _entityIfResolved];

        if (filterEntity === [CPPersistentHistoryTransaction entityDescription])
            filtersTransactions = YES;
        else if (filterEntity === [CPPersistentHistoryChange entityDescription])
            filtersChanges = YES;
        else
        {
            if (error)
                @deref(error) = [self _batchErrorWithDescription:@"fetchHistoryWithFetchRequest: requires a fetch request built on +[CPPersistentHistoryTransaction entityDescription] or +[CPPersistentHistoryChange entityDescription]."];

            return nil;
        }

        /* Arbitrated on macOS: sort descriptors on a history fetch raise
           there for every public keypath.  Raise the same way, so code
           cannot come to rely on an ordering Apple refuses to provide;
           results come back in transaction order. */
        if ([[filter sortDescriptors] count] > 0)
            [CPException raise:CPInvalidArgumentException
                        format:@"keypath %@ not found in entity TRANSACTION (history fetch requests do not support sort descriptors, matching Apple CoreData)", [[[filter sortDescriptors] objectAtIndex:0] key]];
    }

    var resultType = [request resultType],
        records = [],
        transactions = [];

    for (index = 0; index < _history.length; index++)
    {
        var record = _history[index];

        if (byDate ? !(record.timestamp > anchorTime) : !(record.number > anchorNumber))
            continue;

        records.push(record);
        transactions.push([[CPPersistentHistoryTransaction alloc] _initWithNumber:record.number
                                                                         timestamp:new Date(record.timestamp)
                                                                            author:record.author
                                                                       contextName:record.contextName
                                                                         processID:record.processID
                                                                          bundleID:record.bundleID
                                                                           storeID:[self identifier]
                                                                           changes:nil]);
    }

    /* A transaction-entity predicate keeps whole transactions. */
    if (filtersTransactions && [filter predicate] != nil)
    {
        var keptRecords = [],
            keptOnes = [];

        for (index = 0; index < transactions.length; index++)
        {
            if (![[filter predicate] evaluateWithObject:transactions[index]])
                continue;

            keptRecords.push(records[index]);
            keptOnes.push(transactions[index]);
        }

        records = keptRecords;
        transactions = keptOnes;
    }

    /* Changes are needed for the changes-shaped results - and to
       evaluate a change-entity predicate whatever the result type,
       since a transaction whose changes all fail it is dropped. */
    var wantsChanges = filtersChanges ||
            (resultType === CPPersistentHistoryResultTypeTransactionsAndChanges ||
             resultType === CPPersistentHistoryResultTypeChangesOnly ||
             resultType === CPPersistentHistoryResultTypeObjectIDs),
        entitiesByName = [[[self persistentStoreCoordinator] managedObjectModel] entitiesByName],
        keptTransactions = wantsChanges ? [] : transactions,
        allChanges = [],
        allObjectIDs = [];

    if (wantsChanges)
    {
        for (index = 0; index < transactions.length; index++)
        {
            var recorded = records[index].changes || [],
                changes = [];

            for (var each = 0; each < recorded.length; each++)
            {
                var entity = (recorded[each].entity != nil) ? [entitiesByName objectForKey:recorded[each].entity] : nil;

                if (entity == nil)
                    continue;   /* recorded against an entity the current model lacks */

                var objectID = [self objectIDForEntity:entity referenceObject:recorded[each].reference],
                    updatedProperties = nil;

                if (recorded[each].updated != nil)
                {
                    var propertiesByName = [entity propertiesByName],
                        updatedNames = recorded[each].updated.split(",");

                    updatedProperties = [CPMutableSet set];

                    for (var named = 0; named < updatedNames.length; named++)
                    {
                        var property = [propertiesByName objectForKey:updatedNames[named]];

                        if (property != nil)
                            [updatedProperties addObject:property];
                    }
                }

                var tombstone = nil;

                if (recorded[each].tombstone != nil && recorded[each].tombstone.length > 0)
                    tombstone = [CPPersistentHistoryChange tombstoneWithData:[CPData dataWithRawString:recorded[each].tombstone]];

                var change = [[CPPersistentHistoryChange alloc] _initWithChangeID:recorded[each].id type:recorded[each].type objectID:objectID updatedProperties:updatedProperties tombstone:tombstone];

                /* A change-entity predicate keeps individual changes. */
                if (filtersChanges && [filter predicate] != nil && ![[filter predicate] evaluateWithObject:change])
                    continue;

                changes.push(change);
                allObjectIDs.push(objectID);
            }

            /* A change-filtered transaction with nothing left is dropped. */
            if (filtersChanges && !changes.length)
                continue;

            /* Only a transactions-shaped result ties changes to their
               transaction.  A Change-entity fetch request always answers
               flat changes, whatever the result type. */
            if (resultType === CPPersistentHistoryResultTypeTransactionsAndChanges && !filtersChanges)
                [transactions[index] _setChanges:changes];

            allChanges = allChanges.concat(changes);
            keptTransactions.push(transactions[index]);
        }
    }

    /* A Change-entity fetch request answers the matching changes
       themselves, not transactions (arbitrated on macOS). */
    var flatChanges = filtersChanges || (resultType === CPPersistentHistoryResultTypeChangesOnly);

    /* The fetch request's limit/offset apply to the result's top-level
       collection: the flat changes for a changes-shaped result, the
       transactions otherwise.  (Sort descriptors were rejected above.) */
    if (filter != nil)
    {
        var topLevel = flatChanges ? allChanges : keptTransactions,
            offset = [filter fetchOffset] || 0,
            limit = [filter fetchLimit] || 0;

        if (offset > 0 || limit > 0)
        {
            if (offset > topLevel.length)
                offset = topLevel.length;

            var length = topLevel.length - offset;

            if (limit > 0 && limit < length)
                length = limit;

            topLevel = topLevel.slice(offset, offset + length);
        }

        if (flatChanges)
            allChanges = topLevel;
        else
            keptTransactions = topLevel;
    }

    switch (resultType)
    {
        case CPPersistentHistoryResultTypeStatusOnly:
            return [[CPPersistentHistoryResult alloc] _initWithResult:YES resultType:resultType];
        case CPPersistentHistoryResultTypeCount:
            return [[CPPersistentHistoryResult alloc] _initWithResult:(flatChanges ? allChanges.length : keptTransactions.length) resultType:resultType];
        case CPPersistentHistoryResultTypeObjectIDs:
            return [[CPPersistentHistoryResult alloc] _initWithResult:allObjectIDs resultType:resultType];
        case CPPersistentHistoryResultTypeChangesOnly:
            return [[CPPersistentHistoryResult alloc] _initWithResult:allChanges resultType:resultType];
        case CPPersistentHistoryResultTypeTransactionsOnly:
            return [[CPPersistentHistoryResult alloc] _initWithResult:keptTransactions resultType:resultType];
        default:
            return [[CPPersistentHistoryResult alloc] _initWithResult:(flatChanges ? allChanges : keptTransactions) resultType:CPPersistentHistoryResultTypeTransactionsAndChanges];
    }
}

/* The requests an atomic store is not otherwise given: batch changes
   and history, which the context hands to the store that takes them
   (-[CPManagedObjectContext _executeBatchRequest:error:]).  Fetches and
   saves are the context's, on the nodes. */
- (id)executeRequest:(CPPersistentStoreRequest)request withContext:(CPManagedObjectContext)context error:(@ref)error
{
    if ([request requestType] === CPBatchInsertRequestType)
        return [self _executeBatchInsertRequest:request withContext:context error:error];

    if ([request requestType] === CPBatchUpdateRequestType)
        return [self _executeBatchUpdateRequest:request withContext:context error:error];

    if ([request requestType] === CPBatchDeleteRequestType)
        return [self _executeBatchDeleteRequest:request withContext:context error:error];

    if ([request requestType] === CPPersistentHistoryRequestType)
        return [self _executeHistoryRequest:request error:error];

    if (error)
        @deref(error) = [CPError errorWithDomain:CPCocoaErrorDomain code:CPPersistentStoreUnsupportedRequestTypeError
                                        userInfo:[CPDictionary dictionaryWithObject:@"An atomic store's fetches and saves are its context's" forKey:CPLocalizedDescriptionKey]];

    return nil;
}

@end
