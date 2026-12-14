/*
 * CPMappingModel.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSMappingModel.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CoreDataErrors.j"
@import "CDModelUnarchiver.j"
@import "CPEntityMapping.j"
@import "CPPropertyMapping.j"
@import "CPFetchRequestExpression.j"
@import "CPManagedObjectModel.j"
@import "CPEntityDescription.j"
@import "CPAttributeDescription.j"
@import "CPRelationshipDescription.j"

@implementation CPMappingModel : CPObject
{
    CPArray _entityMappings;
}

/* FreeCoreData's goes through every .cdm of the bundles for the one whose
   entity mappings' version hashes are the two models'.  A bundle cannot be
   listed here, so none is found: a mapping model of one's own is read
   (-initWithContentsOfURL:) and given to a CPMigrationManager. */
// LATER: a mapping model found for two models, once there is a way to say where an application's are.
+ (CPMappingModel)mappingModelFromBundles:(CPArray)bundles forSourceModel:(CPManagedObjectModel)sourceModel destinationModel:(CPManagedObjectModel)destinationModel
{
    return nil;
}

+ (CPMappingModel)inferredMappingModelForSourceModel:(CPManagedObjectModel)sourceModel destinationModel:(CPManagedObjectModel)destinationModel error:(@ref)error
{
    var result = [[CPMappingModel alloc] init],
        entityMappings = [CPMutableArray array],
        sourceEntities = [sourceModel entitiesByName],
        seenNames = {},
        mappedSources = {},
        destinationEntityList = [destinationModel entities],
        index;

    for (index = 0; index < destinationEntityList.length; index++)
    {
        var destinationEntity = destinationEntityList[index],
            name = [destinationEntity name],
            /* What it was called: its renaming identifier (Xcode's Renaming
               ID), which is its name when it has none. */
            sourceName = [destinationEntity renamingIdentifier],
            sourceEntity = (sourceName != nil) ? [sourceEntities objectForKey:sourceName] : nil,
            mapping = [[CPEntityMapping alloc] init];

        /* Process each entity only once. */
        if (seenNames.hasOwnProperty(name))
            continue;

        seenNames[name] = YES;

        if (sourceEntity == nil)
            sourceEntity = [sourceEntities objectForKey:name];

        if (sourceEntity != nil)
            mappedSources[[sourceEntity name]] = YES;

        [mapping setDestinationEntityName:name];
        [mapping setDestinationEntityVersionHash:[destinationEntity versionHash]];

        if (sourceEntity == nil)
        {
            [mapping setMappingType:CPAddEntityMappingType];
            [mapping setName:[CPString stringWithFormat:@"IEM_Add_%@", name]];
        }
        else
        {
            var attributeMappings = [CPMutableArray array],
                relationshipMappings = [CPMutableArray array],
                sourceProperties = [sourceEntity propertiesByName],
                properties = [destinationEntity properties];

            [mapping setSourceEntityName:[sourceEntity name]];
            [mapping setSourceEntityVersionHash:[sourceEntity versionHash]];
            [mapping setMappingType:[[sourceEntity versionHash] isEqual:[destinationEntity versionHash]] ? CPCopyEntityMappingType : CPTransformEntityMappingType];

            /* Apple names inferred entity mappings IEM_<Type>_<EntityName>,
               the source entity's name (a renamed entity's old one). */
            [mapping setName:[CPString stringWithFormat:@"IEM_%@_%@", ([mapping mappingType] === CPCopyEntityMappingType) ? @"Copy" : @"Transform", [sourceEntity name]]];

            /* Apple creates an attribute mapping for every destination
               attribute and a relationship mapping for every destination
               relationship the source has, each with the expression that
               reads it from the source object - by its old name, for one
               with a renaming identifier.  A new attribute gets no
               expression, and so keeps its default. */
            for (var each = 0; each < properties.length; each++)
            {
                var property = properties[each],
                    propertyName = [property name],
                    oldName = [property renamingIdentifier],
                    renamed = (oldName != nil && ![oldName isEqualToString:propertyName] && [sourceProperties objectForKey:oldName] != nil),
                    sourcePropertyName = renamed ? oldName : propertyName,
                    sourceProperty = [sourceProperties objectForKey:sourcePropertyName];

                /* Apple infers no mapping that moves a value kept outside
                   the store back into it: an attribute that allowed
                   external storage and no longer does is refused, even
                   when no value is kept outside.  A mapping model of one's
                   own migrates it. */
                if ([sourceProperty isKindOfClass:[CPAttributeDescription class]] && [property isKindOfClass:[CPAttributeDescription class]] &&
                    [sourceProperty allowsExternalBinaryDataStorage] &&
                    ![property allowsExternalBinaryDataStorage])
                {
                    if (error)
                        @deref(error) = [CPError errorWithDomain:CPCocoaErrorDomain code:CPInferredMappingModelError
                                                        userInfo:[CPDictionary dictionaryWithObjectsAndKeys:
                                                                    name, @"entity",
                                                                    propertyName, @"property",
                                                                    @"Unable to use inferred mapping to move external reference into store.", @"Reason"]];

                    return nil;
                }

                /* Built, not formatted: a format's %@ splices an
                   expression in on Apple's Foundation and wraps it as a
                   constant elsewhere. */
                var read = [CPExpression expressionForFunction:[CPExpression expressionForVariable:@"source"]
                                                  selectorName:@"valueForKey:"
                                                     arguments:[[CPExpression expressionForConstantValue:sourcePropertyName]]];

                if ([property isKindOfClass:[CPAttributeDescription class]])
                {
                    var propertyMapping = [[CPPropertyMapping alloc] init];

                    [propertyMapping setName:propertyName];

                    if ([sourceProperty isKindOfClass:[CPAttributeDescription class]])
                        [propertyMapping setValueExpression:read];

                    [attributeMappings addObject:propertyMapping];
                }
                else if ([property isKindOfClass:[CPRelationshipDescription class]] && [sourceProperty isKindOfClass:[CPRelationshipDescription class]])
                {
                    var propertyMapping = [[CPPropertyMapping alloc] init];

                    [propertyMapping setName:propertyName];
                    [propertyMapping setValueExpression:[CPExpression expressionForFunction:[CPExpression expressionForVariable:@"manager"]
                                                                               selectorName:@"destinationInstancesForSourceRelationshipNamed:sourceInstances:"
                                                                                  arguments:[[CPExpression expressionForConstantValue:sourcePropertyName], read]]];
                    [relationshipMappings addObject:propertyMapping];
                }
            }

            [mapping setAttributeMappings:attributeMappings];
            [mapping setRelationshipMappings:relationshipMappings];
        }

        [entityMappings addObject:mapping];
    }

    /* Entities removed in the destination model: those no destination
       entity was mapped from. */
    var sourceEntityList = [sourceModel entities];

    for (index = 0; index < sourceEntityList.length; index++)
    {
        var sourceEntity = sourceEntityList[index],
            name = [sourceEntity name];

        if (mappedSources.hasOwnProperty(name))
            continue;

        mappedSources[name] = YES;

        var mapping = [[CPEntityMapping alloc] init];

        [mapping setSourceEntityName:name];
        [mapping setSourceEntityVersionHash:[sourceEntity versionHash]];
        [mapping setMappingType:CPRemoveEntityMappingType];
        [mapping setName:[CPString stringWithFormat:@"IEM_Remove_%@", name]];

        [entityMappings addObject:mapping];
    }

    [result setEntityMappings:entityMappings];

    return result;
}

