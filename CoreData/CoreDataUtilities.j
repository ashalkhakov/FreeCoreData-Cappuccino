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

// CAPPUCCINO: CPData cannot be archived (it has no -encodeWithCoder:), so
// neither can what holds one: a mapping model's version hashes, a binary
// attribute's default value.  It is archived by its bytes, in base64.
@implementation CPData (CDCoding)

- (id)initWithCoder:(CPCoder)coder
{
    return [CPData dataWithBase64:[coder decodeObjectForKey:@"CP.base64"] || @""];
}

- (void)encodeWithCoder:(CPCoder)coder
{
    [coder encodeObject:[self base64] forKey:@"CP.base64"];
}

@end
