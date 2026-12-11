/*
 * CPAsynchronousFetchRequest.j
 * FreeCoreData for Cappuccino
 *
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import "CPPersistentStoreRequest.j"
@import "CPFetchRequest.j"

/* A fetch whose result comes later: -[CPManagedObjectContext
   executeRequest:error:] answers a CPAsynchronousFetchResult at once and
   calls the completion block, a function of that result, when the fetch
   has run.  The translation of FreeCoreData's
   NSAsynchronousFetchRequest.m. */
@implementation CPAsynchronousFetchRequest : CPPersistentStoreRequest
{
    CPFetchRequest _fetchRequest;
    Function       _completionBlock;
    int            _estimatedResultCount;
}

- (id)initWithFetchRequest:(CPFetchRequest)request completionBlock:(Function)blk
{
    if (self = [super init])
    {
        _fetchRequest = request;
        _completionBlock = blk;
        _estimatedResultCount = 0;
    }

    return self;
}

- (int)requestType
{
    return CPFetchRequestType;
}

- (CPFetchRequest)fetchRequest
{
    return _fetchRequest;
}

- (Function)completionBlock
{
    return _completionBlock;
}

- (int)estimatedResultCount
{
    return _estimatedResultCount;
}

- (void)setEstimatedResultCount:(int)count
{
    _estimatedResultCount = count;
}

- (id)copy
{
    var result = [super copy];

    result._fetchRequest = _fetchRequest;
    result._completionBlock = _completionBlock;
    result._estimatedResultCount = _estimatedResultCount;

    return result;
}

@end
