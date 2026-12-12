@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"

// Translated from FreeCoreData's Tests/NSFetchedResultsControllerTests.m (CPFetchedResultsControllerTest).
/* CPFetchedResultsControllerTests - tests for the fetched results
   controller.  They are written against Apple's documented behavior so they
   run identically against Apple's CoreData on macOS and against the
   GNUstep port. */


/* Index paths of a fetched results controller carry the section at
   position 0 and the row inside the section at position 1. */
function IndexPathForRowInSection(row, section)
{
    var indexes = [section, row];

    return [CPIndexPath indexPathWithIndexes:indexes length:2];
}


@implementation FetchedResultsRecorder : CPObject
{
    CPMutableArray objectChanges @accessors;
    CPMutableArray sectionChanges @accessors;
    CPUInteger willChangeCount @accessors;
    CPUInteger didChangeCount @accessors;
}

- (instancetype)init
{
    if ((self = [super init]) != nil) {
        objectChanges = [CPMutableArray array];
        sectionChanges = [CPMutableArray array];
    }
    return self;
}

- (void)controllerWillChangeContent:controller
{
    [self setWillChangeCount:[self willChangeCount] + 1];
}

- (void)controllerDidChangeContent:controller
{
    [self setDidChangeCount:[self didChangeCount] + 1];
}

- (void)controller:controller
   didChangeObject:anObject
       atIndexPath:indexPath
     forChangeType:type
      newIndexPath:newIndexPath
{
    var change = [CPMutableDictionary dictionary];

    [change setObject:anObject forKey:@"object"];
    [change setObject:[CPNumber numberWithUnsignedInteger:type] forKey:@"type"];
    if (indexPath != nil)
        [change setObject:indexPath forKey:@"indexPath"];
    if (newIndexPath != nil)
        [change setObject:newIndexPath forKey:@"newIndexPath"];

    [[self objectChanges] addObject:change];
}

- (void)controller:controller
  didChangeSection:(id <CPFetchedResultsSectionInfo>)sectionInfo
           atIndex:sectionIndex
     forChangeType:type
{
    var change = [CPMutableDictionary dictionary];

    [change setObject:[sectionInfo name] forKey:@"name"];
    [change setObject:[CPNumber numberWithUnsignedInteger:type] forKey:@"type"];
    [change setObject:[CPNumber numberWithUnsignedInteger:sectionIndex] forKey:@"index"];

    [[self sectionChanges] addObject:change];
}

- objectChangesOfType:type
{
    var result = [CPMutableArray array];

    for (var change of CDEach([self objectChanges]))
        if ([[change objectForKey:@"type"] unsignedIntegerValue] == type)
            [result addObject:change];

    return result;
}

@end


@implementation CPFetchedResultsControllerTest : OJTestCase
{
    CPManagedObjectModel model @accessors;
    CPPersistentStoreCoordinator psc @accessors;
    CPManagedObjectContext ctx @accessors;
    FetchedResultsRecorder recorder @accessors;
}

- employeeModel
{
    var name = [[CPAttributeDescription alloc] init];
    [name setName:@"name"];
    [name setAttributeType:CPStringAttributeType];
    [name setOptional:YES];

    var team = [[CPAttributeDescription alloc] init];
    [team setName:@"team"];
    [team setAttributeType:CPStringAttributeType];
    [team setOptional:YES];

    var salary = [[CPAttributeDescription alloc] init];
    [salary setName:@"salary"];
    [salary setAttributeType:CPInteger32AttributeType];
    [salary setOptional:YES];

    var employee = [[CPEntityDescription alloc] init];
    [employee setName:@"Employee"];
    [employee setManagedObjectClassName:@"CPManagedObject"];
    [employee setProperties:[CPArray arrayWithObjects:name, team, salary, nil]];

    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:[CPArray arrayWithObject:employee]];

    return model;
}

