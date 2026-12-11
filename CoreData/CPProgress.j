/*
 * CPProgress.j
 * FreeCoreData for Cappuccino
 *
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/CPObject.j>

/* As much of Foundation's NSProgress as an asynchronous fetch's result
   has: how much there is to do and how much is done, and whether it was
   cancelled.  Cappuccino has none; this one goes when it does. */
@implementation CPProgress : CPObject
{
    int  _totalUnitCount;
    int  _completedUnitCount;
    BOOL _cancelled;
}

+ (CPProgress)progressWithTotalUnitCount:(int)count
{
    var progress = [[self alloc] init];

    [progress setTotalUnitCount:count];

    return progress;
}

- (id)init
{
    if (self = [super init])
    {
        _totalUnitCount = 0;
        _completedUnitCount = 0;
        _cancelled = NO;
    }

    return self;
}

- (int)totalUnitCount
{
    return _totalUnitCount;
}

- (void)setTotalUnitCount:(int)count
{
    _totalUnitCount = count;
}

- (int)completedUnitCount
{
    return _completedUnitCount;
}

- (void)setCompletedUnitCount:(int)count
{
    _completedUnitCount = count;
}

- (double)fractionCompleted
{
    return _totalUnitCount > 0 ? _completedUnitCount / _totalUnitCount : 0;
}

- (BOOL)isFinished
{
    return _totalUnitCount > 0 && _completedUnitCount >= _totalUnitCount;
}

- (BOOL)isCancelled
{
    return _cancelled;
}

- (void)cancel
{
    _cancelled = YES;
}

@end
