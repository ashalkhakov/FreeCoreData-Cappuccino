/*
 * CPPersistentStore.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSPersistentStore.m.
 * Copyright (c) 2008 Dan Knapp
 * Portions Copyright (c) Christopher J. W. Lloyd / Cocotron Project (https://github.com/cjwl/cocotron)
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CoreDataUtilities.j"
@import "CPUUID.j"

@class CPPersistentStoreCoordinator
@global CPStoreUUIDKey
@global CPStoreTypeKey
@global CPReadOnlyPersistentStoreOption

@implementation CPPersistentStore : CPObject
{
    CPPersistentStoreCoordinator _coordinator;
    CPString                     _configurationName;
    CPURL                        _url;
    CPDictionary                 _options;
    BOOL                         _isReadOnly;
    CPString                     _identifier;
}

+ (CPDictionary)metadataForPersistentStoreWithURL:(CPURL)url error:(@ref)error
{
    CPInvalidAbstractInvocation(self, _cmd);
    return nil;
}

+ (BOOL)setMetadata:(CPDictionary)metadata forPersistentStoreWithURL:(CPURL)url error:(@ref)error
{
    CPInvalidAbstractInvocation(self, _cmd);
    return NO;
}

/* The same, given the options the store would be opened with.  For most
   stores the URL is the whole address and the options change nothing, so
   the default implementations drop them and call the two above; a store
   whose options say where its data lives overrides these instead.
   (Apple has the coordinator's half of this but no way to pass options
   on to a store class, so these two are FreeCoreData's.) */
+ (CPDictionary)metadataForPersistentStoreWithURL:(CPURL)url options:(CPDictionary)options error:(@ref)error
{
    return [self metadataForPersistentStoreWithURL:url error:error];
}

+ (BOOL)setMetadata:(CPDictionary)metadata forPersistentStoreWithURL:(CPURL)url options:(CPDictionary)options error:(@ref)error
{
    return [self setMetadata:metadata forPersistentStoreWithURL:url error:error];
}

+ (Class)migrationManagerClass
{
    return CPClassFromString(@"CPMigrationManager");
}

- (id)initWithPersistentStoreCoordinator:(CPPersistentStoreCoordinator)root configurationName:(CPString)name URL:(CPURL)url options:(CPDictionary)options
{
    if (self = [super init])
    {
        _coordinator = root;
        _configurationName = [name copy];
        _url = [url copy];
        _options = [options copy];
        /* As on Apple: a store added with CPReadOnlyPersistentStoreOption is
           read-only. */
        _isReadOnly = !![[options objectForKey:CPReadOnlyPersistentStoreOption] boolValue];
        _identifier = [[CPUUID UUID] UUIDString];
    }

    return self;
}

- (CPString)type
{
    CPInvalidAbstractInvocation(self, _cmd);
    return nil;
}

- (CPPersistentStoreCoordinator)persistentStoreCoordinator
{
    return _coordinator;
}

- (CPString)configurationName
{
    return _configurationName;
}

- (CPURL)URL
{
    return _url;
}

- (CPDictionary)options
{
    return _options;
}

- (BOOL)isReadOnly
{
    return _isReadOnly;
}

- (CPString)identifier
{
    return _identifier;
}

- (CPDictionary)metadata
{
    var metadata = [CPMutableDictionary dictionary];

    [metadata setObject:[self identifier] forKey:CPStoreUUIDKey];
    [metadata setObject:[self type] forKey:CPStoreTypeKey];

    return metadata;
}

- (void)setURL:(CPURL)value
{
    _url = [value copy];
}

- (void)setReadOnly:(BOOL)value
{
    _isReadOnly = !!value;
}

- (void)setIdentifier:(CPString)value
{
    _identifier = [value copy];
}

- (void)setMetadata:(CPDictionary)value
{
    CPUnimplementedMethod(self, _cmd);
}

- (BOOL)loadMetadata:(@ref)error
{
    CPUnimplementedMethod(self, _cmd);
    return NO;
}

- (void)willRemoveFromPersistentStoreCoordinator:(CPPersistentStoreCoordinator)coordinator
{
}

- (void)didAddToPersistentStoreCoordinator:(CPPersistentStoreCoordinator)coordinator
{
}

- (CPString)description
{
    return [CPString stringWithFormat:@"<%@ %@ URL=%@>", CPStringFromClass([self class]), [self UID], [self URL]];
}

@end
