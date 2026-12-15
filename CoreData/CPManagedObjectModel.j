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

/* The key of a bundle's Info.plist that names its compiled models: an
   array of resource names ("Notes.momd"), or one name. */
CDManagedObjectModelsInfoKey = @"CPManagedObjectModels";

/* What is at the URL, read at once: a compiled model is small and is
   needed before anything else is. */
var dataWithContentsOfURL = function(/* CPURL */ url)
{
    return [CPURLConnection sendSynchronousRequest:[CPURLRequest requestWithURL:url] returningResponse:nil];
};

/* What a bundle's Info.plist names under a key: an array of resource
   names, or one name.  A Cappuccino bundle is a URL that knows its
   Info.plist and cannot be asked what its Resources hold, so its
   Info.plist names its compiled models and mapping models.  A bundle that
   was not loaded has its Info.plist read here, at once, as a model is. */
@implementation CPBundle (CDNamedResources)

- (CPArray)_resourceNamesForInfoDictionaryKey:(CPString)key
{
    var names = nil;

    if ([self isLoaded] || [[self infoDictionary] count] > 0)
        names = [self objectForInfoDictionaryKey:key];
    else
    {
        var location = [[self bundleURL] absoluteString];

        if (![location hasSuffix:@"/"])
            location += @"/";

        try
        {
            names = [[dataWithContentsOfURL([CPURL URLWithString:location + @"Info.plist"]) plistObject] objectForKey:key];
        }
        catch (exception)
        {
        }
    }

    if (names == nil)
        return [];

    return [names isKindOfClass:[CPArray class]] ? names : [names];
}

@end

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

/* The compiled models a bundle has, as resource names ("Notes.momd",
   "Old.mom").  A Cappuccino bundle is a URL that knows its Info.plist and
   cannot be asked what its Resources hold, so its Info.plist names them
   under CPManagedObjectModels (CDManagedObjectModelsInfoKey). */
+ (CPArray)_modelNamesInBundle:(CPBundle)bundle
{
    return [bundle _resourceNamesForInfoDictionaryKey:CDManagedObjectModelsInfoKey];
}

+ (CPURL)_URLForModelNamed:(CPString)name inBundle:(CPBundle)bundle
{
    return [CPURL URLWithString:[bundle pathForResource:name]];
}

/* Returns the URLs of every .mom in the bundle, including the model
   versions contained in .momd bundles: those its VersionInfo.plist has
   hashes of. */
+ (CPArray)_allModelURLsInBundle:(CPBundle)bundle
{
    var result = [],
        names = [self _modelNamesInBundle:bundle];

    for (var index = 0; index < names.length; index++)
    {
        var url = [self _URLForModelNamed:names[index] inBundle:bundle];

        if (![[names[index] pathExtension] isEqualToString:@"momd"])
        {
            result.push(url);
            continue;
        }

        var location = [url absoluteString] + @"/",
            versionInfo = nil;

        try
        {
            versionInfo = [dataWithContentsOfURL([CPURL URLWithString:location + @"VersionInfo.plist"]) plistObject];
        }
        catch (exception)
        {
        }

        var versions = [[versionInfo objectForKey:@"NSManagedObjectModel_VersionHashes"] allKeys] || [],
            current = [versionInfo objectForKey:@"NSManagedObjectModel_CurrentVersionName"];

        if (current != nil && ![versions containsObject:current])
            versions = [versions arrayByAddingObject:current];

        versions = [versions sortedArrayUsingSelector:@selector(compare:)];

        for (var versionIndex = 0; versionIndex < versions.length; versionIndex++)
            result.push([CPURL URLWithString:location + encodeURIComponent(versions[versionIndex]) + @".mom"]);
    }

    return result;
}

+ (CPManagedObjectModel)mergedModelFromBundles:(CPArray)bundles
{
    var models = [CPMutableArray array];

    if (bundles == nil)
        bundles = [[CPBundle mainBundle]];

    for (var bundleIndex = 0; bundleIndex < [bundles count]; bundleIndex++)
    {
        var bundle = bundles[bundleIndex],
            /* For versioned models only the current version participates. */
            moms = [self _modelNamesInBundle:bundle];

        for (var index = 0; index < moms.length; index++)
        {
            var url = [self _URLForModelNamed:moms[index] inBundle:bundle],
                model = [[CPManagedObjectModel alloc] initWithContentsOfURL:url];

            if (model == nil)
                CPLog.warn(@"-[%@ initWithContentsOfURL:] failed. url=%@", [self className], url);

            if (model != nil)
                [models addObject:model];
        }
    }

    return [self modelByMergingModels:models];
}

+ (CPManagedObjectModel)mergedModelFromBundles:(CPArray)bundles forStoreMetadata:(CPDictionary)metadata
{
    if (bundles == nil)
        bundles = [[CPBundle mainBundle]];

    /* Search every model version in the given bundles for one that is
       compatible with the store metadata. */
    for (var bundleIndex = 0; bundleIndex < [bundles count]; bundleIndex++)
    {
        var urls = [self _allModelURLsInBundle:bundles[bundleIndex]];

        for (var index = 0; index < urls.length; index++)
        {
            var model = [[CPManagedObjectModel alloc] initWithContentsOfURL:urls[index]];

            if (model != nil && [model isConfiguration:nil compatibleWithStoreMetadata:metadata])
                return model;
        }
    }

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

        /* No current version named - Xcode's momc names none for a model
           of one version: the first of the versions the info has hashes
           of, where FreeCoreData takes the first .mom the bundle lists. */
        if (currentVersionName == nil)
            currentVersionName = [[[[versionInfo objectForKey:@"NSManagedObjectModel_VersionHashes"] allKeys] sortedArrayUsingSelector:@selector(compare:)] firstObject];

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
