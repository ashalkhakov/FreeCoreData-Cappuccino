/*
 * CPManagedObject.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSManagedObject.m.
 * Copyright (c) 2008 Dan Knapp
 * Portions Copyright (c) Christopher J. W. Lloyd / Cocotron Project (https://github.com/cjwl/cocotron)
 *
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CoreDataUtilities.j"
@import "CoreDataErrors.j"
@import "CDValueMap.j"
@import "CPOrderedSet.j"
@import "CPManagedObjectID.j"
@import "CPEntityDescription.j"
@import "CPAttributeDescription.j"
@import "CPRelationshipDescription.j"
@import "CPAtomicStoreCacheNode.j"
@import "CPIncrementalStore.j"
@import "CPIncrementalStoreNode.j"
@import "CPManagedObjectSet.j"
@import "CPManagedObjectSetEnumerator.j"
@import "CPManagedObjectMutableSet.j"

@class CPManagedObjectContext
@class CPManagedObject

/* The members of a collection, as an array to go through: an array's own,
   a set's, an ordered set's or one of the framework's views'; none for
   nil. */
function CDMembers(/* id */ collection)
{
    if (collection == nil)
        return [];

    if ([collection isKindOfClass:[CPArray class]])
        return collection;

    return [collection allObjects];
}

/* Placeholder stored under a to-many key in _committedValues while the
   relationship is still a fault.  To-many relationships cost their
   newValueForRelationship: round trip only when actually accessed
   (matching Apple - no N+1 while merely browsing rows); to-one
   relationships are part of the row snapshot and resolve while the row
   fault fires (also matching Apple - see
   _committedValuesFromIncrementalStore:).  Resolved and replaced by
   -primitiveValueForKey:.  One for each relationship, shared by every
   object's unread to-many of it: the relationship keeps it. */
@implementation CDRelationshipFault : CPObject
{
    CPRelationshipDescription _relationship;
}

- (id)initWithRelationship:(CPRelationshipDescription)relationship
{
    if (self = [super init])
        _relationship = relationship;

    return self;
}

- (CPRelationshipDescription)relationship
{
    return _relationship;
}

@end

/* Mutable proxy handed out by -mutableOrderedSetValueForKey:.  Like
   CPManagedObjectMutableSet it goes through the public accessors on
   every operation (copy, mutate, set back), so change tracking and
   inverse maintenance happen exactly as for -setValue:forKey:. */
@implementation CDManagedObjectMutableOrderedSet : CPMutableOrderedSet
{
    CPManagedObject _object;
    CPString        _key;
}

- (id)initWithManagedObject:(CPManagedObject)object key:(CPString)key
{
    _object = object;
    _key = [key copy];

    return self;
}

- (CPOrderedSet)_current
{
    /* Read through the PRIMITIVE value (an array of object IDs) rather
       than -valueForKey:, which hands out this proxy itself - the live
       view must not recurse into itself. */
    var resolved = [CPMutableOrderedSet orderedSet],
        context = [_object managedObjectContext],
        members = CDMembers([_object primitiveValueForKey:_key]);

    /* By ID, as the framework keeps it - or, inside a custom setter that
       stored objects, until -setValue:forKey: has made them IDs (see
       there), as objects. */
    for (var index = 0; index < members.length; index++)
        [resolved addObject:[members[index] isKindOfClass:[CPManagedObject class]] ? members[index] : [context objectWithID:members[index]]];

    return resolved;
}

- (CPUInteger)count
{
    return [[self _current] count];
}

- (id)objectAtIndex:(CPUInteger)index
{
    return [[self _current] objectAtIndex:index];
}

- (CPUInteger)indexOfObject:(id)object
{
    return [[self _current] indexOfObject:object];
}

- (void)insertObject:(id)object atIndex:(CPUInteger)index
{
    var ordered = [[self _current] mutableCopy];

    [ordered insertObject:object atIndex:index];
    [_object _setModeledValue:ordered forKey:_key];
}

- (void)removeObjectAtIndex:(CPUInteger)index
{
    var ordered = [[self _current] mutableCopy];

    [ordered removeObjectAtIndex:index];
    [_object _setModeledValue:ordered forKey:_key];
}

- (void)replaceObjectAtIndex:(CPUInteger)index withObject:(id)object
{
    var ordered = [[self _current] mutableCopy];

    [ordered replaceObjectAtIndex:index withObject:object];
    [_object _setModeledValue:ordered forKey:_key];
}

@end

/* A relationship value with each ID in replacements (temporary ID ->
   permanent ID, a CDValueMap) replaced; the value itself when it holds
   none. */
function CDValueReplacingObjectIDs(value, replacements)
{
    if ([value isKindOfClass:[CPManagedObjectID class]])
    {
        var replacement = [replacements objectForKey:value];

        return (replacement != nil) ? replacement : value;
    }

    if ([value isKindOfClass:[CPSet class]] || [value isKindOfClass:[CPArray class]] || [value isKindOfClass:[CPOrderedSet class]])
    {
        var members = CDMembers(value),
            changed = NO,
            index;

        for (index = 0; index < members.length; index++)
            if ([members[index] isKindOfClass:[CPManagedObjectID class]] && [replacements objectForKey:members[index]] != nil)
            {
                changed = YES;
                break;
            }

        if (!changed)
            return value;

        var replaced = [];

        for (index = 0; index < members.length; index++)
            replaced.push(CDValueReplacingObjectIDs(members[index], replacements));

        if ([value isKindOfClass:[CPOrderedSet class]])
            return [CPMutableOrderedSet orderedSetWithArray:replaced];

        if ([value isKindOfClass:[CPArray class]])
            return replaced;

        return [CPMutableSet setWithArray:replaced];
    }

    return value;
}

/* An object's ID, or the ID itself: a pending relationship value may
   hold either. */
function CDIDOf(objectOrID)
{
    return [objectOrID isKindOfClass:[CPManagedObject class]] ? [objectOrID objectID] : objectOrID;
}

function CDIDsOf(collection)
{
    var members = CDMembers(collection),
        ids = [];

    for (var index = 0; index < members.length; index++)
        ids.push(CDIDOf(members[index]));

    return ids;
}

/* Whether value, the pending change of property, is the value saved:
   a to-one as its object's ID, a to-many as the IDs of its members.  An
   unfired to-many is not fired to tell, so a change to it counts. */
function CDValueIsCommitted(property, value, committed)
{
    if (committed == nil)
        committed = [CPNull null];

    if (value === [CPNull null] || committed === [CPNull null])
        return value === committed;

    if ([committed isKindOfClass:[CDRelationshipFault class]])
        return NO;

    if (![property isKindOfClass:[CPRelationshipDescription class]])
        return [value isEqual:committed];

    if (![property isToMany])
        return [CDIDOf(value) isEqual:committed];

    if ([property isOrdered])
        return [CDIDsOf(value) isEqualToArray:CDMembers(committed)];

    return [[CPSet setWithArray:CDIDsOf(value)] isEqualToSet:[CPSet setWithArray:CDMembers(committed)]];
}

/* A value as Apple's -changedValues and -committedValuesForKeys: give it:
   a relationship's objects, not the object IDs the framework keeps them
   by (a to-many as a set, or an ordered set where it is ordered); nothing
   as CPNull. */
function CDPublicValue(context, property, value)
{
    if (value == nil || value === [CPNull null])
        return [CPNull null];

    if (![property isKindOfClass:[CPRelationshipDescription class]])
        return value;

    if (![property isToMany])
        return ([value isKindOfClass:[CPManagedObjectID class]] && context != nil) ? [context objectWithID:value] : value;

    var objects = [property isOrdered] ? [CPMutableOrderedSet orderedSet] : [CPMutableSet set],
        members = CDMembers(value);

    for (var index = 0; index < members.length; index++)
        [objects addObject:([members[index] isKindOfClass:[CPManagedObjectID class]] && context != nil) ? [context objectWithID:members[index]] : members[index]];

    return objects;
}

/* A relationship's value as the framework keeps it: a to-one as its
   object's ID, a to-many as a fresh mutable set - an array when ordered -
   of its members' IDs. */
