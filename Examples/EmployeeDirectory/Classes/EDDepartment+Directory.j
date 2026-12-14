/*
 * EDDepartment+Directory.j
 * Employee Directory, a sample of FreeCoreData for Cappuccino
 */

@import "EDDepartment+CoreDataProperties.j"

@implementation EDDepartment (Directory)

+ (EDDepartment)newDepartmentNamed:(CPString)name inContext:(CPManagedObjectContext)context
{
    var department = [CPEntityDescription insertNewObjectForEntityForName:@"Department" inManagedObjectContext:context];

    [department setName:name];

    return department;
}

/* The department of that name, or nil. */
+ (EDDepartment)departmentNamed:(CPString)name inContext:(CPManagedObjectContext)context
{
    var request = [EDDepartment fetchRequest];

    [request setPredicate:[CPPredicate predicateWithFormat:@"name == %@", name]];

    return [[context executeFetchRequest:request error:nil] firstObject];
}

@end
