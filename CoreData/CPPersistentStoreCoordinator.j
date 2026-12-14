/*
 * CPPersistentStoreCoordinator.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSPersistentStoreCoordinator.m.
 * Copyright (c) 2008 Dan Knapp
 * Portions Copyright (c) Christopher J. W. Lloyd / Cocotron Project (https://github.com/cjwl/cocotron)
 *
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CoreDataUtilities.j"
@import "CoreDataErrors.j"
@import "CDValueMap.j"
@import "CPManagedObjectModel.j"
@import "CPEntityDescription.j"
@import "CPAttributeDescription.j"
@import "CPRelationshipDescription.j"
@import "CPFetchRequest.j"
@import "CPManagedObjectID.j"
@import "CPPersistentStore.j"
@import "CPAtomicStore.j"
@import "CPIncrementalStore.j"
@import "CPInMemoryPersistentStore.j"
@import "CDJSONPersistentStore.j"
@import "CDIndexedDBPersistentStore.j"
@import "CPPersistentHistoryToken.j"

@class CPManagedObjectContext
@class CPManagedObject
@class CPMappingModel
@class CPMigrationManager
@class CPOrderedSet
@global _CPValidateDerivedAttributesInModel

/* The values are Apple's. */
CPStoreTypeKey = @"NSStoreType";
CPStoreUUIDKey = @"NSStoreUUID";
CPStoreModelVersionHashesKey = @"NSStoreModelVersionHashes";
CPStoreModelVersionIdentifiersKey = @"NSStoreModelVersionIdentifiers";

CPInMemoryStoreType = @"InMemory";
CPMigratePersistentStoresAutomaticallyOption = @"NSMigratePersistentStoresAutomaticallyOption";
CPReadOnlyPersistentStoreOption = @"NSReadOnlyPersistentStoreOption";
CPInferMappingModelAutomaticallyOption = @"NSInferMappingModelAutomaticallyOption";
CPIgnorePersistentStoreVersioningOption = @"NSIgnorePersistentStoreVersioningOption";
CDRowCacheRetainedRowsOption = @"CDRowCacheRetainedRowsOption";
CDRowCacheRetentionIntervalOption = @"CDRowCacheRetentionIntervalOption";

CPPersistentStoreCoordinatorStoresDidChangeNotification = @"NSPersistentStoreCoordinatorStoresDidChangeNotification";
CPAddedPersistentStoresKey = @"added";
CPRemovedPersistentStoresKey = @"removed";
CPUUIDChangedPersistentStoresKey = @"changedUUID";

/* Persistent history tracking.  Adding a store with
   CPPersistentHistoryTrackingKey set to a truthy number makes the store
   that stands for SQLite (CDIndexedDBPersistentStore) record every save
   and batch operation; with
   CPPersistentStoreRemoteChangeNotificationPostOptionKey it posts
   CPPersistentStoreRemoteChangeNotification (object: the coordinator)
   after each of them, whose userInfo carries the store's new history
   token under CPPersistentHistoryTokenKey. */
CPPersistentHistoryTrackingKey = @"NSPersistentHistoryTrackingKey";
CPPersistentStoreRemoteChangeNotificationPostOptionKey = @"NSPersistentStoreRemoteChangeNotificationOptionKey";
CPPersistentStoreRemoteChangeNotification = @"NSPersistentStoreRemoteChangeNotification";
CPPersistentHistoryTokenKey = @"historyToken";

/* How many objects a migration holds at once: it works through a store a
   batch at a time, saving and letting go of each, so that what it keeps
   for the whole store is two object IDs per object. */
var CDMigrationBatchSize = 1000;

var _storeTypes = nil;

function CDCoordinatorError(code, description)
{
    return [CPError errorWithDomain:CPCocoaErrorDomain code:code userInfo:[CPDictionary dictionaryWithObject:description forKey:CPLocalizedDescriptionKey]];
}

@implementation CPPersistentStoreCoordinator : CPObject
{
    CPManagedObjectModel _model;
    CPMutableArray       _stores;
    /* The rows its incremental stores answered, while some context holds
       their objects (CDRowCache.j). */
    id                   _rowCache;
}

+ (void)initialize
{
    if (self === [CPPersistentStoreCoordinator class])
    {
        _storeTypes = [CPMutableDictionary new];
        [_storeTypes setObject:[CPInMemoryPersistentStore class] forKey:CPInMemoryStoreType];
        [_storeTypes setObject:[CDJSONPersistentStore class] forKey:CDJSONStoreType];
        [_storeTypes setObject:[CDIndexedDBPersistentStore class] forKey:CDIndexedDBStoreType];
    }
}

+ (CPDictionary)registeredStoreTypes
{
    return _storeTypes;
}

