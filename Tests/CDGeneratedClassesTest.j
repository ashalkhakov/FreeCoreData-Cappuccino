@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import <CoreData/CoreData.j>
@import "Fixtures/FCD/Classes/CGBAuthor+CoreDataProperties.j"
@import "Fixtures/FCD/Classes/CGBBook+CoreDataProperties.j"

/* The classes FreeCoreData's momc generates in Objective-J
   (momc --codegen --objj) are an application's: Tests/Fixtures/FCD/Classes
   is what it made of FreeCoreData's Tests/CodegenFixture.xcdatamodeld,
   and Tests/Fixtures/FCD/CodegenFixture.momd the model (momc --xml). */
@implementation CDGeneratedClassesTest : OJTestCase
{
    CPManagedObjectContext context;
}

- (void)setUp
{
    var model = [[CPManagedObjectModel alloc] initWithContentsOfURL:
            [CPURL URLWithString:@"file://" + encodeURI(process.cwd()) + @"/Tests/Fixtures/FCD/CodegenFixture.momd"]],
        coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];

    [coordinator addPersistentStoreWithType:CPInMemoryStoreType configuration:nil URL:nil options:nil error:nil];
    context = [[CPManagedObjectContext alloc] init];
    [context setPersistentStoreCoordinator:coordinator];
}

- (void)testAnEntitysObjectsAreOfTheGeneratedClass
{
    var author = [CPEntityDescription insertNewObjectForEntityForName:@"Author" inManagedObjectContext:context],
        book = [CPEntityDescription insertNewObjectForEntityForName:@"Book" inManagedObjectContext:context];

    [self assert:CGBAuthor equals:[author class]];
    [self assert:CGBBook equals:[book class]];
    [self assert:[CPManagedObject class] equals:[CGBAuthor superclass]];
}

- (void)testTheEntityGivesTheClassItsAccessors
{
    var author = [CPEntityDescription insertNewObjectForEntityForName:@"Author" inManagedObjectContext:context],
        book = [CPEntityDescription insertNewObjectForEntityForName:@"Book" inManagedObjectContext:context];

    [author setName:@"Ada"];
    [book setTitle:@"Engines"];
    [book setPages:120];
    [book setAuthor:author];

    [self assert:@"Ada" equals:[author name]];
    [self assert:120 equals:[book pages]];
    [self assertTrue:[[author books] containsObject:book] message:@"the inverse"];
    [self assert:@"ENGINES/120" equals:[book shelfMark] message:@"the project's own method, beside the generated ones"];

    var other = [CPEntityDescription insertNewObjectForEntityForName:@"Book" inManagedObjectContext:context];

    [other setTitle:@"Notes"];
    [author addBooksObject:other];
    [self assert:author equals:[other author]];
    [author removeBooksObject:book];
    [self assert:nil equals:[book author]];
    [self assert:1 equals:[[author books] count]];
}

- (void)testFetchRequestIsOfTheClasssEntity
{
    var author = [CPEntityDescription insertNewObjectForEntityForName:@"Author" inManagedObjectContext:context];

    [author setName:@"Ada"];
    [[CPEntityDescription insertNewObjectForEntityForName:@"Book" inManagedObjectContext:context] setTitle:@"Engines"];

    [self assert:@"Author" equals:[[CGBAuthor fetchRequest] entityName]];
    [self assert:[author] equals:[context executeFetchRequest:[CGBAuthor fetchRequest] error:nil]];
    [self assert:1 equals:[[context executeFetchRequest:[CGBBook fetchRequest] error:nil] count]];
    [self assertTrue:[context save:nil]];
}

@end
