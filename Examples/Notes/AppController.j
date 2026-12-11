/*
 * AppController.j
 * Notes, a sample of FreeCoreData for Cappuccino
 *
 * Folders of notes, kept in the browser's IndexedDB.  The window is
 * Resources/MainMenu.xib; what a folder or a note knows and does is in
 * Classes/, beside the classes momc generated from the model; this
 * controller shows them and passes on what the user does.
 */

@import <Foundation/Foundation.j>
@import <AppKit/AppKit.j>
@import <CoreData/CoreData.j>

@import "Classes/NTFolder+Notes.j"
@import "Classes/NTNote+Notes.j"

@implementation AppController : CPObject
{
    @outlet CPWindow      theWindow;
    @outlet CPTableView   foldersTable;
    @outlet CPTableView   notesTable;
    @outlet CPSearchField searchField;
    @outlet CPTextField   titleField;
    @outlet CPTextField   textField;
    @outlet CPTextField   statusLabel;

    CPPersistentContainer _container;
    CPArray               _folders;
    CPArray               _notes;
}

/* The tables ask for their rows as soon as the cib connects them. */
- (id)init
{
    if (self = [super init])
    {
        _folders = [];
        _notes = [];
    }

    return self;
}

- (void)applicationDidFinishLaunching:(CPNotification)aNotification
{
    var modelURL = [CPURL URLWithString:[[CPBundle mainBundle] pathForResource:@"Notes.momd"]],
        model = [[CPManagedObjectModel alloc] initWithContentsOfURL:modelURL];

    _container = [[CPPersistentContainer alloc] initWithName:@"Notes" managedObjectModel:model];

    var center = [CPNotificationCenter defaultCenter];

    [center addObserver:self selector:@selector(storeDidWrite:) name:CDIndexedDBStoreDidWriteNotification object:nil];
    [center addObserver:self selector:@selector(storeDidFailToWrite:) name:CDIndexedDBStoreDidFailToWriteNotification object:nil];
    [center addObserver:self selector:@selector(objectsDidChange:) name:CPManagedObjectContextObjectsDidChangeNotification object:[self context]];

    [self setStatus:@"Opening the store…"];

    /* The store is read from IndexedDB, which answers later: the handler
       is where the application starts. */
    [_container loadPersistentStoresWithCompletionHandler:function(description, error)
    {
        if (error != nil)
        {
            [self setStatus:@"The store could not be opened: " + [error localizedDescription]];
            return;
        }

        [[self context] setUndoManager:[[CPUndoManager alloc] init]];

        if ([[NTFolder foldersInContext:[self context]] count] === 0)
            [self makeFirstFolder];

        [self setStatus:@"Store: " + [[[[_container persistentStoreCoordinator] persistentStores] firstObject] type]];
        [self reloadFolders];
        [foldersTable selectRowIndexes:[CPIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
    }];
}

- (CPManagedObjectContext)context
{
    return [_container viewContext];
}

- (void)makeFirstFolder
{
    var folder = [NTFolder newFolderNamed:@"Inbox" inContext:[self context]];

    [[folder addNoteTitled:@"Welcome"] write:@"These notes are Core Data objects, kept in this browser's IndexedDB. Reload the page: they are still here."];
    [self save];
    [[[self context] undoManager] removeAllActions];
}

/* --- what is shown --------------------------------------------------- */

- (void)setStatus:(CPString)status
{
    [statusLabel setStringValue:status];
}

- (NTFolder)selectedFolder
{
    var row = [foldersTable selectedRow];

    return (row >= 0 && row < _folders.length) ? _folders[row] : nil;
}

- (NTNote)selectedNote
{
    var row = [notesTable selectedRow];

    return (row >= 0 && row < _notes.length) ? _notes[row] : nil;
}

- (void)select:(id)object in:(CPArray)objects of:(CPTableView)table
{
    var row = (object != nil) ? [objects indexOfObjectIdenticalTo:object] : CPNotFound;

    if (row === CPNotFound)
        [table deselectAll];
    else
        [table selectRowIndexes:[CPIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
}

- (void)reloadFolders
{
    var selected = [self selectedFolder];

    _folders = [NTFolder foldersInContext:[self context]];
    [foldersTable reloadData];
    [self select:selected in:_folders of:foldersTable];
    [self reloadNotes];
}

- (void)reloadNotes
{
    var selected = [self selectedNote],
        folder = [self selectedFolder];

    _notes = (folder != nil) ? [folder notesMatching:[searchField stringValue]] : [];
    [notesTable reloadData];
    [self select:(selected != nil && [_notes containsObject:selected]) ? selected : [_notes firstObject] in:_notes of:notesTable];
    [self showNote];
}

- (void)showNote
{
    var note = [self selectedNote];

    [titleField setEnabled:note != nil];
    [textField setEnabled:note != nil];
    [titleField setStringValue:(note != nil) ? [note title] || @"" : @""];
    [textField setStringValue:(note != nil) ? [note text] || @"" : @""];
}

/* Whatever changed the objects - the user here, an undo, a merge - the
   lists are read again. */
- (void)objectsDidChange:(CPNotification)aNotification
{
    [self reloadFolders];
}

/* --- the tables ------------------------------------------------------ */

- (int)numberOfRowsInTableView:(CPTableView)aTableView
{
    return (aTableView === foldersTable) ? _folders.length : _notes.length;
}

- (id)tableView:(CPTableView)aTableView objectValueForTableColumn:(CPTableColumn)aColumn row:(int)aRow
{
    if (aTableView === foldersTable)
        return [_folders[aRow] name];

    if ([aColumn identifier] === @"modified")
        return [_notes[aRow] modifiedDescription];

    return [_notes[aRow] title];
}

- (void)tableView:(CPTableView)aTableView setObjectValue:(id)aValue forTableColumn:(CPTableColumn)aColumn row:(int)aRow
{
    if (aTableView === foldersTable)
        [_folders[aRow] setName:aValue];
    else if ([aColumn identifier] === @"title")
        [_notes[aRow] rename:aValue];

    [self save];
}

- (void)tableViewSelectionDidChange:(CPNotification)aNotification
{
    if ([aNotification object] === foldersTable)
        [self reloadNotes];
    else
        [self showNote];
}

/* --- what the user does ---------------------------------------------- */

- (@action)addFolder:(id)sender
{
    var folder = [NTFolder newFolderNamed:@"New folder" inContext:[self context]];

    [self save];
    [self select:folder in:_folders of:foldersTable];
}

- (@action)removeFolder:(id)sender
{
    [[self selectedFolder] remove];
    [self save];
}

- (@action)addNote:(id)sender
{
    var folder = [self selectedFolder];

    if (folder == nil)
        return;

    var note = [folder addNoteTitled:@"New note"];

    [self save];
    [self select:note in:_notes of:notesTable];
    [theWindow makeFirstResponder:titleField];
}

- (@action)removeNote:(id)sender
{
    [[self selectedNote] remove];
    [self save];
}

- (@action)search:(id)sender
{
    [self reloadNotes];
}

- (@action)titleChanged:(id)sender
{
    [[self selectedNote] rename:[titleField stringValue]];
    [self save];
}

- (@action)textChanged:(id)sender
{
    [[self selectedNote] write:[textField stringValue]];
    [self save];
}

- (@action)undo:(id)sender
{
    [[[self context] undoManager] undo];
    [self save];
}

- (@action)redo:(id)sender
{
    [[[self context] undoManager] redo];
    [self save];
}

/* --- saving ---------------------------------------------------------- */

/* -save: answers at once: the objects in memory are saved.  The store
   writes what changed to IndexedDB after it and says when it is there. */
- (void)save
{
    var context = [self context],
        error = nil;

    [context processPendingChanges];

    if (![context hasChanges])
        return;

    if ([context save:@ref(error)])
        [self setStatus:@"Saving…"];
    else
        [self setStatus:@"Not saved: " + [error localizedDescription]];
}

- (void)storeDidWrite:(CPNotification)aNotification
{
    [self setStatus:@"Saved in IndexedDB"];
}

- (void)storeDidFailToWrite:(CPNotification)aNotification
{
    [self setStatus:@"Not written to IndexedDB: " + [[[aNotification userInfo] objectForKey:CPUnderlyingErrorKey] localizedDescription]];
}

@end