+ (void)registerStoreClass:(Class)storeClass forStoreType:(CPString)storeType
{
    [_storeTypes setObject:storeClass forKey:storeType];
}

- (id)initWithManagedObjectModel:(CPManagedObjectModel)model
{
    if (!(self = [super init]))
        return nil;

    var rowCacheClass = CPClassFromString(@"CDRowCache");

    _model = model;
    _stores = [[CPMutableArray alloc] init];
    _rowCache = rowCacheClass ? [[rowCacheClass alloc] init] : nil;

    /* The model is in use from here on: freeze its entities and make
       sure every entity's generated property accessors exist - however
       the model was built (compiled and decoded, or assembled in
       code). */
    var entities = [model entities];

    for (var index = 0; index < entities.length; index++)
        [entities[index] _setInstantiated];

    return self;
}

- (CPManagedObjectModel)managedObjectModel
{
    return _model;
}

/* Version hashes for the entities in the given configuration (all
   entities when configuration is nil). */
- (CPDictionary)_versionHashesForConfiguration:(CPString)configuration
{
    if (configuration == nil)
        return [_model entityVersionHashesByName];

    var result = [CPMutableDictionary dictionary],
        entities = [_model entitiesForConfiguration:configuration];

    for (var index = 0; index < entities.length; index++)
        [result setObject:[entities[index] versionHash] forKey:[entities[index] name]];

    return result;
}

/* Checks whether the store at storeURL is compatible with the
   coordinator's model, and performs an in-place automatic migration when
   requested. Returns NO with an error when the store is incompatible. */
- (BOOL)_checkVersionCompatibilityOfStoreClass:(Class)aClass type:(CPString)storeType configuration:(CPString)configuration URL:(CPURL)storeURL options:(CPDictionary)options error:(@ref)error
{
    if (storeURL == nil)
        return YES;

    if ([[options objectForKey:CPIgnorePersistentStoreVersioningOption] boolValue])
        return YES;

    var metadata = [aClass metadataForPersistentStoreWithURL:storeURL error:nil];

    /* New stores and stores without version information are accepted. */
    if ([metadata objectForKey:CPStoreModelVersionHashesKey] == nil)
        return YES;

    if ([_model isConfiguration:configuration compatibleWithStoreMetadata:metadata])
        return YES;

    if (![[options objectForKey:CPMigratePersistentStoresAutomaticallyOption] boolValue])
    {
        if (error)
            @deref(error) = CDCoordinatorError(CPPersistentStoreIncompatibleVersionHashError, @"The model used to open the store is incompatible with the one used to create the store");

        return NO;
    }

    /* FreeCoreData looks through the bundles' models first
       (+mergedModelFromBundles:forStoreMetadata:); a bundle cannot be
       listed here.  So it is the model the store itself was written with,
       which is where Apple looks too (its Z_MODELCACHE): a model built in
       code, or one whose compiled copy is no longer in any bundle, is
       otherwise a store nothing can migrate. */
    var sourceModel = nil;

    if ([aClass respondsToSelector:@selector(_cachedModelForPersistentStoreWithURL:options:)])
        sourceModel = [aClass _cachedModelForPersistentStoreWithURL:storeURL options:options];

    if (sourceModel == nil)
    {
        if (error)
            @deref(error) = CDCoordinatorError(CPMigrationMissingSourceModelError, @"Can't find source model for migration");

        return NO;
    }

    var mappingModel = [CPMappingModel mappingModelFromBundles:nil forSourceModel:sourceModel destinationModel:_model],
        inferenceError = nil;

    if (mappingModel == nil && [[options objectForKey:CPInferMappingModelAutomaticallyOption] boolValue])
        mappingModel = [CPMappingModel inferredMappingModelForSourceModel:sourceModel destinationModel:_model error:@ref(inferenceError)];

    /* Why none could be inferred, if one was tried, goes with it - as
       Apple's NSUnderlyingError. */
    if (mappingModel == nil)
    {
        if (error)
        {
            var userInfo = [CPMutableDictionary dictionaryWithObject:@"Can't find mapping model for migration" forKey:CPLocalizedDescriptionKey];

            if (inferenceError != nil)
                [userInfo setObject:inferenceError forKey:CPUnderlyingErrorKey];

            @deref(error) = [CPError errorWithDomain:CPCocoaErrorDomain code:CPMigrationMissingMappingModelError userInfo:userInfo];
        }

        return NO;
    }

    /* FreeCoreData migrates into a file beside the store's and moves it
       over the store's with the file manager.  What a store keeps is not
       always a file here, so the store's class says where the migrated
       store goes and puts it in the store's place
       (CDJSONPersistentStore.j). */
    if (![aClass respondsToSelector:@selector(_migrationDestinationURLForStoreAtURL:)])
    {
        if (error)
            @deref(error) = CDCoordinatorError(CPMigrationError, [CPString stringWithFormat:@"A store of the type '%@' cannot be migrated in place", storeType]);

        return NO;
    }

    var temporaryURL = [aClass _migrationDestinationURLForStoreAtURL:storeURL],
        manager = [[CPMigrationManager alloc] initWithSourceModel:sourceModel destinationModel:_model];

    /* The store's own options go to both ends of the migration.  The
       migration's own keys do not travel, and neither does read-only: the
       destination is written to by definition. */
    var migrationOptions = [CPMutableDictionary dictionary];

    if (options != nil)
        [migrationOptions addEntriesFromDictionary:options];

    [migrationOptions removeObjectForKey:CPMigratePersistentStoresAutomaticallyOption];
    [migrationOptions removeObjectForKey:CPInferMappingModelAutomaticallyOption];
    [migrationOptions removeObjectForKey:CPReadOnlyPersistentStoreOption];

    if (![manager migrateStoreFromURL:storeURL type:storeType options:migrationOptions withMappingModel:mappingModel toDestinationURL:temporaryURL destinationType:storeType destinationOptions:migrationOptions error:error])
    {
        [manager reset];
        [aClass _abandonMigrationOfStoreAtURL:storeURL toURL:temporaryURL];

        return NO;
    }

    /* Let go of the manager's stores before what is under them is
       replaced. */
    [manager reset];

    if (![aClass _replaceStoreAtURL:storeURL withMigratedStoreAtURL:temporaryURL error:error])
    {
        [aClass _abandonMigrationOfStoreAtURL:storeURL toURL:temporaryURL];

        return NO;
    }

    return YES;
}