function CDRelationshipValueByID(relationship, value)
{
    if (![relationship isToMany])
        return CDIDOf(value);

    var ids = CDIDsOf(value);

    if ([relationship isOrdered])
        return CDDistinctMembers(ids);

    return [CPMutableSet setWithArray:ids];
}

/* The members in their order, each once: told apart by their keys (an
   ID's is its value), not by a search of those before. */
function CDDistinctMembers(members)
{
    var distinct = [],
        seen = new Set();

    for (var index = 0; index < members.length; index++)
    {
        var key = CDValueMapKey(members[index]);

        if (!seen.has(key))
        {
            seen.add(key);
            distinct.push(members[index]);
        }
    }

    return distinct;
}

function _validationError(code, object, key, value, description)
{
    var userInfo = [CPMutableDictionary dictionary];

    if (object != nil)
        [userInfo setObject:object forKey:CPValidationObjectErrorKey];
    if (key != nil)
        [userInfo setObject:key forKey:CPValidationKeyErrorKey];
    if (value != nil)
        [userInfo setObject:value forKey:CPValidationValueErrorKey];
    if (description != nil)
        [userInfo setObject:description forKey:CPLocalizedDescriptionKey];

    return [CPError errorWithDomain:CPCocoaErrorDomain code:code userInfo:userInfo];
}

function _valueIsEmpty(property, value)
{
    if (value == nil || value === [CPNull null])
        return YES;

    if ([property isKindOfClass:[CPRelationshipDescription class]] && [property isToMany])
        return ![value count];

    return NO;
}

@implementation CPManagedObject : CPObject
{
    CPManagedObjectID      _objectID;
    CPManagedObjectContext _context;
    BOOL                   _isFault;
    CPMutableDictionary    _committedValues;
    CPMutableDictionary    _changedValues;
    int                    _storeVersion;
    /* The row a fetch read for this fault, until its first read takes it,
       and how many writes its store had made then. */
    id                     _prefetchedRow;
    int                    _prefetchedGeneration;
    /* The coordinator's row cache, while this object holds its row there
       (registered in a root context under a permanent ID): let go of when
       it is unregistered. */
    id                     _rowCacheHold;

    /* Port only: its row, or relationships of it, asked of a store that
       takes its time and not here yet (CDAwaitedValues.j). */
    BOOL                   _awaitsRow;
    BOOL                   _arriving;
    JSObject               _awaitedRelationships;
    /* And what its relationships were saved as, by ID, until the store
       has been asked for them again and has answered. */
    JSObject               _savedRelationships;
}

/* A modelled property is read and written through the model, never
   through an instance variable of the same name (_context, _isFault). */
+ (BOOL)accessInstanceVariablesDirectly
{
    return NO;
}

- (id)init
{
    CPLog.error(@"Error - can't initialize a CPManagedObject with -init");
    return nil;
}

- (id)initWithObjectID:(CPManagedObjectID)objectID managedObjectContext:(CPManagedObjectContext)context
{
    var entity = [objectID entity],
        className = [entity managedObjectClassName],
        aClass = CPClassFromString(className);

    if (!aClass)
    {
        CPLog.warn(@"Unable to find class %@ specified by entity %@ in the runtime, using CPManagedObject,objectID=%@", className, [entity name], objectID);

        aClass = [CPManagedObject class];
    }

    if (self.isa !== aClass)
        self = [aClass alloc];

    _objectID = [objectID copy];
    _context = context;
    _committedValues = nil;
    /* Made at the first change (-_changes): most objects a fetch brings
       are only read. */
    _changedValues = nil;
    _isFault = YES;
    _storeVersion = 0;

    return self;
}

- (id)initWithEntity:(CPEntityDescription)entity insertIntoManagedObjectContext:(CPManagedObjectContext)context
{
    var objectID = [[CPManagedObjectID alloc] initWithEntity:entity];

    if ((self = [self initWithObjectID:objectID managedObjectContext:context]) == nil)
        return nil;

    var attributes = [entity attributesByName],
        keys = [attributes allKeys];

    for (var index = 0; index < keys.length; index++)
    {
        var value = [[attributes objectForKey:keys[index]] defaultValue];

        if (value != nil)
            [self setPrimitiveValue:value forKey:keys[index]];
    }

    [context insertObject:self];

    _isFault = NO;

    [self awakeFromInsert];

    return self;
}

/* What changed, made when first needed. */
- (CPMutableDictionary)_changes
{
    if (_changedValues == nil)
        _changedValues = [[CPMutableDictionary alloc] init];

    return _changedValues;
}

/* As on Apple, identity: a context has one object for a row, and an
   inserted object's ID changes when it is saved (see _setObjectID:). */
- (BOOL)isEqual:(id)other
{
    return other === self;
}

/* The permanent ID its store gave, for the temporary one it had. */
- (void)_setObjectID:(CPManagedObjectID)objectID
{
    _objectID = [objectID copy];
}

/* Relationship values name related objects by ID: those an inserted
   object had are the permanent ones once saved. */
- (void)_replaceObjectIDs:(CDValueMap)replacements
{
    var keys = (_changedValues != nil) ? [_changedValues allKeys] : [],
        index;

    for (index = 0; index < keys.length; index++)
    {
        var value = [_changedValues objectForKey:keys[index]],
            replaced = CDValueReplacingObjectIDs(value, replacements);

        if (replaced !== value)
            [_changedValues setObject:replaced forKey:keys[index]];
    }

    keys = (_committedValues != nil) ? [_committedValues allKeys] : [];

    for (index = 0; index < keys.length; index++)
    {
        var value = [_committedValues objectForKey:keys[index]],
            replaced = CDValueReplacingObjectIDs(value, replacements);

        if (replaced !== value)
            [_committedValues setObject:replaced forKey:keys[index]];
    }
}

- (CPEntityDescription)entity
{
    return [_objectID entity];
}

- (CPManagedObjectID)objectID
{
    return _objectID;
}

- (id)self
{
    return self;
}

- (CPManagedObjectContext)managedObjectContext
{
    return _context;
}

- (BOOL)isInserted
{
    return !![_context _hasInsertedObject:self];
}

- (BOOL)isUpdated
{
    return !![_context _hasUpdatedObject:self] && ![_context _hasInsertedObject:self];
}

- (BOOL)isDeleted
{
    return !![_context _hasDeletedObject:self];
}

- (BOOL)hasChanges
{
    return [self isInserted] || [self isDeleted] || [self isUpdated] || [_changedValues count] > 0;
}

- (BOOL)isFault
{
    return _isFault;
}

- (void)_setFault:(BOOL)isFault
{
    _isFault = isFault;

    /* Turned into a fault again (refreshed): read again, not from a fetch. */
    if (isFault)
        _prefetchedRow = nil;
}

/* As Apple's row cache keeps a row while an object holds it: the object
   holds it, and it goes with the object. */
- (void)_holdPrefetchedRow:(CPIncrementalStoreNode)row generation:(int)generation
{
    if (!_isFault)
        return;

    _prefetchedRow = row;
    _prefetchedGeneration = generation;
}

- (BOOL)hasFaultForRelationshipNamed:(CPString)key
{
    if (_isFault)
        return YES;

    if ([_changedValues objectForKey:key] != nil)
        return NO;

    return !![[_committedValues objectForKey:key] isKindOfClass:[CDRelationshipFault class]];
}

- (void)awakeFromFetch
{
}

- (void)awakeFromInsert
{
}

- (void)prepareForDeletion
{
}

/* The names of the persistent properties whose pending value is not the
   saved one: what -changedValues gives, without making its values
   objects - for the framework's own callers, which want only the names.

   Persistent properties only, matching Apple's documentation and its
   behavior (Mac-arbitrated): a transient change dirties the object -
   -hasChanges says so - but is never reported here. */
