/*
 * CPBatchUpdateRequest.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSBatchUpdateRequest.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CPPersistentStoreRequest.j"
@import "CPPersistentStoreResult.j"
@import "CPEntityDescription.j"

/* Updates rows matching a predicate directly in a persistent store,
   bypassing contexts (no validation, no materialized objects, loaded
   contexts stay stale until refreshed or merged).  propertiesToUpdate
   maps attribute names to the new values, given as constants or constant
   CPExpressions. */
@implementation CPBatchUpdateRequest : CPPersistentStoreRequest
{
    CPString            _entityName;
    CPEntityDescription _entity;
    CPPredicate         _predicate;
    BOOL                _includesSubentities;
    CPDictionary        _propertiesToUpdate;
    int                 _resultType;
}

+ (id)batchUpdateRequestWithEntityName:(CPString)entityName
{
    return [[self alloc] initWithEntityName:entityName];
}

- (id)initWithEntityName:(CPString)entityName
{
    if (self = [super init])
    {
        _entityName = [entityName copy];
        _includesSubentities = YES;
        _resultType = CPStatusOnlyResultType;
    }

    return self;
}

- (id)initWithEntity:(CPEntityDescription)entity
{
    if (self = [self initWithEntityName:[entity name]])
        _entity = entity;

    return self;
}

- (int)requestType
{
    return CPBatchUpdateRequestType;
}

- (CPString)entityName
{
    return _entityName;
}

- (CPEntityDescription)entity
{
    return _entity;
}

- (CPPredicate)predicate
{
    return _predicate;
}

- (void)setPredicate:(CPPredicate)predicate
{
    _predicate = predicate;
}

- (BOOL)includesSubentities
{
    return _includesSubentities;
}

- (void)setIncludesSubentities:(BOOL)flag
{
    _includesSubentities = flag;
}

- (CPDictionary)propertiesToUpdate
{
    return _propertiesToUpdate;
}

- (void)setPropertiesToUpdate:(CPDictionary)properties
{
    _propertiesToUpdate = [properties copy];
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

    result._entityName = [_entityName copy];
    result._entity = _entity;
    result._predicate = _predicate;
    result._includesSubentities = _includesSubentities;
    result._propertiesToUpdate = [_propertiesToUpdate copy];
    result._resultType = _resultType;

    return result;
}

@end