- (void)setUp
{
    [self setModel:[self employeeModel]];
    [self setPsc:[[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:[self model]]];

    var error = nil;
    [self assertNotNull:[[self psc] addPersistentStoreWithType:CPInMemoryStoreType
                              configuration:nil URL:nil options:nil error:@ref(error)]];

    [self setCtx:[[CPManagedObjectContext alloc] init]];
    [[self ctx] setPersistentStoreCoordinator:[self psc]];
    [self setRecorder:[[FetchedResultsRecorder alloc] init]];
}

- (void)tearDown
{
    [self setRecorder:nil];
    [self setCtx:nil];
    [self setPsc:nil];
    [self setModel:nil];
}

- insertEmployeeNamed:name
                                    team:team
                                  salary:salary
{
    var employee =
        [CPEntityDescription insertNewObjectForEntityForName:@"Employee"
                             inManagedObjectContext:[self ctx]];

    [employee setValue:name forKey:@"name"];
    [employee setValue:team forKey:@"team"];
    [employee setValue:[CPNumber numberWithInt:salary] forKey:@"salary"];

    return employee;
}

- controllerWithSections:sections
                                             predicate:predicate
{
/* The fixture objects have to be saved before the controller starts
   tracking them.  An object which is still pending insertion stays in the
   inserted objects of the context when it is modified, so a later change to
   it is not reported as an update and the controller does not see it. */
    var saveError = nil;
    [self assertTrue:[[self ctx] save:@ref(saveError)]];

    var request = [[CPFetchRequest alloc] init];

    [request setEntity:[CPEntityDescription entityForName:@"Employee"
                                            inManagedObjectContext:[self ctx]]];
    [request setPredicate:predicate];

    var sortDescriptors = [CPMutableArray array];

    if (sections)
        [sortDescriptors addObject:
            [[CPSortDescriptor alloc] initWithKey:@"team" ascending:YES]];
    [sortDescriptors addObject:
        [[CPSortDescriptor alloc] initWithKey:@"name" ascending:YES]];
    [request setSortDescriptors:sortDescriptors];

    var controller =
        [[CPFetchedResultsController alloc] initWithFetchRequest:request
                                            managedObjectContext:[self ctx]
                                            sectionNameKeyPath:sections ? @"team" : nil
                                            cacheName:nil];

    [controller setDelegate:[self recorder]];

    var error = nil;
    [self assertTrue:[controller performFetch:@ref(error)]];

    return controller;
}

- (void)testPerformFetchReturnsSortedObjects
{
    [self insertEmployeeNamed:@"Carol" team:@"Sales" salary:3];
    [self insertEmployeeNamed:@"Alice" team:@"Engineering" salary:1];
    [self insertEmployeeNamed:@"Bob" team:@"Engineering" salary:2];

    var controller = [self controllerWithSections:NO predicate:nil];

    [self assert:3 equals:[[controller fetchedObjects] count]];
    [self assert:@"Alice" equals:[[[controller fetchedObjects] objectAtIndex:0] valueForKey:@"name"]];
    [self assert:@"Carol" equals:[[[controller fetchedObjects] objectAtIndex:2] valueForKey:@"name"]];
    [self assert:1 equals:[[controller sections] count]];
}

- (void)testSectionsAreBuiltFromTheSectionNameKeyPath
{
    [self insertEmployeeNamed:@"Carol" team:@"Sales" salary:3];
    [self insertEmployeeNamed:@"Alice" team:@"Engineering" salary:1];
    [self insertEmployeeNamed:@"Bob" team:@"Engineering" salary:2];

    var controller = [self controllerWithSections:YES predicate:nil];

    [self assert:2 equals:[[controller sections] count]];

    var engineering = [[controller sections] objectAtIndex:0];
    var sales = [[controller sections] objectAtIndex:1];

    [self assert:@"Engineering" equals:[engineering name]];
    [self assert:2 equals:[engineering numberOfObjects]];
    [self assert:@"Sales" equals:[sales name]];
    [self assert:1 equals:[sales numberOfObjects]];
}

- (void)testIndexPathRoundTrip
{
    [self insertEmployeeNamed:@"Alice" team:@"Engineering" salary:1];
    var carol = [self insertEmployeeNamed:@"Carol" team:@"Sales" salary:3];

    var controller = [self controllerWithSections:YES predicate:nil];
    var indexPath = [controller indexPathForObject:carol];

    [self assertNotNull:indexPath];
    [self assert:IndexPathForRowInSection(0, 1) equals:indexPath];
    [self assert:carol equals:[controller objectAtIndexPath:indexPath]];
}

- (void)testInsertIsReportedToTheDelegate
{
    [self insertEmployeeNamed:@"Alice" team:@"Engineering" salary:1];

    var controller = [self controllerWithSections:YES predicate:nil];

    [self insertEmployeeNamed:@"Bob" team:@"Engineering" salary:2];
    [[self ctx] processPendingChanges];

    [self assert:1 equals:[[self recorder] willChangeCount]];
    [self assert:1 equals:[[self recorder] didChangeCount]];

    var inserts = [[self recorder] objectChangesOfType:CPFetchedResultsChangeInsert];
    [self assert:1 equals:[inserts count]];
    [self assert:IndexPathForRowInSection(1, 0) equals:[[inserts objectAtIndex:0] objectForKey:@"newIndexPath"]];
    [self assert:2 equals:[[controller fetchedObjects] count]];
}

- (void)testInsertOfANewSectionIsReportedToTheDelegate
{
    [self insertEmployeeNamed:@"Alice" team:@"Engineering" salary:1];

    var controller = [self controllerWithSections:YES predicate:nil];

    [self insertEmployeeNamed:@"Carol" team:@"Sales" salary:3];
    [[self ctx] processPendingChanges];

    [self assert:1 equals:[[[self recorder] sectionChanges] count]];

    var change = [[[self recorder] sectionChanges] objectAtIndex:0];
    [self assert:@"Sales" equals:[change objectForKey:@"name"]];
    [self assert:CPFetchedResultsChangeInsert equals:[[change objectForKey:@"type"] unsignedIntegerValue]];
    [self assert:1 equals:[[change objectForKey:@"index"] unsignedIntegerValue]];
    [self assert:2 equals:[[controller sections] count]];
}

- (void)testDeleteIsReportedToTheDelegate
{
    [self insertEmployeeNamed:@"Alice" team:@"Engineering" salary:1];
    var bob = [self insertEmployeeNamed:@"Bob" team:@"Engineering" salary:2];

    var controller = [self controllerWithSections:YES predicate:nil];

    [[self ctx] deleteObject:bob];
    [[self ctx] processPendingChanges];

    var deletes = [[self recorder] objectChangesOfType:CPFetchedResultsChangeDelete];
    [self assert:1 equals:[deletes count]];
    [self assert:IndexPathForRowInSection(1, 0) equals:[[deletes objectAtIndex:0] objectForKey:@"indexPath"]];
    [self assert:1 equals:[[controller fetchedObjects] count]];
}

- (void)testUpdateIsReportedToTheDelegate
{
    var alice = [self insertEmployeeNamed:@"Alice" team:@"Engineering" salary:1];

    var controller = [self controllerWithSections:YES predicate:nil];

    [alice setValue:[CPNumber numberWithInt:42] forKey:@"salary"];
    [[self ctx] processPendingChanges];

    var updates = [[self recorder] objectChangesOfType:CPFetchedResultsChangeUpdate];
    [self assert:1 equals:[updates count]];
    [self assert:IndexPathForRowInSection(0, 0) equals:[[updates objectAtIndex:0] objectForKey:@"indexPath"]];
    [self assert:1 equals:[[controller fetchedObjects] count]];
}

- (void)testChangingTheSectionMovesTheObject
{
    [self insertEmployeeNamed:@"Alice" team:@"Engineering" salary:1];
    var bob = [self insertEmployeeNamed:@"Bob" team:@"Engineering" salary:2];

    var controller = [self controllerWithSections:YES predicate:nil];

    [bob setValue:@"Sales" forKey:@"team"];
    [[self ctx] processPendingChanges];

    [self assert:2 equals:[[controller sections] count]];
    [self assert:IndexPathForRowInSection(0, 1) equals:[controller indexPathForObject:bob]];

    var moves = [[self recorder] objectChangesOfType:CPFetchedResultsChangeMove];
    [self assert:1 equals:[moves count]];
    [self assert:IndexPathForRowInSection(1, 0) equals:[[moves objectAtIndex:0] objectForKey:@"indexPath"]];
    [self assert:IndexPathForRowInSection(0, 1) equals:[[moves objectAtIndex:0] objectForKey:@"newIndexPath"]];
}

- (void)testObjectNoLongerMatchingThePredicateIsRemoved
{
    var alice = [self insertEmployeeNamed:@"Alice" team:@"Engineering" salary:10];
    [self insertEmployeeNamed:@"Bob" team:@"Engineering" salary:20];

    var controller =
        [self controllerWithSections:NO
              predicate:[CPPredicate predicateWithFormat:@"salary > 5"]];

    [self assert:2 equals:[[controller fetchedObjects] count]];

    [alice setValue:[CPNumber numberWithInt:1] forKey:@"salary"];
    [[self ctx] processPendingChanges];

    [self assert:1 equals:[[controller fetchedObjects] count]];
    [self assert:1 equals:[[[self recorder] objectChangesOfType:CPFetchedResultsChangeDelete] count]];
    [self assertNull:[controller indexPathForObject:alice]];
}

- (void)testObjectStartingToMatchThePredicateIsInserted
{
    var alice = [self insertEmployeeNamed:@"Alice" team:@"Engineering" salary:1];
    [self insertEmployeeNamed:@"Bob" team:@"Engineering" salary:20];

    var controller =
        [self controllerWithSections:NO
              predicate:[CPPredicate predicateWithFormat:@"salary > 5"]];

    [self assert:1 equals:[[controller fetchedObjects] count]];

    [alice setValue:[CPNumber numberWithInt:30] forKey:@"salary"];
    [[self ctx] processPendingChanges];

    [self assert:2 equals:[[controller fetchedObjects] count]];
    [self assert:1 equals:[[[self recorder] objectChangesOfType:CPFetchedResultsChangeInsert] count]];
    [self assert:IndexPathForRowInSection(0, 0) equals:[controller indexPathForObject:alice]];
}

- (void)testUnrelatedChangesDoNotNotifyTheDelegate
{
    [self insertEmployeeNamed:@"Alice" team:@"Engineering" salary:1];

    var controller =
        [self controllerWithSections:NO
              predicate:[CPPredicate predicateWithFormat:@"team == %@", @"Engineering"]];

    [self assert:1 equals:[[controller fetchedObjects] count]];

    [self insertEmployeeNamed:@"Carol" team:@"Sales" salary:3];
    [[self ctx] processPendingChanges];

    [self assert:0 equals:([[self recorder] willChangeCount]) || 0];
    [self assert:0 equals:([[self recorder] didChangeCount]) || 0];
    [self assert:1 equals:[[controller fetchedObjects] count]];
}


/* A rollback is followed, as on Apple: what was inserted since the save
   goes, what was deleted comes back, and what was changed is back in its
   saved place. */
- (void)testARollbackIsFollowed
{
    var bob = [self insertEmployeeNamed:@"Bob" team:@"A" salary:1];
    [self insertEmployeeNamed:@"Cat" team:@"A" salary:1];
    var dan = [self insertEmployeeNamed:@"Dan" team:@"A" salary:1];
    var controller = [self controllerWithSections:NO predicate:nil];

    [bob setValue:@"Zed" forKey:@"name"];
    [[self ctx] deleteObject:dan];
    [self insertEmployeeNamed:@"Ann" team:@"A" salary:1];
    [[self ctx] processPendingChanges];
    [self assert:(@[ @"Ann", @"Cat", @"Zed" ]) equals:[[controller fetchedObjects] valueForKey:@"name"]];

    [[self ctx] rollback];
    [[self ctx] processPendingChanges];
    [self assert:(@[ @"Bob", @"Cat", @"Dan" ]) equals:[[controller fetchedObjects] valueForKey:@"name"]];
}
@end
