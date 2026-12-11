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
/* What tells a member: a string or a number is its value, an object its
   UID, as in a CPSet - equal objects of a value class answer one UID. */
var memberKey = function(anObject)
{
    if (typeof anObject === "string")
        return "s" + anObject;

    if (typeof anObject === "number" || typeof anObject === "boolean")
        return "n" + anObject;

    return "o" + [anObject UID];
};

@implementation CPOrderedSet : CPObject
{
    CPArray _objects;
    Map     _members;   /* by memberKey, so that asking for one is not a search; nil in a subclass with storage of its own */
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
        _members = new Map();

        var count = [anArray count] || 0;

        for (var index = 0; index < count; index++)
        {
            var key = memberKey(anArray[index]);

            if (!_members.has(key))
            {
                _members.set(key, anArray[index]);
                _objects.push(anArray[index]);
            }
        }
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
    if (anObject == nil || !_members.has(memberKey(anObject)))
        return CPNotFound;

    return [_objects indexOfObject:anObject];
}

- (BOOL)containsObject:(id)anObject
{
    if (_members != nil)
        return anObject != nil && _members.has(memberKey(anObject));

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
    var key = memberKey(anObject);

    if (_members.has(key))
        return;

    _members.set(key, anObject);
    _objects.splice(anIndex, 0, anObject);
}

- (void)removeObjectAtIndex:(CPUInteger)anIndex
{
    _members.delete(memberKey(_objects[anIndex]));
    _objects.splice(anIndex, 1);
}

- (void)replaceObjectAtIndex:(CPUInteger)anIndex withObject:(id)anObject
{
    _members.delete(memberKey(_objects[anIndex]));
    _members.set(memberKey(anObject), anObject);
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
