/*
 * CPFetchRequestExpression.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSFetchRequestExpression.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

CPFetchRequestExpressionType = 50;

/* An expression that runs a fetch request against a managed object
   context: a mapping model's FETCH(request, context, countOnly), which
   says what an entity mapping migrates.  `fetch` must evaluate to a
   CPFetchRequest and `context` to a CPManagedObjectContext; countOnly asks
   for the number of rows rather than the rows.

   In FreeCoreData this is the name Core Data puts on an expression of
   Foundation's.  Cappuccino's Foundation has no such expression, so here
   it is the expression itself. */
// CAPPUCCINO: CPExpression has no fetch expression and its format reads no FETCH(...): one is made with +expressionForFetch:context:countOnly:.
@implementation CPFetchRequestExpression : CPExpression
{
    CPExpression _requestExpression;
    CPExpression _contextExpression;
    BOOL         _countOnlyRequest;
}

+ (CPExpression)expressionForFetch:(CPExpression)fetch context:(CPExpression)context countOnly:(BOOL)countFlag
{
    return [[self alloc] _initWithFetch:fetch context:context countOnly:countFlag];
}

- (id)_initWithFetch:(CPExpression)fetch context:(CPExpression)context countOnly:(BOOL)countFlag
{
    if (self = [super initWithExpressionType:CPFetchRequestExpressionType])
    {
        _requestExpression = fetch;
        _contextExpression = context;
        _countOnlyRequest = !!countFlag;
    }

    return self;
}

/* The keys Core Data archives one with. */
- (id)initWithCoder:(CPCoder)coder
{
    return [self _initWithFetch:[coder decodeObjectForKey:@"NSFRExpression"]
                        context:[coder decodeObjectForKey:@"NSMOCExpression"]
                      countOnly:[coder decodeBoolForKey:@"NSCountOnlyFlag"]];
}

- (void)encodeWithCoder:(CPCoder)coder
{
    [coder encodeObject:_requestExpression forKey:@"NSFRExpression"];
    [coder encodeObject:_contextExpression forKey:@"NSMOCExpression"];
    [coder encodeBool:_countOnlyRequest forKey:@"NSCountOnlyFlag"];
}

- (CPExpression)requestExpression
{
    return _requestExpression;
}

- (CPExpression)contextExpression
{
    return _contextExpression;
}

- (BOOL)isCountOnlyRequest
{
    return _countOnlyRequest;
}

- (BOOL)isEqual:(id)object
{
    if (self === object)
        return YES;

    return (object != nil && object.isa === self.isa && [[object requestExpression] isEqual:_requestExpression]
            && [[object contextExpression] isEqual:_contextExpression] && [object isCountOnlyRequest] === _countOnlyRequest);
}

- (id)expressionValueWithObject:(id)object context:(CPDictionary)context
{
    var request = [_requestExpression expressionValueWithObject:object context:context],
        managedObjectContext = [_contextExpression expressionValueWithObject:object context:context],
        error = nil,
        result = _countOnlyRequest ? [managedObjectContext countForFetchRequest:request error:@ref(error)]
                                   : [managedObjectContext executeFetchRequest:request error:@ref(error)];

    if (error != nil)
        [CPException raise:CPInvalidArgumentException format:@"The fetch of %@ failed: %@", [self description], [error localizedDescription]];

    return result;
}

- (CPString)description
{
    return [CPString stringWithFormat:@"FETCH(%@, %@, %@)", [_requestExpression description], [_contextExpression description], _countOnlyRequest ? @"YES" : @"NO"];
}

- (CPExpression)_expressionWithSubstitutionVariables:(CPDictionary)variables
{
    return [[self class] expressionForFetch:[_requestExpression _expressionWithSubstitutionVariables:variables]
                                    context:[_contextExpression _expressionWithSubstitutionVariables:variables]
                                  countOnly:_countOnlyRequest];
}

@end
