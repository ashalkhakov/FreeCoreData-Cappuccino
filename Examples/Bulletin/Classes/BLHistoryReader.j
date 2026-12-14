/*
 * BLHistoryReader.j
 * Bulletin, a sample of FreeCoreData for Cappuccino
 *
 * One writer's stack, and its consumer of the persistent history: the
 * half of the sample that matters.  A stack's view context never sees
 * another stack's saves on its own - they happen through another
 * coordinator, in this page or in another tab - so the reader runs the
 * canonical merge (-mergeNewHistory:) each time the store says there is
 * something new: fetch the history after the last merged token, without
 * what this context wrote itself, replay each transaction's
 * objectIDNotification into the context, then advance the token and
 * keep it.
 */

@import <Foundation/Foundation.j>
@import <CoreData/CoreData.j>

var BLTokenDefaultsKey = function(/* CPString */ author)
{
    return @"BLMergedToken." + author;
};

var BLDateDefaultsKey = function(/* CPString */ author)
{
    return @"BLMergedThrough." + author;
};

@implementation BLHistoryReader : CPObject
{
    CPPersistentContainer    _container;
    CPString                 _author;
    CPPersistentHistoryToken _lastToken;           /* merged everything up to here */
    CPDate                   _mergedThroughDate;
    int                      _lastMergedCount;
}

/* The oldest moment any of the readers has merged through: what may be
   purged of the history is older than that.  Purging below it is safe -
   every consumer has replayed those transactions; purging above it would
   lose changes for the consumer that is behind.  (Stacks that do not
   know each other keep their positions where each can read them; the
   readers here just answer.) */
+ (CPDate)oldestMergedThroughDateOfReaders:(CPArray)readers
{
    var floor = nil;

    for (var index = 0; index < [readers count]; index++)
    {
        var through = [readers[index] mergedThroughDate];

        if (floor == nil || [through compare:floor] === CPOrderedAscending)
            floor = through;
    }

    return floor;
}

- (id)initWithContainer:(CPPersistentContainer)container author:(CPString)author
{
    if (self = [super init])
    {
        _container = container;
        _author = [author copy];
        _mergedThroughDate = [CPDate distantPast];
        _lastMergedCount = 0;

        var context = [container viewContext];

        /* The author every save of this stack is recorded under: its
           identity in the history's log. */
        [context setTransactionAuthor:_author];

        /* And the context's own name.  A page is what a process is to
           Core Data, and the sample in two tabs has two stacks of each
           author: the name tells this one's saves from the other tab's. */
        [context setName:@"board-" + author + @"-" + Math.random().toString(36).substring(2, 8)];

        /* Apple caches fetched rows per coordinator, and with the default
           staleness interval another stack's writes stay invisible even
           after a merge.  FreeCoreData reads the store on every refresh;
           the line is kept for what it says of Core Data. */
        [context setStalenessInterval:0];

        [self restoreMergePosition];
    }

    return self;
}

- (CPString)author
{
    return _author;
}

- (CPManagedObjectContext)context
{
    return [_container viewContext];
}

- (CPPersistentHistoryToken)lastToken
{
    return _lastToken;
}

/* The moment up to which this reader has merged everything. */
- (CPDate)mergedThroughDate
{
    return _mergedThroughDate;
}

/* How many transactions the last merge replayed. */
- (int)lastMergedCount
{
    return _lastMergedCount;
}

/* --- the merge: the heart of the sample -------------------------------- */

/* Whose transactions are merged: every one but this context's own - the
   other author's, and this author's written in another tab. */
- (CPPredicate)predicateForOthersTransactions
{
    return [CPPredicate predicateWithFormat:@"author != %@ OR contextName != %@", _author, [[self context] name]];
}

/* The canonical persistent-history consumer:

     1. anchor the request at the last merged token ("only what is new"),
     2. attach a Transaction-entity fetch request whose predicate leaves
        out the reader's own saves ("only the other writers"),
     3. replay each transaction's objectIDNotification into the context,
     4. advance the token to the store's current position and remember
        the moment - everything at or before it is now merged or the
        reader's own.

   The inner fetch request is built from entityDescriptionWithContext:,
   and has no sort descriptors: history arrives in transaction order, and
   they would raise.  NO with the error when the history could not be
   fetched; -lastMergedCount says how many transactions were replayed. */
- (BOOL)mergeNewHistory:(@ref)error
{
    var context = [self context],
        request = [CPPersistentHistoryChangeRequest fetchHistoryAfterToken:_lastToken],
        othersOnly = [[CPFetchRequest alloc] init],
        fetchError = nil;

    [othersOnly setEntity:[CPPersistentHistoryTransaction entityDescriptionWithContext:context]];
    [othersOnly setPredicate:[self predicateForOthersTransactions]];
    [request setFetchRequest:othersOnly];

    var result = [context executeRequest:request error:@ref(fetchError)];

    /* The token names history that was purged: what was missed cannot
       be told, so the reader starts again - everything the context has
       read is read again, and the token is the store's current one. */
    if (result == nil && [fetchError code] === CPPersistentHistoryTokenExpiredError)
    {
        [context refreshAllObjects];
        [self _advance];
        _lastMergedCount = 0;

        return YES;
    }

    if (result == nil)
    {
        if (error)
            @deref(error) = fetchError;

        return NO;
    }

    var transactions = [result result];

    for (var index = 0; index < [transactions count]; index++)
        [context mergeChangesFromContextDidSaveNotification:[transactions[index] objectIDNotification]];

    /* Advance even when nothing merged: the transactions the predicate
       left out are this context's own saves, which it has by
       definition. */
    [self _advance];
    _lastMergedCount = [transactions count];

    return YES;
}

- (void)_advance
{
    _lastToken = [[_container persistentStoreCoordinator] currentPersistentHistoryTokenFromStores:nil];
    _mergedThroughDate = [CPDate date];
    [self saveMergePosition];
}

/* --- the token, kept ------------------------------------------------- */

/* A token is CPCoding: its archive is kept in the user defaults (the
   browser's local storage), per author, so that the page loaded again
   resumes where it stopped instead of replaying from the top. */
- (void)saveMergePosition
{
    if (_lastToken == nil)
        return;

    var defaults = [CPUserDefaults standardUserDefaults];

    [defaults setObject:[[CPKeyedArchiver archivedDataWithRootObject:_lastToken] rawString] forKey:BLTokenDefaultsKey(_author)];
    [defaults setObject:_mergedThroughDate forKey:BLDateDefaultsKey(_author)];
}

- (void)restoreMergePosition
{
    var defaults = [CPUserDefaults standardUserDefaults],
        archive = [defaults objectForKey:BLTokenDefaultsKey(_author)],
        through = [defaults objectForKey:BLDateDefaultsKey(_author)];

    if (archive != nil)
    {
        try
        {
            var token = [CPKeyedUnarchiver unarchiveObjectWithData:[CPData dataWithRawString:archive]];

            if ([token isKindOfClass:[CPPersistentHistoryToken class]])
                _lastToken = token;
        }
        catch (exception)
        {
            CPLog.warn(@"Bulletin[" + _author + @"]: could not restore the merge token: " + exception);
        }
    }

    if ([through isKindOfClass:[CPDate class]])
        _mergedThroughDate = through;
}

@end
