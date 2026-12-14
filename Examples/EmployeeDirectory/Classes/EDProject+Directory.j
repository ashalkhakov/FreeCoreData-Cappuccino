/*
 * EDProject+Directory.j
 * Employee Directory, a sample of FreeCoreData for Cappuccino
 */

@import "EDProject+CoreDataProperties.j"
@import "EDPerson+Directory.j"

@implementation EDProject (Directory)

+ (EDProject)newProjectNamed:(CPString)name inContext:(CPManagedObjectContext)context
{
    var project = [CPEntityDescription insertNewObjectForEntityForName:@"Project" inManagedObjectContext:context];

    [project setName:name];

    return project;
}

/* Every project, by name. */
+ (CPArray)projectsInContext:(CPManagedObjectContext)context
{
    var request = [EDProject fetchRequest];

    [request setSortDescriptors:[[CPSortDescriptor sortDescriptorWithKey:@"name" ascending:YES]]];

    return [context executeFetchRequest:request error:nil] || [];
}

/* Who works on it, by name: the many-to-many relationship, walked from
   this end. */
- (CPString)membersDescription
{
    var names = [([[self members] allObjects] || []) valueForKey:@"fullName"];

    return [[names sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@", "];
}

@end
