@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"
@import "MemoryIncrementalStore.j"

// Translated from FreeCoreData's Tests/NSPersistentStoreCoordinatorTypeMismatchTests.m (CPPersistentStoreCoordinatorTypeMismatchTest).
/* CPPersistentStoreCoordinatorTypeMismatchTests - store type mismatch tests. */



@implementation CPPersistentStoreCoordinatorTypeMismatchTest : OJTestCase

- (void)testAddStoreWithMismatchedTypeFails
{
    [CPPersistentStoreCoordinator registerStoreClass:[MismatchIncrementalStore class]
                                        forStoreType:MismatchIncrementalStoreType];
    var psc = [[CPPersistentStoreCoordinator alloc]
        initWithManagedObjectModel:IncrementalStoreTestModel()];
    var url = [CPURL fileURLWithPath:
        [CPTemporaryDirectory() stringByAppendingPathComponent:
            [[CPProcessInfo processInfo] globallyUniqueString]]];

    var error = nil;
    var store =
        [psc addPersistentStoreWithType:MismatchIncrementalStoreType
                          configuration:nil
                                    URL:url
                                options:nil
                                  error:@ref(error)];
    [self assertNull:store];
    [self assertNotNull:error];
    [self assert:CPCocoaErrorDomain equals:[error domain]];
    [self assert:CPPersistentStoreTypeMismatchError equals:[error code]];
    [self assert:0 equals:([[psc persistentStores] count]) || 0];
}

@end
