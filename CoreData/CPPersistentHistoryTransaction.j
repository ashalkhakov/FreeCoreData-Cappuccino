/*
 * CPPersistentHistoryTransaction.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSPersistentHistoryTransaction.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CPAttributeDescription.j"
@import "CPEntityDescription.j"
@import "CPFetchRequest.j"
@import "CPPersistentHistoryToken.j"
@import "CPPersistentHistoryChange.j"

@global CPManagedObjectContextDidSaveObjectIDsNotification
@global CPInsertedObjectIDsKey
@global CPUpdatedObjectIDsKey
@global CPDeletedObjectIDsKey

var CDHistoryTransactionEntity = nil;

/* One recorded unit of change: a context save or a batch operation
   against a history-tracking store.  objectIDNotification wraps the
   changed object IDs in a notification that
   mergeChangesFromContextDidSaveNotification: understands, which is
   how history is replayed into a context. */
@implementation CPPersistentHistoryTransaction : CPObject
{
    int      _transactionNumber;
    CPDate   _timestamp;
    CPString _author;
    CPString _contextName;
    CPString _processID;
    CPString _bundleID;
    CPString _storeID;
    CPArray  _changes;
}

/* A synthetic entity (named "Transaction", as on Apple) describing a
   history transaction, for building the fetch request that
   CPPersistentHistoryChangeRequest's fetchHistoryWithFetchRequest:
   filters by.  Predicates may use the accessor names below (author,
   contextName, timestamp, transactionNumber, ...); the entity is not
   part of the application's model.

   The property names mirror the accessors, so a predicate built
   against this entity evaluates directly against
   CPPersistentHistoryTransaction instances through KVC. */
+ (CPEntityDescription)entityDescription
{
    if (CDHistoryTransactionEntity == nil)
    {
        CDHistoryTransactionEntity = [[CPEntityDescription alloc] init];
        [CDHistoryTransactionEntity setName:@"Transaction"];   /* Apple's name, verified on macOS */
        [CDHistoryTransactionEntity setProperties:[
            CDHistoryEntityAttribute(@"transactionNumber", CPInteger64AttributeType),
            CDHistoryEntityAttribute(@"timestamp", CPDateAttributeType),
            CDHistoryEntityAttribute(@"author", CPStringAttributeType),
            CDHistoryEntityAttribute(@"contextName", CPStringAttributeType),
            CDHistoryEntityAttribute(@"processID", CPStringAttributeType),
            CDHistoryEntityAttribute(@"bundleID", CPStringAttributeType),
            CDHistoryEntityAttribute(@"storeID", CPStringAttributeType)]];
    }

    return CDHistoryTransactionEntity;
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

- (int)transactionNumber
{
    return _transactionNumber;
}

- (CPDate)timestamp
{
    return _timestamp;
}

- (CPString)author
{
    return _author;
}

- (CPString)contextName
{
    return _contextName;
}

- (CPString)processID
{
    return _processID;
}

- (CPString)bundleID
{
    return _bundleID;
}

- (CPString)storeID
{
    return _storeID;
}

- (CPPersistentHistoryToken)token
{
    var positions = [CPDictionary dictionaryWithObject:_transactionNumber forKey:(_storeID != nil) ? _storeID : @""];

    return [[CPPersistentHistoryToken alloc] _initWithPositions:positions];
}

/* nil for a transactions-only fetch. */
- (CPArray)changes
{
    return _changes;
}

/* A notification shaped for
   -[CPManagedObjectContext mergeChangesFromContextDidSaveNotification:]:
   the changed object IDs of this transaction, grouped by change type
   under the *ObjectIDsKey userInfo keys. */
- (CPNotification)objectIDNotification
{
    var inserted = [CPMutableSet set],
        updated = [CPMutableSet set],
        deleted = [CPMutableSet set],
        userInfo = [CPMutableDictionary dictionary],
        count = [_changes count];

    for (var i = 0; i < count; i++)
    {
        var change = [_changes objectAtIndex:i];

        switch ([change changeType])
        {
            case CPPersistentHistoryChangeTypeInsert:
                [inserted addObject:[change changedObjectID]];
                break;
            case CPPersistentHistoryChangeTypeUpdate:
                [updated addObject:[change changedObjectID]];
                break;
            case CPPersistentHistoryChangeTypeDelete:
                [deleted addObject:[change changedObjectID]];
                break;
        }
    }

    if ([inserted count] > 0)
        [userInfo setObject:inserted forKey:CPInsertedObjectIDsKey];
    if ([updated count] > 0)
        [userInfo setObject:updated forKey:CPUpdatedObjectIDsKey];
    if ([deleted count] > 0)
        [userInfo setObject:deleted forKey:CPDeletedObjectIDsKey];

    return [CPNotification notificationWithName:CPManagedObjectContextDidSaveObjectIDsNotification object:nil userInfo:userInfo];
}

- (id)copy
{
    return self;   /* immutable */
}

- (CPString)description
{
    return [CPString stringWithFormat:@"<%@: #%d at %@ author=%@ context=%@ changes=%d>", CPStringFromClass([self class]), _transactionNumber, _timestamp, _author, _contextName, [_changes count] || 0];
}

@end

@implementation CPPersistentHistoryTransaction (CDPrivate)

/* --- Building a transaction (a FreeCoreData addition) ---------------

   The companion of +[CPPersistentHistoryChange changeWithID:...]: what a
   store answers a history fetch with.  The changes are given here rather
   than set afterwards, so that each one's -transaction back-pointer is
   wired up as it is adopted. */
+ (id)transactionWithNumber:(int)number timestamp:(CPDate)timestamp author:(CPString)author contextName:(CPString)contextName processID:(CPString)processID bundleID:(CPString)bundleID storeIdentifier:(CPString)storeIdentifier changes:(CPArray)changes
{
    return [[self alloc] _initWithNumber:number timestamp:timestamp author:author contextName:contextName processID:processID bundleID:bundleID storeID:storeIdentifier changes:changes];
}

- (id)_initWithNumber:(int)number timestamp:(CPDate)timestamp author:(CPString)author contextName:(CPString)contextName processID:(CPString)processID bundleID:(CPString)bundleID storeID:(CPString)storeID changes:(CPArray)changes
{
    if (self = [super init])
    {
        _transactionNumber = number;
        _timestamp = timestamp;
        _author = [author copy];
        _contextName = [contextName copy];
        _processID = [processID copy];
        _bundleID = [bundleID copy];
        _storeID = [storeID copy];
        _changes = nil;
        [self _setChanges:changes];
    }

    return self;
}

- (void)_setChanges:(CPArray)changes
{
    var count = [changes count];

    _changes = [changes copy];

    for (var i = 0; i < count; i++)
        [[_changes objectAtIndex:i] _setTransaction:self];
}

@end