/* Stamps the store's metadata with the version hashes and identifiers of
   the coordinator's model so that compatibility can be verified when the
   store is reopened later. */
- (void)_stampVersioningMetadataForStore:(CPAtomicStore)store configuration:(CPString)configuration
{
    var metadata = [CPMutableDictionary dictionary],
        old = [store metadata];

    if (old != nil)
        [metadata addEntriesFromDictionary:old];

    [metadata setObject:[self _versionHashesForConfiguration:configuration] forKey:CPStoreModelVersionHashesKey];
    [metadata setObject:[[_model versionIdentifiers] allObjects] forKey:CPStoreModelVersionIdentifiersKey];

    [store setMetadata:metadata];
}

- (CPPersistentStore)addPersistentStoreWithType:(CPString)storeType configuration:(CPString)configuration URL:(CPURL)storeURL options:(CPDictionary)options error:(@ref)error
{
    /* Unsupported or malformed derivation expressions are rejected when
       the first store is added, for every store type. */
    if (typeof _CPValidateDerivedAttributesInModel === "function" && !_CPValidateDerivedAttributesInModel([self managedObjectModel], error))
        return nil;

    if (storeType == nil)
    {
        var classes = [_storeTypes allValues];

        for (var index = 0; index < classes.length; index++)
        {
            var metadata = [classes[index] metadataForPersistentStoreWithURL:storeURL error:nil];

            if ((storeType = [metadata objectForKey:CPStoreTypeKey]) != nil)
                break;
        }
    }

    var aClass = (storeType != nil) ? [[[self class] registeredStoreTypes] objectForKey:storeType] : nil;

    if (aClass == nil)
    {
        if (error)
            @deref(error) = CDCoordinatorError(CPPersistentStoreInvalidTypeError, [CPString stringWithFormat:@"No persistent store class is registered for the type '%@'", storeType]);

        return nil;
    }

    if ([aClass isSubclassOfClass:[CPIncrementalStore class]])
    {
        /* Verify the store before it is opened, like the atomic-store
           path below.  Only stores which can read their metadata before
           being opened take part; incremental store classes which inherit
           the abstract +metadataForPersistentStoreWithURL:error: are
           skipped. */
        if ([aClass methodForSelector:@selector(metadataForPersistentStoreWithURL:error:)] !== [CPPersistentStore methodForSelector:@selector(metadataForPersistentStoreWithURL:error:)])
        {
            if (![self _checkVersionCompatibilityOfStoreClass:aClass type:storeType configuration:configuration URL:storeURL options:options error:error])
                return nil;
        }

        var store = [[aClass alloc] initWithPersistentStoreCoordinator:self configurationName:configuration URL:storeURL options:options];

        if (![store loadMetadata:error])
            return nil;

        /* Apple verifies that the store's type matches the requested store
           type after -loadMetadata: returns and fails with
           CPPersistentStoreTypeMismatchError (134010) if it does not. */
        if (storeType != nil && ![storeType isEqualToString:[store type]])
        {
            if (error)
                @deref(error) = CDCoordinatorError(CPPersistentStoreTypeMismatchError, [CPString stringWithFormat:@"The store type '%@' does not match the requested type '%@'", [store type], storeType]);

            return nil;
        }

        var uuid = [[store metadata] objectForKey:CPStoreUUIDKey];

        if (uuid != nil)
            [store setIdentifier:uuid];

        var retainedRows = [[options objectForKey:CDRowCacheRetainedRowsOption] intValue];

        if (retainedRows > 0)
            [_rowCache retainRowsOfStore:store limit:retainedRows interval:[[options objectForKey:CDRowCacheRetentionIntervalOption] doubleValue] || 0];

        [_stores addObject:store];
        [store didAddToPersistentStoreCoordinator:self];

        return store;
    }

    /* Verify the store before it is opened so the current model reads
       data it understands. */
    if (![self _checkVersionCompatibilityOfStoreClass:aClass type:storeType configuration:configuration URL:storeURL options:options error:error])
        return nil;

    var store = [[aClass alloc] initWithPersistentStoreCoordinator:self configurationName:configuration URL:storeURL options:options];

    if (![store load:error])
        return nil;

    [self _stampVersioningMetadataForStore:store configuration:configuration];

    [_stores addObject:store];

    return store;
}

