/*
 * CPExpressionDescription.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSExpressionDescription.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import "CPPropertyDescription.j"
@import "CPAttributeDescription.j"

/* Describes a computed column for a fetch request's propertiesToFetch:
   the row value for `name` is the expression evaluated against the
   fetched row - a key path, or an aggregate (count:/sum:/min:/max:/
   average:) over the rows of the group when propertiesToGroupBy is in
   effect (over all rows otherwise).  Used with CPDictionaryResultType. */
@implementation CPExpressionDescription : CPPropertyDescription
{
    CPExpression _expression;
    int          _expressionResultType;
}

- (CPExpression)expression
{
    return _expression;
}

- (void)setExpression:(CPExpression)value
{
    _expression = value;
}

- (int)expressionResultType
{
    return _expressionResultType;
}

- (void)setExpressionResultType:(int)value
{
    _expressionResultType = value;
}

@end
