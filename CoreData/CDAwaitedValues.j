/*
 * CDAwaitedValues.j
 * FreeCoreData for Cappuccino
 *
 * Port only: FreeCoreData has no counterpart.  Core Data fires a fault
 * inside -valueForKey:, and a browser cannot wait for the network there:
 * an object whose row a store has yet to read is empty until the row
 * arrives.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CPFetchRequest.j"
@import "CPIncrementalStore.j"
@import "CPManagedObject.j"
@import "CPManagedObjectContext.j"

@implementation CPManagedObjectContext (CDAwaitedValues)

/* The stores a fetch is to wait for. */
- (CPArray)_storesToPrepareForFetchRequest:(CPFetchRequest)fetch
{
    var stores = [fetch affectedStores],
        result = [];

    if (stores == nil)
        stores = [[self persistentStoreCoordinator] persistentStores];

    for (var index = 0; index < [stores count]; index++)
        if ([stores[index] respondsToSelector:@selector(prepareRequest:withContext:completionHandler:)])
            result.push(stores[index]);

    if (!result.length)
        return result;

    /* The store is to know the entity: a request made with a name. */
    if ([fetch _entityIfResolved] == nil && [fetch entityName] != nil)
    {
        var named = [[[[self persistentStoreCoordinator] managedObjectModel] entitiesByName] objectForKey:[fetch entityName]];

        if (named == nil)
            return [];   /* the fetch itself says so */

        [fetch setEntity:named];
    }

    return result;
}

/* Whether the object's row has been asked of its store, to arrive
   later: NO for a store that answers at once. */
- (BOOL)_awaitRowOfObject:(CPManagedObject)object fromStore:(CPIncrementalStore)store
{
    if (![store respondsToSelector:@selector(prepareValuesForObjectWithID:withContext:completionHandler:)])
        return NO;

    [store prepareValuesForObjectWithID:[object objectID] withContext:self completionHandler:function(error)
    {
        if ([self objectRegisteredForID:[object objectID]] !== object)
            return;

        [object _rowDidArrive:error];
        [self _noteArrivalForObject:object error:error];
    }];

    return YES;
}

- (BOOL)_awaitRelationship:(CPRelationshipDescription)relationship ofObject:(CPManagedObject)object fromStore:(CPIncrementalStore)store
{
    if (![store respondsToSelector:@selector(prepareValueForRelationship:forObjectWithID:withContext:completionHandler:)])
        return NO;

    [store prepareValueForRelationship:relationship forObjectWithID:[object objectID] withContext:self completionHandler:function(error)
    {
        if ([self objectRegisteredForID:[object objectID]] !== object)
            return;

        [object _relationshipDidArrive:relationship error:error];
        [self _noteArrivalForObject:object error:error];
    }];

    return YES;
}

/* Told of as a refresh is, with the event's other changes. */
- (void)_noteArrivalForObject:(CPManagedObject)object error:(CPError)error
{
    if (error != nil)
    {
        CPLog.warn(@"CoreData: the values of %@ did not arrive: %@", [object objectID], error);
        return;
    }

    if ([_pendingDeletedObjects containsObject:object] || [_pendingInsertedObjects containsObject:object])
        return;

    [_pendingRefreshedObjects addObject:object];
    [self _requestProcessPendingChanges];
}

@end