- (CPArray)_changedPersistentKeys
{
    if (![_changedValues count])
        return [];

    var properties = [[self entity] propertiesByName],
        committed = [self isInserted] ? nil : [self _committedValues],
        names = [_changedValues allKeys],
        keys = [];

    for (var index = 0; index < names.length; index++)
    {
        var name = names[index],
            property = [properties objectForKey:name];

        if ([property isTransient])
            continue;

        if (committed != nil && CDValueIsCommitted(property, [_changedValues objectForKey:name], [committed objectForKey:name]))
            continue;

        keys.push(name);
    }

    return keys;
}

- (CPDictionary)changedValues
{
    var properties = [[self entity] propertiesByName],
        changed = [CPMutableDictionary dictionary],
        names = [self _changedPersistentKeys];

    for (var index = 0; index < names.length; index++)
        [changed setObject:CDPublicValue(_context, [properties objectForKey:names[index]], [_changedValues objectForKey:names[index]]) forKey:names[index]];

    return changed;
}

- (BOOL)hasPersistentChangedValues
{
    return [[self _changedPersistentKeys] count] > 0;
}

- (CPMutableDictionary)_committedValuesFromIncrementalStore:(CPIncrementalStore)store
{
    var nodeError = nil,
        node,
        coordinator = [_context persistentStoreCoordinator],
        rowCache = [coordinator _rowCache];

    /* The row its fetch read, unless the store has written since; else,
       as Apple's, the row the coordinator keeps, if the context's
       stalenessInterval allows its age; else the store's, kept. */
    if (_prefetchedRow != nil && [store respondsToSelector:@selector(_writeGeneration)] &&
        [store _writeGeneration] === _prefetchedGeneration)
    {
        node = _prefetchedRow;
        [rowCache setRow:node forObjectID:[self objectID]];
    }
    else if ((node = [rowCache rowForObjectID:[self objectID] staleness:[_context stalenessInterval]]) == nil)
    {
        node = [store newValuesForObjectWithID:[self objectID] withContext:_context error:@ref(nodeError)];

        /* Port only: a store that takes its time has not got the row.  The
           object is empty, and a fault still, until it arrives
           (-_rowDidArrive:). */
        if (node == nil && (_awaitsRow || [_context _awaitRowOfObject:self fromStore:store]))
        {
            _awaitsRow = YES;

            return [CPMutableDictionary dictionary];
        }

        [rowCache setRow:node forObjectID:[self objectID]];
    }

    _prefetchedRow = nil;

    /* The version these values are, for the optimistic lock of the next
       save. */
    if (node != nil)
        _storeVersion = [node version];

    var storedValues = [CPMutableDictionary dictionary],
        /* propertiesByName includes inherited properties, [entity properties]
           does not. */
        properties = [[[self entity] propertiesByName] allValues];

    for (var index = 0; index < properties.length; index++)
    {
        var property = properties[index],
            name = [property name];

        /* The store neither has nor answers for transient properties: a
           transient to-one must not cost a newValueForRelationship round
           trip, and a transient to-many must not be seeded as a
           store-backed fault.  Absent from the snapshot, they read as nil
           until set. */
        if ([property isTransient])
            continue;

        if ([property isKindOfClass:[CPAttributeDescription class]])
        {
            var value = [node valueForPropertyDescription:property];

            if (value != nil && value !== [CPNull null])
                [storedValues setObject:value forKey:name];
        }
        else if ([property isKindOfClass:[CPRelationshipDescription class]])
        {
            if (![property isToMany])
            {
                var value = [node valueForPropertyDescription:property];

                /* A to-one missing from the node is resolved NOW, as part of
                   completing the row snapshot - Apple does the same.  CPNull
                   is the store saying there is none, and is not asked
                   again. */
                if (value == nil)
                {
                    var relationshipError = nil;

                    value = [store newValueForRelationship:property forObjectWithID:[self objectID] withContext:_context error:@ref(relationshipError)];

                    if (value == nil && [self _awaitRelationship:property fromStore:store])
                        value = [self _savedValueOfRelationship:property];   /* port only */
                }

                if (value != nil && value !== [CPNull null])
                    [storedValues setObject:value forKey:name];
            }
            else
            {
                /* To-many relationships stay faults while the row loads - one
                   newValueForRelationship: round trip happens on first ACCESS,
                   not here (matching Apple's laziness; avoids N+1 fetches). */
                [storedValues setObject:[property _toManyFaultOfClass:[CDRelationshipFault class]] forKey:name];
            }
        }
    }

    return storedValues;
}

/* A fault that has just been filled wakes. */
- (void)_awakeIfFault
{
    if (!_isFault)
        return;

    _isFault = NO;
    /* Changes made in awakeFromFetch are not undoable (Apple disables
       undo registration around it). */
    [_context _disableUndoRegistration];
    [self awakeFromFetch];
    [_context _enableUndoRegistration];
}

- (CPMutableDictionary)_committedValues
{
    /* Values already realized or seeded (a child context seeds them
       after saving into its parent) win over every lazy source. */
    if (_committedValues != nil)
        return _committedValues;

    /* A child context realizes committed values from its PARENT's
       current state, exactly as a root context realizes them from a
       store; the recursion bottoms out at the root.  A temporary-ID
       object the parent has never seen is an unsaved local insert:
       nothing committed. */
    var parent = [_context parentContext];

    if (parent != nil)
    {
        var oid = [self objectID];

        if ([oid isTemporaryID] && [parent objectRegisteredForID:oid] == nil)
            return nil;

        var snapshot = [[parent objectWithID:oid] _snapshotOfCurrentValuesChangedOnly:NO],
            storedValues = [CPMutableDictionary dictionary],
            keys = [snapshot allKeys];

        for (var index = 0; index < keys.length; index++)
        {
            var value = [snapshot objectForKey:keys[index]];

            if (value !== [CPNull null])
                [storedValues setObject:value forKey:keys[index]];
        }

        _committedValues = storedValues;
        [self _awakeIfFault];

        return _committedValues;
    }

    if ([[self objectID] isTemporaryID])
        return nil;

    var store = [[self objectID] persistentStore];

    if ([store isKindOfClass:[CPIncrementalStore class]])
    {
        _committedValues = [self _committedValuesFromIncrementalStore:store];

        if (!_awaitsRow)   /* port only: it wakes when its row arrives */
            [self _awakeIfFault];

        return _committedValues;
    }

    var node = [_context _cacheNodeForObjectID:[self objectID]],
        propertyCache = [node propertyCache],
        storedValues = [CPMutableDictionary dictionary],
        /* propertiesByName includes inherited properties, [entity properties]
           does not. */
        properties = [[[self entity] propertiesByName] allValues];

    for (var index = 0; index < properties.length; index++)
    {
        var property = properties[index],
            name = [property name];

        if ([property isKindOfClass:[CPAttributeDescription class]])
        {
            var value = [propertyCache objectForKey:name];

            if (value != nil)
                [storedValues setObject:value forKey:name];
        }
        else if ([property isKindOfClass:[CPRelationshipDescription class]])
        {
            var indirectValue = [propertyCache objectForKey:name];

            if (indirectValue != nil)
            {
                var value;

                if (![property isToMany])
                    value = [indirectValue objectID];
                else
                {
                    var nodes = CDMembers(indirectValue);

                    value = [property isOrdered] ? [CPMutableArray array] : [CPMutableSet set];

                    for (var each = 0; each < nodes.length; each++)
                        [value addObject:[nodes[each] objectID]];
                }

                [storedValues setObject:value forKey:name];
            }
        }
    }

    _committedValues = storedValues;
    [self _awakeIfFault];

    return _committedValues;
}

- (CPDictionary)_cachedCommittedValues
{
    return _committedValues;
}

/* --- Nested-context value transport --------------------------------

   Canonical snapshot shape (the committed-values shape): attributes
   as plain values, to-ones as CPManagedObjectIDs, to-manys as
   CPMutableSet/CPMutableArray of IDs, CPNull for an explicit nil, an
   unfired CDRelationshipFault carried through as-is (it resolves
   against the store, which holds exactly the saved state it stands
   for). */

