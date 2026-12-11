/*
 * CPUUID.j
 * FreeCoreData for Cappuccino
 *
 * Foundation's NSUUID, which Cappuccino's Foundation lacks. It is kept
 * here until it is in Cappuccino itself.
 */

@import <Foundation/CPObject.j>
@import <Foundation/CPString.j>
@import <Foundation/CPCoder.j>

var CPUUIDPattern = /^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}$/,
    CPUUIDStringKey = @"CPUUIDString";

/*!
    A universally unique identifier: 16 bytes, known by their canonical
    string (upper case, 8-4-4-4-12), as -[NSUUID UUIDString] gives it.
*/
@implementation CPUUID : CPObject
{
    CPString _UUIDString;
}

+ (id)UUID
{
    return [[self alloc] init];
}

/*! A new random (version 4) identifier. */
- (id)init
{
    if (self = [super init])
        _UUIDString = CPUUIDRandomString();

    return self;
}

/*! nil unless the string is a UUID in the canonical form; either case is read. */
- (id)initWithUUIDString:(CPString)aString
{
    var canonical = aString && typeof aString === "string" ? aString.toUpperCase() : nil;

    if (!canonical || !CPUUIDPattern.test(canonical))
        return nil;

    if (self = [super init])
        _UUIDString = canonical;

    return self;
}

- (CPString)UUIDString
{
    return _UUIDString;
}

- (CPString)description
{
    return _UUIDString;
}

- (BOOL)isEqual:(id)anObject
{
    if (anObject === self)
        return YES;

    return [anObject isKindOfClass:[CPUUID class]] && [anObject UUIDString] === _UUIDString;
}

/*! Equal identifiers have one UID, so that sets and dictionaries find them. */
- (CPString)UID
{
    return _UUIDString;
}

/*!
    Orders by the bytes, first to last, as -[NSUUID compare:] does. The
    canonical string is the bytes' hex in order, so it orders the same.
*/
- (CPComparisonResult)compare:(CPUUID)other
{
    var theirs = [other UUIDString];

    if (_UUIDString < theirs)
        return CPOrderedAscending;

    if (_UUIDString > theirs)
        return CPOrderedDescending;

    return CPOrderedSame;
}

- (id)copy
{
    return self;
}

@end

@implementation CPUUID (CPCoding)

- (id)initWithCoder:(CPCoder)aCoder
{
    return [self initWithUUIDString:[aCoder decodeObjectForKey:CPUUIDStringKey]];
}

- (void)encodeWithCoder:(CPCoder)aCoder
{
    [aCoder encodeObject:_UUIDString forKey:CPUUIDStringKey];
}

@end

/* Value arithmetic that belongs to no object: 16 random bytes, as a version 4 UUID's string. */
function CPUUIDRandomString()
{
    var crypto = typeof globalThis !== "undefined" ? globalThis.crypto : undefined;

    if (crypto && typeof crypto.randomUUID === "function")
        return crypto.randomUUID().toUpperCase();

    var bytes = new Array(16),
        index = 0;

    if (crypto && typeof crypto.getRandomValues === "function")
    {
        var buffer = new Uint8Array(16);

        crypto.getRandomValues(buffer);

        for (; index < 16; index++)
            bytes[index] = buffer[index];
    }
    else
    {
        for (; index < 16; index++)
            bytes[index] = Math.floor(Math.random() * 256);
    }

    bytes[6] = (bytes[6] & 0x0F) | 0x40;
    bytes[8] = (bytes[8] & 0x3F) | 0x80;

    var result = "";

    for (index = 0; index < 16; index++)
    {
        if (index === 4 || index === 6 || index === 8 || index === 10)
            result += "-";

        result += (bytes[index] < 16 ? "0" : "") + bytes[index].toString(16);
    }

    return result.toUpperCase();
}
