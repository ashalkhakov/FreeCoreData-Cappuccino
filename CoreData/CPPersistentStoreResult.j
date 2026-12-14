/*
 * CPPersistentStoreResult.j
 * FreeCoreData for Cappuccino
 *
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/CPObject.j>

@import "CPProgress.j"

/* The translation of FreeCoreData's NSPersistentStoreResult.m. */
@implementation CPPersistentStoreResult : CPObject
@end

@implementation CPPersistentStoreAsynchronousResult : CPPersistentStoreResult
{
    CPManagedObjectContext _managedObjectContext;
    CPError                _operationError;
    CPProgress             _progress;
}

- (CPManagedObjectContext)managedObjectContext
{
    return _managedObjectContext;
}

- (CPError)operationError
{
    return _operationError;
}

- (CPProgress)progress
{
    return _progress;
}

/* Cancellation flows through the progress; the executing context
   checks it before running the fetch. */
- (void)cancel
{
    [_progress cancel];
}

@end

@implementation CPAsynchronousFetchResult : CPPersistentStoreAsynchronousResult
{
    CPAsynchronousFetchRequest _fetchRequest;
    CPArray                    _finalResult;
}

- (CPAsynchronousFetchRequest)fetchRequest
{
    return _fetchRequest;
}

- (CPArray)finalResult
{
    return _finalResult;
}

@end

@implementation CPAsynchronousFetchResult (CDPrivate)

- (id)_initWithManagedObjectContext:(CPManagedObjectContext)context fetchRequest:(CPAsynchronousFetchRequest)request progress:(CPProgress)progress
{
    if (self = [super init])
    {
        _managedObjectContext = context;
        _fetchRequest = request;
        _progress = progress;
    }

    return self;
}

- (void)_setFinalResult:(CPArray)result
{
    _finalResult = result;
}

- (void)_setOperationError:(CPError)error
{
    _operationError = error;
}

@end

/* What a batch request's result carries: a bare success flag, the
   object IDs of the affected rows, or their count. */
CPBatchInsertRequestResultTypeStatusOnly = 0x0;
CPBatchInsertRequestResultTypeObjectIDs = 0x1;
CPBatchInsertRequestResultTypeCount = 0x2;

CPStatusOnlyResultType = 0x0;
CPUpdatedObjectIDsResultType = 0x1;
CPUpdatedObjectsCountResultType = 0x2;

CPBatchDeleteResultTypeStatusOnly = 0x0;
CPBatchDeleteResultTypeObjectIDs = 0x1;
CPBatchDeleteResultTypeCount = 0x2;

/* result is a number (status or count) or an array of
   CPManagedObjectIDs, per the request's resultType. */
@implementation CPBatchInsertResult : CPPersistentStoreResult
{
    id  _result;
    int _resultType;
}

- (id)result
{
    return _result;
}

- (int)resultType
{
    return _resultType;
}

@end

@implementation CPBatchInsertResult (CDPrivate)

- (id)_initWithResult:(id)result resultType:(int)resultType
{
    if (self = [super init])
    {
        _result = result;
        _resultType = resultType;
    }

    return self;
}

@end

@implementation CPBatchUpdateResult : CPPersistentStoreResult
{
    id  _result;
    int _resultType;
}

- (id)result
{
    return _result;
}

- (int)resultType
{
    return _resultType;
}

@end

@implementation CPBatchUpdateResult (CDPrivate)

- (id)_initWithResult:(id)result resultType:(int)resultType
{
    if (self = [super init])
    {
        _result = result;
        _resultType = resultType;
    }

    return self;
}

@end

@implementation CPBatchDeleteResult : CPPersistentStoreResult
{
    id  _result;
    int _resultType;
}

- (id)result
{
    return _result;
}

- (int)resultType
{
    return _resultType;
}

@end

@implementation CPBatchDeleteResult (CDPrivate)

- (id)_initWithResult:(id)result resultType:(int)resultType
{
    if (self = [super init])
    {
        _result = result;
        _resultType = resultType;
    }

    return self;
}

@end

CPPersistentHistoryResultTypeStatusOnly = 0x0;
CPPersistentHistoryResultTypeObjectIDs = 0x1;
CPPersistentHistoryResultTypeCount = 0x2;
CPPersistentHistoryResultTypeTransactionsOnly = 0x3;
CPPersistentHistoryResultTypeChangesOnly = 0x4;
CPPersistentHistoryResultTypeTransactionsAndChanges = 0x5;

/* result is, per the request's resultType: a number (status or count),
   an array of CPManagedObjectIDs, of CPPersistentHistoryTransactions
   (with or without their changes) or of CPPersistentHistoryChanges. */
@implementation CPPersistentHistoryResult : CPPersistentStoreResult
{
    id  _result;
    int _resultType;
}

- (id)result
{
    return _result;
}

- (int)resultType
{
    return _resultType;
}

@end

@implementation CPPersistentHistoryResult (CDPrivate)

- (id)_initWithResult:(id)result resultType:(int)resultType
{
    if (self = [super init])
    {
        _result = result;
        _resultType = resultType;
    }

    return self;
}

@end
