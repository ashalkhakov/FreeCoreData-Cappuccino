/*
 * CPAttributeDescription.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSAttributeDescription.m.
 * Copyright (c) 2008 Dan Knapp
 * Portions Copyright (c) Christopher J. W. Lloyd / Cocotron Project (https://github.com/cjwl/cocotron)
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import "CPPropertyDescription.j"

CPUndefinedAttributeType     = 0;
CPInteger16AttributeType     = 100;
CPInteger32AttributeType     = 200;
CPInteger64AttributeType     = 300;
CPDecimalAttributeType       = 400;
CPDoubleAttributeType        = 500;
CPFloatAttributeType         = 600;
CPStringAttributeType        = 700;
CPBooleanAttributeType       = 800;
CPDateAttributeType          = 900;
CPBinaryDataAttributeType    = 1000;
CPUUIDAttributeType          = 1100;
CPURIAttributeType           = 1200;
CPTransformableAttributeType = 1800;
CPObjectIDAttributeType      = 2000;
CPCompositeAttributeType     = 2100;

/* The attribute's flags, as Apple's models archive them under
   NSFlagsKey. */
var CDAttributeAllowsExternalStorageFlag = 4;

@implementation CPAttributeDescription : CPPropertyDescription
{
    int      _attributeType;
    CPString _valueClassName;
    id       _defaultValue;
    CPString _valueTransformerName;
    BOOL     _preservesValueInHistoryOnDeletion;
    BOOL     _allowsExternalBinaryDataStorage;
}

- (id)init
{
    if (self = [super init])
    {
        _attributeType = CPUndefinedAttributeType;
        _preservesValueInHistoryOnDeletion = NO;
        _allowsExternalBinaryDataStorage = NO;
    }

    return self;
}

- (id)initWithCoder:(CPCoder)coder
{
    if (![coder allowsKeyedCoding])
        [CPException raise:CPInvalidArgumentException format:@"%@ can not initWithCoder:%@", [self class], [coder class]];

    if (self = [super initWithCoder:coder])
    {
        _attributeType = [coder decodeIntForKey:@"NSAttributeType"];
        _valueClassName = [coder decodeObjectForKey:@"NSAttributeValueClassName"];
        _defaultValue = [coder decodeObjectForKey:@"NSDefaultValue"];
        _valueTransformerName = [coder decodeObjectForKey:@"NSValueTransformerName"];
        _preservesValueInHistoryOnDeletion = [coder decodeBoolForKey:@"NSPreservesValueInHistoryOnDeletion"];
        _allowsExternalBinaryDataStorage = ([coder decodeIntForKey:@"NSFlagsKey"] & CDAttributeAllowsExternalStorageFlag) != 0;
    }

    return self;
}

- (void)encodeWithCoder:(CPCoder)coder
{
    [super encodeWithCoder:coder];
    [coder encodeInt:_attributeType forKey:@"NSAttributeType"];
    if (_valueClassName != nil)
        [coder encodeObject:_valueClassName forKey:@"NSAttributeValueClassName"];
    if (_defaultValue != nil)
        [coder encodeObject:_defaultValue forKey:@"NSDefaultValue"];
    if (_valueTransformerName != nil)
        [coder encodeObject:_valueTransformerName forKey:@"NSValueTransformerName"];
    if (_preservesValueInHistoryOnDeletion)
        [coder encodeBool:_preservesValueInHistoryOnDeletion forKey:@"NSPreservesValueInHistoryOnDeletion"];
    [coder encodeInt:_allowsExternalBinaryDataStorage ? CDAttributeAllowsExternalStorageFlag : 0 forKey:@"NSFlagsKey"];
}

- (id)copy
{
    return self;
}

- (CPString)description
{
    return [CPString stringWithFormat:@"<CPAttributeDescription: %@ %@>", _valueClassName, _propertyName];
}

- (CPString)attributeValueClassName
{
    return _valueClassName;
}

- (int)attributeType
{
    return _attributeType;
}

- (id)defaultValue
{
    return _defaultValue;
}

/* The name of the CPValueTransformer used to convert a
   CPTransformableAttributeType value to and from CPData.  Per Apple's
   documentation the transformer must return a data instance from
   -transformedValue: and allow reverse transformation; when the name is
   nil, a default transformer using keyed archiving (CPCoding) is
   applied.  The built-in ...UnarchiveFromData... transformers transform
   data to object and are applied in reverse, matching Apple. */
- (CPString)valueTransformerName
{
    return _valueTransformerName;
}

/* When YES and the store tracks persistent history, a deleted object's
   last value for this attribute is preserved in the history change's
   tombstone. */
- (BOOL)preservesValueInHistoryOnDeletion
{
    return _preservesValueInHistoryOnDeletion;
}

- (void)setAttributeType:(int)value
{
    if ([_entity _hasBeenInstantiated])
    {
        CPLog(@"Attempt to modify entity after instantiating it.");
        return;
    }

    _attributeType = value;
}

