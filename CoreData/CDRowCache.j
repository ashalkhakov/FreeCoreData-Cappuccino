/*
 * CDRowCache.j
 * FreeCoreData for Cappuccino
 *
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/CPObject.j>
@import <Foundation/CPDate.j>

@import "CPIncrementalStoreNode.j"
@import "CPManagedObjectID.j"

@implementation CDRowCacheEntry : CPObject
{
    CPManagedObjectID      _objectID;
    CPIncrementalStoreNode _row;
    CPTimeInterval         _readAt;
    CPUInteger             _holders;
    /* While no context holds it: its place in its store's retained rows. */
    CDRowCacheEntry        _older;
    CDRowCacheEntry        _newer;
}

- (id)init
{
    if (self = [super init])
    {
        _readAt = 0;
        _holders = 0;
    }

    return self;
}

@end

/* The rows of a store kept while no context holds them, the least
   recently let go of oldest. */
@implementation CDRowCacheRetention : CPObject
{
    CPUInteger      _limit;
    CPTimeInterval  _interval;   /* none when not positive */
    CPUInteger      _count;
    CDRowCacheEntry _oldest;
    CDRowCacheEntry _newest;
}

- (id)init
{
    if (self = [super init])
    {
        _limit = 0;
        _interval = 0;
        _count = 0;
    }

    return self;
}

@end

/* A coordinator's row cache, as Apple's coordinator keeps one for its
   SQLite store: the rows the stores that read many rows in one go
   answered, by object ID, each with the time it was read.  A row is kept
   while some context of the coordinator holds its object (has it
   registered) and let go when none does.  A context filling a fault takes
   the row from here when it is no older than the context's
   stalenessInterval allows (a negative interval: any age; 0: none), and
   asks the store otherwise; a fetch's rows and a save's rows read back
   refresh it.

   Beyond Apple's: a store added with CDRowCacheRetainedRowsOption has
   the rows no context holds any longer kept too (-retainRowsOfStore:...),
   up to that many, the least recently let go of forgotten first, and none
   read longer ago than its CDRowCacheRetentionIntervalOption.

   The translation of FreeCoreData's CDRowCache.m, without its lock: an
   entry is found by its object ID's UID, a store's retention by the
   store's. */
@implementation CDRowCache : CPObject
{
    Map _entries;      /* object ID's UID -> CDRowCacheEntry */
    Map _retentions;   /* store's UID -> CDRowCacheRetention */
}

- (id)init
{
    if (self = [super init])
    {
        _entries = new Map();
        _retentions = new Map();
    }

    return self;
}

/* Keeps, of store's rows no context holds, the limit last let go of,
   while read no longer than interval ago (no limit if not positive). */
- (void)retainRowsOfStore:(CPPersistentStore)store limit:(CPUInteger)limit interval:(CPTimeInterval)interval
{
    var retention = [[CDRowCacheRetention alloc] init];

    retention._limit = limit;
    retention._interval = interval;
    _retentions.set([store UID], retention);
}

- (CDRowCacheRetention)_retentionOfStore:(CPPersistentStore)store
{
    return (store == nil) ? nil : (_retentions.get([store UID]) || nil);
}

- (void)_retain:(CDRowCacheEntry)entry in:(CDRowCacheRetention)retention
{
    entry._older = retention._newest;
    entry._newer = nil;

    if (retention._newest != nil)
        retention._newest._newer = entry;
    else
        retention._oldest = entry;

    retention._newest = entry;
    retention._count++;
}

- (void)_unretain:(CDRowCacheEntry)entry in:(CDRowCacheRetention)retention
{
    if (retention == nil)
        return;

    if (entry._older != nil)
        entry._older._newer = entry._newer;
    else
        retention._oldest = entry._newer;

    if (entry._newer != nil)
        entry._newer._older = entry._older;
    else
        retention._newest = entry._older;

    entry._older = entry._newer = nil;
    retention._count--;
}

- (BOOL)_hasExpired:(CDRowCacheEntry)entry in:(CDRowCacheRetention)retention
{
    return retention != nil && retention._interval > 0 &&
           [CPDate timeIntervalSinceReferenceDate] - entry._readAt > retention._interval;
}

/* Forgets entry, which no context holds. */
- (void)_drop:(CDRowCacheEntry)entry
{
    var retention = [self _retentionOfStore:[entry._objectID persistentStore]];

    if (retention != nil)
        [self _unretain:entry in:retention];

    _entries.delete([entry._objectID UID]);
}

/* A context holds, or lets go of, the object of a permanent ID. */
- (void)holdObjectID:(CPManagedObjectID)objectID
{
    var entry = _entries.get([objectID UID]);

    if (entry == nil)
    {
        entry = [[CDRowCacheEntry alloc] init];
        entry._objectID = objectID;
        _entries.set([objectID UID], entry);
    }
    else if (entry._holders === 0)
    {
        var retention = [self _retentionOfStore:[objectID persistentStore]];

        [self _unretain:entry in:retention];

        if ([self _hasExpired:entry in:retention])
            entry._row = nil;
    }

    entry._holders++;
}

- (void)releaseObjectID:(CPManagedObjectID)objectID
{
    var entry = _entries.get([objectID UID]);

    if (entry != nil && --entry._holders === 0)
    {
        var retention = [self _retentionOfStore:[objectID persistentStore]];

        if (retention == nil || entry._row == nil || [self _hasExpired:entry in:retention])
            _entries.delete([objectID UID]);
        else
        {
            [self _retain:entry in:retention];

            while (retention._count > retention._limit ||
                   (retention._oldest != nil && [self _hasExpired:retention._oldest in:retention]))
                [self _drop:retention._oldest];
        }
    }
}

/* The row of objectID read no longer ago than staleness, or nil. */
- (CPIncrementalStoreNode)rowForObjectID:(CPManagedObjectID)objectID staleness:(CPTimeInterval)staleness
{
    if (staleness === 0)
        return nil;

    var entry = _entries.get([objectID UID]);

    if (entry != nil && entry._row != nil &&
        (staleness < 0 || [CPDate timeIntervalSinceReferenceDate] - entry._readAt <= staleness))
        return entry._row;

    return nil;
}

/* Keeps row as objectID's, read now - if some context holds the object. */
- (void)setRow:(CPIncrementalStoreNode)row forObjectID:(CPManagedObjectID)objectID
{
    if (row == nil)
        return;

    var entry = _entries.get([objectID UID]);

    if (entry != nil)
    {
        entry._row = row;
        entry._readAt = [CPDate timeIntervalSinceReferenceDate];
    }
}

/* Forgets objectID's row, keeping its holders: the next read asks the store. */
- (void)forgetRowForObjectID:(CPManagedObjectID)objectID
{
    var entry = _entries.get([objectID UID]);

    if (entry != nil && entry._holders === 0)
        [self _drop:entry];
    else if (entry != nil)
        entry._row = nil;
}

/* Forgets every row of store (removed from its coordinator). */
- (void)forgetRowsOfStore:(CPPersistentStore)store
{
    var entries = Array.from(_entries.values());

    for (var index = 0; index < entries.length; index++)
    {
        var entry = entries[index];

        if ([entry._objectID persistentStore] !== store)
            continue;

        if (entry._holders === 0)
            [self _drop:entry];
        else
            entry._row = nil;
    }

    _retentions.delete([store UID]);
}

@end
