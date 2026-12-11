/*
 * CPPersistentStoreDescription.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSPersistentStoreDescription.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CPPersistentStoreCoordinator.j"

/* The type of a store nobody named a type for: FreeCoreData's and
   Apple's is SQLite; here it is the store a browser keeps, IndexedDB's,
   or where there is none (under Node) the JSON one. */
CDDefaultStoreType = function()
{
    return (typeof indexedDB !== "undefined") ? CDIndexedDBStoreType : CDJSONStoreType;
};

@implementation CPPersistentStoreDescription : CPObject
{
    CPString            _type;
    CPString            _configuration;
    CPURL               _URL;
    CPMutableDictionary _options;
    BOOL                _shouldAddStoreAsynchronously;
    BOOL                _shouldMigrateStoreAutomatically;
    BOOL                _shouldInferMappingModelAutomatically;
}

+ (id)persistentStoreDescriptionWithURL:(CPURL)URL
{
    return [[self alloc] initWithURL:URL];
}

- (id)init
{
    return [self initWithURL:nil];
}

- (id)initWithURL:(CPURL)URL
{
    if (self = [super init])
    {
        _type = CDDefaultStoreType();
        _configuration = nil;
        _URL = URL;
        _options = [[CPMutableDictionary alloc] init];
        _shouldAddStoreAsynchronously = NO;
        _shouldMigrateStoreAutomatically = YES;
        _shouldInferMappingModelAutomatically = YES;
    }

    return self;
}

- (id)copy
{
    var copy = [[CPPersistentStoreDescription alloc] initWithURL:_URL];

    [copy setType:_type];
    [copy setConfiguration:_configuration];
    [copy._options addEntriesFromDictionary:_options];
    copy._shouldAddStoreAsynchronously = _shouldAddStoreAsynchronously;
    copy._shouldMigrateStoreAutomatically = _shouldMigrateStoreAutomatically;
    copy._shouldInferMappingModelAutomatically = _shouldInferMappingModelAutomatically;

    return copy;
}

- (CPString)description
{
    return [CPString stringWithFormat:@"<%@: type: %@, url: %@>", [self className], _type, _URL];
}

- (CPString)type
{
    return _type;
}

- (void)setType:(CPString)type
{
    _type = type;
}

- (CPString)configuration
{
    return _configuration;
}

- (void)setConfiguration:(CPString)configuration
{
    _configuration = configuration;
}

- (CPURL)URL
{
    return _URL;
}

- (void)setURL:(CPURL)URL
{
    _URL = URL;
}

- (CPDictionary)options
{
    return [_options copy];
}

- (void)setOption:(id)option forKey:(CPString)key
{
    if (option == nil)
        [_options removeObjectForKey:key];
    else
        [_options setObject:option forKey:key];
}

- (BOOL)isReadOnly
{
    return !![[_options objectForKey:CPReadOnlyPersistentStoreOption] boolValue];
}

- (void)setReadOnly:(BOOL)flag
{
    [self setOption:(flag ? YES : nil) forKey:CPReadOnlyPersistentStoreOption];
}

- (BOOL)shouldAddStoreAsynchronously
{
    return _shouldAddStoreAsynchronously;
}

- (void)setShouldAddStoreAsynchronously:(BOOL)flag
{
    _shouldAddStoreAsynchronously = flag;
}

- (BOOL)shouldMigrateStoreAutomatically
{
    return _shouldMigrateStoreAutomatically;
}

- (void)setShouldMigrateStoreAutomatically:(BOOL)flag
{
    _shouldMigrateStoreAutomatically = flag;
}

- (BOOL)shouldInferMappingModelAutomatically
{
    return _shouldInferMappingModelAutomatically;
}

- (void)setShouldInferMappingModelAutomatically:(BOOL)flag
{
    _shouldInferMappingModelAutomatically = flag;
}

@end
