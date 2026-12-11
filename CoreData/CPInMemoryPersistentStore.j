/*
 * CPInMemoryPersistentStore.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSInMemoryPersistentStore.m.
 * Copyright (c) 2008 Dan Knapp
 * Portions Copyright (c) Christopher J. W. Lloyd / Cocotron Project (https://github.com/cjwl/cocotron)
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import "CPAtomicStore.j"

@global CPInMemoryStoreType

@implementation CPInMemoryPersistentStore : CPAtomicStore
{
    int _lastReference;
}

+ (CPDictionary)metadataForPersistentStoreWithURL:(CPURL)url error:(@ref)error
{
    return nil;
}

- (CPString)type
{
    return CPInMemoryStoreType;
}

- (BOOL)load:(@ref)error
{
    return YES;
}

- (id)newReferenceObjectForManagedObject:(CPManagedObject)managedObject
{
    _lastReference = (_lastReference || 0) + 1;

    return _lastReference;
}

- (BOOL)save:(@ref)error
{
    return YES;
}

@end
