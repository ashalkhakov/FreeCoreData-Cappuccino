/*
 * CPPersistentHistoryChangeRequest.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSPersistentHistoryChangeRequest.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CPPersistentStoreRequest.j"
@import "CPPersistentStoreResult.j"
@import "CPFetchRequest.j"
@import "CPPersistentHistoryToken.j"
@import "CPPersistentHistoryTransaction.j"

/* Fetches or purges a store's persistent history through
   -[CPManagedObjectContext executeRequest:error:], answering with a
   CPPersistentHistoryResult.  Both anchor directions are exclusive
   (verified on macOS): fetching "after" an anchor returns strictly
   newer transactions, and deleting "before" an anchor removes strictly
   older ones - the anchor's own transaction survives the purge. */
@implementation CPPersistentHistoryChangeRequest : CPPersistentStoreRequest
{
    BOOL                     _isPurge;
    CPDate                   _anchorDate;
    CPPersistentHistoryToken _anchorToken;
    int                      _anchorTransactionNumber;   /* -1: none */
    CPFetchRequest           _fetchRequest;
    int                      _resultType;
}

- (id)init
{
    if (self = [super init])
    {
        _isPurge = NO;
        _anchorDate = nil;
        _anchorToken = nil;
        _anchorTransactionNumber = -1;
        _fetchRequest = nil;
        _resultType = CPPersistentHistoryResultTypeTransactionsAndChanges;
    }

    return self;
}

+ (id)fetchHistoryAfterDate:(CPDate)date
{
    var result = [[self alloc] init];

    result._anchorDate = date;

    return result;
}

+ (id)fetchHistoryAfterToken:(CPPersistentHistoryToken)token
{
    var result = [[self alloc] init];

    result._anchorToken = token;

    return result;
}

+ (id)fetchHistoryAfterTransaction:(CPPersistentHistoryTransaction)transaction
{
    var result = [[self alloc] init];

    if (transaction != nil)
        result._anchorTransactionNumber = [transaction transactionNumber];

    return result;
}

/* The predicate-filtered flavor: fetchRequest's entity is
   +[CPPersistentHistoryTransaction entityDescription] (its predicate
   filters whole transactions, and the result holds transactions) or
   +[CPPersistentHistoryChange entityDescription] (its predicate
   filters individual changes, and the result holds the matching
   changes themselves - macOS-arbitrated).  Results come back in
   transaction order; sort descriptors raise
   CPInvalidArgumentException.  fetchLimit/fetchOffset apply to the
   result's top-level collection. */
+ (id)fetchHistoryWithFetchRequest:(CPFetchRequest)fetchRequest
{
    var result = [[self alloc] init];

    result._fetchRequest = fetchRequest;

    return result;
}

+ (id)deleteHistoryBeforeDate:(CPDate)date
{
    var result = [self fetchHistoryAfterDate:date];

    result._isPurge = YES;
    result._resultType = CPPersistentHistoryResultTypeStatusOnly;

    return result;
}

+ (id)deleteHistoryBeforeToken:(CPPersistentHistoryToken)token
{
    var result = [self fetchHistoryAfterToken:token];

    result._isPurge = YES;
    result._resultType = CPPersistentHistoryResultTypeStatusOnly;

    return result;
}

+ (id)deleteHistoryBeforeTransaction:(CPPersistentHistoryTransaction)transaction
{
    var result = [self fetchHistoryAfterTransaction:transaction];

    result._isPurge = YES;
    result._resultType = CPPersistentHistoryResultTypeStatusOnly;

    return result;
}

- (int)requestType
{
    return CPPersistentHistoryRequestType;
}

- (int)resultType
{
    return _resultType;
}

- (void)setResultType:(int)resultType
{
    _resultType = resultType;
}

- (CPPersistentHistoryToken)token
{
    return _anchorToken;
}

/* Settable, as on Apple: the canonical multi-writer pattern anchors
   with fetchHistoryAfterToken: and then sets a fetch request carrying
   the author predicate, combining "only what is new" with "only the
   other writers". */
- (CPFetchRequest)fetchRequest
{
    return _fetchRequest;
}

- (void)setFetchRequest:(CPFetchRequest)fetchRequest
{
    _fetchRequest = fetchRequest;
}

- (id)copy
{
    var copy = [[[self class] alloc] init];

    copy._isPurge = _isPurge;
    copy._anchorDate = _anchorDate;
    copy._anchorToken = _anchorToken;
    copy._anchorTransactionNumber = _anchorTransactionNumber;
    copy._fetchRequest = _fetchRequest;
    copy._resultType = _resultType;
    [copy setAffectedStores:[self affectedStores]];

    return copy;
}

/* Reading the request: additions of FreeCoreData's, so that a store
   outside the framework can implement history.  Apple publishes only
   -token, -fetchRequest and -resultType, which is not enough for a store
   to act on a history request. */

/* YES when the request deletes history (deleteHistoryBefore...), NO when
   it fetches (fetchHistoryAfter...). */
- (BOOL)isPurgeRequest
{
    return _isPurge;
}

/* The date anchor, or nil when the request was anchored by token or by
   transaction. */
- (CPDate)anchorDate
{
    return _anchorDate;
}

/* The transaction-number anchor, or -1 when the request was anchored by
   date or by token.  (The token anchor is -token, above.) */
- (int)anchorTransactionNumber
{
    return _anchorTransactionNumber;
}

@end

/* The original spellings, kept because the in-tree store and the tests
   use them; each is the public accessor above. */
@implementation CPPersistentHistoryChangeRequest (CDPrivate)

- (BOOL)_isPurge
{
    return [self isPurgeRequest];
}

- (CPDate)_anchorDate
{
    return [self anchorDate];
}

- (CPPersistentHistoryToken)_anchorToken
{
    return _anchorToken;
}

- (int)_anchorTransactionNumber
{
    return [self anchorTransactionNumber];
}

@end