- (BOOL)setURL:(CPURL)url forPersistentStore:(CPPersistentStore)store
{
    [store setURL:url];
    return YES;
}

- (BOOL)removePersistentStore:(CPPersistentStore)store error:(@ref)error
{
    var remove = [CPArray arrayWithObject:store],
        userInfo = [CPDictionary dictionaryWithObject:remove forKey:CPRemovedPersistentStoresKey];

    [store willRemoveFromPersistentStoreCoordinator:self];

    [[CPNotificationCenter defaultCenter] postNotificationName:CPPersistentStoreCoordinatorStoresDidChangeNotification object:self userInfo:userInfo];

    [_stores removeObjectIdenticalTo:store];
    [_rowCache forgetRowsOfStore:store];

    return YES;
}

/* As FreeCoreData's coordinator, and Apple's: the directory of a
   description's store file is made when there is none, which
   -addPersistentStoreWithType:... does not do.  Files are Node's; a
   browser has none. */
- (void)_makeDirectoryOfStoreAtURL:(CPURL)url
{
    var environment = (typeof globalThis !== "undefined") ? globalThis : window;

    if (url == nil || ![url isFileURL] || !environment.process || !environment.process.versions
        || !environment.process.versions.node || !environment.process.mainModule)
        return;

    try
    {
        environment.process.mainModule.require("fs").mkdirSync(
            [decodeURIComponent([url path]) stringByDeletingLastPathComponent], { recursive: true });
    }
    catch (e)
    {
        /* adding the store says what is wrong */
    }
}

/* Adds the store a description describes and tells handler(description,
   error), error nil when it was added: Apple's way to add a store that
   takes its time.  A store whose class reads what it keeps before it can
   answer (+_prepareStoreAtURL:options:completionHandler:, the IndexedDB
   store's) is added when that is done; any other at once, or with
   shouldAddStoreAsynchronously after this event. */
- (void)addPersistentStoreWithDescription:(CPPersistentStoreDescription)description completionHandler:(Function)handler
{
    var options = [CPMutableDictionary dictionaryWithDictionary:[description options]],
        storeClass = [[[self class] registeredStoreTypes] objectForKey:[description type]],
        add = function(/* CPError */ prepareError)
        {
            var error = prepareError,
                store = nil;

            if (error == nil)
            {
                [self _makeDirectoryOfStoreAtURL:[description URL]];
                store = [self addPersistentStoreWithType:[description type] configuration:[description configuration]
                                                     URL:[description URL] options:options error:@ref(error)];
            }

            if (handler != nil)
                handler(description, (store == nil) ? error : nil);
        };

    if ([description shouldMigrateStoreAutomatically])
        [options setObject:YES forKey:CPMigratePersistentStoresAutomaticallyOption];

    if ([description shouldInferMappingModelAutomatically])
        [options setObject:YES forKey:CPInferMappingModelAutomaticallyOption];

    if ([storeClass respondsToSelector:@selector(_prepareStoreAtURL:options:completionHandler:)])
        [storeClass _prepareStoreAtURL:[description URL] options:options completionHandler:add];
    else if ([description shouldAddStoreAsynchronously])
    {
        /* as a context's -performBlock: the run loop has it, and a
           timeout turns the loop in case no event does */
        [[CPRunLoop mainRunLoop] performBlock:function()
        {
            add(nil);
        } argument:nil order:0 modes:[CPDefaultRunLoopMode]];

        setTimeout(function()
        {
            [[CPRunLoop mainRunLoop] limitDateForMode:CPDefaultRunLoopMode];
        }, 0);
    }
    else
        add(nil);
}

