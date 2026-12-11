/*
 * CPMergePolicy.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSMergePolicy.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 *
 * MIT licence: see LICENSE.
 */

@import <Foundation/CPObject.j>
@import <Foundation/CPDictionary.j>

@class CPManagedObject

CPErrorMergePolicyType = 0x00;
CPMergeByPropertyStoreTrumpMergePolicyType = 0x01;
CPMergeByPropertyObjectTrumpMergePolicyType = 0x02;
CPOverwriteMergePolicyType = 0x03;
CPRollbackMergePolicyType = 0x04;

/* Describes an optimistic-locking conflict. For a conflict between a
   context and the coordinator's row cache: objectSnapshot holds the
   committed values the context last read, cachedSnapshot holds the newer
   row cache values, and persistedSnapshot is nil. */
@implementation CPMergeConflict : CPObject
{
    CPManagedObject _sourceObject;
    CPDictionary    _objectSnapshot;
    CPDictionary    _cachedSnapshot;
    CPDictionary    _persistedSnapshot;
    int             _newVersionNumber;
    int             _oldVersionNumber;
}

- (id)initWithSource:(CPManagedObject)sourceObject newVersion:(int)newVersion oldVersion:(int)oldVersion cachedSnapshot:(CPDictionary)cachedSnapshot persistedSnapshot:(CPDictionary)persistedSnapshot
{
    if (self = [super init])
    {
        _sourceObject = sourceObject;
        _newVersionNumber = newVersion;
        _oldVersionNumber = oldVersion;
        _cachedSnapshot = [cachedSnapshot copy];
        _persistedSnapshot = [persistedSnapshot copy];
        _objectSnapshot = nil;
    }

    return self;
}

- (CPManagedObject)sourceObject
{
    return _sourceObject;
}

- (CPDictionary)objectSnapshot
{
    return _objectSnapshot;
}

- (void)_setObjectSnapshot:(CPDictionary)snapshot
{
    _objectSnapshot = [snapshot copy];
}

- (CPDictionary)cachedSnapshot
{
    return _cachedSnapshot;
}

- (CPDictionary)persistedSnapshot
{
    return _persistedSnapshot;
}

- (int)newVersionNumber
{
    return _newVersionNumber;
}

- (int)oldVersionNumber
{
    return _oldVersionNumber;
}

@end

@implementation CPMergePolicy : CPObject
{
    int _mergeType;
}

- (id)initWithMergeType:(int)type
{
    if (self = [super init])
        _mergeType = type;

    return self;
}

- (int)mergeType
{
    return _mergeType;
}

/* Subclass hook; the built-in policies are resolved by
   CPManagedObjectContext during -save:. */
- (BOOL)resolveConflicts:(CPArray)list error:(@ref)error
{
    return YES;
}

@end

/* Default: causes a save to fail if there are any merge conflicts. */
CPErrorMergePolicy = [[CPMergePolicy alloc] initWithMergeType:CPErrorMergePolicyType];
/* Merges conflicts property-by-property, external (persisted) changes
   trump in-memory changes. */
CPMergeByPropertyStoreTrumpMergePolicy = [[CPMergePolicy alloc] initWithMergeType:CPMergeByPropertyStoreTrumpMergePolicyType];
/* Merges conflicts property-by-property, in-memory changes trump
   external (persisted) changes. */
CPMergeByPropertyObjectTrumpMergePolicy = [[CPMergePolicy alloc] initWithMergeType:CPMergeByPropertyObjectTrumpMergePolicyType];
/* Saves the entire in-memory object over the persisted version. */
CPOverwriteMergePolicy = [[CPMergePolicy alloc] initWithMergeType:CPOverwriteMergePolicyType];
/* Discards in-memory state and keeps the persisted version. */
CPRollbackMergePolicy = [[CPMergePolicy alloc] initWithMergeType:CPRollbackMergePolicyType];
