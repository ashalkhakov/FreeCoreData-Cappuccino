@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"

/* An expression that fetches (CoreData/CPFetchRequestExpression.j).
   FreeCoreData asks of its own only through mapping models
   (Tests/MappingModelTests.m), which are not here yet: these are written
   here, after what a mapping's source expression does. */

@implementation FetchExpressionManager : CPObject
{
    CPManagedObjectContext sourceContext @accessors;
}

- (CPFetchRequest)fetchRequestForSourceEntityNamed:(CPString)name predicateString:(CPString)format
{
    var request = [CPFetchRequest fetchRequestWithEntityName:name];

    [request setPredicate:[CPPredicate predicateWithFormat:format]];
    [request setSortDescriptors:[[CPSortDescriptor sortDescriptorWithKey:@"text" ascending:YES]]];

    return request;
}

@end

@implementation CPFetchRequestExpressionTest : OJTestCase
{
    CPManagedObjectContext context;
    FetchExpressionManager manager;
}

- (void)setUp
{
    var text = [[CPAttributeDescription alloc] init],
        note = [[CPEntityDescription alloc] init],
        model = [[CPManagedObjectModel alloc] init];

    [text setName:@"text"];
    [text setAttributeType:CPStringAttributeType];
    [text setOptional:YES];
    [note setName:@"Note"];
    [note setProperties:[text]];
    [model setEntities:[note]];

    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];

    [self assertNotNull:[coordinator addPersistentStoreWithType:CPInMemoryStoreType configuration:nil URL:nil options:nil error:nil]];

    context = [[CPManagedObjectContext alloc] init];
    [context setPersistentStoreCoordinator:coordinator];

    var texts = [@"keep this", @"drop this", @"keep that"];

    for (var index = 0; index < texts.length; index++)
        [[CPEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:context] setValue:texts[index] forKey:@"text"];

    [self assertTrue:[context save:nil]];

    manager = [[FetchExpressionManager alloc] init];
    [manager setSourceContext:context];
}

/* FETCH(FUNCTION($manager, "fetchRequestForSourceEntityNamed:predicateString:", "Note", "..."), $manager.sourceContext, NO),
   as a mapping model has it. */
- (CPExpression)expressionCountingOnly:(BOOL)countOnly
{
    var request = [CPExpression expressionForFunction:[CPExpression expressionForVariable:@"manager"]
                                        selectorName:@"fetchRequestForSourceEntityNamed:predicateString:"
                                           arguments:[[CPExpression expressionForConstantValue:@"Note"],
                                                      [CPExpression expressionForConstantValue:@"text BEGINSWITH \"keep\""]]],
        where = [CPExpression expressionForFunction:[CPExpression expressionForVariable:@"manager"]
                                       selectorName:@"sourceContext"
                                          arguments:[]];

    return [CPFetchRequestExpression expressionForFetch:request context:where countOnly:countOnly];
}

- (void)testItKnowsWhatItWasMadeOf
{
    var request = [CPExpression expressionForConstantValue:[CPFetchRequest fetchRequestWithEntityName:@"Note"]],
        where = [CPExpression expressionForConstantValue:context],
        expression = [CPFetchRequestExpression expressionForFetch:request context:where countOnly:YES];

    [self assertTrue:[expression isKindOfClass:[CPFetchRequestExpression class]]];
    [self assertTrue:[expression isKindOfClass:[CPExpression class]]];
    [self assert:CPFetchRequestExpressionType equals:[expression expressionType]];
    [self assert:50 equals:CPFetchRequestExpressionType];
    [self assertTrue:[expression requestExpression] === request];
    [self assertTrue:[expression contextExpression] === where];
    [self assertTrue:[expression isCountOnlyRequest]];
    [self assertFalse:[[CPFetchRequestExpression expressionForFetch:request context:where countOnly:NO] isCountOnlyRequest]];
}

- (void)testItEvaluatesToWhatTheFetchFinds
{
    var found = [[self expressionCountingOnly:NO] expressionValueWithObject:nil context:@{ @"manager": manager }];

    [self assert:[@"keep that", @"keep this"] equals:[found valueForKey:@"text"]];
}

- (void)testCountingOnlyItEvaluatesToTheNumberOfRows
{
    [self assert:2 equals:[[self expressionCountingOnly:YES] expressionValueWithObject:nil context:@{ @"manager": manager }]];
}

- (void)testItFetchesWithConstantsToo
{
    var expression = [CPFetchRequestExpression expressionForFetch:[CPExpression expressionForConstantValue:[CPFetchRequest fetchRequestWithEntityName:@"Note"]]
                                                          context:[CPExpression expressionForConstantValue:context]
                                                        countOnly:YES];

    [self assert:3 equals:[expression expressionValueWithObject:nil context:nil]];
}

- (void)testWhatIsNoRequestOrNoContextIsRefused
{
    var expression = [CPFetchRequestExpression expressionForFetch:[CPExpression expressionForConstantValue:@"Note"]
                                                          context:[CPExpression expressionForConstantValue:context]
                                                        countOnly:NO],
        raised = NO;

    try
    {
        [expression expressionValueWithObject:nil context:nil];
    }
    catch (anException)
    {
        raised = ([anException name] === CPInvalidArgumentException);
    }

    [self assertTrue:raised];
}

- (void)testEqualOnesAreEqualAndItIsWrittenAsFETCH
{
    var one = [self expressionCountingOnly:NO],
        same = [self expressionCountingOnly:NO],
        counting = [self expressionCountingOnly:YES];

    [self assert:one equals:same];
    [self assertFalse:[one isEqual:counting]];
    [self assertTrue:[[one description] hasPrefix:@"FETCH("]];
    [self assertTrue:[[one description] hasSuffix:@", NO)"]];
    [self assertTrue:[[counting description] hasSuffix:@", YES)"]];
}

- (void)testItsVariablesAreSubstituted
{
    var bound = [[self expressionCountingOnly:YES] _expressionWithSubstitutionVariables:@{ @"manager": manager }];

    [self assertTrue:[bound isKindOfClass:[CPFetchRequestExpression class]]];
    [self assert:2 equals:[bound expressionValueWithObject:nil context:nil]];
}

- (void)testItSurvivesAnArchive
{
    var one = [CPFetchRequestExpression expressionForFetch:[CPExpression expressionForVariable:@"request"]
                                                   context:[CPExpression expressionForKeyPath:@"sourceContext"]
                                                 countOnly:YES],
        read = [CPKeyedUnarchiver unarchiveObjectWithData:[CPKeyedArchiver archivedDataWithRootObject:one]];

    [self assertTrue:[read isKindOfClass:[CPFetchRequestExpression class]]];
    [self assert:CPFetchRequestExpressionType equals:[read expressionType]];
    [self assert:one equals:read];
    [self assert:3 equals:[read expressionValueWithObject:manager context:@{ @"request": [CPFetchRequest fetchRequestWithEntityName:@"Note"] }]];
}

@end