- (void)setAttributeValueClassName:(CPString)value
{
    if ([_entity _hasBeenInstantiated])
    {
        CPLog(@"Attempt to modify entity after instantiating it.");
        return;
    }

    _valueClassName = [value copy];
}

- (void)setDefaultValue:(id)value
{
    if ([_entity _hasBeenInstantiated])
    {
        CPLog(@"Attempt to modify entity after instantiating it.");
        return;
    }

    _defaultValue = value;
}

- (void)setValueTransformerName:(CPString)value
{
    if ([_entity _hasBeenInstantiated])
    {
        CPLog(@"Attempt to modify entity after instantiating it.");
        return;
    }

    _valueTransformerName = [value copy];
}

- (void)setPreservesValueInHistoryOnDeletion:(BOOL)value
{
    if ([_entity _hasBeenInstantiated])
    {
        CPLog(@"Attempt to modify entity after instantiating it.");
        return;
    }

    _preservesValueInHistoryOnDeletion = value;
}

/* Kept for the model's sake and its version hash: no store here keeps a
   value outside its row. */
- (BOOL)allowsExternalBinaryDataStorage
{
    return _allowsExternalBinaryDataStorage;
}

- (void)setAllowsExternalBinaryDataStorage:(BOOL)value
{
    if ([_entity _hasBeenInstantiated])
    {
        CPLog(@"Attempt to modify entity after instantiating it.");
        return;
    }

    _allowsExternalBinaryDataStorage = value;
}

- (void)_appendVersionHashComponents:(CPMutableArray)components
{
    [super _appendVersionHashComponents:components];
    [components addObject:String(_attributeType)];
    [components addObject:(_valueClassName != nil) ? _valueClassName : @""];
    /* Only when set, so that the hash of every other attribute is what it
       was. */
    if (_allowsExternalBinaryDataStorage)
        [components addObject:@"allowsExternalBinaryDataStorage"];
}

@end

/* Conversion between transformable attribute values and their stored
   data representation.

   Apple's contract (NSAttributeDescription.valueTransformerName docs):
   a custom transformer must return a data instance from
   -transformedValue: and allow reverse transformation, so saving applies
   -transformedValue: and loading applies -reverseTransformedValue:.

   The built-in unarchiving transformers transform in the opposite
   direction - data to object - and Apple applies them in reverse when
   saving.  They all archive via coding, which is also what the default
   (nil name) does, so those names are mapped directly onto keyed
   archiving here. */

/* Matches the built-in unarchiving transformer names: the short forms
   "NSKeyedUnarchiveFromData" / "NSSecureUnarchiveFromData" (what Xcode's
   model editor writes into a model's Transformer field) and the
   symbol-style names. */
function isUnarchiveFromDataTransformerName(/* CPString */ name)
{
    return name.indexOf("UnarchiveFromData") !== -1;
}

@implementation CPAttributeDescription (TransformablePrivate)

/* Converts a transformable attribute value into the data that is stored,
   honoring valueTransformerName.  Returns nil (after logging) when the
   value cannot be transformed. */
- (CPData)_dataFromTransformableValue:(id)value
{
    if (value == nil)
        return nil;

    /* The default (nil) and the built-in unarchiving transformer names
       all archive via coding using keyed archiving. */
    if (_valueTransformerName == nil || isUnarchiveFromDataTransformerName(_valueTransformerName))
        return [CPKeyedArchiver archivedDataWithRootObject:value];

    var transformer = [CPValueTransformer valueTransformerForName:_valueTransformerName];

    if (transformer == nil)
    {
        CPLog(@"No CPValueTransformer registered with name %@ for attribute %@", _valueTransformerName, [self name]);
        return nil;
    }

    /* A registered transformer whose class is an unarchiving transformer
       (data to object) is applied in reverse, matching Apple. */
    if (isUnarchiveFromDataTransformerName(CPStringFromClass([transformer class])))
        return [transformer reverseTransformedValue:value];

    var transformed = [transformer transformedValue:value];

    if (![transformed isKindOfClass:[CPData class]])
    {
        CPLog(@"Value transformer %@ for attribute %@ did not produce CPData", _valueTransformerName, [self name]);
        return nil;
    }

    return transformed;
}

/* Converts stored data back into the attribute value.  Returns nil
   (after logging) when the data cannot be reverse transformed. */
- (id)_transformableValueFromData:(CPData)data
{
    if (data == nil)
        return nil;

    if (_valueTransformerName == nil || isUnarchiveFromDataTransformerName(_valueTransformerName))
        return [CPKeyedUnarchiver unarchiveObjectWithData:data];

    var transformer = [CPValueTransformer valueTransformerForName:_valueTransformerName];

    if (transformer == nil)
    {
        CPLog(@"No CPValueTransformer registered with name %@ for attribute %@", _valueTransformerName, [self name]);
        return nil;
    }

    if (isUnarchiveFromDataTransformerName(CPStringFromClass([transformer class])))
        return [transformer transformedValue:data];

    return [transformer reverseTransformedValue:data];
}

@end
