/*
 * CPManagedObjectContext.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSManagedObjectContext.m.
 * Copyright (c) 2008 Dan Knapp
 * Portions Copyright (c) Christopher J. W. Lloyd / Cocotron Project (https://github.com/cjwl/cocotron)
 *
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CoreDataUtilities.j"
@import "CoreDataErrors.j"
@import "CDValueMap.j"
@import "CDObjectConstants.j"
@import "CPOrderedSet.j"
@import "CPManagedObjectID.j"
@import "CPManagedObjectModel.j"
@import "CPEntityDescription.j"
@import "CPAttributeDescription.j"
@import "CPRelationshipDescription.j"
@import "CPExpressionDescription.j"
@import "CPFetchRequest.j"
@import "CPProgress.j"
@import "CPAsynchronousFetchRequest.j"
@import "CPBatchInsertRequest.j"
@import "CPBatchUpdateRequest.j"
@import "CPBatchDeleteRequest.j"
@import "CPPersistentStoreResult.j"
@import "CPSaveChangesRequest.j"
@import "CPPersistentStore.j"
@import "CPAtomicStore.j"
@import "CPAtomicStoreCacheNode.j"
@import "CPIncrementalStore.j"
@import "CPIncrementalStoreNode.j"
@import "CPPersistentStoreCoordinator.j"
@import "CPManagedObject.j"
@import "CPMergePolicy.j"
@import "CDBatchFaultingArray.j"

@class CDSaveInFlight

/* The names are Apple's. */
CPManagedObjectContextWillSaveNotification = @"NSManagingContextWillSaveChangesNotification";
CPManagedObjectContextDidSaveNotification = @"NSManagingContextDidSaveChangesNotification";
CPManagedObjectContextObjectsDidChangeNotification = @"NSObjectsChangedInManagingContextNotification";

CPInsertedObjectsKey = @"inserted";
CPUpdatedObjectsKey = @"updated";
CPDeletedObjectsKey = @"deleted";
CPRefreshedObjectsKey = @"refreshed";
CPInvalidatedObjectsKey = @"invalidated";
CPInvalidatedAllObjectsKey = @"invalidatedAll";

CPManagedObjectContextDidSaveObjectIDsNotification = @"NSManagedObjectContextDidSaveObjectIDsNotification";

CPInsertedObjectIDsKey = @"inserted_objectIDs";
CPUpdatedObjectIDsKey = @"updated_objectIDs";
CPDeletedObjectIDsKey = @"deleted_objectIDs";

CPConfinementConcurrencyType = 0;
CPPrivateQueueConcurrencyType = 1;
CPMainQueueConcurrencyType = 2;

/* The object a havingPredicate is evaluated against.  Column keys
   (grouped columns and expression-description names) answer with the
   assembled row's value; any other key path answers with the array of
   that key path's non-null values across the group's rows, so an
   aggregate expression in the predicate - Apple's required form,
   count:(name) > 1 - computes over the group exactly like SQL's
   HAVING COUNT(name). */
@implementation CDGroupRow : CPObject
{
    CPDictionary _row;
    CPArray      _group;
}

- (id)initWithRow:(CPDictionary)row group:(CPArray)group
{
    if (self = [super init])
    {
        _row = row;
        _group = group;
    }

    return self;
}

- (id)valueForKey:(CPString)key
{
    var value = [_row objectForKey:key];

    if (value != nil)
        return value;

    var values = [];

    for (var index = 0; index < _group.length; index++)
    {
        var snapshotValue = [_group[index] valueForKey:key];

        if (snapshotValue != nil && snapshotValue !== [CPNull null])
            values.push(snapshotValue);
    }

    return values;
}

@end

/* There is one thread: a context of any concurrency type is used where it
   is, -performBlockAndWait: runs its block at once and -performBlock:
   after the current event (so that its caller goes on first, as it would
   on a queue). */
@implementation CPManagedObjectContext : CPObject
{
    CPPersistentStoreCoordinator _storeCoordinator;
    CPUndoManager                _undoManager;
    BOOL                         _retainsRegisteredObjects;
    BOOL                         _propagatesDeletesAtEndOfEvent;
    CPTimeInterval               _stalenessInterval;
    id                           _mergePolicy;

    int                          _concurrencyType;
    CPString                     _contextName;
    CPString                     _transactionAuthor;

    /* Nested contexts: a child saves into its parent instead of the
       store, and fetches through it. */
    CPManagedObjectContext       _parentContext;
    BOOL                         _automaticallyMergesChangesFromParent;
    id                           _parentMergeObserver;

    /* Its objects, which it holds: nothing here can hold them weakly, as
       Apple's context and FreeCoreData's do, so every one stays until it
       is let go of (-reset, -refreshObject:mergeChanges:). */
    CPMutableSet                 _registeredObjects;

    CPMutableSet                 _insertedObjects;
    CPMutableSet                 _updatedObjects;
    CPMutableSet                 _deletedObjects;

    /* Changes accumulated since the last objects-did-change notification. */
    CPMutableSet                 _pendingInsertedObjects;
    CPMutableSet                 _pendingUpdatedObjects;
    CPMutableSet                 _pendingDeletedObjects;
    CPMutableSet                 _pendingRefreshedObjects;

    CDValueMap                   _objectIdToObject;   /* object ID -> object */

    BOOL                         _requestedProcessPendingChanges;
    /* How deep inside -processPendingChanges' propagation and undo
       registration: a fetch made from there (an object's
       -prepareForDeletion, an observer of a nullify) does not process
       them again. */
    int                          _processingPendingChanges;
    /* An object deleted since the event's changes were last processed:
       only then does a fetch process them first, as Apple's does. */
    BOOL                         _deletedSinceProcessing;
    /* Objects deleted in this context since their rules were last
       applied - not those a merge marks deleted, whose rules the saving
       context applied. */
    CPMutableSet                 _deletionsToPropagate;
    /* Objects a merge of another context's save marked deleted: their rows
       are gone, so a save reports them but writes nothing for them. */
    CPMutableSet                 _mergedDeletions;

    /* Undo support: pre-change values, insertions and deletions captured
       since the last processPendingChanges, registered with the undo
       manager as one operation per change event. */
    CDValueMap                   _undoEventOldValues;   /* object -> {key -> old primitive} */
    CPMutableArray               _undoEventInserted;
    CPMutableArray               _undoEventDeleted;     /* records: object, snapshot, wasInserted */
    int                          _undoRegistrationDisabled;

    /* Port only: the save a store is taking its time over, and those
       asked for meanwhile (CDAsynchronousSave.j). */
    CDSaveInFlight               _saveInFlight;
    CPMutableArray               _savesWaiting;
}

- (id)init
{
    if (!(self = [super init]))
        return nil;

    _storeCoordinator = nil;
    /* No undo manager by default, matching Apple since macOS 10.12 /
       iOS: undo support costs a pre-change snapshot per mutation, so it
       is opt-in via -setUndoManager:. */
    _undoManager = nil;
    _undoEventOldValues = [CDValueMap map];
    _undoEventInserted = [];
    _undoEventDeleted = [];
    _undoRegistrationDisabled = 0;
    _registeredObjects = [[CPMutableSet alloc] init];
    _retainsRegisteredObjects = NO;
    _insertedObjects = [[CPMutableSet alloc] init];
    _updatedObjects = [[CPMutableSet alloc] init];
    _deletedObjects = [[CPMutableSet alloc] init];
    _pendingInsertedObjects = [[CPMutableSet alloc] init];
    _pendingUpdatedObjects = [[CPMutableSet alloc] init];
    _pendingDeletedObjects = [[CPMutableSet alloc] init];
    _pendingRefreshedObjects = [[CPMutableSet alloc] init];

    _objectIdToObject = [CDValueMap map];
    _requestedProcessPendingChanges = NO;
    _processingPendingChanges = 0;
    _deletedSinceProcessing = NO;
    _deletionsToPropagate = [[CPMutableSet alloc] init];
    _mergedDeletions = [[CPMutableSet alloc] init];
    /* Apple's default: a deletion's rules are applied as the event that
       made it ends, not at the save. */
    _propagatesDeletesAtEndOfEvent = YES;
    /* Apple's default: a row the coordinator keeps fills a fault however
       old it is (-1); 0 always asks the store. */
    _stalenessInterval = -1;
    _concurrencyType = CPConfinementConcurrencyType;
    _contextName = nil;
    _transactionAuthor = nil;
    _parentContext = nil;
    _automaticallyMergesChangesFromParent = NO;
    _parentMergeObserver = nil;
    _mergePolicy = CPErrorMergePolicy;

    return self;
}

- (id)initWithConcurrencyType:(int)concurrencyType
{
    if (self = [self init])
        _concurrencyType = concurrencyType;

    return self;
}

- (int)concurrencyType
{
    return _concurrencyType;
}

- (CPString)name
{
    return _contextName;
}

- (void)setName:(CPString)value
{
    _contextName = [value copy];
}

- (CPString)transactionAuthor
{
    return _transactionAuthor;
}

- (void)setTransactionAuthor:(CPString)author
{
    _transactionAuthor = [author copy];
}

- (CPManagedObjectContext)parentContext
{
    return _parentContext;
}

/* Rebuilds the automatic-merge subscription for the current parent /
   coordinator arrangement.  (The observer holds the context: one that
   merges automatically is let go of by setting that off.) */
- (void)_installParentMergeObserverIfNeeded
{
    var center = [CPNotificationCenter defaultCenter];

    if (_parentMergeObserver != nil)
    {
        [center removeObserver:_parentMergeObserver];
        _parentMergeObserver = nil;
    }

    if (!_automaticallyMergesChangesFromParent)
        return;

    var receiver = self;

    /* nil = observe every context */
    _parentMergeObserver = [center addObserverForName:CPManagedObjectContextDidSaveNotification object:_parentContext queue:nil usingBlock:function(note)
    {
        if ([note object] === receiver)
            return;

        /* coordinator-parented contexts merge saves of their coordinator
           siblings; a child context observes exactly its parent */
        if (receiver._parentContext == nil &&
            [[note object] persistentStoreCoordinator] !== [receiver persistentStoreCoordinator])
            return;

        if (receiver._concurrencyType === CPConfinementConcurrencyType)
            [receiver mergeChangesFromContextDidSaveNotification:note];
        else
            [receiver performBlock:function()
            {
                [receiver mergeChangesFromContextDidSaveNotification:note];
            }];
    }];
}

/* A parent hop that also works when the target is a legacy
   thread-confined context. */
- (void)_performAsChainMemberAndWait:(Function)block
{
    block();
}

- (void)setParentContext:(CPManagedObjectContext)parent
{
    _parentContext = parent;
    [self _installParentMergeObserverIfNeeded];
}

- (BOOL)automaticallyMergesChangesFromParent
{
    return _automaticallyMergesChangesFromParent;
}

- (void)setAutomaticallyMergesChangesFromParent:(BOOL)value
{
    _automaticallyMergesChangesFromParent = value;
    [self _installParentMergeObserverIfNeeded];
}

/* A "user event", per Apple's performBlock: contract: pending changes are
   processed when the block finishes. */
- (void)_runQueuedEventBlock:(Function)block
{
    block();
    [self processPendingChanges];
}

- (void)_raiseIfConfinement:(SEL)selector
{
    if (_concurrencyType === CPConfinementConcurrencyType)
        [CPException raise:CPInvalidArgumentException
                    format:@"%@ can only be used on a CPManagedObjectContext that was created with a queue (CPMainQueueConcurrencyType or CPPrivateQueueConcurrencyType).", CPStringFromSelector(selector)];
}

- (void)performBlock:(Function)block
{
    [self _raiseIfConfinement:_cmd];

    var receiver = self;

    /* asynchronous even from the context's own queue, like
       dispatch_async: the block waits on the run loop, which a timeout
       turns in case no event does */
    [[CPRunLoop mainRunLoop] performBlock:function()
    {
        [receiver _runQueuedEventBlock:block];
    } argument:nil order:0 modes:[CPDefaultRunLoopMode]];

    setTimeout(function()
    {
        [[CPRunLoop mainRunLoop] limitDateForMode:CPDefaultRunLoopMode];
    }, 0);
}

- (void)performBlockAndWait:(Function)block
{
    [self _raiseIfConfinement:_cmd];

    /* No processPendingChanges - Apple documents performBlockAndWait: as
       not providing it. */
    block();
}

- (CPPersistentStoreCoordinator)persistentStoreCoordinator
{
    /* walks the chain: a child context reaches the root's coordinator */
    if (_storeCoordinator == nil && _parentContext != nil)
        return [_parentContext persistentStoreCoordinator];

    return _storeCoordinator;
}

- (CPUndoManager)undoManager
{
    return _undoManager;
}

- (BOOL)retainsRegisteredObjects
{
    return _retainsRegisteredObjects;
}

- (BOOL)propagatesDeletesAtEndOfEvent
{
    return _propagatesDeletesAtEndOfEvent;
}

- (CPTimeInterval)stalenessInterval
{
    return _stalenessInterval;
}

- (id)mergePolicy
{
    return _mergePolicy;
}

- (void)_discardPendingChangeNotifications
{
    _deletedSinceProcessing = NO;
    [_pendingInsertedObjects removeAllObjects];
    [_pendingUpdatedObjects removeAllObjects];
    [_pendingDeletedObjects removeAllObjects];
    [_pendingRefreshedObjects removeAllObjects];
}

- (void)persistentStoresDidChange:(CPNotification)note
{
    var stores = [[note userInfo] objectForKey:CPRemovedPersistentStoresKey] || [];

    for (var index = 0; index < stores.length; index++)
    {
        var allObjects = [_objectIdToObject allValues];

        for (var each = 0; each < allObjects.length; each++)
        {
            var check = allObjects[each],
                objectID = [check objectID];

            if ([objectID persistentStore] === stores[index])
            {
                [_registeredObjects removeObject:check];
                [_insertedObjects removeObject:check];
                [_updatedObjects removeObject:check];
                [_deletedObjects removeObject:check];
                [_pendingInsertedObjects removeObject:check];
                [_pendingUpdatedObjects removeObject:check];
                [_pendingDeletedObjects removeObject:check];
                [_pendingRefreshedObjects removeObject:check];
                [self _unmapID:objectID];
            }
        }
    }
}

- (void)setPersistentStoreCoordinator:(CPPersistentStoreCoordinator)value
{
    if (_storeCoordinator != nil)
        [[CPNotificationCenter defaultCenter] removeObserver:self name:CPPersistentStoreCoordinatorStoresDidChangeNotification object:_storeCoordinator];

    _storeCoordinator = value;

    if (_storeCoordinator != nil)
        [[CPNotificationCenter defaultCenter] addObserver:self selector:@selector(persistentStoresDidChange:) name:CPPersistentStoreCoordinatorStoresDidChangeNotification object:_storeCoordinator];
}

- (void)setUndoManager:(CPUndoManager)value
{
    if (value === _undoManager)
        return;

    /* Operations already registered target this context and would apply
       stale state if replayed by an orphaned manager. */
    [_undoManager removeAllActionsWithTarget:self];
    [self _clearUndoEventCapture];

    _undoManager = value;
}

/* As Apple's: decided while the context has no objects (after -reset).
   Here every registered object is held whatever this says. */
- (void)setRetainsRegisteredObjects:(BOOL)value
{
    if (!!value === _retainsRegisteredObjects)
        return;

    if ([_registeredObjects count] > 0)
        [CPException raise:CPInternalInconsistencyException
                    format:@"A CPManagedObjectContext's retain policy cannot be changed while it has registered objects.  Trying using reset() first."];

    _retainsRegisteredObjects = !!value;
}

- (void)setPropagatesDeletesAtEndOfEvent:(BOOL)value
{
    _propagatesDeletesAtEndOfEvent = value;
}

- (void)setStalenessInterval:(CPTimeInterval)value
{
    _stalenessInterval = value;
}

- (void)setMergePolicy:(id)value
{
    _mergePolicy = value;
}

/* Each a snapshot, as Apple's are: a caller may change the context while it
   enumerates one (a will-save observer that inserts or deletes), which the
   context's own sets do not allow. */
- (CPSet)registeredObjects
{
    return [CPSet setWithArray:[_registeredObjects allObjects]];
}

- (CPSet)insertedObjects
{
    return [CPSet setWithArray:[_insertedObjects allObjects]];
}

