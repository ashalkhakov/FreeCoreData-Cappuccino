/*
 * CPEntityDescription.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSEntityDescription.m.
 * Copyright (c) 2008 Dan Knapp
 * Portions Copyright (c) Christopher J. W. Lloyd / Cocotron Project (https://github.com/cjwl/cocotron)
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CoreDataUtilities.j"
@import "CoreDataVersioning-Private.j"
@import "CPPropertyDescription.j"
@import "CPAttributeDescription.j"
@import "CPRelationshipDescription.j"
@import "CPFetchIndexDescription.j"

@class CPManagedObject
@class CPManagedObjectContext
@class CPManagedObjectModel

/* The generated accessors.  JavaScript has one kind of value, so there is
   one getter and one setter, where FreeCoreData has a pair for every
   scalar type a property can be declared with. */
function getValue(self, selector)
{
    var property = [[self entity] _propertyForSelector:selector];

    return [self valueForKey:[property name]];
}

function setValue(self, selector, newValue)
{
    var property = [[self entity] _propertyForSelector:selector];

    [self setValue:newValue forKey:[property name]];
}

function addObject(self, selector, value)
{
    var property = [[self entity] _propertyForSelector:selector],
        set = [self mutableSetValueForKey:[property name]];

    [set addObject:value];
}

function removeObject(self, selector, value)
{
    var property = [[self entity] _propertyForSelector:selector],
        set = [self mutableSetValueForKey:[property name]];

    [set removeObject:value];
}

function addObjectSet(self, selector, values)
{
    var property = [[self entity] _propertyForSelector:selector],
        set = [self mutableSetValueForKey:[property name]];

    [set unionSet:values];
}

function removeObjectSet(self, selector, values)
{
    var property = [[self entity] _propertyForSelector:selector],
        set = [self mutableSetValueForKey:[property name]];

    [set minusSet:values];
}

/* Returns YES when the IMP is one of the property accessors that the
   framework itself generates for modeled properties (as opposed to a
   custom accessor implemented by a CPManagedObject subclass). */
function _CPManagedObjectIMPIsGeneratedAccessor(/* IMP */ imp)
{
    return imp != nil && imp.CDGeneratedAccessor === YES;
}

/* The entities' selector maps (_selectorPropertyMap) are plain objects
   keyed by the selector, which is its name: filled when a model is
   attached, then added to as accessors are called. */

/* Adds the method unless the class has one of its own by that name, as
   the Objective-C runtime's class_addMethod does; Objective-J's replaces
   it. */
function appendMethodToList(/* Class */ aClass, /* CPString */ selectorName, /* IMP */ imp, /* Array */ types)
{
    var selector = CPSelectorFromString(selectorName),
        methods = aClass.method_list,
        index = 0;

    for (; index < methods.length; index++)
        if (sel_isEqual(method_getName(methods[index]), selector))
            return selector;

    /* A function of its own for each: in Objective-J the method is the
       function (it carries the method's name), so one function cannot be
       the method of two selectors. */
    var accessor = function(anObject, aSelector, aValue)
    {
        return imp(anObject, aSelector, aValue);
    };

    accessor.CDGeneratedAccessor = YES;
    class_addMethod(aClass, selector, accessor, types);

    return selector;
}

/* A relationship's custom setter usually only sets its primitive value,
   often as objects, and Core Data keeps the inverse in step all the same
   - whether the setter is called directly or by -setValue:forKey:.  So
   the class's setter is wrapped, once: the wrapper calls it, and the
   object then keeps the value by ID and tells the objects it left and
   joined (-_setValue:forRelationshipNamed:withSetter:selector: in
   CPManagedObject.j).  The relationship is found by name when the setter
   runs, since one class may serve the entities of several models. */
function wrapRelationshipSetter(/* Class */ aClass, /* Method */ setter, /* CPString */ propertyName)
{
    if (setter.CDRelationshipSetterWrapper === YES)
        return;

    var original = method_getImplementation(setter),
        selector = method_getName(setter),
        name = [propertyName copy];

    /* Put in the setter's place: a message is sent to the function in the
       class's table, which method_setImplementation() does not change. */
    var wrapper = function(object, _cmd, value)
    {
        [object _setValue:value forRelationshipNamed:name withSetter:original selector:selector];
    };

    wrapper.CDRelationshipSetterWrapper = YES;
    class_addMethod(aClass, selector, wrapper, setter.method_types);
}

