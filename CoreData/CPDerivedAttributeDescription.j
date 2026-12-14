/* This file is part of FreeCoreData for Cappuccino, a translation of
   FreeCoreData's CoreData/NSDerivedAttributeDescription.m.

   Copyright (c) 2026 the GNUstep CoreData port contributors.
   Released under the MIT license; see LICENSE. */

@import <Foundation/Foundation.j>

@import "CoreDataErrors.j"
@import "CPAttributeDescription.j"
@import "CPRelationshipDescription.j"
@import "CPEntityDescription.j"

@class CPManagedObject
@class CPManagedObjectModel

/* ------------------------------------------------------------------ */
/* CPExpression function support */
/* ------------------------------------------------------------------ */

/* Cappuccino's +[CPExpression expressionForFunction:arguments:] accepts
   a function name only when CPPredicateUtilities answers its selector.
   This category supplies the derived-attribute functions (uppercase:,
   lowercase:, canonical:; now: is Cappuccino's own) so that models can be
   built with the same code as on Apple platforms - and makes the
   expressions evaluate correctly outside CoreData as well. */

var canonicalString = function(/* CPString */ value)
{
    /* Apple documents canonical: as the case- and diacritic-insensitive
       representation of a string. */
    return value.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();
};

@implementation CPPredicateUtilities (CoreDataDerivedAttributeFunctions)

+ (CPString)uppercase:(CPString)aString
{
    return [aString uppercaseString];
}

+ (CPString)lowercase:(CPString)aString
{
    return [aString lowercaseString];
}

+ (CPString)canonical:(CPString)aString
{
    return canonicalString(aString);
}

// CAPPUCCINO: a built-in function's expression cannot be archived: its
// operand is the class CPPredicateUtilities itself, which the archiver asks
// to encode itself, and a class answers no coding.  The class is archived
// as an object of its own with nothing in it, and the object read back
// gives way to the class.
+ (void)encodeWithCoder:(CPCoder)coder
{
}

- (id)initWithCoder:(CPCoder)coder
{
    return [self init];
}

- (id)awakeAfterUsingCoder:(CPCoder)coder
{
    return [CPPredicateUtilities class];
}

@end

/* ------------------------------------------------------------------ */
/* CPDerivedAttributeDescription */
/* ------------------------------------------------------------------ */

/* An attribute whose value is computed from other properties when a
   context is saved.  Matching Apple, the supported derivation
   expressions are:

   - a to-one key path to replicate, e.g. "name" or "author.name";
   - uppercase:/lowercase:/canonical: of a to-one string key path, where
     canonical: is the case- and diacritic-insensitive representation;
   - a to-many key path with a terminal aggregate operator, e.g.
     "friends.@count" or "items.amount.@sum" (matching Apple, an
     operator may not appear as an intermediate path component);
   - now(), the time of the save, for date attributes.

   Derived values are recomputed for the objects written by a save. */
@implementation CPDerivedAttributeDescription : CPAttributeDescription
{
    CPExpression _derivationExpression;
}

- (id)initWithCoder:(CPCoder)coder
{
    if ([super initWithCoder:coder] == nil)
        return nil;

    _derivationExpression = [coder decodeObjectForKey:@"NSDerivationExpression"];

    return self;
}

- (void)encodeWithCoder:(CPCoder)coder
{
    [super encodeWithCoder:coder];

    if (_derivationExpression != nil)
        [coder encodeObject:_derivationExpression forKey:@"NSDerivationExpression"];
}

- (CPString)description
{
    return [CPString stringWithFormat:@"<CPDerivedAttributeDescription: %@ = %@>", _propertyName, _derivationExpression];
}

- (CPExpression)derivationExpression
{
    return _derivationExpression;
}

- (void)setDerivationExpression:(CPExpression)value
{
    if ([_entity _hasBeenInstantiated])
    {
        CPLog.warn(@"Attempt to modify entity after instantiating it.");
        return;
    }

    _derivationExpression = [value copy];
}

- (void)_appendVersionHashComponents:(CPMutableArray)components
{
    [super _appendVersionHashComponents:components];
    [components addObject:@"derived"];
    [components addObject:(_derivationExpression != nil) ? [_derivationExpression description] : @""];
}

