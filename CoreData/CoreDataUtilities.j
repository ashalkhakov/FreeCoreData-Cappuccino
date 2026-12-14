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

/* Data is archived by Foundation, by its raw string. An archive written
   before Foundation archived data (a model kept in a JSON or an IndexedDB
   store, with its version hashes) has the bytes in base64, under a key of
   this framework's: it is still read. */
var CDDataInitWithCoder = method_getImplementation(class_getInstanceMethod([CPData class], @selector(initWithCoder:)));

class_addMethod([CPData class], @selector(initWithCoder:), function(self, _cmd, coder)
{
    if ([coder containsValueForKey:@"CP.base64"])
        return [CPData dataWithBase64:[coder decodeObjectForKey:@"CP.base64"] || @""];

    return CDDataInitWithCoder(self, _cmd, coder);
}, "");