/* The property-name candidates a generated accessor selector can
   stand for: "sourceText", "setSourceText:", "addTracksObject:",
   "removeTracksObject:", "addTracks:", "removeTracks:".  The inner
   name is tried both verbatim and with its first letter lowercased
   ("setURL:" names a property spelled "URL"). */
function appendPropertyNameCandidates(/* Array */ candidates, /* CPString */ selectorName)
{
    var inner = nil,
        length = selectorName.length;

    if (selectorName.indexOf(":") === -1)
    {
        candidates.push(selectorName);
        return;
    }

    if ([selectorName hasPrefix:@"set"] && [selectorName hasSuffix:@":"])
        inner = selectorName.substring(3, length - 1);
    else if ([selectorName hasPrefix:@"add"] && [selectorName hasSuffix:@"Object:"])
        inner = selectorName.substring(3, length - 7);
    else if ([selectorName hasPrefix:@"remove"] && [selectorName hasSuffix:@"Object:"])
        inner = selectorName.substring(6, length - 7);
    else if ([selectorName hasPrefix:@"add"] && [selectorName hasSuffix:@":"])
        inner = selectorName.substring(3, length - 1);
    else if ([selectorName hasPrefix:@"remove"] && [selectorName hasSuffix:@":"])
        inner = selectorName.substring(6, length - 1);

    if (inner == nil || inner.length === 0)
        return;

    candidates.push(inner);
    candidates.push(inner.charAt(0).toLowerCase() + inner.substring(1));
}

function indexIsOnlyOf(/* CPFetchIndexDescription */ index, /* CPPropertyDescription */ property)
{
    var elements = [index elements];

    if ([elements count] != 1)
        return NO;

    var element = elements[0];

    /* Apple's rule: an ascending binary index of the property alone,
       partial or not. */
    return [element collationType] == CPFetchIndexElementTypeBinary && [element isAscending] &&
           [[element propertyName] isEqualToString:[property name]];
}

@implementation CPEntityDescription : CPObject
{
    CPString             _className;
    CPString             _name;
    CPManagedObjectModel _model;
    /* Apple's -properties order is UNSPECIFIED - macOS returns
       dictionary hash order, not setProperties: order.  The port
       picks insertion order as its deterministic instance of
       "unspecified": the ordered array is the authoritative storage,
       the dictionary a name index over it.  Order-sensitive tooling
       (the code generator) must impose its own ordering either way. */
    CPMutableArray       _properties;
    CPMutableDictionary  _propertiesByName;
    CPMutableDictionary  _subentities;
    CPEntityDescription  _superentity;
    CPDictionary         _userInfo;
    id                   _versionHashModifier;
    CPString             _renamingIdentifier;
    Object               _selectorPropertyMap;
    id                   _rowLayout;   /* its property names, for its rows */
    CPSet                _propertyNamesWithCustomSetters;
    CPArray              _uniquenessConstraints;
    CPArray              _compoundIndexes;
    CPArray              _indexes;
    /* -propertiesByName, -attributesByName and -relationshipsByName, made
       once the entity is in use (-_setInstantiated); nil before. */
    CPDictionary         _cachedPropertiesByName;
    CPDictionary         _cachedAttributesByName;
    CPDictionary         _cachedRelationshipsByName;
    BOOL                 _isAbstract;
    BOOL                 _hasBeenInstantiated;
}

/* A new entity has empty collections, not missing ones: that is what
   Apple answers, and what code building a model in memory counts on --
   `[entity setProperties:[[entity properties] arrayByAddingObject:p]]`
   on a fresh entity added nothing when -properties was nil. */
- (id)init
{
    if (self = [super init])
    {
        _properties = [[CPMutableArray alloc] init];
        _propertiesByName = [[CPMutableDictionary alloc] init];
        _subentities = [[CPMutableDictionary alloc] init];
        _isAbstract = NO;
        _hasBeenInstantiated = NO;
    }

    return self;
}