- (id)_rowCache
{
    return _rowCache;
}

/* The objects to copy, a batch at a time: each entity's own (not its
   subentities', which are fetched as themselves), as IDs, in batches of
   one entity each. */
- (CPArray)_batchesOfStore:(CPPersistentStore)store inContext:(CPManagedObjectContext)context error:(@ref)error
{
    var configuration = [store configurationName],
        /* No configuration: the default one, which has every entity. */
        entities = (configuration != nil) ? [[self managedObjectModel] entitiesForConfiguration:configuration] : [[self managedObjectModel] entities],
        batches = [CPMutableArray array];

    for (var index = 0; index < entities.length; index++)
    {
        var entity = entities[index];

        if ([entity isAbstract])
            continue;

        var fetch = [[CPFetchRequest alloc] init];

        [fetch setEntity:entity];
        [fetch setIncludesSubentities:NO];
        [fetch setResultType:CPManagedObjectIDResultType];
        [fetch setAffectedStores:[CPArray arrayWithObject:store]];

        var found = [context executeFetchRequest:fetch error:error];

        if (found == nil)
            return nil;

        for (var start = 0; start < found.length; start += CDMigrationBatchSize)
            [batches addObject:found.slice(start, start + CDMigrationBatchSize)];
    }

    return batches;
}

/* One batch's objects, in one fetch, in the batch's order - with their
   relationships too, when those are what is wanted. */
- (CPArray)_objectsOfBatch:(CPArray)batch inStore:(CPPersistentStore)store context:(CPManagedObjectContext)context withRelationships:(BOOL)withRelationships error:(@ref)error
{
    var entity = [batch[0] entity],
        fetch = [[CPFetchRequest alloc] init];

    [fetch setEntity:entity];
    [fetch setIncludesSubentities:NO];
    [fetch setAffectedStores:[CPArray arrayWithObject:store]];
    [fetch setPredicate:[CPPredicate predicateWithFormat:@"self IN %@", batch]];
    [fetch setReturnsObjectsAsFaults:NO];

    if (withRelationships)
        [fetch setRelationshipKeyPathsForPrefetching:[[entity relationshipsByName] allKeys]];

    var found = [context executeFetchRequest:fetch error:error];

    if (found == nil)
        return nil;

    var byID = [CDValueMap map],
        ordered = [CPMutableArray array],
        index;

    for (index = 0; index < found.length; index++)
        [byID setObject:found[index] forKey:[found[index] objectID]];

    /* Any the fetch did not find - a store that cannot match IDs in a
       predicate - is read by its ID, rather than left out. */
    for (index = 0; index < batch.length; index++)
    {
        var object = [byID objectForKey:batch[index]];

        if (object == nil)
            object = [context existingObjectWithID:batch[index] error:error];

        if (object == nil)
            return nil;

        [ordered addObject:object];
    }

    return ordered;
}

/* Saves the batch and lets go of it - unless the copy is to be saved at
   once, at the end - or fails with error set. */
- (BOOL)_finishBatchInContext:(CPManagedObjectContext)context atOnce:(BOOL)atOnce ok:(BOOL)ok error:(@ref)error
{
    if (ok && !atOnce)
        ok = [context save:error];

    if (ok && !atOnce)
        [context reset];

    return ok;
}

/* Every object of store copied into target, which has the same
   configuration, a batch at a time: their attributes first, recording the
   copy of each; then their relationships, pointed at the copies - ordered
   to-manys after every other, since setting a relationship sets its
   inverse, and an inverse that is an ordered to-many takes each new member
   at its end, so only a value set after every other keeps its order.

   Each batch is saved and let go of - unless atOnce, when the copy is
   saved in one, at the end, and a failure leaves the target as it was. */