@end

/* ------------------------------------------------------------------ */
/* Derivation engine */
/* ------------------------------------------------------------------ */

var CDDerivationInvalid = 0,
    CDDerivationCopy = 1,            /* key path, possibly across to-one */
    CDDerivationStringTransform = 2, /* uppercase:/lowercase:/canonical: */
    CDDerivationAggregate = 3,       /* rel.@count or rel.attr.@sum */
    CDDerivationNow = 4;             /* now() */

var derivationError = function(/* CPString */ description)
{
    return [CPError errorWithDomain:CPCocoaErrorDomain code:CPPersistentStoreOpenError
                           userInfo:[CPDictionary dictionaryWithObject:description forKey:CPLocalizedDescriptionKey]];
};

var strippedFunctionName = function(/* CPString */ name)
{
    if ([name hasSuffix:@":"])
        return name.substring(0, name.length - 1);

    return name;
};

/* Classifies the derivation expression.  Answers { form, keyPath (the
   path without any trailing operator; nil for now()), operator ("@count"
   or "@sum" for aggregates), function (uppercase, lowercase or canonical
   for string transforms) }, and the error through the reference when the
   form is invalid. */
var classifyDerivation = function(/* CPExpression */ expression, /* @ref */ error)
{
    var result = { form: CDDerivationInvalid, keyPath: nil, operator: nil, function: nil };

    var invalid = function(description)
    {
        if (error)
            @deref(error) = derivationError(description);

        return result;
    };

    if (expression == nil)
        return invalid(@"Derived attribute has no derivation expression");

    if ([expression expressionType] === CPKeyPathExpressionType)
    {
        var path = [expression keyPath],
            components = [path componentsSeparatedByString:@"."],
            count = components.length;

        if (![path length])
            return invalid(@"Derivation expression has an empty key path");

        for (var index = 0; index < count; index++)
        {
            var component = components[index];

            if (!component.length)
                return invalid([CPString stringWithFormat:@"Derivation expression key path '%@' has an empty component", path]);

            /* Matching Apple: "friends.@sum.age" is rejected; the operator
               must be the terminal component, as in "friends.age.@sum". */
            if ([component hasPrefix:@"@"] && index !== count - 1)
                return invalid([CPString stringWithFormat:@"The derivation expression key path '%@' uses an operator as an intermediate component", path]);
        }

        var last = components[count - 1];

        if ([last hasPrefix:@"@"])
        {
            if (last !== @"@count" && last !== @"@sum")
                return invalid([CPString stringWithFormat:@"Unsupported aggregate operator '%@' in derivation expression '%@' (supported: @count, @sum)", last, path]);

            if (count < 2)
                return invalid([CPString stringWithFormat:@"Aggregate derivation expression '%@' has no key path", path]);

            result.keyPath = components.slice(0, count - 1).join(".");
            result.operator = last;
            result.form = CDDerivationAggregate;

            return result;
        }

        result.keyPath = path;
        result.form = CDDerivationCopy;

        return result;
    }

    if ([expression expressionType] === CPFunctionExpressionType)
    {
        var name = strippedFunctionName([expression function]);

        if (name === @"now")
        {
            result.form = CDDerivationNow;

            return result;
        }

        if (name === @"uppercase" || name === @"lowercase" || name === @"canonical")
        {
            var args = [expression arguments],
                argument = ([args count] > 0) ? args[0] : nil;

            if ([args count] !== 1 || [argument expressionType] !== CPKeyPathExpressionType)
                return invalid([CPString stringWithFormat:@"The %@: derivation function requires a single key path argument", name]);

            result.keyPath = [argument keyPath];
            result.function = name;
            result.form = CDDerivationStringTransform;

            return result;
        }

        return invalid([CPString stringWithFormat:@"Unsupported derivation function '%@' (supported: uppercase:, lowercase:, canonical:, now())", [expression function]]);
    }

    return invalid([CPString stringWithFormat:@"Unsupported derivation expression %@ (supported: key paths, uppercase:/lowercase:/canonical:, @count/@sum aggregates, now())", expression]);
};

