/*
 * CPFetchedResultsController.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSFetchedResultsController.m.
 * The change tracking approach follows MRTFetchedResultsController by
 * Matteo Rattotti
 * (https://github.com/matteorattotti/MRTFetchedResultsController, MIT
 * license), extended with the sectioning and index path based API of
 * Apple's NSFetchedResultsController.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 *
 * MIT licence: see LICENSE.
 */

@import <Foundation/CPObject.j>
@import <Foundation/CPArray.j>
@import <Foundation/CPSet.j>
@import <Foundation/CPIndexPath.j>
@import <Foundation/CPNotificationCenter.j>
@import <Foundation/CPPredicate.j>
@import <Foundation/CPSortDescriptor.j>
@import <Foundation/CPString.j>
@import <Foundation/CPException.j>

@import "CDValueMap.j"
@import "CPFetchRequest.j"
@import "CPEntityDescription.j"
@import "CPManagedObject.j"
@import "CPManagedObjectContext.j"

/* Index paths vended by CPFetchedResultsController have two indexes: the
   section index at position 0 and the index of the object inside the
   section at position 1. */

/* What a section answers (FreeCoreData's NSFetchedResultsSectionInfo):
   -name, -indexTitle, -numberOfObjects, -objects. */
@protocol CPFetchedResultsSectionInfo <CPObject>

- (CPString)name;
- (CPString)indexTitle;
- (int)numberOfObjects;
- (CPArray)objects;

@end

CPFetchedResultsChangeInsert = 1;
CPFetchedResultsChangeDelete = 2;
CPFetchedResultsChangeMove = 3;
CPFetchedResultsChangeUpdate = 4;

/* Every method is optional: the controller asks its delegate which it
   has. */
@protocol CPFetchedResultsControllerDelegate <CPObject>

@optional
- (void)controllerWillChangeContent:(CPFetchedResultsController)controller;
- (void)controllerDidChangeContent:(CPFetchedResultsController)controller;
- (void)controller:(CPFetchedResultsController)controller didChangeObject:(id)anObject atIndexPath:(CPIndexPath)indexPath forChangeType:(int)type newIndexPath:(CPIndexPath)newIndexPath;
- (void)controller:(CPFetchedResultsController)controller didChangeSection:(id)sectionInfo atIndex:(int)sectionIndex forChangeType:(int)type;
- (CPString)controller:(CPFetchedResultsController)controller sectionIndexTitleForSectionName:(CPString)sectionName;

@end

@implementation CPFetchedResultsSection : CPObject <CPFetchedResultsSectionInfo>
{
    CPString       _name;
    CPString       _indexTitle;
    CPMutableArray _objects;
}

- (id)initWithName:(CPString)name indexTitle:(CPString)indexTitle
{
    if (self = [super init])
    {
        _name = name;
        _indexTitle = indexTitle;
        _objects = [];
    }

    return self;
}

- (CPString)name
{
    return _name;
}

- (CPString)indexTitle
{
    return _indexTitle;
}

- (int)numberOfObjects
{
    return [_objects count];
}

- (CPArray)objects
{
    return _objects;
}

- (void)addObject:(id)object
{
    [_objects addObject:object];
}

@end

function CPFetchedResultsIndexPath(section, row)
{
    return [CPIndexPath indexPathWithIndexes:[section, row] length:2];
}

/* Two names are one when both are nil or they are equal strings: a
   message to nil answers nil, which is not NO. */
function CPFetchedResultsSameName(name, other)
{
    if (name == nil || other == nil)
        return name == other;

    return name === other || [name isEqualToString:other];
}

/* Managed objects are found by identity: FreeCoreData keys its lookup
   tables by the object's pointer, here they are CDValueMaps, which key an
   object by its UID. */

