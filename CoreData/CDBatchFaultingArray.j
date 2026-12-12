/*
 * CDBatchFaultingArray.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/CDBatchFaultingArray.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 *
 * MIT licence: see LICENSE.
 */

@import <Foundation/CPArray.j>
@import <Foundation/CPException.j>

@class CPManagedObject
@class CPManagedObjectContext
@class CPFetchRequest
@class CPPersistentStore

/* The answer to a fetch with a batch size, as Apple's batch-faulting
   array: every object's ID is read when the fetch runs, but an object is
   registered in the context, and the rows of its batch read in one go,
   only when it or another of its batch is first asked for.  The store
   reads rows with -_rowsForObjectIDs: and -_writeGeneration.

   An array here is JavaScript's, and is read as one (found[15], .length,
   Foundation's own methods): so this is a JavaScript array too, of this
   class, whose members are properties that read their batch when first
   asked for and are plain members from then on.  -count and
   -objectAtIndex: are therefore the superclass's, and a copy is a plain
   array of the objects, every batch read.  It is an answer, not to be
   changed. */
@implementation CDBatchFaultingArray : _CPJavaScriptArray
{
    CPArray                _objectIDs;
    CPPersistentStore      _store;
    CPManagedObjectContext _context;
    CPFetchRequest         _request;
    int                    _batchSize;
}

/* A JavaScript array that knows its class, with what it holds beside its
   members kept out of an enumeration of them. */
+ (id)alloc
{
    var array = [],
        hidden = function(value)
        {
            return { value:value, writable:true, enumerable:NO, configurable:YES };
        };

    Object.defineProperties(array,
    {
        isa:hidden(self),
        _objectIDs:hidden(nil),
        _store:hidden(nil),
        _context:hidden(nil),
        _request:hidden(nil),
        _batchSize:hidden(0)
    });

    return array;
}

- (id)initWithObjectIDs:(CPArray)objectIDs store:(CPPersistentStore)store context:(CPManagedObjectContext)context request:(CPFetchRequest)request
{
    _objectIDs = [objectIDs copy];
    _store = store;
    _context = context;
    _request = [request copy];
    _batchSize = [request fetchBatchSize];

    var count = _objectIDs.length,
        member = function(index)
        {
            return {
                get:function()
                {
                    [self _readBatchAtIndex:index];

                    return self[index];
                },
                enumerable:YES,
                configurable:YES
            };
        };

    for (var index = 0; index < count; index++)
        Object.defineProperty(self, index, member(index));

    return self;
}

/* The context finalizes each batch as it is read, not the whole answer. */
- (BOOL)_finalizesItsBatches
{
    return YES;
}

- (void)_readBatchAtIndex:(int)index
{
    var start = index - index % _batchSize,
        end = MIN(start + _batchSize, _objectIDs.length),
        batch = [],
        i;

    for (i = start; i < end; i++)
        batch.push([_context objectWithID:_objectIDs[i]]);

    if ([_request includesPropertyValues])
        [_context _prefetchRowsForObjects:batch fromStore:_store];

    for (i = start; i < end; i++)
        Object.defineProperty(self, i, { value:batch[i - start], writable:YES, enumerable:YES, configurable:YES });

    [_context _finalizeFetchedObjects:batch request:_request];
}

/* Found by ID, without reading any batch: an object of this context is
   the one registered for its ID. */
- (int)indexOfObject:(id)object
{
    if (object == nil || !object.isa || ![object isKindOfClass:[CPManagedObject class]] || [object managedObjectContext] !== _context)
        return CPNotFound;

    return [_objectIDs indexOfObject:[object objectID]];
}

- (BOOL)containsObject:(id)object
{
    return [self indexOfObject:object] !== CPNotFound;
}

@end
