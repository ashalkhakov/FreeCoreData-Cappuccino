/*
 * EDContractor+Directory.j
 * Employee Directory, a sample of FreeCoreData for Cappuccino
 */

@import "EDContractor+CoreDataProperties.j"
@import "EDPerson+Directory.j"

/* The second subentity of Person: a person an agency sent. */
@implementation EDContractor (Directory)

+ (EDContractor)newContractorWithFirstName:(CPString)firstName lastName:(CPString)lastName agency:(CPString)agency inContext:(CPManagedObjectContext)context
{
    var contractor = [CPEntityDescription insertNewObjectForEntityForName:@"Contractor" inManagedObjectContext:context];

    [contractor setFirstName:firstName];
    [contractor setLastName:lastName];
    [contractor setAgency:agency];

    return contractor;
}

@end
