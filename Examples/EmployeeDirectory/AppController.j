/*
 * AppController.j
 * Employee Directory, a sample of FreeCoreData for Cappuccino
 *
 * The translation of FreeCoreData's Examples/EmployeeDirectory: entity
 * inheritance, a transient property, validation, to-one, to-many and
 * many-to-many relationships, and a fetched results controller with
 * sections, over the IndexedDB store.  The window, its table, its log,
 * its buttons and the menu are Resources/MainMenu.xib; what an employee,
 * a department or a project knows and does is in Classes/, beside the
 * classes momc generated from the model.  This controller opens the
 * store, is the table's data source and the fetched results controller's
 * delegate, logs every callback, and has one action a scenario.
 */

@import <Foundation/Foundation.j>
@import <AppKit/AppKit.j>
@import <CoreData/CoreData.j>

@import "Classes/EDPerson+Directory.j"
@import "Classes/EDEmployee+Directory.j"
@import "Classes/EDContractor+Directory.j"
@import "Classes/EDDepartment+Directory.j"
@import "Classes/EDProject+Directory.j"

var EDStoreName = @"EmployeeDirectory";

/* Index paths of a fetched results controller carry the section at
   position 0 and the row inside the section at position 1. */
var describeIndexPath = function(indexPath)
{
    if (indexPath == nil)
        return @"-";

    return [indexPath indexAtPosition:0] + @"." + [indexPath indexAtPosition:1];
};

var describeChangeType = function(type)
{
    switch (type)
    {
        case CPFetchedResultsChangeInsert: return @"insert";
        case CPFetchedResultsChangeDelete: return @"delete";
        case CPFetchedResultsChangeMove:   return @"move";
        case CPFetchedResultsChangeUpdate: return @"update";
    }

    return @"?";
};

@implementation AppController : CPObject
{
    @outlet CPWindow           theWindow;
    @outlet CPTableView        tableView;
    @outlet CPTextView         logView;
    @outlet CPTextField        statusLabel;

    CPPersistentContainer      _container;
    CPManagedObjectContext     _context;
    CPFetchedResultsController _controller;

    /* One entry a table row: a section of the fetched results controller
       for a group row, or the employee shown on that row. */
    CPArray                    _rows;
    int                        _hires;
}

- (void)awakeFromCib
{
    _rows = [];
    _hires = 0;
}

- (void)applicationDidFinishLaunching:(CPNotification)aNotification
{
    var center = [CPNotificationCenter defaultCenter];

    [center addObserver:self selector:@selector(storeDidWrite:) name:CDIndexedDBStoreDidWriteNotification object:nil];
    [center addObserver:self selector:@selector(storeDidFailToWrite:) name:CDIndexedDBStoreDidFailToWriteNotification object:nil];

    [self setStatus:@"Opening the store…"];

    /* Always start from an empty store, so the scenarios can be
       repeated. */
    [self openStoreEmptied:YES thenDo:function()
    {
        [self log:@"Employee directory stored in " + [self storeDescription]];

        [self seedStore];
        [self makeFetchedResultsController];
        [self rebuildRows];
        [self showPeople:nil];
        [self showProjects:nil];
    }];
}

/* ------------------------------------------------------------------
   Logging
   ------------------------------------------------------------------ */

- (void)log:(CPString)line
{
    var storage = [logView textStorage];

    [storage replaceCharactersInRange:CPMakeRange([storage length], 0) withString:line + @"\n"];
    [logView scrollRangeToVisible:CPMakeRange([storage length], 0)];
}

- (void)setStatus:(CPString)status
{
    [statusLabel setStringValue:status];
}

/* ------------------------------------------------------------------
   The Core Data stack
   ------------------------------------------------------------------ */

/* A container of its own each time: the model is the one the bundle's
   Info.plist names (CPManagedObjectModels), the store is IndexedDB's,
   a database named by the container's name.  The database is read
   whole before there is a store, and IndexedDB answers later: the block
   is where the application goes on, with a new context. */
- (void)openStoreEmptied:(BOOL)emptied thenDo:(Function)block
{
    var container = [[CPPersistentContainer alloc] initWithName:EDStoreName],
        description = [[container persistentStoreDescriptions] firstObject];

    if (emptied)
        [[container persistentStoreCoordinator] destroyPersistentStoreAtURL:[description URL] withType:[description type] options:nil error:nil];

    [container loadPersistentStoresWithCompletionHandler:function(loaded, error)
    {
        if (error != nil)
        {
            [self setStatus:@"The store could not be opened: " + [error localizedDescription]];
            return;
        }

        _container = container;
        _context = [container viewContext];
        [self setStatus:@"Store: " + [loaded type]];
        block();
    }];
}

- (CPString)storeDescription
{
    var store = [[[_container persistentStoreCoordinator] persistentStores] firstObject];

    return [store type] + @" database " + [[store URL] absoluteString];
}

