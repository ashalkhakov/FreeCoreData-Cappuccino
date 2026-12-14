/*
 * CPMigrationManager.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSMigrationManager.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CoreDataErrors.j"
@import "CPMappingModel.j"
@import "CPEntityMapping.j"
@import "CPEntityMigrationPolicy.j"
@import "CPManagedObjectModel.j"
@import "CPEntityDescription.j"
@import "CPFetchRequest.j"
@import "CPOrderedSet.j"
@import "CPPersistentStore.j"
@import "CPPersistentStoreCoordinator.j"

@class CPManagedObject
@class CPManagedObjectContext

var cancelledError = function(/* CPMigrationManager */ self, /* CPError */ migrationError, /* @ref */ error)
{
    if (error)
    {
        if (migrationError != nil)
            @deref(error) = migrationError;
        else
            @deref(error) = [CPError errorWithDomain:CPCocoaErrorDomain code:CPMigrationCancelledError userInfo:nil];
    }

    return NO;
};

@implementation CPMigrationManager : CPObject
{
    CPManagedObjectModel         _sourceModel;
    CPManagedObjectModel         _destinationModel;
    CPMappingModel               _mappingModel;
    CPPersistentStoreCoordinator _sourceCoordinator;
    CPPersistentStoreCoordinator _destinationCoordinator;
    CPManagedObjectContext       _sourceContext;
    CPManagedObjectContext       _destinationContext;
    CPEntityMapping              _currentEntityMapping;
    CPMutableDictionary          _associationsByMappingName;
    CPDictionary                 _userInfo;
    CPError                      _migrationError;
    float                        _migrationProgress;
    BOOL                         _cancelled;
}

- (id)initWithSourceModel:(CPManagedObjectModel)sourceModel destinationModel:(CPManagedObjectModel)destinationModel
{
    if (!(self = [super init]))
        return nil;

    _sourceModel = sourceModel;
    _destinationModel = destinationModel;
    _associationsByMappingName = [[CPMutableDictionary alloc] init];
    _migrationProgress = 0.0;
    _cancelled = NO;

    return self;
}

- (CPManagedObjectModel)sourceModel
{
    return _sourceModel;
}

- (CPManagedObjectModel)destinationModel
{
    return _destinationModel;
}

- (CPMappingModel)mappingModel
{
    return _mappingModel;
}

- (CPManagedObjectContext)sourceContext
{
    return _sourceContext;
}

- (CPManagedObjectContext)destinationContext
{
    return _destinationContext;
}

- (CPEntityDescription)sourceEntityForEntityMapping:(CPEntityMapping)mEntity
{
    var name = [mEntity sourceEntityName];

    return (name == nil) ? nil : [[_sourceModel entitiesByName] objectForKey:name];
}

- (CPEntityDescription)destinationEntityForEntityMapping:(CPEntityMapping)mEntity
{
    var name = [mEntity destinationEntityName];

    return (name == nil) ? nil : [[_destinationModel entitiesByName] objectForKey:name];
}

- (CPEntityMapping)currentEntityMapping
{
    return _currentEntityMapping;
}

- (CPMutableDictionary)_associationForMappingName:(CPString)mappingName
{
    var association = [_associationsByMappingName objectForKey:mappingName];

    if (association == nil)
    {
        association = [CPMutableDictionary dictionaryWithObjectsAndKeys:[CPMutableArray array], @"sources", [CPMutableArray array], @"destinations"];
        [_associationsByMappingName setObject:association forKey:mappingName];
    }

    return association;
}

- (void)associateSourceInstance:(CPManagedObject)sourceInstance withDestinationInstance:(CPManagedObject)destinationInstance forEntityMapping:(CPEntityMapping)entityMapping
{
    var association = [self _associationForMappingName:[entityMapping name]];

    [[association objectForKey:@"sources"] addObject:sourceInstance];
    [[association objectForKey:@"destinations"] addObject:destinationInstance];
}

/* What a source expression asks this manager for, and what a custom policy
   fetches with: a request on the source model's entity of that name,
   narrowed by a predicate written as a string.  "TRUEPREDICATE" - which is
   what an unfiltered mapping says - narrows nothing.  As Apple's, it leaves
   out the entity's subentities: each has a mapping of its own, and its
   instances fetched here too would be migrated once for each entity above
   them. */