- (id)initWithCoder:(CPCoder)coder
{
    if (![coder allowsKeyedCoding])
    {
        [CPException raise:CPInvalidArgumentException format:@"%@ can not initWithCoder:%@", [self class], [coder class]];
        return nil;
    }

    if (!(self = [super init]))
        return nil;

    _className = [coder decodeObjectForKey:@"NSClassNameForEntity"];

    /* A model compiled for Cocoa names Cocoa's class, which is
       CPManagedObject here (Xcode's momc leaves the name out, and
       FreeCoreData's writes it). */
    if (_className === @"NSManagedObject")
        _className = nil;
    _name = [coder decodeObjectForKey:@"NSEntityName"];
    _model = [coder decodeObjectForKey:@"NSManagedObjectModel"];

    /* NSProperties is a name->property dictionary, matching Apple's
       mom archives.  The port adds GSPropertyOrder (property names)
       so its own archive round trips keep -properties stable;
       archives without it fall back to name order - which is what
       Xcode's alphabetized model XML compiles to anyway. */
    var decodedProperties = [coder decodeObjectForKey:@"NSProperties"],
        order = [coder decodeObjectForKey:@"GSPropertyOrder"],
        index;

    _properties = [[CPMutableArray alloc] init];

    if ([decodedProperties isKindOfClass:[CPDictionary class]])
    {
        _propertiesByName = [decodedProperties mutableCopy];

        if (order == nil)
            order = [[decodedProperties allKeys] sortedArrayUsingSelector:@selector(compare:)];

        for (index = 0; index < [order count]; index++)
        {
            var property = [decodedProperties objectForKey:order[index]];

            if (property != nil)
                [_properties addObject:property];
        }
    }
    else
    {
        /* tolerate an array encoding: the array is its own order */
        _propertiesByName = [[CPMutableDictionary alloc] init];

        for (index = 0; index < [decodedProperties count]; index++)
        {
            [_properties addObject:decodedProperties[index]];
            [_propertiesByName setObject:decodedProperties[index] forKey:[decodedProperties[index] name]];
        }
    }

    _subentities = [coder decodeObjectForKey:@"NSSubentities"];
    _superentity = [coder decodeObjectForKey:@"NSSuperentity"];
    _userInfo = [coder decodeObjectForKey:@"NSUserInfo"];
    _versionHashModifier = [coder decodeObjectForKey:@"NSVersionHashModifier"];
    _renamingIdentifier = [coder decodeObjectForKey:@"NSRenamingIdentifier"];
    _uniquenessConstraints = [coder decodeObjectForKey:@"NSUniquenessConstraints"];
    _compoundIndexes = [coder decodeObjectForKey:@"NSCompoundIndexes"];

    /* Apple makes an index of every attribute archived as indexed, named
       after it, ahead of the archived indexes - which is how a compiled
       model comes to have a "title" index beside the "byTitle" its source
       declared.  One already archived under that name is not made twice,
       so a model survives being archived again unchanged. */
    var archived = [coder decodeObjectForKey:@"NSFetchIndexDescriptions"],
        names = [CPSet setWithArray:[archived valueForKey:@"name"] || []],
        indexes = [CPMutableArray array];

    for (index = 0; index < [_properties count]; index++)
    {
        var property = _properties[index];

        if ([property _takeIndexedFlag] && [property isKindOfClass:[CPAttributeDescription class]] &&
            ![names containsObject:[property name]])
            [indexes addObject:[self _singlePropertyIndexFor:property]];
    }

    if (archived != nil)
        [indexes addObjectsFromArray:archived];

    _hasBeenInstantiated = NO;
    [self setIndexes:indexes];

    /* Apple's momc only writes the flag when the entity is abstract. */
    _isAbstract = [coder decodeBoolForKey:@"NSIsAbstract"];
    _selectorPropertyMap = {};
    [self _installPropertyAccessors];

    return self;
}

/* Installs the generated accessor implementations
   (property/setProperty:, and add<Key>Object:-style mutators for
   to-manys) on the entity's managed object class, and fills the
   selector -> property map they dispatch through.  It runs while
   decoding a model and when the model is attached to a persistent store
   coordinator (see -_setInstantiated), so entities built in code answer
   a plain property message too.
   Idempotent: a method the class has is left alone and the map entries
   are simply rewritten. */