- (void)seedStore
{
    var engineering = [EDDepartment newDepartmentNamed:@"Engineering" inContext:_context],
        sales = [EDDepartment newDepartmentNamed:@"Sales" inContext:_context],
        alice = [EDEmployee newEmployeeWithFirstName:@"Alice" lastName:@"Anderson" salary:5000 department:engineering inContext:_context],
        bob = [EDEmployee newEmployeeWithFirstName:@"Bob" lastName:@"Brown" salary:4000 department:engineering inContext:_context],
        carol = [EDEmployee newEmployeeWithFirstName:@"Carol" lastName:@"Clarke" salary:4500 department:sales inContext:_context];

    /* Contractor is a second subentity of the abstract Person entity. */
    [EDContractor newContractorWithFirstName:@"Dave" lastName:@"Doyle" agency:@"Consulting Inc." inContext:_context];

    /* Many-to-many: employees take part in several projects. */
    var apollo = [EDProject newProjectNamed:@"Apollo" inContext:_context],
        gemini = [EDProject newProjectNamed:@"Gemini" inContext:_context];

    [alice joinProject:apollo];
    [alice joinProject:gemini];
    [bob joinProject:apollo];
    [carol joinProject:gemini];

    var error = nil;

    if (![_context save:@ref(error)])
        [self log:@"seeding the store failed: " + [error localizedDescription]];
}

- (void)makeFetchedResultsController
{
    /* Nothing is deallocated here: a controller that has fetched follows
       its context until it is told to stop. */
    [_controller setDelegate:nil];
    [_controller stopObserving];

    _controller = [[CPFetchedResultsController alloc] initWithFetchRequest:[EDEmployee fetchRequestByDepartment]
                                                      managedObjectContext:_context
                                                        sectionNameKeyPath:[EDEmployee sectionNameKeyPath]
                                                                 cacheName:nil];
    [_controller setDelegate:self];

    var error = nil;

    if (![_controller performFetch:@ref(error)])
        [self log:@"performFetch failed: " + [error localizedDescription]];
}

/* ------------------------------------------------------------------
   Table rows: sections and employees flattened into one list
   ------------------------------------------------------------------ */

