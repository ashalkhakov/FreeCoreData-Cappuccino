/*
 * EDEmployee+Directory.j
 * Employee Directory, a sample of FreeCoreData for Cappuccino
 */

@import "EDEmployee+CoreDataProperties.j"
@import "EDPerson+Directory.j"
@import "EDDepartment+Directory.j"
@import "EDProject+Directory.j"

/* Who joins next, in turn. */
var EDEmployeeHires = [[@"Frank", @"Fisher"], [@"Grace", @"Green"], [@"Henry", @"Hill"],
                       [@"Irene", @"Irwin"], [@"Jack", @"Jones"], [@"Karen", @"Kent"]];

EDEmployeeStartingSalary = 3900;
EDEmployeeRaise = 100;

/* What an employee knows, decides and does: the rules of the directory
   are here, not in the application's controller. */
@implementation EDEmployee (Directory)

/* A department may be nil: an employee can be between departments. */
+ (EDEmployee)newEmployeeWithFirstName:(CPString)firstName lastName:(CPString)lastName salary:(CPNumber)salary department:(EDDepartment)department inContext:(CPManagedObjectContext)context
{
    var employee = [CPEntityDescription insertNewObjectForEntityForName:@"Employee" inManagedObjectContext:context];

    [employee setFirstName:firstName];
    [employee setLastName:lastName];
    [employee setSalary:salary];
    [employee setDepartment:department];

    return employee;
}

/* The employee who joins a department as the number-th to be hired
   (from 1): the names come round again after the sixth, with the number
   beside the last name, and everyone starts on the same salary. */
+ (EDEmployee)newHire:(int)number inDepartment:(EDDepartment)department
{
    var names = EDEmployeeHires[(number - 1) % EDEmployeeHires.length],
        lastName = names[1] + (number > EDEmployeeHires.length ? @" " + number : @"");

    return [self newEmployeeWithFirstName:names[0] lastName:lastName salary:EDEmployeeStartingSalary department:department inContext:[department managedObjectContext]];
}

/* The directory lists employees by department, then by last name, a
   section a department: what a fetched results controller is made
   with. */
+ (CPString)sectionNameKeyPath
{
    return @"department.name";
}

+ (CPFetchRequest)fetchRequestByDepartment
{
    var request = [EDEmployee fetchRequest];

    [request setSortDescriptors:[[CPSortDescriptor sortDescriptorWithKey:[self sectionNameKeyPath] ascending:YES],
                                 [CPSortDescriptor sortDescriptorWithKey:@"lastName" ascending:YES]]];

    return request;
}

/* The model says a salary is there and is not negative (its validation
   predicate).  This adds the rule a model cannot say: Core Data asks a
   -validate<Key>:error: method of the class after the model's rules. */
- (BOOL)validateSalary:(@ref)value error:(@ref)error
{
    var salary = @deref(value);

    if (salary == nil)
        return YES;

    if ([salary intValue] % 100 !== 0)
    {
        if (error)
            @deref(error) = [CPError errorWithDomain:CPCocoaErrorDomain
                                                code:CPManagedObjectValidationError
                                            userInfo:@{ CPLocalizedDescriptionKey: @"salaries must be a multiple of 100" }];

        return NO;
    }

    return YES;
}

- (void)giveRaise
{
    [self setSalary:[[self salary] intValue] + EDEmployeeRaise];
}

/* The department an employee moves to: Sales from Engineering,
   Engineering from anywhere else. */
- (EDDepartment)departmentToMoveTo
{
    var name = [[[self department] name] isEqualToString:@"Engineering"] ? @"Sales" : @"Engineering";

    return [EDDepartment departmentNamed:name inContext:[self managedObjectContext]];
}

/* The to-one relationship is set; the departments' to-many ones follow,
   being its inverse. */
- (void)moveToDepartment:(EDDepartment)department
{
    [self setDepartment:department];
}

- (void)joinProject:(EDProject)project
{
    [[self mutableSetValueForKey:@"projects"] addObject:project];
}

/* An employee may always leave, and leaves the department and the
   projects too: the model's deletion rules are No Action, so nothing
   else would take a deleted employee out of their relationships. */
- (void)leave
{
    [self setDepartment:nil];
    [self setProjects:[CPSet set]];
    [[self managedObjectContext] deleteObject:self];
}

/* The projects' names, in order: the many-to-many relationship, walked
   from this end.  (A relationship nothing was ever put in is nil until
   it is saved, as in FreeCoreData.) */
- (CPString)projectsDescription
{
    var names = [([[self projects] allObjects] || []) valueForKey:@"name"];

    return [[names sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@", "];
}

@end