- (void)_installPropertyAccessors
{
    if (_className == nil)
        return;

    var aClass = CPClassFromString(_className);

    if (aClass == Nil)
        return;

    var map = {},
        key,
        index;

    if (_selectorPropertyMap != nil)
        for (key in _selectorPropertyMap)
            map[key] = _selectorPropertyMap[key];

    for (index = 0; index < [_properties count]; index++)
    {
        var property = _properties[index],
            propertyName = [property name];

        /* One still being decoded has no name yet: an archive decodes a
           property's entity while the property is half made (a model's
           relationship reaching its entity before the entity's own
           decoding), and the entity, decoded, installs its accessors. The
           property gets them when its model is attached to a coordinator
           (-_setInstantiated), as every property does. */
        if (![propertyName length])
            continue;

        var upperName = propertyName.charAt(0).toUpperCase() + propertyName.substring(1);

        map[appendMethodToList(aClass, propertyName, getValue, ["id"])] = property;
        map[appendMethodToList(aClass, @"set" + upperName + @":", setValue, ["void", "id"])] = property;

        if ([property isKindOfClass:[CPRelationshipDescription class]] && [property isToMany])
        {
            map[appendMethodToList(aClass, @"add" + upperName + @"Object:", addObject, ["void", "id"])] = property;
            map[appendMethodToList(aClass, @"remove" + upperName + @"Object:", removeObject, ["void", "id"])] = property;
            map[appendMethodToList(aClass, @"add" + upperName + @":", addObjectSet, ["void", "id"])] = property;
            map[appendMethodToList(aClass, @"remove" + upperName + @":", removeObjectSet, ["void", "id"])] = property;
        }
    }

    _selectorPropertyMap = map;

    /* The properties the class sets with a setter of its own, which
       -setValue:forKey: calls (see CPManagedObject.j): worked out once,
       here, rather than on every set - and from the class, not from an
       object, whose class key-value observing may have swapped for one
       with setters of its own. */
    var customSetters = [CPMutableSet set],
        propertiesByName = [self propertiesByName],
        propertyNames = [propertiesByName allKeys];

    for (index = 0; index < [propertyNames count]; index++)
    {
        var propertyName = propertyNames[index],
            setterName = @"set" + propertyName.charAt(0).toUpperCase() + propertyName.substring(1) + @":",
            setter = class_getInstanceMethod(aClass, CPSelectorFromString(setterName));

        if (setter && !_CPManagedObjectIMPIsGeneratedAccessor(method_getImplementation(setter)))
        {
            [customSetters addObject:propertyName];

            if ([[propertiesByName objectForKey:propertyName] isKindOfClass:[CPRelationshipDescription class]])
                wrapRelationshipSetter(aClass, setter, propertyName);
        }
    }

    if (![_propertyNamesWithCustomSetters isEqualToSet:customSetters])
        _propertyNamesWithCustomSetters = [customSetters copy];
}

/* Its property names, its own and inherited, for its rows' and objects'
   values; nil until it is in use. */
- (id)_rowLayout
{
    return _rowLayout;
}

/* Whether the entity's class sets the named property - its own or one it
   inherits - with a setter it implements itself, not a generated one. */
- (BOOL)_hasCustomSetterForPropertyNamed:(CPString)name
{
    return [_propertyNamesWithCustomSetters containsObject:name];
}

/* Called when the model this entity belongs to is attached to a
   persistent store coordinator: the entity is in use from here on
   (description setters refuse changes) and its accessor
   implementations must exist no matter how the entity was built. */
- (void)_setInstantiated
{
    _hasBeenInstantiated = YES;
    [self _installPropertyAccessors];
    /* Once: a model attached to another coordinator is the same model. */
    if (_cachedPropertiesByName == nil)
        [self _cachePropertiesByName];
}

/* -propertiesByName, -attributesByName and -relationshipsByName, kept once
   the entity is in use (made anew on every call until then): a read asks
   them for every row. */
- (void)_cachePropertiesByName
{
    _cachedPropertiesByName = nil;
    _cachedAttributesByName = nil;
    _cachedRelationshipsByName = nil;
    _rowLayout = nil;   /* each row keeps the one it was made with */

    if (!_hasBeenInstantiated)
        return;

    _cachedPropertiesByName = [[self _propertiesByNameIncludingInherited] copy];
    _rowLayout = [_cachedPropertiesByName allKeys];
    _cachedAttributesByName = [[self _propertiesByNameOfClass:[CPAttributeDescription class]] copy];
    _cachedRelationshipsByName = [[self _propertiesByNameOfClass:[CPRelationshipDescription class]] copy];
}

/* A property renamed: this entity's and its subentities' (which inherit
   it) made again. */
- (void)_forgetPropertiesByName
{
    [self _cachePropertiesByName];

    var subentities = [_subentities allValues];

    for (var index = 0; index < [subentities count]; index++)
        [subentities[index] _forgetPropertiesByName];
}

