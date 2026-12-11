/*
 * CPPersistentStoreResult.j
 * FreeCoreData for Cappuccino
 *
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/CPObject.j>

@import "CPProgress.j"

/* The translation of FreeCoreData's NSPersistentStoreResult.m, as far as
   there are requests for its results here: the results of batch and
   history requests come with those requests. */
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
