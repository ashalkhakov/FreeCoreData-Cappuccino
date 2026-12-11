/*
 * CPManagedObjectModel.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSManagedObjectModel.m.
 * Copyright (c) 2008 Dan Knapp
 * Portions Copyright (c) Christopher J. W. Lloyd / Cocotron Project (https://github.com/cjwl/cocotron)
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CoreDataUtilities.j"
@import "CPEntityDescription.j"

@class CPFetchRequest
@global CPStoreModelVersionHashesKey

/* CPStoreModelVersionHashesKey is the coordinator's
   (CPPersistentStoreCoordinator.j), read here only when a method runs. */

/* What -[CPManagedObjectModel copy] archives the model with.  A copy keeps
   exactly the indexes the model has, as Apple's does, so an attribute does
   not archive its indexed flag to it: reading that back makes an index of
   each indexed attribute, beside the one that marked it. */
@implementation CDModelCopyArchiver : CPKeyedArchiver
@end

@implementation CPManagedObjectModel : CPObject
{
    CPMutableDictionary _entities;
    CPMutableDictionary _fetchRequestTemplates;
    CPSet               _versionIdentifiers;
    CPDictionary        _localizationDictionary;
    CPMutableDictionary _configurations;
}

+ (CPManagedObjectModel)modelByMergingModels:(CPArray)models
{
    var result = [[CPManagedObjectModel alloc] init],
        entities = [CPMutableArray array];

    for (var index = 0; index < [models count]; index++)
        [entities addObjectsFromArray:[models[index] entities]];

    [result setEntities:entities];

    return result;
}

+ (CPManagedObjectModel)modelByMergingModels:(CPArray)models forStoreMetadata:(CPDictionary)metadata
{
    var result = [self modelByMergingModels:models];

    if (![result isConfiguration:nil compatibleWithStoreMetadata:metadata])
        return nil;

    return result;
}

/* A bundle's compiled models are read once momc writes them for
   Cappuccino: see docs/DESIGN.md, "Order of work". */
+ (CPManagedObjectModel)mergedModelFromBundles:(CPArray)bundles
{
    CPUnimplementedMethod(self, _cmd);
    return nil;
}

+ (CPManagedObjectModel)mergedModelFromBundles:(CPArray)bundles forStoreMetadata:(CPDictionary)metadata
{
    CPUnimplementedMethod(self, _cmd);
    return nil;
}

- (id)init
{
    if (self = [super init])
    {
        _entities = [[CPMutableDictionary alloc] init];
        _fetchRequestTemplates = [[CPMutableDictionary alloc] init];
        _configurations = [[CPMutableDictionary alloc] init];
    }

    return self;
}

- (id)initWithCoder:(CPCoder)coder
{
    if (![coder allowsKeyedCoding])
        [CPException raise:CPInvalidArgumentException format:@"%@ can not initWithCoder:%@", [self class], [coder class]];

    if (self = [super init])
    {
        _entities = [[coder decodeObjectForKey:@"NSEntities"] mutableCopy] || [[CPMutableDictionary alloc] init];
        _fetchRequestTemplates = [[coder decodeObjectForKey:@"NSFetchRequestTemplates"] mutableCopy] || [[CPMutableDictionary alloc] init];
        _configurations = [[coder decodeObjectForKey:@"NSConfigurations"] mutableCopy] || [[CPMutableDictionary alloc] init];
        _versionIdentifiers = [coder decodeObjectForKey:@"NSVersionIdentifiers"];
    }

    return self;
}

- (void)encodeWithCoder:(CPCoder)coder
{
    if (![coder allowsKeyedCoding])
        [CPException raise:CPInvalidArgumentException format:@"%@ can not encodeWithCoder:%@", [self class], [coder class]];

    var entities = [CPMutableDictionary dictionary],
        all = [_entities allValues];

    for (var index = 0; index < [all count]; index++)
        [entities setObject:all[index] forKey:[all[index] name]];

    [coder encodeObject:entities forKey:@"NSEntities"];
    [coder encodeObject:_fetchRequestTemplates forKey:@"NSFetchRequestTemplates"];
    if ([_configurations count] > 0)
        [coder encodeObject:_configurations forKey:@"NSConfigurations"];
    if (_versionIdentifiers != nil)
        [coder encodeObject:_versionIdentifiers forKey:@"NSVersionIdentifiers"];
}

/* Matching Apple: the copy is deep and editable, even when this model is
   in use - new entities and properties, whose relationships, inverses,
   sub- and super-entities and fetch request templates refer to the copy's
   own.  A keyed archive carries exactly that graph, so a round trip
   through it makes the copy - its indexes the model's, none added
   (CDModelCopyArchiver). */
- (id)copy
{
    var data = [CPData data],
        archiver = [[CDModelCopyArchiver alloc] initForWritingWithMutableData:data];

    [archiver encodeObject:self forKey:@"root"];
    [archiver finishEncoding];

    var unarchiver = [[CPKeyedUnarchiver alloc] initForReadingWithData:data];

    return [unarchiver decodeObjectForKey:@"root"];
}

/* What is at the URL, read at once: a compiled model is small and is
   needed before anything else is. */
var dataWithContentsOfURL = function(/* CPURL */ url)
{
    return [CPURLConnection sendSynchronousRequest:[CPURLRequest requestWithURL:url] returningResponse:nil];
};