- (CPFetchRequest)fetchRequestForSourceEntityNamed:(CPString)entityName predicateString:(CPString)predicateString
{
    var entity = [[_sourceModel entitiesByName] objectForKey:entityName];

    if (entity == nil)
        return nil;

    var request = [[CPFetchRequest alloc] init];

    [request setEntity:entity];
    [request setIncludesSubentities:NO];

    if ([predicateString length] > 0)
        [request setPredicate:[CPPredicate predicateWithFormat:predicateString]];

    return request;
}

- (CPArray)destinationInstancesForEntityMappingNamed:(CPString)mappingName sourceInstances:(CPArray)sourceInstances
{
    var association = [_associationsByMappingName objectForKey:mappingName],
        sources = [association objectForKey:@"sources"],
        destinations = [association objectForKey:@"destinations"],
        result = [CPMutableArray array],
        instances = CDMigrationObjectsOfCollection(sourceInstances) || [];
    for (var each = 0; each < instances.length; each++)
    {
        var index = [sources indexOfObjectIdenticalTo:instances[each]];

        if (sources != nil && index !== CPNotFound)
            [result addObject:[destinations objectAtIndex:index]];
    }

    return result;
}

/* The destination instances of a source relationship's objects, whatever
   entity mapping made them: what inferred mappings of a renamed
   relationship fill it with.  sourceInstances: a related object, or a
   collection of them (nil: none). */
- (CPArray)destinationInstancesForSourceRelationshipNamed:(CPString)relationshipName sourceInstances:(id)sourceInstances
{
    var result = [CPMutableArray array];

    if (sourceInstances == nil)
        return result;

    var collection = CDMigrationObjectsOfCollection(sourceInstances);

    if (collection == nil)
        collection = [CPArray arrayWithObject:sourceInstances];

    for (var each = 0; each < collection.length; each++)
    {
        var destination = [self _destinationInstanceForSourceInstance:collection[each]];

        if (destination != nil)
            [result addObject:destination];
    }

    return result;
}

- (CPArray)sourceInstancesForEntityMappingNamed:(CPString)mappingName destinationInstances:(CPArray)destinationInstances
{
    var association = [_associationsByMappingName objectForKey:mappingName],
        sources = [association objectForKey:@"sources"],
        destinations = [association objectForKey:@"destinations"],
        result = [CPMutableArray array],
        instances = CDMigrationObjectsOfCollection(destinationInstances) || [];

    for (var each = 0; each < instances.length; each++)
    {
        var index = [destinations indexOfObjectIdenticalTo:instances[each]];

        if (destinations != nil && index !== CPNotFound)
            [result addObject:[sources objectAtIndex:index]];
    }

    return result;
}

/* Private: global source instance to destination instance lookup used to
   recreate relationships across entity mappings. */
- (CPManagedObject)_destinationInstanceForSourceInstance:(CPManagedObject)sourceInstance
{
    var mappingNames = [_associationsByMappingName allKeys];

    for (var each = 0; each < mappingNames.length; each++)
    {
        var association = [_associationsByMappingName objectForKey:mappingNames[each]],
            sources = [association objectForKey:@"sources"],
            index = [sources indexOfObjectIdenticalTo:sourceInstance];

        if (index !== CPNotFound)
            return [[association objectForKey:@"destinations"] objectAtIndex:index];
    }

    return nil;
}

- (float)migrationProgress
{
    return _migrationProgress;
}

- (CPDictionary)userInfo
{
    return _userInfo;
}

- (void)setUserInfo:(CPDictionary)userInfo
{
    _userInfo = [userInfo copy];
}

/* The source and destination stores leave their coordinators, so that
   whoever migrated can delete, replace or reopen them at once. */
- (void)_closeStores
{
    var stores = [_sourceCoordinator persistentStores] || [],
        index;

    for (index = 0; index < stores.length; index++)
        [_sourceCoordinator removePersistentStore:stores[index] error:nil];

    stores = [_destinationCoordinator persistentStores] || [];

    for (index = 0; index < stores.length; index++)
        [_destinationCoordinator removePersistentStore:stores[index] error:nil];
}

- (void)reset
{
    [self _closeStores];
    [_associationsByMappingName removeAllObjects];
    _sourceContext = nil;
    _destinationContext = nil;
    _sourceCoordinator = nil;
    _destinationCoordinator = nil;
    _migrationError = nil;
    _currentEntityMapping = nil;
    _migrationProgress = 0.0;
    _cancelled = NO;
}

- (void)cancelMigrationWithError:(CPError)error
{
    _cancelled = YES;
    _migrationError = error;
}

