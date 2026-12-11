/*
 * CPIncrementalStoreNode.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSIncrementalStoreNode.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@class CPManagedObjectID
@class CPPropertyDescription

/* A concrete class representing a single record (row) fetched from an
   incremental store.  Values are keyed by property name: attribute values
   are the attribute objects themselves, to-one relationship values are
   CPManagedObjectIDs.  To-many relationships are not stored in nodes; they
   are obtained via -[CPIncrementalStore newValueForRelationship:...]. */
@implementation CPIncrementalStoreNode : CPObject
{
    CPManagedObjectID _objectID;
    CPDictionary      _values;
    int               _version;
}

/* The values are a copy of what was given, a plain dictionary where
   FreeCoreData packs them (CDRowValues). */
- (id)initWithObjectID:(CPManagedObjectID)objectID withValues:(CPDictionary)values version:(int)version
{
    if (self = [super init])
    {
        _objectID = objectID;
        _values = [values copy];
        _version = version;
    }

    return self;
}

- (void)updateWithValues:(CPDictionary)values version:(int)version
{
    _values = [values copy];
    _version = version;
}

- (CPManagedObjectID)objectID
{
    return _objectID;
}

- (int)version
{
    return _version;
}

- (id)valueForPropertyDescription:(CPPropertyDescription)prop
{
    return [_values objectForKey:[prop name]];
}

@end
