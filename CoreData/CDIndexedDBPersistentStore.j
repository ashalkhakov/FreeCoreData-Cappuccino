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

/* The doorbell of a database, by its URL: the stores this page has on it,
   which tell each other when one has written, and the channel that tells
   the origin's other pages (and by which they tell this one).  The bell
   says nothing but that there is something to read. */
var CDIndexedDBDoorbells = new Map();

var CDIndexedDBDoorbellNamed = function(/* CPString */ name)
{
    var doorbell = CDIndexedDBDoorbells.get(name);

    if (doorbell != nil)
        return doorbell;

    doorbell = { stores: new Set(), channel: nil, rung: NO };
    CDIndexedDBDoorbells.set(name, doorbell);

    /* Under Node there is no other page, and an open channel would keep
       the process from ending. */
    var environment = (typeof globalThis !== "undefined") ? globalThis : window,
        underNode = !!(environment.process && environment.process.versions && environment.process.versions.node);

    if (!underNode && typeof BroadcastChannel !== "undefined")
    {
        try
        {
            doorbell.channel = new BroadcastChannel("CDIndexedDBStore " + name);
            doorbell.channel.onmessage = function()
            {
                /* What a store that is being added misses is read when it
                   is loaded. */
                doorbell.rung = YES;
                doorbell.stores.forEach(function(store)
                {
                    [store _readRemoteChanges];
                });
            };   /* nothing is told here: the reading's own answer turns the run loop */
        }
        catch (exception)
        {
            doorbell.channel = nil;
        }
    }

    return doorbell;
};

var CDIndexedDBForgetDoorbell = function(/* CPString */ name)
{
    var doorbell = CDIndexedDBDoorbells.get(name);

    if (doorbell == nil)
        return;

    if (doorbell.channel != nil)
        doorbell.channel.close();

    CDIndexedDBDoorbells.delete(name);
};