- (CPSet)updatedObjects
{
    /* As Apple's: the objects saved before that have changes not saved
       yet. One inserted since the last save is the inserted objects',
       however it has changed since (the save sends it with them); the
       context's own bookkeeping keeps it in _updatedObjects too. */
    var updated = [CPMutableSet setWithArray:[_updatedObjects allObjects]];

    [updated minusSet:_insertedObjects];

    return updated;
}

- (CPSet)deletedObjects
{
    return [CPSet setWithArray:[_deletedObjects allObjects]];
}

- (BOOL)_hasInsertedObject:(CPManagedObject)object
{
    return [_insertedObjects containsObject:object];
}

- (BOOL)_hasUpdatedObject:(CPManagedObject)object
{
    return [_updatedObjects containsObject:object];
}

- (BOOL)_hasDeletedObject:(CPManagedObject)object
{
    return [_deletedObjects containsObject:object];
}

- (BOOL)hasChanges
{
    /* Matching Apple: YES while there are unsaved inserted, deleted or
       updated objects.  Note that a change made behind KVC's back (such
       as mutating a mutable transformable value in place) is invisible
       here. */
    return [_insertedObjects count] > 0 || [_updatedObjects count] > 0 || [_deletedObjects count] > 0;
}

/* One thread: there is nothing to keep out. */
- (void)lock
{
}

- (void)unlock
{
}

- (BOOL)tryLock
{
    return YES;
}

- (void)undo
{
    [self processPendingChanges];
    [_undoManager undo];
}

- (void)redo
{
    [self processPendingChanges];
    [_undoManager redo];
}

- (void)reset
{
    /* Registered undo operations reference objects this context is about
       to forget.  removeAllActions (not just ...WithTarget:) also clears
       the automatic event group CPUndoManager holds open between run
       loop turns. */
    [_undoManager removeAllActions];
    [self _clearUndoEventCapture];
    [_saveInFlight contextDidReset];   /* port only */

    var invalidated = [],
        objects = [_registeredObjects allObjects];

    for (var index = 0; index < objects.length; index++)
        invalidated.push([objects[index] objectID]);

    [_registeredObjects removeAllObjects];
    [_insertedObjects removeAllObjects];
    [_updatedObjects removeAllObjects];
    [_deletedObjects removeAllObjects];
    [_deletionsToPropagate removeAllObjects];
    [_mergedDeletions removeAllObjects];
    [self _discardPendingChangeNotifications];
    [self _unmapAll];

    /* As Apple's does, at once and whether or not there was anything: the
       IDs of every object the context had, which it has now forgotten (an
       array controller empties its content on it).  Changes still pending
       are not reported. */
    [[CPNotificationCenter defaultCenter] postNotificationName:CPManagedObjectContextObjectsDidChangeNotification
                                                        object:self
                                                      userInfo:[CPDictionary dictionaryWithObject:invalidated forKey:CPInvalidatedAllObjectsKey]];
}

- (void)rollback
{
    /* As Apple's does: what was pending is told first, as processing it
       would, so that the rollback is told of against it. */
    [self processPendingChanges];

    var undoneInsertions = [self insertedObjects],
        undoneDeletions = [self deletedObjects],
        reverted = [self updatedObjects];

    /* Apple documents -rollback as removing EVERYTHING from the undo
       stack. */
    [_undoManager removeAllActions];
    [self _clearUndoEventCapture];
    [_saveInFlight contextDidRollBack];   /* port only */

    var objects = [_registeredObjects allObjects],
        index;

    for (index = 0; index < objects.length; index++)
    {
        [objects[index] _discardChangedValues];
        [objects[index] _invalidateCommittedValues];
    }

    objects = [_insertedObjects allObjects];

    for (index = 0; index < objects.length; index++)
    {
        [_registeredObjects removeObject:objects[index]];
        [self _unmapID:[objects[index] objectID]];
    }

    [_insertedObjects removeAllObjects];
    [_updatedObjects removeAllObjects];
    [_deletedObjects removeAllObjects];
    [_deletionsToPropagate removeAllObjects];
    [_mergedDeletions removeAllObjects];
    [self _discardPendingChangeNotifications];

    /* What it undid, as Apple's tells it: the objects it inserted as
       deleted, those it deleted as inserted (registered again), those it
       changed as updated (as saved again).  An array controller showing
       the context's objects drops what was inserted on it. */
    if ([undoneInsertions count] > 0 || [undoneDeletions count] > 0 || [reverted count] > 0)
    {
        var userInfo = [CPMutableDictionary dictionary];

        if ([undoneInsertions count] > 0)
            [userInfo setObject:undoneInsertions forKey:CPDeletedObjectsKey];
        if ([undoneDeletions count] > 0)
            [userInfo setObject:undoneDeletions forKey:CPInsertedObjectsKey];
        if ([reverted count] > 0)
            [userInfo setObject:reverted forKey:CPUpdatedObjectsKey];

        [[CPNotificationCenter defaultCenter] postNotificationName:CPManagedObjectContextObjectsDidChangeNotification
                                                            object:self
                                                          userInfo:userInfo];
    }
}

- (CPAtomicStoreCacheNode)_cacheNodeForObjectID:(CPManagedObjectID)objectID
{
    return [self _coordinatorLocked_cacheNodeForObjectID:objectID];
}

- (CPAtomicStoreCacheNode)_coordinatorLocked_cacheNodeForObjectID:(CPManagedObjectID)objectID
{
    var store = [_storeCoordinator _persistentStoreForObjectID:objectID];

    return [store cacheNodeForObjectID:objectID];
}

- (CPManagedObject)objectRegisteredForID:(CPManagedObjectID)objectID
{
    return [_objectIdToObject objectForKey:objectID];
}

/* Whether the coordinator's row cache is told that this context holds
   objectID's row - a root context's, with a permanent ID: a child's rows
   come from its parent, and a temporary ID has none.  Only the rows of
   stores that read many rows in one go (whose fetches refresh the cache)
   are kept. */
- (BOOL)_holdsRowsOfObjectID:(CPManagedObjectID)objectID
{
    var store = [objectID persistentStore];

    return _parentContext == nil && _storeCoordinator != nil && ![objectID isTemporaryID] &&
           [store respondsToSelector:@selector(_rowsForObjectIDs:)] &&
           [store respondsToSelector:@selector(_writeGeneration)];
}

/* The object holds its row while it is mapped. */
- (void)_mapObject:(CPManagedObject)object forID:(CPManagedObjectID)objectID
{
    if ([self _holdsRowsOfObjectID:objectID])
        [object _holdRowInCache:[_storeCoordinator _rowCache]];

    [_objectIdToObject setObject:object forKey:objectID];
}

- (void)_unmapID:(CPManagedObjectID)objectID
{
    var object = [_objectIdToObject objectForKey:objectID];

    if (object == nil)
        return;

    [_objectIdToObject removeObjectForKey:objectID];
    [object _letGoOfRow];
}

- (void)_unmapAll
{
    var objects = [_objectIdToObject allValues];

    for (var index = 0; index < objects.length; index++)
        [objects[index] _letGoOfRow];

    [_objectIdToObject removeAllObjects];
}

- (void)_registerObject:(CPManagedObject)object
{
    [_registeredObjects addObject:object];
    [self _mapObject:object forID:[object objectID]];

    /* Not observed: the object tells this context of its changes itself
       (-_object:didChangeValueForKey:). */
}

- (CPManagedObject)objectWithID:(CPManagedObjectID)objectID
{
    var result = [_objectIdToObject objectForKey:objectID];

    if (result == nil)
    {
        result = [[CPManagedObject alloc] initWithObjectID:objectID managedObjectContext:self];
        [self _registerObject:result];
    }

    return result;
}

/* --- CPDictionaryResultType shaping ------------------------------- */

@end

var CDColumnAttribute = 0,
    CDColumnRelationship = 1,
    CDColumnExpression = 2,
    CDColumnAggregate = 3;

function CDStrippedFunctionName(name)
{
    return [name hasSuffix:@":"] ? name.substring(0, name.length - 1) : name;
}

/* Recognizes count:/sum:/min:/max:/average: over a single key path;
   returns the canonical function name and the key path (through the
   reference), or nil. */
function CDAggregateFunction(expression, keyPathOut)
{
    if ([expression expressionType] !== CPFunctionExpressionType)
        return nil;

    var name = CDStrippedFunctionName([expression function]);

    if (name === @"avg")
        name = @"average";

    if (!(name === @"count" || name === @"sum" || name === @"min" || name === @"max" || name === @"average"))
        return nil;

    var args = [expression arguments];

    if ([args count] !== 1 || [args[0] expressionType] !== CPKeyPathExpressionType)
        return nil;

    if (keyPathOut)
        @deref(keyPathOut) = [args[0] keyPath];

    return name;
}

/* An atomic store evaluates a fetch's predicate against its cache nodes,
   where a relationship's value is a node: a row there is its node. */
function CDCacheNodeForObjectID(objectID, store)
{
    if ([objectID persistentStore] !== store)
        return nil;

    return [store cacheNodeForObjectID:objectID];
}

/* A relationship value in a snapshot may be a managed object (committed
   values), a cache node (atomic property caches), or already an object
   ID; dictionary rows carry the object ID, as on Apple. */
function CDObjectIDFromRelationshipValue(value)
{
    if ([value isKindOfClass:[CPManagedObjectID class]])
        return value;

    if ([value isKindOfClass:[CPManagedObject class]] || [value isKindOfClass:[CPAtomicStoreCacheNode class]])
        return [value objectID];

    return nil;
}

function CDSnapshotValueForKeyPath(snapshot, keyPath)
{
    var value = [snapshot valueForKeyPath:keyPath];

    return (value === [CPNull null] || value === undefined) ? nil : value;
}

/* Collects everything a key path reaches, one entry per row reached.

   A key path that crosses a to-many fans out - count:(friends) is how many
   friends there are, sum:(employees.age) adds up as many ages as there are
   employees - so the walk is done by hand rather than with
   -valueForKeyPath:, which answers a set for a set and would fold two
   employees of the same age into one value. */
function CDCollectKeyPathValues(value, segments, index, into)
{
    if (value == nil || value === [CPNull null])
        return;

    if ([value isKindOfClass:[CPSet class]] || [value isKindOfClass:[CPArray class]] || [value isKindOfClass:[CPOrderedSet class]])
    {
        var members = CDMembers(value);

        for (var each = 0; each < members.length; each++)
            CDCollectKeyPathValues(members[each], segments, index, into);

        return;
    }

    if (index >= segments.length)
    {
        into.push(value);
        return;
    }

    CDCollectKeyPathValues([value valueForKey:segments[index]], segments, index + 1, into);
}

function CDAggregateValue(aFunction, keyPath, snapshots)
{
    var values = [],
        segments = keyPath.split("."),
        index;

    for (index = 0; index < snapshots.length; index++)
        CDCollectKeyPathValues(snapshots[index], segments, 0, values);

    if (aFunction === @"count")
        return values.length;

    if (!values.length)
        return nil;

    if (aFunction === @"sum" || aFunction === @"average")
    {
        var sum = 0;

        for (index = 0; index < values.length; index++)
            sum += values[index];

        return (aFunction === @"sum") ? sum : sum / values.length;
    }

    if (aFunction === @"min" || aFunction === @"max")
    {
        var wanted = (aFunction === @"min") ? CPOrderedAscending : CPOrderedDescending,
            best = values[0];

        for (index = 1; index < values.length; index++)
            if ([values[index] compare:best] === wanted)
                best = values[index];

        return best;
    }

    return nil;
}

/* Values held for the undo manager: primitive relationship collections
   are mutated in place by inverse maintenance, so they are copied on
   capture and again on restore; attribute values are kept as they are.
   nil is boxed as CPNull. */
function CDUndoCapturedValue(value)
{
    if (value == nil)
        return [CPNull null];

    if ([value isKindOfClass:[CPSet class]])
        return [CPMutableSet setWithArray:[value allObjects]];

    if ([value isKindOfClass:[CPArray class]])
        return value.slice();

    return value;
}

function CDUndoRestoredValue(value)
{
    return (value === [CPNull null]) ? nil : CDUndoCapturedValue(value);
}

/* The attribute values of a store node, as a conflict's snapshot. */
function CDSnapshotOfNode(node, entity)
{
    var snapshot = [CPMutableDictionary dictionary],
        attributes = [entity attributesByName],
        names = [attributes allKeys];

    for (var index = 0; index < names.length; index++)
    {
        var attribute = [attributes objectForKey:names[index]];

        if ([attribute isTransient])
            continue;

        var value = [node valueForPropertyDescription:attribute];

        if (value != nil && value !== [CPNull null])
            [snapshot setObject:value forKey:names[index]];
    }

    return snapshot;
}

/* Whether the given store persists the object the ID names.  Identity
   covers the ordinary case; the identifier comparison covers IDs that
   came from another coordinator's store instance on the same store (same
   store UUID). */
function CDStoreServesObjectID(store, objectID)
{
    if ([objectID persistentStore] === store)
        return YES;

    var identifier = [objectID storeIdentifier];

    return identifier != nil && [identifier isEqualToString:[store identifier]];
}

@implementation CPManagedObjectContext (CDFetching)

/* A row snapshot with the named relationships resolved to their objects,
   so that a key path can be walked through them.

   A raw row snapshot answers a to-many with an unfired fault and a to-one
   with an object ID, and neither can be walked any further, so these are
   filled in from the managed object - firing exactly the faults the request
   needs and no others. */
- (CPDictionary)_snapshotOf:(CPManagedObject)object relationships:(CPSet)relationships
{
    var snapshot = [object _committedValues];

    if (![relationships count])
        return snapshot;

    var filled = [CPMutableDictionary dictionary],
        names = [relationships allObjects];

    if (snapshot != nil)
        [filled addEntriesFromDictionary:snapshot];

    for (var index = 0; index < names.length; index++)
    {
        var value = [object valueForKey:names[index]];

        [filled setObject:(value != nil) ? value : [CPNull null] forKey:names[index]];
    }

    return filled;
}

/* The relationships a dictionary request's key paths go through - those
   of its aggregates, and those it groups by or fetches (manager.name) -
   whose snapshot values have to be the related objects for the key path
   to be read on. */
- (CPSet)_relationshipsReachedByKeyPaths:(CPFetchRequest)request
{
    var names = [CPMutableSet set],
        relationships = [[request entity] relationshipsByName],
        keyPaths = [],
        properties = [request propertiesToFetch] || [],
        index;

    for (index = 0; index < properties.length; index++)
    {
        var property = properties[index];

        if ([property isKindOfClass:[CPString class]])
        {
            keyPaths.push(property);
            continue;
        }

        if (![property isKindOfClass:[CPExpressionDescription class]])
            continue;

        var expression = [property expression],
            keyPath = nil;

        if ([expression expressionType] === CPKeyPathExpressionType)
            keyPaths.push([expression keyPath]);
        else if (CDAggregateFunction(expression, @ref(keyPath)) != nil)
        {
            /* count:(reports) reads the relationship itself. */
            var first = keyPath.split(".")[0];

            if ([relationships objectForKey:first] != nil)
                [names addObject:first];
        }
    }

    properties = [request propertiesToGroupBy] || [];

    for (index = 0; index < properties.length; index++)
    {
        var property = properties[index];

        if ([property isKindOfClass:[CPString class]])
            keyPaths.push(property);
        else if ([property isKindOfClass:[CPExpressionDescription class]] &&
                 [[property expression] expressionType] === CPKeyPathExpressionType)
            keyPaths.push([[property expression] keyPath]);
    }

    for (index = 0; index < keyPaths.length; index++)
    {
        var segments = keyPaths[index].split(".");

        if (segments.length > 1 && [relationships objectForKey:segments[0]] != nil)
            [names addObject:segments[0]];
    }

    return names;
}

/* Whether the rows this request asks for stand one-to-one with the
   objects behind them.  Grouping collapses several into one, and an
   aggregate without grouping collapses all of them into one; in either
   case a row's keys - the grouped columns and the expression
   descriptions' names - are the only things it can be sorted by, and
   they do not exist until the rows are built. */
