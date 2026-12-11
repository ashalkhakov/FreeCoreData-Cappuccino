/*
 * CPIncrementalStore.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSIncrementalStore.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CoreDataUtilities.j"
@import "CDValueMap.j"
@import "CPUUID.j"
@import "CPPersistentStore.j"
@import "CPIncrementalStoreNode.j"
@import "CPManagedObjectID.j"

@class CPManagedObjectContext
@class CPPersistentStoreRequest
@class CPRelationshipDescription
@class CPPersistentStoreCoordinator
@global CPStoreTypeKey

/* Abstract superclass for stores which load and save data incrementally
   (record by record), such as stores backed by a service.  Subclasses
   must override:
   - loadMetadata:
   - executeRequest:withContext:error:
   - newValuesForObjectWithID:withContext:error:
   - newValueForRelationship:forObjectWithID:withContext:error:
   - obtainPermanentIDsForObjects:error:
   See Apple's NSIncrementalStore documentation for the contract.

   Port only.  A store that cannot answer at once - one whose rows are
   on a server - may implement any of these, each to be answered by
   calling the handler later, never before it returns:

   - (void)prepareRequest:(CPPersistentStoreRequest)request
              withContext:(CPManagedObjectContext)context
        completionHandler:(Function)handler             // handler(error)

     Asked before a fetch made with a CPAsynchronousFetchRequest, and
     before a save made with -saveWithCompletionHandler:.  The store
     does the work now - reads the rows the fetch asks for; sends what
     the save changes, from the objects as they are at the call, which
     may have changed by the time it is answered.  After handler(nil)
     the context makes the request as ever: -executeRequest:... and
     -obtainPermanentIDsForObjects:error: are then to answer at once
     from what was prepared.  After handler(error) nothing more is asked.

   - (void)prepareValuesForObjectWithID:(CPManagedObjectID)objectID
                            withContext:(CPManagedObjectContext)context
                      completionHandler:(Function)handler   // handler(error)

   - (void)prepareValueForRelationship:(CPRelationshipDescription)relationship
                       forObjectWithID:(CPManagedObjectID)objectID
                           withContext:(CPManagedObjectContext)context
                     completionHandler:(Function)handler   // handler(error)

     Asked when -newValuesForObjectWithID:... or
     -newValueForRelationship:... answered nil, which such a store does
     for what it has not read yet (CPNull or an empty array is a
     relationship known to be empty).  The object, or its relationship,
     is empty until the handler is called; then the store is asked
     again, and the object's observers are told. */
@implementation CPIncrementalStore : CPPersistentStore
{
    CPDictionary        _incrementalMetadata;
    CPMutableDictionary _objectIDTable;   /* entity name -> CDValueMap of reference object -> object ID */
}

- (id)initWithPersistentStoreCoordinator:(CPPersistentStoreCoordinator)root configurationName:(CPString)name URL:(CPURL)url options:(CPDictionary)options
{
    if (!(self = [super initWithPersistentStoreCoordinator:root configurationName:name URL:url options:options]))
        return nil;

    _incrementalMetadata = nil;
    _objectIDTable = [[CPMutableDictionary alloc] init];

    return self;
}

/* Returns a unique identifier for a new store at the given URL. */
+ (id)identifierForNewStoreAtURL:(CPURL)storeURL
{
    return [[CPUUID UUID] UUIDString];
}

- (CPString)type
{
    var type = [[self metadata] objectForKey:CPStoreTypeKey];

    if (type != nil)
        return type;

    var types = [CPPersistentStoreCoordinator registeredStoreTypes],
        names = [types allKeys];

    for (var index = 0; index < names.length; index++)
        if ([types objectForKey:names[index]] === [self class])
            return names[index];

    return CPStringFromClass([self class]);
}

- (CPDictionary)metadata
{
    return _incrementalMetadata;
}

- (void)setMetadata:(CPDictionary)value
{
    _incrementalMetadata = [value copy];
}

/* Subclasses must load store metadata (including CPStoreTypeKey and
   CPStoreUUIDKey) and perform validation/setup here. */
- (BOOL)loadMetadata:(@ref)error
{
    CPInvalidAbstractInvocation(self, _cmd);
    return NO;
}

/* Executes a fetch (CPFetchRequest) or save (CPSaveChangesRequest) request.
   For fetch requests with managed-object result type, returns an array of
   managed objects; for save requests, returns an empty array on success. */
- (id)executeRequest:(CPPersistentStoreRequest)request withContext:(CPManagedObjectContext)context error:(@ref)error
{
    CPInvalidAbstractInvocation(self, _cmd);
    return nil;
}

/* Returns a node containing the attribute values (and to-one relationship
   object IDs) for the given object, used to fulfill faults. */
- (CPIncrementalStoreNode)newValuesForObjectWithID:(CPManagedObjectID)objectID withContext:(CPManagedObjectContext)context error:(@ref)error
{
    CPInvalidAbstractInvocation(self, _cmd);
    return nil;
}

/* Returns the value of the given relationship: a CPManagedObjectID for a
   to-one relationship, or a collection of CPManagedObjectIDs for to-many. */
- (id)newValueForRelationship:(CPRelationshipDescription)relationship forObjectWithID:(CPManagedObjectID)objectID withContext:(CPManagedObjectContext)context error:(@ref)error
{
    CPInvalidAbstractInvocation(self, _cmd);
    return nil;
}

/* Returns permanent object IDs (created with
   newObjectIDForEntity:referenceObject:) for the given newly inserted
   objects, in the same order. */
- (CPArray)obtainPermanentIDsForObjects:(CPArray)array error:(@ref)error
{
    CPInvalidAbstractInvocation(self, _cmd);
    return nil;
}

- (void)managedObjectContextDidRegisterObjectsWithIDs:(CPArray)objectIDs
{
}

- (void)managedObjectContextDidUnregisterObjectsWithIDs:(CPArray)objectIDs
{
}

- (CDValueMap)_objectIDTableForEntity:(CPEntityDescription)entity
{
    var entityName = [entity name],
        table = [_objectIDTable objectForKey:entityName];

    if (table == nil)
    {
        table = [CDValueMap map];
        [_objectIDTable setObject:table forKey:entityName];
    }

    return table;
}

/* Creates (or returns the uniqued, previously created) permanent object ID
   for the given entity and store-specific reference data. */
- (CPManagedObjectID)newObjectIDForEntity:(CPEntityDescription)entity referenceObject:(id)data
{
    var table = [self _objectIDTableForEntity:entity],
        objectID = [table objectForKey:data];

    if (objectID == nil)
    {
        objectID = [[CPManagedObjectID alloc] initWithEntity:entity];
        [objectID setReferenceObject:data];
        [objectID setStoreIdentifier:[self identifier]];
        [objectID setPersistentStore:self];
        [table setObject:objectID forKey:data];
    }

    return objectID;
}

/* Returns the reference data used to create the given object ID. */
- (id)referenceObjectForObjectID:(CPManagedObjectID)objectID
{
    return [objectID referenceObject];
}

/* Re-registers objectID in the uniquing table under its (new) reference
   object, so subsequently created IDs for the same reference are uniqued to
   this instance.  Used when a temporary ID becomes permanent in place. */
- (void)_uniqueObjectID:(CPManagedObjectID)objectID
{
    [[self _objectIDTableForEntity:[objectID entity]] setObject:objectID forKey:[objectID referenceObject]];
}

@end
