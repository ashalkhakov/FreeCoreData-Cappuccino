/*
 * CPOrderedSet.j
 * FreeCoreData for Cappuccino
 *
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 *
 * MIT licence: see LICENSE.
 */

@import <Foundation/CPObject.j>
@import <Foundation/CPArray.j>
@import <Foundation/CPSet.j>
@import <Foundation/CPEnumerator.j>
@import <Foundation/CPException.j>

/*!
    An ordered collection of distinct objects, which Cappuccino's
    Foundation lacks: what an ordered to-many relationship's value is. Only
    what FreeCoreData uses of NSOrderedSet is here.

    Everything is written over -count, -objectAtIndex: and -indexOfObject:
    (and, for the mutable one, -insertObject:atIndex:,
    -removeObjectAtIndex: and -replaceObjectAtIndex:withObject:), so a
    subclass with storage of its own overrides those.
*/
@implementation CPOrderedSet : CPObject
{
    CPArray _objects;
}

+ (id)orderedSet
{
    return [[self alloc] init];
}

+ (id)orderedSetWithArray:(CPArray)anArray
{
    return [[self alloc] initWithArray:anArray];
}

+ (id)orderedSetWithObject:(id)anObject
{
    return [[self alloc] initWithArray:[anObject]];
}

+ (id)orderedSetWithObjects:(id)anObject, ...
{
    var objects = [];

    for (var index = 2; index < arguments.length && arguments[index] != nil; index++)
        objects.push(arguments[index]);

    return [[self alloc] initWithArray:objects];
}

+ (id)orderedSetWithOrderedSet:(CPOrderedSet)anOrderedSet
{
    return [[self alloc] initWithArray:[anOrderedSet array]];
}

- (id)init
{
    return [self initWithArray:nil];
}

- (id)initWithArray:(CPArray)anArray
{
    if (self = [super init])
    {
        _objects = [];

        var count = [anArray count] || 0;

        for (var index = 0; index < count; index++)
            if (![_objects containsObject:anArray[index]])
                _objects.push(anArray[index]);
    }

    return self;
}

- (CPUInteger)count
{
    return _objects.length;
}

- (id)objectAtIndex:(CPUInteger)anIndex
{
    if (anIndex >= _objects.length || anIndex < 0)
        [CPException raise:CPRangeException format:@"-[CPOrderedSet objectAtIndex:]: index (%d) beyond bounds (%d)", anIndex, _objects.length];

    return _objects[anIndex];
}

- (CPUInteger)indexOfObject:(id)anObject
{
    return [_objects indexOfObject:anObject];
}

- (BOOL)containsObject:(id)anObject
{
    return [self indexOfObject:anObject] !== CPNotFound;
}

- (id)firstObject
{
    return [self count] ? [self objectAtIndex:0] : nil;
}

- (id)lastObject
{
    var count = [self count];

    return count ? [self objectAtIndex:count - 1] : nil;
}

/*! The members in order, in an array of its own. */
- (CPArray)array
{
    var array = [],
        count = [self count];

    for (var index = 0; index < count; index++)
        array.push([self objectAtIndex:index]);

    return array;
}

- (CPArray)allObjects
{
    return [self array];
}

- (CPSet)set
{
    return [CPSet setWithArray:[self array]];
}

- (CPEnumerator)objectEnumerator
{
    return [[self array] objectEnumerator];
}

- (CPEnumerator)reverseObjectEnumerator
{
    return [[self array] reverseObjectEnumerator];
}

- (CPOrderedSet)reversedOrderedSet
{
    return [CPOrderedSet orderedSetWithArray:[self array].slice().reverse()];
}

- (BOOL)isEqualToOrderedSet:(CPOrderedSet)other
{
    return [[self array] isEqualToArray:[other array]];
}

- (BOOL)isEqual:(id)other
{
    return self === other || ([other isKindOfClass:[CPOrderedSet class]] && [self isEqualToOrderedSet:other]);
}

- (id)copy
{
    return [[CPOrderedSet alloc] initWithArray:[self array]];
}

- (id)mutableCopy
{
    return [[CPMutableOrderedSet alloc] initWithArray:[self array]];
}

- (id)valueForKey:(CPString)aKey
{
    return [[self array] valueForKey:aKey];
}

- (CPString)description
{
    return @"{(" + [[self array] componentsJoinedByString:@", "] + @")}";
}

@end

@implementation CPMutableOrderedSet : CPOrderedSet

- (void)insertObject:(id)anObject atIndex:(CPUInteger)anIndex
{
    if ([_objects containsObject:anObject])
        return;

    _objects.splice(anIndex, 0, anObject);
}

- (void)removeObjectAtIndex:(CPUInteger)anIndex
{
    _objects.splice(anIndex, 1);
}

- (void)replaceObjectAtIndex:(CPUInteger)anIndex withObject:(id)anObject
{
    _objects[anIndex] = anObject;
}

- (void)addObject:(id)anObject
{
    if (![self containsObject:anObject])
        [self insertObject:anObject atIndex:[self count]];
}

- (void)addObjectsFromArray:(CPArray)anArray
{
    var count = [anArray count] || 0;

    for (var index = 0; index < count; index++)
        [self addObject:anArray[index]];
}

- (void)removeObject:(id)anObject
{
    var index = [self indexOfObject:anObject];

    if (index !== CPNotFound)
        [self removeObjectAtIndex:index];
}

- (void)removeAllObjects
{
    while ([self count])
        [self removeObjectAtIndex:[self count] - 1];
}

@end