/* A compiled mapping model (.cdm): the keyed archive Xcode's mapc or
   FreeCoreData's writes, as an XML property list (CDModelUnarchiver.j
   reads it, as it reads a compiled model; `plutil -convert xml1` makes
   one of Xcode's), or one archived here with CPKeyedArchiver. */
- (id)initWithContentsOfURL:(CPURL)url
{
    var data = [CPURLConnection sendSynchronousRequest:[CPURLRequest requestWithURL:url] returningResponse:nil];

    if (data == nil)
        return nil;

    var result = [CDModelUnarchiver objectWithData:data];

    if (result == nil)
    {
        try
        {
            result = [CPKeyedUnarchiver unarchiveObjectWithData:data];
        }
        catch (exception)
        {
            result = nil;
        }
    }

    return [result isKindOfClass:[CPMappingModel class]] ? result : nil;
}

/* A mapping model compiled by Xcode is a keyed archive, and these are the
   keys it carries - the same ones this writes. */
- (id)initWithCoder:(CPCoder)coder
{
    if (!(self = [super init]))
        return nil;

    if ([coder allowsKeyedCoding])
        _entityMappings = [[coder decodeObjectForKey:@"NSEntityMappings"] copy];
    else
        _entityMappings = [[coder decodeObject] copy];

    if (_entityMappings == nil)
        _entityMappings = [];

    return self;
}

- (void)encodeWithCoder:(CPCoder)coder
{
    if ([coder allowsKeyedCoding])
    {
        [coder encodeObject:_entityMappings forKey:@"NSEntityMappings"];
        [coder encodeObject:[self entityMappingsByName] forKey:@"NSEntityMappingsByName"];
    }
    else
        [coder encodeObject:_entityMappings];
}

- (CPArray)entityMappings
{
    return _entityMappings;
}

- (void)setEntityMappings:(CPArray)mappings
{
    _entityMappings = [mappings copy];
}

- (CPDictionary)entityMappingsByName
{
    var result = [CPMutableDictionary dictionary];

    for (var index = 0; index < [_entityMappings count]; index++)
        [result setObject:_entityMappings[index] forKey:[_entityMappings[index] name]];

    return result;
}

@end