/* A compiled model, as momc writes it for Cappuccino: the keyed archive
   it writes for Core Data, as an XML property list (CDModelUnarchiver.j
   reads it; Scripts/momc-for-cappuccino.sh makes one). */
- (id)initWithContentsOfURL:(CPURL)url
{
    var location = [url absoluteString];

    /* A .momd bundle is a directory of versioned models; load the current
       version as designated by VersionInfo.plist.  There is no asking
       what a URL holds, so a bundle is told by its name. */
    if ([[[url path] pathExtension] isEqualToString:@"momd"] || [location hasSuffix:@".momd/"])
    {
        if (![location hasSuffix:@"/"])
            location += @"/";

        var versionInfoData = dataWithContentsOfURL([CPURL URLWithString:location + @"VersionInfo.plist"]),
            versionInfo = nil;

        try
        {
            versionInfo = [versionInfoData plistObject];
        }
        catch (exception)
        {
        }

        var currentVersionName = [versionInfo objectForKey:@"NSManagedObjectModel_CurrentVersionName"];

        /* No version info: there is no listing the bundle for a model. */
        if (currentVersionName == nil)
            return nil;

        url = [CPURL URLWithString:location + encodeURIComponent(currentVersionName) + @".mom"];
    }

    var data = dataWithContentsOfURL(url);

    if (data == nil)
        return nil;

    return [CDModelUnarchiver objectWithData:data];
}

- (CPArray)entities
{
    return [_entities allValues];
}

- (CPDictionary)entitiesByName
{
    return _entities;
}

- (CPDictionary)localizationDictionary
{
    return _localizationDictionary;
}

- (void)setEntities:(CPArray)entities
{
    [_entities removeAllObjects];

    /* Exact names only. */
    for (var index = 0; index < [entities count]; index++)
    {
        [_entities setObject:entities[index] forKey:[entities[index] name]];
        [entities[index] _setManagedObjectModel:self];
    }
}

/* Sent by -[CPEntityDescription setName:] for an entity of this model: on
   Apple a renamed entity is found under its new name. */
- (void)_entity:(CPEntityDescription)entity didChangeNameFrom:(CPString)oldName
{
    if (oldName != nil && [_entities objectForKey:oldName] === entity)
        [_entities removeObjectForKey:oldName];
    if ([entity name] != nil)
        [_entities setObject:entity forKey:[entity name]];
}

- (void)setLocalizationDictionary:(CPDictionary)dictionary
{
    _localizationDictionary = [dictionary copy];
}

- (CPArray)configurations
{
    return [_configurations allKeys];
}

- (CPArray)entitiesForConfiguration:(CPString)configuration
{
    return [_configurations objectForKey:configuration];
}

- (void)setEntities:(CPArray)entities forConfiguration:(CPString)configuration
{
    [_configurations setObject:entities forKey:configuration];
}

- (CPFetchRequest)fetchRequestTemplateForName:(CPString)name
{
    return [_fetchRequestTemplates objectForKey:name];
}

- (CPDictionary)fetchRequestTemplatesByName
{
    return [_fetchRequestTemplates copy];
}

- (CPFetchRequest)fetchRequestFromTemplateWithName:(CPString)name substitutionVariables:(CPDictionary)variables
{
    CPUnimplementedMethod(self, _cmd);
    return nil;
}

- (void)setFetchRequestTemplate:(CPFetchRequest)fetchRequest forName:(CPString)name
{
    /* Apple removes the template when passed nil. */
    if (fetchRequest == nil)
        [_fetchRequestTemplates removeObjectForKey:name];
    else
        [_fetchRequestTemplates setObject:fetchRequest forKey:name];
}

- (CPSet)versionIdentifiers
{
    return (_versionIdentifiers != nil) ? _versionIdentifiers : [CPSet set];
}

- (void)setVersionIdentifiers:(CPSet)identifiers
{
    _versionIdentifiers = [identifiers copy];
}

- (CPDictionary)entityVersionHashesByName
{
    var result = [CPMutableDictionary dictionary],
        names = [_entities allKeys];

    for (var index = 0; index < [names count]; index++)
    {
        var entity = [_entities objectForKey:names[index]];

        if ([names[index] isEqualToString:[entity name]])
            [result setObject:[entity versionHash] forKey:names[index]];
    }

    return result;
}

- (BOOL)isConfiguration:(CPString)configuration compatibleWithStoreMetadata:(CPDictionary)metadata
{
    var storeHashes = [metadata objectForKey:CPStoreModelVersionHashesKey],
        entities,
        index;

    if (![storeHashes isKindOfClass:[CPDictionary class]])
        return NO;

    if (configuration == nil)
        entities = [[self entityVersionHashesByName] allKeys];
    else
    {
        var configured = [self entitiesForConfiguration:configuration];

        entities = [CPMutableArray array];

        for (index = 0; index < [configured count]; index++)
            [entities addObject:[configured[index] name]];
    }

    if (configuration == nil && [entities count] != [storeHashes count])
        return NO;

    for (index = 0; index < [entities count]; index++)
    {
        var entity = [_entities objectForKey:entities[index]],
            storeHash = [storeHashes objectForKey:entities[index]];

        if (entity == nil || storeHash == nil || ![storeHash isEqual:[entity versionHash]])
            return NO;
    }

    return YES;
}

@end
