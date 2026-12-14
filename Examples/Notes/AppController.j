/*
 * AppController.j
 * Notes, a sample of FreeCoreData for Cappuccino
 *
 * Folders of notes, kept in the browser's IndexedDB.  The window is
 * Resources/MainMenu.xib, and so are the two array controllers, each
 * with its entity, that the tables and the fields are bound to: they
 * fetch their objects, make and delete them, and follow the context.
 * What a folder or a note knows and does is in Classes/, beside the
 * classes momc generated from the model.  This controller opens the
 * store, gives the controllers their context, says which notes are
 * shown, and saves.
 */

@import <Foundation/Foundation.j>
@import <AppKit/AppKit.j>
@import <CoreData/CoreData.j>
@import <CoreData/CoreDataAppKit.j>

@import "Classes/NTFolder+Notes.j"
@import "Classes/NTNote+Notes.j"

@implementation AppController : CPObject
{
    @outlet CPWindow          theWindow;
    @outlet CPArrayController foldersController;
    @outlet CPArrayController notesController;
    @outlet CPSearchField     searchField;
    @outlet CPTextField       titleField;
    @outlet CPTextField       statusLabel;

    CPPersistentContainer     _container;

    /* What the cib binds the controllers' contexts to: nil until the
       store is read, when they fetch. */
    CPManagedObjectContext    managedObjectContext @accessors;

    NTFolder                  _shownFolder;
    CPString                  _shownWords;
    BOOL                      _saveIsWaiting;
}

- (void)awakeFromCib
{
    /* The order of each list is its class's. */
    [foldersController setSortDescriptors:[NTFolder sortDescriptors]];
    [notesController setSortDescriptors:[NTNote sortDescriptors]];

    [self showNotes];
    [foldersController addObserver:self forKeyPath:@"selectionIndexes" options:0 context:nil];
}

- (void)applicationDidFinishLaunching:(CPNotification)aNotification
{
    /* The model is the one the bundle's Info.plist names
       (CPManagedObjectModels): Notes.momd. */
    _container = [[CPPersistentContainer alloc] initWithName:@"Notes"];

    var center = [CPNotificationCenter defaultCenter],
        context = [_container viewContext];

    [center addObserver:self selector:@selector(storeDidWrite:) name:CDIndexedDBStoreDidWriteNotification object:nil];
    [center addObserver:self selector:@selector(storeDidFailToWrite:) name:CDIndexedDBStoreDidFailToWriteNotification object:nil];
    [center addObserver:self selector:@selector(objectsDidChange:) name:CPManagedObjectContextObjectsDidChangeNotification object:context];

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

        [context setUndoManager:[[CPUndoManager alloc] init]];

        if (![NTFolder hasFoldersInContext:context])
            [self makeFirstFolderInContext:context];

        [self setStatus:@"Store: " + [[[[_container persistentStoreCoordinator] persistentStores] firstObject] type]];

        /* The controllers have their context, and fetch. */
        [self setManagedObjectContext:context];
    }];
}

- (void)makeFirstFolderInContext:(CPManagedObjectContext)context
{
    var folder = [NTFolder newFolderNamed:@"Inbox" inContext:context];

    [[folder addNoteTitled:@"Welcome"] setText:@"These notes are Core Data objects, kept in this browser's IndexedDB. Reload the page: they are still here."];
    [context save:nil];
    [[context undoManager] removeAllActions];
}

/* --- what is shown --------------------------------------------------- */

- (void)setStatus:(CPString)status
{
    [statusLabel setStringValue:status];
}

- (NTFolder)selectedFolder
{
    return [[foldersController selectedObjects] firstObject];
}

/* The notes list is of the selected folder's notes that match the
   search: the controller fetches them when it is told which. */
- (void)showNotes
{
    var folder = [self selectedFolder],
        words = [searchField stringValue] || @"";

    if (_shownWords != nil && folder === _shownFolder && words === _shownWords)
        return;

    _shownFolder = folder;
    _shownWords = words;
    [notesController setFetchPredicate:[NTNote predicateForNotesInFolder:folder matching:words]];
}

/* Another folder is selected. */
- (void)observeValueForKeyPath:(CPString)aKeyPath ofObject:(id)anObject change:(CPDictionary)aChange context:(id)aContext
{
    [self showNotes];
}

/* --- what the user does ---------------------------------------------- */

/* A note is made by its folder, so not by the notes' controller, which
   knows of no folder: the controller takes the note in when the context
   tells of it. */
- (@action)addNote:(id)sender
{
    var folder = [self selectedFolder];

    if (folder == nil)
        return;

    /* or the search may hide it */
    [searchField setStringValue:@""];
    [self showNotes];

    var note = [folder addNoteTitled:@"New note"];

    [managedObjectContext processPendingChanges];
    [notesController setSelectedObjects:[note]];
    [theWindow makeFirstResponder:titleField];
}

- (@action)search:(id)sender
{
    [self showNotes];
}

- (@action)undo:(id)sender
{
    [[managedObjectContext undoManager] undo];
}

- (@action)redo:(id)sender
{
    [[managedObjectContext undoManager] redo];
}

/* --- saving ---------------------------------------------------------- */

/* Every change is saved at once, whoever made it - a controller, a bound
   field, an undo: after the event that made it. */
- (void)objectsDidChange:(CPNotification)aNotification
{
    if (_saveIsWaiting)
        return;

    _saveIsWaiting = YES;

    [[aNotification object] performBlock:function()
    {
        _saveIsWaiting = NO;
        [self save];
    }];
}

/* -save: answers at once: the objects in memory are saved.  The store
   writes what changed to IndexedDB after it and says when it is there. */
- (void)save
{
    var context = [_container viewContext],
        error = nil;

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