- (BOOL)_dictionaryRequestReshapesRows:(CPFetchRequest)request
{
    if ([[request propertiesToGroupBy] count] > 0)
        return YES;

    var properties = [request propertiesToFetch] || [],
        descriptors = [request sortDescriptors] || [];

    /* A sort by an expression description's name - "the nearest first",
       by the distance a row carries - is a name on a row, not a key on any
       object, so it too is taken once the rows exist. */
    for (var each = 0; each < descriptors.length; each++)
        for (var index = 0; index < properties.length; index++)
            if ([properties[index] isKindOfClass:[CPExpressionDescription class]] &&
                [properties[index] name] === [descriptors[each] key])
                return YES;

    for (var index = 0; index < properties.length; index++)
        if ([properties[index] isKindOfClass:[CPExpressionDescription class]])
        {
            var expression = [properties[index] expression];

            if ([expression expressionType] === CPFunctionExpressionType)
            {
                var aFunction = [expression function];

                if (aFunction === @"count:" || aFunction === @"sum:" || aFunction === @"min:" || aFunction === @"max:" || aFunction === @"average:")
                    return YES;
            }
        }

    return NO;
}

/* YES when the request's dictionary shaping goes beyond plain attribute
   columns - grouping, a having filter, expression columns, or
   relationship columns - and must therefore be done by the context
   rather than passed through to a store. */
- (BOOL)_dictionaryRequestNeedsContextShaping:(CPFetchRequest)request
{
    if ([[request propertiesToGroupBy] count] > 0 || [request havingPredicate] != nil)
        return YES;

    var properties = [request propertiesToFetch] || [];

    for (var index = 0; index < properties.length; index++)
    {
        var property = properties[index];

        if ([property isKindOfClass:[CPExpressionDescription class]] ||
            [property isKindOfClass:[CPRelationshipDescription class]])
            return YES;

        if ([property isKindOfClass:[CPString class]] &&
            [[[request entity] relationshipsByName] objectForKey:property] != nil)
            return YES;
    }

    return NO;
}

/* Builds CPDictionaryResultType rows from saved snapshots (cache-node
   property caches or committed-value dictionaries).

   Columns come from propertiesToFetch - attribute names or
   descriptions, to-one relationships (the row carries the related
   object's ID), and CPExpressionDescriptions (the row carries the
   expression's value under the description's name; aggregates
   [count:/sum:/min:/max:/average: of a key path] compute over the
   row group).  A to-many relationship column raises, as on Apple.
   With no propertiesToFetch, every attribute of the entity is a
   column.

   When propertiesToGroupBy is set the snapshots are grouped by those
   values and one row per group is returned; havingPredicate then
   filters the assembled rows.  Aggregate columns with no grouping
   collapse everything into a single row.  Otherwise one row per
   snapshot, with returnsDistinctResults collapsing equal rows in
   order.  Rows here are unwindowed - the caller applies
   fetchOffset/fetchLimit to the returned rows. */
- (CPArray)_dictionaryResultsForRequest:(CPFetchRequest)request snapshots:(CPArray)snapshots
{
    var columnNames = [],
        columnKinds = [],
        columnExpressions = [],   /* nil for non-expression columns */
        properties = [request propertiesToFetch] || [],
        relationships = [[request entity] relationshipsByName],
        hasAggregates = NO,
        index;

    if (properties.length > 0)
    {
        for (index = 0; index < properties.length; index++)
        {
            var property = properties[index];

            if ([property isKindOfClass:[CPExpressionDescription class]])
            {
                var expression = [property expression],
                    aggregate = (CDAggregateFunction(expression, nil) != nil);

                columnNames.push([property name]);
                columnKinds.push(aggregate ? CDColumnAggregate : CDColumnExpression);
                columnExpressions.push(expression);

                if (aggregate)
                    hasAggregates = YES;

                continue;
            }

            var name = [property isKindOfClass:[CPString class]] ? property : [property name],
                relationship = [relationships objectForKey:name];

            if (relationship != nil)
            {
                if ([relationship isToMany])
                    [CPException raise:CPInvalidArgumentException format:@"Invalid to-many relationship in setPropertiesToFetch: (%@)", name];

                columnNames.push(name);
                columnKinds.push(CDColumnRelationship);
                columnExpressions.push(nil);
                continue;
            }

            columnNames.push(name);
            columnKinds.push(CDColumnAttribute);
            columnExpressions.push(nil);
        }
    }
    else
    {
        var names = [[[[request entity] attributesByName] allKeys] sortedArrayUsingSelector:@selector(compare:)];

        for (index = 0; index < names.length; index++)
        {
            columnNames.push(names[index]);
            columnKinds.push(CDColumnAttribute);
            columnExpressions.push(nil);
        }
    }

    /* Group membership: each element of groups is the array of snapshots
       the row is built from - one group per distinct groupBy tuple, one
       group per snapshot without grouping, or a single all-rows group
       for ungrouped aggregates. */
    var groupBy = [request propertiesToGroupBy] || [],
        groups = [];

    if (groupBy.length > 0)
    {
        var groupKeys = [];   /* parallel, first-seen order */

        for (index = 0; index < snapshots.length; index++)
        {
            var snapshot = snapshots[index],
                key = [];

            for (var each = 0; each < groupBy.length; each++)
            {
                var property = groupBy[each],
                    value = nil;

                if ([property isKindOfClass:[CPExpressionDescription class]])
                    value = [[property expression] expressionValueWithObject:snapshot context:nil];
                else
                    value = CDSnapshotValueForKeyPath(snapshot, [property isKindOfClass:[CPString class]] ? property : [property name]);

                key.push((value != nil) ? value : [CPNull null]);
            }

            var found = [groupKeys indexOfObject:key];

            if (found === CPNotFound)
            {
                groupKeys.push(key);
                groups.push([snapshot]);
            }
            else
                groups[found].push(snapshot);
        }
    }
    else if (hasAggregates)
        groups.push(snapshots);
    else
        for (index = 0; index < snapshots.length; index++)
            groups.push([snapshots[index]]);

    var having = [request havingPredicate],
        result = [],
        perRow = (!groupBy.length && !hasAggregates);

    for (index = 0; index < groups.length; index++)
    {
        var group = groups[index],
            first = group.length > 0 ? group[0] : nil,
            row = [CPMutableDictionary dictionary];

        for (var column = 0; column < columnNames.length; column++)
        {
            var name = columnNames[column],
                value = nil;

            switch (columnKinds[column])
            {
                case CDColumnAttribute:
                    value = CDSnapshotValueForKeyPath(first, name);

                    if ([value isKindOfClass:[CPAtomicStoreCacheNode class]] ||
                        [value isKindOfClass:[CPSet class]] || [value isKindOfClass:[CPArray class]] ||
                        [value isKindOfClass:[CPManagedObjectID class]] ||
                        [value isKindOfClass:[CPManagedObject class]])
                        value = nil;   /* stray relationship value under an attribute-style column */
                    break;

                case CDColumnRelationship:
                    value = CDObjectIDFromRelationshipValue([first objectForKey:name]);
                    break;

                case CDColumnExpression:
                    value = [columnExpressions[column] expressionValueWithObject:first context:nil];

                    if (value === [CPNull null] || value === undefined)
                        value = nil;
                    break;

                case CDColumnAggregate:
                    var keyPath = nil,
                        aFunction = CDAggregateFunction(columnExpressions[column], @ref(keyPath));

                    value = CDAggregateValue(aFunction, keyPath, group);
                    break;
            }

            if (value != nil)
                [row setObject:value forKey:name];
        }

        if (having != nil && ![having evaluateWithObject:[[CDGroupRow alloc] initWithRow:row group:group]])
            continue;

        if (perRow && [request returnsDistinctResults] && [result containsObject:row])
            continue;

        result.push(row);
    }

    return result;
}

/* Applies the request's object-realization options to an object-result
   array: returnsObjectsAsFaults NO realizes every returned fault, and
   relationshipKeyPathsForPrefetching is fulfilled by walking each key
   path (for incremental stores this drives newValueForRelationship
   during the fetch instead of at first access), on the objects whose
   entity has its first relationship: one may be a subentity's.  Used on
   results the context shaped itself; a store handling a pass-through
   request is responsible for its own options. */
- (void)_finalizeFetchedObjects:(CPArray)objects request:(CPFetchRequest)request
{
    /* A batched answer finalizes each batch as it reads it. */
    if ([request resultType] !== CPManagedObjectResultType || [objects respondsToSelector:@selector(_finalizesItsBatches)])
        return;

    var realize = ![request returnsObjectsAsFaults],
        keyPaths = [request relationshipKeyPathsForPrefetching] || [];

    if (!realize && !keyPaths.length)
        return;

    for (var index = 0; index < objects.length; index++)
    {
        var object = objects[index];

        if (realize && [object isFault])
            [object _committedValues];   /* fires the row fault; to-many stay lazy */

        for (var each = 0; each < keyPaths.length; each++)
            [self _prefetchKeys:keyPaths[each].split(".") ofObject:object];
    }
}

/* Walks a prefetched key path from object one relationship at a time,
   each only where the object reached has it: a key may be a subentity's,
   at any step, and is passed over for objects of other entities. */
- (void)_prefetchKeys:(CPArray)keys ofObject:(CPManagedObject)object
{
    var key = keys[0];

    if ([[[object entity] relationshipsByName] objectForKey:key] == nil)
        return;

    var value = [object valueForKey:key];

    if (keys.length === 1 || value == nil)
        return;

    var rest = keys.slice(1);

    if ([value isKindOfClass:[CPManagedObject class]])
        [self _prefetchKeys:rest ofObject:value];
    else
    {
        var members = CDMembers(value);

        for (var index = 0; index < members.length; index++)
            [self _prefetchKeys:rest ofObject:members[index]];
    }
}

/* The rows of objects, read from store in one go when it can
   (-_rowsForObjectIDs:, answering a CDValueMap of object ID -> row, and
   -_writeGeneration) and handed to those that are still faults for their
   first reads. */
- (void)_prefetchRowsForObjects:(CPArray)objects fromStore:(CPPersistentStore)store
{
    if (![store respondsToSelector:@selector(_rowsForObjectIDs:)] || ![store respondsToSelector:@selector(_writeGeneration)])
        return;

    /* Every fetched object's row, as Apple's fetch reads them: a fault
       holds its row for its first read, and the coordinator's row cache
       takes each - an object already realized keeps its values, but a
       context filling a fault for it later reads the row as fetched. */
    var read = [],
        index;

    for (index = 0; index < objects.length; index++)
        if ([[objects[index] objectID] persistentStore] === store && ![[objects[index] objectID] isTemporaryID])
            read.push([objects[index] objectID]);

    if (!read.length)
        return;

    var generation = [store _writeGeneration],
        rows = [store _rowsForObjectIDs:read],
        rowCache = [_storeCoordinator _rowCache];

    for (index = 0; index < objects.length; index++)
    {
        var object = objects[index],
            row = [rows objectForKey:[object objectID]];

        if (row == nil)
            continue;

        [rowCache setRow:row forObjectID:[object objectID]];

        if ([object isFault])
            [object _holdPrefetchedRow:row generation:generation];
    }
}

- (CPArray)executeFetchRequest:(CPFetchRequest)fetchRequest error:(@ref)error
{
    /* As Apple's: a fetch (or count) that sees pending changes processes
       them first when one of them is a deletion, so it sees the
       deletion's rules applied - a deleted object out of its owner's
       to-many, cascades deleted.  Inserts and updates alone stay pending,
       told of as the event ends.  Dictionary rows, which reflect the
       stores only, leave them pending. */
    if ([fetchRequest includesPendingChanges] && [fetchRequest resultType] !== CPDictionaryResultType &&
        _processingPendingChanges === 0 && _deletedSinceProcessing)
        [self processPendingChanges];

    return [self _coordinatorLocked_executeFetchRequest:fetchRequest error:error];
}

/* An asynchronous fetch is its own "user event" on the context's
   queue: executeRequest: returns the result handle immediately, the
   wrapped fetch runs through the ordinary fetch path (so entity-name
   resolution and parent-chain forwarding apply), and the completion
   block is called on the queue with the populated result.  Cancellation
   (result -cancel) is checked before the fetch runs; a cancelled request
   delivers an EMPTY finalResult with no operationError, as Apple's. */
- (CPAsynchronousFetchResult)_executeAsynchronousFetchRequest:(CPAsynchronousFetchRequest)request error:(@ref)error
{
    [self _raiseIfConfinement:@selector(executeRequest:error:)];

    var fetch = [[request fetchRequest] copy],   /* execution is deferred; snapshot the fetch */
        estimate = [request estimatedResultCount],
        progress = [CPProgress progressWithTotalUnitCount:(estimate > 0) ? estimate : 1],
        result = [[CPAsynchronousFetchResult alloc] _initWithManagedObjectContext:self fetchRequest:request progress:progress],
        completion = [request completionBlock];

    var run = function(prepareError)
    {
        if ([progress isCancelled])
            [result _setFinalResult:[CPArray array]];
        else if (prepareError != nil)
            [result _setOperationError:prepareError];
        else
        {
            var fetchError = nil,
                rows = [self executeFetchRequest:fetch error:@ref(fetchError)];

            if (rows != nil)
                [result _setFinalResult:rows];
            else
                [result _setOperationError:fetchError];
        }

        [progress setCompletedUnitCount:[progress totalUnitCount]];

        if (completion != nil)
            completion(result);
    };

    /* Port only: stores that take their time (CPIncrementalStore's
       -prepareRequest:withContext:completionHandler:) are asked first,
       and the fetch runs, as ever, when they have what it asks for. */
    var stores = [self _storesToPrepareForFetchRequest:fetch];

    if (!stores.length)
    {
        [self performBlock:function()
        {
            run(nil);
        }];

        return result;
    }

    var waiting = stores.length,
        failure = nil;

    for (var index = 0; index < stores.length; index++)
        [stores[index] prepareRequest:fetch withContext:self completionHandler:function(prepareError)
        {
            if (prepareError != nil && failure == nil)
                failure = prepareError;

            if (--waiting === 0)
                [self performBlockAndWait:function()
                {
                    run(failure);
                }];
        }];

    return result;
}

/* Batch requests go straight to a store through the coordinator;
   contexts are bypassed entirely, so registered objects stay stale until
   refreshed or told via mergeChangesFromRemoteContextSave:.

   In FreeCoreData the store has to be an incremental one, as its SQLite
   store is.  Here the store that stands for SQLite is an atomic one
   (CDIndexedDBPersistentStore), so any store that takes requests
   (-executeRequest:withContext:error:) is handed them. */
- (CPPersistentStoreResult)_executeBatchRequest:(CPPersistentStoreRequest)request error:(@ref)error
{
    var coordinator = [self persistentStoreCoordinator];

    /* A delete request built around an entity-name-only fetch request
       resolves the name here, like executeFetchRequest: does. */
    if ([request isKindOfClass:[CPBatchDeleteRequest class]])
    {
        var fetch = [request fetchRequest];

        if (fetch != nil && [fetch _entityIfResolved] == nil && [fetch entityName] != nil)
        {
            var named = [[[coordinator managedObjectModel] entitiesByName] objectForKey:[fetch entityName]];

            if (named == nil)
                [CPException raise:CPInvalidArgumentException
                            format:@"executeRequest:error: could not locate an entity named '%@' in this model.", [fetch entityName]];

            [fetch setEntity:named];
        }
    }

    var stores = [request affectedStores];

    if (![stores count])
        stores = [coordinator persistentStores];

    var store = ([stores count] > 0) ? [stores objectAtIndex:0] : nil;

    if (![store isKindOfClass:[CPIncrementalStore class]] && ![store respondsToSelector:@selector(executeRequest:withContext:error:)])
    {
        if (error)
            @deref(error) = [CPError errorWithDomain:CPCocoaErrorDomain
                                                code:CPPersistentStoreUnsupportedRequestTypeError
                                            userInfo:[CPDictionary dictionaryWithObject:[CPString stringWithFormat:@"%@ does not support batch requests.", (store != nil) ? CPStringFromClass([store class]) : nil] forKey:CPLocalizedDescriptionKey]];

        return nil;
    }

    return [store executeRequest:request withContext:self error:error];
}

- (id)executeRequest:(CPPersistentStoreRequest)request error:(@ref)error
{
    if ([request isKindOfClass:[CPAsynchronousFetchRequest class]])
        return [self _executeAsynchronousFetchRequest:request error:error];

    /* Port only: a fetch request is a request. */
    if ([request requestType] === CPFetchRequestType && [request isKindOfClass:[CPFetchRequest class]])
        return [self executeFetchRequest:request error:error];

    var type = [request requestType];

    if (type === CPBatchInsertRequestType || type === CPBatchUpdateRequestType || type === CPBatchDeleteRequestType)
        return [self _executeBatchRequest:request error:error];

    /* History requests take the same store-direct path as batch requests
       (the batch-delete entity resolution inside it is class-guarded and
       does not apply). */
    if (type === CPPersistentHistoryRequestType)
        return [self _executeBatchRequest:request error:error];

    [CPException raise:CPInvalidArgumentException
                format:@"executeRequest:error: does not support requests of class %@.", CPStringFromClass([request class])];

    return nil;
}

