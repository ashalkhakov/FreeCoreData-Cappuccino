/*
 * CPSaveChangesRequest.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSSaveChangesRequest.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import "CPPersistentStoreRequest.j"

@implementation CPSaveChangesRequest : CPPersistentStoreRequest
{
    CPSet _insertedObjects;
    CPSet _updatedObjects;
    CPSet _deletedObjects;
    CPSet _lockedObjects;
}

- (id)initWithInsertedObjects:(CPSet)insertedObjects updatedObjects:(CPSet)updatedObjects deletedObjects:(CPSet)deletedObjects lockedObjects:(CPSet)lockedObjects
{
    if (self = [super init])
    {
        _insertedObjects = [insertedObjects copy];
        _updatedObjects = [updatedObjects copy];
        _deletedObjects = [deletedObjects copy];
        _lockedObjects = [lockedObjects copy];
    }

    return self;
}

- (int)requestType
{
    return CPSaveRequestType;
}

- (CPSet)insertedObjects
{
    return _insertedObjects;
}

- (CPSet)updatedObjects
{
    return _updatedObjects;
}

- (CPSet)deletedObjects
{
    return _deletedObjects;
}

- (CPSet)lockedObjects
{
    return _lockedObjects;
}

- (id)copy
{
    var result = [[[self class] alloc] initWithInsertedObjects:_insertedObjects updatedObjects:_updatedObjects deletedObjects:_deletedObjects lockedObjects:_lockedObjects];

    [result setAffectedStores:[self affectedStores]];

    return result;
}

@end
