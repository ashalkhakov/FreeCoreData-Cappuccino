/*
 * SBAppDelegate.j
 * Staffbook, a sample of FreeCoreData for Cappuccino
 *
 * Staffbook is a small employee roster whose entire point is to exercise
 * Core Data's modern API, one feature a place:
 *
 *   CPPersistentContainer      here, standing up the whole stack
 *   list + filter + sort       SBEmployeeWindowController: an array
 *                              controller with its entity, and bindings,
 *                              all in EmployeeWindow.xib
 *   parent/child contexts      SBEmployeeEditorController: the editor is a
 *                              child context saved into the viewContext in
 *                              one go (an application transaction)
 *   batch requests             the Employees menu and the window's buttons:
 *                              sample data by batch insert, department
 *                              moves by batch update, "delete shown" by
 *                              batch delete, each followed by
 *                              mergeChangesFromRemoteContextSave:
 *   asynchronous fetches       the department chart is drawn from a
 *                              CPAsynchronousFetchRequest's result
 *
 * It is the translation of FreeCoreData's Examples/Staffbook, file for
 * file.
 */

@import <Foundation/Foundation.j>
@import <AppKit/AppKit.j>
@import <CoreData/CoreData.j>
@import <CoreData/CoreDataAppKit.j>

@import "SBEmployeeWindowController.j"

@implementation SBAppDelegate : CPObject
{
    CPPersistentContainer       _container                  @accessors(getter=container);
    SBEmployeeWindowController  _employeeWindowController   @accessors(getter=employeeWindowController);
}

- (void)applicationDidFinishLaunching:(CPNotification)aNotification
{
    /* The whole stack in two calls: the container finds Staffbook.momd by
       the bundle's Info.plist (CPManagedObjectModels), makes the
       coordinator and the viewContext, and its default store is the
       browser's IndexedDB database coredata://stores/Staffbook.  That
       store is read before it is added, and IndexedDB answers later: the
       handler is where the application goes on. */
    _container = [CPPersistentContainer persistentContainerWithName:@"Staffbook"];

    [_container loadPersistentStoresWithCompletionHandler:function(/* CPPersistentStoreDescription */ description, /* CPError */ error)
    {
        if (error != nil)
        {
            var alert = [[CPAlert alloc] init];

            [alert setMessageText:@"Staffbook could not open its database."];
            [alert setInformativeText:[error localizedDescription]];
            [alert runModal];

            return;
        }

        _employeeWindowController = [[SBEmployeeWindowController alloc] initWithContainer:_container];
        [_employeeWindowController showWindow:self];
    }];
}

@end
