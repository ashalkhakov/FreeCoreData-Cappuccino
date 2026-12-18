/*
 * CDAsynchronousSave.j
 * FreeCoreData for Cappuccino
 *
 * Port only: FreeCoreData has no counterpart.  A browser cannot wait for
 * the network inside -save:, so a store that takes its time is given the
 * changes first, and the context's books are closed when it answers.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CoreDataErrors.j"
@import "CDValueMap.j"
@import "CPManagedObjectID.j"
@import "CPManagedObject.j"
@import "CPSaveChangesRequest.j"
@import "CPIncrementalStore.j"
@import "CPPersistentStoreCoordinator.j"
@import "CPManagedObjectContext.j"

/* A save its store is taking its time over: the changes it was asked to
   write, as they stood when it was asked, and what has been changed in
   the context since. */
@implementation CDSaveInFlight : CPObject
{
    CPSet     _inserted @accessors(getter=inserted);
    CPSet     _updated @accessors(getter=updated);
    CPSet     _deleted @accessors(getter=deleted);
    CPSet     _mergedDeletions @accessors(getter=mergedDeletions);
    CPSet     _deletionsToPropagate @accessors(getter=deletionsToPropagate);

    CDValueMap _changedSince;   /* object -> {key: true} */
    BOOL      _rolledBack @accessors(getter=wasRolledBack);
    BOOL      _reset @accessors(getter=wasReset);
}

- (id)initWithInserted:(CPSet)inserted updated:(CPSet)updated deleted:(CPSet)deleted mergedDeletions:(CPSet)mergedDeletions deletionsToPropagate:(CPSet)deletionsToPropagate
{
    if (self = [super init])
    {
        _inserted = [CPSet setWithArray:[inserted allObjects]];
        _updated = [CPSet setWithArray:[updated allObjects]];
        _deleted = [CPSet setWithArray:[deleted allObjects]];
        _mergedDeletions = [CPSet setWithArray:[mergedDeletions allObjects]];
        _deletionsToPropagate = [CPSet setWithArray:[deletionsToPropagate allObjects]];
        _changedSince = [CDValueMap map];
        _rolledBack = NO;
        _reset = NO;
    }

    return self;
}

/* Whether the save is to write the object, one way or another. */
- (BOOL)writes:(CPManagedObject)object
{
    return [_inserted containsObject:object] || [_updated containsObject:object] || [_deleted containsObject:object];
}

/* The context tells it of every change made while it waits: only those
   to the objects it writes are its concern. */
- (void)noteChangeOfObject:(CPManagedObject)object forKey:(CPString)key
{
    if (![self writes:object])
        return;

    var keys = [_changedSince objectForKey:object];

    if (keys == nil)
    {
        keys = {};
        [_changedSince setObject:keys forKey:object];
    }

    keys[key] = true;
}

/* The keys of object changed since, an array. */
- (CPArray)keysChangedSinceOfObject:(CPManagedObject)object
{
    var keys = [_changedSince objectForKey:object];

    return (keys != nil) ? Object.keys(keys) : [];
}

- (CPArray)objectsChangedSince
{
    return [_changedSince allKeys];
}

- (void)contextDidRollBack
{
    _rolledBack = YES;
}

- (void)contextDidReset
{
    _reset = YES;
}

@end

@implementation CPManagedObjectContext (CDAsynchronousSave)

/* The stores of the context's coordinator that take their time. */
- (CPArray)_storesThatPrepare
{
    var stores = [[self persistentStoreCoordinator] persistentStores],
        result = [];

    for (var index = 0; index < [stores count]; index++)
        if ([stores[index] respondsToSelector:@selector(prepareRequest:withContext:completionHandler:)])
            result.push(stores[index]);

    return result;
}

/* Saves, and calls handler with nil, or with the error, when it has.

   With stores that answer at once it is -save: and the handler is called
   before this returns.  A store that takes its time (one that implements
   -prepareRequest:withContext:completionHandler:, see CPIncrementalStore)
   is given the changes as they stand now; the context goes on being used
   meanwhile, and when the store answers, those changes - and no others -
   are saved in the context: an object changed since is still changed, one
   inserted since still inserted, one deleted since still deleted.  A
   save the store refuses leaves the context as a failed -save: does.

   One save waits for the one before it.  -save: fails while one is
   waiting for its store. */
