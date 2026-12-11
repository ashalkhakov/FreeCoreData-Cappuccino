/*
 * CoreDataUtilities.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/CoreDataUtilities.h.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/CPException.j>
@import <Foundation/CPString.j>

/* Raises CPInvalidArgumentException noting the unimplemented method and
   the receiver class. Called as CPUnimplementedMethod(self, _cmd). */
function CPUnimplementedMethod(anObject, aSelector)
{
    [CPException raise:CPInvalidArgumentException
                format:@"%@[%@ %@] not implemented",
                       [anObject isKindOfClass:[anObject class]] ? @"-" : @"+",
                       CPStringFromClass([anObject class]),
                       CPStringFromSelector(aSelector)];
}

/* Raises CPInvalidArgumentException noting that an abstract method was
   directly called. Called as CPInvalidAbstractInvocation(self, _cmd). */
function CPInvalidAbstractInvocation(anObject, aSelector)
{
    [CPException raise:CPInvalidArgumentException
                format:@"%@[%@ %@] is an abstract method",
                       [anObject isKindOfClass:[anObject class]] ? @"-" : @"+",
                       CPStringFromClass([anObject class]),
                       CPStringFromSelector(aSelector)];
}

/* Foundation's NSObjectInaccessibleException, which Cappuccino's lacks. */
if (typeof CPObjectInaccessibleException === "undefined")
    CPObjectInaccessibleException = @"CPObjectInaccessibleException";