- (CPDictionary)_snapshotOfCurrentValuesChangedOnly:(BOOL)changedOnly
{
    var snapshot = [CPMutableDictionary dictionary],
        properties = [[self entity] propertiesByName],
        committed = changedOnly ? nil : [self _committedValues],
        names = [properties allKeys];

    for (var index = 0; index < names.length; index++)
    {
        var name = names[index],
            property = [properties objectForKey:name];

        if (![property isKindOfClass:[CPAttributeDescription class]] &&
            ![property isKindOfClass:[CPRelationshipDescription class]])
            continue;

        var value = [_changedValues objectForKey:name];

        if (value == nil)
        {
            if (changedOnly)
                continue;

            value = [committed objectForKey:name];

            if (value == nil)
                continue;
        }

        if (value === [CPNull null] || [value isKindOfClass:[CDRelationshipFault class]])
        {
            [snapshot setObject:value forKey:name];
            continue;
        }

        if ([property isKindOfClass:[CPRelationshipDescription class]])
        {
            if (![property isToMany])
                [snapshot setObject:CDIDOf(value) forKey:name];
            else
                [snapshot setObject:[property isOrdered] ? CDIDsOf(value) : [CPMutableSet setWithArray:CDIDsOf(value)] forKey:name];

            continue;
        }

        [snapshot setObject:value forKey:name];
    }

    return snapshot;
}

/* The key-value changes absorbing snapshot (a child's save) makes to this
   object, as its observers are to be told of them, before the values
   change: for each key whose value differs, a dictionary - its key, and
   for a to-many a CPKeyValueSetMutationKind and the objects it adds or
   removes; one that does both is a removal (with the members "between")
   and then an addition.  A value the same as this object's is no
   change, as on Apple. */
- (CPArray)_changeNoticesForSnapshot:(CPDictionary)snapshot
{
    var properties = [[self entity] propertiesByName],
        notices = [],
        names = [snapshot allKeys];

    for (var index = 0; index < names.length; index++)
    {
        var name = names[index],
            property = [properties objectForKey:name],
            value = [snapshot objectForKey:name];

        if (property == nil || [value isKindOfClass:[CDRelationshipFault class]])
            continue;

        if (value === [CPNull null])
            value = nil;

        var current = [self primitiveValueForKey:name];

        if (![property isKindOfClass:[CPRelationshipDescription class]])
        {
            if (current !== value && !(current == nil && value == nil) && ![current isEqual:value])
                notices.push([CPDictionary dictionaryWithObject:name forKey:@"key"]);

            continue;
        }

        if (![property isToMany])
        {
            if (!(current == nil && value == nil) && ![CDIDOf(current) isEqual:value])
                notices.push([CPDictionary dictionaryWithObject:name forKey:@"key"]);

            continue;
        }

        var currentIDs = CDIDsOf(current);

        if ([property isOrdered])
        {
            if (![currentIDs isEqualToArray:CDMembers(value)])
                notices.push([CPDictionary dictionaryWithObject:name forKey:@"key"]);

            continue;
        }

        var added = [CPMutableSet setWithArray:CDMembers(value)],
            removed = [CPMutableSet setWithArray:currentIDs];

        [added minusSet:[CPSet setWithArray:currentIDs]];
        [removed minusSet:[CPSet setWithArray:CDMembers(value)]];

        if (![added count] && ![removed count])
            continue;

        /* Members taken away, then members added, as Apple tells of them: a
           to-many that does both passes through its members without the
           removed ones ("between"), which the context sets first. */
        if ([removed count] > 0)
        {
            var objects = [CPMutableSet set],
                between = [CPMutableSet setWithArray:currentIDs],
                removedIDs = [removed allObjects];

            for (var each = 0; each < removedIDs.length; each++)
                [objects addObject:[_context objectWithID:removedIDs[each]]];

            [between minusSet:removed];

            var notice = [CPMutableDictionary dictionary];

            [notice setObject:name forKey:@"key"];
            [notice setObject:CPKeyValueMinusSetMutation forKey:@"mutation"];
            [notice setObject:objects forKey:@"objects"];
            [notice setObject:([added count] > 0) ? between : [CPNull null] forKey:@"between"];
            notices.push(notice);
        }

        if ([added count] > 0)
        {
            var objects = [CPMutableSet set],
                addedIDs = [added allObjects];

            for (var each = 0; each < addedIDs.length; each++)
                [objects addObject:[_context objectWithID:addedIDs[each]]];

            var notice = [CPMutableDictionary dictionary];

            [notice setObject:name forKey:@"key"];
            [notice setObject:CPKeyValueUnionSetMutation forKey:@"mutation"];
            [notice setObject:objects forKey:@"objects"];
            notices.push(notice);
        }
    }

    return notices;
}

/* Parent-side injection of a child's saved values: straight into the
   changed-values storage, in the internal representation - to-one
   values and to-many members stay CPManagedObjectIDs, exactly as
   -setValue:forKey: would store them.  No KVO, no undo capture, no
   inverse maintenance - the child already maintained inverses and pushes
   every affected object explicitly. */
- (void)_absorbChangedValuesFromSnapshot:(CPDictionary)snapshot
{
    var properties = [[self entity] propertiesByName],
        names = [snapshot allKeys];

    for (var index = 0; index < names.length; index++)
    {
        var name = names[index],
            value = [snapshot objectForKey:name],
            property = [properties objectForKey:name];

        if (value === [CPNull null])
        {
            [[self _changes] setObject:[CPNull null] forKey:name];
            continue;
        }

        if ([value isKindOfClass:[CDRelationshipFault class]])
            continue;   /* unchanged saved state; nothing to absorb */

        if ([property isKindOfClass:[CPRelationshipDescription class]] && [property isToMany])
        {
            var members = CDMembers(value);

            [[self _changes] setObject:[property isOrdered] ? [CPMutableArray arrayWithArray:members] : [CPMutableSet setWithArray:members] forKey:name];
            continue;
        }

        [[self _changes] setObject:value forKey:name];
    }
}

/* Child-side bookkeeping after saving into the parent: the given full
   snapshot (or one built now) becomes the committed base and the
   changed values are cleared - NOT invalidated, which would re-realize
   from a store that does not have this data until the root saves. */
- (void)_promoteCurrentValuesToCommitted:(CPDictionary)fullSnapshot
{
    if (fullSnapshot == nil)
        fullSnapshot = [self _snapshotOfCurrentValuesChangedOnly:NO];

    var storedValues = [CPMutableDictionary dictionary],
        keys = [fullSnapshot allKeys];

    for (var index = 0; index < keys.length; index++)
    {
        var value = [fullSnapshot objectForKey:keys[index]];

        if (value !== [CPNull null])
            [storedValues setObject:value forKey:keys[index]];
    }

    _committedValues = storedValues;
    [_changedValues removeAllObjects];
    _isFault = NO;
}

- (void)_invalidateCommittedValues
{
    _committedValues = nil;
    _savedRelationships = nil;
    /* Whatever is read next is the row as it then stands. */
    _storeVersion = 0;
}

- (int)_storeVersion
{
    return _storeVersion;
}

- (void)_setStoreVersion:(int)version
{
    _storeVersion = version;
}

/* Post-save reset: the committed snapshot re-realizes from the store,
   which knows nothing of transient properties - their current values
   (changed if a change is pending, committed otherwise) are lifted
   out first and folded back in afterwards, so a transient attribute
   or relationship keeps its value across a save exactly as a
   persistent one does. */
- (void)_resetCommittedValuesAfterSavePreservingTransients
{
    [self _resetCommittedValuesAfterSaveFromRow:nil generation:0];
}

/* The same, from the row the store has just written, when the context
   read it with the others it saved; used if the store has made no write
   since. */