- (void)encodeWithCoder:(CPCoder)coder
{
    if (![coder allowsKeyedCoding])
        [CPException raise:CPInvalidArgumentException format:@"%@ can not encodeWithCoder:%@", [self class], [coder class]];

    if (_className != nil)
        [coder encodeObject:_className forKey:@"NSClassNameForEntity"];
    [coder encodeObject:_name forKey:@"NSEntityName"];
    [coder encodeConditionalObject:_model forKey:@"NSManagedObjectModel"];
    /* the Apple-shaped dictionary plus the port's order side-key (see
       initWithCoder:) */
    [coder encodeObject:_propertiesByName forKey:@"NSProperties"];
    [coder encodeObject:[_properties valueForKey:@"name"] forKey:@"GSPropertyOrder"];
    if ([_subentities count] > 0)
        [coder encodeObject:_subentities forKey:@"NSSubentities"];
    [coder encodeConditionalObject:_superentity forKey:@"NSSuperentity"];
    if (_userInfo != nil)
        [coder encodeObject:_userInfo forKey:@"NSUserInfo"];
    if (_versionHashModifier != nil)
        [coder encodeObject:_versionHashModifier forKey:@"NSVersionHashModifier"];
    if (_renamingIdentifier != nil)
        [coder encodeObject:_renamingIdentifier forKey:@"NSRenamingIdentifier"];
    if ([_uniquenessConstraints count] > 0)
        [coder encodeObject:_uniquenessConstraints forKey:@"NSUniquenessConstraints"];
    if ([_compoundIndexes count] > 0)
        [coder encodeObject:_compoundIndexes forKey:@"NSCompoundIndexes"];
    if ([_indexes count] > 0)
        [coder encodeObject:_indexes forKey:@"NSFetchIndexDescriptions"];
    /* Mirror Apple's momc: the flag is only written when YES. */
    if (_isAbstract)
        [coder encodeBool:YES forKey:@"NSIsAbstract"];
}

- (CPString)description
{
    return [CPString stringWithFormat:@"<CPEntityDescription %@>", _name];
}

- (CPPropertyDescription)_propertyForSelector:(SEL)selector
{
    var candidates = nil,
        entity = self;

    for (; entity; entity = [entity superentity])
    {
        var map = entity._selectorPropertyMap,
            result = map ? map[selector] : nil;

        if (result)
            return result;

        /* The names to try, made only when a map misses: every
           -valueForKey: comes here, and a read of many rows asks the same
           few. */
        if (candidates == nil)
        {
            candidates = [];
            appendPropertyNameCandidates(candidates, CPStringFromSelector(selector));
        }

        /* Name-based resolution: the map above is empty for entities
           built programmatically - the accessor name itself is the
           reliable identity. */
        for (var index = 0; index < candidates.length; index++)
        {
            result = [entity._propertiesByName objectForKey:candidates[index]];

            if (result)
            {
                /* Found by name: remembered under the selector, once the
                   entity is in use and its properties can no longer
                   change. */
                if (_hasBeenInstantiated && _selectorPropertyMap != nil && !_selectorPropertyMap[selector])
                    _selectorPropertyMap[selector] = result;

                return result;
            }
        }
    }

    return nil;
}

- (BOOL)_hasBeenInstantiated
{
    return _hasBeenInstantiated;
}

+ (CPEntityDescription)entityForName:(CPString)entityName inManagedObjectContext:(CPManagedObjectContext)context
{
    var entities = [[[context persistentStoreCoordinator] managedObjectModel] entitiesByName];

    return [entities objectForKey:entityName];
}

+ (id)insertNewObjectForEntityForName:(CPString)entityName inManagedObjectContext:(CPManagedObjectContext)context
{
    var entity = [self entityForName:entityName inManagedObjectContext:context],
        className = [entity managedObjectClassName],
        aClass;

    if (className)
    {
        aClass = CPClassFromString(className);

        /* Apple falls back rather than messaging Nil into a silent no-op
           (the fault-realization path already behaves this way). */
        if (aClass == Nil)
        {
            CPLog(@"Unable to find class %@ specified by entity %@ in the runtime, using CPManagedObject", className, [entity name]);
            aClass = [CPManagedObject class];
        }
    }
    else
    {
        CPLog(@"Entity %@ has no managedObjectClassName set, using CPManagedObject", [entity name]);
        aClass = [CPManagedObject class];
    }

    return [[aClass alloc] initWithEntity:entity insertIntoManagedObjectContext:context];
}

