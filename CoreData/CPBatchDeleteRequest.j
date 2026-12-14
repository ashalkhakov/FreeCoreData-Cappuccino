/*
 * CPBatchDeleteRequest.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSBatchDeleteRequest.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CPPersistentStoreRequest.j"
@import "CPPersistentStoreResult.j"
@import "CPFetchRequest.j"
@import "CPManagedObjectID.j"

/* Deletes the rows a fetch request matches, or those of the given
   object IDs, directly in a persistent store, bypassing contexts: no
   delete rule runs, and loaded contexts are not told. */
@implementation CPBatchDeleteRequest : CPPersistentStoreRequest
{
    CPFetchRequest _fetchRequest;
    CPArray        _objectIDs;
    int            _resultType;
}

- (id)initWithFetchRequest:(CPFetchRequest)fetch
{
    if (self = [super init])
    {
        _fetchRequest = [fetch copy];
        _resultType = CPBatchDeleteResultTypeStatusOnly;
    }

    return self;
}

- (id)initWithObjectIDs:(CPArray)objects
{
    if (self = [super init])
    {
        _objectIDs = [objects copy];
        _resultType = CPBatchDeleteResultTypeStatusOnly;

        /* Mirror Apple's shape: an ID-based request still exposes a fetch
           request (entity of the first ID, SELF IN the IDs). */
        if ([objects count] > 0)
        {
            var fetch = [[CPFetchRequest alloc] init];

            [fetch setEntity:[[objects objectAtIndex:0] entity]];
            [fetch setPredicate:[CPPredicate predicateWithFormat:@"SELF IN %@", objects]];
            _fetchRequest = [fetch copy];
        }
    }

    return self;
}

- (int)requestType
{
    return CPBatchDeleteRequestType;
}

- (CPFetchRequest)fetchRequest
{
    return _fetchRequest;
}

- (int)resultType
{
    return _resultType;
}

- (void)setResultType:(int)resultType
{
    _resultType = resultType;
}

- (id)copy
{
    var result = [super copy];

    result._fetchRequest = [_fetchRequest copy];
    result._objectIDs = [_objectIDs copy];
    result._resultType = _resultType;

    return result;
}

@end

@implementation CPBatchDeleteRequest (CDPrivate)

/* The explicit ID list a request created with initWithObjectIDs:
   carries; nil for fetch-request-based deletes.  The store prefers
   this over the synthesized SELF IN fetch predicate. */
- (CPArray)_objectIDsToDelete
{
    return _objectIDs;
}

@end
