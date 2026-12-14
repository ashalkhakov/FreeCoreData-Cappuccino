/*
 * AppController.j
 * Bulletin, a sample of FreeCoreData for Cappuccino
 *
 * Bulletin is a message board with a twist: it runs TWO complete Core
 * Data stacks in one page - two CPPersistentContainers, two coordinators,
 * two view contexts - on the SAME store, a database in the browser's
 * IndexedDB.  Each stack has its own window and its own transactionAuthor
 * ("alice", "bob"), which makes one page behave as two do: a save by one
 * stack is invisible to the other's contexts until the other stack
 * notices it and merges it.  Open the page in a second tab and there are
 * four stacks on the database, two in each page, and what is posted in
 * one tab appears in the other the same way.
 *
 * Noticing and merging is the whole sample:
 *
 *   CPPersistentHistoryTrackingKey                each save is recorded
 *                                                 in the store
 *   CPPersistentStoreRemoteChangeNotification...  ...and announced
 *   fetchHistoryAfterToken: + a fetch request     each board fetches only
 *                                                 the other writers'
 *                                                 transactions
 *   transaction.objectIDNotification              ...and replays them
 *                                                 into its own context
 *   CPPersistentHistoryToken (CPCoding)           where a board stopped
 *                                                 merging, kept in the
 *                                                 user defaults
 *   tombstones (Preserve After Deletion)          the History window
 *                                                 shows deleted posts'
 *                                                 last text
 *   deleteHistoryBeforeDate:                      Compact History purges
 *                                                 what every board has
 *                                                 merged
 *
 * The boards are BLBoardWindowController's, the log BLHistoryWindow-
 * Controller's; what they show and do is in Classes/.
 */

@import <Foundation/Foundation.j>
@import <AppKit/AppKit.j>
@import <CoreData/CoreData.j>
@import <CoreData/CoreDataAppKit.j>

@import "BLBoardWindowController.j"
@import "BLHistoryWindowController.j"

@implementation AppController : CPObject
{
    BLBoardWindowController   aliceWindowController @accessors(readonly);
    BLBoardWindowController   bobWindowController @accessors(readonly);
    BLHistoryWindowController historyWindowController @accessors(readonly);
}

/* One full stack on the shared store.  Both stacks are made the same way;
   only the author (and so the window) differs.
   CPPersistentHistoryTrackingKey turns on the recording,
   CPPersistentStoreRemoteChangeNotificationPostOptionKey the
   announcement - without the second there is a log but no doorbell, and
   the boards would have to poll.  The store is read from IndexedDB,
   which answers later: handler(container, error) is told. */
- (void)makeContainerWithCompletionHandler:(Function)handler
{
    /* The model is the one the bundle's Info.plist names
       (CPManagedObjectModels): Bulletin.momd.  The container's own
       description is of the store both stacks open: the IndexedDB store
       at coredata://stores/Bulletin. */
    var container = [CPPersistentContainer persistentContainerWithName:@"Bulletin"],
        description = [[container persistentStoreDescriptions] firstObject];

    [description setOption:YES forKey:CPPersistentHistoryTrackingKey];
    [description setOption:YES forKey:CPPersistentStoreRemoteChangeNotificationPostOptionKey];

    [container loadPersistentStoresWithCompletionHandler:function(loaded, error)
    {
        handler((error == nil) ? container : nil, error);
    }];
}

- (void)applicationDidFinishLaunching:(CPNotification)aNotification
{
    [self makeContainerWithCompletionHandler:function(aliceStack, error)
    {
        if (aliceStack == nil)
        {
            [self couldNotOpen:error];
            return;
        }

        [self makeContainerWithCompletionHandler:function(bobStack, error)
        {
            if (bobStack == nil)
                [self couldNotOpen:error];
            else
                [self showWindowsOfStack:aliceStack andStack:bobStack];
        }];
    }];
}

- (void)couldNotOpen:(CPError)error
{
    var alert = [[CPAlert alloc] init];

    [alert setMessageText:@"Bulletin could not open its database."];
    [alert setInformativeText:[error localizedDescription]];
    [alert runModal];
}

- (void)showWindowsOfStack:(CPPersistentContainer)aliceStack andStack:(CPPersistentContainer)bobStack
{
    var alice = [[BLHistoryReader alloc] initWithContainer:aliceStack author:@"alice"],
        bob = [[BLHistoryReader alloc] initWithContainer:bobStack author:@"bob"];

    aliceWindowController = [[BLBoardWindowController alloc] initWithReader:alice];
    bobWindowController = [[BLBoardWindowController alloc] initWithReader:bob];

    /* The History window reads through alice's stack, but what it shows
       is store-wide: the log is records in the store's database, the same
       from every stack. */
    historyWindowController = [[BLHistoryWindowController alloc] initWithLog:[[BLHistoryLog alloc] initWithContainer:aliceStack]
                                                                    readers:[alice, bob]];

    [[aliceWindowController window] setFrameOrigin:CGPointMake(20, 38)];
    [[bobWindowController window] setFrameOrigin:CGPointMake(560, 38)];
    [[historyWindowController window] setFrameOrigin:CGPointMake(20, 418)];

    [historyWindowController showWindow:self];
    [bobWindowController showWindow:self];
    [aliceWindowController showWindow:self];
}

/* --- the menu's -------------------------------------------------------- */

- (@action)refreshHistory:(id)sender
{
    [historyWindowController refresh:sender];
}

- (@action)compactHistory:(id)sender
{
    [historyWindowController compactHistory:sender];
}

@end
