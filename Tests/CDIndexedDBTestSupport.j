/*
 * CDIndexedDBTestSupport.j
 * FreeCoreData for Cappuccino
 *
 * IndexedDB for the tests, which run under Node, and a store of it that
 * can be added at once: what the suites FreeCoreData runs on its SQLite
 * store are run on where they ask for batch requests and history.
 */

@import <Foundation/Foundation.j>

@import "../CoreData/CoreData.j"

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

/* The IndexedDB store, added as FreeCoreData's tests add their SQLite
   store: with -addPersistentStoreWithType:..., which answers at once.
   Its database is opened and read first - what
   -addPersistentStoreWithDescription:completionHandler: does - by taking
   the database's turns here, which a test may and an application cannot.
   What a store on the same URL was still writing is in the database by
   then. */
CDIDBTestStoreType = @"IndexedDBTest";

@implementation CDIDBTestStore : CDIndexedDBPersistentStore

+ (CPString)_storeType
{
    return CDIDBTestStoreType;
}

+ (BOOL)_readDatabaseAtURL:(CPURL)url
{
    return [self _readDatabaseAtURL:url options:nil];
}

+ (BOOL)_readDatabaseAtURL:(CPURL)url options:(CPDictionary)options
{
    var answered = NO,
        failure = nil;

    CDIDBSettle();
    [self _prepareStoreAtURL:url options:options completionHandler:function(error)
    {
        failure = error;
        answered = YES;
    }];

    return CDIDBWaitFor(function()
    {
        return answered;
    }) && failure == nil;
}

+ (CPDictionary)metadataForPersistentStoreWithURL:(CPURL)url error:(@ref)error
{
    [self _readDatabaseAtURL:url];

    return [super metadataForPersistentStoreWithURL:url error:error];
}

- (id)initWithPersistentStoreCoordinator:(CPPersistentStoreCoordinator)coordinator configurationName:(CPString)configurationName URL:(CPURL)url options:(CPDictionary)options
{
    [[self class] _readDatabaseAtURL:url options:options];

    return [super initWithPersistentStoreCoordinator:coordinator configurationName:configurationName URL:url options:options];
}

@end

[CPPersistentStoreCoordinator registerStoreClass:[CDIDBTestStore class] forStoreType:CDIDBTestStoreType];