- (BOOL)_copyObjectsOfStore:(CPPersistentStore)store toStore:(CPPersistentStore)target inContext:(CPManagedObjectContext)context atOnce:(BOOL)atOnce error:(@ref)error
{
    var batches = [self _batchesOfStore:store inContext:context error:error],
        copies = [CDValueMap map],   /* original's ID -> copy's */
        derivedClass = CPClassFromString(@"CPDerivedAttributeDescription"),
        batchIndex,
        index;

    if (batches == nil)
        return NO;

    for (batchIndex = 0; batchIndex < batches.length; batchIndex++)
    {
        var originals = [self _objectsOfBatch:batches[batchIndex] inStore:store context:context withRelationships:NO error:error],
            made = [CPMutableArray array];

        for (index = 0; originals != nil && index < originals.length; index++)
        {
            var original = originals[index],
                entity = [original entity],
                copy = [CPEntityDescription insertNewObjectForEntityForName:[entity name] inManagedObjectContext:context],
                attributes = [[entity attributesByName] allValues];

            [context assignObject:copy toPersistentStore:target];

            for (var each = 0; each < attributes.length; each++)
            {
                var attribute = attributes[each];

                if ([attribute isTransient] || (derivedClass && [attribute isKindOfClass:derivedClass]))
                    continue;

                [copy _setModeledValue:[original valueForKey:[attribute name]] forKey:[attribute name]];
            }

            [made addObject:copy];
        }

        /* The copies' IDs are the ones they keep once they are saved, so
           they are taken permanent ones now. */
        var ok = (originals != nil) && [context obtainPermanentIDsForObjects:made error:error];

        if (ok)
            for (index = 0; index < made.length; index++)
                [copies setObject:[made[index] objectID] forKey:[originals[index] objectID]];

        if (![self _finishBatchInContext:context atOnce:atOnce ok:ok error:error])
            return NO;
    }

    for (var orderedPass = 0; orderedPass < 2; orderedPass++)
        for (batchIndex = 0; batchIndex < batches.length; batchIndex++)
        {
            var originals = [self _objectsOfBatch:batches[batchIndex] inStore:store context:context withRelationships:YES error:error];

            for (index = 0; originals != nil && index < originals.length; index++)
            {
                var original = originals[index],
                    copy = [context objectWithID:[copies objectForKey:[original objectID]]],
                    relationships = [[[original entity] relationshipsByName] allValues];

                for (var each = 0; each < relationships.length; each++)
                {
                    var relationship = relationships[each];

                    if ([relationship isTransient] || !![relationship isOrdered] !== (orderedPass === 1))
                        continue;

                    var name = [relationship name],
                        value = [original valueForKey:name];

                    if (![relationship isToMany])
                    {
                        var mapped = (value != nil) ? [copies objectForKey:[value objectID]] : nil;

                        [copy _setModeledValue:(mapped != nil) ? [context objectWithID:mapped] : nil forKey:name];
                        continue;
                    }

                    var related = [CPMutableArray array],
                        members = (value == nil) ? [] : ([value isKindOfClass:[CPArray class]] ? value : [value allObjects]);

                    for (var member = 0; member < members.length; member++)
                    {
                        var mapped = [copies objectForKey:[members[member] objectID]];

                        if (mapped != nil)
                            [related addObject:[context objectWithID:mapped]];
                    }

                    if ([relationship isOrdered])
                        [copy _setModeledValue:[CPOrderedSet orderedSetWithArray:related] forKey:name];
                    else
                        [copy _setModeledValue:[CPSet setWithArray:related] forKey:name];
                }
            }

            if (![self _finishBatchInContext:context atOnce:atOnce ok:originals != nil error:error])
                return NO;
        }

    return atOnce ? [context save:error] : YES;
}

/* A store made for a migration that did not finish is taken away again,
   by a store class that knows how to destroy its stores. */
- (void)_destroyStoreAtURL:(CPURL)URL type:(CPString)storeType options:(CPDictionary)options
{
    var storeClass = [[[self class] registeredStoreTypes] objectForKey:storeType];

    if ([storeClass respondsToSelector:@selector(destroyStoreAtURL:options:error:)])
        [storeClass destroyStoreAtURL:URL options:options error:nil];
}

/* Empties the store of storeType at URL, where its class can
   (+destroyStoreAtURL:options:error:).  YES when there was nothing
   there. */
- (BOOL)destroyPersistentStoreAtURL:(CPURL)URL withType:(CPString)storeType options:(CPDictionary)options error:(@ref)error
{
    var storeClass = [[[self class] registeredStoreTypes] objectForKey:storeType];

    if ([storeClass respondsToSelector:@selector(destroyStoreAtURL:options:error:)])
        return [storeClass destroyStoreAtURL:URL options:options error:error];

    return YES;
}

/* Makes the store at destinationURL a copy of the one at sourceURL: the
   destination emptied, then given every object of the source, through a
   coordinator of its own. */
