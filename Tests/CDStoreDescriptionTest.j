@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"

/* What a store's description does here that FreeCoreData's translated tests
   (CPPersistentStoreCoordinatorTest) do not ask: they add the description's
   default store, whose kind is the platform's. */
@implementation CDStoreDescriptionTest : OJTestCase

- (CPManagedObjectModel)model
{
    var entity = [[CPEntityDescription alloc] init],
        name = [[CPAttributeDescription alloc] init],
        model = [[CPManagedObjectModel alloc] init];

    [entity setName:@"Author"];
    [name setName:@"name"];
    [name setAttributeType:CPStringAttributeType];
    [name setOptional:YES];
    [entity setProperties:[name]];
    [model setEntities:[entity]];

    return model;
}

- (CPString)scratchDirectory
{
    return [CPTemporaryDirectory() stringByAppendingPathComponent:
        [CPString stringWithFormat:@"CDStoreDescriptionTest-%@", [[CPProcessInfo processInfo] globallyUniqueString]]];
}

/* The directory of a description's file is made
   (addPersistentStoreWithType:... makes none), for a store named as a file
   store. */
- (void)testTheDirectoryOfADescriptionsFileStoreIsMade
{
    var directory = [self scratchDirectory],
        files = [CPFileManager defaultManager],
        psc = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:[self model]],
        description = [CPPersistentStoreDescription
            persistentStoreDescriptionWithURL:[CPURL fileURLWithPath:[directory stringByAppendingPathComponent:@"not/yet/there.json"]]],
        called = NO;

    [description setType:CDJSONStoreType];
    [self assertFalse:[files fileExistsAtPath:[directory stringByAppendingPathComponent:@"not/yet"]]];

    [psc addPersistentStoreWithDescription:description completionHandler:function(added, error)
    {
        called = YES;
        [self assert:description same:added];
        [self assertNull:error];
    }];

    [self assertTrue:called];
    [self assert:1 equals:[[psc persistentStores] count]];
    [self assert:CDJSONStoreType equals:[[[psc persistentStores] firstObject] type]];
    [self assertTrue:[files fileExistsAtPath:[directory stringByAppendingPathComponent:@"not/yet"]]];

    [psc removePersistentStore:[[psc persistentStores] firstObject] error:nil];
    [files removeItemAtPath:directory error:nil];
}

/* A file that is no store of the description's kind is refused, with the
   error handed to the handler and no store added. */
- (void)testAFileThatIsNoJSONStoreIsRefused
{
    var directory = [self scratchDirectory],
        path = [directory stringByAppendingPathComponent:@"junk.json"],
        files = [CPFileManager defaultManager],
        psc = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:[self model]],
        description = [CPPersistentStoreDescription persistentStoreDescriptionWithURL:[CPURL fileURLWithPath:path]],
        failure = nil;

    [files createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:nil];
    [@"not a database at all, just some text that is long enough to read"
        writeToFile:path atomically:YES encoding:CPUTF8StringEncoding error:nil];

    [description setType:CDJSONStoreType];
    [psc addPersistentStoreWithDescription:description completionHandler:function(added, error)
    {
        failure = error;
    }];

    [self assertNotNull:failure];
    [self assert:0 equals:[[psc persistentStores] count]];
    [files removeItemAtPath:directory error:nil];
}

@end
