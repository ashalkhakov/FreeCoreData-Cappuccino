/*
 * CPArrayController+CoreData.j
 * FreeCoreData for Cappuccino
 *
 * An array controller with an entity, as AppKit's NSArrayController has
 * one with Core Data: see CPObjectController+CoreData.j.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>
@import <AppKit/CPArrayController.j>

@import "CPObjectController+CoreData.j"

@implementation CPArrayController (CoreData)

/* An array controller's request has its sort descriptors too. */
- (CPFetchRequest)defaultFetchRequest
{
    var request = [super defaultFetchRequest];

    if ([[self sortDescriptors] count] > 0)
        [request setSortDescriptors:[self sortDescriptors]];

    return request;
}

/* An array controller's content is every object fetched. */
- (void)_setFetchedObjects:(CPArray)objects merge:(BOOL)merge
{
    var content = [CPMutableArray arrayWithArray:objects],
        present = [self contentArray];

    if (merge && present != nil)
    {
        var isPresent = {};

        content = [CPMutableArray arrayWithArray:present];

        for (var index = 0; index < [present count]; index++)
            isPresent[[present[index] UID]] = YES;

        for (var index = 0; index < [objects count]; index++)
            if (!isPresent[[objects[index] UID]])
                content.push(objects[index]);
    }

    [self setContent:content];
}

- (CPArray)_followedObjects
{
    return [self contentArray] || [];
}

/* The content changes and is arranged again; the selection is kept as
   the controller keeps it for any new content. */
- (void)_followAdding:(CPArray)added removing:(CPArray)removed
{
    var content = [CPMutableArray arrayWithArray:[self contentArray]];

    for (var index = 0; index < removed.length; index++)
        [content removeObjectIdenticalTo:removed[index]];

    [content addObjectsFromArray:added];
    [self setContent:content];
}

/* Members changed: their place among the arranged objects, or whether
   the filter lets them through, may have with them. */
- (void)_followUpdating:(CPArray)updated
{
    if ([self automaticallyRearrangesObjects] && ([[self sortDescriptors] count] > 0 || [self filterPredicate] != nil))
        [self rearrangeObjects];
}

/* As in Cocoa: an object of the content read again is said of the
   arranged objects, for what shows them to read it again. */
- (void)_followRefreshing:(CPArray)refreshed
{
    [self willChangeValueForKey:@"arrangedObjects"];
    [self didChangeValueForKey:@"arrangedObjects"];
}

@end

/* Preparing the content of a controller with an entity is fetching it;
   until the fetch answers there is none. */
CDControllerWrapMethod([CPArrayController class], @selector(prepareContent), function(original)
{
    return function(self, _cmd)
    {
        if (![self _isInEntityMode])
            return original(self, _cmd);

        if ([self content] == nil)
            [self _setContentArray:[]];

        [self fetch:self];
    };
});

CDControllerWrapMethod([CPArrayController class], @selector(removeObject:), function(original)
{
    return function(self, _cmd, object)
    {
        original(self, _cmd, object);

        if (object != nil)
            [self _deleteObjects:[object]];
    };
});

CDControllerWrapMethod([CPArrayController class], @selector(_removeObjects:), function(original)
{
    return function(self, _cmd, objects)
    {
        var removed = [objects copy];

        original(self, _cmd, objects);
        [self _deleteObjects:removed];
    };
});

/* -remove: comes here with the selection. */
CDControllerWrapMethod([CPArrayController class], @selector(removeObjectsAtArrangedObjectIndexes:), function(original)
{
    return function(self, _cmd, indexes)
    {
        var removed = [[self arrangedObjects] objectsAtIndexes:indexes];

        original(self, _cmd, indexes);
        [self _deleteObjects:removed];
    };
});
