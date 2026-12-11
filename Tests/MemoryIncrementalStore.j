@import <Foundation/Foundation.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"

// Translated from FreeCoreData's Tests/MemoryIncrementalStore.m (MemoryIncrementalStore).
/* MemoryIncrementalStore - a minimal in-memory CPIncrementalStore subclass
   shared by the incremental store test cases. */


/* A minimal in-memory CPIncrementalStore subclass implementing the
   documented CPIncrementalStore contract.  It is deliberately written
   against Apple's official documentation so that the test cases run
   identically against Apple's CoreData on macOS and against the GNUstep
   port.  Rows are kept as: entity name -> (reference object -> attribute
   values dictionary). */



/* An incremental store registered under one type whose -type reports
   another; adding it must fail with CPPersistentStoreTypeMismatchError
   (134010), mirroring Apple. */


/* A two-attribute Person model used by the incremental store tests. */

/* MemoryIncrementalStore - a minimal in-memory CPIncrementalStore subclass
   shared by the incremental store test cases. */


MemoryIncrementalStoreType = @"MemoryIncrementalStoreType";
MismatchIncrementalStoreType = @"MismatchIncrementalStoreType";

@implementation MemoryIncrementalStore : CPIncrementalStore
{
    CPMutableDictionary rows @accessors;
    CPUInteger loadMetadataCallCount @accessors;
    CPUInteger fetchRequestCount @accessors;
    CPUInteger saveRequestCount @accessors;
    CPUInteger newValuesCallCount @accessors;
    CPUInteger relationshipCallCount @accessors;
    CPUInteger unlockedRelationshipCallCount @accessors;
    CPUInteger obtainPermanentIDsCallCount @accessors;
    CPUInteger lastInsertedCount @accessors;
    CPUInteger lastUpdatedCount @accessors;
    CPUInteger lastDeletedCount @accessors;
    int nextReferenceNumber @accessors;
    CPError saveError @accessors;
    CPError permanentIDsError @accessors;
    CPUInteger conflictingSaves @accessors;
}

/* Apple's -[CPPersistentStoreCoordinator addPersistentStoreWithType:...]
   verifies that the store's `type` matches the requested store type after
   -loadMetadata: returns; without these overrides it fails with
   CPPersistentStoreTypeMismatchError (134010) on macOS.  Apple's instance
   -type delegates to the +type class method, so both are provided. */
+ type
{
    return MemoryIncrementalStoreType;
}

- type
{
    return MemoryIncrementalStoreType;
}

- tableForEntityName:entityName
{
    var table = [[self rows] objectForKey:entityName];
    if (table == nil) {
        table = [CPMutableDictionary dictionary];
        [[self rows] setObject:table forKey:entityName];
    }
    return table;
}

- loadMetadata:(@ref)error
{
    [self setLoadMetadataCallCount:[self loadMetadataCallCount] + 1];
    if ([self rows] == nil)
        [self setRows:[CPMutableDictionary dictionary]];
    var uuid = [[CPProcessInfo processInfo] globallyUniqueString];
    [self setMetadata:[CPDictionary dictionaryWithObjectsAndKeys:
                          MemoryIncrementalStoreType, CPStoreTypeKey,
                          uuid, CPStoreUUIDKey]];
    return YES;
}

- (void)writeRowForObject:object
{
    var ref = [self referenceObjectForObjectID:[object objectID]];
    var table = [self tableForEntityName:[[object entity] name]];
    var row = [CPMutableDictionary dictionary];
    /* Walk the superentity chain so inherited attributes are persisted
       too. */
    var entity;
    for (entity = [object entity]; entity != nil; entity = [entity superentity]) {
        for (var key of CDEach([entity attributesByName])) {
            if ([row objectForKey:key] != nil)
                continue;
            var value = [object valueForKey:key];
            if (value != nil)
                [row setObject:value forKey:key];
        }
        /* Relationships are stored as reference objects: the
           destination's reference for a to-one, an array of references
           for a to-many. */
        for (var key of CDEach([entity relationshipsByName])) {
            if ([row objectForKey:key] != nil)
                continue;
            var relationship =
                [[entity relationshipsByName] objectForKey:key];
            var value = [object valueForKey:key];
            if (value == nil)
                continue;
            if ([relationship isToMany]) {
                var refs = [CPMutableArray array];
                for (var member of CDEach(value))
                    [refs addObject:[self referenceObjectForObjectID:
                                              [member objectID]]];
                [row setObject:refs forKey:key];
            }
            else
                [row setObject:[self referenceObjectForObjectID:
                                         [value objectID]]
                        forKey:key];
        }
    }
    [table setObject:row forKey:ref];
}

