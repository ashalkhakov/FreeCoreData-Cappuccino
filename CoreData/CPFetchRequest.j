/*
 * CPFetchRequest.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSFetchRequest.m.
 * Copyright (c) 2008 Dan Knapp
 * Portions Copyright (c) Christopher J. W. Lloyd / Cocotron Project (https://github.com/cjwl/cocotron)
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import "CPPersistentStoreRequest.j"
@import "CoreDataUtilities.j"

@class CPEntityDescription

CPManagedObjectResultType   = 0x00;
CPManagedObjectIDResultType = 0x01;
CPDictionaryResultType      = 0x02;
/* The fetch returns an array containing a single number holding the
   count of the matching objects, computed without materializing them
   where the store allows it. */
CPCountResultType           = 0x04;

@implementation CPFetchRequest : CPPersistentStoreRequest
{
    int                 _resultType;
    CPEntityDescription _entity;
    CPString            _entityName;
    CPPredicate         _predicate;
    CPArray             _sortDescriptors;
    int                 _fetchLimit;
    int                 _fetchBatchSize;
    int                 _fetchOffset;
    BOOL                _includesPendingChanges;
    BOOL                _includesPropertyValues;
    BOOL                _includesSubentities;
    BOOL                _returnsDistinctResults;
    BOOL                _returnsObjectsAsFaults;
    CPArray             _propertiesToFetch;
    CPArray             _relationshipKeyPathsForPrefetching;
    CPArray             _propertiesToGroupBy;
    CPPredicate         _havingPredicate;
    BOOL                _shouldRefreshRefetchedObjects;
}

+ (CPFetchRequest)fetchRequestWithEntityName:(CPString)entityName
{
    /* [self alloc], not [CPFetchRequest alloc], so subclasses get
       instances of themselves. */
    return [[self alloc] initWithEntityName:entityName];
}

- (id)init
{
    if (self = [super init])
    {
        _resultType = CPManagedObjectResultType;
        _entity = nil;
        _entityName = nil;
        _predicate = nil;
        _sortDescriptors = nil;
        _affectedStores = nil;
        _fetchLimit = 0;
        _fetchBatchSize = 0;
        _fetchOffset = 0;
        /* Apple's defaults. */
        _includesSubentities = YES;
        _includesPendingChanges = YES;
        _includesPropertyValues = YES;
        _returnsObjectsAsFaults = YES;
        _returnsDistinctResults = NO;
        _shouldRefreshRefetchedObjects = NO;
    }

    return self;
}

/* The entity is looked up by name in the coordinator's model when the
   request is executed, matching Apple; until then -entity raises
   CPObjectInaccessibleException (verified against Apple's CoreData). */
- (id)initWithEntityName:(CPString)entityName
{
    if (!(self = [self init]))
        return nil;

    /* Only the name is stored; the entity is resolved against the
       coordinator's model when the request is executed, matching Apple
       (no model is available here). */
    _entityName = [entityName copy];

    return self;
}

- (CPString)entityName
{
    return _entityName;
}

/* The resolved entity, or nil when the request was created with an
   entity name that has not been resolved yet.  Unlike -entity this
   never raises; it is what the framework itself uses to decide whether
   resolution is still needed. */
- (CPEntityDescription)_entityIfResolved
{
    return _entity;
}

/* Keyed archiving carries what a fetch request template needs: the
   entity rides along as an object reference, so unarchiving a model
   resolves a template's entity to the same CPEntityDescription
   instance the model owns. */
