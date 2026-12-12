/*
 * CDRowCacheTestStore.j
 * FreeCoreData for Cappuccino
 *
 * A store for the tests of what the framework does with a store that
 * reads many rows in one go: the row cache, a fetch read in batches.
 */

@import <Foundation/Foundation.j>

@import "../CoreData/CoreData.j"
@import "MemoryIncrementalStore.j"

CDRowCacheTestStoreType = @"CDRowCacheTestStore";

/* A store that reads many rows in one go, as FreeCoreData's SQLite store
   does and a remote store will: the two methods the context asks for,
   -_rowsForObjectIDs: and -_writeGeneration, over MemoryIncrementalStore.
   Its rows are the coordinator's row cache's to keep. */
@implementation CDRowCacheTestStore : MemoryIncrementalStore
{
    int _generation;
    int rowsReadInOneGo @accessors;
}

+ (CPString)type
{
    return CDRowCacheTestStoreType;
}

- (CPString)type
{
    return CDRowCacheTestStoreType;
}

- (BOOL)loadMetadata:(@ref)error
{
    [super loadMetadata:error];

    var metadata = [[self metadata] mutableCopy];

    [metadata setObject:CDRowCacheTestStoreType forKey:CPStoreTypeKey];
    [self setMetadata:metadata];

    return YES;
}

- (int)_writeGeneration
{
    return _generation || 0;
}

- (CDValueMap)_rowsForObjectIDs:(CPArray)objectIDs
{
    var rows = [CDValueMap map],
        asked = [self newValuesCallCount];

    for (var index = 0; index < objectIDs.length; index++)
    {
        var row = [self newValuesForObjectWithID:objectIDs[index] withContext:nil error:nil];

        if (row != nil)
            [rows setObject:row forKey:objectIDs[index]];
    }

    /* Counted apart from the rows asked for one at a time. */
    [self setNewValuesCallCount:asked];
    rowsReadInOneGo = (rowsReadInOneGo || 0) + objectIDs.length;

    return rows;
}

/* The IDs a fetch asks for are answered from the rows, no object
   registered: what a fetch read in batches (CDBatchFaultingArray) asks
   first.  A row is a dictionary, and answers a predicate and a sort
   descriptor by its keys. */
- (CPArray)objectIDsForFetchRequest:(CPFetchRequest)fetch
{
    var entities = [[fetch entity]],
        found = [],
        index;

    if ([fetch includesSubentities])
        for (index = 0; index < entities.length; index++)
            [entities addObjectsFromArray:[entities[index] subentities]];

    for (index = 0; index < entities.length; index++)
    {
        var table = [[self rows] objectForKey:[entities[index] name]],
            references = (table != nil) ? [table allKeys] : [];

        for (var each = 0; each < references.length; each++)
        {
            var row = [[table objectForKey:references[each]] mutableCopy];

            if ([fetch predicate] != nil && ![[fetch predicate] evaluateWithObject:row])
                continue;

            [row setObject:[self newObjectIDForEntity:entities[index] referenceObject:references[each]] forKey:@"CDRowCacheTestStoreObjectID"];
            found.push(row);
        }
    }

    if ([[fetch sortDescriptors] count] > 0)
        found = [found sortedArrayUsingDescriptors:[fetch sortDescriptors]];

    if ([fetch fetchOffset] > 0)
        found = found.slice([fetch fetchOffset]);

    if ([fetch fetchLimit] > 0)
        found = found.slice(0, [fetch fetchLimit]);

    return [found valueForKey:@"CDRowCacheTestStoreObjectID"];
}

- (id)executeRequest:(CPPersistentStoreRequest)request withContext:(CPManagedObjectContext)context error:(@ref)error
{
    if ([request requestType] == CPFetchRequestType && [request resultType] == CPManagedObjectIDResultType)
    {
        [self setFetchRequestCount:[self fetchRequestCount] + 1];

        return [self objectIDsForFetchRequest:request];
    }

    if ([request requestType] == CPSaveRequestType)
        _generation = (_generation || 0) + 1;

    return [super executeRequest:request withContext:context error:error];
}

@end
