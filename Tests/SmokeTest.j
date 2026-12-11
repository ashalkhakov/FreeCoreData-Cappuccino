@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>
@import "../CoreData/CoreData.j"

@implementation SmokeTest : OJTestCase

- (void)testRoundTrip
{
    try { [self body]; } catch (e) { console.log(e.stack || e); throw e; }
}

- (void)body
{
    var model = [[CPManagedObjectModel alloc] init],
        person = [[CPEntityDescription alloc] init],
        team = [[CPEntityDescription alloc] init],
        name = [[CPAttributeDescription alloc] init],
        tname = [[CPAttributeDescription alloc] init],
        members = [[CPRelationshipDescription alloc] init],
        memberOf = [[CPRelationshipDescription alloc] init];

    [person setName:@"Person"]; [team setName:@"Team"];
    [name setName:@"name"]; [name setAttributeType:CPStringAttributeType]; [name setOptional:YES];
    [tname setName:@"name"]; [tname setAttributeType:CPStringAttributeType]; [tname setOptional:YES];
    [members setName:@"members"]; [members setDestinationEntity:person]; [members setInverseRelationship:memberOf]; [members setMaxCount:0]; [members setOptional:YES];
    [memberOf setName:@"team"]; [memberOf setDestinationEntity:team]; [memberOf setInverseRelationship:members]; [memberOf setMaxCount:1]; [memberOf setOptional:YES];
    [person setProperties:[name, memberOf]];
    [team setProperties:[tname, members]];
    [model setEntities:[person, team]];

    var psc = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model],
        error = nil;

    [self assertNotNull:[psc addPersistentStoreWithType:CPInMemoryStoreType configuration:nil URL:nil options:nil error:@ref(error)]];

    var context = [[CPManagedObjectContext alloc] init];
    [context setPersistentStoreCoordinator:psc];

    var t = [CPEntityDescription insertNewObjectForEntityForName:@"Team" inManagedObjectContext:context],
        p = [CPEntityDescription insertNewObjectForEntityForName:@"Person" inManagedObjectContext:context];

    [t setValue:@"Ops" forKey:@"name"];
    [p setValue:@"Ann" forKey:@"name"];
    [p setValue:t forKey:@"team"];
    [self assert:1 equals:[[t valueForKey:@"members"] count]];
    [self assertTrue:[context save:@ref(error)] message:[error description]];
    [self assertFalse:[[p objectID] isTemporaryID]];
    [self assertFalse:[context hasChanges]];

    var other = [[CPManagedObjectContext alloc] init];
    [other setPersistentStoreCoordinator:psc];

    var request = [CPFetchRequest fetchRequestWithEntityName:@"Person"];
    [request setPredicate:[CPPredicate predicateWithFormat:@"team.name == %@", @"Ops"]];

    var found = [other executeFetchRequest:request error:@ref(error)];
    [self assert:1 equals:[found count]];
    [self assert:@"Ann" equals:[found[0] valueForKey:@"name"]];
    [self assert:@"Ops" equals:[[found[0] valueForKey:@"team"] valueForKey:@"name"]];

    [other deleteObject:[found[0] valueForKey:@"team"]];
    [self assertTrue:[other save:@ref(error)] message:[error description]];
    [self assert:0 equals:[other countForFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Team"] error:nil]];
    [self assertNull:[found[0] valueForKey:@"team"]];
}

@end
