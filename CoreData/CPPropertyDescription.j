/*
 * CPPropertyDescription.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSPropertyDescription.m.
 * Copyright (c) 2008 Dan Knapp
 * Portions Copyright (c) Christopher J. W. Lloyd / Cocotron Project (https://github.com/cjwl/cocotron)
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CoreDataUtilities.j"
@import "CoreDataVersioning-Private.j"

@class CPEntityDescription
@class CPAttributeDescription
@class CPRelationshipDescription
@class CDModelCopyArchiver

/* Whether an archive says which attributes are indexed.  An Apple keyed
   archive does, and reading one back makes an index of each - which
   Xcode's compiled model (.omo) does not, so momc turns it off: a model
   compiled here loads as a model Xcode built does. */
var archivesIndexedFlag = YES;

@implementation CPPropertyDescription : CPObject
{
    CPEntityDescription _entity;
    CPString            _propertyName;
    CPString            _versionHashModifier;
    CPString            _renamingIdentifier;
    BOOL                _optional;
    BOOL                _transient;
    CPDictionary        _userInfo;
    CPArray             _validationPredicates;
    CPArray             _validationWarnings;
    BOOL                _indexed;              /* until the property joins an entity */
}

+ (void)_setArchivesIndexedFlag:(BOOL)value
{
    archivesIndexedFlag = value;
}

- (id)init
{
    if (self = [super init])
    {
        _entity = nil;
        _propertyName = nil;
        /* Properties are optional by default, as on Apple's CoreData. */
        _optional = YES;
        _transient = NO;
        _indexed = NO;
    }

    return self;
}

- (id)initWithCoder:(CPCoder)coder
{
    if (![coder allowsKeyedCoding])
        [CPException raise:CPInvalidArgumentException format:@"%@ can not initWithCoder:%@", [self class], [coder class]];

    if (self = [super init])
    {
        _entity = [coder decodeObjectForKey:@"NSEntity"];
        _propertyName = [[coder decodeObjectForKey:@"NSPropertyName"] copy];
        /* Apple's momc only writes these flags when they are YES; an absent
           key therefore means NO. */
        _optional = [coder decodeBoolForKey:@"NSIsOptional"];
        _transient = [coder decodeBoolForKey:@"NSIsTransient"];
        _userInfo = [[coder decodeObjectForKey:@"NSUserInfo"] copy];
        _validationPredicates = [predicatesFromArchivedObjects([coder decodeObjectForKey:@"NSValidationPredicates"]) copy];
        _validationWarnings = [[coder decodeObjectForKey:@"NSValidationWarnings"] copy];
        _versionHashModifier = [[coder decodeObjectForKey:@"NSVersionHashModifier"] copy];
        _renamingIdentifier = [[coder decodeObjectForKey:@"NSRenamingIdentifier"] copy];
        /* Read by the entity, which makes an index of it. */
        _indexed = [coder decodeBoolForKey:@"NSIsIndexed"];
    }

    return self;
}

- (void)encodeWithCoder:(CPCoder)coder
{
    if (![coder allowsKeyedCoding])
        [CPException raise:CPInvalidArgumentException format:@"%@ can not encodeWithCoder:%@", [self class], [coder class]];

    [coder encodeConditionalObject:_entity forKey:@"NSEntity"];
    [coder encodeObject:_propertyName forKey:@"NSPropertyName"];
    /* Mirror Apple's momc: boolean flags are only written when YES. */
    if (_optional)
        [coder encodeBool:YES forKey:@"NSIsOptional"];
    if (_transient)
        [coder encodeBool:YES forKey:@"NSIsTransient"];
    if (_userInfo != nil)
        [coder encodeObject:_userInfo forKey:@"NSUserInfo"];
    if (_validationPredicates != nil)
    {
        /* The predicates are stored as their format strings (accepted on
           decode alongside archived predicates). */
        var formats = [CPMutableArray arrayWithCapacity:[_validationPredicates count]];

        for (var index = 0; index < [_validationPredicates count]; index++)
            [formats addObject:[_validationPredicates[index] predicateFormat]];

        [coder encodeObject:formats forKey:@"NSValidationPredicates"];
    }
    if (_validationWarnings != nil)
        [coder encodeObject:_validationWarnings forKey:@"NSValidationWarnings"];
    if (_versionHashModifier != nil)
        [coder encodeObject:_versionHashModifier forKey:@"NSVersionHashModifier"];
    if (_renamingIdentifier != nil)
        [coder encodeObject:_renamingIdentifier forKey:@"NSRenamingIdentifier"];
    /* Apple writes the flag for attributes only: a relationship is always
       indexed. */
    if (archivesIndexedFlag && ![coder isKindOfClass:[CDModelCopyArchiver class]] &&
        [self isKindOfClass:[CPAttributeDescription class]] && [self isIndexed])
        [coder encodeBool:YES forKey:@"NSIsIndexed"];
}

