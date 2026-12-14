# Employee directory

FreeCoreData's `Examples/EmployeeDirectory`, translated: a small
application that uses the parts of Core Data that differ most between
implementations, here over the **IndexedDB store**:

* entity **inheritance** (an abstract `Person` with `Employee` and
  `Contractor` subentities)
* a **transient** property (`Person.fullName`, worked out by the class,
  never written to the store, and read through plain `-valueForKey:`)
* **validation** (mandatory attributes, the model's validation predicate
  on `Employee.salary` and the class's own `-validateSalary:error:`)
* **to-one** (`Employee.department`), **to-many**
  (`Department.employees`) and **many-to-many** (`Employee.projects` ⟷
  `Project.members`) relationships
* `CPFetchedResultsController`: sections, index paths and a delegate

![The employee directory in a browser](../../docs/images/employee-directory.png)

The window shows the employees, grouped into their departments' sections
by the fetched results controller, beside a log of every callback its
delegate gets, and a button a scenario (the Directory menu has them too):

| Button | Scenario |
| --- | --- |
| Add Employee | insert a new object, to-one relationship, an insertion told to the delegate |
| Move Department | reassign a to-one relationship, a move across sections; a section goes with its last employee and comes with its first |
| Give Raise | update an attribute, an update told to the delegate |
| Delete Employee | delete an object, a deletion told to the delegate |
| Validation Demo | rejected saves (a missing value and the predicate, then the custom validator), then an accepted one |
| Save | save the context to the IndexedDB store |
| Reload From Store | read the database again into a new store, coordinator and context, and fetch again: what was not saved is gone |
| List People | fetch the abstract `Person` entity (inheritance, the transient `fullName`) |
| List Projects | walk the many-to-many relationship |

Move Department, Give Raise and Delete Employee are of the employee
selected in the table.

```sh
Scripts/use-local-foundation.sh                  # once, from the repository's root
Examples/EmployeeDirectory/setup.sh              # builds the framework, fills Frameworks/
(cd Examples/EmployeeDirectory && python3 -m http.server 8644)
```

and open <http://localhost:8644/>. It has to be served: a browser gives a
page opened from a file no IndexedDB and no requests.

What is where:

- `Resources/EmployeeDirectory.xcdatamodeld` is FreeCoreData's example's
  model, with each entity marked for class generation.
  `Resources/EmployeeDirectory.momd` is compiled from it (`momc --xml`),
  and `Classes/ED*+CoreData*.j` are generated from it
  (`momc --codegen --objj`);
  `MOMC=/path/to/momc Examples/EmployeeDirectory/setup.sh` makes both
  again. `Info.plist` names the model (`CPManagedObjectModels`), so the
  container finds it by its name.
- `Classes/ED*+Directory.j` are the application's own, the rules of the
  directory: a person's full name; how an employee is made and who is
  hired next, on what salary; what a raise is; which department an
  employee moves to; that a salary is a multiple of 100; that an employee
  who leaves, leaves the department and the projects too; the order and
  the sections employees are listed in; how a department or every person
  is found.
- `Resources/MainMenu.xib` is the window, the table and its columns (each
  one's identifier is the key it shows), the log, the buttons and the
  menu; the table's data source and delegate are connected there.
  `nib2cib` makes the `.cib` the application loads.
- `AppController.j` opens the store with a `CPPersistentContainer`, makes
  the fetched results controller with what `EDEmployee` says of its order
  and sections, flattens its sections into the table's rows (a section is
  a group row), logs what the delegate is told, and has an action a
  scenario, each of which asks the model's classes to do the work.

`check.js` presses every button in a Chromium without a window and says
what works: the table, the sections and the delegate's log, line for
line.

```sh
(cd Examples/EmployeeDirectory && python3 -m http.server 8644) &
node Examples/EmployeeDirectory/check.js
```

## What differs from the Objective-C example

- The user interface is a XIB, not built in code, and the sections are
  the table's group rows, not rows of text. The selected employee stays
  selected when the table is rebuilt.
- The store is IndexedDB's, through a container, where the original has
  the SQLite store and a coordinator of its own. `-save:` answers at
  once and the database is written after it: the line at the bottom
  right says when. Reload From Store answers later too, when the
  database has been read.
- As in the original the store is emptied when the application starts,
  so the scenarios can be repeated; Reload From Store is what shows that
  the database keeps what was saved.
- What the original's delegate does itself - inserting an employee field
  by field, choosing the other department, adding to a salary - is the
  model classes' here, and the generated accessors are used where the
  original has `-valueForKey:` (the transient `fullName` in the table is
  still read with `-valueForKey:`).
- An employee who leaves is taken out of the department and the projects
  before being deleted: the model's deletion rules are No Action, and
  the original leaves the deleted employee in those relationships.
- Projects are listed by name (the original's order is the store's).

A note on the log: the delegate is told only of the objects that
changed, as by Apple's controller. An employee who changes departments
is a move, and the employees who only shift up or down a row for it are
not told of; a raise is an update, logged with the index path the
employee keeps on both sides of the arrow (`1.0 -> 1.0`).