- (void)_resetCommittedValuesAfterSaveFromRow:(CPIncrementalStoreNode)row generation:(int)generation
{
    var properties = [[self entity] propertiesByName],
        names = [properties allKeys],
        transients = nil;

    for (var index = 0; index < names.length; index++)
    {
        var name = names[index];

        if (![[properties objectForKey:name] isTransient])
            continue;

        var value = [_changedValues objectForKey:name];

        if (value == nil)
            value = [_committedValues objectForKey:name];

        if (value == nil || value === [CPNull null])
            continue;   /* absent and explicitly-nil both mean nil */

        if (transients == nil)
            transients = [CPMutableDictionary dictionary];

        [transients setObject:value forKey:name];
    }

    var savedRelationships = [self _relationshipsAsSaved];

    [self _discardChangedValues];
    [self _invalidateCommittedValues];
    _savedRelationships = savedRelationships;

    if (row != nil)
    {
        _prefetchedRow = row;
        _prefetchedGeneration = generation;
    }

    [self _committedValues];

    if (transients != nil)
    {
        if (_committedValues == nil)
            _committedValues = [CPMutableDictionary dictionary];

        [_committedValues addEntriesFromDictionary:transients];
    }
}

- (void)_discardChangedValues
{
    [_changedValues removeAllObjects];
}

- (CPDictionary)committedValuesForKeys:(CPArray)keys
{
    /* As Apple's: each property asked for (every one, for nil keys) with
       its saved value - nil as CPNull, a relationship's as its objects -
       and nothing for an object never saved. */
    var committed = [self _committedValues],
        properties = [[self entity] propertiesByName],
        result = [CPMutableDictionary dictionary],
        index;

    if (committed == nil)
        return result;

    if (keys == nil)
    {
        /* Unfired to-many faults are omitted rather than fired - asking
           for everything must not cost one store round trip per to-many
           relationship. */
        var names = [properties allKeys];

        for (index = 0; index < names.length; index++)
        {
            var property = [properties objectForKey:names[index]],
                value = [committed objectForKey:names[index]];

            if ([property isTransient] || [value isKindOfClass:[CDRelationshipFault class]])
                continue;

            [result setObject:CDPublicValue(_context, property, value) forKey:names[index]];
        }

        return result;
    }

    for (index = 0; index < keys.length; index++)
    {
        var property = [properties objectForKey:keys[index]],
            object = [committed objectForKey:keys[index]];

        if (property == nil)
            continue;

        /* An explicitly requested to-many fires its fault. */
        if ([object isKindOfClass:[CDRelationshipFault class]])
            object = [self _resolveRelationshipFault:object forKey:keys[index]];

        [result setObject:CDPublicValue(_context, property, object) forKey:keys[index]];
    }

    return result;
}

- (void)didSave
{
}

- (void)willTurnIntoFault
{
}

- (void)didTurnIntoFault
{
}

- (void)willSave
{
}

- (id)valueForKey:(CPString)key
{
    if (!key)
        return [self valueForUndefinedKey:nil];

    var selector = CPSelectorFromString(key),
        property = [[self entity] _propertyForSelector:selector],
        propertyName = [property name];

    /* A custom accessor implemented by the subclass (e.g. a computed
       transient property) takes precedence over the modeled storage.
       Standard KVC finds and invokes it. */
    if (property != nil && [self respondsToSelector:selector] &&
        !_CPManagedObjectIMPIsGeneratedAccessor([self methodForSelector:selector]))
        return [super valueForKey:key];

    if ([property isKindOfClass:[CPAttributeDescription class]])
    {
        [self willAccessValueForKey:propertyName];

        var result = [self primitiveValueForKey:propertyName];

        [self didAccessValueForKey:propertyName];

        return result;
    }
    else if ([property isKindOfClass:[CPRelationshipDescription class]])
    {
        [self willAccessValueForKey:propertyName];

        var result = [self primitiveValueForKey:propertyName];

        if (result != nil)
        {
            if ([property isToMany])
            {
                if ([property isOrdered])
                    /* Live mutable view, same policy as the unordered case
                       below: reads track the relationship, mutations route
                       through -setValue:forKey:. */
                    result = [[CDManagedObjectMutableOrderedSet alloc] initWithManagedObject:self key:propertyName];
                else
                    /* Live mutable view - reads track the relationship,
                       mutations route through -setValue:forKey:.
                       Deliberate divergence: Apple's faulting set accepts
                       in-place mutation but silently skips inverse
                       maintenance and change tracking; the port routes
                       because an array controller mutates a bound
                       contentSet in place (see CPManagedObjectSet.j). */
                    result = [[CPManagedObjectSet alloc] initWithManagedObject:self key:propertyName];
            }
            else if (![result isKindOfClass:[CPManagedObject class]])
                /* An object, not its ID, inside a custom setter that stored
                   one: -setValue:forKey: makes it an ID after (see there),
                   but an observer told of the change reads it before. */
                result = [_context objectWithID:result];
        }

        [self didAccessValueForKey:propertyName];

        return result;
    }

    return [super valueForKey:key];
}

/* A relationship holds a row of the same context.  An object of another
   context, or one that has left its context - deleted before it was ever
   saved - is refused, as on Apple, rather than saved as a relationship to
   a row that will never exist. */
- (void)_requireSameContextAs:(id)object forRelationship:(CPString)name
{
    /* A relationship value may arrive as an object or, from the framework's
       own paths, as an object ID; only an object carries a context to
       check. */
    if (![object isKindOfClass:[CPManagedObject class]])
        return;

    if ([object managedObjectContext] === _context)
        return;

    [CPException raise:CPInvalidArgumentException
                format:@"Illegal attempt to establish a relationship '%@' between objects in different contexts (source = %@, destination = %@)", name, self, object];
}

- (void)_setManagedObjectContext:(CPManagedObjectContext)context
{
    _context = context;
}

/* The object, not the context, knows whether it holds its row.  (On
   FreeCoreData it lets go of it when it is freed; here its context tells
   it to, when it lets go of the object.) */
- (void)_holdRowInCache:(id)rowCache
{
    if (_rowCacheHold != nil || rowCache == nil)
        return;

    _rowCacheHold = rowCache;
    [rowCache holdObjectID:_objectID];
}

- (void)_letGoOfRow
{
    var rowCache = _rowCacheHold;

    if (rowCache == nil)
        return;

    _rowCacheHold = nil;
    [rowCache releaseObjectID:_objectID];
}

/* As KVC has it, and as on Apple: a modelled property whose setter the
   class implements itself is set by calling that setter - from bindings,
   an array controller, undo, -setValue:forKey: in app code - so a setter
   that does more than store the value is not bypassed.  Generated setters
   come back here and are not custom. */
- (void)setValue:(id)value forKey:(CPString)key
{
    var property = [[self entity] _propertyForSelector:CPSelectorFromString(key)];

    if (property != nil && [[self entity] _hasCustomSetterForPropertyNamed:[property name]])
    {
        [super setValue:value forKey:key];
        return;
    }

    [self _setValue:value forKey:key property:property];
}

/* A relationship's custom setter, called directly or by -setValue:forKey:
   (CPEntityDescription.j wraps it to come here): it stores its value -
   usually with -setPrimitiveValue:forKey:, often as objects - and, as on
   Apple, the inverse is kept in step as for a generated one.  So the
   value is kept by ID afterwards, as the framework keeps it, and the
   objects it left and joined are told. */
- (void)_setValue:(id)value forRelationshipNamed:(CPString)name withSetter:(IMP)setter selector:(SEL)selector
{
    var relationship = [[[self entity] propertiesByName] objectForKey:name];

    if (![relationship isKindOfClass:[CPRelationshipDescription class]])
    {
        setter(self, selector, value);
        return;
    }

    [self _requireSameContextAsValue:value forRelationship:relationship];

    var previous = CDRelationshipValueByID(relationship, [self primitiveValueForKey:name]);

    setter(self, selector, value);

    var stored = [_changedValues objectForKey:name],
        current = CDRelationshipValueByID(relationship, [self primitiveValueForKey:name]);

    if (stored != nil && stored !== [CPNull null])
        [self setPrimitiveValue:current forKey:name];

    [self _detachInverseOf:relationship from:previous keeping:current];
    [self _attachInverseOf:relationship to:current];
}

