/*
 * CPFetchRequestExpression.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSFetchRequestExpression.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 *
 * MIT licence: see LICENSE.
 */

@import <Foundation/CPObject.j>
@import <Foundation/CPString.j>
@import <Foundation/CPDictionary.j>
@import <Foundation/CPPredicate.j>

@import "CPFetchRequest.j"
@import "CPManagedObjectContext.j"

CPFetchRequestExpressionType = 50;

/* An expression that runs a fetch request against a managed object
   context.  In FreeCoreData the expression itself is Foundation's, and
   this class is the name, the type and the one call that makes one;
   Cappuccino's Foundation has no such expression, so here the class is
   the expression: what it holds, how it is evaluated, written and
   archived. */
// CAPPUCCINO: CPExpression has no fetch expression and its format reads no FETCH(...): one is made with +expressionForFetch:context:countOnly:.
// It is archived with Core Data's keys, so a compiled mapping model's is read (CDModelUnarchiver).
@implementation CPFetchRequestExpression : CPExpression
{
    CPExpression _requestExpression;
    CPExpression _contextExpression;
    BOOL         _countOnly;
}

/* `fetch` must evaluate to a CPFetchRequest and `context` to a
   CPManagedObjectContext; countOnly asks for the number of rows rather
   than the rows. */
+ (CPExpression)expressionForFetch:(CPExpression)fetch context:(CPExpression)context countOnly:(BOOL)countFlag
{
    return [[self alloc] initForFetch:fetch context:context countOnly:countFlag];
}

- (id)initForFetch:(CPExpression)fetch context:(CPExpression)context countOnly:(BOOL)countFlag
{
    if (self = [super initWithExpressionType:CPFetchRequestExpressionType])
    {
        _requestExpression = fetch;
        _contextExpression = context;
        _countOnly = !!countFlag;
    }

    return self;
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
    return _countOnly;
}

- (BOOL)isEqual:(id)object
{
    if (self === object)
        return YES;

    if (object == nil || object.isa !== self.isa)
        return NO;

    return [[object requestExpression] isEqual:_requestExpression] &&
           [[object contextExpression] isEqual:_contextExpression] &&
           [object isCountOnlyRequest] === _countOnly;
}

/* The fetch's answer: the number of rows when only they are asked for,
   the rows otherwise; nil when the fetch failed. */
- (id)expressionValueWithObject:(id)object context:(CPDictionary)context
{
    var request = [_requestExpression expressionValueWithObject:object context:context],
        managedObjectContext = [_contextExpression expressionValueWithObject:object context:context];

    if (![request isKindOfClass:[CPFetchRequest class]])
        [CPException raise:CPInvalidArgumentException format:@"%@ does not evaluate to a fetch request", _requestExpression];

    if (![managedObjectContext isKindOfClass:[CPManagedObjectContext class]])
        [CPException raise:CPInvalidArgumentException format:@"%@ does not evaluate to a managed object context", _contextExpression];

    if (_countOnly)
    {
        var count = [managedObjectContext countForFetchRequest:request error:nil];

        return (count === CPNotFound) ? nil : count;
    }

    return [managedObjectContext executeFetchRequest:request error:nil];
}

- (CPExpression)_expressionWithSubstitutionVariables:(CPDictionary)bindings
{
    return [[CPFetchRequestExpression alloc] initForFetch:[_requestExpression _expressionWithSubstitutionVariables:bindings]
                                                  context:[_contextExpression _expressionWithSubstitutionVariables:bindings]
                                                countOnly:_countOnly];
}

- (CPString)description
{
    return [CPString stringWithFormat:@"FETCH(%@, %@, %@)", [_requestExpression description], [_contextExpression description], _countOnly ? @"YES" : @"NO"];
}

@end

var CPFetchRequestExpressionRequestKey = @"NSFRExpression",
    CPFetchRequestExpressionContextKey = @"NSMOCExpression",
    CPFetchRequestExpressionCountOnlyKey = @"NSCountOnlyFlag";

@implementation CPFetchRequestExpression (CPCoding)

- (id)initWithCoder:(CPCoder)coder
{
    return [self initForFetch:[coder decodeObjectForKey:CPFetchRequestExpressionRequestKey]
                      context:[coder decodeObjectForKey:CPFetchRequestExpressionContextKey]
                    countOnly:[coder decodeBoolForKey:CPFetchRequestExpressionCountOnlyKey]];
}

- (void)encodeWithCoder:(CPCoder)coder
{
    [coder encodeObject:_requestExpression forKey:CPFetchRequestExpressionRequestKey];
    [coder encodeObject:_contextExpression forKey:CPFetchRequestExpressionContextKey];
    [coder encodeBool:_countOnly forKey:CPFetchRequestExpressionCountOnlyKey];
}

@end
