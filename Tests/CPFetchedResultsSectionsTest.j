@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"

/* What FreeCoreData's suite for the fetched results controller
   (CPFetchedResultsControllerTest.j) does not ask: the sections' index
   titles, a section going, a controller told to stop, and a delegate
   that has only some of the methods.  Written here, not translated. */

@implementation SectionTitler : CPObject
{
    int changes @accessors;
}

- (CPString)controller:(CPFetchedResultsController)controller sectionIndexTitleForSectionName:(CPString)sectionName
{
    return [sectionName lowercaseString];
}

- (void)controllerDidChangeContent:(CPFetchedResultsController)controller
{
    changes = (changes || 0) + 1;
}

@end

@implementation SectionRecorder : CPObject
{
    CPMutableArray sectionChanges @accessors;
}

- (void)controller:(CPFetchedResultsController)controller didChangeSection:(id)sectionInfo atIndex:(int)sectionIndex forChangeType:(int)type
{
    if (sectionChanges == nil)
        sectionChanges = [];

    sectionChanges.push([[sectionInfo name], sectionIndex, type]);
}

@end

@implementation CPFetchedResultsSectionsTest : OJTestCase
{
    CPManagedObjectContext context;
}

- (void)setUp
{
    var name = [[CPAttributeDescription alloc] init],
        team = [[CPAttributeDescription alloc] init],
        floor = [[CPAttributeDescription alloc] init],
        employee = [[CPEntityDescription alloc] init],
        model = [[CPManagedObjectModel alloc] init];

    [name setName:@"name"];
    [name setAttributeType:CPStringAttributeType];
    [name setOptional:YES];
    [team setName:@"team"];
    [team setAttributeType:CPStringAttributeType];
    [team setOptional:YES];
    [floor setName:@"floor"];
    [floor setAttributeType:CPInteger32AttributeType];
    [floor setOptional:YES];
    [employee setName:@"Employee"];
    [employee setProperties:[name, team, floor]];
    [model setEntities:[employee]];

    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];

    [self assertNotNull:[coordinator addPersistentStoreWithType:CPInMemoryStoreType configuration:nil URL:nil options:nil error:nil]];

    context = [[CPManagedObjectContext alloc] init];
    [context setPersistentStoreCoordinator:coordinator];
}

- (CPManagedObject)employeeNamed:(CPString)name team:(CPString)team floor:(int)floor
{
    var employee = [CPEntityDescription insertNewObjectForEntityForName:@"Employee" inManagedObjectContext:context];

    [employee setValue:name forKey:@"name"];
    [employee setValue:team forKey:@"team"];
    [employee setValue:floor forKey:@"floor"];

    return employee;
}

- (CPFetchedResultsController)controllerSectionedBy:(CPString)keyPath delegate:(id)delegate
{
    [self assertTrue:[context save:nil]];

    var request = [CPFetchRequest fetchRequestWithEntityName:@"Employee"],
        descriptors = [];

    if (keyPath != nil)
        descriptors.push([CPSortDescriptor sortDescriptorWithKey:keyPath ascending:YES]);

    descriptors.push([CPSortDescriptor sortDescriptorWithKey:@"name" ascending:YES]);
    [request setSortDescriptors:descriptors];

    var controller = [[CPFetchedResultsController alloc] initWithFetchRequest:request managedObjectContext:context
        sectionNameKeyPath:keyPath cacheName:nil];

    [controller setDelegate:delegate];
    [self assertTrue:[controller performFetch:nil]];

    return controller;
}

