/*
 * CPFetchIndexDescription.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSFetchIndexDescription.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CPFetchIndexElementDescription.j"

@class CPEntityDescription

/* A fetch index of an entity (Xcode's Fetch Index): named, made of
   CPFetchIndexElementDescriptions, and optionally partial - covering only
   the rows a predicate accepts.  A store that has a schema builds it when
   it creates one.  Indexes take no part in an entity's version hash, so
   adding or removing one never calls for a migration. */
@implementation CPFetchIndexDescription : CPObject
{
    CPString            _name;
    CPArray             _elements;
    CPEntityDescription _entity;
    CPPredicate         _partialIndexPredicate;
}

- (id)initWithName:(CPString)name elements:(CPArray)elements
{
    if (!(self = [super init]))
        return nil;

    _name = [name copy];
    [self setElements:elements];

    return self;
}

- (id)initWithCoder:(CPCoder)coder
{
    if (!(self = [super init]))
        return nil;

    _name = [[coder decodeObjectForKey:@"NSIndexName"] copy];
    _entity = [coder decodeObjectForKey:@"NSEntity"];
    [self setElements:[coder decodeObjectForKey:@"NSIndexElements"]];

    /* A predicate, or its format where an archiver kept only that. */
    var predicate = [coder decodeObjectForKey:@"NSPartialIndexPredicate"];

    if ([predicate isKindOfClass:[CPString class]])
        predicate = [CPPredicate predicateWithFormat:predicate];

    _partialIndexPredicate = predicate;

    return self;
}

- (void)encodeWithCoder:(CPCoder)coder
{
    [coder encodeObject:_name forKey:@"NSIndexName"];
    [coder encodeObject:(_elements != nil) ? _elements : [CPArray array] forKey:@"NSIndexElements"];
    [coder encodeConditionalObject:_entity forKey:@"NSEntity"];
    if (_partialIndexPredicate != nil)
        [coder encodeObject:_partialIndexPredicate forKey:@"NSPartialIndexPredicate"];
}

/* A copy has elements of its own, and the entity the original has. */
- (id)copy
{
    var elements = [CPMutableArray arrayWithCapacity:[_elements count]];

    for (var index = 0; index < [_elements count]; index++)
        [elements addObject:[_elements[index] copy]];

    var copy = [[[self class] alloc] initWithName:_name elements:elements];

    copy._partialIndexPredicate = [_partialIndexPredicate copy];
    copy._entity = _entity;

    return copy;
}

- (CPString)name
{
    return _name;
}

- (void)setName:(CPString)value
{
    _name = [value copy];
}

- (CPArray)elements
{
    return (_elements != nil) ? _elements : [CPArray array];
}

/* Setting the elements makes each one this index's. */
- (void)setElements:(CPArray)value
{
    var index;

    /* One index, one kind of index: a B-tree or an R-tree, never both. */
    for (index = 0; index < [value count]; index++)
        if ([value[index] collationType] != [value[0] collationType])
            [CPException raise:CPInvalidArgumentException format:@"Can't mix and match collation types."];

    value = [value copy];

    for (index = 0; index < [_elements count]; index++)
        if ([_elements[index] indexDescription] === self && ![value containsObjectIdenticalTo:_elements[index]])
            [_elements[index] _setIndexDescription:nil];

    for (index = 0; index < [value count]; index++)
        [value[index] _setIndexDescription:self];

    _elements = value;
}

/* Set by -[CPEntityDescription setIndexes:]. */
- (CPEntityDescription)entity
{
    return _entity;
}

- (void)_setEntity:(CPEntityDescription)entity
{
    _entity = entity;
}

- (CPPredicate)partialIndexPredicate
{
    return _partialIndexPredicate;
}

- (void)setPartialIndexPredicate:(CPPredicate)value
{
    _partialIndexPredicate = [value copy];
}

- (CPString)description
{
    var result = [CPString stringWithFormat:@"<CPFetchIndexDescription : (%@:%@, elements: %@", [_entity name], _name, [self elements]];

    if (_partialIndexPredicate != nil)
        result += [CPString stringWithFormat:@", predicate: %@", [_partialIndexPredicate predicateFormat]];

    return result + @")>";
}

@end
