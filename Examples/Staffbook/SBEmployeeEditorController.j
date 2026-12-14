/*
 * SBEmployeeEditorController.j
 * Staffbook, a sample of FreeCoreData for Cappuccino
 *
 * The editor is an application transaction, built on a parent/child
 * context pair: everything in the panel - the employee's fields AND any
 * reviews added or removed underneath it - happens in a child context
 * whose parent is the viewContext.  Save pushes the whole edit up in one
 * child save and to the store in one parent save; Cancel throws the child
 * away and the viewContext never learns any of it happened.
 *
 * The bindings live in EmployeeEditor.xib: the fields bind to the object
 * controller's selection, the reviews table to an array controller with
 * the Review entity whose context is bound to this object's - the child.
 * Code only puts the child context's employee into the object controller
 * and tells the reviews' controller whose reviews to fetch - from there
 * every keystroke edits the transaction, with no copy-in/copy-out at all.
 */

@import <Foundation/Foundation.j>
@import <AppKit/AppKit.j>
@import <CoreData/CoreData.j>
@import <CoreData/CoreDataAppKit.j>

@import "Classes/SBEmployee+Staffbook.j"
@import "SBValueTransformers.j"

@implementation SBEmployeeEditorController : CPWindowController
{
    @outlet CPObjectController  employeeController;
    @outlet CPArrayController   reviewsController;
    @outlet CPTextField         nameField;
    @outlet CPComboBox          departmentBox;
    @outlet CPTextField         salaryField;

    /* Both pickers are bound: the hire date through the object
       controller's selection.hireDate, the review date through the
       reviews array controller's selection.date, following the table's
       selection. */
    @outlet CPDatePicker        hireDatePicker;
    @outlet CPDatePicker        reviewDatePicker;
    @outlet CPTableView         reviewsTable;
    @outlet CPButton            addReviewButton;
    @outlet CPButton            removeReviewButton;
    @outlet CPButton            saveButton;
    @outlet CPButton            cancelButton;

    CPManagedObjectContext      _parentContext;
    CPManagedObjectContext      _childContext;
    CPManagedObjectID           _employeeID;
    SBEmployee                  _employee;          /* lives in _childContext */
    Function                    _completionHandler;
}

/* employeeID nil means "add": the child context inserts the employee, and
   nothing exists anywhere until Save. */
- (id)initWithParentContext:(CPManagedObjectContext)parentContext employeeID:(CPManagedObjectID)employeeID
{
    if (self = [super initWithWindowCibName:@"EmployeeEditor"])
    {
        _parentContext = parentContext;
        _employeeID = employeeID;

        /* The transaction: a main-queue child of the viewContext.  Its
           saves land in the parent as pending changes; only the parent's
           own save touches the store.  It is there before the cib is
           loaded, whose reviews' controller is bound to it. */
        _childContext = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
        [_childContext setParentContext:_parentContext];

        if (_employeeID != nil)
            _employee = [_childContext objectWithID:_employeeID];
        else
            _employee = [SBEmployee newEmployeeInContext:_childContext];
    }

    return self;
}

/* What the cib binds the reviews controller's context to. */
- (CPManagedObjectContext)managedObjectContext
{
    return _childContext;
}

- (void)windowDidLoad
{
    [super windowDidLoad];

    [[self window] setTitle:(_employeeID != nil) ? @"Edit Employee" : @"New Employee"];

    [departmentBox removeAllItems];
    [departmentBox addItemsWithObjectValues:[SBEmployee departments]];

    /* The bindings and the formatters live in the XIB; the code's whole
       job is to point the object controller at the child context's
       employee and the reviews' controller at that employee's reviews.
       From here on every keystroke edits the transaction, never the
       viewContext. */
    [employeeController setContent:_employee];

    [reviewsController setSortDescriptors:[SBReview sortDescriptors]];
    [reviewsController setFetchPredicate:[SBReview predicateForReviewsOfEmployee:_employee]];

    [[CPNotificationCenter defaultCenter] addObserver:self selector:@selector(controlTextDidEndEditing:) name:CPControlTextDidEndEditingNotification object:nil];
}

/* CAPPUCCINO: the Return that ends the editing of a table's cell is then
   taken by the window for its default button's key as well, and would
   save the transaction: a cell of the reviews' table that has ended its
   editing says the key is spent. */
- (void)controlTextDidEndEditing:(CPNotification)aNotification
{
    if ([[aNotification object] isDescendantOf:reviewsTable])
        [[self window] disableKeyEquivalentForDefaultButton];
}

/* The picker's value binding has already written the new date into the
   selected review by the time the action is sent; what is left is
   keeping the list in date order. */
- (@action)reviewDateChanged:(id)sender
{
    [reviewsController rearrangeObjects];
}

/* Shows the panel modally.  A browser's modal window does not hold up
   the code that opened it, so the answer comes later: the handler is
   called with YES when the transaction was saved. */
- (void)runModalWithCompletionHandler:(Function /* (BOOL saved) */)handler
{
    _completionHandler = handler;
    [CPApp runModalForWindow:[self window]];
}

- (void)endModalSaved:(BOOL)saved
{
    var handler = _completionHandler;

    _completionHandler = nil;
    [[CPNotificationCenter defaultCenter] removeObserver:self name:CPControlTextDidEndEditingNotification object:nil];
    [CPApp stopModal];
    [[self window] orderOut:self];

    if (handler)
        handler(saved);
}

/* The employee makes its review; the reviews' controller takes it in
   when the child context tells of it. */
- (@action)addReview:(id)sender
{
    var review = [_employee addReview];

    [_childContext processPendingChanges];
    [reviewsController setSelectedObjects:[review]];
}

/* The controller's remove: deletes the selected review from the child
   context, which takes it out of the employee's reviews. */
- (@action)removeReview:(id)sender
{
    [reviewsController remove:sender];
}

- (@action)save:(id)sender
{
    /* Commit pending field editing so the last keystroke is in the
       transaction before it is pushed. */
    [[self window] makeFirstResponder:nil];
    [employeeController commitEditing];
    [reviewsController commitEditing];

    if (![_employee hasName])
    {
        var alert = [[CPAlert alloc] init];

        [alert setMessageText:@"An employee needs a name."];
        [alert runModal];

        return;
    }

    /* The application transaction commits: one child save moves the
       employee and every review into the viewContext, one parent save
       writes it all to the store together. */
    var error = nil;

    if (![_childContext save:@ref(error)])
    {
        CPLog.error(@"Staffbook: child save failed: %@", error);
        [self endModalSaved:NO];
        return;
    }

    if (![_parentContext save:@ref(error)])
    {
        CPLog.error(@"Staffbook: parent save failed: %@", error);
        [self endModalSaved:NO];
        return;
    }

    [self endModalSaved:YES];
}

- (@action)cancel:(id)sender
{
    /* Nothing to undo anywhere: the child context simply goes away. */
    [self endModalSaved:NO];
}

@end