- (void)_requireSameContextAsValue:(id)value forRelationship:(CPRelationshipDescription)relationship
{
    if ([relationship isToMany])
    {
        var members = CDMembers(value);

        for (var index = 0; index < members.length; index++)
            [self _requireSameContextAs:members[index] forRelationship:[relationship name]];
    }
    else
        [self _requireSameContextAs:value forRelationship:[relationship name]];
}

/* The objects the receiver named under relationship (previous, by ID)
   and no longer names (current) no longer name it under the inverse. One
   it still names is left alone, and its observers hear nothing: as on
   Apple, a record's vehicle set to the vehicle it has changes nothing of
   the vehicle's records, and a list of them keeps what is chosen. */
- (void)_detachInverseOf:(CPRelationshipDescription)relationship from:(id)previous keeping:(id)current
{
    var inverse = [relationship inverseRelationship],
        inverseName = [inverse name];

    if (inverse == nil || previous == nil)
        return;

    var allPrevious = [relationship isToMany] ? CDMembers(previous) : [previous],
        allCurrent = [relationship isToMany] ? CDMembers(current) : ((current == nil) ? [] : [current]);

    var kept = new Set();

    for (var index = 0; index < allCurrent.length; index++)
        kept.add(CDValueMapKey(allCurrent[index]));

    for (var index = 0; index < allPrevious.length; index++)
    {
        var previousID = allPrevious[index];

        if (kept.has(CDValueMapKey(previousID)))
            continue;

        var previousObject = [_context objectWithID:previousID];

        /* One that does not name it (any more) has nothing to change: no
           pending copy of its to-many made, its observers told nothing. */
        if ([inverse isToMany])
        {
            if (![[previousObject primitiveValueForKey:inverseName] containsObject:[self objectID]])
                continue;
        }
        else if (![[previousObject primitiveValueForKey:inverseName] isEqual:[self objectID]])
            continue;

        [previousObject willChangeValueForKey:inverseName];

        if ([inverse isToMany])
            [[previousObject _pendingToManyForKey:inverseName ordered:[inverse isOrdered]] removeObject:[self objectID]];
        else
            [previousObject setPrimitiveValue:nil forKey:inverseName];

        [previousObject didChangeValueForKey:inverseName];
    }
}

/* The objects the receiver names under relationship (current, by ID)
   name it under the inverse. One that names it already is left alone, its
   observers told nothing. */
- (void)_attachInverseOf:(CPRelationshipDescription)relationship to:(id)current
{
    var inverse = [relationship inverseRelationship],
        inverseName = [inverse name],
        propertyName = [relationship name];

    if (inverse == nil)
        return;

    var allValues = [relationship isToMany] ? CDMembers(current).slice() : ((current == nil) ? [] : [current]);

    for (var index = 0; index < allValues.length; index++)
    {
        var valueID = allValues[index],
            relValue = [_context objectWithID:valueID];

        /* Asked of its value as it stands, not of a pending copy made to ask:
           a copy made and left unchanged is a change no save clears (the
           object is not updated), and every refresh keeps it over the store's
           - a to-many frozen as it was. */
        if ([inverse isToMany])
        {
            if ([[relValue primitiveValueForKey:inverseName] containsObject:[self objectID]])
                continue;
        }
        else if ([[relValue primitiveValueForKey:inverseName] isEqual:[self objectID]])
            continue;

        [relValue willChangeValueForKey:inverseName];

        if ([inverse isToMany])
        {
            var collection = [relValue _pendingToManyForKey:inverseName ordered:[inverse isOrdered]];

            if (![collection containsObject:[self objectID]])
                [collection addObject:[self objectID]];
        }
        else
        {
            /* As on Apple, an object that joins the receiver leaves the one
               its to-one inverse named before: a product added to a category
               is no longer among its old category's products, a partner's
               old partner has none. */
            var ownerID = [relValue primitiveValueForKey:inverseName];

            if (ownerID != nil && ![ownerID isEqual:[self objectID]])
            {
                var owner = [_context objectWithID:ownerID];

                [owner willChangeValueForKey:propertyName];

                if ([relationship isToMany])
                    [[owner _pendingToManyForKey:propertyName ordered:[relationship isOrdered]] removeObject:valueID];
                else
                    [owner setPrimitiveValue:nil forKey:propertyName];

                [owner didChangeValueForKey:propertyName];
            }

            [relValue setPrimitiveValue:[self objectID] forKey:inverseName];
        }

        [relValue didChangeValueForKey:inverseName];
    }
}

/* -setValue:forKey: without the custom setters: what the framework's own
   paths - the collection proxies, the delete rules, a store's copy - set,
   as Apple's do. */
- (void)_setModeledValue:(id)value forKey:(CPString)key
{
    [self _setValue:value forKey:key property:[[self entity] _propertyForSelector:CPSelectorFromString(key)]];
}

- (void)_setValue:(id)value forKey:(CPString)key property:(CPPropertyDescription)property
{
    var propertyName = [property name];

    if ([property isKindOfClass:[CPAttributeDescription class]])
    {
        [self willChangeValueForKey:propertyName];
        [self setPrimitiveValue:value forKey:propertyName];
        [self didChangeValueForKey:propertyName];
        return;
    }
    else if ([property isKindOfClass:[CPRelationshipDescription class]])
    {
        [self _requireSameContextAsValue:value forRelationship:property];

        var valueByID = CDRelationshipValueByID(property, value);

        [self _detachInverseOf:property from:CDRelationshipValueByID(property, [self primitiveValueForKey:propertyName]) keeping:valueByID];

        [self willChangeValueForKey:propertyName];
        [self setPrimitiveValue:valueByID forKey:propertyName];
        [self didChangeValueForKey:propertyName];

        [self _attachInverseOf:property to:valueByID];
        return;
    }

    [super setValue:value forKey:key];
}

/* Every modeled mutation funnels through will/didChangeValueForKey: -
   the public setters, the collection proxies (which copy, mutate and
   set back), and inverse maintenance on the other object all emit it -
   so this is the single choke point where the context can snapshot the
   pre-change value for the undo manager. */
- (void)willChangeValueForKey:(CPString)key
{
    if (!_arriving)   /* port only: values arriving are no change of the object's */
        [_context _object:self willChangeValueForKey:key];

    [super willChangeValueForKey:key];
}

/* And after it, the context told that the object changed - as Apple's
   objects tell theirs, rather than the context observing every property
   of every object it has. */
- (void)didChangeValueForKey:(CPString)key
{
    [super didChangeValueForKey:key];

    if (!_arriving)
        [_context _object:self didChangeValueForKey:key];
}

- (void)didChangeValueForKey:(CPString)key withSetMutation:(CPKeyValueSetMutationKind)mutation usingObjects:(CPSet)objects
{
    [super didChangeValueForKey:key withSetMutation:mutation usingObjects:objects];
    [_context _object:self didChangeValueForKey:key];
}

- (void)didChange:(CPKeyValueChange)change valuesAtIndexes:(CPIndexSet)indexes forKey:(CPString)key
{
    [super didChange:change valuesAtIndexes:indexes forKey:key];
    [_context _object:self didChangeValueForKey:key];
}

- (CPMutableSet)mutableSetValueForKey:(CPString)key
{
    return [[CPManagedObjectMutableSet alloc] initWithManagedObject:self key:key];
}

- (CPMutableOrderedSet)mutableOrderedSetValueForKey:(CPString)key
{
    return [[CDManagedObjectMutableOrderedSet alloc] initWithManagedObject:self key:key];
}

/* Fires a lazy relationship fault: asks the store, replaces the
   placeholder in _committedValues with the real value - a set of object
   IDs for a to-many, a single object ID for a to-one - and returns it
   (nil when the store answers with nothing; the placeholder is removed
   so the answer is cached either way). */
