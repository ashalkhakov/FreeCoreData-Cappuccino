/*
 * CPObjectController+CoreData.j
 * FreeCoreData for Cappuccino
 *
 * An object controller with an entity, as AppKit's NSObjectController has
 * one with Core Data.  The behaviour is that of GNUstep's controllers as
 * FreeCoreData uses them (gnustep-patches, libs-gui/controller-entity-mode),
 * which was checked against AppKit on macOS.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>
@import <AppKit/CPObjectController.j>
@import <AppKit/CPKeyValueBinding.j>

@import "CoreData.j"

/* Cappuccino's controller is taught here, not in a subclass, so that a
   XIB's own object controller (mode="entity" entityName="…") is the one
   that works.  A category cannot call the method it replaces: what is
   added to a method of AppKit's is wrapped around it, each wrapper a
   function of its own (in Objective-J a method is its function). */
CDControllerWrapMethod = function(/* Class */ aClass, /* SEL */ aSelector, /* (IMP) -> IMP */ wrapping)
{
    var method = class_getInstanceMethod(aClass, aSelector);

    if (method == nil)
        [CPException raise:CPInternalInconsistencyException
                    format:@"%@ has no -%@ to add Core Data to.", CPStringFromClass(aClass), CPStringFromSelector(aSelector)];

    class_addMethod(aClass, aSelector, wrapping(method_getImplementation(method)), method.method_types);
};

/* What the controller has beside AppKit's instance variables, which a
   category cannot add to: properties of the object, as an instance
   variable is in Objective-J. */

@implementation CPObjectController (CoreData)

- (CPManagedObjectContext)managedObjectContext
{
    return self._managedObjectContext || nil;
}

/* The context whose objects of the entity are the content.  A controller
   that prepares its content fetches from the context it is given: in a
   browser the context is often there only after the cib is loaded, when
   its store has been read. */
- (void)setManagedObjectContext:(CPManagedObjectContext)context
{
    if ([self managedObjectContext] === context)
        return;

    self._managedObjectContext = context;

    if (self._followsContext)
        [self _followContext:context];

    if (context != nil && [self _isInEntityMode] && [self automaticallyPreparesContent])
        [self fetch:self];
}

- (BOOL)_isInEntityMode
{
    return [self entityName] != nil;
}

/* Whether a fetch is waiting for a store that takes its time. */
- (BOOL)isFetching
{
    return !!self._isFetching;
}

- (void)_setFetching:(BOOL)flag
{
    if ([self isFetching] === !!flag)
        return;

    [self willChangeValueForKey:@"isFetching"];
    self._isFetching = !!flag;
    [self didChangeValueForKey:@"isFetching"];
}

/* Why the last fetch failed, nil when it did not: a fetch that answers
   later has nobody to give its error to. */
- (CPError)fetchError
{
    return self._fetchError || nil;
}

- (void)_setFetchError:(CPError)error
{
    if ([self fetchError] === error)
        return;

    [self willChangeValueForKey:@"fetchError"];
    self._fetchError = error;
    [self didChangeValueForKey:@"fetchError"];
}

- (void)_fetchNow
{
    self._fetchIsWaiting = NO;
    [self fetchWithRequest:nil merge:NO error:nil];
}

/* Fetches on the next pass of the run loop, as AppKit has since 10.5:
   by then a cib's bindings have given the controller its context. */
- (void)fetch:(id)sender
{
    if (self._fetchIsWaiting)
        return;

    self._fetchIsWaiting = YES;

    [[CPRunLoop mainRunLoop] performSelector:@selector(_fetchNow) target:self argument:nil order:0 modes:[CPDefaultRunLoopMode]];

    /* a timeout turns the loop in case no event does */
    setTimeout(function()
    {
        [[CPRunLoop mainRunLoop] limitDateForMode:CPDefaultRunLoopMode];
    }, 0);
}

/* The request -fetch: makes: the entity's objects that match the fetch
   predicate. */
- (CPFetchRequest)defaultFetchRequest
{
    var context = [self managedObjectContext];

    if (![self _isInEntityMode] || context == nil)
        return nil;

    var entity = [CPEntityDescription entityForName:[self entityName] inManagedObjectContext:context];

    if (entity == nil)
        return nil;

    var request = [[CPFetchRequest alloc] init];

    [request setEntity:entity];
    [request setPredicate:[self fetchPredicate]];

    return request;
}

/* An object controller's content is the first object fetched. */
- (void)_setFetchedObjects:(CPArray)objects merge:(BOOL)merge
{
    if (!merge || [self content] == nil)
        [self setContent:[objects count] > 0 ? objects[0] : nil];
}

