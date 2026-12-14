/*
 * CPPersistentHistoryChange.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSPersistentHistoryChange.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CPManagedObjectID.j"
@import "CPAttributeDescription.j"
@import "CPEntityDescription.j"
@import "CPFetchRequest.j"

CPPersistentHistoryChangeTypeInsert = 0;
CPPersistentHistoryChangeTypeUpdate = 1;
CPPersistentHistoryChangeTypeDelete = 2;

/* Shared by the two synthetic history entities. */
function CDHistoryEntityAttribute(/* CPString */ name, /* int */ type)
{
    var attribute = [[CPAttributeDescription alloc] init];

    [attribute setName:name];
    [attribute setAttributeType:type];
    [attribute setOptional:YES];

    return attribute;
}

var CDHistoryChangeEntity = nil;

/* One insertion, update or deletion as the store recorded it.
   updatedProperties (updates only) names what changed; tombstone
   (deletions only) carries the last values of attributes marked
   preservesValueInHistoryOnDeletion, keyed by attribute name. */
@implementation CPPersistentHistoryChange : CPObject
{
    int                           _changeID;
    int                           _changeType;
    CPManagedObjectID             _changedObjectID;
    CPDictionary                  _tombstone;
    CPSet                         _updatedProperties;
    CPPersistentHistoryTransaction _transaction;
}

/* A synthetic entity (named "Change") describing one history change,
   for building the fetch request that CPPersistentHistoryChangeRequest's
   fetchHistoryWithFetchRequest: filters by (predicates may use the
   accessor names below, e.g. changedObjectID == %@).  The entity is
   not part of the application's model.

   The property names mirror the accessors, so a predicate built
   against this entity evaluates directly against
   CPPersistentHistoryChange instances through KVC. */
+ (CPEntityDescription)entityDescription
{
    if (CDHistoryChangeEntity == nil)
    {
        CDHistoryChangeEntity = [[CPEntityDescription alloc] init];
        [CDHistoryChangeEntity setName:@"Change"];   /* matches Apple's "Transaction" naming */
        [CDHistoryChangeEntity setProperties:[
            CDHistoryEntityAttribute(@"changeID", CPInteger64AttributeType),
            CDHistoryEntityAttribute(@"changeType", CPInteger64AttributeType),
            CDHistoryEntityAttribute(@"changedObjectID", CPUndefinedAttributeType)]];
    }

    return CDHistoryChangeEntity;
}

+ (CPEntityDescription)entityDescriptionWithContext:(CPManagedObjectContext)context
{
    return [self entityDescription];
}

/* A fetch request preconfigured with that entity. */
+ (CPFetchRequest)fetchRequest
{
    var request = [[CPFetchRequest alloc] init];

    [request setEntity:[self entityDescription]];

    return request;
}

- (int)changeID
{
    return _changeID;
}

- (int)changeType
{
    return _changeType;
}

- (CPManagedObjectID)changedObjectID
{
    return _changedObjectID;
}

- (CPDictionary)tombstone
{
    return _tombstone;
}

- (CPSet)updatedProperties
{
    return _updatedProperties;
}

- (CPPersistentHistoryTransaction)transaction
{
    return _transaction;
}

- (id)copy
{
    return self;   /* immutable */
}

- (CPString)description
{
    var type;

    switch (_changeType)
    {
        case CPPersistentHistoryChangeTypeInsert: type = @"insert"; break;
        case CPPersistentHistoryChangeTypeUpdate: type = @"update"; break;
        case CPPersistentHistoryChangeTypeDelete: type = @"delete"; break;
        default: type = @"?"; break;
    }

    return [CPString stringWithFormat:@"<%@: changeID=%d %@ %@>", CPStringFromClass([self class]), _changeID, type, [[_changedObjectID URIRepresentation] absoluteString]];
}

@end

@implementation CPPersistentHistoryChange (CDPrivate)

/* --- Building a change (a FreeCoreData addition) --------------------

   A store outside the framework has to hand these back when it answers a
   history request, and Apple publishes no way to make one. */
+ (id)changeWithID:(int)changeID type:(int)type objectID:(CPManagedObjectID)objectID updatedProperties:(CPSet)updatedProperties tombstone:(CPDictionary)tombstone
{
    return [[self alloc] _initWithChangeID:changeID type:type objectID:objectID updatedProperties:updatedProperties tombstone:tombstone];
}

/* A tombstone as a store keeps it: the values, by attribute name, as a
   keyed archive, so that what a property list cannot hold (a UUID, a URL,
   a decimal) comes back as it was; nil for none. And back. */
+ (CPData)tombstoneDataWithValues:(CPDictionary)values
{
    if (![values count])
        return nil;

    return [CPKeyedArchiver archivedDataWithRootObject:values];
}

+ (CPDictionary)tombstoneWithData:(CPData)data
{
    if (![data length])
        return nil;

    var values = nil;

    try
    {
        values = [CPKeyedUnarchiver unarchiveObjectWithData:data];
    }
    catch (exception)
    {
        values = nil;
    }

    return [values isKindOfClass:[CPDictionary class]] ? values : nil;
}

- (id)_initWithChangeID:(int)changeID type:(int)type objectID:(CPManagedObjectID)objectID updatedProperties:(CPSet)updatedProperties tombstone:(CPDictionary)tombstone
{
    if (self = [super init])
    {
        _changeID = changeID;
        _changeType = type;
        _changedObjectID = objectID;
        _updatedProperties = [updatedProperties copy];
        _tombstone = [tombstone copy];
        _transaction = nil;
    }

    return self;
}

/* Back-pointer set by the owning transaction. */
- (void)_setTransaction:(CPPersistentHistoryTransaction)transaction
{
    _transaction = transaction;
}

@end
