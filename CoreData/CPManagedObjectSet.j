/*
 * CPManagedObjectSet.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSManagedObjectSet.m.
 * Copyright (c) 2006-2009 Christopher J. W. Lloyd
 * Copyright (c) 2008 Dan Knapp
 *
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/CPSet.j>
@import <Foundation/CPException.j>

@import "CPManagedObjectSetEnumerator.j"

@class CPManagedObject
@class CPManagedObjectContext

/* A set of a context's objects, kept as their IDs: either a snapshot of a
   set of IDs, or - made with an owner and a key - a live view of a to-many
   relationship, which reads the owner's value at every access and routes
   its mutations through the owner's setter. */
@implementation CPManagedObjectSet : CPMutableSet
{
    CPManagedObjectContext _context;
    CPManagedObject        _owner;
    CPString               _key;
    CPSet                  _set;
}

- (id)initWithManagedObjectContext:(CPManagedObjectContext)context set:(CPSet)set
{
    _context = context;
    _owner = nil;
    _key = nil;
    _set = set;

    return self;
}

- (id)initWithManagedObject:(CPManagedObject)owner key:(CPString)key
{
    _context = [owner managedObjectContext];
    _owner = owner;
    _key = [key copy];
    _set = nil;

    return self;
}

/* Current membership as object IDs.  A live view reads the owner's
   primitive value on every access, so the set tracks the relationship
   instead of freezing the state it was created with. */
- (CPSet)_memberIDs
{
    if (_owner != nil)
    {
        var value = [_owner primitiveValueForKey:_key];

        if (value == nil)
            return [CPSet set];

        /* Objects, not their IDs, inside a custom setter that stored them:
           -setValue:forKey: makes them IDs after, but an observer told of
           the change reads them before. */
        if ([[value anyObject] isKindOfClass:[CPManagedObject class]])
        {
            var memberIDs = [CPMutableSet set],
                members = [value allObjects];

            for (var index = 0; index < members.length; index++)
                [memberIDs addObject:[members[index] objectID]];

            return memberIDs;
        }

        return value;
    }

    return _set;
}

- (CPUInteger)count
{
    return [[self _memberIDs] count];
}

- (id)member:(id)object
{
    if (![object respondsToSelector:@selector(objectID)])
        return nil;

    var memberID = [[self _memberIDs] member:[object objectID]];

    return (memberID == nil) ? nil : [_context objectWithID:memberID];
}

- (CPEnumerator)objectEnumerator
{
    var state = [[self _memberIDs] objectEnumerator];

    if (state == nil)
        return nil;

    return [[CPManagedObjectSetEnumerator alloc] initWithManagedObjectContext:_context objectEnumerator:state];
}

/* Mutations route through the owner's setter - the same path as
   -setValue:forKey: - so change tracking, undo capture and inverse
   maintenance all apply.  Membership is rebuilt from the live view
   because the setter replaces the primitive collection wholesale. */
- (CPMutableSet)_memberObjectsAfterRemoving:(id)removed adding:(id)added
{
    var removedID = [removed objectID],
        members = [CPMutableSet set],
        memberIDs = [[self _memberIDs] allObjects];

    for (var index = 0; index < memberIDs.length; index++)
    {
        if (removedID != nil && [memberIDs[index] isEqual:removedID])
            continue;

        [members addObject:[_context objectWithID:memberIDs[index]]];
    }

    if (added != nil)
        [members addObject:added];

    return members;
}

- (void)addObject:(id)object
{
    if (_owner == nil)
        [CPException raise:CPInternalInconsistencyException format:@"-[CPManagedObjectSet addObject:]: this set is an immutable snapshot"];

    if ([[self _memberIDs] member:[object objectID]] != nil)
        return;

    [_owner _setModeledValue:[self _memberObjectsAfterRemoving:nil adding:object] forKey:_key];
}

- (void)removeObject:(id)object
{
    if (_owner == nil)
        [CPException raise:CPInternalInconsistencyException format:@"-[CPManagedObjectSet removeObject:]: this set is an immutable snapshot"];

    if ([[self _memberIDs] member:[object objectID]] == nil)
        return;

    [_owner _setModeledValue:[self _memberObjectsAfterRemoving:object adding:nil] forKey:_key];
}

/* A plain set of the members: a copy made as the class's own would be a
   view with no owner. */
- (id)copy
{
    return [CPMutableSet setWithArray:[self allObjects]];
}

/* A set made of this one and more is a plain set, as NSSet's is: Cappuccino
   makes one of the receiver's class, which is a view of a relationship and
   cannot be made of objects alone. */
- (id)setByAddingObject:(id)anObject
{
    return [CPSet setWithArray:[[self allObjects] arrayByAddingObject:anObject]];
}

- (id)setByAddingObjectsFromSet:(CPSet)aSet
{
    return [self setByAddingObjectsFromArray:[aSet allObjects]];
}

- (id)setByAddingObjectsFromArray:(CPArray)anArray
{
    return [CPSet setWithArray:[[self allObjects] arrayByAddingObjectsFromArray:anArray]];
}

@end