- (void)_takeFetchedObjects:(CPArray)objects merge:(BOOL)merge fromContext:(CPManagedObjectContext)context
{
    [self _setFetchError:nil];
    [self _setFetchedObjects:objects merge:merge];

    self._followsContext = YES;
    [self _followContext:context];
}

/* Executes the request (nil: the default one) and makes what it answers
   the content, added to what is there when merging.  NO when there is no
   context or no entity, or the fetch fails.

   A store that takes its time (-prepareRequest:withContext:
   completionHandler:, see CPIncrementalStore.j) cannot answer here: the
   fetch is then an asynchronous one, YES says that it was begun, and the
   content is set when the store answers.  -isFetching says that it is
   awaited and -fetchError why it failed; a fetch begun after it takes
   its place. */
- (BOOL)fetchWithRequest:(CPFetchRequest)fetchRequest merge:(BOOL)merge error:(@ref)error
{
    var context = [self managedObjectContext];

    if (fetchRequest == nil)
        fetchRequest = [self defaultFetchRequest];

    if (context == nil || fetchRequest == nil)
        return NO;

    var turn = self._fetchTurn = (self._fetchTurn || 0) + 1,
        fetchError = nil;

    if ([context _storesToPrepareForFetchRequest:fetchRequest].length > 0)
    {
        var asynchronous = [[CPAsynchronousFetchRequest alloc] initWithFetchRequest:fetchRequest completionBlock:function(result)
        {
            /* a later fetch took this one's place */
            if (self._fetchTurn !== turn)
                return;

            if ([result operationError] != nil || [result finalResult] == nil)
                [self _setFetchError:[result operationError]];
            else if ([self managedObjectContext] === context)
                [self _takeFetchedObjects:[result finalResult] merge:merge fromContext:context];

            [self _setFetching:NO];
        }];

        /* before it is asked: a store that has it all answers at once */
        [self _setFetching:YES];

        if ([context executeRequest:asynchronous error:@ref(fetchError)] == nil)
        {
            [self _setFetching:NO];
            [self _setFetchError:fetchError];

            if (error)
                @deref(error) = fetchError;

            return NO;
        }

        return YES;
    }

    [self _setFetching:NO];

    var objects = [context executeFetchRequest:fetchRequest error:@ref(fetchError)];

    if (objects == nil)
    {
        [self _setFetchError:fetchError];

        if (error)
            @deref(error) = fetchError;

        return NO;
    }

    [self _takeFetchedObjects:objects merge:merge fromContext:context];

    return YES;
}

/* --- removing: the objects are deleted -------------------------------- */

- (id)_contentBinding
{
    return [CPBinder getBinding:@"contentObject" forObject:self]
        || [CPBinder getBinding:@"contentArray" forObject:self]
        || [CPBinder getBinding:@"contentSet" forObject:self];
}

/* What was removed from the content is deleted from the context.  When
   the content is bound, its owner decides: the objects are deleted only
   if the binding says so (CPDeletesObjectsOnRemoveBindingsOption). */
- (void)_deleteObjects:(CPArray)objects
{
    var context = [self managedObjectContext];

    if (![self _isInEntityMode] || context == nil)
        return;

    var binding = [self _contentBinding];

    if (binding != nil && ![[[binding._info objectForKey:CPOptionsKey] objectForKey:CPDeletesObjectsOnRemoveBindingsOption] boolValue])
        return;

    for (var index = 0; index < [objects count]; index++)
    {
        var object = objects[index];

        if ([object respondsToSelector:@selector(managedObjectContext)] && [object managedObjectContext] === context)
            [context deleteObject:object];
    }
}

/* --- following the context -------------------------------------------- */

- (void)_followContext:(CPManagedObjectContext)context
{
    var center = [CPNotificationCenter defaultCenter];

    [center removeObserver:self name:CPManagedObjectContextObjectsDidChangeNotification object:nil];

    if (context != nil)
        [center addObserver:self selector:@selector(_objectsChangedInContext:) name:CPManagedObjectContextObjectsDidChangeNotification object:context];
}

- (CPArray)_followedObjects
{
    return [self content] != nil ? [[self content]] : [];
}

/* An object controller whose content goes takes the next object that
   comes. */
- (void)_followAdding:(CPArray)added removing:(CPArray)removed
{
    var content = [self content];

    if (content != nil && [removed indexOfObjectIdenticalTo:content] !== CPNotFound)
        content = nil;

    if (content == nil && [added count] > 0)
        content = added[0];

    if (content !== [self content])
        [self setContent:content];
}

/* A member changed and stays one: an array controller arranges again. */
- (void)_followUpdating:(CPArray)updated
{
}

- (void)_followRefreshing:(CPArray)refreshed
{
}

