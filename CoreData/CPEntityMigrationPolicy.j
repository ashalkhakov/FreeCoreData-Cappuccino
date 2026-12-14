/*
 * CPEntityMigrationPolicy.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSEntityMigrationPolicy.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CPEntityMapping.j"
@import "CPPropertyMapping.j"
@import "CPEntityDescription.j"
@import "CPRelationshipDescription.j"

@class CPManagedObject
@class CPManagedObjectContext
@class CPMigrationManager

/* Keys available to property mapping value expressions during migration. */
CPMigrationManagerKey = @"manager";
CPMigrationSourceObjectKey = @"source";
CPMigrationDestinationObjectKey = @"destination";
CPMigrationEntityMappingKey = @"entityMapping";
CPMigrationPropertyMappingKey = @"propertyMapping";
CPMigrationEntityPolicyKey = @"entityPolicy";

/* What Objective-C's fast enumeration goes over: a collection's objects,
   nil for what is no collection (one object). */
CDMigrationObjectsOfCollection = function(value)
{
    if (value == nil || value.isa == nil)
        return nil;

    if ([value isKindOfClass:[CPArray class]])
        return value;

    // CAPPUCCINO: -[CPEnumerator allObjects] answers an empty array unless a subclass has one of its own, where NSEnumerator's goes through -nextObject.
    if ([value respondsToSelector:@selector(objectEnumerator)])
    {
        var enumerator = [value objectEnumerator],
            objects = [],
            object;

        while ((object = [enumerator nextObject]) != nil)
            objects.push(object);

        return objects;
    }

    return nil;
};

@implementation CPEntityMigrationPolicy : CPObject

- (BOOL)beginEntityMapping:(CPEntityMapping)mapping manager:(CPMigrationManager)manager error:(@ref)error
{
    return YES;
}

- (id)_valueForPropertyMapping:(CPPropertyMapping)propertyMapping sourceInstance:(CPManagedObject)sInstance entityMapping:(CPEntityMapping)mapping manager:(CPMigrationManager)manager
{
    var expression = [propertyMapping valueExpression];

    if (expression != nil)
    {
        var context = [CPMutableDictionary dictionary];

        if (sInstance != nil)
            [context setObject:sInstance forKey:CPMigrationSourceObjectKey];

        [context setObject:manager forKey:CPMigrationManagerKey];
        [context setObject:mapping forKey:CPMigrationEntityMappingKey];
        [context setObject:propertyMapping forKey:CPMigrationPropertyMappingKey];
        [context setObject:self forKey:CPMigrationEntityPolicyKey];

        return [expression expressionValueWithObject:sInstance context:context];
    }

    /* No expression: copy the identically named source property when it
       exists. */
    var sourceEntity = [sInstance entity];

    if ([[sourceEntity propertiesByName] objectForKey:[propertyMapping name]] == nil)
        return nil;

    return [sInstance valueForKey:[propertyMapping name]];
}

- (BOOL)createDestinationInstancesForSourceInstance:(CPManagedObject)sInstance entityMapping:(CPEntityMapping)mapping manager:(CPMigrationManager)manager error:(@ref)error
{
    var destinationEntity = [manager destinationEntityForEntityMapping:mapping];

    if (destinationEntity == nil)
        return YES;

    var dInstance = [CPEntityDescription insertNewObjectForEntityForName:[destinationEntity name] inManagedObjectContext:[manager destinationContext]],
        attributeMappings = [mapping attributeMappings];

    for (var index = 0; index < [attributeMappings count]; index++)
    {
        var propertyMapping = attributeMappings[index],
            value = [self _valueForPropertyMapping:propertyMapping sourceInstance:sInstance entityMapping:mapping manager:manager];

        if (value != nil)
            [dInstance setValue:value forKey:[propertyMapping name]];
    }

    [manager associateSourceInstance:sInstance withDestinationInstance:dInstance forEntityMapping:mapping];

    return YES;
}

- (BOOL)endInstanceCreationForEntityMapping:(CPEntityMapping)mapping manager:(CPMigrationManager)manager error:(@ref)error
{
    return YES;
}

- (BOOL)createRelationshipsForDestinationInstance:(CPManagedObject)dInstance entityMapping:(CPEntityMapping)mapping manager:(CPMigrationManager)manager error:(@ref)error
{
    var sourceInstances = [manager sourceInstancesForEntityMappingNamed:[mapping name] destinationInstances:[CPArray arrayWithObject:dInstance]],
        sInstance = [sourceInstances lastObject];

    if (sInstance == nil)
        return YES;

    var destinationRelationships = [[dInstance entity] relationshipsByName],
        relationshipMappings = [mapping relationshipMappings];

    for (var index = 0; index < [relationshipMappings count]; index++)
    {
        var propertyMapping = relationshipMappings[index],
            name = [propertyMapping name],
            relationship = [destinationRelationships objectForKey:name],
            value = [self _valueForPropertyMapping:propertyMapping sourceInstance:sInstance entityMapping:mapping manager:manager];

        if (value == nil)
            continue;

        /* A mapping model written in Xcode fills a relationship with an
           expression that has already done the crossing over - it asks the
           manager for the destination instances of the source objects, as
           FUNCTION($manager, "destinationInstancesForEntityMappingNamed:sourceInstances:",
           "TagToTag", $source.tags) - so what comes back belongs to the
           destination and is used as it is.  Without an expression the
           value is the source's own related objects, and each has to be
           crossed over here. */
        var alreadyDestination = ([propertyMapping valueExpression] != nil);

        if ([relationship isToMany])
        {
            var destinationSet = [dInstance mutableSetValueForKey:name],
                members = CDMigrationObjectsOfCollection(value) || [];

            for (var each = 0; each < members.length; each++)
            {
                var destinationRelated = alreadyDestination ? members[each] : [manager _destinationInstanceForSourceInstance:members[each]];

                if (destinationRelated != nil)
                    [destinationSet addObject:destinationRelated];
            }
        }
        else
        {
            /* What the manager hands back is a collection, for a to-one
               too: its one object. */
            var members = alreadyDestination ? CDMigrationObjectsOfCollection(value) : nil;

            if (members != nil)
                value = members.length ? members[0] : nil;

            if (value == nil)
                continue;

            var destinationRelated = alreadyDestination ? value : [manager _destinationInstanceForSourceInstance:value];

            if (destinationRelated != nil)
                [dInstance setValue:destinationRelated forKey:name];
        }
    }

    return YES;
}

- (BOOL)endRelationshipCreationForEntityMapping:(CPEntityMapping)mapping manager:(CPMigrationManager)manager error:(@ref)error
{
    return YES;
}

- (BOOL)performCustomValidationForEntityMapping:(CPEntityMapping)mapping manager:(CPMigrationManager)manager error:(@ref)error
{
    return YES;
}

- (BOOL)endEntityMapping:(CPEntityMapping)mapping manager:(CPMigrationManager)manager error:(@ref)error
{
    return YES;
}

@end
