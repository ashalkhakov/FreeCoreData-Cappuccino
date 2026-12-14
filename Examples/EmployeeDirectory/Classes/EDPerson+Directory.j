/*
 * EDPerson+Directory.j
 * Employee Directory, a sample of FreeCoreData for Cappuccino
 */

@import "EDPerson+CoreDataProperties.j"

/* What every person knows, employee or contractor: Person is abstract,
   and its subentities' classes inherit this. */
@implementation EDPerson (Directory)

/* Everyone there is, by last name: a fetch of the abstract entity
   answers the objects of its subentities. */
+ (CPArray)everyoneInContext:(CPManagedObjectContext)context
{
    var request = [EDPerson fetchRequest];

    [request setSortDescriptors:[[CPSortDescriptor sortDescriptorWithKey:@"lastName" ascending:YES]]];

    return [context executeFetchRequest:request error:nil] || [];
}

/* The model's transient attribute: never written to the store, worked
   out of the two names that are.  -valueForKey: asks this method. */
- (CPString)fullName
{
    var first = [self firstName],
        last = [self lastName];

    if (first == nil)
        return last;

    if (last == nil)
        return first;

    return first + @" " + last;
}

/* A full name changes when either name does. */
+ (CPSet)keyPathsForValuesAffectingFullName
{
    return [CPSet setWithObjects:@"firstName", @"lastName"];
}

- (CPString)shortDescription
{
    return [self fullName] + @" (" + [[self entity] name] + @")";
}

@end