- (BOOL)replacePersistentStoreAtURL:(CPURL)destinationURL destinationOptions:(CPDictionary)destinationOptions withPersistentStoreFromURL:(CPURL)sourceURL sourceOptions:(CPDictionary)sourceOptions storeType:(CPString)storeType error:(@ref)error
{
    if (![self destroyPersistentStoreAtURL:destinationURL withType:storeType options:destinationOptions error:error])
        return NO;

    var copier = [[[self class] alloc] initWithManagedObjectModel:_model],
        source = [copier addPersistentStoreWithType:storeType configuration:nil URL:sourceURL options:sourceOptions error:error];

    return (source != nil &&
            [copier migratePersistentStore:source toURL:destinationURL options:destinationOptions withType:storeType error:error] != nil);
}

/* As Apple's: a store of storeType at URL, with store's configuration,
   given every object store has and its metadata (but its type and UUID,
   the new store's own); then store is removed from the coordinator.  The
   new store is returned; nil, with store left in place, when it cannot be
   made or filled.

   A new store is filled a batch at a time, and one that cannot be filled
   is destroyed again.  Into a store that was there already the copy is
   saved in one, so that a failure leaves it as it was.

   Apple's also takes another coordinator's store; this one does not (it
   fetches through itself). */
- (CPPersistentStore)migratePersistentStore:(CPPersistentStore)store toURL:(CPURL)URL options:(CPDictionary)options withType:(CPString)storeType error:(@ref)error
{
    if (![_stores containsObject:store])
    {
        if (error)
            @deref(error) = CDCoordinatorError(CPPersistentStoreOperationError, @"The store to migrate is not one of this coordinator's");

        return nil;
    }

    var existed = (URL != nil && [[self class] metadataForPersistentStoreOfType:storeType URL:URL options:options error:nil] != nil),
        target = [self addPersistentStoreWithType:storeType configuration:[store configurationName] URL:URL options:options error:error];

    if (target == nil)
        return nil;

    var context = [[CPManagedObjectContext alloc] init],
        failure = nil,
        metadata = [CPMutableDictionary dictionary],
        targetMetadata = [self metadataForPersistentStore:target],
        old = [self metadataForPersistentStore:store],
        keys = (old != nil) ? [old allKeys] : [];

    if (targetMetadata != nil)
        [metadata addEntriesFromDictionary:targetMetadata];

    for (var index = 0; index < keys.length; index++)
    {
        if ([keys[index] isEqualToString:CPStoreTypeKey] || [keys[index] isEqualToString:CPStoreUUIDKey])
            continue;

        [metadata setObject:[old objectForKey:keys[index]] forKey:keys[index]];
    }

    [self setMetadata:metadata forPersistentStore:target];

    [context setPersistentStoreCoordinator:self];
    [context setUndoManager:nil];

    var copied = [self _copyObjectsOfStore:store toStore:target inContext:context atOnce:existed error:@ref(failure)];

    if (!copied)
    {
        [self removePersistentStore:target error:nil];

        if (!existed)
            [self _destroyStoreAtURL:URL type:storeType options:options];

        if (error)
            @deref(error) = failure;

        return nil;
    }

    [self removePersistentStore:store error:nil];

    return target;
}

/* A copy, as Apple's: a caller removing stores while it goes through
   them goes through the stores there were. */
- (CPArray)persistentStores
{
    return [_stores copy];
}

- (CPPersistentStore)persistentStoreForURL:(CPURL)URL
{
    for (var index = 0; index < _stores.length; index++)
        if ([[_stores[index] URL] isEqual:URL])
            return _stores[index];

    return nil;
}

- (CPURL)URLForPersistentStore:(CPPersistentStore)store
{
    return [store URL];
}

/* One thread: there is nothing to keep out. */
- (void)lock
{
}

- (BOOL)tryLock
{
    return YES;
}

- (void)unlock
{
}

/* The combined position of the given history-tracking stores (all of
   the coordinator's for nil); nil when none of them track history.
   Stores that do not track history are simply skipped. */
- (CPPersistentHistoryToken)currentPersistentHistoryTokenFromStores:(CPArray)stores
{
    var positions = [CPMutableDictionary dictionary];

    if (stores == nil)
        stores = [_stores copy];

    for (var index = 0; index < [stores count]; index++)
    {
        var store = stores[index];

        if (![store respondsToSelector:@selector(_historyTrackingEnabled)] || ![store _historyTrackingEnabled])
            continue;

        [positions setObject:[store _lastHistoryTransactionNumber] forKey:[store identifier]];
    }

    if (![positions count])
        return nil;

    return [[CPPersistentHistoryToken alloc] _initWithPositions:positions];
}

- (CPDictionary)metadataForPersistentStore:(CPPersistentStore)store
{
    return [store metadata];
}

- (void)setMetadata:(CPDictionary)value forPersistentStore:(CPPersistentStore)store
{
    [store setMetadata:value];
}

/* An unregistered store type: nothing can be said about the URL, and a
   caller reading the error after a nil return has to find something
   there. */
