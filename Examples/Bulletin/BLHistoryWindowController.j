/*
 * BLHistoryWindowController.j
 * Bulletin, a sample of FreeCoreData for Cappuccino
 *
 * The transaction log, live (Resources/HistoryWindow.xib): every save
 * either board makes, in this page or in another tab, is a row - its
 * number, its author, its time, and its changes in a few signs, with the
 * text a deleted post had.  The rows are the history's own
 * CPPersistentHistoryTransactions, and the columns are bound to what
 * they say of themselves (Classes/CPPersistentHistory+Bulletin.j).  The
 * log is read again on the same doorbell the boards merge on.
 *
 * Compact History is the safe purge, which is the log's and the readers'
 * to decide (BLHistoryLog, BLHistoryReader).
 */

@import <Foundation/Foundation.j>
@import <AppKit/AppKit.j>
@import <CoreData/CoreData.j>

@import "Classes/BLHistoryLog.j"
@import "Classes/CPPersistentHistory+Bulletin.j"

@implementation BLHistoryWindowController : CPWindowController
{
    @outlet CPArrayController transactions;
    @outlet CPTableView       tableView;
    @outlet CPButton          refreshButton;
    @outlet CPButton          compactButton;
    @outlet CPTextField       statusField;

    BLHistoryLog              _log;
    CPArray                   _readers;   /* BLHistoryReader: asked for the purge floor */
    BOOL                      _reloadIsWaiting;
}

- (id)initWithLog:(BLHistoryLog)log readers:(CPArray)readers
{
    if (self = [super initWithWindowCibName:@"HistoryWindow"])
    {
        _log = log;
        _readers = [readers copy];
    }

    return self;
}

- (void)windowDidLoad
{
    [super windowDidLoad];

    [transactions setSortDescriptors:[[CPSortDescriptor sortDescriptorWithKey:@"transactionNumber" ascending:YES]]];

    /* The same doorbell as the boards', of the stack the log is read
       through, and the same rule: schedule. */
    [[CPNotificationCenter defaultCenter] addObserver:self selector:@selector(storeDidChangeRemotely:)
                                                 name:CPPersistentStoreRemoteChangeNotification
                                               object:[[_log context] persistentStoreCoordinator]];

    [self reloadHistory];
}

- (void)storeDidChangeRemotely:(CPNotification)aNotification
{
    if (_reloadIsWaiting)
        return;

    _reloadIsWaiting = YES;

    [[_log context] performBlock:function()
    {
        _reloadIsWaiting = NO;
        [self reloadHistory];
    }];
}

- (void)reloadHistory
{
    var error = nil,
        rows = [_log transactions:@ref(error)];

    if (rows == nil)
    {
        CPLog.error(@"Bulletin[history]: history fetch failed: " + [error localizedDescription]);
        return;
    }

    [transactions setContent:rows];
    [statusField setStringValue:[rows count] + ([rows count] === 1 ? @" transaction" : @" transactions") + @" in the log"];
}

- (@action)refresh:(id)sender
{
    [self reloadHistory];
}

- (@action)compactHistory:(id)sender
{
    var error = nil,
        purged = [_log compactWhatReadersHaveMerged:_readers error:@ref(error)];

    if (purged < 0)
    {
        CPLog.error(@"Bulletin[history]: purge failed: " + [error localizedDescription]);
        return;
    }

    [self reloadHistory];
    [statusField setStringValue:@"Compacted: " + purged + @" purged, " + [_log transactionCount] + @" kept"];
}

@end
