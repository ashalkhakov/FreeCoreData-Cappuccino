/*
 * CPAtomicStoreCacheNode.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSAtomicStoreCacheNode.m.
 * Copyright (c) 2008 Dan Knapp
 * Portions Copyright (c) Christopher J. W. Lloyd / Cocotron Project (https://github.com/cjwl/cocotron)
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@class CPManagedObjectID

@implementation CPAtomicStoreCacheNode : CPObject
{
    CPManagedObjectID   _objectID;
    CPMutableDictionary _propertyCache;
}

- (id)initWithObjectID:(CPManagedObjectID)objectID
{
    if (self = [super init])
    {
        _objectID = [objectID copy];
        _propertyCache = nil;
    }

    return self;
}

/* A node is known by its object ID, as it is by -hash on FreeCoreData. */
- (CPString)UID
{
    return @"CPAtomicStoreCacheNode\x1f" + [_objectID UID];
}

- (BOOL)isEqual:(id)other
{
    if (self === other)
        return YES;
    if (![other isKindOfClass:[CPAtomicStoreCacheNode class]])
        return NO;

    return [_objectID isEqual:[other objectID]];
}

- (CPManagedObjectID)objectID
{
    return _objectID;
}

- (CPMutableDictionary)propertyCache
{
    return _propertyCache;
}

- (void)setPropertyCache:(CPMutableDictionary)value
{
    _propertyCache = value;
}

- (void)setValue:(id)value forKey:(CPString)key
{
    if (_propertyCache == nil)
        _propertyCache = [[CPMutableDictionary alloc] init];

    if (value == nil)
        [_propertyCache removeObjectForKey:key];
    else
        [_propertyCache setObject:value forKey:key];
}

- (id)valueForKey:(CPString)key
{
    var value = [_propertyCache objectForKey:key];

    /* As on Apple, a node answers its entity, so a fetch can test an
       object's type: "entity IN %@", "head.entity == %@", SUBQUERY(staff,
       $s, $s.entity == %@).  No property can be named entity. */
    if (value == nil && [key isEqualToString:@"entity"])
        return [_objectID entity];

    return value;
}

@end