@implementation CPFetchedResultsController : CPObject
{
    CPFetchRequest         _fetchRequest;
    CPManagedObjectContext _managedObjectContext;
    CPString               _sectionNameKeyPath;
    CPString               _cacheName;
    id                     _delegate;

    CPMutableArray         _fetchedObjects;
    CPMutableArray         _sections;

    BOOL                   _delegateHasWillChangeContent;
    BOOL                   _delegateHasDidChangeContent;
    BOOL                   _delegateHasDidChangeObject;
    BOOL                   _delegateHasDidChangeSection;
    BOOL                   _delegateHasSectionIndexTitle;
}

/* Section information caching is not implemented; the cache name is stored
   but otherwise ignored, and this method is a no-op. */
+ (void)deleteCacheWithName:(CPString)name
{
}

- (id)initWithFetchRequest:(CPFetchRequest)fetchRequest managedObjectContext:(CPManagedObjectContext)context sectionNameKeyPath:(CPString)sectionNameKeyPath cacheName:(CPString)name
{
    if (self = [super init])
    {
        _fetchRequest = fetchRequest;
        _managedObjectContext = context;
        _sectionNameKeyPath = sectionNameKeyPath;
        _cacheName = name;
        _fetchedObjects = [];
        _sections = [];
        _delegate = nil;
        _delegateHasWillChangeContent = NO;
        _delegateHasDidChangeContent = NO;
        _delegateHasDidChangeObject = NO;
        _delegateHasDidChangeSection = NO;
        _delegateHasSectionIndexTitle = NO;
    }

    return self;
}

/* FreeCoreData's -dealloc stops observing the context.  Nothing is
   deallocated here, and the notification centre holds its observers: a
   controller that has fetched follows its context until it is told to
   stop. */
- (void)stopObserving
{
    [[CPNotificationCenter defaultCenter] removeObserver:self
                                                    name:CPManagedObjectContextObjectsDidChangeNotification
                                                  object:_managedObjectContext];
}

- (CPFetchRequest)fetchRequest
{
    return _fetchRequest;
}

- (CPManagedObjectContext)managedObjectContext
{
    return _managedObjectContext;
}

- (CPString)sectionNameKeyPath
{
    return _sectionNameKeyPath;
}

- (CPString)cacheName
{
    return _cacheName;
}

- (id)delegate
{
    return _delegate;
}

- (void)setDelegate:(id)delegate
{
    _delegate = delegate;

    _delegateHasWillChangeContent = !![delegate respondsToSelector:@selector(controllerWillChangeContent:)];
    _delegateHasDidChangeContent = !![delegate respondsToSelector:@selector(controllerDidChangeContent:)];
    _delegateHasDidChangeObject = !![delegate respondsToSelector:@selector(controller:didChangeObject:atIndexPath:forChangeType:newIndexPath:)];
    _delegateHasDidChangeSection = !![delegate respondsToSelector:@selector(controller:didChangeSection:atIndex:forChangeType:)];
    _delegateHasSectionIndexTitle = !![delegate respondsToSelector:@selector(controller:sectionIndexTitleForSectionName:)];
}

// Fetching