/* Whether an object the context tells of belongs in the content.  Not
   one that is deleted or has left the context: a deletion that changes
   the object (its relationships are emptied, at the save too) is told
   of as an update as well, after the object is gone. */
- (BOOL)_isFollowedEntity:(CPEntityDescription)entity object:(id)object
{
    var predicate = [self fetchPredicate];

    return [object respondsToSelector:@selector(entity)]
        && ![object isDeleted]
        && [object managedObjectContext] != nil
        && [[object entity] isKindOfEntity:entity]
        && (predicate == nil || [predicate evaluateWithObject:object]);
}

/* Once it has fetched, the controller follows its context, as AppKit's
   does: inserted objects of the entity or a subentity that match the
   fetch predicate are added, deleted and invalidated ones are dropped,
   updated ones are added or dropped as they now match or not, refreshed
   ones are left alone, and invalidatedAll empties the content.  A
   controller whose content is bound follows nothing. */
- (void)_objectsChangedInContext:(CPNotification)notification
{
    var info = [notification userInfo],
        members = [self _followedObjects];

    if ([self _contentBinding] != nil || ![self _isInEntityMode])
        return;

    if ([info objectForKey:CPInvalidatedAllObjectsKey] != nil)
    {
        if (members.length > 0)
            [self _followAdding:[] removing:members];

        return;
    }

    var entity = [CPEntityDescription entityForName:[self entityName] inManagedObjectContext:[notification object]],
        isMember = {},
        added = [],
        removed = [],
        updated = [],
        refreshed = [];

    for (var index = 0; index < members.length; index++)
        isMember[[members[index] UID]] = YES;

    var objects = [[info objectForKey:CPInsertedObjectsKey] allObjects] || [];

    for (var index = 0; index < objects.length; index++)
        if (!isMember[[objects[index] UID]] && [self _isFollowedEntity:entity object:objects[index]])
            added.push(objects[index]);

    objects = [[info objectForKey:CPUpdatedObjectsKey] allObjects] || [];

    for (var index = 0; index < objects.length; index++)
    {
        var member = !!isMember[[objects[index] UID]];

        if (member !== [self _isFollowedEntity:entity object:objects[index]])
            (member ? removed : added).push(objects[index]);
        else if (member)
            updated.push(objects[index]);
    }

    var gone = [CPDeletedObjectsKey, CPInvalidatedObjectsKey];

    for (var keyIndex = 0; keyIndex < gone.length; keyIndex++)
    {
        objects = [[info objectForKey:gone[keyIndex]] allObjects] || [];

        for (var index = 0; index < objects.length; index++)
            if (isMember[[objects[index] UID]] && [removed indexOfObjectIdenticalTo:objects[index]] === CPNotFound)
                removed.push(objects[index]);
    }

    objects = [[info objectForKey:CPRefreshedObjectsKey] allObjects] || [];

    for (var index = 0; index < objects.length; index++)
        if (isMember[[objects[index] UID]])
            refreshed.push(objects[index]);

    if (added.length > 0 || removed.length > 0)
        [self _followAdding:added removing:removed];
    else if (updated.length > 0)
        [self _followUpdating:updated];
    else if (refreshed.length > 0)
        [self _followRefreshing:refreshed];
}

@end

/* --- what is added to AppKit's own methods ----------------------------- */

/* A new object is one of the entity, inserted into the context.  (Wrapped
   here and not in -newObject: -[CPArrayController add:] asks for the
   default new object when the controller does not prepare its content.) */
CDControllerWrapMethod([CPObjectController class], @selector(_defaultNewObject), function(original)
{
    return function(self, _cmd)
    {
        var context = [self managedObjectContext];

        if ([self _isInEntityMode] && context != nil)
            return [CPEntityDescription insertNewObjectForEntityForName:[self entityName] inManagedObjectContext:context];

        return original(self, _cmd);
    };
});

/* Preparing the content of a controller with an entity is fetching it. */
CDControllerWrapMethod([CPObjectController class], @selector(prepareContent), function(original)
{
    return function(self, _cmd)
    {
        if ([self _isInEntityMode])
            [self fetch:self];
        else
            original(self, _cmd);
    };
});

/* A new fetch predicate is fetched with, as on macOS. */
CDControllerWrapMethod([CPObjectController class], @selector(setFetchPredicate:), function(original)
{
    return function(self, _cmd, predicate)
    {
        original(self, _cmd, predicate);

        if ([self _isInEntityMode] && [self managedObjectContext] != nil)
            [self fetch:self];
    };
});

CDControllerWrapMethod([CPObjectController class], @selector(removeObject:), function(original)
{
    return function(self, _cmd, object)
    {
        var wasContent = ([self content] === object);

        original(self, _cmd, object);

        if (wasContent && object != nil)
            [self _deleteObjects:[object]];
    };
});
