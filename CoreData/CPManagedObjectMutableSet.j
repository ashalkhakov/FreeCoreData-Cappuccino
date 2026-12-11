/*
 * CPManagedObjectMutableSet.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSManagedObjectMutableSet.m.
 * Copyright (c) 2006-2009 Christopher J. W. Lloyd
 * Copyright (c) 2008 Dan Knapp
 *
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/CPSet.j>

@class CPManagedObject

/* What -mutableSetValueForKey: hands out: every operation goes through
   the object's accessors (copy, mutate, set back). */
@implementation CPManagedObjectMutableSet : CPMutableSet
{
    CPManagedObject _object;
    CPString        _key;
}

- (id)initWithManagedObject:(CPManagedObject)object key:(CPString)key
{
    _object = object;
    _key = [key copy];

    return self;
}

- (CPUInteger)count
{
    return [[_object valueForKey:_key] count] || 0;
}

- (id)member:(id)object
{
    return [[_object valueForKey:_key] member:object];
}

/* FreeCoreData leaves this unimplemented; here the abstract set's own
   methods (-allObjects, -description) are written over it. */
- (CPEnumerator)objectEnumerator
{
    var value = [_object valueForKey:_key];

    return (value != nil) ? [value objectEnumerator] : [[] objectEnumerator];
}

- (void)addObject:(id)object
{
    var set = [CPMutableSet setWithArray:[[_object valueForKey:_key] allObjects] || []];

    [set addObject:object];
    [_object _setModeledValue:set forKey:_key];
}

- (void)removeObject:(id)object
{
    var set = [CPMutableSet setWithArray:[[_object valueForKey:_key] allObjects] || []];

    [set removeObject:object];
    [_object _setModeledValue:set forKey:_key];
}

- (id)copy
{
    return [CPMutableSet setWithArray:[self allObjects]];
}

@end