/* Resolves the components of `keyPath` against `entity`, requiring every
   intermediate component to be a to-one relationship.  Returns the final
   property description (attribute or relationship), or nil with the
   error set. */
var resolveKeyPath = function(/* CPEntityDescription */ entity, /* CPString */ keyPath, /* @ref */ error)
{
    var components = [keyPath componentsSeparatedByString:@"."],
        current = entity,
        property = nil,
        count = components.length;

    for (var index = 0; index < count; index++)
    {
        var component = components[index];

        property = [[current propertiesByName] objectForKey:component];

        if (property == nil)
        {
            if (error)
                @deref(error) = derivationError([CPString stringWithFormat:@"Derivation expression key path '%@' references unknown property '%@' of entity %@", keyPath, component, [current name]]);

            return nil;
        }

        if (index < count - 1)
        {
            if (![property isKindOfClass:[CPRelationshipDescription class]] || [property isToMany])
            {
                if (error)
                    @deref(error) = derivationError([CPString stringWithFormat:@"Derivation expression key path '%@' component '%@' is not a to-one relationship", keyPath, component]);

                return nil;
            }

            current = [property destinationEntity];
        }
    }

    return property;
};

/* Follows `keyPath` from `object` with plain KVC, stopping at nil. */
var valueForDerivationKeyPath = function(/* CPManagedObject */ object, /* CPString */ keyPath)
{
    var value = object,
        components = [keyPath componentsSeparatedByString:@"."];

    for (var index = 0; index < components.length; index++)
    {
        if (value == nil)
            return nil;

        value = [value valueForKey:components[index]];
    }

    return value;
};

/* Validates every derived attribute in the model; used when a persistent
   store of any type is added.  Returns NO (with the error set) when a
   derivation expression is missing, malformed or unsupported. */
_CPValidateDerivedAttributesInModel = function(/* CPManagedObjectModel */ model, /* @ref */ error)
{
    var entities = [[model entitiesByName] allValues];

    for (var index = 0; index < entities.length; index++)
    {
        var properties = [[entities[index] propertiesByName] allValues];

        for (var each = 0; each < properties.length; each++)
        {
            if (![properties[each] isKindOfClass:[CPDerivedAttributeDescription class]])
                continue;

            if (![properties[each] _validateDerivationWithError:error])
                return NO;
        }
    }

    return YES;
};

@implementation CPDerivedAttributeDescription (DerivationPrivate)

/* Validates the derivation expression against the attribute's entity. */
- (BOOL)_validateDerivationWithError:(@ref)error
{
    var derivation = classifyDerivation(_derivationExpression, error),
        keyPath = derivation.keyPath;

    var fail = function(description)
    {
        if (error)
            @deref(error) = derivationError(description);

        return NO;
    };

    switch (derivation.form)
    {
        case CDDerivationInvalid:
            return NO;

        case CDDerivationNow:
            if (_attributeType !== CPDateAttributeType)
                return fail([CPString stringWithFormat:@"The now() derivation requires a date attribute type on %@", _propertyName]);

            return YES;

        case CDDerivationCopy:
            return resolveKeyPath(_entity, keyPath, error) != nil;

        case CDDerivationStringTransform:
            var property = resolveKeyPath(_entity, keyPath, error);

            if (property == nil)
                return NO;

            if (![property isKindOfClass:[CPAttributeDescription class]] || [property attributeType] !== CPStringAttributeType)
                return fail([CPString stringWithFormat:@"The %@: derivation function requires a string attribute key path, but '%@' is not one", derivation.function, keyPath]);

            return YES;

        case CDDerivationAggregate:
            if (derivation.operator === @"@count")
            {
                var property = resolveKeyPath(_entity, keyPath, error);

                if (property == nil)
                    return NO;

                if (![property isKindOfClass:[CPRelationshipDescription class]] || ![property isToMany])
                    return fail([CPString stringWithFormat:@"The @count derivation requires a to-many relationship key path, but '%@' is not one", keyPath]);

                return YES;
            }

            /* @sum: the path is rel[...].attribute, where the relationship
               segment ends in a to-many relationship. */
            var components = [keyPath componentsSeparatedByString:@"."];

            if (components.length < 2)
                return fail(@"The @sum derivation requires a to-many relationship and an attribute, as in 'items.amount.@sum'");

            var relationshipComponents = components.slice(0, components.length - 1),
                relationshipPath = relationshipComponents.join("."),
                attributeName = components[components.length - 1];

            /* Resolve the relationship segment leniently: intermediate
               components must be to-one, the final one to-many. */
            var current = _entity,
                relationship = nil,
                count = relationshipComponents.length;

            for (var index = 0; index < count; index++)
            {
                var component = relationshipComponents[index],
                    property = [[current propertiesByName] objectForKey:component];

                if (![property isKindOfClass:[CPRelationshipDescription class]])
                    return fail([CPString stringWithFormat:@"The @sum derivation key path '%@' component '%@' is not a relationship", keyPath, component]);

                relationship = property;

                if (index < count - 1 && [relationship isToMany])
                    return fail([CPString stringWithFormat:@"The derivation expression key path '%@' uses a to-many relationship as an intermediate component", keyPath]);

                current = [relationship destinationEntity];
            }

            if (![relationship isToMany])
                return fail([CPString stringWithFormat:@"The @sum derivation requires a to-many relationship key path, but '%@' is not one", relationshipPath]);

            var summed = [[current propertiesByName] objectForKey:attributeName];

            if (![summed isKindOfClass:[CPAttributeDescription class]])
                return fail([CPString stringWithFormat:@"The @sum derivation key path '%@' does not end in an attribute", keyPath]);

            return YES;
    }

    return NO;
}