/* Which of the source store's objects a mapping applies to.

   A mapping model written in Xcode says so in the mapping's source
   expression, which is of one shape:

     FETCH(FUNCTION($manager, "fetchRequestForSourceEntityNamed:predicateString:",
                    "Note", "text BEGINSWITH 'keep'"),
           FUNCTION($manager, "sourceContext"), NO)

   - a request this manager builds, run against the context it is asked
   for, which is how a mapping takes a subset of an entity.  Evaluating it
   is all that is needed: $manager is this object, and the methods the
   expression names are below.  A mapping without one - every inferred
   mapping, and every mapping built in code - means the whole entity. */
- (CPArray)_sourceInstancesForEntityMapping:(CPEntityMapping)mapping error:(@ref)error
{
    var sourceExpression = [mapping sourceExpression];

    if (sourceExpression != nil)
    {
        var context = [CPMutableDictionary dictionaryWithObject:self forKey:@"manager"],
            instances = nil;

        try
        {
            instances = [sourceExpression expressionValueWithObject:nil context:context];
        }
        catch (localException)
        {
            if (error)
                @deref(error) = [CPError errorWithDomain:CPCocoaErrorDomain code:CPMigrationError userInfo:[CPDictionary dictionaryWithObject:[CPString stringWithFormat:@"The source expression of entity mapping '%@' could not be evaluated: %@", [mapping name], (localException && localException.isa) ? [localException reason] : String(localException)] forKey:CPLocalizedDescriptionKey]];

            return nil;
        }

        if (instances == nil)
            return [CPArray array];

        if (instances.isa != nil && [instances isKindOfClass:[CPArray class]])
            return instances;

        if (instances.isa != nil && ([instances isKindOfClass:[CPSet class]] || [instances isKindOfClass:[CPOrderedSet class]]))
            return CDMigrationObjectsOfCollection(instances);

        if (error)
            @deref(error) = [CPError errorWithDomain:CPCocoaErrorDomain code:CPMigrationError userInfo:[CPDictionary dictionaryWithObject:[CPString stringWithFormat:@"The source expression of entity mapping '%@' answered %@, not objects to migrate", [mapping name], instances.isa ? [instances className] : typeof instances] forKey:CPLocalizedDescriptionKey]];

        return nil;
    }

    var request = [[CPFetchRequest alloc] init];

    [request setEntity:[self sourceEntityForEntityMapping:mapping]];
    /* The mapping's own entity's instances only, as Apple's source
       expression fetches them (-fetchRequestForSourceEntityNamed:...). */
    [request setIncludesSubentities:NO];

    return [_sourceContext executeFetchRequest:request error:error];
}

- (CPEntityMigrationPolicy)_policyForEntityMapping:(CPEntityMapping)mapping
{
    var className = [mapping entityMigrationPolicyClassName],
        policyClass = (className != nil) ? CPClassFromString(className) : Nil;

    if (policyClass == Nil)
        policyClass = [CPEntityMigrationPolicy class];

    return [[policyClass alloc] init];
}

/* The store comes through a migration as the same store, as on Apple: the
   destination takes the source's metadata - its UUID, and what an
   application keeps there - with the version stamps of its own model.
   Before the objects are saved, not after: an atomic store writes its
   metadata and its identifier as part of saving, so metadata set
   afterwards would never reach what it keeps. */
- (BOOL)_carryOverMetadataWithError:(@ref)error
{
    var source = [[_sourceCoordinator persistentStores] lastObject],
        destination = [[_destinationCoordinator persistentStores] lastObject];

    if (source == nil || destination == nil)
        return YES;

    var own = [_destinationCoordinator metadataForPersistentStore:destination],
        metadata = [CPMutableDictionary dictionary],
        old = [_sourceCoordinator metadataForPersistentStore:source],
        keys = (old != nil) ? [old allKeys] : [],
        index;

    for (index = 0; index < keys.length; index++)
        if (![keys[index] hasPrefix:@"NSStoreModelVersion"])
            [metadata setObject:[old objectForKey:keys[index]] forKey:keys[index]];

    keys = (own != nil) ? [own allKeys] : [];

    for (index = 0; index < keys.length; index++)
        if ([keys[index] hasPrefix:@"NSStoreModelVersion"] || [keys[index] isEqualToString:CPStoreTypeKey])
            [metadata setObject:[own objectForKey:keys[index]] forKey:keys[index]];

    [_destinationCoordinator setMetadata:metadata forPersistentStore:destination];

    /* The store object's own identity, which the coordinator takes from the
       metadata when it opens a store and nothing else updates: left alone,
       -identifier would answer the UUID this store was born with while its
       metadata says the source's. */
    var uuid = [metadata objectForKey:CPStoreUUIDKey];

    if ([uuid length] > 0)
        [destination setIdentifier:uuid];

    return YES;
}