/* The saved objects of a store's that a request asks for, before any
   window: an incremental store's own answer, or the objects of an atomic
   store's cache nodes that match.  nil when the store fails. */
- (CPArray)_savedCandidatesOfStore:(CPPersistentStore)genericStore forRequest:(CPFetchRequest)fetchRequest unsorted:(BOOL)unsorted nodes:(CPArray)nodes error:(@ref)error
{
    if ([genericStore isKindOfClass:[CPIncrementalStore class]])
    {
        var inner = [fetchRequest copy];

        [inner setResultType:CPManagedObjectResultType];
        /* Limits apply to the union, not to each store; a store answers
           with saved state by definition, so the pending-changes flag is
           cleared on the request it sees. */
        [inner setFetchLimit:0];
        [inner setFetchOffset:0];
        [inner setIncludesPendingChanges:NO];

        if (unsorted)
            [inner setSortDescriptors:nil];

        return [genericStore executeRequest:inner withContext:self error:error];
    }

    var found = [];

    if (![genericStore isKindOfClass:[CPAtomicStore class]])
        return found;

    var nodePredicate = CDPredicateReplacingObjectIDs([fetchRequest predicate], CDCacheNodeForObjectID, genericStore),
        cacheNodes = [[genericStore cacheNodes] allObjects];

    for (var index = 0; index < cacheNodes.length; index++)
    {
        var node = cacheNodes[index],
            nodeEntity = [[node objectID] entity];

        if (![nodeEntity _isKindOfEntity:[fetchRequest entity]])
            continue;

        if (![fetchRequest includesSubentities] &&
            ![[nodeEntity name] isEqualToString:[[fetchRequest entity] name]])
            continue;

        /* Saved membership: the predicate is evaluated against the cache
           node (KVC over the node's property cache). */
        if (nodePredicate != nil && ![nodePredicate evaluateWithObject:node])
            continue;

        found.push([self objectWithID:[node objectID]]);

        if (nodes)
            nodes.push(node);
    }

    return found;
}

- (CPArray)_coordinatorLocked_executeFetchRequest:(CPFetchRequest)fetchRequest error:(@ref)error
{
    /* A request created with an entity name resolves it against the
       coordinator's model at execution time, matching Apple.  (The
       private accessor avoids the CPObjectInaccessibleException that
       -entity raises on an unresolved name-based request.) */
    if ([fetchRequest _entityIfResolved] == nil && [fetchRequest entityName] != nil)
    {
        var named = [[[[self persistentStoreCoordinator] managedObjectModel] entitiesByName] objectForKey:[fetchRequest entityName]];

        if (named == nil)
            [CPException raise:CPInvalidArgumentException
                        format:@"executeFetchRequest:error: could not locate an entity named '%@' in this model.", [fetchRequest entityName]];

        [fetchRequest setEntity:named];
    }

    if (_parentContext != nil)
        return [self _executeFetchRequestThroughParent:fetchRequest error:error];

    var affectedStores = [fetchRequest affectedStores];

    if (affectedStores == nil)
        affectedStores = [[self persistentStoreCoordinator] persistentStores];

    var resultType = [fetchRequest resultType],
        predicate = [fetchRequest predicate],
        offset = [fetchRequest fetchOffset] || 0,
        limit = [fetchRequest fetchLimit] || 0,
        index,
        storeIndex;

    /* Apple's fetch is two layers: the store answers with the last saved
       state, then the context overlays this context's unsaved inserts,
       updates and deletes and emits the result in the shape resultType
       asked for.  The overlay is skipped when includesPendingChanges is
       NO, when there is nothing pending - and always for dictionary
       results, which Apple documents as reflecting the persistent store
       only. */
    var mergePending = [fetchRequest includesPendingChanges] &&
                       resultType !== CPDictionaryResultType &&
                       ([_insertedObjects count] > 0 || [_updatedObjects count] > 0 || [_deletedObjects count] > 0);

    if (!mergePending)
    {
        /* Pass-through: the store's answer, already in the requested shape
           when a single incremental store can produce it.  Dictionary
           requests that need grouping, having, expression or relationship
           columns are shaped here instead - stores only shape plain
           attribute rows - unless the store says it can shape the request
           itself (asked by respondsToSelector:, so no store has to know
           about this). */
        var storeShapes = NO;

        if ([affectedStores count] === 1 && resultType === CPDictionaryResultType)
            storeShapes = [affectedStores[0] respondsToSelector:@selector(_canShapeDictionaryRequest:)] &&
                          [affectedStores[0] _canShapeDictionaryRequest:fetchRequest];

        if ([affectedStores count] === 1 &&
            [affectedStores[0] isKindOfClass:[CPIncrementalStore class]] &&
            !(resultType === CPDictionaryResultType &&
              [self _dictionaryRequestNeedsContextShaping:fetchRequest] &&
              !storeShapes))
        {
            var store = affectedStores[0],
                readsRows = [store respondsToSelector:@selector(_rowsForObjectIDs:)] &&
                            [store respondsToSelector:@selector(_writeGeneration)];

            /* With a batch size, only the IDs now: an object is registered, and
               the rows of its batch read, when it or another of its batch is
               first asked for, as on Apple. */
            if (resultType === CPManagedObjectResultType && [fetchRequest fetchBatchSize] > 0 && readsRows)
            {
                var identities = [fetchRequest copy],
                    objectIDs;

                [identities setResultType:CPManagedObjectIDResultType];
                objectIDs = [store executeRequest:identities withContext:self error:error];

                if (objectIDs == nil)
                    return nil;

                return [[CDBatchFaultingArray alloc] initWithObjectIDs:objectIDs store:store context:self request:fetchRequest];
            }

            var passed = [store executeRequest:fetchRequest withContext:self error:error];

            /* The rows of the faults found, read now in one go rather
               than one each as they are first read. */
            if (passed != nil && resultType === CPManagedObjectResultType && [fetchRequest includesPropertyValues])
                [self _prefetchRowsForObjects:passed fromStore:store];

            /* Realization options are enforced here too - a store is free to
               return faults regardless of them (realizing an already-realized
               object, or re-walking a prefetched key path, is a no-op). */
            if (passed != nil)
                [self _finalizeFetchedObjects:passed request:fetchRequest];

            return passed;
        }

        /* Atomic stores (and multi-store unions): collect the saved
           membership, then shape it here.  Membership and dictionary values
           come from the stores' saved snapshots (cache nodes / committed
           values); note that returned managed objects still show this
           context's in-memory values - membership and values are separate
           questions, as on Apple. */
        var objects = [],
            savedSnapshots = [],   /* parallel to objects */
            /* Shaping collapses rows - a group is one row, an aggregate over no
               grouping is one row - so the order cannot be taken until the rows
               exist: "headcount" is a name on a row, not a key on any object.
               The ordering therefore happens after shaping, and the stores are
               not asked for one they would have to raise on. */
            reshapes = (resultType === CPDictionaryResultType && [self _dictionaryRequestReshapesRows:fetchRequest]),
            aggregatedRelationships = (resultType === CPDictionaryResultType) ? [self _relationshipsReachedByKeyPaths:fetchRequest] : [CPSet set];

        for (storeIndex = 0; storeIndex < affectedStores.length; storeIndex++)
        {
            var nodes = [],
                found = [self _savedCandidatesOfStore:affectedStores[storeIndex] forRequest:fetchRequest unsorted:reshapes nodes:nodes error:error];

            if (found == nil)
                return nil;

            for (index = 0; index < found.length; index++)
            {
                objects.push(found[index]);

                /* Raw row snapshot - unfired to-many faults stay unfired,
                   except for the relationships an aggregate has to read. */
                if (resultType !== CPDictionaryResultType)
                    savedSnapshots.push(nil);
                else if (nodes.length > 0 && ![aggregatedRelationships count])
                    savedSnapshots.push([nodes[index] propertyCache] || [CPDictionary dictionary]);
                else
                    savedSnapshots.push([self _snapshotOf:found[index] relationships:aggregatedRelationships] || [CPDictionary dictionary]);
            }
        }

        /* Order, then window, then shape - except when shaping collapses
           rows, where the order comes after instead.  That is SQL's order
           too (GROUP BY, HAVING, ORDER BY, LIMIT). */
        if (!reshapes && [[fetchRequest sortDescriptors] count] > 0)
        {
            var sorted = [objects sortedArrayUsingDescriptors:[fetchRequest sortDescriptors]],
                reorderedSnapshots = [];

            for (index = 0; index < sorted.length; index++)
                reorderedSnapshots.push(savedSnapshots[objects.indexOf(sorted[index])]);

            objects = sorted.slice();
            savedSnapshots = reorderedSnapshots;
        }

        /* Dictionary rows window after shaping - grouping, DISTINCT and
           LIMIT compose in that order, as in SQL. */
        if (resultType === CPDictionaryResultType)
        {
            var rows = [self _dictionaryResultsForRequest:fetchRequest snapshots:savedSnapshots].slice();

            /* The rows can be ordered now that they have their names.  A
               descriptor keyed on something the rows do not carry is left
               alone rather than raising on a dictionary that has no such
               key. */
            if (reshapes && [[fetchRequest sortDescriptors] count] > 0 && rows.length > 0)
            {
                var descriptors = [fetchRequest sortDescriptors],
                    fetched = [fetchRequest propertiesToFetch] || [],
                    names = {},
                    sortable = YES;

                /* A column a row leaves out is nil there, which sorts as nil. */
                for (index = 0; index < fetched.length; index++)
                    names[(typeof fetched[index] === "string") ? fetched[index] : [fetched[index] name]] = YES;

                for (index = 0; index < descriptors.length; index++)
                    if ([rows[0] objectForKey:[descriptors[index] key]] == nil && !names.hasOwnProperty([descriptors[index] key]))
                        sortable = NO;

                if (sortable)
                    rows = [rows sortedArrayUsingDescriptors:descriptors].slice();
            }

            if (offset > 0)
                rows.splice(0, offset);

            if (limit > 0 && rows.length > limit)
                rows.splice(limit, rows.length - limit);

            return rows;
        }

        if (offset > 0)
            objects.splice(0, offset);

        if (limit > 0 && objects.length > limit)
            objects.splice(limit, objects.length - limit);

        switch (resultType)
        {
            case CPManagedObjectIDResultType:
                var ids = [];

                for (index = 0; index < objects.length; index++)
                    ids.push([objects[index] objectID]);

                return ids;

            case CPCountResultType:
                return [objects.length];

            default:
                [self _finalizeFetchedObjects:objects request:fetchRequest];
                return objects;
        }
    }

    /* Overlay path: membership is recomputed with this context's
       in-memory state.  Saved candidates come from the stores with the
       predicate applied but without limit/offset (the window only makes
       sense after the merge); deletes are dropped, updated objects are
       re-tested with their current values (in both directions), unsaved
       inserts are added when they match. */
    var merged = [],
        seen = [CPMutableSet set];

    for (storeIndex = 0; storeIndex < affectedStores.length; storeIndex++)
    {
        var found = [self _savedCandidatesOfStore:affectedStores[storeIndex] forRequest:fetchRequest unsorted:NO nodes:nil error:error];

        if (found == nil)
            return nil;

        /* The rows read, as with nothing pending: a refresh after this
           fetch takes them, as on Apple. */
        if (resultType === CPManagedObjectResultType && [fetchRequest includesPropertyValues])
            [self _prefetchRowsForObjects:found fromStore:affectedStores[storeIndex]];

        for (index = 0; index < found.length; index++)
            if (![seen containsObject:found[index]])
            {
                [seen addObject:found[index]];
                merged.push(found[index]);
            }
    }

    /* Drop pending deletes; re-test pending updates with in-memory
       values. */
    var overlaid = [],
        accepted = [CPMutableSet set];

    for (index = 0; index < merged.length; index++)
    {
        var check = merged[index];

        if ([_deletedObjects containsObject:check])
            continue;

        if (predicate != nil && [_updatedObjects containsObject:check] && ![predicate evaluateWithObject:check])
            continue;

        overlaid.push(check);
        [accepted addObject:check];
    }

    /* Pending updates that only match with their unsaved values, and
       pending inserts. */
    var additions = [CPMutableSet setWithArray:[_updatedObjects allObjects]];

    [additions unionSet:_insertedObjects];
    additions = [additions allObjects];

    for (index = 0; index < additions.length; index++)
    {
        var check = additions[index];

        if ([_deletedObjects containsObject:check])
            continue;

        /* A store candidate that the overlay already rejected, or one it
           took. */
        if ([seen containsObject:check] || [accepted containsObject:check])
            continue;

        if (![[check entity] _isKindOfEntity:[fetchRequest entity]])
            continue;

        if (![fetchRequest includesSubentities] &&
            ![[[check entity] name] isEqualToString:[[fetchRequest entity] name]])
            continue;

        if (![affectedStores containsObject:[[check objectID] persistentStore]])
            continue;

        /* Membership of pending objects is decided with their in-memory
           values; a relationship key path in the predicate can fire faults
           here, as it does on Apple ("changes are evaluated in memory"). */
        if (predicate != nil && ![predicate evaluateWithObject:check])
            continue;

        overlaid.push(check);
        [accepted addObject:check];
    }

    if ([[fetchRequest sortDescriptors] count] > 0)
        overlaid = [overlaid sortedArrayUsingDescriptors:[fetchRequest sortDescriptors]].slice();

    if (offset > 0)
        overlaid.splice(0, offset);

    if (limit > 0 && overlaid.length > limit)
        overlaid.splice(limit, overlaid.length - limit);

    switch (resultType)
    {
        case CPManagedObjectIDResultType:
            /* Sorted like the object fetch.  (Apple does not reliably sort
               the overlay-only portion of an ID fetch - the port's fully
               sorted answer is a deliberate divergence inside behavior Apple
               leaves unspecified.) */
            var ids = [];

            for (index = 0; index < overlaid.length; index++)
                ids.push([overlaid[index] objectID]);

            return ids;

        case CPCountResultType:
            return [overlaid.length];

        default:
            [self _finalizeFetchedObjects:overlaid request:fetchRequest];
            return overlaid;
    }
}

- (CPUInteger)countForFetchRequest:(CPFetchRequest)request error:(@ref)error
{
    /* Matching Apple: the number of objects the request would have
       returned from executeFetchRequest:, or CPNotFound on error. */
    var counted = [request copy];

    [counted setResultType:CPCountResultType];

    var result = [self executeFetchRequest:counted error:error];

    if (result == nil)
        return CPNotFound;

    return [result lastObject];
}

- (CPManagedObject)existingObjectWithID:(CPManagedObjectID)objectID error:(@ref)error
{
    return [self _coordinatorLocked_existingObjectWithID:objectID error:error];
}

- (CPManagedObject)_coordinatorLocked_existingObjectWithID:(CPManagedObjectID)objectID error:(@ref)error
{
    /* Matching Apple: an object the context recognizes is returned
       directly; otherwise a fully realized object is fetched from the
       persistent store - this method never returns a fault.  When the
       object exists in neither, it fails. */
    var registered = (objectID != nil) ? [self objectRegisteredForID:objectID] : nil;

    if (registered != nil && ![registered isFault])
        return registered;

    var exists = NO;

    /* A child context asks its parent - the parent's current state is
       the child's backing "store". */
    if (_parentContext != nil)
    {
        if (objectID != nil)
        {
            var parentError = nil;

            exists = ([_parentContext existingObjectWithID:objectID error:@ref(parentError)] != nil);

            if (!exists && parentError != nil && error)
            {
                @deref(error) = parentError;
                return nil;
            }
        }

        if (!exists)
        {
            if (error)
                @deref(error) = [CPError errorWithDomain:CPCocoaErrorDomain code:CPManagedObjectReferentialIntegrityError userInfo:[CPDictionary dictionaryWithObject:[CPString stringWithFormat:@"The object with ID %@ could not be found in the parent context.", objectID] forKey:CPLocalizedDescriptionKey]];

            return nil;
        }

        var object = [self objectWithID:objectID];

        [object _committedValues];   /* realized through the parent */

        return object;
    }

    if (objectID != nil && ![objectID isTemporaryID])
    {
        var store = [objectID persistentStore];

        if ([store isKindOfClass:[CPIncrementalStore class]])
        {
            var nodeError = nil;

            exists = ([store newValuesForObjectWithID:objectID withContext:self error:@ref(nodeError)] != nil);
        }
        else if ([store isKindOfClass:[CPAtomicStore class]])
            exists = ([store cacheNodeForObjectID:objectID] != nil);
    }

    if (!exists)
    {
        if (error)
            @deref(error) = [CPError errorWithDomain:CPCocoaErrorDomain code:CPManagedObjectReferentialIntegrityError userInfo:[CPDictionary dictionaryWithObject:[CPString stringWithFormat:@"The object with ID %@ could not be found in the persistent store.", objectID] forKey:CPLocalizedDescriptionKey]];

        return nil;
    }

    var object = [self objectWithID:objectID];

    /* Realize the object's values so a fault is never returned. */
    [object _committedValues];

    return object;
}