- (id)_resolveRelationshipFault:(CDRelationshipFault)fault forKey:(CPString)key
{
    var store = [[self objectID] persistentStore],
        relationshipError = nil,
        value = [store newValueForRelationship:[fault relationship] forObjectWithID:[self objectID] withContext:_context error:@ref(relationshipError)],
        committed = _committedValues;

    /* Port only: not here yet, and empty until it is - or, after a save,
       as it was saved. */
    if (value == nil && [self _awaitRelationship:[fault relationship] fromStore:store])
    {
        var savedValue = [self _savedValueOfRelationship:[fault relationship]];

        if (savedValue != nil)
        {
            [committed setObject:savedValue forKey:key];

            return savedValue;
        }

        if (![[fault relationship] isToMany])
        {
            [committed removeObjectForKey:key];
            return nil;
        }

        var none = [[fault relationship] isOrdered] ? [CPMutableArray array] : [CPMutableSet set];

        [committed setObject:none forKey:key];

        return none;
    }

    if (value == nil || value === [CPNull null])
    {
        [committed removeObjectForKey:key];
        return nil;
    }

    if (![[fault relationship] isToMany])
    {
        [committed setObject:value forKey:key];
        return value;
    }

    var members = CDMembers(value),
        relatedIDs;

    /* Ordered to-many keeps the store's order in an array; unordered
       stays a set. */
    if ([[fault relationship] isOrdered])
        relatedIDs = CDDistinctMembers(members);
    else
        relatedIDs = [CPMutableSet setWithArray:members];

    [committed setObject:relatedIDs forKey:key];

    return relatedIDs;
}

/* Port only.  Whether the relationship's value has been asked of a store
   that takes its time: it is empty until then, and the store is not
   asked again. */
- (BOOL)_awaitRelationship:(CPRelationshipDescription)relationship fromStore:(CPIncrementalStore)store
{
    var key = [relationship name];

    if (_awaitedRelationships != nil && _awaitedRelationships[key])
        return YES;

    if (_awaitedRelationships == nil)
        _awaitedRelationships = {};

    _awaitedRelationships[key] = true;

    if ([_context _awaitRelationship:relationship ofObject:self fromStore:store])
        return YES;

    delete _awaitedRelationships[key];

    return NO;
}

/* Port only.  The relationships of an object just saved, by name, as they
   were saved: those set or read, of a store that takes its time, which
   may have to ask for them again.  One changed since the save was asked
   for is not among them: its value is not what was saved, and is the
   object's pending one again when the save ends. */
- (JSObject)_relationshipsAsSaved
{
    if (![[[self objectID] persistentStore] respondsToSelector:@selector(prepareValueForRelationship:forObjectWithID:withContext:completionHandler:)])
        return nil;

    var relationships = [[[self entity] relationshipsByName] allValues],
        changedSince = [_context _keysChangedSinceSaveOfObject:self],
        result = {};

    for (var index = 0; index < relationships.length; index++)
    {
        var name = [relationships[index] name],
            value = [_changedValues objectForKey:name];

        if (value == nil)
            value = [_committedValues objectForKey:name];

        if (value == nil || value === [CPNull null] || [value isKindOfClass:[CDRelationshipFault class]] ||
            [relationships[index] isTransient] || changedSince.indexOf(name) !== -1)
            continue;

        result[name] = value;
    }

    return result;
}

/* Port only.  What the last save left the relationship as, while the
   store is asked for it again; nil when that is not known. */
- (id)_savedValueOfRelationship:(CPRelationshipDescription)relationship
{
    var value = (_savedRelationships != nil) ? _savedRelationships[[relationship name]] : nil;

    return (value !== undefined) ? value : nil;
}

/* Port only.  Whether the object's row - its attributes and its
   to-ones - has been asked of a store that takes its time and is not
   here yet: the object reads as empty until it is. */
- (BOOL)_awaitsRow
{
    return !!_awaitsRow;
}

/* Port only.  The same of a relationship the store answers apart from
   the row, a to-many's members above all: YES from when the
   relationship was first read (which asks the store for it) until it
   arrives, or is known not to.  Until then a to-many reads as empty,
   and this is how to tell that from one that has no members; whoever
   observes the key is told when it arrives.  NO for a relationship
   nobody has read yet, and for a store that answers at once. */
- (BOOL)_awaitsRelationshipForKey:(CPString)key
{
    return _awaitedRelationships != nil && !!_awaitedRelationships[key];
}

/* The row has arrived, or will not: the object is read again from the
   store, which has it now, and those who observe it are told. */
- (void)_rowDidArrive:(CPError)error
{
    if (!_awaitsRow)
        return;

    _awaitsRow = NO;

    if (error != nil)
        return;

    var properties = [[[self entity] propertiesByName] allValues],
        keys = [],
        index;

    for (index = 0; index < properties.length; index++)
        if (![properties[index] isTransient] && [_changedValues objectForKey:[properties[index] name]] == nil)
            keys.push([properties[index] name]);

    /* Its observers are told; its context is not, of a change: the
       object is not changed by it. */
    _arriving = YES;

    try
    {
        for (index = 0; index < keys.length; index++)
            [self willChangeValueForKey:keys[index]];

        [self _invalidateCommittedValues];

        for (index = keys.length - 1; index >= 0; index--)
            [self didChangeValueForKey:keys[index]];
    }
    finally
    {
        _arriving = NO;
    }
}

/* The same of a relationship.  Members added to a to-many while it was
   not here are added to those that came, and those taken out of it - as
   it was saved, after a save - are taken out of them. */
- (void)_relationshipDidArrive:(CPRelationshipDescription)relationship error:(CPError)error
{
    var key = [relationship name];

    if (_awaitedRelationships == nil || !_awaitedRelationships[key])
        return;

    delete _awaitedRelationships[key];

    if (_savedRelationships != nil)
        delete _savedRelationships[key];

    if (error != nil || _committedValues == nil || _awaitsRow)
        return;

    _arriving = YES;

    try
    {
        [self willChangeValueForKey:key];
        [self _takeArrivedRelationship:relationship];
        [self didChangeValueForKey:key];
    }
    finally
    {
        _arriving = NO;
    }
}

- (void)_takeArrivedRelationship:(CPRelationshipDescription)relationship
{
    var key = [relationship name],
        pending = [_changedValues objectForKey:key],
        before = [_committedValues objectForKey:key];

    if ([relationship isToMany])
    {
        [_committedValues setObject:[relationship _toManyFaultOfClass:[CDRelationshipFault class]] forKey:key];

        if (pending != nil && pending !== [CPNull null])
        {
            /* Told apart by their keys: a search of an array for each is
               slow for a long to-many. */
            var keysOf = function(members)
            {
                return new Set(members.map(CDValueMapKey));
            };

            var wanted = CDMembers(pending),
                known = (before == nil || [before isKindOfClass:[CDRelationshipFault class]]) ? [] : CDMembers(before),
                arrived = CDMembers([self _resolveRelationshipFault:[_committedValues objectForKey:key] forKey:key]),
                wantedKeys = keysOf(wanted),
                knownKeys = keysOf(known),
                arrivedKeys = keysOf(arrived),
                merged = [];

            for (var index = 0; index < arrived.length; index++)
            {
                var memberKey = CDValueMapKey(arrived[index]);

                if (wantedKeys.has(memberKey) || !knownKeys.has(memberKey))
                    merged.push(arrived[index]);
            }

            for (var index = 0; index < wanted.length; index++)
            {
                var memberKey = CDValueMapKey(wanted[index]);

                if (!knownKeys.has(memberKey) && !arrivedKeys.has(memberKey))
                    merged.push(wanted[index]);
            }

            [_changedValues setObject:[relationship isOrdered] ? merged : [CPMutableSet setWithArray:merged] forKey:key];
        }
    }
    else
    {
        var store = [[self objectID] persistentStore],
            value = [store newValueForRelationship:relationship forObjectWithID:[self objectID] withContext:_context error:nil];

        if (value != nil && value !== [CPNull null])
            [_committedValues setObject:value forKey:key];
        else
            [_committedValues removeObjectForKey:key];
    }
}

/* A to-many's members, to be changed in place by inverse maintenance:
   its pending value - a copy of the saved one made pending first, so that
   the saved value stays what was saved (for -committedValuesForKeys:, a
   rollback) and the change is one this object has, which a child context
   hands its parent with the others. */
