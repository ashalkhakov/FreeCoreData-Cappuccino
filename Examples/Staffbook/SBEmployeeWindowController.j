/*
 * SBEmployeeWindowController.j
 * Staffbook, a sample of FreeCoreData for Cappuccino
 *
 * The roster: a table of every employee, filtered by the search field and
 * sorted by its column headers, all through one array controller and the
 * bindings declared in EmployeeWindow.xib - the controller has its entity
 * and its context is bound to this object's, the columns bind to
 * arrangedObjects, the table's content, selection and sort descriptors to
 * the controller, the buttons' enabling to canRemove.  Code only tells the
 * controller when to fetch again and reacts to actions.
 *
 * The batch actions operate on "what the table shows" - the controller's
 * filter predicate IS the batch request's predicate - and tell the
 * viewContext what happened with mergeChangesFromRemoteContextSave:.
 * The department chart below the table is drawn from an asynchronous
 * fetch: the fetch runs as an event of its own and the completion block
 * updates the chart.
 *
 * What an employee is, which requests there are and what the chart's
 * figures are is SBEmployee's (Classes/SBEmployee+Staffbook.j).
 */

@import <Foundation/Foundation.j>
@import <AppKit/AppKit.j>
@import <CoreData/CoreData.j>
@import <CoreData/CoreDataAppKit.j>

@import "Classes/SBEmployee+Staffbook.j"
@import "SBChartView.j"
@import "SBEmployeeEditorController.j"

@implementation SBEmployeeWindowController : CPWindowController
{
    @outlet CPArrayController   employees;
    @outlet CPTableView         tableView;
    @outlet CPSearchField       searchField;
    @outlet CPPopUpButton       departmentPopUp;
    @outlet CPButton            addButton;
    @outlet CPButton            editButton;
    @outlet CPButton            deleteButton;
    @outlet SBChartView         chartView;
    @outlet CPTextField         statusField;

    CPPersistentContainer       _container;
    SBEmployeeEditorController  _editor;
}

- (id)initWithContainer:(CPPersistentContainer)container
{
    if (self = [super initWithWindowCibName:@"EmployeeWindow"])
        _container = container;

    return self;
}

- (CPManagedObjectContext)viewContext
{
    return [_container viewContext];
}

/* What the cib binds the array controller's context to: the controller
   fetches its entity's objects from it, and follows it. */
- (CPManagedObjectContext)managedObjectContext
{
    return [self viewContext];
}

- (void)windowDidLoad
{
    [super windowDidLoad];

    /* The bindings and the formatters all live in EmployeeWindow.xib;
       what remains here is what a XIB does not carry: the initial sort,
       and the departments. */
    [employees setSortDescriptors:[SBEmployee sortDescriptors]];

    [departmentPopUp removeAllItems];
    [departmentPopUp addItemsWithTitles:[SBEmployee departments]];

    /* CAPPUCCINO: nib2cib stops at a XIB's double action (<action
       trigger="doubleAction">), so the table's is connected here. */
    [tableView setTarget:self];
    [tableView setDoubleAction:@selector(editEmployee:)];

    /* -save: answers before IndexedDB has what it saved; the store says
       when that could not be written. */
    [[CPNotificationCenter defaultCenter] addObserver:self selector:@selector(storeDidFailToWrite:) name:CDIndexedDBStoreDidFailToWriteNotification object:nil];

    /* The array controller prepares its content: it fetches now that it
       has its context. */
    [self reloadChart];
}

- (void)storeDidFailToWrite:(CPNotification)aNotification
{
    [statusField setStringValue:@"Not written to IndexedDB: " + [[[aNotification userInfo] objectForKey:CPUnderlyingErrorKey] localizedDescription]];
}

/* Reads the store again: the array controller fetches its entity's
   objects, here and now (-fetch: would on the next pass of the run
   loop). */
- (void)reloadEmployees
{
    var error = nil;

    if (![employees fetchWithRequest:nil merge:NO error:@ref(error)])
        CPLog.error(@"Staffbook: employee fetch failed: %@", error);
}

/* ---- filtering ------------------------------------------------------- */

- (@action)filterChanged:(id)sender
{
    [employees setFilterPredicate:[SBEmployee predicateForEmployeesMatching:[searchField stringValue]]];
}

/* What the batch requests act on: exactly what the table shows. */
- (CPPredicate)shownPredicate
{
    return [employees filterPredicate];
}

/* ---- add / edit / delete (the ordinary, context-bound paths) --------- */

- (SBEmployee)selectedEmployee
{
    return [[employees selectedObjects] firstObject];
}

- (@action)addEmployee:(id)sender
{
    [self runEditorForEmployeeID:nil];
}

- (@action)editEmployee:(id)sender
{
    var employee = [self selectedEmployee];

    if (employee != nil)
        [self runEditorForEmployeeID:[employee objectID]];
}

/* A browser's modal window does not hold up the code that opened it: the
   editor says when it is done, and whether it saved. */
- (void)runEditorForEmployeeID:(CPManagedObjectID)employeeID
{
    if (_editor != nil)
        return;

    _editor = [[SBEmployeeEditorController alloc] initWithParentContext:[self viewContext] employeeID:employeeID];

    [_editor runModalWithCompletionHandler:function(/* BOOL */ saved)
    {
        _editor = nil;

        if (saved)
        {
            [self reloadEmployees];
            [self reloadChart];
        }
    }];
}

- (@action)deleteEmployee:(id)sender
{
    var employee = [self selectedEmployee];

    if (employee == nil)
        return;

    /* The classic path, for one record: delete on the viewContext, save.
       (Compare -deleteShown:, which never makes an object of a row.) */
    [[self viewContext] deleteObject:employee];

    var error = nil;

    if (![[self viewContext] save:@ref(error)])
    {
        CPLog.error(@"Staffbook: delete failed: %@", error);
        return;
    }

    [self reloadEmployees];
    [self reloadChart];
}

