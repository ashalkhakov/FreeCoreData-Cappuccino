@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"

@implementation CPUUIDTest : OJTestCase

- (void)testANewUUIDIsCanonicalVersionFour
{
    var string = [[CPUUID UUID] UUIDString];

    [self assert:@"^[0-9A-F]{8}-[0-9A-F]{4}-4[0-9A-F]{3}-[89AB][0-9A-F]{3}-[0-9A-F]{12}$" matches:string];
    [self assert:[[CPUUID UUID] UUIDString] notEqual:string];
}

- (void)testAStringIsReadInEitherCaseAndGivenBackUpperCase
{
    var uuid = [[CPUUID alloc] initWithUUIDString:@"e621e1f8-c36c-495a-93fc-0c247a3e6e5f"];

    [self assert:@"E621E1F8-C36C-495A-93FC-0C247A3E6E5F" equals:[uuid UUIDString]];
}

- (void)testAStringThatIsNoUUIDGivesNil
{
    [self assertNull:[[CPUUID alloc] initWithUUIDString:@"not-a-uuid"]];
    [self assertNull:[[CPUUID alloc] initWithUUIDString:@"E621E1F8C36C495A93FC0C247A3E6E5F"]];
    [self assertNull:[[CPUUID alloc] initWithUUIDString:nil]];
}

- (void)testEqualUUIDsAreOneMemberOfASet
{
    var one = [[CPUUID alloc] initWithUUIDString:@"E621E1F8-C36C-495A-93FC-0C247A3E6E5F"],
        same = [[CPUUID alloc] initWithUUIDString:@"e621e1f8-c36c-495a-93fc-0c247a3e6e5f"],
        other = [CPUUID UUID];

    [self assertTrue:[one isEqual:same]];
    [self assertFalse:[one isEqual:other]];
    [self assertFalse:[one isEqual:@"E621E1F8-C36C-495A-93FC-0C247A3E6E5F"]];
    [self assert:1 equals:[[CPSet setWithObjects:one, same] count]];
    [self assertTrue:[[CPSet setWithObject:one] containsObject:same]];
}

- (void)testUUIDsOrderByTheirBytes
{
    var low = [[CPUUID alloc] initWithUUIDString:@"00000000-0000-0000-0000-0000000000FF"],
        high = [[CPUUID alloc] initWithUUIDString:@"01000000-0000-0000-0000-000000000000"];

    [self assert:CPOrderedAscending equals:[low compare:high]];
    [self assert:CPOrderedDescending equals:[high compare:low]];
    [self assert:CPOrderedSame equals:[low compare:low]];
}

- (void)testAUUIDSurvivesArchiving
{
    var uuid = [CPUUID UUID],
        back = [CPKeyedUnarchiver unarchiveObjectWithData:[CPKeyedArchiver archivedDataWithRootObject:uuid]];

    [self assert:uuid equals:back];
}

@end
