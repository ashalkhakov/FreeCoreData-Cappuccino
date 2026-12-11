@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"
@import "MemoryIncrementalStore.j"

// Translated from FreeCoreData's Tests/NSIncrementalStoreNodeTests.m (CPIncrementalStoreNodeTest).
/* CPIncrementalStoreNodeTests - CPIncrementalStoreNode tests. */



@implementation CPIncrementalStoreNodeTest : OJTestCase
{
    CPManagedObjectModel model @accessors;
    CPPersistentStoreCoordinator psc @accessors;
    MemoryIncrementalStore store @accessors;
    CPEntityDescription entity @accessors;
}

- (void)setUp
{
    [CPPersistentStoreCoordinator registerStoreClass:[MemoryIncrementalStore class]
                                        forStoreType:MemoryIncrementalStoreType];
    [self setModel:IncrementalStoreTestModel()];
    [self setPsc:[[CPPersistentStoreCoordinator alloc]
                   initWithManagedObjectModel:[self model]]];
    var url = [CPURL fileURLWithPath:
        [CPTemporaryDirectory() stringByAppendingPathComponent:
            [[CPProcessInfo processInfo] globallyUniqueString]]];
    var error = nil;
    [self setStore:[[self psc] addPersistentStoreWithType:MemoryIncrementalStoreType
                               configuration:nil
                                         URL:url
                                     options:nil
                                       error:@ref(error)]];
    [self setEntity:[[[self model] entitiesByName] objectForKey:@"Person"]];
}

- (void)tearDown
{
    [self setStore:nil];
    [self setPsc:nil];
    [self setModel:nil];
    [self setEntity:nil];
}

- nodeWithValues:values version:version
{
    var objectID =
        [[self store] newObjectIDForEntity:[self entity] referenceObject:@"node-ref"];
    return [[CPIncrementalStoreNode alloc] initWithObjectID:objectID
                                                 withValues:values
                                                    version:version];
}

- (void)testNodeStoresObjectIDAndVersion
{
    var objectID =
        [[self store] newObjectIDForEntity:[self entity] referenceObject:@"node-ref"];
    var node = [[CPIncrementalStoreNode alloc]
        initWithObjectID:objectID
              withValues:[CPDictionary dictionaryWithObject:@"Bob" forKey:@"name"]
                 version:7];
    [self assert:objectID equals:[node objectID]];
    [self assert:7 equals:[node version]];
}

- (void)testNodeValueForPropertyDescription
{
    var node =
        [self nodeWithValues:[CPDictionary dictionaryWithObjectsAndKeys:
                                 @"Bob", @"name",
                                 [CPNumber numberWithInt:30], @"age"]
                     version:1];
    var nameProperty =
        [[[self entity] attributesByName] objectForKey:@"name"];
    var ageProperty =
        [[[self entity] attributesByName] objectForKey:@"age"];
    [self assert:@"Bob" equals:[node valueForPropertyDescription:nameProperty]];
    [self assert:[CPNumber numberWithInt:30] equals:[node valueForPropertyDescription:ageProperty]];
}

- (void)testNodeUpdateWithValues
{
    var node =
        [self nodeWithValues:[CPDictionary dictionaryWithObjectsAndKeys:
                                 @"Bob", @"name",
                                 [CPNumber numberWithInt:30], @"age"]
                     version:1];
    [node updateWithValues:[CPDictionary dictionaryWithObjectsAndKeys:
                               @"Carol", @"name",
                               [CPNumber numberWithInt:31], @"age"]
                   version:2];
    var nameProperty =
        [[[self entity] attributesByName] objectForKey:@"name"];
    [self assert:@"Carol" equals:[node valueForPropertyDescription:nameProperty]];
    [self assert:2 equals:[node version]];
}

@end