- (CPManagedObjectModel)managedObjectModel
{
    return _model;
}

- (CPString)name
{
    return _name;
}

- (BOOL)isAbstract
{
    return _isAbstract;
}

- (CPString)managedObjectClassName
{
    if (_className == nil)
        return @"CPManagedObject";

    return _className;
}

- (CPArray)properties
{
    /* Apple includes inherited properties, each once: the entity's own,
       then each superentity's it does not shadow.  Insertion order at
       every level - a deterministic instance of Apple's unspecified
       (dictionary-driven) order. */
    if (_superentity == nil)
        return [_properties copy];

    var result = [CPMutableArray arrayWithArray:_properties],
        names = {},
        index;

    for (index = 0; index < [_properties count]; index++)
        names[[_properties[index] name]] = YES;

    for (var check = _superentity; check != nil; check = check._superentity)
    {
        var inherited = check._properties;

        for (index = 0; index < [inherited count]; index++)
        {
            var name = [inherited[index] name];

            if (names[name] === YES)
                continue;

            names[name] = YES;
            [result addObject:inherited[index]];
        }
    }

    return result;
}

- (CPArray)subentities
{
    return [_subentities allValues];
}

- (CPDictionary)userInfo
{
    return (_userInfo != nil) ? _userInfo : [CPDictionary dictionary];
}

- (void)setName:(CPString)value
{
    if (_hasBeenInstantiated)
    {
        CPLog(@"Attempt to modify entity after instantiating it.");
        return;
    }

    var old = _name;

    value = [value copy];
    _name = value;
    /* The model looks its entities up by name; keep it in step. */
    if (_model != nil && old !== value)
        [_model _entity:self didChangeNameFrom:old];
}

/* Sent by -[CPManagedObjectModel setEntities:]: the model owns its
   entities. */
- (void)_setManagedObjectModel:(CPManagedObjectModel)model
{
    _model = model;
}

- (void)setAbstract:(BOOL)value
{
    if (_hasBeenInstantiated)
    {
        CPLog(@"Attempt to modify entity after instantiating it.");
        return;
    }

    _isAbstract = value;
}

- (void)setManagedObjectClassName:(CPString)value
{
    if (_hasBeenInstantiated)
    {
        CPLog(@"Attempt to modify entity after instantiating it.");
        return;
    }

    _className = [value copy];
}

- (void)setProperties:(CPArray)value
{
    if (_hasBeenInstantiated)
    {
        CPLog(@"Attempt to modify entity after instantiating it.");
        return;
    }

    var properties = [[CPMutableArray alloc] init],
        byName = [[CPMutableDictionary alloc] init],
        index;

    for (index = 0; index < [value count]; index++)
    {
        var property = value[index];

        [properties addObject:property];
        [byName setObject:property forKey:[property name]];
        [property _setEntity:self];
    }

    _properties = properties;
    _propertiesByName = byName;

    /* A property marked indexed before it joined: its index now. */
    for (index = 0; index < [_properties count]; index++)
        if ([_properties[index] _takeIndexedFlag])
            [self _property:_properties[index] setIndexed:YES];
}

/* Sent by -[CPPropertyDescription setName:] for a property of this entity. */
- (void)_property:(CPPropertyDescription)property didChangeNameFrom:(CPString)oldName
{
    if (oldName != nil && [_propertiesByName objectForKey:oldName] === property)
        [_propertiesByName removeObjectForKey:oldName];
    if ([property name] != nil)
        [_propertiesByName setObject:property forKey:[property name]];

    [self _forgetPropertiesByName];
}

- (void)setSubentities:(CPArray)value
{
    if (_hasBeenInstantiated)
    {
        CPLog(@"Attempt to modify entity after instantiating it.");
        return;
    }

    var table = [[CPMutableDictionary alloc] init];

    for (var index = 0; index < [value count]; index++)
    {
        var entity = value[index];

        [table setObject:entity forKey:[entity name]];
        entity._superentity = self;
    }

    _subentities = table;
}

- (void)setUserInfo:(CPDictionary)value
{
    if (_hasBeenInstantiated)
    {
        CPLog(@"Attempt to modify entity after instantiating it.");
        return;
    }

    _userInfo = [value copy];
}