- (void)testASectionsIndexTitleIsItsNamesFirstLetterInCapitals
{
    [self employeeNamed:@"Alice" team:@"engineering" floor:1];
    [self employeeNamed:@"Carol" team:@"sales" floor:2];
    [self employeeNamed:@"Dave" team:nil floor:2];

    var controller = [self controllerSectionedBy:@"team" delegate:nil];

    [self assert:[@"", @"E", @"S"] equals:[controller sectionIndexTitles]];
    [self assert:@"" equals:[[[controller sections] objectAtIndex:0] name]];
    [self assert:2 equals:[controller sectionForSectionIndexTitle:@"S" atIndex:2]];
    [self assert:2 equals:[controller sectionForSectionIndexTitle:@"S" atIndex:0]];
    [self assert:0 equals:[controller sectionForSectionIndexTitle:@"X" atIndex:1]];
}

- (void)testTheDelegateMayTitleTheSections
{
    [self employeeNamed:@"Alice" team:@"Engineering" floor:1];

    var controller = [self controllerSectionedBy:@"team" delegate:[[SectionTitler alloc] init]];

    [self assert:[@"engineering"] equals:[controller sectionIndexTitles]];
}

- (void)testWithoutAKeyPathThereIsOneSectionWithoutAName
{
    [self employeeNamed:@"Alice" team:@"Engineering" floor:1];
    [self employeeNamed:@"Bob" team:@"Sales" floor:1];

    var controller = [self controllerSectionedBy:nil delegate:nil],
        section = [[controller sections] objectAtIndex:0];

    [self assert:1 equals:[[controller sections] count]];
    [self assertNull:[section name]];
    [self assertNull:[section indexTitle]];
    [self assert:2 equals:[section numberOfObjects]];
    [self assert:[@""] equals:[controller sectionIndexTitles]];
}

- (void)testAValueThatIsNoStringNamesItsSectionByItsDescription
{
    [self employeeNamed:@"Alice" team:@"Engineering" floor:1];
    [self employeeNamed:@"Bob" team:@"Sales" floor:12];

    var controller = [self controllerSectionedBy:@"floor" delegate:nil];

    [self assert:[@"1", @"12"] equals:[[controller sections] valueForKey:@"name"]];
}

- (void)testASectionThatLosesItsLastObjectIsToldOfAsDeleted
{
    [self employeeNamed:@"Alice" team:@"Engineering" floor:1];

    var carol = [self employeeNamed:@"Carol" team:@"Sales" floor:2],
        recorder = [[SectionRecorder alloc] init],
        controller = [self controllerSectionedBy:@"team" delegate:recorder];

    [context deleteObject:carol];
    [context processPendingChanges];

    [self assert:[[@"Sales", 1, CPFetchedResultsChangeDelete]] equals:[recorder sectionChanges]];
    [self assert:1 equals:[[controller sections] count]];
}

- (void)testAnIndexPathWithoutASectionAndARowIsRefused
{
    [self employeeNamed:@"Alice" team:@"Engineering" floor:1];

    var controller = [self controllerSectionedBy:@"team" delegate:nil],
        raised = NO;

    try
    {
        [controller objectAtIndexPath:[CPIndexPath indexPathWithIndex:0]];
    }
    catch (anException)
    {
        raised = ([anException name] === CPInvalidArgumentException);
    }

    [self assertTrue:raised];
}

- (void)testAControllerToldToStopNoLongerFollowsItsContext
{
    [self employeeNamed:@"Alice" team:@"Engineering" floor:1];

    var titler = [[SectionTitler alloc] init],
        controller = [self controllerSectionedBy:@"team" delegate:titler];

    [self employeeNamed:@"Bob" team:@"Engineering" floor:1];
    [context processPendingChanges];
    [self assert:1 equals:[titler changes]];
    [self assert:2 equals:[[controller fetchedObjects] count]];

    [controller stopObserving];
    [self employeeNamed:@"Carol" team:@"Engineering" floor:1];
    [context processPendingChanges];
    [self assert:1 equals:[titler changes]];
    [self assert:2 equals:[[controller fetchedObjects] count]];

    [self assertTrue:[controller performFetch:nil]];
    [self assert:3 equals:[[controller fetchedObjects] count]];
}

@end