- (void)saveWithCompletionHandler:(Function)handler
{
    if (_saveInFlight != nil)
    {
        if (_savesWaiting == nil)
            _savesWaiting = [];

        _savesWaiting.push(handler);

        return;
    }

    [self _saveWithCompletionHandler:handler attempt:0];
}

/* Executes a request that is neither a fetch nor a save - a batch
   request, a history request - and calls handler with its result, or
   with nil and the error.  Port only: Core Data has -executeRequest:error:
   for them, which answers at once, and a store that takes its time
   cannot.  Such a store (of the request's affected stores, or the
   coordinator's) is asked to prepare the request first, as it is for a
   fetch; with stores that answer at once the handler is called before
   this returns.  A fetch is asked for with a CPAsynchronousFetchRequest
   and a save with -saveWithCompletionHandler:. */
- (void)executeRequest:(CPPersistentStoreRequest)request completionHandler:(Function)handler
{
    var type = [request requestType];

    if (type === CPFetchRequestType || type === CPSaveRequestType)
        [CPException raise:CPInvalidArgumentException
                    format:@"executeRequest:completionHandler: is for batch and history requests; a fetch is a CPAsynchronousFetchRequest's and a save -saveWithCompletionHandler:'s."];

    var affected = [request respondsToSelector:@selector(affectedStores)] ? [request affectedStores] : nil,
        candidates = [affected count] ? affected : [[self persistentStoreCoordinator] persistentStores],
        stores = [];

    /* As -executeRequest:error: does, the first store is the one asked. */
    if ([candidates count] > 0 && [candidates[0] respondsToSelector:@selector(prepareRequest:withContext:completionHandler:)])
        stores.push(candidates[0]);

    var run = function(failure)
    {
        if (failure != nil)
            return handler(nil, failure);

        var error = nil,
            result = [self executeRequest:request error:@ref(error)];

        handler(result, (result == nil) ? error : nil);
    };

    if (!stores.length)
        return run(nil);

    [stores[0] prepareRequest:request withContext:self completionHandler:function(prepareError)
    {
        [self performBlockAndWait:function()
        {
            run(prepareError);
        }];
    }];
}

- (BOOL)isSaving
{
    return _saveInFlight != nil;
}

/* The keys of object changed since the save now waiting for its store was
   asked for: their values are not what that save writes. */
- (CPArray)_keysChangedSinceSaveOfObject:(CPManagedObject)object
{
    return (_saveInFlight != nil) ? [_saveInFlight keysChangedSinceOfObject:object] : [];
}

- (void)_saveWithCompletionHandler:(Function)handler attempt:(int)attempt
{
    var error = nil,
        stores = (_parentContext == nil) ? [self _storesThatPrepare] : [];

    if (!stores.length)
    {
        var saved = [self save:@ref(error)];

        [self _asynchronousSaveDidEnd:handler error:saved ? nil : error];

        return;
    }

    if (![self _coordinatorLocked_prepareSave:@ref(error)])
    {
        [self _asynchronousSaveDidEnd:handler error:error];

        return;
    }

    var flight = [[CDSaveInFlight alloc] initWithInserted:_insertedObjects
                                                  updated:_updatedObjects
                                                  deleted:_deletedObjects
                                          mergedDeletions:_mergedDeletions
                                     deletionsToPropagate:_deletionsToPropagate];

    _saveInFlight = flight;

    /* Each store its own changes, as -save: sorts them. */
    var inserted = [],
        updated = [],
        deleted = [],
        objects = [_insertedObjects allObjects],
        index;

    for (index = 0; index < objects.length; index++)
        if (![_deletedObjects containsObject:objects[index]])
            inserted.push(objects[index]);

    objects = [_updatedObjects allObjects];

    for (index = 0; index < objects.length; index++)
        if (![_deletedObjects containsObject:objects[index]] && ![_insertedObjects containsObject:objects[index]])
            updated.push(objects[index]);

    objects = [self _ownDeletedObjects];

    for (index = 0; index < objects.length; index++)
        if (![[objects[index] objectID] isTemporaryID])
            deleted.push(objects[index]);

    var served = function(candidates, store)
    {
        var result = [CPMutableSet set];

        for (var each = 0; each < candidates.length; each++)
            if (CDStoreServesObjectID(store, [candidates[each] objectID]))
                [result addObject:candidates[each]];

        return result;
    };

    var waiting = stores.length,
        failure = nil;

    var answered = function(storeError)
    {
        if (storeError != nil && failure == nil)
            failure = storeError;

        if (--waiting > 0)
            return;

        [self _storesDidPrepareSave:flight error:failure completionHandler:handler attempt:attempt];
    };

    for (index = 0; index < stores.length; index++)
    {
        var request = [[CPSaveChangesRequest alloc] initWithInsertedObjects:served(inserted, stores[index])
                                                             updatedObjects:served(updated, stores[index])
                                                             deletedObjects:served(deleted, stores[index])
                                                              lockedObjects:nil];

        [stores[index] prepareRequest:request withContext:self completionHandler:answered];
    }
}

