/*
 * BLBoardWindowController.j
 * Bulletin, a sample of FreeCoreData for Cappuccino
 *
 * One writer's window (Resources/BoardWindow.xib): a table of every post,
 * bound to the array controller the cib declares for the Post entity; a
 * field to write one in; and a Delete button whose enabling is the
 * controller's canRemove.
 *
 * What a post is and when there is one is BLPost's; how another stack's
 * saves reach this one is the board's BLHistoryReader's.  This controller
 * listens for CPPersistentStoreRemoteChangeNotification - the doorbell -
 * has the reader merge, and shows what there is.
 */

@import <Foundation/Foundation.j>
@import <AppKit/AppKit.j>
@import <CoreData/CoreData.j>
@import <CoreData/CoreDataAppKit.j>

@import "Classes/BLPost+Bulletin.j"
@import "Classes/BLHistoryReader.j"

@implementation BLBoardWindowController : CPWindowController
{
    @outlet CPArrayController posts;
    @outlet CPTableView       tableView;
    @outlet CPTextField       composeField;
    @outlet CPButton          postButton;
    @outlet CPButton          deleteButton;
    @outlet CPTextField       statusField;

    BLHistoryReader           _reader;
    BOOL                      _mergeIsWaiting;
}

- (id)initWithReader:(BLHistoryReader)reader
{
    if (self = [super initWithWindowCibName:@"BoardWindow"])
        _reader = reader;

    return self;
}

- (BLHistoryReader)reader
{
    return _reader;
}

/* What the cib binds the posts' controller's context to. */
- (CPManagedObjectContext)managedObjectContext
{
    return [_reader context];
}

- (void)windowDidLoad
{
    [super windowDidLoad];

    [[self window] setTitle:@"Bulletin — " + [_reader author]];
    [posts setSortDescriptors:[BLPost sortDescriptors]];
    [posts addObserver:self forKeyPath:@"arrangedObjects" options:0 context:nil];

    /* The doorbell.  Every save or batch request against the
       history-tracking store rings it, for each stack on the store when
       that stack can read it: this stack's own save at once, another
       stack's - the other board's, another tab's - when this stack's
       store has read it from the database.  The notification is this
       stack's coordinator's.  It says nothing of what changed, and
       nothing is done to a context in it: only scheduled. */
    [[CPNotificationCenter defaultCenter] addObserver:self selector:@selector(storeDidChangeRemotely:)
                                                 name:CPPersistentStoreRemoteChangeNotification
                                               object:[[_reader context] persistentStoreCoordinator]];

    /* Catching up from where this author stopped merging last time, as
       an application does when it starts, before it listens. */
    [self mergeNewHistory];
    [self showStatus];
}

- (void)storeDidChangeRemotely:(CPNotification)aNotification
{
    if (_mergeIsWaiting)
        return;

    _mergeIsWaiting = YES;

    [[_reader context] performBlock:function()
    {
        _mergeIsWaiting = NO;
        [self mergeNewHistory];
    }];
}

/* The reader merges; the posts are fetched again, as the context has
   them now. */
- (void)mergeNewHistory
{
    var error = nil;

    if (![_reader mergeNewHistory:@ref(error)])
    {
        CPLog.error(@"Bulletin[" + [_reader author] + @"]: history fetch failed: " + [error localizedDescription]);
        return;
    }

    [posts fetch:self];
}

/* --- the board itself ------------------------------------------------ */

- (void)observeValueForKeyPath:(CPString)aKeyPath ofObject:(id)anObject change:(CPDictionary)aChange context:(id)aContext
{
    [self showStatus];
}

- (void)showStatus
{
    var count = [[posts arrangedObjects] count] || 0;

    [statusField setStringValue:count + (count === 1 ? @" post" : @" posts") + @" — you are “" + [_reader author] + @"”"];
}

- (@action)post:(id)sender
{
    var context = [_reader context],
        post = [BLPost newPostWithText:[composeField stringValue] author:[_reader author] inContext:context],
        error = nil;

    if (post == nil)
        return;

    if (![context save:@ref(error)])
    {
        CPLog.error(@"Bulletin[" + [_reader author] + @"]: save failed: " + [error localizedDescription]);
        [context deleteObject:post];
        return;
    }

    [composeField setStringValue:@""];
}

- (@action)deletePost:(id)sender
{
    var selection = [posts selectedObjects],
        context = [_reader context],
        error = nil;

    if (![selection count])
        return;

    for (var index = 0; index < [selection count]; index++)
        [context deleteObject:selection[index]];

    /* The deleted post's text lives on in the history: its attribute is
       marked Preserve After Deletion, so the deletion's tombstone has it -
       the History window shows it. */
    if (![context save:@ref(error)])
    {
        CPLog.error(@"Bulletin[" + [_reader author] + @"]: delete failed: " + [error localizedDescription]);
        [context rollback];
    }
}

@end