/* And, between two stores tracking history, the source's history: its
   objects' references made the destination's, and a transaction marking
   the migration (under the author Apple's migrations write as).  This half
   runs after the save, which is where the destination's objects get the
   permanent IDs the history has to name.  The stores that track history
   are FreeCoreData's SQLite store there and the IndexedDB store here. */
- (BOOL)_carryOverHistoryWithError:(@ref)error
{
    var source = [[_sourceCoordinator persistentStores] lastObject],
        destination = [[_destinationCoordinator persistentStores] lastObject],
        historyClass = CPClassFromString(@"CDIndexedDBPersistentStore");

    if (source == nil || destination == nil)
        return YES;

    if (historyClass == nil || ![source isKindOfClass:historyClass] || ![destination isKindOfClass:historyClass])
        return YES;

    /* Both keyed by the SOURCE entity's name: that is what a history
       change names, and its references are that entity's.  Keying the
       other way round would merge the references of two source entities
       mapped into one destination entity, and one's history would land on
       the other's objects. */
    var entityNames = [CPMutableDictionary dictionary],
        references = [CPMutableDictionary dictionary],
        entityMappings = [_mappingModel entityMappings] || [],
        each;

    /* Where one source entity is mapped into several destination entities,
       a history change can name only one of them; the mapping model's
       order decides, rather than a dictionary's. */
    for (each = 0; each < entityMappings.length; each++)
    {
        var mapping = entityMappings[each];

        if ([mapping sourceEntityName] != nil && [mapping destinationEntityName] != nil &&
            [mapping mappingType] !== CPRemoveEntityMappingType &&
            [entityNames objectForKey:[mapping sourceEntityName]] == nil)
            [entityNames setObject:[mapping destinationEntityName] forKey:[mapping sourceEntityName]];
    }

    for (each = 0; each < entityMappings.length; each++)
    {
        var association = [_associationsByMappingName objectForKey:[entityMappings[each] name]],
            sources = [association objectForKey:@"sources"] || [],
            destinations = [association objectForKey:@"destinations"] || [];

        for (var i = 0; i < sources.length && i < destinations.length; i++)
        {
            var s = sources[i],
                d = destinations[i],
                sourceName = [[s entity] name],
                keys = [references objectForKey:sourceName],
                sourceKey = [source referenceObjectForObjectID:[s objectID]];

            if (keys == nil)
            {
                keys = [CPMutableDictionary dictionary];
                [references setObject:keys forKey:sourceName];
            }

            if ([entityNames objectForKey:sourceName] == nil)
                [entityNames setObject:[[d entity] name] forKey:sourceName];

            /* The same rule as above, for the same reason: the first
               destination object a source object was mapped into is the
               one its history follows. */
            if ([keys objectForKey:sourceKey] == nil)
                [keys setObject:[destination referenceObjectForObjectID:[d objectID]] forKey:sourceKey];
        }
    }

    return [destination _adoptHistoryOfStore:source
                                 entityNames:entityNames
                                  references:references
                                      author:@"com.apple.coredata.schemamigrator: NSMigrationManager"
                                       error:error];
}

/* The migration, its stores closed when it is over, however it ends. */
- (BOOL)migrateStoreFromURL:(CPURL)sourceURL type:(CPString)sStoreType options:(CPDictionary)sOptions withMappingModel:(CPMappingModel)mappings toDestinationURL:(CPURL)dURL destinationType:(CPString)dStoreType destinationOptions:(CPDictionary)dOptions error:(@ref)error
{
    var result = [self _migrateStoreFromURL:sourceURL type:sStoreType options:sOptions withMappingModel:mappings toDestinationURL:dURL destinationType:dStoreType destinationOptions:dOptions error:error];

    [self _closeStores];

    return result;
}

