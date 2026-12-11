/*
 * CPPersistentStoreRequest.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSPersistentStoreRequest.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

CPFetchRequestType             = 1;
CPSaveRequestType              = 2;
CPBatchInsertRequestType       = 5;
CPBatchUpdateRequestType       = 6;
CPBatchDeleteRequestType       = 7;
CPPersistentHistoryRequestType = 9;   /* not public on Apple */

/* Abstract base class for requests handed to persistent stores.
   CPFetchRequest and CPSaveChangesRequest are the concrete subclasses. */
@implementation CPPersistentStoreRequest : CPObject
{
    CPArray _affectedStores;
}

- (int)requestType
{
    return CPFetchRequestType;
}

- (CPArray)affectedStores
{
    return _affectedStores;
}

- (void)setAffectedStores:(CPArray)stores
{
    _affectedStores = [stores copy];
}

- (id)copy
{
    var result = [[[self class] alloc] init];

    [result setAffectedStores:_affectedStores];

    return result;
}

@end