- (CPEntityDescription)superentity
{
    return _superentity;
}

- (CPDictionary)subentitiesByName
{
    return (_subentities != nil) ? _subentities : [CPDictionary dictionary];
}

- (CPDictionary)_propertiesByNameOfClass:(Class)kind
{
    var result = [CPMutableDictionary dictionary],
        all = [self propertiesByName],
        names = [all allKeys];

    for (var index = 0; index < [names count]; index++)
    {
        var check = [all objectForKey:names[index]];

        if ([check isKindOfClass:kind])
            [result setObject:check forKey:[check name]];
    }

    return result;
}

- (CPDictionary)attributesByName
{
    if (_cachedAttributesByName != nil)
        return _cachedAttributesByName;

    return [self _propertiesByNameOfClass:[CPAttributeDescription class]];
}

- (CPDictionary)propertiesByName
{
    if (_cachedPropertiesByName != nil)
        return _cachedPropertiesByName;

    return [self _propertiesByNameIncludingInherited];
}

/* Apple includes inherited properties: an entity's propertiesByName covers
   its own properties plus those of every superentity (a subentity's own
   property shadows a same-named inherited one). */
- (CPDictionary)_propertiesByNameIncludingInherited
{
    if (_superentity == nil)
        return _propertiesByName;

    var result = [CPMutableDictionary dictionary];

    for (var check = self; check != nil; check = check._superentity)
    {
        var names = [check._propertiesByName allKeys];

        for (var index = 0; index < [names count]; index++)
            if ([result objectForKey:names[index]] == nil)
                [result setObject:[check._propertiesByName objectForKey:names[index]] forKey:names[index]];
    }

    return result;
}

- (CPDictionary)relationshipsByName
{
    if (_cachedRelationshipsByName != nil)
        return _cachedRelationshipsByName;

    return [self _propertiesByNameOfClass:[CPRelationshipDescription class]];
}

- (CPArray)relationshipsWithDestinationEntity:(CPEntityDescription)entity
{
    var result = [CPMutableArray array],
        properties = [self properties];

    /* Those that lead to entity - by their destination, not the entity
       that holds them - inherited ones included, as on Apple. */
    for (var index = 0; index < [properties count]; index++)
    {
        var check = properties[index];

        if ([check isKindOfClass:[CPRelationshipDescription class]] && [[check destinationEntity] isEqual:entity])
            [result addObject:check];
    }

    return result;
}

- (CPData)versionHash
{
    var components = [CPMutableArray array],
        propertyHashes = [CPMutableArray array],
        index;

    [components addObject:(_name != nil) ? _name : @""];
    [components addObject:_isAbstract ? @"1" : @"0"];
    if (_versionHashModifier != nil)
        [components addObject:_versionHashModifier];

    /* Matching Apple, uniqueness constraints form part of the version
       hash.  Attribute descriptions and name strings hash identically,
       and the component is only added when constraints exist so that
       models without any keep their historical hashes. */
    if ([_uniquenessConstraints count] > 0)
    {
        var normalized = [];

        for (index = 0; index < [_uniquenessConstraints count]; index++)
        {
            var constraint = _uniquenessConstraints[index],
                names = [];

            for (var element = 0; element < [constraint count]; element++)
                names.push([constraint[element] isKindOfClass:[CPString class]] ? constraint[element] : [constraint[element] name]);

            normalized.push(names.join(","));
        }

        [components addObject:@"constraints:" + normalized.join(";")];
    }

    /* name-sorted, not model-ordered: reordering properties must not
       change the version hash */
    var propertyNames = [[_propertiesByName allKeys] sortedArrayUsingSelector:@selector(compare:)];

    for (index = 0; index < [propertyNames count]; index++)
    {
        var property = [_propertiesByName objectForKey:propertyNames[index]];

        /* Transient properties are never persisted, so they play no part
           in store compatibility: adding or removing one must not demand
           a migration. */
        if ([property isTransient])
            continue;

        var bytes = [[property versionHash] bytes],
            hex = @"";

        for (var byteIndex = 0; byteIndex < bytes.length; byteIndex++)
            hex += (bytes[byteIndex] < 16 ? "0" : "") + bytes[byteIndex].toString(16);

        [propertyHashes addObject:hex];
    }

    [components addObjectsFromArray:propertyHashes];

    return _CPCoreDataDigestForComponents(components);
}

