/*
 * CPPropertyMapping.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSPropertyMapping.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

/* Core Data's own class for a property mapping's transformations, named
   here only so that a mapping model written in Xcode - where the editor
   offers them - can be read.  Nothing migrates through them yet: the value
   expression is what fills a property. */
@implementation CPPropertyTransform : CPObject
{
    CPString     _propertyName;
    CPExpression _valueExpression;
    id           _prerequisiteTransform;
    BOOL         _replaceMissingValueOnly;
}

- (id)initWithCoder:(CPCoder)coder
{
    if (!(self = [super init]))
        return nil;

    if ([coder allowsKeyedCoding])
    {
        _propertyName = [[coder decodeObjectForKey:@"NSPropertyName"] copy];
        _valueExpression = [coder decodeObjectForKey:@"NSValueExpression"];
        _prerequisiteTransform = [coder decodeObjectForKey:@"NSPrerequisiteTransform"];
        _replaceMissingValueOnly = !![coder decodeBoolForKey:@"NSReplaceMissingValueOnly"];
    }

    return self;
}

- (void)encodeWithCoder:(CPCoder)coder
{
    if ([coder allowsKeyedCoding])
    {
        [coder encodeObject:_propertyName forKey:@"NSPropertyName"];
        [coder encodeObject:_valueExpression forKey:@"NSValueExpression"];
        [coder encodeObject:_prerequisiteTransform forKey:@"NSPrerequisiteTransform"];
        [coder encodeBool:_replaceMissingValueOnly forKey:@"NSReplaceMissingValueOnly"];
    }
}

- (CPString)description
{
    return [CPString stringWithFormat:@"<%@ %@ = %@>", [self className], _propertyName, _valueExpression];
}

@end

@implementation CPPropertyMapping : CPObject
{
    CPString     _name;
    CPExpression _valueExpression;
    CPDictionary _userInfo;
    CPArray      _propertyTransforms;
}

/* A property mapping names the destination property it fills, and may carry
   the transformations Xcode's editor offers.  Those are of a class of Core
   Data's own, which is here so that a model carrying them can be read; what
   fills the property is the value expression. */
- (id)initWithCoder:(CPCoder)coder
{
    if (!(self = [super init]))
        return nil;

    if (![coder allowsKeyedCoding])
    {
        [CPException raise:CPInvalidArgumentException format:@"%@ needs a keyed archive", [self className]];
        return nil;
    }

    _name = [[coder decodeObjectForKey:@"NSDestinationPropertyName"] copy];
    _valueExpression = [coder decodeObjectForKey:@"NSValueExpression"];
    _userInfo = [[coder decodeObjectForKey:@"NSUserInfo"] copy];
    _propertyTransforms = [[coder decodeObjectForKey:@"NSPropertyTransforms"] copy];

    return self;
}

- (void)encodeWithCoder:(CPCoder)coder
{
    if (![coder allowsKeyedCoding])
    {
        [CPException raise:CPInvalidArgumentException format:@"%@ needs a keyed archive", [self className]];
        return;
    }

    [coder encodeObject:_name forKey:@"NSDestinationPropertyName"];
    [coder encodeObject:_valueExpression forKey:@"NSValueExpression"];
    [coder encodeObject:_userInfo forKey:@"NSUserInfo"];
    [coder encodeObject:_propertyTransforms forKey:@"NSPropertyTransforms"];
}

- (CPString)name
{
    return _name;
}

- (void)setName:(CPString)name
{
    _name = [name copy];
}

- (CPExpression)valueExpression
{
    return _valueExpression;
}

- (void)setValueExpression:(CPExpression)expression
{
    _valueExpression = expression;
}

- (CPDictionary)userInfo
{
    return _userInfo;
}

- (void)setUserInfo:(CPDictionary)userInfo
{
    _userInfo = [userInfo copy];
}

@end