- (void)_storesDidPrepareSave:(CDSaveInFlight)flight error:(CPError)error completionHandler:(Function)handler attempt:(int)attempt
{
    if (_saveInFlight !== flight)
        return;

    if (error != nil)
    {
        _saveInFlight = nil;

        /* As -save: does: conflicts the store found are the merge policy's
           to settle, and the save is tried again. */
        if (attempt < 2 && ![flight wasReset] && ![flight wasRolledBack] && [self _resolveStoreConflictsOf:error])
            [self _saveWithCompletionHandler:handler attempt:attempt + 1];
        else
            [self _asynchronousSaveDidEnd:handler error:error];

        return;
    }

    /* The context has let go of what was being saved: the stores have it
       all the same. */
    if ([flight wasReset] || [flight wasRolledBack])
    {
        _saveInFlight = nil;

        if (![flight wasReset])
        {
            var updatedIDs = [],
                deletedIDs = [],
                objects = [[flight updated] allObjects],
                index;

            for (index = 0; index < objects.length; index++)
                if (![[objects[index] objectID] isTemporaryID])
                    updatedIDs.push([objects[index] objectID]);

            objects = [[flight deleted] allObjects];

            for (index = 0; index < objects.length; index++)
                if (![[objects[index] objectID] isTemporaryID])
                    deletedIDs.push([objects[index] objectID]);

            [self _mergeInsertedObjectIDs:nil updatedObjectIDs:updatedIDs deletedObjectIDs:deletedIDs];
            [self processPendingChanges];
        }

        [self _asynchronousSaveDidEnd:handler error:nil];

        return;
    }

    var saveError = nil,
        saved = [self _writeSaveInFlight:flight error:@ref(saveError)];

    _saveInFlight = nil;

    [self _asynchronousSaveDidEnd:handler error:saved ? nil : saveError];
}

/* The second half of the save, of the changes as they stood when the
   stores were asked: what has been changed since is put aside for it,
   and is pending again after. */