- (BOOL)_migrateStoreFromURL:(CPURL)sourceURL type:(CPString)sStoreType options:(CPDictionary)sOptions withMappingModel:(CPMappingModel)mappings toDestinationURL:(CPURL)dURL destinationType:(CPString)dStoreType destinationOptions:(CPDictionary)dOptions error:(@ref)error
{
    [self reset];

    _mappingModel = mappings;

    /* Open the source store, ignoring versioning so that a store written
       with the (older) source model can be read. */
    var sourceOptions = (sOptions != nil) ? [CPMutableDictionary dictionaryWithDictionary:sOptions] : [CPMutableDictionary dictionary];

    [sourceOptions setObject:YES forKey:CPIgnorePersistentStoreVersioningOption];

    _sourceCoordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:_sourceModel];

    if ([_sourceCoordinator addPersistentStoreWithType:sStoreType configuration:nil URL:sourceURL options:sourceOptions error:error] == nil)
        return NO;

    _sourceContext = [[CPManagedObjectContext alloc] init];
    [_sourceContext setPersistentStoreCoordinator:_sourceCoordinator];

    /* The destination store is created from scratch.  FreeCoreData removes
       the file; here the store's class empties what it keeps at the URL
       (+_emptyStoreAtURL:options:), which is not always a file. */
    var destinationClass = (dStoreType != nil) ? [[CPPersistentStoreCoordinator registeredStoreTypes] objectForKey:dStoreType] : nil;

    if ([destinationClass respondsToSelector:@selector(_emptyStoreAtURL:options:)])
        [destinationClass _emptyStoreAtURL:dURL options:dOptions];

    _destinationCoordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:_destinationModel];

    if ([_destinationCoordinator addPersistentStoreWithType:dStoreType configuration:nil URL:dURL options:dOptions error:error] == nil)
        return NO;

    _destinationContext = [[CPManagedObjectContext alloc] init];
    [_destinationContext setPersistentStoreCoordinator:_destinationCoordinator];

    var entityMappings = [_mappingModel entityMappings] || [],
        mappingIndex = 0,
        mappingCount = entityMappings.length,
        each,
        index;

    /* First pass: create the destination instances. */
    for (each = 0; each < entityMappings.length; each++)
    {
        var mapping = entityMappings[each],
            policy = [self _policyForEntityMapping:mapping];

        if (_cancelled)
            return cancelledError(self, _migrationError, error);

        _currentEntityMapping = mapping;

        if (![policy beginEntityMapping:mapping manager:self error:error])
            return NO;

        var sourceEntity = [self sourceEntityForEntityMapping:mapping];

        if (sourceEntity != nil && [mapping mappingType] !== CPRemoveEntityMappingType)
        {
            var sourceInstances = [self _sourceInstancesForEntityMapping:mapping error:error];

            if (sourceInstances == nil)
                return NO;

            for (index = 0; index < sourceInstances.length; index++)
            {
                if (_cancelled)
                    return cancelledError(self, _migrationError, error);

                if (![policy createDestinationInstancesForSourceInstance:sourceInstances[index] entityMapping:mapping manager:self error:error])
                    return NO;
            }
        }

        if (![policy endInstanceCreationForEntityMapping:mapping manager:self error:error])
            return NO;

        mappingIndex++;
        _migrationProgress = 0.5 * (mappingIndex / ((mappingCount === 0) ? 1 : mappingCount));
    }

    /* Second pass: recreate the relationships between the migrated
       instances, then validate and close out each mapping. */
    mappingIndex = 0;

    for (each = 0; each < entityMappings.length; each++)
    {
        var mapping = entityMappings[each],
            policy = [self _policyForEntityMapping:mapping];

        if (_cancelled)
            return cancelledError(self, _migrationError, error);

        _currentEntityMapping = mapping;

        /* a copy: a policy may associate more while it is gone through */
        var destinations = [[[_associationsByMappingName objectForKey:[mapping name]] objectForKey:@"destinations"] copy] || [];

        for (index = 0; index < destinations.length; index++)
        {
            if (_cancelled)
                return cancelledError(self, _migrationError, error);

            if (![policy createRelationshipsForDestinationInstance:destinations[index] entityMapping:mapping manager:self error:error])
                return NO;
        }

        if (![policy endRelationshipCreationForEntityMapping:mapping manager:self error:error])
            return NO;

        if (![policy performCustomValidationForEntityMapping:mapping manager:self error:error])
            return NO;

        if (![policy endEntityMapping:mapping manager:self error:error])
            return NO;

        mappingIndex++;
        _migrationProgress = 0.5 + 0.4 * (mappingIndex / ((mappingCount === 0) ? 1 : mappingCount));
    }

    _currentEntityMapping = nil;

    if (![self _carryOverMetadataWithError:error])
        return NO;

    if (![_destinationContext save:error])
        return NO;

    if (![self _carryOverHistoryWithError:error])
        return NO;

    /* Apple resets the migration progress once the migration completes. */
    _migrationProgress = 0.0;

    return YES;
}

@end
