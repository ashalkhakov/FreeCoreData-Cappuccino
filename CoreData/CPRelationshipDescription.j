/*
 * CPRelationshipDescription.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSRelationshipDescription.m.
 * Copyright (c) 2008 Dan Knapp
 * Portions Copyright (c) Christopher J. W. Lloyd / Cocotron Project (https://github.com/cjwl/cocotron)
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import "CPPropertyDescription.j"

@class CPEntityDescription

CPNoActionDeleteRule = 0;
CPNullifyDeleteRule  = 1;
CPCascadeDeleteRule  = 2;
CPDenyDeleteRule     = 3;

@implementation CPRelationshipDescription : CPPropertyDescription
{
    int                       _deleteRule;
    BOOL                      _isOrdered;
    CPEntityDescription       _destinationEntity;
    CPRelationshipDescription _inverseRelationship;
    int                       _maxCount;
    int                       _minCount;
    CPString                  _destinationEntityName;
    CPString                  _inverseRelationshipName;
    /* The placeholder every object's unread to-many of it shares
       (CPManagedObject.j's CDRelationshipFault), made when first wanted. */
    id                        _toManyFault;
}

/* A relationship made in code nullifies, as on Apple (and as Xcode's
   editor makes one): deleting its destination takes it out of the objects
   that refer to it. */
- (id)init
{
    if (self = [super init])
    {
        _deleteRule = CPNullifyDeleteRule;
        _isOrdered = NO;
        _maxCount = 0;
        _minCount = 0;
    }

    return self;
}

- (id)initWithCoder:(CPCoder)coder
{
    if (![coder allowsKeyedCoding])
        [CPException raise:CPInvalidArgumentException format:@"%@ can not initWithCoder:%@", [self class], [coder class]];

    if (self = [super initWithCoder:coder])
    {
        _deleteRule = [coder decodeIntForKey:@"NSDeleteRule"];
        _destinationEntity = [coder decodeObjectForKey:@"NSDestinationEntity"];
        _inverseRelationship = [coder decodeObjectForKey:@"NSInverseRelationship"];
        _optional = [coder decodeBoolForKey:@"NSIsOptional"];
        _isOrdered = [coder decodeBoolForKey:@"NSIsOrdered"];
        _maxCount = [coder decodeIntForKey:@"NSMaxCount"];
        _minCount = [coder decodeIntForKey:@"NSMinCount"];
        _destinationEntityName = [[coder decodeObjectForKey:@"_NSDestinationEntityName"] copy];
        _inverseRelationshipName = [[coder decodeObjectForKey:@"_NSInverseRelationshipName"] copy];
    }

    return self;
}

/* The names of the destination entity and of the inverse.  The objects,
   once linked, are the authority -- they may have been renamed since --
   and the names decoded from an archive stand in only until they are. */
- (CPString)_destinationEntityName
{
    return (_destinationEntity != nil) ? [_destinationEntity name] : _destinationEntityName;
}

- (CPString)_inverseRelationshipName
{
    return (_inverseRelationship != nil) ? [_inverseRelationship name] : _inverseRelationshipName;
}

/* The one to-many placeholder of this relationship, made by faultClass the
   first time. */
- (id)_toManyFaultOfClass:(Class)faultClass
{
    if (_toManyFault == nil)
        _toManyFault = [[faultClass alloc] initWithRelationship:self];

    return _toManyFault;
}

- (void)encodeWithCoder:(CPCoder)coder
{
    [super encodeWithCoder:coder];
    [coder encodeInt:_deleteRule forKey:@"NSDeleteRule"];
    /* NSIsOptional is encoded (and decoded) by CPPropertyDescription. */
    if (_isOrdered)
        [coder encodeBool:_isOrdered forKey:@"NSIsOrdered"];
    [coder encodeConditionalObject:_destinationEntity forKey:@"NSDestinationEntity"];
    [coder encodeConditionalObject:_inverseRelationship forKey:@"NSInverseRelationship"];
    [coder encodeInt:_maxCount forKey:@"NSMaxCount"];
    [coder encodeInt:_minCount forKey:@"NSMinCount"];

    var destinationEntityName = [self _destinationEntityName],
        inverseRelationshipName = [self _inverseRelationshipName];

    if (destinationEntityName != nil)
        [coder encodeObject:destinationEntityName forKey:@"_NSDestinationEntityName"];
    if (inverseRelationshipName != nil)
        [coder encodeObject:inverseRelationshipName forKey:@"_NSInverseRelationshipName"];
}

- (CPString)description
{
    return [CPString stringWithFormat:@"<CPRelationshipDescription: %@->%@>", _propertyName, [self _destinationEntityName]];
}

- (BOOL)isToMany
{
    /* A relationship is to-one when its maximum count is exactly one;
       the minimum count only expresses whether it is mandatory.  A max
       count of zero means "unbounded", i.e. to-many. */
    return (_maxCount == 1) ? NO : YES;
}

- (BOOL)isOrdered
{
    return _isOrdered;
}

- (void)setOrdered:(BOOL)value
{
    if ([_entity _hasBeenInstantiated])
    {
        CPLog(@"Attempt to modify entity after instantiating it.");
        return;
    }

    _isOrdered = value;
}

- (int)maxCount
{
    return _maxCount;
}

- (int)minCount
{
    return _minCount;
}

- (int)deleteRule
{
    return _deleteRule;
}

- (CPEntityDescription)destinationEntity
{
    return _destinationEntity;
}

- (CPRelationshipDescription)inverseRelationship
{
    return _inverseRelationship;
}

- (void)setMaxCount:(int)value
{
    if ([_entity _hasBeenInstantiated])
    {
        CPLog(@"Attempt to modify entity after instantiating it.");
        return;
    }

    _maxCount = value;
}

- (void)setMinCount:(int)value
{
    if ([_entity _hasBeenInstantiated])
    {
        CPLog(@"Attempt to modify entity after instantiating it.");
        return;
    }

    _minCount = value;
}

- (void)setDeleteRule:(int)value
{
    if ([_entity _hasBeenInstantiated])
    {
        CPLog(@"Attempt to modify entity after instantiating it.");
        return;
    }

    _deleteRule = value;
}

- (void)setDestinationEntity:(CPEntityDescription)value
{
    if ([_entity _hasBeenInstantiated])
    {
        CPLog(@"Attempt to modify entity after instantiating it.");
        return;
    }

    _destinationEntity = value;
    /* Not a copy of its name: that went stale the moment the entity was
       renamed. */
    _destinationEntityName = nil;
}

- (void)setInverseRelationship:(CPRelationshipDescription)value
{
    if ([_entity _hasBeenInstantiated])
    {
        CPLog(@"Attempt to modify entity after instantiating it.");
        return;
    }

    _inverseRelationship = value;
    _inverseRelationshipName = nil;
}

- (void)_appendVersionHashComponents:(CPMutableArray)components
{
    var destinationName = [self _destinationEntityName];

    [super _appendVersionHashComponents:components];
    [components addObject:(destinationName != nil) ? destinationName : @""];
    [components addObject:[self isToMany] ? @"1" : @"0"];
    [components addObject:String(_deleteRule)];
    [components addObject:String(_minCount)];
    [components addObject:String(_maxCount)];
    /* Only when set, so the hashes of existing unordered models do not
       change. */
    if (_isOrdered)
        [components addObject:@"ordered"];
}

@end