@end

@implementation CPManagedObjectContext (CDChanges)

- (void)insertObject:(CPManagedObject)object
{
    /* chain-aware: a child stamps the ROOT's store on the (shared) ID,
       so the object is fetchable at every level and saveable at the
       root without reassignment */
    var store = [[self persistentStoreCoordinator] _persistentStoreForObject:object];

    [[object objectID] setStoreIdentifier:[store identifier]];
    [[object objectID] setPersistentStore:store];

    [object _setManagedObjectContext:self];

    [_insertedObjects addObject:object];
    [_updatedObjects addObject:object];
    [self _registerObject:object];

    [self _noteObjectInsertedForUndo:object];

    [_pendingInsertedObjects addObject:object];
    [_pendingDeletedObjects removeObject:object];
    [self _requestProcessPendingChanges];
}

- (void)deleteObject:(CPManagedObject)object
{
    /* Apple re-invokes the callback each time deleteObject: is called,
       even when the object is already marked for deletion. */
    [object prepareForDeletion];

    if (![_deletedObjects containsObject:object])
        [self _noteObjectDeletedForUndo:object];

    [_deletedObjects addObject:object];
    [_deletionsToPropagate addObject:object];
    _deletedSinceProcessing = YES;

    /* An object that was inserted and deleted in the same event is not
       reported at all, matching Apple's behavior. */
    if ([_pendingInsertedObjects containsObject:object])
        [_pendingInsertedObjects removeObject:object];
    else
        [_pendingDeletedObjects addObject:object];

    [_pendingUpdatedObjects removeObject:object];
    [_pendingRefreshedObjects removeObject:object];
    [self _requestProcessPendingChanges];
}

- (void)assignObject:(id)object toPersistentStore:(CPPersistentStore)store
{
    [self _unmapID:[object objectID]];

    [[object objectID] setStoreIdentifier:[store identifier]];
    [[object objectID] setPersistentStore:store];

    [self _mapObject:object forID:[object objectID]];
}

- (void)detectConflictsForObject:(CPManagedObject)object
{
    CPUnimplementedMethod(self, _cmd);
}

- (void)refreshObject:(CPManagedObject)object mergeChanges:(BOOL)flag
{
    if (flag)
    {
        /* Reload persisted values from the store while keeping in-memory
           changes. */
        [object _invalidateCommittedValues];
    }
    else
    {
        /* Turn the object back into a fault, discarding in-memory changes. */
        [object willTurnIntoFault];
        [object _discardChangedValues];
        [object _invalidateCommittedValues];
        [object _setFault:YES];
        [_updatedObjects removeObject:object];
        [object didTurnIntoFault];
    }

    if (![_pendingDeletedObjects containsObject:object] && ![_pendingInsertedObjects containsObject:object])
    {
        [_pendingRefreshedObjects addObject:object];

        /* Changes kept are still changes: Apple reports such an object both
           updated and refreshed. */
        if (!flag)
            [_pendingUpdatedObjects removeObject:object];

        [self _requestProcessPendingChanges];
    }
}

/* Port only: FreeCoreData has none.  Apple's: every registered object is
   refreshed from its store, the changes it has kept - what a context
   does to see what was changed behind its back, by a batch request for
   one. */
- (void)refreshAllObjects
{
    var objects = [[self registeredObjects] allObjects];

    for (var index = 0; index < objects.length; index++)
        [self refreshObject:objects[index] mergeChanges:YES];
}

/* Pending changes are processed as the current event ends - when the run
   loop next performs its selectors, which Cappuccino's does after every
   event and connection callback - or at the next explicit
   -processPendingChanges, save, undo or redo.  A private-queue context's
   are processed when its -performBlock: ends, as on Apple. */
- (void)_requestProcessPendingChanges
{
    if (_concurrencyType === CPPrivateQueueConcurrencyType)
        return;

    if (!_requestedProcessPendingChanges)
    {
        [[CPRunLoop mainRunLoop] performSelector:@selector(_processPendingChangesForRequest)
                                          target:self
                                        argument:nil
                                           order:0
                                           modes:[CPDefaultRunLoopMode]];
        _requestedProcessPendingChanges = YES;
    }
}

- (void)_releaseObjectsInsertedAndDeleted
{
    var deleted = [_deletedObjects allObjects];

    for (var index = 0; index < deleted.length; index++)
    {
        var object = deleted[index];

        if (![_insertedObjects containsObject:object])
            continue;

        [_registeredObjects removeObject:object];
        [self _unmapID:[object objectID]];

        [_insertedObjects removeObject:object];
        [_updatedObjects removeObject:object];
        [_deletedObjects removeObject:object];

        [object _setManagedObjectContext:nil];
    }
}

/* Apple's delete propagation, at the end of the event that deleted: a
   cascade relationship's objects deleted too, and a nullify
   relationship's emptied, which takes the deleted object out of the
   inverse (a to-many no longer holds it, a to-one no longer names it).
   Deny and no-action relationships are left as they are, for the save to
   refuse or keep.  The changes are the event's, and undone with it. */
- (void)_propagateDeletes
{
    [_deletionsToPropagate intersectSet:_deletedObjects];   /* undone since */

    if (![_deletionsToPropagate count])
        return;

    var deletions = [_deletionsToPropagate allObjects];

    [_deletionsToPropagate removeAllObjects];
    [self _propagateCascadeDeletesOf:deletions];

    /* The cascade's deletions are this event's too. */
    [_deletionsToPropagate intersectSet:_deletedObjects];
    deletions = deletions.concat([_deletionsToPropagate allObjects]);
    [_deletionsToPropagate removeAllObjects];

    [self _nullifyRelationshipsOf:deletions onlyByRule:YES];

    /* A deleted object is not an updated one, as on Apple: only the
       objects it was taken out of are. */
    var deleted = [_deletedObjects allObjects];

    for (var index = 0; index < deleted.length; index++)
    {
        [_updatedObjects removeObject:deleted[index]];
        [_pendingUpdatedObjects removeObject:deleted[index]];
    }
}

- (void)_processPendingChanges
{
    var userInfo = nil;

    /* Before anything is reported or registered for undo: the
       propagation's own changes are this event's.  While the request
       flag is still up, so that they do not ask for another event.  The
       depth comes down however this ends, so that a raise from inside
       does not leave every later fetch skipping pending changes. */
    _processingPendingChanges++;

    try
    {
        if (_propagatesDeletesAtEndOfEvent)
            [self _propagateDeletes];

        userInfo = [self _takePendingChanges];
    }
    finally
    {
        _processingPendingChanges--;
    }

    if (userInfo != nil)
        [[CPNotificationCenter defaultCenter] postNotificationName:CPManagedObjectContextObjectsDidChangeNotification object:self userInfo:userInfo];
}

/* The event's changes, registered for undo and taken out of the pending
   sets as the notification's userInfo - nil when there is nothing to
   tell. */
- (CPDictionary)_takePendingChanges
{
    _requestedProcessPendingChanges = NO;
    _deletedSinceProcessing = NO;

    /* Undo registration happens at event granularity, before the early
       return: an insert-then-delete of the same object nets out of the
       pending sets but must still be captured (its undo resurrects and
       re-removes, arriving back at nothing). */
    [self _registerUndoEventIfNeeded];

    /* An object inserted and deleted with no save in between never
       reached a store, so nothing is left for the context to hold: Apple
       takes it out altogether - no context, in none of the context's
       sets, and refused as the destination of a relationship thereafter.
       Before the early return, because the pair cancels out of the
       pending sets and may leave nothing to notify about. */
    [self _releaseObjectsInsertedAndDeleted];

    if (![_pendingInsertedObjects count] && ![_pendingUpdatedObjects count] &&
        ![_pendingDeletedObjects count] && ![_pendingRefreshedObjects count])
        return nil;

    var userInfo = [CPMutableDictionary dictionary];

    if ([_pendingInsertedObjects count] > 0)
        [userInfo setObject:[CPSet setWithArray:[_pendingInsertedObjects allObjects]] forKey:CPInsertedObjectsKey];
    if ([_pendingUpdatedObjects count] > 0)
        [userInfo setObject:[CPSet setWithArray:[_pendingUpdatedObjects allObjects]] forKey:CPUpdatedObjectsKey];
    if ([_pendingDeletedObjects count] > 0)
        [userInfo setObject:[CPSet setWithArray:[_pendingDeletedObjects allObjects]] forKey:CPDeletedObjectsKey];
    if ([_pendingRefreshedObjects count] > 0)
        [userInfo setObject:[CPSet setWithArray:[_pendingRefreshedObjects allObjects]] forKey:CPRefreshedObjectsKey];

    [_pendingInsertedObjects removeAllObjects];
    [_pendingUpdatedObjects removeAllObjects];
    [_pendingDeletedObjects removeAllObjects];
    [_pendingRefreshedObjects removeAllObjects];

    return userInfo;
}

- (void)processPendingChanges
{
    if (_requestedProcessPendingChanges)
        [[CPRunLoop mainRunLoop] cancelPerformSelector:@selector(_processPendingChangesForRequest) target:self argument:nil];

    [self _processPendingChanges];
}

- (void)_processPendingChangesForRequest
{
    [self _processPendingChanges];
}

/* --- undo support -------------------------------------------------- */

- (void)_clearUndoEventCapture
{
    [_undoEventOldValues removeAllObjects];
    _undoEventInserted = [];
    _undoEventDeleted = [];
}

- (void)_disableUndoRegistration
{
    _undoRegistrationDisabled++;
}

- (void)_enableUndoRegistration
{
    _undoRegistrationDisabled--;
}

/* Called by CPManagedObject BEFORE a modeled property changes.  The
   first change to each (object, key) in an event wins: the recorded
   value is the property's value at the event boundary, which is what
   undoing the event must restore. */
- (void)_object:(CPManagedObject)object willChangeValueForKey:(CPString)key
{
    if (_undoManager == nil || _undoRegistrationDisabled > 0)
        return;

    if ([_objectIdToObject objectForKey:[object objectID]] !== object)
        return;

    if ([[[object entity] propertiesByName] objectForKey:key] == nil)
        return;

    var byKey = [_undoEventOldValues objectForKey:object];

    if (byKey == nil)
    {
        byKey = [CPMutableDictionary dictionary];
        [_undoEventOldValues setObject:byKey forKey:object];
    }

    if ([byKey objectForKey:key] == nil)
        [byKey setObject:CDUndoCapturedValue([object primitiveValueForKey:key]) forKey:key];
}

- (void)_noteObjectInsertedForUndo:(CPManagedObject)object
{
    if (_undoManager == nil || _undoRegistrationDisabled > 0)
        return;

    if (_undoEventInserted.indexOf(object) === -1)
        _undoEventInserted.push(object);
}

- (void)_noteObjectDeletedForUndo:(CPManagedObject)object
{
    if (_undoManager == nil || _undoRegistrationDisabled > 0)
        return;

    /* Snapshot every primitive so the object can be resurrected even
       after the deletion has been saved (when its row is gone). */
    var snapshot = [CPMutableDictionary dictionary],
        keys = [[[object entity] propertiesByName] allKeys];

    for (var index = 0; index < keys.length; index++)
        [snapshot setObject:CDUndoCapturedValue([object primitiveValueForKey:keys[index]]) forKey:keys[index]];

    _undoEventDeleted.push({ object:object, snapshot:snapshot, wasInserted:[_insertedObjects containsObject:object] });
}

/* One undo operation per change event, registered by
   -_processPendingChanges.  Undoing resurrects the event's deletions,
   restores the event's pre-change values, and removes the event's
   insertions.  Every step goes back through the normal change paths, so
   the redo operation is captured the same way and CPUndoManager files
   it on the redo stack. */
- (void)_registerUndoEventIfNeeded
{
    if (_undoManager == nil)
        return;

    if (![_undoEventOldValues count] && !_undoEventInserted.length && !_undoEventDeleted.length)
        return;

    var updated = [],
        objects = [_undoEventOldValues allKeys];

    for (var index = 0; index < objects.length; index++)
        updated.push({ object:objects[index], values:[_undoEventOldValues objectForKey:objects[index]] });

    /* The event is a plain record: the undo manager only hands it back. */
    var event = { undoUpdated:updated, undoInserted:_undoEventInserted.slice(), undoDeleted:_undoEventDeleted.slice() };

    [_undoManager registerUndoWithTarget:self selector:@selector(_undoApplyEvent:) object:event];
    [self _clearUndoEventCapture];
}

- (void)_undoApplyEvent:(JSObject)event
{
    var index;

    /* Resurrect deletions first so value restores may reference the
       objects again. */
    for (index = 0; index < event.undoDeleted.length; index++)
    {
        var record = event.undoDeleted[index],
            object = record.object;

        if ([_objectIdToObject objectForKey:[object objectID]] !== object)
        {
            /* The deletion was saved, and the save let the object go: it is
               brought back as a fresh insertion carrying its old values, under
               the ID it had. */
            if ([object managedObjectContext] == nil)
            {
                var store = [_storeCoordinator _persistentStoreForObject:object];

                [object _setManagedObjectContext:self];
                [[object objectID] setStoreIdentifier:[store identifier]];
                [[object objectID] setPersistentStore:store];
                [self _registerObject:object];
                [_insertedObjects addObject:object];
                [_updatedObjects addObject:object];
                [self _noteObjectInsertedForUndo:object];
                [_pendingInsertedObjects addObject:object];
                [self _requestProcessPendingChanges];
            }
            else
                [self insertObject:object];

            var keys = [record.snapshot allKeys];

            for (var each = 0; each < keys.length; each++)
            {
                [object willChangeValueForKey:keys[each]];
                [object setPrimitiveValue:CDUndoRestoredValue([record.snapshot objectForKey:keys[each]]) forKey:keys[each]];
                [object didChangeValueForKey:keys[each]];
            }
        }
        else
        {
            /* Unsaved deletion: the object still holds its values - just
               unmark it.  Recorded as an insertion for the redo operation, so
               redo deletes it again. */
            [_deletedObjects removeObject:object];
            [_pendingDeletedObjects removeObject:object];

            if (record.wasInserted)
            {
                [_insertedObjects addObject:object];
                [_pendingInsertedObjects addObject:object];
            }
            else
                [_pendingUpdatedObjects addObject:object];

            [self _noteObjectInsertedForUndo:object];
            [self _requestProcessPendingChanges];
        }
    }

    for (index = 0; index < event.undoUpdated.length; index++)
    {
        var object = event.undoUpdated[index].object,
            values = event.undoUpdated[index].values,
            keys = [values allKeys];

        for (var each = 0; each < keys.length; each++)
        {
            [object willChangeValueForKey:keys[each]];
            [object setPrimitiveValue:CDUndoRestoredValue([values objectForKey:keys[each]]) forKey:keys[each]];
            [object didChangeValueForKey:keys[each]];
        }
    }

    for (index = event.undoInserted.length - 1; index >= 0; index--)
    {
        /* An "inserted" record covers two cases.  A never-saved object (it
           is still insert-pending) is forgotten outright: after undoing its
           insertion the context reports no inserted OR deleted objects, as
           if it had never existed.  An object whose insertion record stems
           from resurrecting an unsaved deletion (redo of a delete) has a
           persisted row, so it must become deletion-pending instead.
           deleteObject: first, so the inverse operation resurrects it
           either way. */
        var object = event.undoInserted[index],
            neverSaved = [_insertedObjects containsObject:object];

        [self deleteObject:object];

        if (neverSaved)
        {
            [_registeredObjects removeObject:object];
            [_insertedObjects removeObject:object];
            [_updatedObjects removeObject:object];
            [_deletedObjects removeObject:object];
            [_pendingInsertedObjects removeObject:object];
            [_pendingUpdatedObjects removeObject:object];
            [_pendingDeletedObjects removeObject:object];
            [self _unmapID:[object objectID]];
        }
    }

    /* Flush now, while the undo manager is still undoing/redoing, so the
       inverse operation registered above lands on the correct stack. */
    [self processPendingChanges];
}