- (BOOL)_writeSaveInFlight:(CDSaveInFlight)flight error:(@ref)errorp
{
    [self processPendingChanges];

    var insertedNow = [CPSet setWithArray:[_insertedObjects allObjects]],
        updatedNow = [CPSet setWithArray:[_updatedObjects allObjects]],
        deletedNow = [CPSet setWithArray:[_deletedObjects allObjects]],
        mergedDeletionsNow = [CPSet setWithArray:[_mergedDeletions allObjects]],
        deletionsToPropagateNow = [CPSet setWithArray:[_deletionsToPropagate allObjects]],
        index;

    /* The values changed since, of the objects being saved. */
    var later = [],   /* object, key, value, ... */
        changedSince = [flight objectsChangedSince];

    for (index = 0; index < changedSince.length; index++)
    {
        var object = changedSince[index],
            keys = [flight keysChangedSinceOfObject:object];

        for (var each = 0; each < keys.length; each++)
        {
            var value = [[object _changes] objectForKey:keys[each]];

            if (value == nil)
                value = [[object _cachedCommittedValues] objectForKey:keys[each]];

            if (value == nil)
                value = [CPNull null];

            if ([value isKindOfClass:[CDRelationshipFault class]])
                continue;

            later.push(object, keys[each], value);
        }
    }

    /* An object inserted before and deleted since has been let go of; it
       is the context's again while it is saved. */
    var revived = [],
        written = [[flight inserted] allObjects].concat([[flight updated] allObjects], [[flight deleted] allObjects]);

    for (index = 0; index < written.length; index++)
    {
        var object = written[index];

        if ([_objectIdToObject objectForKey:[object objectID]] === object || revived.indexOf(object) !== -1)
            continue;

        [object _setManagedObjectContext:self];
        [self _registerObject:object];
        revived.push(object);
    }

    var temporaryIDs = [],
        insertedBefore = [[flight inserted] allObjects];

    for (index = 0; index < insertedBefore.length; index++)
        temporaryIDs.push([insertedBefore[index] objectID]);

    [_insertedObjects setSet:[flight inserted]];
    [_updatedObjects setSet:[flight updated]];
    [_deletedObjects setSet:[flight deleted]];
    [_mergedDeletions setSet:[flight mergedDeletions]];
    [_deletionsToPropagate setSet:[flight deletionsToPropagate]];

    if (![self _coordinatorLocked_writeSave:errorp])
    {
        /* As a failed -save: leaves them, and as they were changed since. */
        [_insertedObjects setSet:insertedNow];
        [_updatedObjects setSet:updatedNow];
        [_deletedObjects setSet:deletedNow];
        [_mergedDeletions setSet:mergedDeletionsNow];
        [_deletionsToPropagate setSet:deletionsToPropagateNow];

        for (index = 0; index < revived.length; index++)
        {
            [_registeredObjects removeObject:revived[index]];
            [self _unmapID:[revived[index] objectID]];
            [revived[index] _setManagedObjectContext:nil];
        }

        return NO;
    }

    var replacements = [CDValueMap map];

    for (index = 0; index < insertedBefore.length; index++)
        if (![temporaryIDs[index] isEqual:[insertedBefore[index] objectID]])
            [replacements setObject:[insertedBefore[index] objectID] forKey:temporaryIDs[index]];

    /* Inserted since. */
    var objects = [insertedNow allObjects];

    for (index = 0; index < objects.length; index++)
        if (![flight writes:objects[index]])
            [_insertedObjects addObject:objects[index]];

    /* Changed since: objects the save did not write, as they were. */
    objects = [updatedNow allObjects];

    for (index = 0; index < objects.length; index++)
        if (![flight writes:objects[index]])
            [_updatedObjects addObject:objects[index]];

    /* And those it wrote, by what was changed of them since. */
    for (index = 0; index < later.length; index += 3)
    {
        var object = later[index],
            key = later[index + 1],
            value = CDValueReplacingObjectIDs(later[index + 2], replacements),
            property = [[[object entity] propertiesByName] objectForKey:key];

        if ([_objectIdToObject objectForKey:[object objectID]] !== object || [property isTransient])
            continue;

        if (CDValueIsCommitted(property, value, [[object _committedValues] objectForKey:key]))
            continue;

        [[object _changes] setObject:value forKey:key];
        [_updatedObjects addObject:object];
    }

    /* Deleted since: an object the save wrote is now a saved one to
       delete, as one it did not write was. */
    objects = [deletedNow allObjects].concat(revived);

    for (index = 0; index < objects.length; index++)
    {
        var object = objects[index];

        if ([[flight deleted] containsObject:object])
            continue;

        [_deletedObjects addObject:object];
        [_updatedObjects removeObject:object];
    }

    objects = [mergedDeletionsNow allObjects];

    for (index = 0; index < objects.length; index++)
        if (![[flight mergedDeletions] containsObject:objects[index]])
            [_mergedDeletions addObject:objects[index]];

    objects = [deletionsToPropagateNow allObjects];

    for (index = 0; index < objects.length; index++)
        if (![[flight deletionsToPropagate] containsObject:objects[index]])
            [_deletionsToPropagate addObject:objects[index]];

    return YES;
}

- (void)_asynchronousSaveDidEnd:(Function)handler error:(CPError)error
{
    if (handler != nil)
        handler(error);

    /* The next one's turn, unless the handler has started a save itself. */
    if (_saveInFlight == nil && [_savesWaiting count] > 0)
        [self _saveWithCompletionHandler:_savesWaiting.shift() attempt:0];
}

@end
