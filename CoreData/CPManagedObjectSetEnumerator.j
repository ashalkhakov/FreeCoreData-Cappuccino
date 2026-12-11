/*
 * CPManagedObjectSetEnumerator.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSManagedObjectSetEnumerator.m.
 * Copyright (c) 2006-2009 Christopher J. W. Lloyd
 * Copyright (c) 2008 Dan Knapp
 *
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/CPEnumerator.j>

@class CPManagedObjectContext

@implementation CPManagedObjectSetEnumerator : CPEnumerator
{
    CPManagedObjectContext _context;
    CPEnumerator           _enumerator;
}

- (id)initWithManagedObjectContext:(CPManagedObjectContext)context objectEnumerator:(CPEnumerator)enumerator
{
    if (self = [super init])
    {
        _context = context;
        _enumerator = enumerator;
    }

    return self;
}

- (id)nextObject
{
    var objectID = [_enumerator nextObject];

    if (objectID == nil)
        return nil;

    return [_context objectWithID:objectID];
}

@end