- (BOOL)performFetch:(@ref)error
{
    if (_fetchRequest == nil)
        return NO;

    /* Changes accumulated so far are already reflected by the fetch. */
    [_managedObjectContext processPendingChanges];

    var fetched = [_managedObjectContext executeFetchRequest:_fetchRequest error:error];

    if (fetched == nil)
        return NO;

    _fetchedObjects = [[self _sortedArrayFromObjects:fetched] mutableCopy];
    _sections = [self _sectionsForObjects:_fetchedObjects];

    [self stopObserving];
    [[CPNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(_managedObjectContextObjectsDidChange:)
                                                 name:CPManagedObjectContextObjectsDidChangeNotification
                                               object:_managedObjectContext];

    return YES;
}

- (CPArray)fetchedObjects
{
    return _fetchedObjects;
}

- (CPArray)sections
{
    return _sections;
}

- (id)objectAtIndexPath:(CPIndexPath)indexPath
{
    if ([indexPath length] !== 2)
        [CPException raise:CPInvalidArgumentException format:@"index path %@ does not have a section and a row", indexPath];

    var section = [_sections objectAtIndex:[indexPath indexAtPosition:0]];

    return [[section objects] objectAtIndex:[indexPath indexAtPosition:1]];
}

- (CPIndexPath)indexPathForObject:(id)object
{
    var sectionCount = [_sections count];

    for (var sectionIndex = 0; sectionIndex < sectionCount; sectionIndex++)
    {
        var section = [_sections objectAtIndex:sectionIndex],
            row = [[section objects] indexOfObjectIdenticalTo:object];

        if (row !== CPNotFound)
            return CPFetchedResultsIndexPath(sectionIndex, row);
    }

    return nil;
}

- (CPString)sectionIndexTitleForSectionName:(CPString)sectionName
{
    if (![sectionName length])
        return sectionName;

    return [[sectionName substringToIndex:1] uppercaseString];
}

- (CPArray)sectionIndexTitles
{
    var result = [];

    for (var index = 0; index < _sections.length; index++)
    {
        var title = [_sections[index] indexTitle];

        result.push((title != nil) ? title : @"");
    }

    return result;
}

- (int)sectionForSectionIndexTitle:(CPString)title atIndex:(int)sectionIndex
{
    var titles = [self sectionIndexTitles];

    /* There is one index title per section, so the position in the index
       title array is the position of the section. */
    if (sectionIndex < [titles count])
        if ([[titles objectAtIndex:sectionIndex] isEqualToString:title])
            return sectionIndex;

    var result = [titles indexOfObject:title];

    return (result === CPNotFound) ? 0 : result;
}

// Sections

- (CPString)_sectionNameForObject:(id)object
{
    if (_sectionNameKeyPath == nil)
        return nil;

    var value = [object valueForKeyPath:_sectionNameKeyPath];

    if (value == nil)
        return @"";

    if ([value isKindOfClass:[CPString class]])
        return value;

    return [value description];
}

/* Objects are already sorted, sections are runs of adjacent objects sharing
   the same section name, as they are with Apple's implementation. */
- (CPMutableArray)_sectionsForObjects:(CPArray)objects
{
    var result = [],
        current = nil,
        currentName = nil,
        count = [objects count];

    for (var index = 0; index < count; index++)
    {
        var object = [objects objectAtIndex:index],
            name = [self _sectionNameForObject:object];

        if (current == nil || !CPFetchedResultsSameName(name, currentName))
        {
            var indexTitle = nil;

            if (name != nil)
            {
                if (_delegateHasSectionIndexTitle)
                    indexTitle = [_delegate controller:self sectionIndexTitleForSectionName:name];
                else
                    indexTitle = [self sectionIndexTitleForSectionName:name];
            }

            current = [[CPFetchedResultsSection alloc] initWithName:name indexTitle:indexTitle];
            currentName = name;
            result.push(current);
        }

        [current addObject:object];
    }

    return result;
}

- (CPArray)_sortedArrayFromObjects:(CPArray)objects
{
    var sortDescriptors = [_fetchRequest sortDescriptors];

    if (![sortDescriptors count])
        return objects;

    return [objects sortedArrayUsingDescriptors:sortDescriptors];
}

- (BOOL)_objectConformsToFetchRequest:(CPManagedObject)object
{
    var entity = [_fetchRequest _entityIfResolved];

    if (entity != nil && ![[object entity] _isKindOfEntity:entity])
        return NO;

    var predicate = [_fetchRequest predicate];

    if (predicate != nil && ![predicate evaluateWithObject:object])
        return NO;

    return YES;
}

// Change tracking

- (CDValueMap)_indexPathsForSections:(CPArray)sections
{
    var result = [CDValueMap map],
        sectionCount = [sections count];

    for (var sectionIndex = 0; sectionIndex < sectionCount; sectionIndex++)
    {
        var objects = [[sections objectAtIndex:sectionIndex] objects],
            rowCount = [objects count];

        for (var row = 0; row < rowCount; row++)
            [result setObject:CPFetchedResultsIndexPath(sectionIndex, row) forKey:[objects objectAtIndex:row]];
    }

    return result;
}

- (int)_indexOfSectionNamed:(CPString)name inSections:(CPArray)sections
{
    var count = [sections count];

    for (var index = 0; index < count; index++)
        if (CPFetchedResultsSameName([[sections objectAtIndex:index] name], name))
            return index;

    return CPNotFound;
}

- (void)_managedObjectContextObjectsDidChange:(CPNotification)notification
{
    var userInfo = [notification userInfo],
        inserted = [userInfo objectForKey:CPInsertedObjectsKey],
        deleted = [userInfo objectForKey:CPDeletedObjectsKey],
        changed = [CPMutableSet set],
        index;

    if ([userInfo objectForKey:CPUpdatedObjectsKey] != nil)
        [changed unionSet:[userInfo objectForKey:CPUpdatedObjectsKey]];

    if ([userInfo objectForKey:CPRefreshedObjectsKey] != nil)
        [changed unionSet:[userInfo objectForKey:CPRefreshedObjectsKey]];

    if (inserted != nil)
        [changed minusSet:inserted];

    if (deleted != nil)
        [changed minusSet:deleted];

    var objects = [_fetchedObjects mutableCopy],
        present = [CDValueMap map],
        membershipChanged = NO;

    for (index = 0; index < objects.length; index++)
        [present setObject:objects[index] forKey:objects[index]];

    var deletedObjects = (deleted != nil) ? [deleted allObjects] : [];

    for (index = 0; index < deletedObjects.length; index++)
    {
        var object = deletedObjects[index];

        if ([present objectForKey:object] != nil)
        {
            [objects removeObjectIdenticalTo:object];
            [present removeObjectForKey:object];
            membershipChanged = YES;
        }
    }

    var candidates = [CPMutableSet set];

    if (inserted != nil)
        [candidates unionSet:inserted];

    [candidates unionSet:changed];

    if (deleted != nil)
        [candidates minusSet:deleted];

    var candidateObjects = [candidates allObjects];

    for (index = 0; index < candidateObjects.length; index++)
    {
        var object = candidateObjects[index],
            contained = ([present objectForKey:object] != nil);

        if ([self _objectConformsToFetchRequest:object])
        {
            if (!contained)
            {
                [objects addObject:object];
                [present setObject:object forKey:object];
                membershipChanged = YES;
            }
        }
        else if (contained)
        {
            [objects removeObjectIdenticalTo:object];
            [present removeObjectForKey:object];
            membershipChanged = YES;
        }
    }

    var newObjects = [[self _sortedArrayFromObjects:objects] mutableCopy],
        newSections = [self _sectionsForObjects:newObjects],
        oldSections = _sections,
        oldIndexPaths = [self _indexPathsForSections:oldSections],
        newIndexPaths = [self _indexPathsForSections:newSections],
        /* Collect the delegate messages before touching the delegate, so
           the controller is already in its new state while the delegate
           is running. */
        objectChanges = [],
        sectionChanges = [];

    if (!membershipChanged)
    {
        var relevantUpdate = NO,
            changedObjects = [changed allObjects];

        for (index = 0; index < changedObjects.length; index++)
        {
            if ([present objectForKey:changedObjects[index]] != nil)
            {
                relevantUpdate = YES;
                break;
            }
        }

        if (!relevantUpdate)
            return;
    }

    for (index = 0; index < _fetchedObjects.length; index++)
    {
        var object = _fetchedObjects[index];

        if ([newIndexPaths objectForKey:object] == nil)
            objectChanges.push([object, CPFetchedResultsChangeDelete, [oldIndexPaths objectForKey:object]]);
    }

    var sectionIndex,
        sectionCount = [oldSections count];

    for (sectionIndex = 0; sectionIndex < sectionCount; sectionIndex++)
    {
        var section = [oldSections objectAtIndex:sectionIndex];

        if ([self _indexOfSectionNamed:[section name] inSections:newSections] === CPNotFound)
            sectionChanges.push([section, CPFetchedResultsChangeDelete, sectionIndex]);
    }

    sectionCount = [newSections count];

    for (sectionIndex = 0; sectionIndex < sectionCount; sectionIndex++)
    {
        var section = [newSections objectAtIndex:sectionIndex];

        if ([self _indexOfSectionNamed:[section name] inSections:oldSections] === CPNotFound)
            sectionChanges.push([section, CPFetchedResultsChangeInsert, sectionIndex]);
    }

    /* As Apple's: the objects that changed are told of, and no other.
       One that changed moved if it changed sections, or if its place
       among the objects that did not change is another - so an object
       only shifted by an insertion, a deletion or another's move is not
       told of, and one that changed but kept its place is updated.
       Insertions, then moves (by where they were), then updates. */
    var oldRanks = [[CDValueMap alloc] init],
        newRanks = [[CDValueMap alloc] init],
        moves = [],
        updates = [],
        rank = 0;

    for (index = 0; index < _fetchedObjects.length; index++)
    {
        var object = _fetchedObjects[index];

        if ([newIndexPaths objectForKey:object] == nil)
            continue;

        if ([changed containsObject:object])
            [oldRanks setObject:rank forKey:object];
        else
            rank++;
    }

    rank = 0;

    for (index = 0; index < newObjects.length; index++)
    {
        var object = newObjects[index];

        if ([oldIndexPaths objectForKey:object] == nil)
            continue;

        if ([changed containsObject:object])
            [newRanks setObject:rank forKey:object];
        else
            rank++;
    }

    for (index = 0; index < newObjects.length; index++)
    {
        var object = newObjects[index],
            oldIndexPath = [oldIndexPaths objectForKey:object],
            newIndexPath = [newIndexPaths objectForKey:object];

        if (oldIndexPath == nil)
        {
            objectChanges.push([object, CPFetchedResultsChangeInsert, newIndexPath]);
            continue;
        }

        if (![changed containsObject:object])
            continue;

        var oldSection = [[oldSections objectAtIndex:[oldIndexPath indexAtPosition:0]] name],
            newSection = [[newSections objectAtIndex:[newIndexPath indexAtPosition:0]] name],
            sectionChanged = !(oldSection === newSection || [oldSection isEqual:newSection]),
            moved = sectionChanged || [oldRanks objectForKey:object] !== [newRanks objectForKey:object];

        (moved ? moves : updates).push([object, moved ? CPFetchedResultsChangeMove : CPFetchedResultsChangeUpdate, oldIndexPath, newIndexPath]);
    }

    /* Two collected changes, by the index path each was at. */
    moves.sort(function(a, b)
    {
        return [a[2] compare:b[2]];
    });
    objectChanges = objectChanges.concat(moves, updates);

    if (!objectChanges.length && !sectionChanges.length)
    {
        _fetchedObjects = newObjects;
        _sections = newSections;
        return;
    }

    if (_delegateHasWillChangeContent)
        [_delegate controllerWillChangeContent:self];

    _fetchedObjects = newObjects;
    _sections = newSections;

    if (_delegateHasDidChangeSection)
    {
        for (index = 0; index < sectionChanges.length; index++)
        {
            var change = sectionChanges[index];

            [_delegate controller:self didChangeSection:change[0] atIndex:change[2] forChangeType:change[1]];
        }
    }

    if (_delegateHasDidChangeObject)
    {
        for (index = 0; index < objectChanges.length; index++)
        {
            var change = objectChanges[index],
                type = change[1],
                indexPath = change[2],
                newIndexPath = (change.length > 3) ? change[3] : nil;

            if (type === CPFetchedResultsChangeInsert)
                [_delegate controller:self didChangeObject:change[0] atIndexPath:nil forChangeType:type newIndexPath:indexPath];
            else if (type === CPFetchedResultsChangeMove)
                [_delegate controller:self didChangeObject:change[0] atIndexPath:indexPath forChangeType:type newIndexPath:newIndexPath];
            else
                /* An update is told with its index path after the change
                   too, as on Apple. */
                [_delegate controller:self didChangeObject:change[0] atIndexPath:indexPath forChangeType:type newIndexPath:newIndexPath];
        }
    }

    if (_delegateHasDidChangeContent)
        [_delegate controllerDidChangeContent:self];
}

@end
