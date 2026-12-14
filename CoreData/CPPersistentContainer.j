/*
 * CPPersistentContainer.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSPersistentContainer.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CPManagedObjectModel.j"
@import "CPPersistentStoreCoordinator.j"
@import "CPPersistentStoreDescription.j"
@import "CPManagedObjectContext.j"

@implementation CPPersistentContainer : CPObject
{
    CPString                     _name;
    CPManagedObjectModel         _managedObjectModel;
    CPPersistentStoreCoordinator _persistentStoreCoordinator;
    CPManagedObjectContext       _viewContext;
    CPArray                      _persistentStoreDescriptions;
}

+ (id)persistentContainerWithName:(CPString)name
{
    return [[self alloc] initWithName:name];
}

+ (id)persistentContainerWithName:(CPString)name managedObjectModel:(CPManagedObjectModel)model
{
    return [[self alloc] initWithName:name managedObjectModel:model];
}

/* Where a container's store is unless it is told: there are no
   directories here, and a store's URL is the name it is kept under (a
   database's in IndexedDB, a key's in localStorage). */
+ (CPURL)defaultDirectoryURL
{
    return [CPURL URLWithString:@"coredata://stores/"];
}

/* <name>.momd / <name>.mom in the main bundle, else the bundle's
   merged model (mirrors Apple's name-only initializer).  A bundle cannot
   be asked what it holds: one whose Info.plist names its models
   (CPManagedObjectModels) is believed, and one that names none is asked
   for both. */
+ (CPManagedObjectModel)_modelNamed:(CPString)name
{
    var bundle = [CPBundle mainBundle],
        listed = [CPManagedObjectModel _modelNamesInBundle:bundle],
        candidates = [name + @".momd", name + @".mom"];

    for (var index = 0; index < candidates.length; index++)
    {
        if (listed.length > 0 && ![listed containsObject:candidates[index]])
            continue;

        var model = [[CPManagedObjectModel alloc] initWithContentsOfURL:[CPManagedObjectModel _URLForModelNamed:candidates[index] inBundle:bundle]];

        if (model != nil)
            return model;
    }

    if (!listed.length)
        return nil;

    return [CPManagedObjectModel mergedModelFromBundles:[bundle]];
}

- (id)initWithName:(CPString)name
{
    return [self initWithName:name managedObjectModel:[[self class] _modelNamed:name]];
}

- (id)initWithName:(CPString)name managedObjectModel:(CPManagedObjectModel)model
{
    if (model == nil)
    {
        [CPException raise:CPInvalidArgumentException
                    format:@"CPPersistentContainer: no managed object model named '%@' could be found.", name];

        return nil;
    }

    if (self = [super init])
    {
        _name = name;
        _managedObjectModel = model;
        _persistentStoreCoordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];

        _viewContext = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
        [_viewContext setPersistentStoreCoordinator:_persistentStoreCoordinator];

        var storeURL = [CPURL URLWithString:[[[self class] defaultDirectoryURL] absoluteString] + encodeURIComponent(name)];

        _persistentStoreDescriptions = [[CPPersistentStoreDescription persistentStoreDescriptionWithURL:storeURL]];
    }

    return self;
}

- (CPString)name
{
    return _name;
}

- (CPManagedObjectModel)managedObjectModel
{
    return _managedObjectModel;
}

- (CPPersistentStoreCoordinator)persistentStoreCoordinator
{
    return _persistentStoreCoordinator;
}

- (CPManagedObjectContext)viewContext
{
    return _viewContext;
}

- (CPArray)persistentStoreDescriptions
{
    return _persistentStoreDescriptions;
}

- (void)setPersistentStoreDescriptions:(CPArray)descriptions
{
    _persistentStoreDescriptions = [descriptions copy];
}

/* Each description's store is the coordinator's to add, at once or
   later as the description and the store's class have it
   (-addPersistentStoreWithDescription:completionHandler:). */
- (void)loadPersistentStoresWithCompletionHandler:(Function)handler
{
    for (var index = 0; index < [_persistentStoreDescriptions count]; index++)
        [_persistentStoreCoordinator addPersistentStoreWithDescription:_persistentStoreDescriptions[index] completionHandler:handler];
}

- (CPManagedObjectContext)newBackgroundContext
{
    var context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPPrivateQueueConcurrencyType];

    [context setPersistentStoreCoordinator:_persistentStoreCoordinator];

    return context;
}

- (void)performBackgroundTask:(Function)block
{
    var context = [self newBackgroundContext];

    [context performBlock:function()
    {
        block(context);
    }];
}

@end
