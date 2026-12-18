@import <Foundation/Foundation.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"
@import "MemoryIncrementalStore.j"

CDDelayedStoreType = @"CDDelayedStore";

/* A store that takes its time, as one whose rows are on a server does:
   MemoryIncrementalStore's rows are the server's, and the store answers
   at once only for those it has read.  What it is asked to prepare waits
   until the test delivers it (-deliver), so that a test says when the
   network answers. */
@implementation CDDelayedStore : MemoryIncrementalStore
{
    JSObject   _known;           /* "Entity/reference" and "Entity/reference/relationship" read */
    CPArray    _waiting;         /* what is to be delivered */
    BOOL       _onlyKnown;
    CDValueMap _assigned;        /* temporary ID -> the permanent ID its row was written with */
    BOOL       _preparedSave;
    CPError    nextError @accessors;
    BOOL       forgetsRelationships @accessors;   /* at a save, as ODataKit's store does */
    int        preparedFetchCount @accessors;
    int        preparedRowCount @accessors;
    int        preparedRelationshipCount @accessors;
}

+ (CPString)type
{
    return CDDelayedStoreType;
}

- (CPString)type
{
    return CDDelayedStoreType;
}

- (BOOL)loadMetadata:(@ref)error
{
    [super loadMetadata:error];

    var metadata = [[self metadata] mutableCopy];

    [metadata setObject:CDDelayedStoreType forKey:CPStoreTypeKey];
    [self setMetadata:metadata];

    _known = {};
    _waiting = [];
    _assigned = [CDValueMap map];
    preparedFetchCount = 0;
    preparedRowCount = 0;
    preparedRelationshipCount = 0;

    return YES;
}

/* --- the test's side ------------------------------------------------ */

/* A row put on the server behind the store's back; its object ID. */
- (CPManagedObjectID)serverHas:(CPDictionary)row ofEntity:(CPEntityDescription)entity reference:(CPString)reference
{
    [[self tableForEntityName:[entity name]] setObject:row forKey:reference];

    return [self newObjectIDForEntity:entity referenceObject:reference];
}

- (CPDictionary)serverRowOfEntityNamed:(CPString)name reference:(CPString)reference
{
    return [[[super rows] objectForKey:name] objectForKey:reference];
}

- (int)waitingCount
{
    return _waiting.length;
}

/* The network answers what has been asked so far. */
- (void)deliver
{
    var waiting = _waiting;

    _waiting = [];

    for (var index = 0; index < waiting.length; index++)
        waiting[index]();
}

/* --- what it has read ----------------------------------------------- */

- (CPString)_keyOfObjectID:(CPManagedObjectID)objectID
{
    return [[objectID entity] name] + "/" + [self referenceObjectForObjectID:objectID];
}

- (BOOL)_knows:(CPManagedObjectID)objectID
{
    return !!_known[[self _keyOfObjectID:objectID]];
}

- (CPMutableDictionary)rows
{
    var all = [super rows];

    if (!_onlyKnown)
        return all;

    var known = [CPMutableDictionary dictionary],
        names = [all allKeys];

    for (var index = 0; index < names.length; index++)
    {
        var table = [all objectForKey:names[index]],
            references = [table allKeys],
            knownTable = [CPMutableDictionary dictionary];

        for (var each = 0; each < references.length; each++)
            if (_known[names[index] + "/" + references[each]])
                [knownTable setObject:[table objectForKey:references[each]] forKey:references[each]];

        [known setObject:knownTable forKey:names[index]];
    }

    return known;
}

- (CPError)_notHere:(CPString)what
{
    return [CPError errorWithDomain:CPCocoaErrorDomain code:CPPersistentStoreOperationError userInfo:[CPDictionary dictionaryWithObject:what forKey:CPLocalizedDescriptionKey]];
}

/* --- answered later -------------------------------------------------- */

- (CPError)_takeNextError
{
    var error = nextError;

    nextError = nil;

    return error;
}

