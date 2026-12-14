/*
 * CPBatchInsertRequest.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSBatchInsertRequest.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CPPersistentStoreRequest.j"
@import "CPPersistentStoreResult.j"
@import "CPEntityDescription.j"

/* Inserts rows directly into a persistent store, bypassing contexts:
   no CPManagedObjects are materialized, validation does not run, and
   loaded contexts are not told (use
   mergeChangesFromRemoteContextSave:intoContexts: afterwards).  Rows
   come from an array of attribute dictionaries, or from a handler - a
   function of a mutable dictionary - called once per row until it
   returns YES (the dictionary from the final, YES-returning call is not
   inserted).  Attributes absent from a dictionary take their model
   default values. */
@implementation CPBatchInsertRequest : CPPersistentStoreRequest
{
    CPString            _entityName;
    CPEntityDescription _entity;
    CPArray             _objectsToInsert;
    Function            _dictionaryHandler;
    int                 _resultType;
}

+ (id)batchInsertRequestWithEntityName:(CPString)entityName objects:(CPArray)dictionaries
{
    return [[self alloc] initWithEntityName:entityName objects:dictionaries];
}

- (id)initWithEntityName:(CPString)entityName objects:(CPArray)dictionaries
{
    if (self = [super init])
    {
        _entityName = [entityName copy];
        _objectsToInsert = [dictionaries copy];
        _resultType = CPBatchInsertRequestResultTypeStatusOnly;
    }

    return self;
}

- (id)initWithEntity:(CPEntityDescription)entity objects:(CPArray)dictionaries
{
    if (self = [self initWithEntityName:[entity name] objects:dictionaries])
        _entity = entity;

    return self;
}

- (id)initWithEntityName:(CPString)entityName dictionaryHandler:(Function)handler
{
    if (self = [super init])
    {
        _entityName = [entityName copy];
        _dictionaryHandler = handler;
        _resultType = CPBatchInsertRequestResultTypeStatusOnly;
    }

    return self;
}

- (id)initWithEntity:(CPEntityDescription)entity dictionaryHandler:(Function)handler
{
    if (self = [self initWithEntityName:[entity name] dictionaryHandler:handler])
        _entity = entity;

    return self;
}

- (int)requestType
{
    return CPBatchInsertRequestType;
}

- (CPString)entityName
{
    return _entityName;
}

- (CPEntityDescription)entity
{
    return _entity;
}

- (CPArray)objectsToInsert
{
    return _objectsToInsert;
}

- (void)setObjectsToInsert:(CPArray)dictionaries
{
    _objectsToInsert = [dictionaries copy];
}

- (Function)dictionaryHandler
{
    return _dictionaryHandler;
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
    result._objectsToInsert = [_objectsToInsert copy];
    result._dictionaryHandler = _dictionaryHandler;
    result._resultType = _resultType;

    return result;
}

@end