- (CPString)versionHashModifier
{
    return _versionHashModifier;
}

/* An array of arrays; each inner array holds CPAttributeDescriptions or
   attribute-name strings whose combined value must be unique per
   instance.  Matching Apple, the constraints are part of the entity's
   version hash.  NOTE: the built-in stores do not enforce the
   constraints yet - the model metadata is exposed for store
   implementations (and tooling) to consume. */
- (CPArray)uniquenessConstraints
{
    return (_uniquenessConstraints != nil) ? _uniquenessConstraints : [CPArray array];
}

- (void)setUniquenessConstraints:(CPArray)value
{
    if (_hasBeenInstantiated)
    {
        CPLog(@"Attempt to modify entity after instantiating it.");
        return;
    }

    _uniquenessConstraints = [value copy];
}

/* Deprecated on Apple (replaced by fetch indexes); the setter is a no-op
   there and the getter returns an empty array.  This port stores the
   value for callers that still use the API. */
- (CPArray)compoundIndexes
{
    return (_compoundIndexes != nil) ? _compoundIndexes : [CPArray array];
}

- (void)setCompoundIndexes:(CPArray)value
{
    if (_hasBeenInstantiated)
    {
        CPLog(@"Attempt to modify entity after instantiating it.");
        return;
    }

    _compoundIndexes = [value copy];
}

/* The entity's fetch indexes (CPFetchIndexDescription), its own and not
   its superentity's.  Setting them makes each one this entity's.  An
   index takes no part in the version hash. */
- (CPArray)indexes
{
    return (_indexes != nil) ? _indexes : [CPArray array];
}

- (void)setIndexes:(CPArray)value
{
    if (_hasBeenInstantiated)
    {
        CPLog(@"Attempt to modify entity after instantiating it.");
        return;
    }

    var index;

    value = [value copy];

    for (index = 0; index < [_indexes count]; index++)
        if ([_indexes[index] entity] === self && ![value containsObjectIdenticalTo:_indexes[index]])
            [_indexes[index] _setEntity:nil];

    for (index = 0; index < [value count]; index++)
        [value[index] _setEntity:self];

    _indexes = value;
}

/* An index of one property, named after it: what -setIndexed: makes. */
- (CPFetchIndexDescription)_singlePropertyIndexFor:(CPPropertyDescription)property
{
    var element = [[CPFetchIndexElementDescription alloc] initWithProperty:property collationType:CPFetchIndexElementTypeBinary];

    return [[CPFetchIndexDescription alloc] initWithName:[property name] elements:[CPArray arrayWithObject:element]];
}

- (BOOL)_propertyIsIndexed:(CPPropertyDescription)property
{
    for (var index = 0; index < [_indexes count]; index++)
        if (indexIsOnlyOf(_indexes[index], property))
            return YES;

    return NO;
}

- (void)_property:(CPPropertyDescription)property setIndexed:(BOOL)value
{
    if (value == [self _propertyIsIndexed:property])
        return;

    var indexes = [CPMutableArray arrayWithArray:[self indexes]];

    if (value)
        [indexes addObject:[self _singlePropertyIndexFor:property]];
    else
    {
        var all = [indexes copy];

        for (var index = 0; index < [all count]; index++)
            if (indexIsOnlyOf(all[index], property))
                [indexes removeObjectIdenticalTo:all[index]];
    }

    [self setIndexes:indexes];
}

- (void)setVersionHashModifier:(CPString)value
{
    if (_hasBeenInstantiated)
    {
        CPLog(@"Attempt to modify entity after instantiating it.");
        return;
    }

    _versionHashModifier = [value copy];
}

/* Apple semantics: an unset renaming identifier reads as the name;
   the raw value stays nil so serializers can tell "defaulted" from
   "explicitly set".  Does not participate in the version hash. */
- (CPString)renamingIdentifier
{
    return (_renamingIdentifier != nil) ? _renamingIdentifier : _name;
}

- (void)setRenamingIdentifier:(CPString)value
{
    _renamingIdentifier = [value copy];
}

/* Whether the receiver is entity or a subentity of it, by identity. */
- (BOOL)isKindOfEntity:(CPEntityDescription)entity
{
    return [self _isKindOfEntity:entity];
}

- (BOOL)_isKindOfEntity:(CPEntityDescription)other
{
    for (var check = self; check != nil; check = check._superentity)
        if (check === other)
            return YES;

    return NO;
}

@end