- (void)_object:(CPManagedObject)object didChangeValueForKey:(CPString)key
{
    /* Its properties' changes only, as the observation it replaces. */
    if ([[[object entity] propertiesByName] objectForKey:key] == nil)
        return;

    if ([_objectIdToObject objectForKey:[object objectID]] === object)
    {
        [_saveInFlight noteChangeOfObject:object forKey:key];   /* port only */
        [_updatedObjects addObject:object];

        if (![_pendingInsertedObjects containsObject:object] && ![_pendingDeletedObjects containsObject:object])
            [_pendingUpdatedObjects addObject:object];

        [self _requestProcessPendingChanges];
    }
}

- (BOOL)obtainPermanentIDsForObjects:(CPArray)objects error:(@ref)error
{
    return [self _coordinatorLocked_obtainPermanentIDsForObjects:objects error:error];
}

- (BOOL)_coordinatorLocked_obtainPermanentIDsForObjects:(CPArray)objects error:(@ref)error
{
    /* As on Apple, an object takes the permanent ID its store gives it,
       and the temporary one it had stays temporary.  Relationship values
       of the context's objects that named it by its temporary ID name it by
       the permanent one after.

       Each store is asked once, for all of its objects, and no object
       takes its ID until every store has given them: an error leaves
       every object with the ID it had. */
    var objectsByStore = [CDValueMap map],
        stores = [],
        given = [],   /* object, permanent ID, object, ... */
        seen = [CPMutableSet set],
        index;

    for (index = 0; index < objects.length; index++)
    {
        var check = objects[index],
            checkID = [check objectID];

        if (![checkID isTemporaryID])
            continue;

        var store = [checkID persistentStore];

        if (store == nil)
        {
            CPLog.warn(@"internal inconsistency , object had no store %@", check);
            continue;
        }

        var storeObjects = [objectsByStore objectForKey:store];

        if (storeObjects == nil)
        {
            storeObjects = [];
            [objectsByStore setObject:storeObjects forKey:store];
            stores.push(store);
        }

        if (![seen containsObject:check])
        {
            [seen addObject:check];
            storeObjects.push(check);
        }
    }

    for (index = 0; index < stores.length; index++)
    {
        var genericStore = stores[index],
            storeObjects = [objectsByStore objectForKey:genericStore],
            each;

        if ([genericStore isKindOfClass:[CPIncrementalStore class]])
        {
            var idError = nil,
                permanentIDs = [genericStore obtainPermanentIDsForObjects:storeObjects error:@ref(idError)];

            if ([permanentIDs count] !== storeObjects.length)
            {
                if (error)
                    @deref(error) = idError;

                return NO;
            }

            for (each = 0; each < storeObjects.length; each++)
                given.push(storeObjects[each], permanentIDs[each]);
        }
        else
        {
            for (each = 0; each < storeObjects.length; each++)
            {
                var referenceObject = [genericStore newReferenceObjectForManagedObject:storeObjects[each]];

                given.push(storeObjects[each], [genericStore objectIDForEntity:[storeObjects[each] entity] referenceObject:referenceObject]);
            }
        }
    }

    var replacements = [CDValueMap map];

    for (index = 0; index < given.length; index += 2)
    {
        var check = given[index],
            checkID = [check objectID],
            permanentID = given[index + 1];

        [self _unmapID:checkID];
        [replacements setObject:permanentID forKey:checkID];
        [check _setObjectID:permanentID];
        [self _mapObject:check forID:permanentID];
    }

    if ([replacements count] > 0)
    {
        var registered = [_objectIdToObject allValues];

        for (index = 0; index < registered.length; index++)
            [registered[index] _replaceObjectIDs:replacements];
    }

    return YES;
}

/* The deleted objects whose deletion is this context's to write: all but
   those a merge marked deleted. */
- (CPArray)_ownDeletedObjects
{
    if (![_mergedDeletions count])
        return [_deletedObjects allObjects];

    var own = [CPMutableSet setWithArray:[_deletedObjects allObjects]];

    [own minusSet:_mergedDeletions];

    return [own allObjects];
}

/* Applies CPCascadeDeleteRule by deleting destination objects of cascade
   relationships of already-deleted objects, transitively. */
- (void)_propagateCascadeDeletes
{
    [self _propagateCascadeDeletesOf:[self _ownDeletedObjects]];
}

- (void)_propagateCascadeDeletesOf:(CPArray)deletedObjects
{
    var worklist = deletedObjects.slice();

    for (var index = 0; index < worklist.length; index++)
    {
        var deleted = worklist[index],
            relationships = [[deleted entity] relationshipsByName],
            keys = [relationships allKeys];

        for (var each = 0; each < keys.length; each++)
        {
            var relationship = [relationships objectForKey:keys[each]];

            if ([relationship deleteRule] !== CPCascadeDeleteRule)
                continue;

            var value = [deleted primitiveValueForKey:keys[each]];

            if (value == nil || value === [CPNull null])
                continue;

            var relatedIDs = [relationship isToMany] ? CDMembers(value).slice() : [value];

            for (var member = 0; member < relatedIDs.length; member++)
            {
                var related = [self objectWithID:relatedIDs[member]];

                if (![_deletedObjects containsObject:related])
                {
                    [self deleteObject:related];
                    worklist.push(related);
                }
            }
        }
    }
}

/* Validates the pending change sets, filling errorp and returning NO on
   the first per-Apple-shaped failure (single error or 1560 multiple). */
- (BOOL)_validateChangesForSave:(@ref)errorp
{
    var errors = [],
        objects = [self _ownDeletedObjects],
        index;

    var collect = function(validationError)
    {
        if (validationError == nil)
            return;

        if ([validationError code] === CPValidationMultipleErrorsError)
            errors.push.apply(errors, [[validationError userInfo] objectForKey:CPDetailedErrorsKey]);
        else
            errors.push(validationError);
    };

    for (index = 0; index < objects.length; index++)
    {
        var validationError = nil;

        if (![objects[index] validateForDelete:@ref(validationError)] && validationError != nil)
            errors.push(validationError);
    }

    objects = [_insertedObjects allObjects];

    for (index = 0; index < objects.length; index++)
    {
        if ([_deletedObjects containsObject:objects[index]])
            continue;

        var validationError = nil;

        if (![objects[index] validateForInsert:@ref(validationError)])
            collect(validationError);
    }

    objects = [_updatedObjects allObjects];

    for (index = 0; index < objects.length; index++)
    {
        if ([_deletedObjects containsObject:objects[index]] || [_insertedObjects containsObject:objects[index]])
            continue;

        var validationError = nil;

        if (![objects[index] validateForUpdate:@ref(validationError)])
            collect(validationError);
    }

    if (!errors.length)
        return YES;

    if (errorp)
    {
        if (errors.length === 1)
            @deref(errorp) = errors[0];
        else
        {
            var userInfo = [CPMutableDictionary dictionary];

            [userInfo setObject:errors forKey:CPDetailedErrorsKey];
            [userInfo setObject:@"Multiple validation errors occurred." forKey:CPLocalizedDescriptionKey];
            @deref(errorp) = [CPError errorWithDomain:CPCocoaErrorDomain code:CPValidationMultipleErrorsError userInfo:userInfo];
        }
    }

    return NO;
}

/* Optimistic locking for incremental stores, as Apple's context does it:
   an object about to be written over or deleted is checked against the
   row's version now.  A row moved on since the object read it - another
   context, another coordinator, another process - is a conflict for the
   merge policy, never a silent overwrite.  The store's own version check
   covers writers outside this coordinator. */
- (void)_detectIncrementalStoreConflictsInto:(CPMutableArray)conflicts
{
    var checked = [CPMutableSet setWithArray:[_updatedObjects allObjects]],
        byStore = [CDValueMap map],
        stores = [],
        index;

    [checked addObjectsFromArray:[self _ownDeletedObjects]];
    checked = [checked allObjects];

    for (index = 0; index < checked.length; index++)
    {
        var object = checked[index];

        if (![object _storeVersion] || [_insertedObjects containsObject:object] || [[object objectID] isTemporaryID])
            continue;

        var store = [[object objectID] persistentStore];

        if (![store isKindOfClass:[CPIncrementalStore class]])
            continue;

        var objects = [byStore objectForKey:store];

        if (objects == nil)
        {
            objects = [];
            [byStore setObject:objects forKey:store];
            stores.push(store);
        }

        objects.push(object);
    }

    /* Each store's rows as they stand: read in one go from a store that
       can, rather than one each - a row missing from them is one deleted,
       as one not found by -newValuesForObjectWithID:withContext:error:
       is. */
    for (index = 0; index < stores.length; index++)
    {
        var store = stores[index],
            objects = [byStore objectForKey:store],
            rows = nil,
            each;

        if ([store respondsToSelector:@selector(_rowsForObjectIDs:)])
        {
            var objectIDs = [];

            for (each = 0; each < objects.length; each++)
                objectIDs.push([objects[each] objectID]);

            rows = [store _rowsForObjectIDs:objectIDs];
        }

        for (each = 0; each < objects.length; each++)
        {
            var object = objects[each],
                version = [object _storeVersion],
                nodeError = nil,
                node = (rows != nil) ? [rows objectForKey:[object objectID]] : [store newValuesForObjectWithID:[object objectID] withContext:self error:@ref(nodeError)],
                current = (node != nil) ? [node version] : 0;

            if (node != nil && current === version)
                continue;

            /* Changed under us, or deleted (a new version of 0). */
            var row = (node != nil) ? CDSnapshotOfNode(node, [object entity]) : nil,
                conflict = [[CPMergeConflict alloc] initWithSource:object newVersion:current oldVersion:version cachedSnapshot:row persistedSnapshot:row],
                read = [object _cachedCommittedValues];

            [conflict _setObjectSnapshot:(read != nil) ? read : [CPDictionary dictionary]];
            conflicts.push(conflict);
        }
    }
}

/* Optimistic locking: detects rows whose persisted attribute values in an
   atomic store no longer match the snapshot this context last read. */
- (CPArray)_detectSaveConflicts
{
    var conflicts = [],
        updatedObjects = [_updatedObjects allObjects];

    [self _detectIncrementalStoreConflictsInto:conflicts];

    for (var index = 0; index < updatedObjects.length; index++)
    {
        var updated = updatedObjects[index];

        if ([_insertedObjects containsObject:updated] || [_deletedObjects containsObject:updated])
            continue;

        var cached = [updated _cachedCommittedValues];

        if (cached == nil)
            continue;

        if (![[[updated objectID] persistentStore] isKindOfClass:[CPAtomicStore class]])
            continue;

        var node = [self _cacheNodeForObjectID:[updated objectID]];

        if (node == nil)
            continue;

        var keys = [[[updated entity] attributesByName] allKeys],
            rowCacheSnapshot = [CPMutableDictionary dictionary],
            objectSnapshot = [CPMutableDictionary dictionary],
            hasConflict = NO;

        for (var each = 0; each < keys.length; each++)
        {
            var key = keys[each],
                rowCacheValue = [node valueForKey:key],
                committedValue = [cached objectForKey:key];

            if (rowCacheValue != nil)
                [rowCacheSnapshot setObject:rowCacheValue forKey:key];
            if (committedValue != nil)
                [objectSnapshot setObject:committedValue forKey:key];

            if (rowCacheValue == committedValue)
                continue;
            if (rowCacheValue != nil && committedValue != nil && [rowCacheValue isEqual:committedValue])
                continue;

            hasConflict = YES;
        }

        if (hasConflict)
        {
            /* Apple reports a context-versus-row-cache conflict: cachedSnapshot
               holds the coordinator's (newer) row cache values, objectSnapshot
               holds the (older) committed values the context last read, and
               persistedSnapshot is nil. The atomic stores do not track
               per-row optimistic-lock version stamps, so the version numbers
               reflect a single external update (old 1, new 2). */
            var conflict = [[CPMergeConflict alloc] initWithSource:updated newVersion:2 oldVersion:1 cachedSnapshot:rowCacheSnapshot persistedSnapshot:nil];

            [conflict _setObjectSnapshot:objectSnapshot];
            conflicts.push(conflict);
        }
    }

    return conflicts;
}

/* Resolves save conflicts according to the receiver's merge policy.
   Returns NO (with errorp filled) for the error policy. */
- (BOOL)_resolveSaveConflicts:(CPArray)conflicts error:(@ref)errorp
{
    if (![conflicts count])
        return YES;

    var mergeType = CPErrorMergePolicyType,
        index;

    if ([_mergePolicy isKindOfClass:[CPMergePolicy class]])
        mergeType = [_mergePolicy mergeType];

    switch (mergeType)
    {
        case CPErrorMergePolicyType:
            if (errorp)
            {
                var userInfo = [CPMutableDictionary dictionary];

                [userInfo setObject:@"Could not merge changes." forKey:CPLocalizedDescriptionKey];
                [userInfo setObject:conflicts forKey:CPPersistentStoreSaveConflictsErrorKey];
                @deref(errorp) = [CPError errorWithDomain:CPCocoaErrorDomain code:CPManagedObjectMergeError userInfo:userInfo];
            }

            return NO;

        case CPMergeByPropertyStoreTrumpMergePolicyType:
            for (index = 0; index < conflicts.length; index++)
            {
                var object = [conflicts[index] sourceObject],
                    committed = [conflicts[index] objectSnapshot],
                    rowCache = [conflicts[index] cachedSnapshot],
                    keys = [CPMutableSet setWithArray:[committed allKeys] || []];

                [keys addObjectsFromArray:[rowCache allKeys] || []];
                keys = [keys allObjects];

                for (var each = 0; each < keys.length; each++)
                {
                    var committedValue = [committed objectForKey:keys[each]],
                        rowCacheValue = [rowCache objectForKey:keys[each]];

                    if (committedValue == rowCacheValue)
                        continue;
                    if (committedValue != nil && rowCacheValue != nil && [committedValue isEqual:rowCacheValue])
                        continue;

                    /* The store changed this property; its value trumps any
                       in-memory change. */
                    [object _discardChangedValueForKey:keys[each]];
                }

                [object _invalidateCommittedValues];
            }

            return YES;

        case CPMergeByPropertyObjectTrumpMergePolicyType:
            for (index = 0; index < conflicts.length; index++)
                [[conflicts[index] sourceObject] _invalidateCommittedValues];

            return YES;

        case CPOverwriteMergePolicyType:
            /* The in-memory object is written over the persisted version,
               whichever version that now is. */
            for (index = 0; index < conflicts.length; index++)
                [[conflicts[index] sourceObject] _setStoreVersion:0];

            return YES;

        case CPRollbackMergePolicyType:
            for (index = 0; index < conflicts.length; index++)
            {
                var object = [conflicts[index] sourceObject];

                [object _discardChangedValues];
                [object _invalidateCommittedValues];
                [_updatedObjects removeObject:object];
            }

            return YES;
    }

    return YES;
}

/* Applies CPNullifyDeleteRule semantics: disconnects deleted objects from
   the graph right before they are removed from their stores. */
- (void)_nullifyRelationshipsOfDeletedObjects
{
    [self _nullifyRelationshipsOf:[self _ownDeletedObjects] onlyByRule:NO];
}

/* Empties the relationships of deleted objects - every one, at the save,
   or, at the end of an event, those whose rule is nullify, and only those
   that hold anything - which takes each object out of its inverses.  Read
   as cascade reads them, primitively: a deleted object's own accessors
   are not called. */
- (void)_nullifyRelationshipsOf:(CPArray)deletedObjects onlyByRule:(BOOL)onlyByRule
{
    for (var index = 0; index < deletedObjects.length; index++)
    {
        var deleted = deletedObjects[index],
            relationships = [[deleted entity] relationshipsByName],
            keys = [relationships allKeys];

        for (var each = 0; each < keys.length; each++)
        {
            var relationship = [relationships objectForKey:keys[each]];

            if (onlyByRule)
            {
                if ([relationship deleteRule] !== CPNullifyDeleteRule)
                    continue;

                var value = [deleted primitiveValueForKey:keys[each]];

                if (value == nil || value === [CPNull null] || ([relationship isToMany] && ![value count]))
                    continue;
            }

            [deleted _setModeledValue:nil forKey:keys[each]];
        }
    }
}

