/*
 * CPFetchIndexElementDescription.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSFetchIndexElementDescription.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CPAttributeDescription.j"
@import "CPExpressionDescription.j"

@class CPFetchIndexDescription

/* How an element is indexed: by its value (an ordinary B-tree index), or
   as a range in an R-tree, which answers "inside this region" queries.
   An R-tree element must be an Integer 16, Integer 32 or Float
   attribute.  No store here builds an R-tree index; the type is kept in
   the model. */
CPFetchIndexElementTypeBinary = 0;
CPFetchIndexElementTypeRTree  = 1;

/* One column of a fetch index: an attribute, a relationship (its foreign
   key), or a CPExpressionDescription, in ascending or descending order. */
@implementation CPFetchIndexElementDescription : CPObject
{
    CPPropertyDescription   _property;
    CPString                _propertyName;
    int                     _collationType;
    BOOL                    _ascending;
    CPFetchIndexDescription _indexDescription;
}

/* Raises for a property with no name, and for an R-tree element on
   anything but an Integer 16, Integer 32 or Float attribute. */
- (id)initWithProperty:(CPPropertyDescription)property collationType:(int)collationType
{
    if (!(self = [super init]))
        return nil;

    if ([[property name] length] == 0)
    {
        [CPException raise:CPInvalidArgumentException format:@"Can't create an index element with an unnamed property"];
        return nil;
    }

    if (collationType == CPFetchIndexElementTypeRTree && !propertyCanBeInAnRTree(property))
    {
        [CPException raise:CPInvalidArgumentException format:@"Invalid collation type (rtree indexes can only be created for floats or integers < 32 bit)."];
        return nil;
    }

    _property = property;
    _propertyName = [[property name] copy];
    _collationType = collationType;
    _ascending = YES;

    return self;
}

/* A property of the entity is archived by name and found again in the
   entity; an expression description belongs to no entity, so it is
   archived whole - Apple's NSIndexedProperty. */
- (id)initWithCoder:(CPCoder)coder
{
    if (!(self = [super init]))
        return nil;

    _propertyName = [[coder decodeObjectForKey:@"NSPropertyName"] copy];
    _property = [coder decodeObjectForKey:@"NSIndexedProperty"];
    _collationType = [coder decodeIntForKey:@"NSFetchIndexElementType"];
    _ascending = [coder containsValueForKey:@"NSAscending"] ? [coder decodeBoolForKey:@"NSAscending"] : YES;
    _indexDescription = [coder decodeObjectForKey:@"NSFetchIndexDescription"];

    return self;
}

- (void)encodeWithCoder:(CPCoder)coder
{
    [coder encodeObject:_propertyName forKey:@"NSPropertyName"];
    if ([_property isKindOfClass:[CPExpressionDescription class]])
        [coder encodeObject:_property forKey:@"NSIndexedProperty"];
    [coder encodeInt:_collationType forKey:@"NSFetchIndexElementType"];
    [coder encodeBool:_ascending forKey:@"NSAscending"];
    [coder encodeConditionalObject:_indexDescription forKey:@"NSFetchIndexDescription"];
}

- (id)copy
{
    var copy = [[[self class] alloc] init];

    copy._property = _property;
    copy._propertyName = [_propertyName copy];
    copy._collationType = _collationType;
    copy._ascending = _ascending;

    return copy;
}

/* Found by name once, then kept, so that a renamed property is still
   the one indexed. */
- (CPPropertyDescription)property
{
    if (_property == nil)
        _property = [[[_indexDescription entity] propertiesByName] objectForKey:_propertyName];

    return _property;
}

- (CPString)propertyName
{
    var name = [_property name];

    return (name != nil) ? name : _propertyName;
}

- (int)collationType
{
    return _collationType;
}

- (void)setCollationType:(int)value
{
    _collationType = value;
}

/* YES unless set otherwise. */
- (BOOL)isAscending
{
    return _ascending;
}

- (void)setAscending:(BOOL)value
{
    _ascending = value;
}

- (CPFetchIndexDescription)indexDescription
{
    return _indexDescription;
}

- (void)_setIndexDescription:(CPFetchIndexDescription)index
{
    _indexDescription = index;
}

- (CPString)description
{
    var modeled = ![[self property] isKindOfClass:[CPExpressionDescription class]];

    return [CPString stringWithFormat:@"<CPFetchIndexElementDescription : (%@ (%@), %d, %@)>",
        _propertyName, modeled ? @"modeled property" : @"expression", _collationType, _ascending ? @"ascending" : @"descending"];
}

@end

/* What an R-tree can index, as Apple's runtime and momc both have it. */
function propertyCanBeInAnRTree(/* CPPropertyDescription */ property)
{
    if (![property isKindOfClass:[CPAttributeDescription class]])
        return NO;

    switch ([property attributeType])
    {
        case CPInteger16AttributeType:
        case CPInteger32AttributeType:
        case CPFloatAttributeType:
            return YES;
        default:
            return NO;
    }
}
