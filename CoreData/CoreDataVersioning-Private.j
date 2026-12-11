/*
 * CoreDataVersioning-Private.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/CoreDataVersioning-Private.h.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/CPArray.j>
@import <Foundation/CPData.j>
@import <Foundation/CPString.j>

/* The digest of a version hash's components: two lanes of 64-bit FNV-1a
   over the UTF-8 of the components joined by the unit separator, one
   forwards and one backwards, 16 bytes in all. The same bytes as
   FreeCoreData's, so a model has one hash on both. */
function _CPCoreDataDigestForComponents(/* CPArray */ components)
{
    /* The unit separator makes the canonical form unambiguous. */
    var canonical = components.join("\x1f"),
        bytes = _CPCoreDataUTF8Bytes(canonical),
        length = bytes.length,
        mask = BigInt("0xffffffffffffffff"),
        prime = BigInt("0x100000001b3"),
        lane0 = BigInt("0xcbf29ce484222325"), /* FNV-1a offset basis */
        lane1 = BigInt("0x84222325cbf29ce4"), /* rotated basis for the 2nd lane */
        index = 0;

    for (; index < length; index++)
    {
        lane0 = ((lane0 ^ BigInt(bytes[index])) * prime) & mask;
        lane1 = ((lane1 ^ BigInt(bytes[length - 1 - index])) * prime) & mask;
    }

    var digest = new Array(16),
        byteMask = BigInt(0xff);

    for (index = 0; index < 8; index++)
    {
        digest[index] = Number((lane0 >> BigInt(index * 8)) & byteMask);
        digest[8 + index] = Number((lane1 >> BigInt(index * 8)) & byteMask);
    }

    return [CPData dataWithBytes:digest];
}

function _CPCoreDataUTF8Bytes(/* CPString */ aString)
{
    var escaped = unescape(encodeURIComponent(aString)),
        bytes = new Array(escaped.length),
        index = 0;

    for (; index < escaped.length; index++)
        bytes[index] = escaped.charCodeAt(index);

    return bytes;
}

/* A class's name as a version hash has it: FreeCoreData's, NS for CP. */
function _CPCoreDataVersionHashClassName(/* Class */ aClass)
{
    var name = CPStringFromClass(aClass);

    return name.indexOf("CP") === 0 ? "NS" + name.substring(2) : name;
}