- (BOOL)save:(@ref)errorp
{
    /* A store that finds the rows changed under the save (an incremental
       store whose service refuses a stale version) fails it with the
       conflicts, CPPersistentStoreSaveConflictsError; as on Apple, the
       merge policy settles them and the save is tried again. */
    if (_saveInFlight != nil)
    {
        /* Port only. */
        if (errorp)
            @deref(errorp) = [CPError errorWithDomain:CPCocoaErrorDomain code:CPPersistentStoreSaveError userInfo:[CPDictionary dictionaryWithObject:@"A save of this context is waiting for its store; save again from its completion handler, or with -saveWithCompletionHandler:, which waits its turn." forKey:CPLocalizedDescriptionKey]];

        return NO;
    }

    for (var attempts = 0; ; attempts++)
    {
        var error = nil,
            result = [self _coordinatorLocked_save:@ref(error)];

        if (result || attempts >= 2 || ![self _resolveStoreConflictsOf:error])
        {
            if (!result && errorp)
                @deref(errorp) = error;

            return result;
        }
    }
}

/* The conflicts a store reported, settled by the merge policy; NO for the
   error policy, for another error, or for conflicts it cannot settle. */
- (BOOL)_resolveStoreConflictsOf:(CPError)error
{
    if (![[error domain] isEqualToString:CPCocoaErrorDomain] ||
        ([error code] !== CPPersistentStoreSaveConflictsError && [error code] !== CPManagedObjectMergeError))
        return NO;

    var conflicts = [[error userInfo] objectForKey:CPPersistentStoreSaveConflictsErrorKey];

    if (![conflicts count] || _mergePolicy == nil)
        return NO;

    if ([_mergePolicy isKindOfClass:[CPMergePolicy class]] && [_mergePolicy mergeType] === CPErrorMergePolicyType)
        return NO;

    return [_mergePolicy resolveConflicts:conflicts error:nil];
}

/* --- Nested-context machinery --------------------------------------

   The parent context plays the store's role for a child: fetches take
   their saved-state candidates from the parent's CURRENT state (the
   parent's own unsaved changes included), and a save pushes the
   child's changes into the parent without touching any persistent
   store.  Values cross the boundary as canonical snapshots - the same
   shape committed values use internally: attributes as plain values,
   to-ones as CPManagedObjectIDs, to-manys as collections of IDs -
   which both sides can resolve because object IDs are found by value
   across the whole chain. */

- (CPArray)_executeFetchRequestThroughParent:(CPFetchRequest)fetchRequest error:(@ref)error
{
    var parent = _parentContext,
        resultType = [fetchRequest resultType],
        predicate = [fetchRequest predicate],
        index;

    /* Dictionary rows reflect saved state only (Apple documents pending
       changes as unsupported there); the parent applies exactly those
       semantics itself, so forward wholesale. */
    if (resultType === CPDictionaryResultType)
        return [parent executeFetchRequest:fetchRequest error:error];

    /* Saved-state candidates: the parent's answer, as IDs, unwindowed -
       the child's own overlay happens before the limit applies. */
    var inner = [fetchRequest copy];

    [inner setResultType:CPManagedObjectIDResultType];
    [inner setFetchLimit:0];
    [inner setFetchOffset:0];
    [inner setIncludesPendingChanges:YES];   /* the parent's now IS our saved state */

    var parentIDs = [parent executeFetchRequest:inner error:error];

    if (parentIDs == nil)
        return nil;

    var merged = [],
        seen = [CPMutableSet set];

    for (index = 0; index < parentIDs.length; index++)
    {
        var object = [self objectWithID:parentIDs[index]];

        if (![seen containsObject:object])
        {
            [seen addObject:object];
            merged.push(object);
        }
    }

    var mergePending = [fetchRequest includesPendingChanges] &&
                       ([_insertedObjects count] > 0 || [_updatedObjects count] > 0 || [_deletedObjects count] > 0),
        overlaid = [];

    if (!mergePending)
        overlaid = merged.slice();
    else
    {
        /* the same overlay the store path applies: drop this context's
           pending deletes, re-test pending updates both ways, add pending
           inserts that match */
        var accepted = [CPMutableSet set];

        for (index = 0; index < merged.length; index++)
        {
            var check = merged[index];

            if ([_deletedObjects containsObject:check])
                continue;

            if (predicate != nil && [_updatedObjects containsObject:check] && ![predicate evaluateWithObject:check])
                continue;

            overlaid.push(check);
            [accepted addObject:check];
        }

        var additions = [CPMutableSet setWithArray:[_updatedObjects allObjects]];

        [additions unionSet:_insertedObjects];
        additions = [additions allObjects];

        for (index = 0; index < additions.length; index++)
        {
            var check = additions[index];

            if ([_deletedObjects containsObject:check])
                continue;

            if ([seen containsObject:check] || [accepted containsObject:check])
                continue;

            if (![[check entity] _isKindOfEntity:[fetchRequest entity]])
                continue;

            if (![fetchRequest includesSubentities] &&
                ![[[check entity] name] isEqualToString:[[fetchRequest entity] name]])
                continue;

            if (predicate != nil && ![predicate evaluateWithObject:check])
                continue;

            overlaid.push(check);
            [accepted addObject:check];
        }
    }

    if ([[fetchRequest sortDescriptors] count] > 0)
        overlaid = [overlaid sortedArrayUsingDescriptors:[fetchRequest sortDescriptors]].slice();

    var offset = [fetchRequest fetchOffset] || 0,
        limit = [fetchRequest fetchLimit] || 0;

    if (offset > 0)
        overlaid.splice(0, offset);

    if (limit > 0 && overlaid.length > limit)
        overlaid.splice(limit, overlaid.length - limit);

    switch (resultType)
    {
        case CPManagedObjectIDResultType:
            var ids = [];

            for (index = 0; index < overlaid.length; index++)
                ids.push([overlaid[index] objectID]);

            return ids;

        case CPCountResultType:
            return [overlaid.length];

        default:
            [self _finalizeFetchedObjects:overlaid request:fetchRequest];
            return overlaid;
    }
}

/* Parent-side absorption of one child save.  Values arrive as canonical
   snapshots and are injected directly into the counterparts' storage -
   no undo capture, no inverse re-maintenance: the child already
   maintained inverses, and every affected object's final state crosses
   over explicitly.  The counterparts' key-value observers are told of
   what changes, as Apple's are - a to-many's members added or removed -
   so that a binding to the parent sees a child's save. */
- (void)_absorbChildInsertWithID:(CPManagedObjectID)objectID snapshot:(CPDictionary)snapshot
{
    var local = [self objectWithID:objectID];

    [local _absorbChangedValuesFromSnapshot:snapshot];
    [local _setFault:NO];
    [_insertedObjects addObject:local];
    [_pendingInsertedObjects addObject:local];
    [self _requestProcessPendingChanges];
}

- (void)_absorbChildUpdateWithID:(CPManagedObjectID)objectID snapshot:(CPDictionary)snapshot
{
    var local = [self objectWithID:objectID],
        allNotices = [local _changeNoticesForSnapshot:snapshot],
        notices = [],
        index;

    [self _disableUndoRegistration];

    /* A to-many that loses members and gains others loses them first. */
    for (index = 0; index < allNotices.length; index++)
    {
        var notice = allNotices[index],
            between = [notice objectForKey:@"between"];

        if (between == nil || between === [CPNull null])
        {
            notices.push(notice);
            continue;
        }

        var key = [notice objectForKey:@"key"];

        [local willChangeValueForKey:key withSetMutation:CPKeyValueMinusSetMutation usingObjects:[notice objectForKey:@"objects"]];
        [local _absorbChangedValuesFromSnapshot:[CPDictionary dictionaryWithObject:between forKey:key]];
        [local didChangeValueForKey:key withSetMutation:CPKeyValueMinusSetMutation usingObjects:[notice objectForKey:@"objects"]];
    }

    for (index = 0; index < notices.length; index++)
    {
        var key = [notices[index] objectForKey:@"key"];

        if ([notices[index] objectForKey:@"mutation"] != nil)
            [local willChangeValueForKey:key withSetMutation:[notices[index] objectForKey:@"mutation"] usingObjects:[notices[index] objectForKey:@"objects"]];
        else
            [local willChangeValueForKey:key];
    }

    [local _absorbChangedValuesFromSnapshot:snapshot];

    for (index = notices.length - 1; index >= 0; index--)
    {
        var key = [notices[index] objectForKey:@"key"];

        if ([notices[index] objectForKey:@"mutation"] != nil)
            [local didChangeValueForKey:key withSetMutation:[notices[index] objectForKey:@"mutation"] usingObjects:[notices[index] objectForKey:@"objects"]];
        else
            [local didChangeValueForKey:key];
    }

    [self _enableUndoRegistration];

    if (![_insertedObjects containsObject:local])
    {
        [_updatedObjects addObject:local];

        if (![_pendingInsertedObjects containsObject:local])
            [_pendingUpdatedObjects addObject:local];
    }

    [self _requestProcessPendingChanges];
}

/* As Apple's: once the save is told, the objects it deleted have no
   context - an object's context going nil is how one tells it is gone -
   and are no longer its registered objects. */
/* A saved deletion's object is let go of, and is no change of the
   context's: the save emptied its relationships, which counted it as
   updated, but nothing is told of after the save, as on Apple. */
- (void)_detachSavedDeletions:(CPSet)deleted
{
    var objects = [deleted allObjects];

    for (var index = 0; index < objects.length; index++)
        if ([objects[index] managedObjectContext] === self)
        {
            [_registeredObjects removeObject:objects[index]];
            [_updatedObjects removeObject:objects[index]];
            [_pendingUpdatedObjects removeObject:objects[index]];
            [objects[index] _setManagedObjectContext:nil];
        }
}

- (BOOL)_saveToParent:(@ref)errorp
{
    var parent = _parentContext,
        mergedDeletions = [CPSet setWithArray:[_mergedDeletions allObjects]],
        index;

    [self processPendingChanges];
    [[CPNotificationCenter defaultCenter] postNotificationName:CPManagedObjectContextWillSaveNotification object:self];

    var changedObjects = [CPMutableSet setWithArray:[_insertedObjects allObjects]];

    [changedObjects unionSet:_updatedObjects];
    [changedObjects unionSet:_deletedObjects];
    changedObjects = [changedObjects allObjects];

    for (index = 0; index < changedObjects.length; index++)
        [changedObjects[index] willSave];

    [self _propagateCascadeDeletes];

    if (![self _validateChangesForSave:errorp])
        return NO;

    [self _nullifyRelationshipsOfDeletedObjects];

    var notifyInserted = [],
        notifyUpdated = [],
        notifyDeleted = [_deletedObjects allObjects],
        objects = [_insertedObjects allObjects];

    for (index = 0; index < objects.length; index++)
        if (![_deletedObjects containsObject:objects[index]])
            notifyInserted.push(objects[index]);

    objects = [_updatedObjects allObjects];

    for (index = 0; index < objects.length; index++)
        if (![_deletedObjects containsObject:objects[index]] && ![_insertedObjects containsObject:objects[index]])
            notifyUpdated.push(objects[index]);

    /* Snapshots are built before crossing over: full current values for
       inserts, changed keys only for updates. */
    var insertSnapshots = [],
        updateSnapshots = [];

    for (index = 0; index < notifyInserted.length; index++)
        insertSnapshots.push([notifyInserted[index] _snapshotOfCurrentValuesChangedOnly:NO]);

    for (index = 0; index < notifyUpdated.length; index++)
        updateSnapshots.push([notifyUpdated[index] _snapshotOfCurrentValuesChangedOnly:YES]);

    for (index = 0; index < notifyInserted.length; index++)
        [parent _absorbChildInsertWithID:[notifyInserted[index] objectID] snapshot:insertSnapshots[index]];

    for (index = 0; index < notifyUpdated.length; index++)
        [parent _absorbChildUpdateWithID:[notifyUpdated[index] objectID] snapshot:updateSnapshots[index]];

    for (index = 0; index < notifyDeleted.length; index++)
    {
        var deletedID = [notifyDeleted[index] objectID];

        /* deleted by a merge: the parent learns of it as this context did */
        if ([mergedDeletions containsObject:notifyDeleted[index]])
            continue;

        /* an object born and deleted in the child never reached the
           parent; there is nothing to delete there */
        if ([deletedID isTemporaryID] && [parent objectRegisteredForID:deletedID] == nil)
            continue;

        [parent deleteObject:[parent objectWithID:deletedID]];
    }

    /* Child bookkeeping: deletes drop out; inserts and updates become
       this context's clean base state - committed values are seeded
       from the very snapshots that crossed over (NOT invalidated: a
       re-realize would ask the store, which does not have this data
       until the root saves). */
    for (index = 0; index < notifyDeleted.length; index++)
    {
        [self _unmapID:[notifyDeleted[index] objectID]];
        [_insertedObjects removeObject:notifyDeleted[index]];
        [_updatedObjects removeObject:notifyDeleted[index]];
    }

    [_deletedObjects removeAllObjects];
    [_deletionsToPropagate removeAllObjects];
    [_mergedDeletions removeAllObjects];

    for (index = 0; index < notifyInserted.length; index++)
        [notifyInserted[index] _promoteCurrentValuesToCommitted:insertSnapshots[index]];

    for (index = 0; index < notifyUpdated.length; index++)
        [notifyUpdated[index] _promoteCurrentValuesToCommitted:nil];

    [_insertedObjects removeAllObjects];
    [_updatedObjects removeAllObjects];

    for (index = 0; index < notifyInserted.length; index++)
        [notifyInserted[index] didSave];
    for (index = 0; index < notifyUpdated.length; index++)
        [notifyUpdated[index] didSave];
    for (index = 0; index < notifyDeleted.length; index++)
        [notifyDeleted[index] didSave];

    var notifyInfo = [CPMutableDictionary dictionary],
        deletedSet = [CPSet setWithArray:notifyDeleted];

    [notifyInfo setObject:[CPSet setWithArray:notifyInserted] forKey:CPInsertedObjectsKey];
    [notifyInfo setObject:[CPSet setWithArray:notifyUpdated] forKey:CPUpdatedObjectsKey];
    [notifyInfo setObject:deletedSet forKey:CPDeletedObjectsKey];

    [[CPNotificationCenter defaultCenter] postNotificationName:CPManagedObjectContextDidSaveNotification object:self userInfo:notifyInfo];
    [self _detachSavedDeletions:deletedSet];

    return YES;
}

/* The committed values of the objects a save wrote, read back from their
   stores: those of a store that reads many rows at once in one go, not
   one each. */
- (void)_resetCommittedValuesOfSavedObjects:(CPSet)saved
{
    var byStore = [CDValueMap map],
        stores = [],
        savedObjects = [saved allObjects],
        index;

    for (index = 0; index < savedObjects.length; index++)
    {
        var object = savedObjects[index],
            store = [[object objectID] persistentStore];

        if (![store respondsToSelector:@selector(_rowsForObjectIDs:)] || ![store respondsToSelector:@selector(_writeGeneration)])
        {
            [object _resetCommittedValuesAfterSaveFromRow:nil generation:0];
            continue;
        }

        var objects = [byStore objectForKey:store];

        if (objects == nil)
        {
            objects = [];
            [byStore setObject:objects forKey:store];
            stores.push(store);
        }

        objects.push(object);
    }

    for (index = 0; index < stores.length; index++)
    {
        var objects = [byStore objectForKey:stores[index]],
            objectIDs = [],
            each;

        for (each = 0; each < objects.length; each++)
            objectIDs.push([objects[each] objectID]);

        var generation = [stores[index] _writeGeneration],
            rows = [stores[index] _rowsForObjectIDs:objectIDs];

        for (each = 0; each < objects.length; each++)
            [objects[each] _resetCommittedValuesAfterSaveFromRow:[rows objectForKey:[objects[each] objectID]] generation:generation];
    }
}

/* A save the stores did not take leaves the context's changes as they
   were: its inserted and updated objects, and its deleted objects on the
   map again - only the permanent IDs its inserts took remain theirs. */