- executeRequest:request
         withContext:context
               error:(@ref)error
{
    if ([request requestType] == CPFetchRequestType) {
        [self setFetchRequestCount:[self fetchRequestCount] + 1];
        var fetch = request;
        var entity = [fetch entity];
        var results = [CPMutableArray array];
        var entities =
            [CPMutableArray arrayWithObject:entity];
        /* The store is responsible for including subentity instances when
           the fetch asks for them (the default). */
        if ([fetch includesSubentities]) {
            var i;
            for (i = 0; i < [entities count]; i++)
                [entities addObjectsFromArray:
                    [[entities objectAtIndex:i] subentities]];
        }
        for (var fetchEntity of CDEach(entities)) {
            var table = [[self rows] objectForKey:[fetchEntity name]];
            for (var ref of CDEach(table)) {
                var objectID =
                    [self newObjectIDForEntity:fetchEntity referenceObject:ref];
                [results addObject:[context objectWithID:objectID]];
            }
        }
        if ([fetch predicate] != nil)
            [results filterUsingPredicate:[fetch predicate]];
        /* An incremental store handles CPCountResultType itself (the
           context forwards the request), returning an array holding a
           single CPNumber. */
        if ([fetch resultType] == CPCountResultType)
            return [CPArray arrayWithObject:
                [CPNumber numberWithUnsignedInteger:[results count]]];
        if ([[fetch sortDescriptors] count] > 0)
            [results sortUsingDescriptors:[fetch sortDescriptors]];
        /* Dictionary rows come straight from the persisted rows,
           matching Apple's "reflects the store, never pending changes"
           contract for CPDictionaryResultType. */
        if ([fetch resultType] == CPDictionaryResultType) {
            var names = [CPMutableArray array];
            if ([[fetch propertiesToFetch] count] > 0) {
                for (var p of CDEach([fetch propertiesToFetch]))
                    [names addObject:[p isKindOfClass:[CPString class]]
                        ? p : [p name]];
            }
            else
                [names addObjectsFromArray:
                    [[[entity attributesByName] allKeys]
                        sortedArrayUsingSelector:@selector(compare:)]];

            var rows = [CPMutableArray array];
            for (var object of CDEach(results)) {
                var stored = [[[self rows]
                    objectForKey:[[[object objectID] entity] name]]
                    objectForKey:[self referenceObjectForObjectID:
                                           [object objectID]]];
                var row = [CPMutableDictionary dictionary];
                for (var name of CDEach(names)) {
                    var value = [stored objectForKey:name];
                    if (value != nil)
                        [row setObject:value forKey:name];
                }
                if ([fetch returnsDistinctResults] &&
                    [rows containsObject:row])
                    continue;
                [rows addObject:row];
            }
            return rows;
        }
        return results;
    }

    if ([request requestType] == CPSaveRequestType) {
        if ([self saveError]) {
            if (error) @deref(error) = [self saveError];
            return nil;
        }
        [self setSaveRequestCount:[self saveRequestCount] + 1];
        var save = request;
        if ([self conflictingSaves] > 0 && [[save updatedObjects] count] > 0) {
            [self setConflictingSaves:[self conflictingSaves] - 1];
            var conflicts = [CPMutableArray array];
            for (var object of CDEach([save updatedObjects])) {
                var ref = [self referenceObjectForObjectID:[object objectID]];
                var row = [[self tableForEntityName:[[object entity] name]] objectForKey:ref];
                [conflicts addObject:[[CPMergeConflict alloc] initWithSource:object
                                                                  newVersion:2
                                                                  oldVersion:1
                                                              cachedSnapshot:row
                                                           persistedSnapshot:row]];
            }
            if (error)
                @deref(error) = [CPError errorWithDomain:CPCocoaErrorDomain
                                             code:CPPersistentStoreSaveConflictsError
                                         userInfo:[CPDictionary dictionaryWithObject:conflicts
                                                                              forKey:CPPersistentStoreSaveConflictsErrorKey]];
            return nil;
        }
        [self setLastInsertedCount:[[save insertedObjects] count]];
        [self setLastUpdatedCount:[[save updatedObjects] count]];
        [self setLastDeletedCount:[[save deletedObjects] count]];
        for (var object of CDEach([save insertedObjects]))
            [self writeRowForObject:object];
        for (var object of CDEach([save updatedObjects]))
            [self writeRowForObject:object];
        for (var object of CDEach([save deletedObjects])) {
            var ref = [self referenceObjectForObjectID:[object objectID]];
            [[self tableForEntityName:[[object entity] name]] removeObjectForKey:ref];
        }
        return [CPArray array];
    }

    return nil;
}

