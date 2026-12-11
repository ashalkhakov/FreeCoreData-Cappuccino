/*
 * CPAtomicStore.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSAtomicStore.m.
 * Copyright (c) 2008 Dan Knapp
 * Portions Copyright (c) Christopher J. W. Lloyd / Cocotron Project (https://github.com/cjwl/cocotron)
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CoreDataUtilities.j"
@import "CDValueMap.j"
@import "CPPersistentStore.j"
@import "CPAtomicStoreCacheNode.j"
@import "CPManagedObjectID.j"
@import "CPEntityDescription.j"

@class CPManagedObject
@class CPDerivedAttributeDescription

@implementation CPAtomicStore : CPPersistentStore
{
    CPDictionary        _metadata;
    CPMutableSet        _cacheNodes;
    CDValueMap          _objectIDToCacheNode;
    CPMutableDictionary _objectIDTable;   /* entity name -> CDValueMap of reference object -> object ID */
}

- (id)initWithPersistentStoreCoordinator:(CPPersistentStoreCoordinator)coordinator configurationName:(CPString)configurationName URL:(CPURL)url options:(CPDictionary)options
{
    if (!(self = [super initWithPersistentStoreCoordinator:coordinator configurationName:configurationName URL:url options:options]))
        return nil;

    _metadata = [[CPDictionary alloc] init];
    _cacheNodes = [[CPMutableSet alloc] init];
    _objectIDToCacheNode = [[CDValueMap alloc] init];
    _objectIDTable = [[CPMutableDictionary alloc] init];

    return self;
}

- (CPSet)cacheNodes
{
    return _cacheNodes;
}

- (CPDictionary)metadata
{
    return _metadata;
}

- (void)setMetadata:(CPDictionary)value
{
    _metadata = [value copy];
}

- (void)addCacheNodes:(CPSet)values
{
    var nodes = [values allObjects];

    for (var index = 0; index < nodes.length; index++)
        [_objectIDToCacheNode setObject:nodes[index] forKey:[nodes[index] objectID]];

    [_cacheNodes unionSet:values];
}

- (CPAtomicStoreCacheNode)cacheNodeForObjectID:(CPManagedObjectID)objectID
{
    return [_objectIDToCacheNode objectForKey:objectID];
}

- (CPAtomicStoreCacheNode)newCacheNodeForManagedObject:(CPManagedObject)managedObject
{
    return [[CPAtomicStoreCacheNode alloc] initWithObjectID:[managedObject objectID]];
}

- (CDValueMap)_referenceTableForEntity:(CPEntityDescription)entity
{
    var refTable = [_objectIDTable objectForKey:[entity name]];

    if (refTable == nil)
    {
        refTable = [CDValueMap map];
        [_objectIDTable setObject:refTable forKey:[entity name]];
    }

    return refTable;
}

- (CPManagedObjectID)objectIDForEntity:(CPEntityDescription)entity referenceObject:(id)referenceObject
{
    var refTable = [self _referenceTableForEntity:entity],
        result = [refTable objectForKey:referenceObject];

    if (result == nil)
    {
        result = [[CPManagedObjectID alloc] initWithEntity:entity];
        [result setReferenceObject:referenceObject];
        [result setStoreIdentifier:[self identifier]];
        [result setPersistentStore:self];
        [refTable setObject:result forKey:referenceObject];
    }

    return result;
}

- (void)_uniqueObjectID:(CPManagedObjectID)objectID
{
    [[self _referenceTableForEntity:[objectID entity]] setObject:objectID forKey:[objectID referenceObject]];
}

- (id)referenceObjectForObjectID:(CPManagedObjectID)objectID
{
    return [objectID referenceObject];
}

- (void)willRemoveCacheNodes:(CPSet)cacheNodes
{
}

/* Private: performs the actual removal after willRemoveCacheNodes: is invoked. */
- (void)_removeCacheNodes:(CPSet)cacheNodes
{
    var nodes = [cacheNodes allObjects];

    for (var index = 0; index < nodes.length; index++)
        [_objectIDToCacheNode removeObjectForKey:[nodes[index] objectID]];

    [_cacheNodes minusSet:cacheNodes];
}

- (id)newReferenceObjectForManagedObject:(CPManagedObject)managedObject
{
    CPInvalidAbstractInvocation(self, _cmd);
    return nil;
}

- (void)updateCacheNode:(CPAtomicStoreCacheNode)node fromManagedObject:(CPManagedObject)managedObject
{
    var entity = [managedObject entity],
        attributesByName = [entity attributesByName],
        names = [attributesByName allKeys],
        derivedClass = CPClassFromString(@"CPDerivedAttributeDescription"),
        index;

    for (index = 0; index < names.length; index++)
    {
        var attribute = [attributesByName objectForKey:names[index]],
            value;

        /* Derived attributes are recomputed at save time; see
           CPDerivedAttributeDescription. */
        if (derivedClass && [attribute isKindOfClass:derivedClass])
            value = [attribute _derivedValueForObject:managedObject];
        else
            value = [managedObject primitiveValueForKey:names[index]];

        [node setValue:value forKey:names[index]];
    }

    var relationshipsByName = [entity relationshipsByName];

    names = [relationshipsByName allKeys];

    for (index = 0; index < names.length; index++)
    {
        var relationship = [relationshipsByName objectForKey:names[index]],
            value = [managedObject primitiveValueForKey:names[index]];

        if ([relationship isToMany])
        {
            /* Ordered to-manys keep their order in an array of nodes. */
            var nodeSet = [relationship isOrdered] ? [CPMutableArray array] : [CPMutableSet set],
                relatedIDs = (value == nil) ? [] : ([value isKindOfClass:[CPArray class]] ? value : [value allObjects]);

            for (var related = 0; related < relatedIDs.length; related++)
            {
                var relatedNode = [self cacheNodeForObjectID:relatedIDs[related]];

                if (relatedNode != nil)
                    [nodeSet addObject:relatedNode];
            }

            [node setValue:nodeSet forKey:names[index]];
        }
        else
        {
            var relatedNode = (value == nil) ? nil : [self cacheNodeForObjectID:value];

            [node setValue:relatedNode forKey:names[index]];
        }
    }
}

- (BOOL)load:(@ref)error
{
    CPInvalidAbstractInvocation(self, _cmd);
    return NO;
}

- (BOOL)save:(@ref)error
{
    CPInvalidAbstractInvocation(self, _cmd);
    return NO;
}

@end
