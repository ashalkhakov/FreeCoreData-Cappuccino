/*
 * CPPersistentHistoryToken.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSPersistentHistoryToken.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

/* An opaque bookmark into a store's persistent history: archive it
   (CPCoding) to remember how far history has been processed, and hand it
   back to CPPersistentHistoryChangeRequest to fetch what came after or
   purge what came before.  Internally one transaction number per store
   identifier. */
@implementation CPPersistentHistoryToken : CPObject
{
    CPDictionary _positions;   /* store identifier -> transaction number */
}

- (CPString)description
{
    return [CPString stringWithFormat:@"<%@: %@>", CPStringFromClass([self class]), _positions];
}

- (BOOL)isEqual:(id)other
{
    if (![other isKindOfClass:[CPPersistentHistoryToken class]])
        return NO;

    return [_positions isEqual:other._positions];
}

- (id)copy
{
    return self;   /* immutable */
}

- (id)initWithCoder:(CPCoder)coder
{
    if (self = [super init])
        _positions = [[coder decodeObjectForKey:@"positions"] copy];

    return self;
}

- (void)encodeWithCoder:(CPCoder)coder
{
    [coder encodeObject:_positions forKey:@"positions"];
}

@end

@implementation CPPersistentHistoryToken (CDPrivate)

/* --- Building and reading a token (a FreeCoreData addition) ---------

   Apple publishes nothing on this class at all, which leaves a persistent
   store outside the framework unable to answer a history request: it can
   neither say where its history has reached nor read the anchor it was
   given.  These two do that, and nothing else. */

/* A token recording how far each store has got, keyed by store identifier
   with transaction numbers. */
+ (id)tokenWithTransactionNumbersByStoreIdentifier:(CPDictionary)numbers
{
    return [[self alloc] _initWithPositions:numbers];
}

/* The transaction number this token records for one store, or 0 when it
   records nothing for it. */
- (int)transactionNumberForStoreIdentifier:(CPString)identifier
{
    return [self _transactionNumberForStoreIdentifier:identifier];
}

- (id)_initWithPositions:(CPDictionary)positions
{
    if (self = [super init])
        _positions = [positions copy];

    return self;
}

- (CPDictionary)_positions
{
    return _positions;
}

/* The transaction number this token stands at for the given store; 0
   (everything is "after") when the token has never seen the store. */
- (int)_transactionNumberForStoreIdentifier:(CPString)identifier
{
    return [_positions objectForKey:identifier] || 0;
}

@end