/* The selected employee stays selected, wherever its row went. */
- (void)rebuildRows
{
    var selected = [self selectedEmployee],
        sections = [_controller sections];

    _rows = [];

    for (var index = 0; index < [sections count]; index++)
    {
        [_rows addObject:sections[index]];
        [_rows addObjectsFromArray:[sections[index] objects]];
    }

    [tableView reloadData];

    var row = (selected != nil) ? [_rows indexOfObjectIdenticalTo:selected] : CPNotFound;

    if (row !== CPNotFound)
        [tableView selectRowIndexes:[CPIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
    else
        [tableView deselectAll];
}

- (BOOL)isSectionRow:(int)row
{
    return ![_rows[row] isKindOfClass:[CPManagedObject class]];
}

- (EDEmployee)selectedEmployee
{
    var row = [tableView selectedRow];

    if (row < 0 || row >= [_rows count] || [self isSectionRow:row])
        return nil;

    return _rows[row];
}

/* A section's row: the department's name and how many are in it. */
- (CPString)titleOfSection:(id)section
{
    return ([[section name] length] ? [section name] : @"No department") + @" (" + [section numberOfObjects] + @")";
}

/* ------------------------------------------------------------------
   The table's data source and delegate
   ------------------------------------------------------------------ */

- (int)numberOfRowsInTableView:(CPTableView)aTableView
{
    return [_rows count];
}

/* A column's identifier is the key it shows: fullName is the model's
   transient attribute, which -valueForKey: asks -[EDPerson fullName]
   for, and projectsDescription is the employee's own. */
- (id)tableView:(CPTableView)aTableView objectValueForTableColumn:(CPTableColumn)aColumn row:(int)row
{
    var isFirstColumn = [[aTableView tableColumns] firstObject] === aColumn;

    if ([self isSectionRow:row])
        return isFirstColumn ? [self titleOfSection:_rows[row]] : @"";

    return [_rows[row] valueForKey:[aColumn identifier]];
}

- (BOOL)tableView:(CPTableView)aTableView isGroupRow:(int)row
{
    return [self isSectionRow:row];
}

/* Section rows are not selectable. */
- (BOOL)tableView:(CPTableView)aTableView shouldSelectRow:(int)row
{
    return ![self isSectionRow:row];
}

/* ------------------------------------------------------------------
   The fetched results controller's delegate
   ------------------------------------------------------------------ */

- (void)controllerWillChangeContent:(CPFetchedResultsController)controller
{
    [self log:@"[delegate] will change content"];
}

- (void)controller:(CPFetchedResultsController)controller didChangeSection:(id)sectionInfo atIndex:(int)sectionIndex forChangeType:(int)type
{
    [self log:@"[delegate] section '" + [sectionInfo name] + @"' " + describeChangeType(type) + @" at " + sectionIndex];
}

- (void)controller:(CPFetchedResultsController)controller didChangeObject:(id)anObject atIndexPath:(CPIndexPath)indexPath forChangeType:(int)type newIndexPath:(CPIndexPath)newIndexPath
{
    [self log:@"[delegate] object " + [anObject lastName] + @" " + describeChangeType(type) + @" (" + describeIndexPath(indexPath) + @" -> " + describeIndexPath(newIndexPath) + @")"];
}

- (void)controllerDidChangeContent:(CPFetchedResultsController)controller
{
    [self log:@"[delegate] did change content"];
    [self rebuildRows];
}

/* ------------------------------------------------------------------
   Actions, one a scenario
   ------------------------------------------------------------------ */

/* The selected employee, or nil with a line in the log. */
- (EDEmployee)employeeToActOn
{
    var employee = [self selectedEmployee];

    if (employee == nil)
        [self log:@"\nselect an employee first"];

    return employee;
}

- (@action)addEmployee:(id)sender
{
    var employee = [EDEmployee newHire:++_hires inDepartment:[EDDepartment departmentNamed:@"Engineering" inContext:_context]];

    [self log:@"\n-- " + [employee fullName] + @" joins " + [[employee department] name] + @" --"];
    [_context processPendingChanges];
}

- (@action)moveDepartment:(id)sender
{
    var employee = [self employeeToActOn];

    if (employee == nil)
        return;

    /* To-one relationship: reassign the employee's department. */
    var department = [employee departmentToMoveTo];

    [self log:@"\n-- " + [employee fullName] + @" moves to " + [department name] + @" --"];
    [employee moveToDepartment:department];
    [_context processPendingChanges];
}

- (@action)giveRaise:(id)sender
{
    var employee = [self employeeToActOn];

    if (employee == nil)
        return;

    [self log:@"\n-- " + [employee fullName] + @" gets a raise --"];
    [employee giveRaise];
    [_context processPendingChanges];
}

- (@action)deleteEmployee:(id)sender
{
    var employee = [self employeeToActOn];

    if (employee == nil)
        return;

    [self log:@"\n-- " + [employee fullName] + @" leaves the company --"];
    [employee leave];
    [_context processPendingChanges];
}

- (@action)runValidationDemo:(id)sender
{
    var error = nil;

    [self log:@"\n== validation =="];

    var invalid = [EDEmployee newEmployeeWithFirstName:@"Eve" lastName:nil salary:-1 department:nil inContext:_context];

    if (![_context save:@ref(error)])
        [self log:@"rejected (missing lastName, negative salary): " + [error localizedDescription]];

    [invalid setLastName:@"Evans"];
    [invalid setSalary:4321];
    error = nil;

    if (![_context save:@ref(error)])
        [self log:@"rejected (custom -validateSalary:error:): " + [error localizedDescription]];

    [invalid setSalary:4300];
    [invalid moveToDepartment:[EDDepartment departmentNamed:@"Sales" inContext:_context]];
    error = nil;

    if ([_context save:@ref(error)])
        [self log:@"accepted after fixing the values"];
    else
        [self log:@"unexpected save failure: " + [error localizedDescription]];
}

/* -save: answers at once: the objects in memory are saved.  The store
   writes what changed to IndexedDB after it and says when it is there
   (the line under the log). */
- (@action)saveContext:(id)sender
{
    var error = nil;

    if ([_context save:@ref(error)])
        [self log:@"\nsaved to " + [self storeDescription]];
    else
        [self log:@"\nsave failed: " + [error localizedDescription]];
}

/* The database is read again, into a new store, coordinator and
   context: what was not saved is not there. */
- (@action)reloadFromStore:(id)sender
{
    [self log:@"\n== reopening the store =="];

    [self openStoreEmptied:NO thenDo:function()
    {
        [self makeFetchedResultsController];
        [self rebuildRows];
        [self showPeople:nil];
    }];
}

- (@action)showPeople:(id)sender
{
    [self log:@"\n== every Person (inheritance) =="];

    var people = [EDPerson everyoneInContext:_context];

    for (var index = 0; index < [people count]; index++)
        [self log:@"  " + [people[index] shortDescription]];
}

- (@action)showProjects:(id)sender
{
    [self log:@"\n== many-to-many =="];

    var projects = [EDProject projectsInContext:_context];

    for (var index = 0; index < [projects count]; index++)
        [self log:@"  " + [projects[index] name] + @": " + [projects[index] membersDescription]];
}

/* ------------------------------------------------------------------
   The store's writing
   ------------------------------------------------------------------ */

- (void)storeDidWrite:(CPNotification)aNotification
{
    [self setStatus:@"Saved in IndexedDB"];
}

- (void)storeDidFailToWrite:(CPNotification)aNotification
{
    [self setStatus:@"Not written to IndexedDB: " + [[[aNotification userInfo] objectForKey:CPUnderlyingErrorKey] localizedDescription]];
}

@end