+ (Class)_storeClassForType:(CPString)storeType error:(@ref)error
{
    var check = (storeType != nil) ? [[self registeredStoreTypes] objectForKey:storeType] : nil;

    if (check == nil && error)
        @deref(error) = CDCoordinatorError(CPPersistentStoreInvalidTypeError, [CPString stringWithFormat:@"No persistent store class is registered for the type '%@'", storeType]);

    return check;
}

/* The four of these go through the store class's options-aware pair, whose
   default drops the options again: a store that cares overrides that
   pair. */
+ (BOOL)setMetadata:(CPDictionary)metadata forPersistentStoreOfType:(CPString)storeType URL:(CPURL)url error:(@ref)error
{
    return [self setMetadata:metadata forPersistentStoreOfType:storeType URL:url options:nil error:error];
}

+ (CPDictionary)metadataForPersistentStoreOfType:(CPString)storeType URL:(CPURL)url options:(CPDictionary)options error:(@ref)error
{
    var check = [self _storeClassForType:storeType error:error];

    if (check == nil)
        return nil;

    return [check metadataForPersistentStoreWithURL:url options:options error:error];
}

+ (BOOL)setMetadata:(CPDictionary)metadata forPersistentStoreOfType:(CPString)storeType URL:(CPURL)url options:(CPDictionary)options error:(@ref)error
{
    var check = [self _storeClassForType:storeType error:error];

    if (check == nil)
        return NO;

    return [check setMetadata:metadata forPersistentStoreWithURL:url options:options error:error];
}

+ (CPDictionary)metadataForPersistentStoreOfType:(CPString)storeType URL:(CPURL)url error:(@ref)error
{
    return [self metadataForPersistentStoreOfType:storeType URL:url options:nil error:error];
}

- (CPPersistentStore)_persistentStoreWithIdentifier:(CPString)identifier
{
    for (var index = 0; index < _stores.length; index++)
        if ([[_stores[index] identifier] isEqualToString:identifier])
            return _stores[index];

    return nil;
}

- (CPPersistentStore)_persistentStoreForObjectID:(CPManagedObjectID)objectID
{
    var entity = [objectID entity],
        check = [self _persistentStoreWithIdentifier:[objectID storeIdentifier]];

    if (check != nil)
        return check;

    var model = [self managedObjectModel];

    if (![_stores count])
    {
        [CPException raise:CPInvalidArgumentException format:@"-[%@ %@] no persistent stores", CPStringFromClass([self class]), CPStringFromSelector(_cmd)];
        return nil;
    }

    /* Find the first store whose configuration contains the entity. */
    for (var index = 0; index < _stores.length; index++)
    {
        var entities = [model entitiesForConfiguration:[_stores[index] configurationName]];

        if ([entities containsObject:entity])
            return _stores[index];
    }

    return _stores[0];
}

- (CPPersistentStore)_persistentStoreForObject:(CPManagedObject)object
{
    return [self _persistentStoreForObjectID:[object objectID]];
}

- (CPManagedObjectID)managedObjectIDForURIRepresentation:(CPURL)URL
{
    /* Parse the raw URI string: x-coredata://HOST/Entity/pREFERENCE.
       Verified on macOS: the reference is everything after the entity
       component with the generic "p" prefix stripped, kept VERBATIM -
       percent escapes are not decoded and a "/" inside a reference stays
       part of it (Apple returns e.g. "key%20with/slash").  A missing "p"
       is tolerated. */
    var absolute = [URL absoluteString],
        host = nil,
        referenceObject = nil,
        entityName = nil,
        schemeMarker = absolute.indexOf("://");

    if (schemeMarker !== -1)
    {
        var hostEnd = absolute.indexOf("/", schemeMarker + 3);

        if (hostEnd !== -1)
        {
            var pathPart = absolute.substring(hostEnd + 1),
                entityEnd = pathPart.indexOf("/");

            host = absolute.substring(schemeMarker + 3, hostEnd);

            if (entityEnd !== -1)
            {
                entityName = decodeURIComponent(pathPart.substring(0, entityEnd));
                referenceObject = pathPart.substring(entityEnd + 1);

                if (referenceObject.charAt(0) === "p")
                    referenceObject = referenceObject.substring(1);
            }
        }
    }

    var model = [self managedObjectModel],
        entity = (entityName != nil) ? [[model entitiesByName] objectForKey:entityName] : nil,
        store = [self _persistentStoreWithIdentifier:host];

    if ([store isKindOfClass:[CPIncrementalStore class]])
        return [store newObjectIDForEntity:entity referenceObject:referenceObject];

    return [store objectIDForEntity:entity referenceObject:referenceObject];
}

@end
