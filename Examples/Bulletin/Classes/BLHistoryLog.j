/*
 * BLHistoryLog.j
 * Bulletin, a sample of FreeCoreData for Cappuccino
 *
 * The store's transaction log, read and compacted.  It is store-wide -
 * records in the store's database, the same from every stack - so any
 * stack's container serves.
 */

@import <Foundation/Foundation.j>
@import <CoreData/CoreData.j>

@import "BLHistoryReader.j"

@implementation BLHistoryLog : CPObject
{
    CPPersistentContainer _container;
}

- (id)initWithContainer:(CPPersistentContainer)container
{
    if (self = [super init])
        _container = container;

    return self;
}

- (CPManagedObjectContext)context
{
    return [_container viewContext];
}

/* Every transaction still in the store, with its changes (the default
   result type): the date-anchored fetch, from the beginning of time.
   nil with the error when the history could not be fetched. */
- (CPArray)transactions:(@ref)error
{
    var request = [CPPersistentHistoryChangeRequest fetchHistoryAfterDate:[CPDate distantPast]];

    return [[[self context] executeRequest:request error:error] result];
}

/* How many transactions the store still holds, through the Count result
   type. */
- (int)transactionCount
{
    var request = [CPPersistentHistoryChangeRequest fetchHistoryAfterDate:[CPDate distantPast]];

    [request setResultType:CPPersistentHistoryResultTypeCount];

    return [[[self context] executeRequest:request error:nil] result] || 0;
}

/* The safe purge: the history every one of the readers has merged goes,
   and no more.  Answers how many transactions were purged, -1 with the
   error when they could not be. */
- (int)compactWhatReadersHaveMerged:(CPArray)readers error:(@ref)error
{
    var floor = [BLHistoryReader oldestMergedThroughDateOfReaders:readers];

    if (floor == nil)
        return 0;

    var before = [self transactionCount];

    if ([[self context] executeRequest:[CPPersistentHistoryChangeRequest deleteHistoryBeforeDate:floor] error:error] == nil)
        return -1;

    return before - [self transactionCount];
}

@end