/* The key of the row a history change is of. */
var CDIndexedDBRowKeysOfTransaction = function(/* Object */ transaction)
{
    var keys = (transaction.touched || []).slice(),
        changes = transaction.changes || [];

    for (var index = 0; index < changes.length; index++)
        keys.push(changes[index].entity + "/" + changes[index].reference);

    return keys;
};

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
   rows.

   A store that keeps a history shares its database: with another
   coordinator's store in the page, and with the stores of the origin's
   other pages (two tabs).  Each has its own nodes and its own copy of
   the history, and the database is what they have in common:

   - A write rings the database's doorbell when it is in the database:
     the page's other stores on it are told directly, the other pages
     through a BroadcastChannel.  A store that hears it reads, in one
     transaction of the database's, the transactions it has not got and
     the rows they changed, makes its nodes and its history current, and
     then - with CPPersistentStoreRemoteChangeNotificationPostOptionKey -
     posts CPPersistentStoreRemoteChangeNotification: a history fetch
     answers at once from then on, as ever.

   - A transaction's number is the database's.  -save: has to answer at
     once, so it numbers its transaction after the last the store knows;
     the write's own database transaction - one at a time has the
     database, whichever page it is of - reads the header first, and if
     another stack has written meanwhile it reads what that wrote and
     numbers its own transactions (and their changes) after the
     database's last.  So no number is ever two transactions' in the
     database, and they stand there in the order they were written.  The
     numbers that were given provisionally and then changed are kept (the
     header's historyRenumbered): a token that stands within them reads
     as standing before them, so that its holder is told again of a
     transaction or two rather than not at all of the other stack's.

   - An object's reference is given at once and for good, so it carries
     the store's own tag ("z12_k3x9q2a"): two stacks never give the
     same. */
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
    Set   _historyChanged;             /* the records to write, since the last write */
    Set   _historyPurged;              /* the records to delete */

    /* A database shared with other stacks (see above). */
    CPString _referenceTag;            /* what this store's references end in */
    Map   _historyKnown;               /* number -> record, of those in the database */
    Array _historyPending;             /* this store's, numbered here and not yet written */
    Set   _historyPurging;             /* records whose deletion is not in the database yet */
    Map   _rowsWriting;                /* record key -> how many writes of it are not in the database yet */
    int   _databaseTransaction;        /* the header's historyTransaction, when last looked at */
    Array _historyRenumbered;          /* [first, last] of provisional numbers that were changed */
    BOOL  _readingRemoteChanges;
    BOOL  _readRemoteChangesAgain;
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
        claimed = nil,
        read = function(database)
        {
            /* Heard from before it is read: a store learns at its loading
               that another page wrote meanwhile. */
            var shared = CDIndexedDBOptionIsSet([options objectForKey:CPPersistentHistoryTrackingKey]);

            if (shared)
                CDIndexedDBDoorbellNamed(name).rung = NO;

            var transaction = database.transaction([CDIndexedDBObjects, CDIndexedDBInfo], shared ? "readwrite" : "readonly"),
                objects = transaction.objectStore(CDIndexedDBObjects).getAll(),
                header = transaction.objectStore(CDIndexedDBInfo).get(CDIndexedDBHeaderKey),
                info = transaction.objectStore(CDIndexedDBInfo).getAll();

            /* A database that is shared is one store to every stack on
               it: the first to open it says which (the store's UUID is
               in its objects' IDs and its history's tokens), where a
               store alone on its database says at its first save.
               Not turned after (CDIndexedDBAnswer): the transaction is
               still the database's, and what the loop runs is the
               application's. */
            if (shared)
                header.onsuccess = function()
                {
                    if (header.result == nil)
                        transaction.objectStore(CDIndexedDBInfo).put(claimed = { "version": 1, "UUID": [[CPUUID UUID] UUIDString] }, CDIndexedDBHeaderKey);
                };

            transaction.oncomplete = CDIndexedDBAnswer(function()
            {
                /* The history's transactions are kept beside the header. */
                var history = (info.result || []).filter(function(record)
                {
                    return record != nil && record.history === true;
                });

                CDIndexedDBConnections.set(name, { database: database, header: header.result || claimed, objects: objects.result || [], history: history });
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

    /* What the database's header counts is the stores' that write to it:
       it is not put back to what was read here. */
    var info = connection.database.transaction([CDIndexedDBInfo], "readwrite").objectStore(CDIndexedDBInfo),
        stored = info.get(CDIndexedDBHeaderKey);

    /* Within its transaction, and tells nothing: not CDIndexedDBAnswer's. */
    stored.onsuccess = function()
    {
        var counted = ["nextObjectID", "historyTransaction", "historyChange"];

        for (var index = 0; stored.result && index < counted.length; index++)
            if ((stored.result[counted[index]] || 0) > (header[counted[index]] || 0))
                header[counted[index]] = stored.result[counted[index]];

        if (stored.result && stored.result.historyRenumbered)
            header.historyRenumbered = stored.result.historyRenumbered;

        info.put(header, CDIndexedDBHeaderKey);
    };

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
    CDIndexedDBForgetDoorbell(name);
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
    _historyChanged = new Set();
    _historyPurged = new Set();

    _referenceTag = _historyTracking ? Math.random().toString(36).substring(2, 9) : nil;
    _historyKnown = new Map();
    _historyPending = [];
    _historyPurging = new Set();
    _rowsWriting = new Map();
    _databaseTransaction = 0;
    _historyRenumbered = [];
    _readingRemoteChanges = NO;
    _readRemoteChangesAgain = NO;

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
    _databaseTransaction = _historyTransactionNumber;
    _historyRenumbered = (connection.header != nil && connection.header.historyRenumbered) ? connection.header.historyRenumbered.slice() : [];

    for (var index = 0; index < history.length; index++)
        _historyKnown.set(history[index].number, history[index]);

    /* The objects are the store's nodes now. */
    connection.objects = nil;
    connection.history = nil;
    _changed.clear();
    _removed.clear();
    _loaded = YES;

    /* The other stacks on the database are heard from now on; and what
       one of another page wrote while this store was being added is
       read. */
    if (_historyTracking && connection.database != nil)
    {
        var doorbell = CDIndexedDBDoorbellNamed([[self class] _databaseNameForURL:[self URL]]);

        doorbell.stores.add(self);

        if (doorbell.rung)
            [self _readRemoteChanges];
    }

    return YES;
}

- (void)willRemoveFromPersistentStoreCoordinator:(CPPersistentStoreCoordinator)coordinator
{
    var name = ([self URL] != nil) ? [[self class] _databaseNameForURL:[self URL]] : nil,
        doorbell = (name != nil) ? CDIndexedDBDoorbells.get(name) : nil;

    if (doorbell != nil)
    {
        doorbell.stores.delete(self);

        if (!doorbell.stores.size)
            CDIndexedDBForgetDoorbell(name);
    }

    [super willRemoveFromPersistentStoreCoordinator:coordinator];
}

/* With a history, a reference ends in the store's tag: another stack on
   the database gives its own at the same time, and neither can ask. */
- (id)newReferenceObjectForManagedObject:(CPManagedObject)managedObject
{
    var reference = [super newReferenceObjectForManagedObject:managedObject];

    return (_referenceTag != nil) ? reference + "_" + _referenceTag : reference;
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
        _historyPending = [];

        return YES;
    }

    /* The records as they are now: the nodes may change again before the
       transaction runs. */
    var batch = {
            rowPuts: [],
            rowDeletes: Array.from(_removed.keys()),
            historyPuts: Array.from(_historyChanged),
            historyDeletes: Array.from(_historyPurged),
            header: [self _documentHeader]
        },
        store = self;

    _changed.forEach(function(node, key)
    {
        batch.rowPuts.push([key, [store _recordOfNode:node]]);
    });

    /* The rows a transaction wrote that are no change of its own (what
       a batch delete swept): another stack reads them with it. */
    if (batch.historyPuts.length > 0)
    {
        var recorded = batch.historyPuts[batch.historyPuts.length - 1],
            covered = new Set(CDIndexedDBRowKeysOfTransaction(recorded)),
            touched = batch.rowDeletes.concat(batch.rowPuts.map(function(put)
            {
                return put[0];
            })).filter(function(key)
            {
                return !covered.has(key);
            });

        if (touched.length > 0)
            recorded.touched = (recorded.touched || []).concat(touched);
    }

    _changed.clear();
    _removed.clear();
    _historyChanged.clear();
    _historyPurged.clear();
    connection.header = batch.header;

    var center = [CPNotificationCenter defaultCenter],
        outcome = { changed: NO },
        rowKeys = batch.rowDeletes.concat(batch.rowPuts.map(function(put)
        {
            return put[0];
        })),
        transaction;

    try
    {
        transaction = connection.database.transaction([CDIndexedDBObjects, CDIndexedDBInfo], "readwrite");

        if (_historyTracking)
            [self _reconcileInTransaction:transaction batch:batch outcome:outcome];
        else
            [self _writeBatch:batch inTransaction:transaction header:nil];
    }
    catch (exception)
    {
        /* A value that cannot be kept, or a database that was closed. */
        if (error)
            @deref(error) = CDIndexedDBError(CPPersistentStoreSaveError, @"The store's changes could not be written", exception);

        return NO;
    }

    /* Until the database has them, what is read of these is behind the
       store. */
    rowKeys.forEach(function(key)
    {
        store._rowsWriting.set(key, (store._rowsWriting.get(key) || 0) + 1);
    });
    batch.historyDeletes.forEach(function(record)
    {
        store._historyPurging.add(record);
    });

    var finished = function()
    {
        rowKeys.forEach(function(key)
        {
            var writes = (store._rowsWriting.get(key) || 0) - 1;

            if (writes > 0)
                store._rowsWriting.set(key, writes);
            else
                store._rowsWriting.delete(key);
        });
        batch.historyDeletes.forEach(function(record)
        {
            store._historyPurging.delete(record);
        });
    };

    transaction.oncomplete = CDIndexedDBAnswer(function()
    {
        finished();
        [center postNotificationName:CDIndexedDBStoreDidWriteNotification object:store];
        [store _ringDoorbell];

        if (outcome.changed)
            [store _tellOfRemoteChanges];
    });
    transaction.onerror = transaction.onabort = CDIndexedDBAnswer(function(event)
    {
        if (event && event.preventDefault)
            event.preventDefault();

        if (transaction.CDReported)
            return;

        transaction.CDReported = YES;
        finished();

        /* Its transactions are the store's alone, ahead of the database:
           their numbers may yet be another stack's there. */
        batch.historyPuts.forEach(function(record)
        {
            if (store._historyKnown.get(record.number) === record)
                store._historyKnown.delete(record.number);
        });

        [center postNotificationName:CDIndexedDBStoreDidFailToWriteNotification object:store
            userInfo:@{ CPUnderlyingErrorKey: CDIndexedDBError(CPPersistentStoreSaveError, @"The store's changes could not be written", transaction.error) }];

        if (outcome.changed)
            [store _tellOfRemoteChanges];
    });

    return YES;
}

/* A batch's requests, made of a transaction of the database's.  header is
   what the database's says now, nil when it was not read (a store that
   keeps no history has the database to itself). */
- (void)_writeBatch:(Object)batch inTransaction:(Object)transaction header:(Object)stored
{
    var objects = transaction.objectStore(CDIndexedDBObjects),
        info = transaction.objectStore(CDIndexedDBInfo),
        header = batch.header,
        index;

    for (index = 0; index < batch.rowDeletes.length; index++)
        objects.delete(batch.rowDeletes[index]);

    for (index = 0; index < batch.rowPuts.length; index++)
        objects.put(batch.rowPuts[index][1], batch.rowPuts[index][0]);

    /* By the number a record has now, which is its own for good. */
    for (index = 0; index < batch.historyDeletes.length; index++)
        info.delete([self _keyOfHistoryTransaction:batch.historyDeletes[index]]);

    var lastNumber = 0,
        lastChange = 0;

    for (index = 0; index < batch.historyPuts.length; index++)
    {
        var record = batch.historyPuts[index],
            pending = _historyPending.indexOf(record),
            changes = record.changes || [];

        info.put(record, [self _keyOfHistoryTransaction:record]);

        if (pending !== -1)
            _historyPending.splice(pending, 1);

        if (_history.indexOf(record) !== -1)
            _historyKnown.set(record.number, record);

        lastNumber = Math.max(lastNumber, record.number);

        for (var each = 0; each < changes.length; each++)
            lastChange = Math.max(lastChange, changes[each].id || 0);
    }

    if (stored != nil)
    {
        /* The database's header counts for every stack that writes. */
        header.nextObjectID = Math.max(header.nextObjectID || 0, stored.nextObjectID || 0);
        header.historyTransaction = Math.max(stored.historyTransaction || 0, lastNumber);
        header.historyChange = Math.max(stored.historyChange || 0, lastChange);

        var renumbered = (stored.historyRenumbered || []).slice(),
            oldest = _history.length ? _history[0].number : 0;

        for (index = 0; index < _historyRenumbered.length; index++)
        {
            var mine = _historyRenumbered[index],
                kept = NO;

            for (var each = 0; each < renumbered.length; each++)
                kept = kept || (renumbered[each][0] === mine[0] && renumbered[each][1] === mine[1]);

            if (!kept)
                renumbered.push(mine);
        }

        /* A token below the oldest transaction has expired anyway. */
        renumbered = renumbered.filter(function(range)
        {
            return range[1] >= oldest;
        });

        if (renumbered.length > 0)
            header.historyRenumbered = renumbered;

        if (!header.historyTransaction)
        {
            delete header.historyTransaction;
            delete header.historyChange;
        }

        _historyRenumbered = renumbered;
        _databaseTransaction = header.historyTransaction || 0;
    }

    info.put(header, CDIndexedDBHeaderKey);
}

/* ------------------------------------------------------------------ */
/* A database shared with other stacks */
/* ------------------------------------------------------------------ */

/* Tells the other stacks on the database that there is something to
   read: the page's own directly, the origin's other pages through the
   channel. */
- (void)_ringDoorbell
{
    if (!_historyTracking || [self URL] == nil)
        return;

    var doorbell = CDIndexedDBDoorbells.get([[self class] _databaseNameForURL:[self URL]]),
        store = self;

    if (doorbell == nil)
        return;

    doorbell.stores.forEach(function(other)
    {
        if (other !== store)
            [other _readRemoteChanges];
    });

    if (doorbell.channel != nil)
    {
        try
        {
            doorbell.channel.postMessage("written");
        }
        catch (exception)
        {
            /* a channel that was closed: the page's own stores were told */
        }
    }
}

/* What another stack wrote is in the store now.  Told when the
   database's transaction that read it is over, in what the database
   calls then (CDIndexedDBAnswer): the run loop is turned after it. */
- (void)_tellOfRemoteChanges
{
    [self _postRemoteChangeNotificationIfEnabled];
}

/* Reads what other stacks wrote since the store last looked, in a
   transaction of the database's: the store's nodes and history are
   current when it is over, and the notification of a remote change is
   posted then.  One reading at a time; a bell rung meanwhile has it read
   once more. */
- (void)_readRemoteChanges
{
    if (!_historyTracking || !_loaded)
        return;

    if (_readingRemoteChanges)
    {
        _readRemoteChangesAgain = YES;
        return;
    }

    var connection = [self _connection],
        outcome = { changed: NO },
        store = self,
        transaction;

    if (connection == nil || connection.database == nil)
        return;

    try
    {
        transaction = connection.database.transaction([CDIndexedDBObjects, CDIndexedDBInfo], "readonly");
        [self _reconcileInTransaction:transaction batch:nil outcome:outcome];
    }
    catch (exception)
    {
        /* a database that was closed */
        return;
    }

    _readingRemoteChanges = YES;

    var finished = function()
    {
        if (!store._readingRemoteChanges)
            return;

        store._readingRemoteChanges = NO;

        if (outcome.changed)
            [store _tellOfRemoteChanges];

        if (store._readRemoteChangesAgain)
        {
            store._readRemoteChangesAgain = NO;
            [store _readRemoteChanges];
        }
    };

    transaction.oncomplete = transaction.onerror = transaction.onabort = CDIndexedDBAnswer(finished);
}

/* Within a transaction of the database's, which no other stack's write
   shares: the header is read, and when it says that another stack has
   written (or always, for a reading: batch nil) the history is, and the
   rows of the transactions the store has not got.  Then, in one event,
   the store is made current (-_takeNews:...) and the batch is written,
   its transactions numbered after the database's last.

   These answers are not CDIndexedDBAnswer's: they are the middle of the
   database's transaction, in which nothing is told to anyone, and the
   run loop would have the application's own code run there - a save's
   write queued behind this one is as it should be, but what it throws
   would abort the transaction, and what it reads between two answers is
   a store half told.  The loop is turned when the transaction is over,
   where the notifications are posted. */
- (void)_reconcileInTransaction:(Object)transaction batch:(Object)batch outcome:(Object)outcome
{
    var store = self,
        objects = transaction.objectStore(CDIndexedDBObjects),
        info = transaction.objectStore(CDIndexedDBInfo),
        header = info.get(CDIndexedDBHeaderKey),
        finish = function(stored, news, rows)
        {
            if (news != nil && [store _takeNews:news rows:rows header:stored])
                outcome.changed = YES;

            store._databaseTransaction = stored.historyTransaction || 0;

            if (batch != nil)
                [store _writeBatch:batch inTransaction:transaction header:stored];
        };

    header.onsuccess = function()
    {
        var stored = header.result || {};

        if (batch != nil && (stored.historyTransaction || 0) === store._databaseTransaction)
        {
            finish(stored, nil, nil);
            return;
        }

        var all = info.getAll();

        all.onsuccess = function()
        {
            var news = [store _newsInRecords:all.result || [] header:stored];

            /* A transaction that was purged before it was read here: what
               it changed is not known, so every row is read. */
            if (news.gap)
            {
                var everything = objects.getAll();

                everything.onsuccess = function()
                {
                    var rows = new Map(),
                        records = everything.result || [];

                    for (var index = 0; index < records.length; index++)
                        rows.set(CDIndexedDBRecordKey(records[index]), records[index]);

                    finish(stored, news, rows);
                };

                return;
            }

            var keys = new Set();

            news.foreign.forEach(function(record)
            {
                CDIndexedDBRowKeysOfTransaction(record).forEach(function(key)
                {
                    keys.add(key);
                });
            });

            if (!keys.size)
            {
                finish(stored, news, new Map());
                return;
            }

            var rows = new Map(),
                awaited = keys.size;

            keys.forEach(function(key)
            {
                var row = objects.get(key);

                row.onsuccess = function()
                {
                    rows.set(key, row.result || nil);

                    if (--awaited === 0)
                        finish(stored, news, rows);
                };
            });
        };
    };
}

/* What the database's history has that the store has not, and the other
   way about: { foreign: the transactions of other stacks not read yet,
   purged: the numbers another stack has purged, gap: whether a
   transaction was written and purged between two readings }. */
- (Object)_newsInRecords:(Array)records header:(Object)stored
{
    var present = new Set(),
        purging = new Set(),
        news = { foreign: [], purged: [], gap: NO },
        store = self;

    _historyPurging.forEach(function(record)
    {
        purging.add(record.number);
    });

    for (var index = 0; index < records.length; index++)
    {
        var record = records[index];

        if (record == nil || record.history !== true)
            continue;

        present.add(record.number);

        if (!_historyKnown.has(record.number) && !purging.has(record.number))
            news.foreign.push(record);
    }

    _historyKnown.forEach(function(record, number)
    {
        if (!present.has(number))
            news.purged.push(number);
    });

    var last = stored.historyTransaction || 0;

    if (last - _databaseTransaction > 100000)
        news.gap = YES;

    for (var number = _databaseTransaction + 1; !news.gap && number <= last; number++)
        news.gap = !present.has(number) && !_historyKnown.has(number) && !purging.has(number);

    news.foreign.sort(function(first, second)
    {
        return first.number - second.number;
    });

    return news;
}

/* The store is made current with what was read, all in one event - no
   history fetch finds the one without the other: the transactions
   another stack purged go, the store's own that are not written yet are
   numbered after the database's last when the numbers they were given
   are another stack's there, the other stacks' transactions are the
   store's too, and the rows they changed are its nodes'.  YES when there
   is something to tell of. */
- (BOOL)_takeNews:(Object)news rows:(Map)rows header:(Object)stored
{
    var last = stored.historyTransaction || 0,
        lastChange = stored.historyChange || 0,
        index;

    if (news.purged.length > 0)
    {
        var gone = new Set(news.purged);

        news.purged.forEach(function(number)
        {
            _historyKnown.delete(number);
        });

        _history = _history.filter(function(record)
        {
            return !gone.has(record.number) || _historyPending.indexOf(record) !== -1;
        });
    }

    if (_historyPending.length > 0 && last >= _historyPending[0].number)
    {
        _historyRenumbered.push([_historyPending[0].number, _historyPending[_historyPending.length - 1].number]);

        for (index = 0; index < _historyPending.length; index++)
        {
            var changes = _historyPending[index].changes || [];

            _historyPending[index].number = ++last;

            for (var each = 0; each < changes.length; each++)
                changes[each].id = ++lastChange;
        }
    }

    if (news.foreign.length > 0)
    {
        var taken = new Set();

        news.foreign.forEach(function(record)
        {
            taken.add(record.number);
            _historyKnown.set(record.number, record);
        });

        /* One of the store's own that never reached the database gives
           way to the transaction that has its number there. */
        _history = _history.filter(function(record)
        {
            return !taken.has(record.number) || _historyPending.indexOf(record) !== -1;
        }).concat(news.foreign);
    }

    _history.sort(function(first, second)
    {
        return first.number - second.number;
    });

    _historyTransactionNumber = Math.max(_historyTransactionNumber, last);
    _historyChangeID = Math.max(_historyChangeID, lastChange);

    if (stored.historyRenumbered)
        for (index = 0; index < stored.historyRenumbered.length; index++)
        {
            var range = stored.historyRenumbered[index],
                have = NO;

            for (var each = 0; each < _historyRenumbered.length; each++)
                have = have || (_historyRenumbered[each][0] === range[0] && _historyRenumbered[each][1] === range[1]);

            if (!have)
                _historyRenumbered.push(range);
        }

    [self _takeRows:rows whole:news.gap];

    return news.gap || news.foreign.length > 0 || news.purged.length > 0;
}

/* The nodes are given what the database's records say: a record's node
   is made or changed, and the node of a record that is gone is removed.
   whole: these are all the records there are.  A row the store itself is
   still writing is left: the database will have the store's. */
- (void)_takeRows:(Map)rows whole:(BOOL)whole
{
    var entitiesByName = [[[self persistentStoreCoordinator] managedObjectModel] entitiesByName],
        made = [CPMutableSet set],
        removed = [CPMutableSet set],
        changed = [],
        store = self,
        index;

    rows.forEach(function(record, key)
    {
        if (store._rowsWriting.has(key))
            return;

        var slash = key.indexOf("/"),
            entity = [entitiesByName objectForKey:key.substring(0, slash)];

        if (entity == nil)
            return;

        var objectID = [store objectIDForEntity:entity referenceObject:key.substring(slash + 1)],
            node = [store cacheNodeForObjectID:objectID];

        if (record == nil)
        {
            if (node != nil)
                [removed addObject:node];

            return;
        }

        if (node == nil)
        {
            node = [[CPAtomicStoreCacheNode alloc] initWithObjectID:objectID];
            [made addObject:node];
        }

        changed.push([node, record]);
    });

    if (whole)
    {
        var nodes = [[self cacheNodes] allObjects];

        for (index = 0; index < nodes.length; index++)
        {
            var key = [self _recordKeyOfNode:nodes[index]];

            if (!rows.has(key) && !_rowsWriting.has(key))
                [removed addObject:nodes[index]];
        }
    }

    /* Not this store's changes: nothing of them is to be written. */
    [super addCacheNodes:made];
    [self _removeCacheNodes:removed];

    for (index = 0; index < changed.length; index++)
    {
        var node = changed[index][0],
            properties = [[[node objectID] entity] propertiesByName],
            names = [properties allKeys];

        /* What the record has not is nil; a transient value is the
           node's own. */
        for (var each = 0; each < names.length; each++)
            if (![[properties objectForKey:names[each]] isTransient])
                [node setValue:nil forKey:names[each]];

        [self _setValuesOfNode:node fromRecord:changed[index][1] entitiesByName:entitiesByName];
    }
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

/* A transaction that is to go from the database, with the next write;
   one that was never to be written there is only forgotten. */
- (void)_purgeHistoryTransaction:(Object)transaction
{
    if (_historyKnown.get(transaction.number) === transaction)
        _historyKnown.delete(transaction.number);

    if (_historyChanged.has(transaction))
    {
        var pending = _historyPending.indexOf(transaction);

        if (pending !== -1)
            _historyPending.splice(pending, 1);

        _historyChanged.delete(transaction);
        return;
    }

    _historyPurged.add(transaction);
}

/* Where an anchor stands: a number that was given provisionally and then
   changed (see the class) stands before the first such, so that nothing
   another stack wrote under those numbers is passed over. */
- (int)_historyPositionOfNumber:(int)number
{
    for (var index = 0; index < _historyRenumbered.length; index++)
        if (number >= _historyRenumbered[index][0] && number <= _historyRenumbered[index][1])
            number = _historyRenumbered[index][0] - 1;

    return number;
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
    _historyPending.push(transaction);
    _historyChanged.add(transaction);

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
        [self _purgeHistoryTransaction:_history[index]];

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

        /* Under the source's number, which is given as it is. */
        _history.push(transaction);
        _historyChanged.add(transaction);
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

    if (!byDate)
        anchorNumber = [self _historyPositionOfNumber:anchorNumber];

    if ([request _isPurge])
    {
        var kept = [];

        for (index = 0; index < _history.length; index++)
        {
            if (byDate ? (_history[index].timestamp < anchorTime) : (_history[index].number < anchorNumber))
                [self _purgeHistoryTransaction:_history[index]];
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
