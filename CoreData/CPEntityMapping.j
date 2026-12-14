/*
 * CPEntityMapping.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSEntityMapping.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

CPUndefinedEntityMappingType = 0x00;
CPCustomEntityMappingType    = 0x01;
CPAddEntityMappingType       = 0x02;
CPRemoveEntityMappingType    = 0x03;
CPCopyEntityMappingType      = 0x04;
CPTransformEntityMappingType = 0x05;

@implementation CPEntityMapping : CPObject
{
    CPString     _name;
    int          _mappingType;
    CPString     _sourceEntityName;
    CPString     _destinationEntityName;
    CPData       _sourceEntityVersionHash;
    CPData       _destinationEntityVersionHash;
    CPArray      _attributeMappings;
    CPArray      _relationshipMappings;
    CPExpression _sourceExpression;
    CPString     _entityMigrationPolicyClassName;
    CPDictionary _userInfo;
}

/* The keys Xcode's compiled mapping models carry. */
- (id)initWithCoder:(CPCoder)coder
{
    if (!(self = [super init]))
        return nil;

    if (![coder allowsKeyedCoding])
    {
        [CPException raise:CPInvalidArgumentException format:@"%@ needs a keyed archive", [self className]];
        return nil;
    }

    _name = [[coder decodeObjectForKey:@"NSMappingName"] copy];
    _mappingType = [coder decodeIntForKey:@"NSMappingType"] || CPUndefinedEntityMappingType;
    _sourceEntityName = [[coder decodeObjectForKey:@"NSSourceEntityName"] copy];
    _destinationEntityName = [[coder decodeObjectForKey:@"NSDestinationEntityName"] copy];
    _sourceEntityVersionHash = [coder decodeObjectForKey:@"NSSourceEntityVersionHash"];
    _destinationEntityVersionHash = [coder decodeObjectForKey:@"NSDestinationEntityVersionHash"];
    _attributeMappings = [[coder decodeObjectForKey:@"NSAttributeMappings"] copy];
    _relationshipMappings = [[coder decodeObjectForKey:@"NSRelationshipMappings"] copy];
    _sourceExpression = [coder decodeObjectForKey:@"NSSourceExpression"];
    _entityMigrationPolicyClassName = [[coder decodeObjectForKey:@"NSEntityMigrationPolicyClassName"] copy];
    _userInfo = [[coder decodeObjectForKey:@"NSUserInfo"] copy];

    return self;
}

- (void)encodeWithCoder:(CPCoder)coder
{
    if (![coder allowsKeyedCoding])
    {
        [CPException raise:CPInvalidArgumentException format:@"%@ needs a keyed archive", [self className]];
        return;
    }

    [coder encodeObject:_name forKey:@"NSMappingName"];
    [coder encodeInt:_mappingType forKey:@"NSMappingType"];
    [coder encodeObject:_sourceEntityName forKey:@"NSSourceEntityName"];
    [coder encodeObject:_destinationEntityName forKey:@"NSDestinationEntityName"];
    [coder encodeObject:_sourceEntityVersionHash forKey:@"NSSourceEntityVersionHash"];
    [coder encodeObject:_destinationEntityVersionHash forKey:@"NSDestinationEntityVersionHash"];
    [coder encodeObject:_attributeMappings forKey:@"NSAttributeMappings"];
    [coder encodeObject:_relationshipMappings forKey:@"NSRelationshipMappings"];
    [coder encodeObject:_sourceExpression forKey:@"NSSourceExpression"];
    [coder encodeObject:_entityMigrationPolicyClassName forKey:@"NSEntityMigrationPolicyClassName"];
    [coder encodeObject:_userInfo forKey:@"NSUserInfo"];
}

- (CPString)name
{
    if (_name != nil)
        return _name;

    /* Default name follows Apple's convention: Source->Destination. */
    return [CPString stringWithFormat:@"%@->%@", (_sourceEntityName != nil) ? _sourceEntityName : @"", (_destinationEntityName != nil) ? _destinationEntityName : @""];
}

- (void)setName:(CPString)name
{
    _name = [name copy];
}

- (int)mappingType
{
    /* an instance variable nobody set is nil here, not 0 */
    return _mappingType || CPUndefinedEntityMappingType;
}

- (void)setMappingType:(int)type
{
    _mappingType = type;
}

- (CPString)sourceEntityName
{
    return _sourceEntityName;
}

- (void)setSourceEntityName:(CPString)name
{
    _sourceEntityName = [name copy];
}

- (CPString)destinationEntityName
{
    return _destinationEntityName;
}

- (void)setDestinationEntityName:(CPString)name
{
    _destinationEntityName = [name copy];
}

- (CPData)sourceEntityVersionHash
{
    return _sourceEntityVersionHash;
}

- (void)setSourceEntityVersionHash:(CPData)hash
{
    _sourceEntityVersionHash = hash;
}

- (CPData)destinationEntityVersionHash
{
    return _destinationEntityVersionHash;
}

- (void)setDestinationEntityVersionHash:(CPData)hash
{
    _destinationEntityVersionHash = hash;
}

- (CPArray)attributeMappings
{
    return _attributeMappings;
}

- (void)setAttributeMappings:(CPArray)mappings
{
    _attributeMappings = [mappings copy];
}

- (CPArray)relationshipMappings
{
    return _relationshipMappings;
}

- (void)setRelationshipMappings:(CPArray)mappings
{
    _relationshipMappings = [mappings copy];
}

- (CPExpression)sourceExpression
{
    return _sourceExpression;
}

- (void)setSourceExpression:(CPExpression)expression
{
    _sourceExpression = expression;
}

- (CPString)entityMigrationPolicyClassName
{
    return _entityMigrationPolicyClassName;
}

- (void)setEntityMigrationPolicyClassName:(CPString)name
{
    _entityMigrationPolicyClassName = [name copy];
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