- (void)_restoreChangesOfFailedSaveInserted:(CPSet)inserted updated:(CPSet)updated
{
    [_insertedObjects setSet:inserted];
    [_updatedObjects setSet:updated];

    var deleted = [_deletedObjects allObjects];

    for (var index = 0; index < deleted.length; index++)
        [self _mapObject:deleted[index] forID:[deleted[index] objectID]];
}

- (BOOL)_coordinatorLocked_save:(@ref)errorp
{
    if (_parentContext != nil)
        return [self _saveToParent:errorp];

    /* Port only: in two halves, which a save that waits for its store
       (-saveWithCompletionHandler:) runs one before and one after. */
    if (![self _coordinatorLocked_prepareSave:errorp])
        return NO;

    return [self _coordinatorLocked_writeSave:errorp];
}

/* A save's first half: what is decided before anything is written. */
- (BOOL)_coordinatorLocked_prepareSave:(@ref)errorp
{
    var index;

    /* Apple flushes pending changes (and thus posts the objects-did-change
       notification) before the save begins. */
    [self processPendingChanges];

    [[CPNotificationCenter defaultCenter] postNotificationName:CPManagedObjectContextWillSaveNotification object:self];

    /* Lifecycle: give every changed object a chance to react before
       validation and the actual write. */
    var changedObjects = [CPMutableSet setWithArray:[_insertedObjects allObjects]];

    [changedObjects unionSet:_updatedObjects];
    [changedObjects unionSet:_deletedObjects];
    changedObjects = [changedObjects allObjects];

    for (index = 0; index < changedObjects.length; index++)
        [changedObjects[index] willSave];

    [self _propagateCascadeDeletes];

    if (![self _validateChangesForSave:errorp])
        return NO;

    if (![self _resolveSaveConflicts:[self _detectSaveConflicts] error:errorp])
        return NO;

    [self _nullifyRelationshipsOfDeletedObjects];

    return YES;
}

/* Its second half: the stores written, and the context's books closed. */
- (BOOL)_coordinatorLocked_writeSave:(@ref)errorp
{
    var errors = [],
        errorStores = [],
        idError = nil,
        affectedStores = [],
        incrementalInserted = [],
        incrementalUpdated = [],
        incrementalDeleted = [],
        objects,
        index;

    var affect = function(store)
    {
        if (store != nil && affectedStores.indexOf(store) === -1)
            affectedStores.push(store);
    };

    /* Snapshots for the did-save notification and -didSave callbacks, and
       the change sets destined for incremental stores, before the
       bookkeeping below mutates them. */
    var notifyInserted = [],
        notifyUpdated = [],
        notifyDeleted = [_deletedObjects allObjects];

    objects = [_insertedObjects allObjects];

    for (index = 0; index < objects.length; index++)
    {
        if ([_deletedObjects containsObject:objects[index]])
            continue;

        notifyInserted.push(objects[index]);

        if ([[[objects[index] objectID] persistentStore] isKindOfClass:[CPIncrementalStore class]])
            incrementalInserted.push(objects[index]);
    }

    objects = [_updatedObjects allObjects];

    for (index = 0; index < objects.length; index++)
    {
        if ([_deletedObjects containsObject:objects[index]] || [_insertedObjects containsObject:objects[index]])
            continue;

        notifyUpdated.push(objects[index]);

        if ([[[objects[index] objectID] persistentStore] isKindOfClass:[CPIncrementalStore class]])
            incrementalUpdated.push(objects[index]);
    }

    objects = [self _ownDeletedObjects];

    for (index = 0; index < objects.length; index++)
    {
        if ([[objects[index] objectID] isTemporaryID])
            continue;

        if ([[[objects[index] objectID] persistentStore] isKindOfClass:[CPIncrementalStore class]])
            incrementalDeleted.push(objects[index]);
    }

    /* The change sets as they stand, for a save that fails from here on:
       the bookkeeping below takes the inserts out and the deletions off
       the map before the stores answer, and a save retried once a merge
       policy settles conflicts - or saved again by the application - must
       still insert what it inserted and delete what it deleted. */
    var insertedBeforeWrite = [CPSet setWithArray:[_insertedObjects allObjects]],
        updatedBeforeWrite = [CPSet setWithArray:[_updatedObjects allObjects]];

    for (index = 0; index < notifyDeleted.length; index++)
    {
        var deleted = notifyDeleted[index],
            store = [_storeCoordinator _persistentStoreForObject:deleted];

        if ([store isKindOfClass:[CPAtomicStore class]])
        {
            var node = [store cacheNodeForObjectID:[deleted objectID]];

            if (node != nil)
            {
                var nodeSet = [CPSet setWithObject:node];

                [store willRemoveCacheNodes:nodeSet];
                [store _removeCacheNodes:nodeSet];
            }
        }

        affect(store);

        [self _unmapID:[deleted objectID]];

        [_insertedObjects removeObject:deleted];
        [_updatedObjects removeObject:deleted];
    }

    if (![self obtainPermanentIDsForObjects:[_insertedObjects allObjects] error:@ref(idError)])
    {
        [self _restoreChangesOfFailedSaveInserted:insertedBeforeWrite updated:updatedBeforeWrite];

        /* As on Apple, the store's own error, when it gave one. */
        if (errorp)
            @deref(errorp) = (idError != nil) ? idError : [CPError errorWithDomain:CPCocoaErrorDomain code:CPPersistentStoreIncompleteSaveError userInfo:[CPDictionary dictionaryWithObject:@"obtainPermanentIDsForObjects failed" forKey:CPLocalizedDescriptionKey]];

        return NO;
    }

    objects = [_insertedObjects allObjects];

    for (index = 0; index < objects.length; index++)
    {
        var store = [_storeCoordinator _persistentStoreForObject:objects[index]];

        if ([store isKindOfClass:[CPAtomicStore class]])
            [store addCacheNodes:[CPSet setWithObject:[store newCacheNodeForManagedObject:objects[index]]]];

        affect(store);
    }

    /* A new node is empty: the updated objects' loop below fills it for an
       object inserted here, whose values made it updated too, but one that
       came from a child's save is inserted only.  Its node is filled now,
       once every inserted object has one to refer to. */
    for (index = 0; index < objects.length; index++)
    {
        var store = [_storeCoordinator _persistentStoreForObject:objects[index]];

        if ([store isKindOfClass:[CPAtomicStore class]] && ![_updatedObjects containsObject:objects[index]])
            [store updateCacheNode:[store cacheNodeForObjectID:[objects[index] objectID]] fromManagedObject:objects[index]];
    }

    [_insertedObjects removeAllObjects];

    objects = [_updatedObjects allObjects];

    for (index = 0; index < objects.length; index++)
    {
        var store = [_storeCoordinator _persistentStoreForObject:objects[index]];

        if ([store isKindOfClass:[CPAtomicStore class]])
            [store updateCacheNode:[store cacheNodeForObjectID:[objects[index] objectID]] fromManagedObject:objects[index]];

        affect(store);
    }

    /* Apple sends a save changes request to every incremental store on
       save, even when the change sets destined for that store are empty. */
    objects = [_storeCoordinator persistentStores];

    for (index = 0; index < objects.length; index++)
        if ([objects[index] isKindOfClass:[CPIncrementalStore class]])
            affect(objects[index]);

    var served = function(candidates, store)
    {
        var result = [CPMutableSet set];

        for (var each = 0; each < candidates.length; each++)
            if (CDStoreServesObjectID(store, [candidates[each] objectID]))
                [result addObject:candidates[each]];

        return result;
    };

    for (index = 0; index < affectedStores.length; index++)
    {
        var store = affectedStores[index],
            saveError = nil;

        if ([store isKindOfClass:[CPAtomicStore class]])
        {
            /* Port only: an atomic store that records history is told whose
               save it is - FreeCoreData's store that does is given the
               context with the save's request. */
            if ([store respondsToSelector:@selector(_willSaveChangesOfContext:)])
                [store _willSaveChangesOfContext:self];

            if (![store save:@ref(saveError)])
            {
                errorStores.push(store);
                errors.push(saveError);
            }
        }
        else if ([store isKindOfClass:[CPIncrementalStore class]])
        {
            var request = [[CPSaveChangesRequest alloc] initWithInsertedObjects:served(incrementalInserted, store)
                                                                 updatedObjects:served(incrementalUpdated, store)
                                                                 deletedObjects:served(incrementalDeleted, store)
                                                                  lockedObjects:nil];

            if ([store executeRequest:request withContext:self error:@ref(saveError)] == nil)
            {
                errorStores.push(store);

                if (saveError != nil)
                    errors.push(saveError);
            }
        }
    }

    if (!errorStores.length)
    {
        [_updatedObjects removeAllObjects];
        [_deletedObjects removeAllObjects];
        [_deletionsToPropagate removeAllObjects];
        [_mergedDeletions removeAllObjects];

        /* Fold the saved changes into the committed snapshots so that
           -changedValues is empty and -committedValuesForKeys: reflects the
           persisted state.

           Re-realize the committed snapshot NOW rather than lazily on the
           next read (the round trip also picks up store-computed derived
           values).  Apple keeps saved objects materialized, so rows later
           changed behind the context's back leave these objects STALE
           until they are refreshed or merged; a lazy re-read would instead
           make them accidentally see such changes.  Transient property
           values, which the store round trip knows nothing about, are
           carried across.

           The rows written are read back below, and a deleted one is gone:
           the coordinator's row cache is told not to answer for them. */
        var saved = notifyInserted.concat(notifyUpdated),
            rowCache = [_storeCoordinator _rowCache];

        for (index = 0; index < saved.length; index++)
            [rowCache forgetRowForObjectID:[saved[index] objectID]];
        for (index = 0; index < notifyDeleted.length; index++)
            [rowCache forgetRowForObjectID:[notifyDeleted[index] objectID]];

        [self _resetCommittedValuesOfSavedObjects:[CPSet setWithArray:saved]];

        for (index = 0; index < saved.length; index++)
            [saved[index] didSave];
        for (index = 0; index < notifyDeleted.length; index++)
            [notifyDeleted[index] didSave];

        var notifyInfo = [CPMutableDictionary dictionary],
            deletedSet = [CPSet setWithArray:notifyDeleted];

        [notifyInfo setObject:[CPSet setWithArray:notifyInserted] forKey:CPInsertedObjectsKey];
        [notifyInfo setObject:[CPSet setWithArray:notifyUpdated] forKey:CPUpdatedObjectsKey];
        [notifyInfo setObject:deletedSet forKey:CPDeletedObjectsKey];

        [[CPNotificationCenter defaultCenter] postNotificationName:CPManagedObjectContextDidSaveNotification object:self userInfo:notifyInfo];
        [self _detachSavedDeletions:deletedSet];

        return YES;
    }

    [self _restoreChangesOfFailedSaveInserted:insertedBeforeWrite updated:updatedBeforeWrite];

    /* As on Apple, one store's error is the save's, as it is: its domain,
       code and userInfo are what the application reads.  Errors of several
       stores are gathered under one. */
    if (errors.length === 1)
    {
        if (errorp)
            @deref(errorp) = errors[0];

        return NO;
    }

    var userInfo = [CPMutableDictionary dictionary];

    [userInfo setObject:@"Unable to save managed object context" forKey:CPLocalizedDescriptionKey];
    [userInfo setObject:errorStores forKey:CPAffectedStoresErrorKey];
    [userInfo setObject:errors forKey:CPDetailedErrorsKey];

    if (errorp)
        @deref(errorp) = [CPError errorWithDomain:CPCocoaErrorDomain code:CPPersistentStoreIncompleteSaveError userInfo:userInfo];

    return NO;
}

/* A merge's objects, deleted elsewhere, marked deleted here.  Apple keeps
   the local instance registered and materialized (its committed values
   remain readable) but marks it as deleted in the receiving context; it is
   not turned into a fault. */
- (void)_markMergedDeletion:(CPManagedObject)local
{
    [local _discardChangedValues];

    [_insertedObjects removeObject:local];
    [_updatedObjects removeObject:local];
    [_deletedObjects addObject:local];
    [_mergedDeletions addObject:local];

    [_pendingDeletedObjects addObject:local];
    [_pendingInsertedObjects removeObject:local];
    [_pendingUpdatedObjects removeObject:local];
    [self _requestProcessPendingChanges];
}

/* The companion to mergeChangesFromContextDidSaveNotification: for
   changes made outside any context: the dictionary carries arrays of
   CPManagedObjectIDs under CPInsertedObjectsKey / CPUpdatedObjectsKey /
   CPDeletedObjectsKey.  Inserts surface through objectsDidChange, updates
   refresh any registered instance from the store, and deletes mark
   registered instances deleted, mirroring the instance method. */
+ (void)mergeChangesFromRemoteContextSave:(CPDictionary)changeNotificationData intoContexts:(CPArray)contexts
{
    for (var index = 0; index < contexts.length; index++)
    {
        [contexts[index] _mergeInsertedObjectIDs:[changeNotificationData objectForKey:CPInsertedObjectsKey]
                                updatedObjectIDs:[changeNotificationData objectForKey:CPUpdatedObjectsKey]
                                deletedObjectIDs:[changeNotificationData objectForKey:CPDeletedObjectsKey]];

        /* Told of at once, as by -mergeChangesFromContextDidSaveNotification:. */
        [contexts[index] processPendingChanges];
    }
}

/* Both userInfo dialects are understood: the DidSave keys carry
   CPManagedObjects (as posted by a saving context), the *ObjectIDsKey
   keys carry bare CPManagedObjectIDs. */
- (void)_mergeInsertedObjectIDs:(id)insertedIDs updatedObjectIDs:(id)updatedIDs deletedObjectIDs:(id)deletedIDs
{
    var rowCache = [[self persistentStoreCoordinator] _rowCache],
        ids = CDMembers(insertedIDs),
        index;

    for (index = 0; index < ids.length; index++)
    {
        /* Registers a fault for the newly saved object in the receiver and
           surfaces it through the receiver's objects-did-change
           notification - fetched-results-style observers learn about
           merged inserts exactly this way on Apple. */
        var local = [self objectWithID:ids[index]];

        if (local != nil)
        {
            [_pendingInsertedObjects addObject:local];
            [self _requestProcessPendingChanges];
        }
    }

    ids = CDMembers(updatedIDs);

    for (index = 0; index < ids.length; index++)
    {
        var local = [self objectRegisteredForID:ids[index]];

        /* Changed in the store: the row the coordinator keeps is not the row
           any more. */
        [rowCache forgetRowForObjectID:ids[index]];

        if (local != nil)
            [self refreshObject:local mergeChanges:YES];
    }

    ids = CDMembers(deletedIDs);

    for (index = 0; index < ids.length; index++)
    {
        var local = [self objectRegisteredForID:ids[index]];

        [rowCache forgetRowForObjectID:ids[index]];

        if (local != nil)
            [self _markMergedDeletion:local];
    }
}

- (void)mergeChangesFromContextDidSaveNotification:(CPNotification)notification
{
    var userInfo = [notification userInfo],
        insertedIDs = [userInfo objectForKey:CPInsertedObjectIDsKey],
        updatedIDs = [userInfo objectForKey:CPUpdatedObjectIDsKey],
        deletedIDs = [userInfo objectForKey:CPDeletedObjectIDsKey];

    if (insertedIDs == nil)
        insertedIDs = CDIDsOf([userInfo objectForKey:CPInsertedObjectsKey]);
    if (updatedIDs == nil)
        updatedIDs = CDIDsOf([userInfo objectForKey:CPUpdatedObjectsKey]);
    if (deletedIDs == nil)
        deletedIDs = CDIDsOf([userInfo objectForKey:CPDeletedObjectsKey]);

    [self _mergeInsertedObjectIDs:insertedIDs updatedObjectIDs:updatedIDs deletedObjectIDs:deletedIDs];

    /* As Apple's: the merge is told of at once, with whatever else was
       pending, before it returns - not as the event ends. */
    [self processPendingChanges];
}

- (BOOL)commitEditing
{
    CPUnimplementedMethod(self, _cmd);
    return NO;
}

- (void)commitEditingWithDelegate:(id)delegate didCommitSelector:(SEL)didCommitSelector contextInfo:(id)contextInfo
{
    CPUnimplementedMethod(self, _cmd);
}

- (void)discardEditing
{
    CPUnimplementedMethod(self, _cmd);
}

- (void)objectDidBeginEditing:(id)editor
{
    CPUnimplementedMethod(self, _cmd);
}

- (void)objectDidEndEditing:(id)editor
{
    CPUnimplementedMethod(self, _cmd);
}

@end