- (BOOL)isIndexed
{
    if ([self isKindOfClass:[CPRelationshipDescription class]])
        return YES;
    if (_entity != nil)
        return [_entity _propertyIsIndexed:self];

    return _indexed;
}

- (void)setIndexed:(BOOL)value
{
    if ([self isKindOfClass:[CPRelationshipDescription class]])
        return;
    if (_entity != nil)
        [_entity _property:self setIndexed:value];
    else
        _indexed = value;
}

/* Taken by the entity when the property joins it. */
- (BOOL)_takeIndexedFlag
{
    var value = _indexed;

    _indexed = NO;
    return value;
}

- (BOOL)isEqual:(id)object
{
    if (![object isKindOfClass:[CPPropertyDescription class]])
        return NO;

    return (_entity === [object entity]) && [_propertyName isEqualToString:[object name]];
}

- (id)copy
{
    return self;
}

- (CPEntityDescription)entity
{
    return _entity;
}

/* Private: back-reference set by -[CPEntityDescription setProperties:].
   The entity owns its properties. */
- (void)_setEntity:(CPEntityDescription)entity
{
    _entity = entity;
}

- (CPString)name
{
    return _propertyName;
}

- (BOOL)isOptional
{
    return _optional;
}

- (BOOL)isTransient
{
    return _transient;
}

- (CPDictionary)userInfo
{
    return _userInfo;
}

- (CPArray)validationPredicates
{
    return _validationPredicates;
}

- (CPArray)validationWarnings
{
    return _validationWarnings;
}

/* Private: subclasses append the components that participate in the
   version hash. */
- (void)_appendVersionHashComponents:(CPMutableArray)components
{
    [components addObject:_CPCoreDataVersionHashClassName([self class])];
    [components addObject:(_propertyName != nil) ? _propertyName : @""];
    [components addObject:_optional ? @"1" : @"0"];
    if (_versionHashModifier != nil)
        [components addObject:_versionHashModifier];
}

- (CPData)versionHash
{
    var components = [CPMutableArray array];

    [self _appendVersionHashComponents:components];

    return _CPCoreDataDigestForComponents(components);
}

- (CPString)versionHashModifier
{
    return _versionHashModifier;
}

- (void)setVersionHashModifier:(CPString)value
{
    _versionHashModifier = [value copy];
}

/* Apple semantics: an unset renaming identifier reads as the name;
   the raw value stays nil so serializers can tell "defaulted" from
   "explicitly set".  Does not participate in the version hash. */
- (CPString)renamingIdentifier
{
    return (_renamingIdentifier != nil) ? _renamingIdentifier : _propertyName;
}

- (void)setRenamingIdentifier:(CPString)value
{
    _renamingIdentifier = [value copy];
}

- (void)setName:(CPString)value
{
    var old = _propertyName;

    value = [value copy];
    _propertyName = value;
    /* The entity looks its properties up by name, and on Apple a renamed
       property is found under its new name -- so the entity has to hear of
       it, or -propertiesByName goes on answering to the old one. */
    if (_entity != nil && old !== value)
        [_entity _property:self didChangeNameFrom:old];
}

- (void)setOptional:(BOOL)value
{
    _optional = value;
}

- (void)setTransient:(BOOL)value
{
    _transient = value;
}

- (void)setUserInfo:(CPDictionary)value
{
    _userInfo = [value copy];
}

- (void)setValidationPredicates:(CPArray)predicates withValidationWarnings:(CPArray)warnings
{
    _validationPredicates = [predicates copy];
    _validationWarnings = [warnings copy];
}

@end

/* Validation predicates are stored in the archive as predicate format
   strings; archived predicates are accepted when decoding too. */
function predicatesFromArchivedObjects(/* CPArray */ objects)
{
    if (objects == nil)
        return nil;

    var result = [CPMutableArray arrayWithCapacity:[objects count]];

    for (var index = 0; index < [objects count]; index++)
    {
        var check = objects[index];

        if ([check isKindOfClass:[CPString class]])
            [result addObject:[CPPredicate predicateWithFormat:check]];
        else
            [result addObject:check];
    }

    return result;
}
