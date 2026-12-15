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
@import "CPCompositeAttributeDescription.j"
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

/* Raises for a property with no name, for a composite attribute, and for
   an R-tree element on anything but an Integer 16, Integer 32 or Float
   attribute - as Apple's does. */
- (id)initWithProperty:(CPPropertyDescription)property collationType:(int)collationType
{
    if (!(self = [super init]))
        return nil;

    if (![[property name] length])
    {
        [CPException raise:CPInvalidArgumentException format:@"Can't create an index element with an unnamed property"];
        return nil;
    }

    if ([property isKindOfClass:[CPAttributeDescription class]] && [property attributeType] === CPCompositeAttributeType)
    {
        [CPException raise:CPInvalidArgumentException format:@"Can't create an index element with composite property"];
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
    {
        var properties = [[_indexDescription entity] propertiesByName],
            dot = (_propertyName != nil) ? _propertyName.indexOf(".") : -1;

        if (dot === -1)
            _property = [properties objectForKey:_propertyName];
        else
        {
            var composite = [properties objectForKey:_propertyName.substring(0, dot)];

            if ([composite isKindOfClass:[CPCompositeAttributeDescription class]])
                _property = elementAtKeyPath(composite, _propertyName);
        }
    }

    return _property;
}

/* A composite's element answers its key path (see CDCompositeElements). */
- (CPString)propertyName
{
    if (_propertyName != nil && _propertyName.indexOf(".") !== -1)
        return _propertyName;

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

/* FreeCoreData's own, not Apple's: an element of a composite attribute,
   indexed, named by its key path ("location.latitude"; the composite's
   name first, then an element's, nested ones too).  Apple's Core Data
   refuses a composite in an index, so a model with one is this port's
   alone (Apple's momc refuses it too).  An R-tree element may be a Double
   here as well, for a point's coordinates.  propertyName is the key path;
   property is the element.  Raises for a key path that names no element
   of the composite, or one that is itself a composite. */
@implementation CPFetchIndexElementDescription (CDCompositeElements)

+ (id)cd_indexElementWithKeyPath:(CPString)keyPath ofComposite:(CPCompositeAttributeDescription)composite collationType:(int)collationType
{
    var element = elementAtKeyPath(composite, keyPath);

    if (element == nil)
        [CPException raise:CPInvalidArgumentException format:@"%@ names no element of the composite %@", keyPath, [composite name]];

    if (collationType == CPFetchIndexElementTypeRTree && !propertyCanBeInAnRTree(element) &&
        [element attributeType] !== CPDoubleAttributeType)
        [CPException raise:CPInvalidArgumentException format:@"Invalid collation type (rtree indexes can only be created for numbers)."];

    var result = [[self alloc] init];

    result._property = element;
    result._propertyName = [keyPath copy];
    result._collationType = collationType;
    result._ascending = YES;

    return result;
}

@end

/* The element a key path names below a composite: "location.latitude"
   in location, nested composites walked; nil where there is none. */
function elementAtKeyPath(/* CPCompositeAttributeDescription */ composite, /* CPString */ keyPath)
{
    var components = [keyPath componentsSeparatedByString:@"."];

    if (components.length < 2 || components[0] !== [composite name])
        return nil;

    var found = composite;

    for (var index = 1; index < components.length; index++)
    {
        if (![found isKindOfClass:[CPCompositeAttributeDescription class]])
            return nil;

        var elements = [found elements] || [],
            next = nil;

        for (var each = 0; each < elements.length; each++)
            if ([elements[each] name] === components[index])
                next = elements[each];

        if (next == nil)
            return nil;

        found = next;
    }

    return [found isKindOfClass:[CPCompositeAttributeDescription class]] ? nil : found;
}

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
