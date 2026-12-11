/*
 * CDObjectConstants.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/CDObjectConstants.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 *
 * MIT licence: see LICENSE.
 */

@import <Foundation/Foundation.j>

@import "CPOrderedSet.j"

@class CPManagedObject
@class CPManagedObjectID

/* A predicate's constants that are managed objects or object IDs, each
   replaced by what replace(objectID, context) answers for its ID - or,
   when that is nil, by an object nothing equals: no row matches it, every
   row differs. */

function CDReplacedConstant(value, replace, context, changed)
{
    if ([value isKindOfClass:[CPManagedObject class]])
        value = [value objectID];

    if ([value isKindOfClass:[CPManagedObjectID class]])
    {
        var counterpart = replace(value, context);

        @deref(changed) = YES;

        return (counterpart != nil) ? counterpart : [[CPObject alloc] init];
    }

    if ([value isKindOfClass:[CPArray class]] || [value isKindOfClass:[CPSet class]] || [value isKindOfClass:[CPOrderedSet class]])
    {
        var members = [value isKindOfClass:[CPArray class]] ? value : [value allObjects],
            elements = [],
            any = NO;

        for (var index = 0; index < members.length; index++)
            elements.push(CDReplacedConstant(members[index], replace, context, @ref(any)));

        if (!any)
            return value;

        @deref(changed) = YES;

        if ([value isKindOfClass:[CPSet class]])
            return [CPSet setWithArray:elements];

        if ([value isKindOfClass:[CPOrderedSet class]])
            return [CPOrderedSet orderedSetWithArray:elements];

        return elements;
    }

    return value;
}

function CDReplacedExpressions(expressions, replace, context, changed)
{
    var replaced = [];

    for (var index = 0; index < expressions.length; index++)
    {
        var each = CDReplacedExpression(expressions[index], replace, context);

        if (each !== expressions[index])
            @deref(changed) = YES;

        replaced.push(each);
    }

    return replaced;
}

function CDReplacedExpression(expression, replace, context)
{
    var changed = NO;

    switch ([expression expressionType])
    {
        case CPConstantValueExpressionType:
            var value = CDReplacedConstant([expression constantValue], replace, context, @ref(changed));

            return changed ? [CPExpression expressionForConstantValue:value] : expression;

        case CPAggregateExpressionType:
            var elements = CDReplacedExpressions([expression collection], replace, context, @ref(changed));

            return changed ? [CPExpression expressionForAggregate:elements] : expression;

        case CPFunctionExpressionType:
            var args = CDReplacedExpressions([expression arguments], replace, context, @ref(changed));

            return changed ? [CPExpression expressionForFunction:[expression function] arguments:args] : expression;

        case CPSubqueryExpressionType:
            var collection = CDReplacedExpression([expression collection], replace, context),
                condition = CDReplacedPredicate([expression predicate], replace, context);

            if (collection === [expression collection] && condition === [expression predicate])
                return expression;

            return [CPExpression expressionForSubquery:collection usingIteratorVariable:[expression variable] predicate:condition];

        case CPUnionSetExpressionType:
        case CPIntersectSetExpressionType:
        case CPMinusSetExpressionType:
            var left = CDReplacedExpression([expression leftExpression], replace, context),
                right = CDReplacedExpression([expression rightExpression], replace, context);

            if (left === [expression leftExpression] && right === [expression rightExpression])
                return expression;

            if ([expression expressionType] === CPUnionSetExpressionType)
                return [CPExpression expressionForUnionSet:left with:right];

            if ([expression expressionType] === CPIntersectSetExpressionType)
                return [CPExpression expressionForIntersectSet:left with:right];

            return [CPExpression expressionForMinusSet:left with:right];

        default:
            return expression;
    }
}

function CDReplacedPredicate(predicate, replace, context)
{
    if ([predicate isKindOfClass:[CPCompoundPredicate class]])
    {
        var subpredicates = [predicate subpredicates],
            replaced = [],
            changed = NO;

        for (var index = 0; index < subpredicates.length; index++)
        {
            var each = CDReplacedPredicate(subpredicates[index], replace, context);

            changed = changed || (each !== subpredicates[index]);
            replaced.push(each);
        }

        if (!changed)
            return predicate;

        return [[CPCompoundPredicate alloc] initWithType:[predicate compoundPredicateType] subpredicates:replaced];
    }

    if ([predicate isKindOfClass:[CPComparisonPredicate class]])
    {
        var left = CDReplacedExpression([predicate leftExpression], replace, context),
            right = CDReplacedExpression([predicate rightExpression], replace, context);

        if (left === [predicate leftExpression] && right === [predicate rightExpression])
            return predicate;

        if ([predicate predicateOperatorType] === CPCustomSelectorPredicateOperatorType)
            return [CPComparisonPredicate predicateWithLeftExpression:left rightExpression:right customSelector:[predicate customSelector]];

        return [CPComparisonPredicate predicateWithLeftExpression:left
                                                  rightExpression:right
                                                         modifier:[predicate comparisonPredicateModifier]
                                                             type:[predicate predicateOperatorType]
                                                          options:[predicate options]];
    }

    return predicate;
}

function CDPredicateReplacingObjectIDs(predicate, replace, context)
{
    return (predicate != nil) ? CDReplacedPredicate(predicate, replace, context) : nil;
}