- newValuesForObjectWithID:objectID
                                         withContext:context
                                               error:(@ref)error
{
    [self setNewValuesCallCount:[self newValuesCallCount] + 1];
    var ref = [self referenceObjectForObjectID:objectID];
    var row = [[[self rows] objectForKey:[[objectID entity] name]] objectForKey:ref];
    if (row == nil) {
        if (error != nil)
            @deref(error) = [CPError errorWithDomain:CPCocoaErrorDomain
                                         code:133000
                                     userInfo:nil];
        return nil;
    }

    /* Attributes are returned as stored; a to-one relationship is
       returned as a real CPManagedObjectID so faulting can satisfy it
       from the node without a newValueForRelationship: round trip.
       To-many relationships are not part of the node, matching Apple's
       contract. */
    var values = [CPMutableDictionary dictionary];
    var relationships = [[objectID entity] relationshipsByName];
    for (var key of CDEach(row)) {
        var relationship =
            [relationships objectForKey:key];
        if (relationship == nil) {
            [values setObject:[row objectForKey:key] forKey:key];
            continue;
        }
        if ([relationship isToMany])
            continue;
        /* A to-one stored as CPNull is one the store knows has none. */
        if ([row objectForKey:key] == [CPNull null]) {
            [values setObject:[CPNull null] forKey:key];
            continue;
        }
        [values setObject:[self newObjectIDForEntity:
                                    [relationship destinationEntity]
                                     referenceObject:[row objectForKey:key]]
                   forKey:key];
    }
    return [[CPIncrementalStoreNode alloc] initWithObjectID:objectID
                                                 withValues:values
                                                    version:1];
}

/* Hand-translated: there is one thread, so nothing else can hold the
   coordinator and a call into the store is always made under it. */
- coordinatorIsLockedByThisThread
{
    return YES;
}

- newValueForRelationship:relationship
              forObjectWithID:objectID
                  withContext:context
                        error:(@ref)error
{
    [self setRelationshipCallCount:[self relationshipCallCount] + 1];
    if (![self coordinatorIsLockedByThisThread])
        [self setUnlockedRelationshipCallCount:[self unlockedRelationshipCallCount] + 1];

    var ref = [self referenceObjectForObjectID:objectID];
    var row = [[[self rows] objectForKey:[[objectID entity] name]]
                            objectForKey:ref];
    var stored = [row objectForKey:[relationship name]];

    if ([relationship isToMany]) {
        var ids = [CPMutableArray array];
        for (var memberRef of CDEach(stored))
            [ids addObject:[self newObjectIDForEntity:
                                     [relationship destinationEntity]
                                  referenceObject:memberRef]];
        return ids;
    }

    if (stored == nil)
        return [CPNull null];
    return [self newObjectIDForEntity:[relationship destinationEntity]
                      referenceObject:stored];
}

- obtainPermanentIDsForObjects:array error:(@ref)error
{
    [self setObtainPermanentIDsCallCount:[self obtainPermanentIDsCallCount] + 1];
    if ([self permanentIDsError]) {
        if (error) @deref(error) = [self permanentIDsError];
        return nil;
    }
    var result = [CPMutableArray array];
    for (var object of CDEach(array)) {
        [self setNextReferenceNumber:[self nextReferenceNumber] + 1];
        var ref =
            [CPString stringWithFormat:@"ref-%d", [self nextReferenceNumber]];
        [result addObject:[self newObjectIDForEntity:[object entity]
                                     referenceObject:ref]];
    }
    return result;
}

@end

@implementation MismatchIncrementalStore : MemoryIncrementalStore
@end

function IncrementalStoreTestModel()
{
    var name = [[CPAttributeDescription alloc] init];
    [name setName:@"name"];
    [name setAttributeType:CPStringAttributeType];

    var age = [[CPAttributeDescription alloc] init];
    [age setName:@"age"];
    [age setAttributeType:CPInteger32AttributeType];

    /* manager <-->> reports, both on Person, so relationship faulting
       can be exercised against the store. */
    var managerRel =
        [[CPRelationshipDescription alloc] init];
    [managerRel setName:@"manager"];
    [managerRel setMinCount:1];
    [managerRel setMaxCount:1];
    [managerRel setOptional:YES];

    var reportsRel =
        [[CPRelationshipDescription alloc] init];
    [reportsRel setName:@"reports"];
    [reportsRel setMinCount:0];
    [reportsRel setMaxCount:0];
    [reportsRel setOptional:YES];

    var entity = [[CPEntityDescription alloc] init];
    [entity setName:@"Person"];
    [entity setManagedObjectClassName:@"CPManagedObject"];

    [managerRel setDestinationEntity:entity];
    [managerRel setInverseRelationship:reportsRel];
    [reportsRel setDestinationEntity:entity];
    [reportsRel setInverseRelationship:managerRel];

    [entity setProperties:
        [CPArray arrayWithObjects:name, age, managerRel, reportsRel, nil]];

    /* Manager is a subentity of Person and adds a `level' attribute. */
    var level = [[CPAttributeDescription alloc] init];
    [level setName:@"level"];
    [level setAttributeType:CPInteger32AttributeType];

    var manager = [[CPEntityDescription alloc] init];
    [manager setName:@"Manager"];
    [manager setManagedObjectClassName:@"CPManagedObject"];
    [manager setProperties:[CPArray arrayWithObject:level]];

    [entity setSubentities:[CPArray arrayWithObject:manager]];

    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:[CPArray arrayWithObjects:entity, manager, nil]];
    return model;
}
