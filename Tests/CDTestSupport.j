/*
 * CDTestSupport.j
 * FreeCoreData for Cappuccino
 *
 * What the tests translated from FreeCoreData's lean on that Objective-J
 * does not have.
 */

@import <Foundation/Foundation.j>

@import "../CoreData/CPUUID.j"

/* What Objective-C's fast enumeration goes over, as an array: a
   dictionary's keys, a set's or an enumerator's objects, an array's own. */
function CDEach(aCollection)
{
    if (aCollection == nil)
        return [];

    if ([aCollection isKindOfClass:[CPDictionary class]])
        return [aCollection allKeys];

    if ([aCollection isKindOfClass:[CPArray class]])
        return [aCollection copy];

    if ([aCollection respondsToSelector:@selector(nextObject)])
    {
        var objects = [],
            object;

        while ((object = [aCollection nextObject]) != nil)
            objects.push(object);

        return objects;
    }

    return [aCollection allObjects];
}

/* A temporary path and a unique name, for the tests that give a store a
   URL: nothing here is kept in a file, so nothing is ever at the path. */
function CPTemporaryDirectory()
{
    return @"/tmp";
}

var CDTestProcessInfo = nil,
    CDTestFileManager = nil,
    CDTestUniqueCount = 0;

@implementation CPProcessInfo : CPObject

+ (CPProcessInfo)processInfo
{
    if (CDTestProcessInfo == nil)
        CDTestProcessInfo = [[CPProcessInfo alloc] init];

    return CDTestProcessInfo;
}

- (CPString)globallyUniqueString
{
    return @"CDTest-" + (++CDTestUniqueCount) + @"-" + [[CPUUID UUID] UUIDString];
}

@end

@implementation CPFileManager : CPObject

+ (CPFileManager)defaultManager
{
    if (CDTestFileManager == nil)
        CDTestFileManager = [[CPFileManager alloc] init];

    return CDTestFileManager;
}

- (Object)_files
{
    return process.mainModule.require("fs");
}

- (BOOL)removeItemAtPath:(CPString)path error:(@ref)error
{
    try
    {
        [self _files].rmSync(path, { recursive: true, force: true });
    }
    catch (exception)
    {
        return NO;
    }

    return YES;
}

- (BOOL)removeItemAtURL:(CPURL)url error:(@ref)error
{
    return [self removeItemAtPath:decodeURIComponent([url path]) error:error];
}

- (BOOL)fileExistsAtPath:(CPString)path
{
    return [self _files].existsSync(path);
}

- (CPArray)contentsOfDirectoryAtPath:(CPString)path error:(@ref)error
{
    try
    {
        return [self _files].readdirSync(path);
    }
    catch (exception)
    {
        return nil;
    }
}

- (BOOL)_writeString:(CPString)string toFile:(CPString)path
{
    try
    {
        [self _files].writeFileSync(path, string, "utf8");
    }
    catch (exception)
    {
        return NO;
    }

    return YES;
}

- (BOOL)createDirectoryAtPath:(CPString)path withIntermediateDirectories:(BOOL)createIntermediates attributes:(CPDictionary)attributes error:(@ref)error
{
    try
    {
        [self _files].mkdirSync(path, { recursive: !!createIntermediates });
    }
    catch (exception)
    {
        return NO;
    }

    return YES;
}

@end

/* A string written to a file, as the tests make a file that is no store. */
CPUTF8StringEncoding = 4;

@implementation CPString (CDTestFiles)

- (BOOL)writeToFile:(CPString)path atomically:(BOOL)atomically encoding:(unsigned)encoding error:(@ref)error
{
    return [[CPFileManager defaultManager] _writeString:self toFile:path];
}

@end

@implementation CPURL (CDTestFileURLs)

+ (CPURL)fileURLWithPath:(CPString)path
{
    return [CPURL URLWithString:@"file://" + encodeURI(path)];
}

@end

/* What NSNumber answers that a JavaScript number is not asked in Cappuccino. */
@implementation CPNumber (CDTestNumberValues)

- (unsigned)unsignedIntegerValue
{
    return self;
}

+ (CPNumber)numberWithUnsignedInteger:(unsigned)aNumber
{
    return aNumber;
}

+ (CPNumber)numberWithInteger:(int)aNumber
{
    return aNumber;
}

@end

@implementation CPData (CDTestBytes)

+ (CPData)dataWithBytes:(CPArray)bytes length:(unsigned)length
{
    return [self dataWithBytes:bytes.slice(0, length)];
}

@end

/* Archiving as Foundation has it since secure coding: Cappuccino's
   archivers have the older messages. */
@implementation CPKeyedArchiver (CDTestSecureCoding)

+ (CPData)archivedDataWithRootObject:(id)object requiringSecureCoding:(BOOL)secure error:(@ref)error
{
    return [self archivedDataWithRootObject:object];
}

@end

@implementation CPKeyedUnarchiver (CDTestSecureCoding)

+ (id)unarchivedObjectOfClass:(Class)aClass fromData:(CPData)data error:(@ref)error
{
    var object = [self unarchiveObjectWithData:data];

    return [object isKindOfClass:aClass] ? object : nil;
}

@end

/* A test waits by turning the run loop: one turn does what is waiting on it. */
@implementation CPRunLoop (CDTestTurns)

- (BOOL)runMode:(CPString)aMode beforeDate:(CPDate)aDate
{
    [self limitDateForMode:aMode];
    return YES;
}

- (void)runUntilDate:(CPDate)aDate
{
    [self limitDateForMode:CPDefaultRunLoopMode];
}

@end

/* There is one thread, and it sleeps by waiting. */
@implementation CPThread : CPObject

+ (BOOL)isMainThread
{
    return YES;
}

+ (void)sleepForTimeInterval:(CPTimeInterval)seconds
{
    var end = Date.now() + seconds * 1000;

    while (Date.now() < end)
        ;
}

@end