- (void)prepareRequest:(CPPersistentStoreRequest)request withContext:(CPManagedObjectContext)context completionHandler:(Function)handler
{
    if ([request requestType] == CPFetchRequestType)
    {
        var fetch = [request copy];

        [fetch setResultType:CPManagedObjectResultType];
        [fetch setFetchLimit:0];
        [fetch setFetchOffset:0];

        _waiting.push(function()
        {
            var error = [self _takeNextError];

            if (error != nil)
                return handler(error);

            preparedFetchCount++;

            /* The server finds the rows, by their values; they come
               with the answer. */
            var entities = [[fetch entity]];

            for (var index = 0; index < entities.length; index++)
            {
                if ([fetch includesSubentities])
                    entities = entities.concat([entities[index] subentities]);

                var name = [entities[index] name],
                    table = [[super rows] objectForKey:name],
                    references = [table allKeys] || [];

                for (var each = 0; each < references.length; each++)
                    if ([fetch predicate] == nil || [[fetch predicate] evaluateWithObject:[table objectForKey:references[each]]])
                        _known[name + "/" + references[each]] = true;
            }

            handler(nil);
        });

        return;
    }

    /* A save: what is to be written is read now, the objects as they
       are, and written when the network answers. */
    var save = request,
        inserted = [[save insertedObjects] allObjects],
        changed = inserted.concat([[save updatedObjects] allObjects]),
        deleted = [[save deletedObjects] allObjects],
        writes = [],
        index;

    for (index = 0; index < inserted.length; index++)
    {
        var temporaryID = [inserted[index] objectID];

        if (![temporaryID isTemporaryID] || [_assigned objectForKey:temporaryID] != nil)
            continue;

        [self setNextReferenceNumber:[self nextReferenceNumber] + 1];
        [_assigned setObject:[self newObjectIDForEntity:[inserted[index] entity] referenceObject:[CPString stringWithFormat:@"ref-%d", [self nextReferenceNumber]]] forKey:temporaryID];
    }

    for (index = 0; index < changed.length; index++)
        writes.push([[changed[index] entity] name], [self _referenceOf:changed[index]], [self _rowOfObject:changed[index]], [[[changed[index] entity] relationshipsByName] allKeys]);

    var deletions = [];

    for (index = 0; index < deleted.length; index++)
        deletions.push([[deleted[index] entity] name], [self _referenceOf:deleted[index]]);

    var conflicts = nil;

    if ([self conflictingSaves] > 0 && [[save updatedObjects] count] > 0)
    {
        [self setConflictingSaves:[self conflictingSaves] - 1];
        conflicts = [];

        var updated = [[save updatedObjects] allObjects];

        for (index = 0; index < updated.length; index++)
        {
            var row = [self serverRowOfEntityNamed:[[updated[index] entity] name] reference:[self _referenceOf:updated[index]]];

            conflicts.push([[CPMergeConflict alloc] initWithSource:updated[index] newVersion:2 oldVersion:1 cachedSnapshot:row persistedSnapshot:row]);
        }
    }

    _waiting.push(function()
    {
        var error = [self _takeNextError];

        if (error == nil && conflicts != nil)
            error = [CPError errorWithDomain:CPCocoaErrorDomain code:CPPersistentStoreSaveConflictsError userInfo:[CPDictionary dictionaryWithObject:conflicts forKey:CPPersistentStoreSaveConflictsErrorKey]];

        if (error != nil)
            return handler(error);

        if (forgetsRelationships)
            for (var key in _known)
                if (key.split("/").length === 3)
                    delete _known[key];

        for (var each = 0; each < writes.length; each += 4)
        {
            [[self tableForEntityName:writes[each]] setObject:writes[each + 2] forKey:writes[each + 1]];
            _known[writes[each] + "/" + writes[each + 1]] = true;

            /* What it wrote, it has - unless relationships are to be asked
               for again. */
            for (var name = 0; !forgetsRelationships && name < writes[each + 3].length; name++)
                _known[writes[each] + "/" + writes[each + 1] + "/" + writes[each + 3][name]] = true;
        }

        for (var each = 0; each < deletions.length; each += 2)
            [[self tableForEntityName:deletions[each]] removeObjectForKey:deletions[each + 1]];

        _preparedSave = YES;
        handler(nil);
    });
}

- (CPString)_referenceOf:(CPManagedObject)object
{
    var objectID = [object objectID],
        assigned = [_assigned objectForKey:objectID];

    return [self referenceObjectForObjectID:(assigned != nil) ? assigned : objectID];
}

/* As MemoryIncrementalStore's -writeRowForObject:, of an object that
   may not have its permanent ID yet. */
- (CPDictionary)_rowOfObject:(CPManagedObject)object
{
    var row = [CPMutableDictionary dictionary],
        server = [[object objectID] isTemporaryID] ? nil : [self serverRowOfEntityNamed:[[object entity] name] reference:[self _referenceOf:object]],
        changed = [object changedValues];

    for (var entity = [object entity]; entity != nil; entity = [entity superentity])
    {
        var attributes = [[entity attributesByName] allKeys],
            relationships = [[entity relationshipsByName] allValues],
            index;

        for (index = 0; index < attributes.length; index++)
        {
            var value = [object valueForKey:attributes[index]];

            if (value != nil && [row objectForKey:attributes[index]] == nil)
                [row setObject:value forKey:attributes[index]];
        }

        for (index = 0; index < relationships.length; index++)
        {
            var key = [relationships[index] name];

            /* A relationship the save does not change is as the server
               has it: it is not read, which would ask for it. */
            if (server != nil && [changed objectForKey:key] == nil)
            {
                if ([server objectForKey:key] != nil && [row objectForKey:key] == nil)
                    [row setObject:[server objectForKey:key] forKey:key];

                continue;
            }

            var value = [object valueForKey:key];

            if (value == nil || [row objectForKey:key] != nil)
                continue;

            if (![relationships[index] isToMany])
            {
                [row setObject:[self _referenceOf:value] forKey:key];
                continue;
            }

            var members = [value allObjects],
                references = [];

            for (var each = 0; each < members.length; each++)
                references.push([self _referenceOf:members[each]]);

            [row setObject:references forKey:key];
        }
    }

    return row;
}