- (id)_pendingToManyForKey:(CPString)key ordered:(BOOL)ordered
{
    var pending = [_changedValues objectForKey:key];

    if (pending != nil && pending !== [CPNull null])
        return pending;

    var members = CDMembers([self primitiveValueForKey:key]);

    pending = ordered ? [CPMutableArray arrayWithArray:members] : [CPMutableSet setWithArray:members];
    [[self _changes] setObject:pending forKey:key];

    return pending;
}

- (id)primitiveValueForKey:(CPString)key
{
    var result = [_changedValues objectForKey:key];

    if (result == nil)
        result = [[self _committedValues] objectForKey:key];

    if ([result isKindOfClass:[CDRelationshipFault class]])
        result = [self _resolveRelationshipFault:result forKey:key];

    if (result === [CPNull null] || result === undefined)
        result = nil;

    /* A to-many with nothing in it is empty, not nil, as on Apple: an
       object just made has no value for it yet, and reading one is no
       change. */
    if (result == nil)
    {
        var relationship = [[[self entity] relationshipsByName] objectForKey:key];

        if ([relationship isToMany])
            result = [relationship isOrdered] ? [CPArray array] : [CPSet set];
    }

    return result;
}

- (void)setPrimitiveValue:(id)value forKey:(CPString)key
{
    /* An explicit nil must shadow the committed value, so it is recorded
       as CPNull rather than removed from the pending changes. */
    if (value == nil)
        value = [CPNull null];

    [[self _changes] setObject:value forKey:key];
}

/* Private: drops the pending change for key so the committed value shows
   through again (used by merge policies, not part of Apple's API). */
- (void)_discardChangedValueForKey:(CPString)key
{
    [_changedValues removeObjectForKey:key];
}

/* The value is a reference (@ref), as on Cocoa, and may be replaced by a
   custom -validate<Key>:error: method, which is called when the class
   has one: Cappuccino's key-value coding has no validation of its own. */
- (BOOL)validateValue:(@ref)value forKey:(CPString)key error:(@ref)error
{
    var property = [[[self entity] propertiesByName] objectForKey:key];

    if (property != nil)
    {
        var checkValue = value ? @deref(value) : nil;

        if (![property isOptional] && _valueIsEmpty(property, checkValue))
        {
            if (error)
                @deref(error) = _validationError(CPValidationMissingMandatoryPropertyError, self, key, nil, [CPString stringWithFormat:@"%@ is a required value.", key]);

            return NO;
        }

        if ([property isKindOfClass:[CPRelationshipDescription class]])
        {
            if ([property isToMany] && checkValue != nil && checkValue !== [CPNull null])
            {
                var count = [checkValue count];

                if ([property minCount] > 0 && count < [property minCount])
                {
                    if (error)
                        @deref(error) = _validationError(CPValidationRelationshipLacksMinimumCountError, self, key, checkValue, [CPString stringWithFormat:@"%@ has too few related objects.", key]);

                    return NO;
                }

                if ([property maxCount] > 0 && count > [property maxCount])
                {
                    if (error)
                        @deref(error) = _validationError(CPValidationRelationshipExceedsMaximumCountError, self, key, checkValue, [CPString stringWithFormat:@"%@ has too many related objects.", key]);

                    return NO;
                }
            }
        }

        if (checkValue != nil && checkValue !== [CPNull null])
        {
            var predicates = [property validationPredicates] || [],
                warnings = [property validationWarnings] || [];

            for (var index = 0; index < predicates.length; index++)
            {
                var predicate = predicates[index],
                    valid = NO;

                try
                {
                    valid = [predicate evaluateWithObject:checkValue];
                }
                catch (e)
                {
                    valid = NO;
                }

                if (!valid)
                {
                    var warning = (index < warnings.length) ? warnings[index] : [CPString stringWithFormat:@"%@ failed validation.", key];

                    if (error)
                    {
                        var predicateError = _validationError(CPManagedObjectValidationError, self, key, checkValue, warning),
                            userInfo = [CPMutableDictionary dictionary];

                        [userInfo addEntriesFromDictionary:[predicateError userInfo]];
                        [userInfo setObject:predicate forKey:CPValidationPredicateErrorKey];
                        @deref(error) = [CPError errorWithDomain:CPCocoaErrorDomain code:CPManagedObjectValidationError userInfo:userInfo];
                    }

                    return NO;
                }
            }
        }
    }

    /* Dispatches to custom -validate<Key>:error: methods when implemented. */
    var validator = CPSelectorFromString(@"validate" + key.charAt(0).toUpperCase() + key.substring(1) + @":error:");

    if ([self respondsToSelector:validator])
        return !![self performSelector:validator withObject:value withObject:error];

    return YES;
}

- (BOOL)_validatePropertiesWithError:(@ref)error
{
    var properties = [[self entity] propertiesByName],
        keys = [properties allKeys],
        errors = [];

    for (var index = 0; index < keys.length; index++)
    {
        var key = keys[index],
            property = [properties objectForKey:key];

        if (![property isKindOfClass:[CPAttributeDescription class]] &&
            ![property isKindOfClass:[CPRelationshipDescription class]])
            continue;

        /* Port only: a relationship nobody has read or changed is as its
           store has it; a store that takes its time is not asked for it,
           and the save made to wait, to be told so. */
        if ([_changedValues objectForKey:key] == nil
            && [[_committedValues objectForKey:key] isKindOfClass:[CDRelationshipFault class]]
            && [[_objectID persistentStore] respondsToSelector:@selector(prepareValueForRelationship:forObjectWithID:withContext:completionHandler:)])
            continue;

        var value = [self primitiveValueForKey:key],
            keyError = nil;

        if (![self validateValue:@ref(value) forKey:key error:@ref(keyError)])
        {
            if (keyError != nil)
                errors.push(keyError);
        }
    }

    if (!errors.length)
        return YES;

    if (error)
    {
        if (errors.length === 1)
            @deref(error) = errors[0];
        else
        {
            var userInfo = [CPMutableDictionary dictionary];

            [userInfo setObject:errors forKey:CPDetailedErrorsKey];
            [userInfo setObject:@"Multiple validation errors occurred." forKey:CPLocalizedDescriptionKey];
            @deref(error) = [CPError errorWithDomain:CPCocoaErrorDomain code:CPValidationMultipleErrorsError userInfo:userInfo];
        }
    }

    return NO;
}

- (BOOL)validateForDelete:(@ref)error
{
    var relationships = [[self entity] relationshipsByName],
        keys = [relationships allKeys];

    for (var index = 0; index < keys.length; index++)
    {
        var key = keys[index],
            relationship = [relationships objectForKey:key];

        if ([relationship deleteRule] !== CPDenyDeleteRule)
            continue;

        var value = [self primitiveValueForKey:key];

        if (value == nil || value === [CPNull null])
            continue;

        var relatedIDs = [relationship isToMany] ? CDMembers(value) : [value],
            hasRemaining = NO;

        for (var each = 0; each < relatedIDs.length; each++)
        {
            var related = [_context objectRegisteredForID:relatedIDs[each]];

            if (related == nil || ![related isDeleted])
            {
                hasRemaining = YES;
                break;
            }
        }

        if (hasRemaining)
        {
            if (error)
                @deref(error) = _validationError(CPValidationRelationshipDeniedDeleteError, self, key, value, [CPString stringWithFormat:@"%@ denies deletion while it has related objects.", key]);

            return NO;
        }
    }

    return YES;
}

- (BOOL)validateForInsert:(@ref)error
{
    return [self _validatePropertiesWithError:error];
}

- (BOOL)validateForUpdate:(@ref)error
{
    return [self _validatePropertiesWithError:error];
}

+ (BOOL)automaticallyNotifiesObserversForKey:(CPString)key
{
    return NO;
}

- (void)didAccessValueForKey:(CPString)key
{
}

- (void)willAccessValueForKey:(CPString)key
{
}

- (CPString)description
{
    return [CPString stringWithFormat:@"<%@ %@:objectID=%@ entity name=%@>", CPStringFromClass([self class]), [self UID], _objectID, [[self entity] name]];
}

@end