- (id)initWithCoder:(CPCoder)coder
{
    if (!(self = [self init]))
        return nil;

    _entity = [coder decodeObjectForKey:@"NSEntity"];
    _entityName = [[coder decodeObjectForKey:@"NSEntityName"] copy];
    _predicate = [coder decodeObjectForKey:@"NSPredicate"];
    _sortDescriptors = [coder decodeObjectForKey:@"NSSortDescriptors"];
    _fetchLimit = [coder decodeIntForKey:@"NSFetchLimit"];
    _fetchOffset = [coder decodeIntForKey:@"NSFetchOffset"];
    _resultType = [coder decodeIntForKey:@"NSResultType"];
    if ([coder containsValueForKey:@"NSIncludesSubentities"])
        _includesSubentities = [coder decodeBoolForKey:@"NSIncludesSubentities"];
    if ([coder containsValueForKey:@"NSIncludesPendingChanges"])
        _includesPendingChanges = [coder decodeBoolForKey:@"NSIncludesPendingChanges"];
    if ([coder containsValueForKey:@"NSIncludesPropertyValues"])
        _includesPropertyValues = [coder decodeBoolForKey:@"NSIncludesPropertyValues"];
    if ([coder containsValueForKey:@"NSReturnsObjectsAsFaults"])
        _returnsObjectsAsFaults = [coder decodeBoolForKey:@"NSReturnsObjectsAsFaults"];
    _returnsDistinctResults = [coder decodeBoolForKey:@"NSReturnsDistinctResults"];
    _propertiesToFetch = [coder decodeObjectForKey:@"NSPropertiesToFetch"];
    _relationshipKeyPathsForPrefetching = [coder decodeObjectForKey:@"NSRelationshipKeyPathsForPrefetching"];
    _propertiesToGroupBy = [coder decodeObjectForKey:@"NSPropertiesToGroupBy"];
    _havingPredicate = [coder decodeObjectForKey:@"NSHavingPredicate"];
    _shouldRefreshRefetchedObjects = [coder decodeBoolForKey:@"NSShouldRefreshRefetchedObjects"];

    return self;
}

- (void)encodeWithCoder:(CPCoder)coder
{
    if (_entity != nil)
        [coder encodeObject:_entity forKey:@"NSEntity"];
    if (_entityName != nil)
        [coder encodeObject:_entityName forKey:@"NSEntityName"];
    if (_predicate != nil)
        [coder encodeObject:_predicate forKey:@"NSPredicate"];
    if (_sortDescriptors != nil)
        [coder encodeObject:_sortDescriptors forKey:@"NSSortDescriptors"];
    [coder encodeInt:_fetchLimit forKey:@"NSFetchLimit"];
    [coder encodeInt:_fetchOffset forKey:@"NSFetchOffset"];
    [coder encodeInt:_resultType forKey:@"NSResultType"];
    [coder encodeBool:_includesSubentities forKey:@"NSIncludesSubentities"];
    [coder encodeBool:_includesPendingChanges forKey:@"NSIncludesPendingChanges"];
    [coder encodeBool:_includesPropertyValues forKey:@"NSIncludesPropertyValues"];
    [coder encodeBool:_returnsObjectsAsFaults forKey:@"NSReturnsObjectsAsFaults"];
    [coder encodeBool:_returnsDistinctResults forKey:@"NSReturnsDistinctResults"];
    if (_propertiesToFetch != nil)
        [coder encodeObject:_propertiesToFetch forKey:@"NSPropertiesToFetch"];
    if (_relationshipKeyPathsForPrefetching != nil)
        [coder encodeObject:_relationshipKeyPathsForPrefetching forKey:@"NSRelationshipKeyPathsForPrefetching"];
    if (_propertiesToGroupBy != nil)
        [coder encodeObject:_propertiesToGroupBy forKey:@"NSPropertiesToGroupBy"];
    if (_havingPredicate != nil)
        [coder encodeObject:_havingPredicate forKey:@"NSHavingPredicate"];
    [coder encodeBool:_shouldRefreshRefetchedObjects forKey:@"NSShouldRefreshRefetchedObjects"];
}

- (id)copy
{
    var result = [[[self class] alloc] init];

    result._resultType = _resultType;
    result._fetchLimit = _fetchLimit;
    result._fetchBatchSize = _fetchBatchSize;
    result._fetchOffset = _fetchOffset;
    result._includesPendingChanges = _includesPendingChanges;
    result._includesPropertyValues = _includesPropertyValues;
    result._includesSubentities = _includesSubentities;
    result._returnsDistinctResults = _returnsDistinctResults;
    result._returnsObjectsAsFaults = _returnsObjectsAsFaults;
    result._shouldRefreshRefetchedObjects = _shouldRefreshRefetchedObjects;
    result._entity = _entity;
    result._entityName = [_entityName copy];
    /* Shared, as Apple's copy shares it: predicates are immutable, and
       copying one copies its constants, which a managed object cannot be. */
    result._predicate = _predicate;
    result._sortDescriptors = [_sortDescriptors copy];
    result._affectedStores = [_affectedStores copy];
    result._propertiesToFetch = [_propertiesToFetch copy];
    result._relationshipKeyPathsForPrefetching = [_relationshipKeyPathsForPrefetching copy];
    result._propertiesToGroupBy = [_propertiesToGroupBy copy];
    result._havingPredicate = _havingPredicate;

    return result;
}