/* ---- the batch three ------------------------------------------------- */

/* A batch request goes to the store past the context, and the IndexedDB
   store answers it at once (a store that takes its time would be asked
   with -executeRequest:completionHandler:).  nil, and the error logged,
   when it failed. */
- (id)executeBatchRequest:(CPPersistentStoreRequest)request named:(CPString)name
{
    var error = nil,
        result = [[self viewContext] executeRequest:request error:@ref(error)];

    if (result == nil)
        CPLog.error(@"Staffbook: batch %@ failed: %@", name, error);

    return result;
}

/* How a bypassed viewContext hears what a batch request did: the object
   IDs of its result, under the key that says what happened to them.
   Then the roster and the chart are read again. */
- (void)mergeObjectIDs:(CPArray)objectIDs forKey:(CPString)key
{
    [CPManagedObjectContext mergeChangesFromRemoteContextSave:[CPDictionary dictionaryWithObject:objectIDs forKey:key]
                                                 intoContexts:[[self viewContext]]];

    [self reloadEmployees];
    [self reloadChart];
}

/* CPBatchInsertRequest: SBEmployee's sample rows go straight into the
   store - no managed objects, no validation. */
- (@action)insertSampleData:(id)sender
{
    var result = [self executeBatchRequest:[SBEmployee batchInsertRequestForSampleEmployeesAfter:[[employees content] count]] named:@"insert"];

    if (result == nil)
        return;

    [self mergeObjectIDs:[result result] forKey:CPInsertedObjectsKey];
    [statusField setStringValue:[CPString stringWithFormat:@"Batch insert added %d employees.", [[result result] count]]];
}

/* CPBatchUpdateRequest: one update over every row the table shows,
   without loading any of them.  Registered objects are stale afterwards
   by design; the merge refreshes the ones this context has loaded. */
- (@action)moveShownToDepartment:(id)sender
{
    var department = [departmentPopUp titleOfSelectedItem];

    if (department == nil)
        return;

    var result = [self executeBatchRequest:[SBEmployee batchUpdateRequestMovingEmployeesMatching:[self shownPredicate] toDepartment:department] named:@"update"];

    if (result == nil)
        return;

    [self mergeObjectIDs:[result result] forKey:CPUpdatedObjectsKey];
    [statusField setStringValue:[CPString stringWithFormat:@"Batch update moved %d employees to %@.", [[result result] count], department]];
}

/* CPBatchDeleteRequest: the shown set is deleted in the store in one
   go; the merge marks any loaded instances deleted. */
- (@action)deleteShown:(id)sender
{
    var shown = [[employees arrangedObjects] count];

    if (shown == 0)
        return;

    var alert = [[CPAlert alloc] init];

    [alert setMessageText:[CPString stringWithFormat:@"Delete the %d shown employees?", shown]];
    [alert setInformativeText:@"A batch delete removes them from the store directly; this cannot be undone."];
    [alert addButtonWithTitle:@"Delete"];
    [alert addButtonWithTitle:@"Cancel"];

    /* an alert, too, answers later */
    [alert runModalWithDidEndBlock:function(/* CPAlert */ anAlert, /* int */ returnCode)
    {
        if (returnCode === 0)
            [self deleteShownConfirmed];
    }];
}

- (void)deleteShownConfirmed
{
    var result = [self executeBatchRequest:[SBEmployee batchDeleteRequestForEmployeesMatching:[self shownPredicate]] named:@"delete"];

    if (result == nil)
        return;

    [searchField setStringValue:@""];
    [employees setFilterPredicate:nil];
    [self mergeObjectIDs:[result result] forKey:CPDeletedObjectsKey];
    [statusField setStringValue:[CPString stringWithFormat:@"Batch delete removed %d employees.", [[result result] count]]];
}

/* ---- the chart, by asynchronous fetch -------------------------------- */

- (@action)refreshChart:(id)sender
{
    [self reloadChart];
}

/* This is where an asynchronous fetch earns its keep: the chart wants
   every (department, salary) pair, which on a big roster is the kind of
   fetch not to hold an event up with.  -executeRequest:error: returns at
   once, the fetch runs as its own event on the viewContext's queue, and
   the completion block has SBEmployee sum the rows up and redraws.
   Dictionary results keep it to plain rows: no objects are registered
   just to draw. */
- (void)reloadChart
{
    var request = [[CPAsynchronousFetchRequest alloc] initWithFetchRequest:[SBEmployee fetchRequestForSalaries]
                                                           completionBlock:function(/* CPAsynchronousFetchResult */ result)
    {
        if ([result finalResult] == nil)
        {
            CPLog.error(@"Staffbook: chart fetch failed: %@", [result operationError]);
            return;
        }

        var summaries = [SBEmployee salarySummariesOfRows:[result finalResult]],
            bars = [],
            total = 0;

        for (var index = 0; index < summaries.length; index++)
        {
            var summary = summaries[index];

            total += [summary objectForKey:@"count"];
            bars.push(@{ @"label": [summary objectForKey:@"department"], @"value": [summary objectForKey:@"averageSalary"], @"detail": [summary objectForKey:@"count"] + @"" });
        }

        [chartView setBars:bars];
        [statusField setStringValue:[CPString stringWithFormat:@"%d employees. Average salary by department:", total]];
    }];

    var error = nil;

    if ([[self viewContext] executeRequest:request error:@ref(error)] == nil)
        CPLog.error(@"Staffbook: could not start the chart fetch: %@", error);
}

@end
