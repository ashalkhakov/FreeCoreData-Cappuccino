/*
 * CDValueMap.j
 * FreeCoreData for Cappuccino
 *
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/CPObject.j>
@import <Foundation/CPArray.j>

/* What a key is known by: a string or a number by its value and kind, an
   object by its UID - which for a value class (CPManagedObjectID, CPUUID)
   is its value. */
function CDValueMapKey(aKey)
{
    var kind = typeof aKey;

    if (kind === "string")
        return "s" + aKey;

    if (kind === "number" || kind === "boolean")
        return "n" + aKey;

    return "o" + [aKey UID];
}

/*!
    A mutable dictionary whose keys may be anything, found by value. It is
    here where FreeCoreData has an NSDictionary or an NSMapTable keyed by
    an object ID, a reference object or a number: a CPDictionary's keys are
    strings, and a CPMapTable finds its keys by identity.
*/
@implementation CDValueMap : CPObject
{
    Map _entries;   /* CDValueMapKey(key) -> [key, object] */
}

+ (id)map
{
    return [[self alloc] init];
}

- (id)init
{
    if (self = [super init])
        _entries = new Map();

    return self;
}

- (id)objectForKey:(id)aKey
{
    if (aKey == nil)
        return nil;

    var entry = _entries.get(CDValueMapKey(aKey));

    return entry === undefined ? nil : entry[1];
}

- (void)setObject:(id)anObject forKey:(id)aKey
{
    _entries.set(CDValueMapKey(aKey), [aKey, anObject]);
}

- (void)removeObjectForKey:(id)aKey
{
    if (aKey != nil)
        _entries.delete(CDValueMapKey(aKey));
}

- (void)removeAllObjects
{
    _entries.clear();
}

- (int)count
{
    return _entries.size;
}

/*! The keys, in the order they were first set. */
- (CPArray)allKeys
{
    var keys = [];

    _entries.forEach(function(entry)
    {
        keys.push(entry[0]);
    });

    return keys;
}

- (CPArray)allValues
{
    var values = [];

    _entries.forEach(function(entry)
    {
        values.push(entry[1]);
    });

    return values;
}

- (id)copy
{
    var copy = [[[self class] alloc] init];

    _entries.forEach(function(entry, key)
    {
        copy._entries.set(key, [entry[0], entry[1]]);
    });

    return copy;
}

@end