/* Computes the derived value for `object` at save time. */
- (id)_derivedValueForObject:(CPManagedObject)object
{
    var derivation = classifyDerivation(_derivationExpression, nil),
        keyPath = derivation.keyPath;

    switch (derivation.form)
    {
        case CDDerivationInvalid:
            return nil;

        case CDDerivationNow:
            return [CPDate date];

        case CDDerivationCopy:
            return valueForDerivationKeyPath(object, keyPath);

        case CDDerivationStringTransform:
            var value = valueForDerivationKeyPath(object, keyPath);

            if (value == nil)
                return nil;

            if (derivation.function === @"uppercase")
                return [value uppercaseString];

            if (derivation.function === @"lowercase")
                return [value lowercaseString];

            return canonicalString(value);

        case CDDerivationAggregate:
            if (derivation.operator === @"@count")
            {
                var collection = valueForDerivationKeyPath(object, keyPath);

                return (collection != nil) ? [collection count] : 0;
            }

            var components = [keyPath componentsSeparatedByString:@"."],
                relationshipPath = components.slice(0, components.length - 1).join("."),
                attributeName = components[components.length - 1],
                collection = valueForDerivationKeyPath(object, relationshipPath),
                members = (collection == nil) ? [] : ([collection isKindOfClass:[CPArray class]] ? collection : [collection allObjects]),
                sum = 0;

            for (var index = 0; index < members.length; index++)
                sum += [[members[index] valueForKey:attributeName] doubleValue] || 0;

            switch (_attributeType)
            {
                case CPInteger16AttributeType:
                case CPInteger32AttributeType:
                case CPInteger64AttributeType:
                    return Math.trunc(sum);

                default:
                    return sum;
            }
    }

    return nil;
}

/* When the derivation is a plain copy of another (non-derived) attribute
   of the same entity, returns that attribute's property name so a SQL
   store can declare a generated column; returns nil for every other
   derivation form. */
- (CPString)_generatedColumnSourceName
{
    var derivation = classifyDerivation(_derivationExpression, nil),
        keyPath = derivation.keyPath;

    if (derivation.form !== CDDerivationCopy)
        return nil;

    if (keyPath.indexOf(".") !== -1)
        return nil;

    var source = [[_entity propertiesByName] objectForKey:keyPath];

    if (![source isKindOfClass:[CPAttributeDescription class]])
        return nil;

    /* A copy of another derived attribute is computed by the engine
       instead of chaining generated columns. */
    if ([source isKindOfClass:[CPDerivedAttributeDescription class]])
        return nil;

    return keyPath;
}

@end