- (void)prepareValuesForObjectWithID:(CPManagedObjectID)objectID withContext:(CPManagedObjectContext)context completionHandler:(Function)handler
{
    _waiting.push(function()
    {
        var error = [self _takeNextError];

        if (error == nil && [self serverRowOfEntityNamed:[[objectID entity] name] reference:[self referenceObjectForObjectID:objectID]] == nil)
            error = [self _notHere:@"no such row"];

        if (error != nil)
            return handler(error);

        preparedRowCount++;
        _known[[self _keyOfObjectID:objectID]] = true;
        handler(nil);
    });
}

- (void)prepareValueForRelationship:(CPRelationshipDescription)relationship forObjectWithID:(CPManagedObjectID)objectID withContext:(CPManagedObjectContext)context completionHandler:(Function)handler
{
    _waiting.push(function()
    {
        var error = [self _takeNextError];

        if (error != nil)
            return handler(error);

        preparedRelationshipCount++;
        _known[[self _keyOfObjectID:objectID] + "/" + [relationship name]] = true;

        /* The related rows come with it. */
        var related = [super newValueForRelationship:relationship forObjectWithID:objectID withContext:context error:nil],
            members = [related isKindOfClass:[CPArray class]] ? related : ((related == nil || related === [CPNull null]) ? [] : [related]);

        for (var index = 0; index < members.length; index++)
            _known[[self _keyOfObjectID:members[index]]] = true;

        handler(nil);
    });
}

/* --- answered at once, of what it has -------------------------------- */

- (id)executeRequest:(CPPersistentStoreRequest)request withContext:(CPManagedObjectContext)context error:(@ref)error
{
    if ([request requestType] == CPFetchRequestType)
    {
        _onlyKnown = YES;

        try
        {
            return [super executeRequest:request withContext:context error:error];
        }
        finally
        {
            _onlyKnown = NO;
        }
    }

    if (!_preparedSave)
    {
        if (error)
            @deref(error) = [self _notHere:@"The store saves with -saveWithCompletionHandler:."];

        return nil;
    }

    _preparedSave = NO;
    [self setSaveRequestCount:[self saveRequestCount] + 1];
    [self setLastInsertedCount:[[request insertedObjects] count]];
    [self setLastUpdatedCount:[[request updatedObjects] count]];
    [self setLastDeletedCount:[[request deletedObjects] count]];

    return [CPArray array];
}

- (CPArray)obtainPermanentIDsForObjects:(CPArray)objects error:(@ref)error
{
    var result = [];

    for (var index = 0; index < objects.length; index++)
    {
        var temporaryID = [objects[index] objectID],
            assigned = [_assigned objectForKey:temporaryID];

        if (assigned == nil)
        {
            if (error)
                @deref(error) = [self _notHere:@"The store gives permanent IDs as it saves."];

            return nil;
        }

        [_assigned removeObjectForKey:temporaryID];
        result.push(assigned);
    }

    return result;
}

- (CPIncrementalStoreNode)newValuesForObjectWithID:(CPManagedObjectID)objectID withContext:(CPManagedObjectContext)context error:(@ref)error
{
    if (![self _knows:objectID])
        return nil;

    var node = [super newValuesForObjectWithID:objectID withContext:context error:error];

    if (!forgetsRelationships)
        return node;

    /* A row that does not say its to-ones, as a service's need not. */
    var attributes = [[objectID entity] attributesByName],
        names = [attributes allKeys],
        values = [CPMutableDictionary dictionary];

    for (var index = 0; index < names.length; index++)
    {
        var value = [node valueForPropertyDescription:[attributes objectForKey:names[index]]];

        if (value != nil)
            [values setObject:value forKey:names[index]];
    }

    return [[CPIncrementalStoreNode alloc] initWithObjectID:objectID withValues:values version:[node version]];
}

- (id)newValueForRelationship:(CPRelationshipDescription)relationship forObjectWithID:(CPManagedObjectID)objectID withContext:(CPManagedObjectContext)context error:(@ref)error
{
    if (![self _knows:objectID])
        return nil;

    /* A to-one comes with its row; a to-many is asked for. */
    if (([relationship isToMany] || forgetsRelationships) && !_known[[self _keyOfObjectID:objectID] + "/" + [relationship name]])
        return nil;

    return [super newValueForRelationship:relationship forObjectWithID:objectID withContext:context error:error];
}

@end