- (int)resultType
{
    return _resultType;
}

- (CPEntityDescription)entity
{
    /* Matching Apple (verified on macOS): a request created with an
       entity name raises until it has been used by a context. */
    if (_entity == nil && _entityName != nil)
        [CPException raise:CPObjectInaccessibleException
                    format:@"This fetch request (%@) was created with a string name (%@), and cannot respond to -entity until used by a CPManagedObjectContext", [self UID], _entityName];

    return _entity;
}

- (CPPredicate)predicate
{
    return _predicate;
}

- (CPArray)sortDescriptors
{
    return _sortDescriptors;
}

- (int)fetchLimit
{
    return _fetchLimit;
}

- (int)fetchBatchSize
{
    return _fetchBatchSize;
}

- (int)fetchOffset
{
    return _fetchOffset;
}

- (BOOL)includesPendingChanges
{
    return _includesPendingChanges;
}

- (BOOL)includesPropertyValues
{
    return _includesPropertyValues;
}

- (BOOL)includesSubentities
{
    return _includesSubentities;
}

- (BOOL)returnsDistinctResults
{
    return _returnsDistinctResults;
}

- (BOOL)returnsObjectsAsFaults
{
    return _returnsObjectsAsFaults;
}

- (CPArray)propertiesToFetch
{
    return _propertiesToFetch;
}

- (CPArray)relationshipKeyPathsForPrefetching
{
    return _relationshipKeyPathsForPrefetching;
}

- (CPArray)propertiesToGroupBy
{
    return _propertiesToGroupBy;
}

- (CPPredicate)havingPredicate
{
    return _havingPredicate;
}

- (BOOL)shouldRefreshRefetchedObjects
{
    return _shouldRefreshRefetchedObjects;
}

- (void)setResultType:(int)type
{
    _resultType = type;
    /* Apple: includesPendingChanges YES "is not supported" with
       NSDictionaryResultType - a dictionary request on macOS reads the
       flag as NO no matter what was set.  Mirror that in both setters so
       the outcome does not depend on the order they are called in. */
    if (type == CPDictionaryResultType)
        _includesPendingChanges = NO;
}

- (void)setEntity:(CPEntityDescription)value
{
    _entity = value;
}

- (void)setPredicate:(CPPredicate)value
{
    _predicate = value;
}

- (void)setSortDescriptors:(CPArray)value
{
    _sortDescriptors = [value copy];
}

- (void)setFetchLimit:(int)value
{
    _fetchLimit = value;
}

- (void)setFetchBatchSize:(int)value
{
    _fetchBatchSize = value;
}

- (void)setFetchOffset:(int)value
{
    _fetchOffset = value;
}

- (void)setIncludesPendingChanges:(BOOL)value
{
    /* see setResultType: - unsupported with dictionary results */
    if (value && _resultType == CPDictionaryResultType)
        value = NO;

    _includesPendingChanges = value;
}

- (void)setIncludesPropertyValues:(BOOL)value
{
    _includesPropertyValues = value;
}

- (void)setIncludesSubentities:(BOOL)value
{
    _includesSubentities = value;
}

- (void)setReturnsDistinctResults:(BOOL)value
{
    _returnsDistinctResults = value;
}

- (void)setReturnsObjectsAsFaults:(BOOL)value
{
    _returnsObjectsAsFaults = value;
}

- (void)setPropertiesToFetch:(CPArray)value
{
    _propertiesToFetch = [value copy];
}

- (void)setRelationshipKeyPathsForPrefetching:(CPArray)value
{
    _relationshipKeyPathsForPrefetching = [value copy];
}

- (void)setPropertiesToGroupBy:(CPArray)value
{
    _propertiesToGroupBy = [value copy];
}

- (void)setHavingPredicate:(CPPredicate)value
{
    _havingPredicate = value;
}

- (void)setShouldRefreshRefetchedObjects:(BOOL)value
{
    _shouldRefreshRefetchedObjects = value;
}

@end
