@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"

/*
    The predicates FreeCoreData's tests ask of NSPredicate, asked of
    CPPredicate over plain dictionaries: every form of them once. What is
    red here is Cappuccino's to fix before the context is translated.
*/
@implementation CPPredicateAuditTest : OJTestCase
{
    CPDictionary acme;
    CPDictionary ann;
    CPDictionary bob;
}

- (void)setUp
{
    acme = [CPMutableDictionary dictionary];
    ann = [CPMutableDictionary dictionary];
    bob = [CPMutableDictionary dictionary];

    [ann setObject:@"Ann" forKey:@"name"];
    [ann setObject:30 forKey:@"age"];
    [ann setObject:YES forKey:@"active"];
    [ann setObject:acme forKey:@"employer"];
    [ann setObject:[[CPUUID alloc] initWithUUIDString:@"00000000-0000-0000-0000-000000000001"] forKey:@"uuid"];

    [bob setObject:@"bob" forKey:@"name"];
    [bob setObject:17 forKey:@"age"];
    [bob setObject:NO forKey:@"active"];
    [bob setObject:acme forKey:@"employer"];
    [bob setObject:[[CPUUID alloc] initWithUUIDString:@"00000000-0000-0000-0000-000000000002"] forKey:@"uuid"];

    [acme setObject:@"Acme" forKey:@"name"];
    [acme setObject:[CPSet setWithObjects:ann, bob] forKey:@"employees"];
}

- (BOOL)does:(id)anObject match:(CPString)aFormat, ...
{
    var args = Array.prototype.slice.call(arguments, 4);

    return [[CPPredicate predicateWithFormat:aFormat argumentArray:args] evaluateWithObject:anObject];
}

- (void)testComparisonWithAConstant
{
    [self assertTrue:[self does:ann match:@"age > 17"]];
    [self assertFalse:[self does:bob match:@"age > 17"]];
    [self assertTrue:[self does:ann match:@"age >= %d", 30]];
    [self assertTrue:[self does:ann match:@"name == 'Ann'"]];
    [self assertTrue:[self does:ann match:@"name == %@", @"Ann"]];
    [self assertTrue:[self does:ann match:@"name != %@", @"Bob"]];
}

- (void)testKeyArgument
{
    [self assertTrue:[self does:ann match:@"%K == %@", @"name", @"Ann"]];
    [self assertTrue:[self does:ann match:@"%K != nil", @"name"]];
    [self assertTrue:[self does:ann match:@"%K == nil", @"missing"]];
}

- (void)testNil
{
    [self assertTrue:[self does:ann match:@"employer != nil"]];
    [self assertTrue:[self does:acme match:@"employer == nil"]];
    [self assertFalse:[self does:acme match:@"employer != nil"]];
}

- (void)testBooleanLiteral
{
    [self assertTrue:[self does:ann match:@"active == YES"]];
    [self assertFalse:[self does:bob match:@"active == YES"]];
}

- (void)testCompound
{
    [self assertTrue:[self does:ann match:@"age > %d AND employer != nil", 20]];
    [self assertTrue:[self does:bob match:@"name == 'e' OR (age < 18 AND active == NO)"]];
    [self assertTrue:[self does:bob match:@"NOT (employer.name == 'A')"]];
    [self assertFalse:[self does:bob match:@"NOT (employer.name == 'Acme')"]];
}

- (void)testKeyPath
{
    [self assertTrue:[self does:ann match:@"employer.name == %@", @"Acme"]];
    [self assertTrue:[self does:ann match:@"employer.name BEGINSWITH %@", @"Ac"]];
    [self assertTrue:[self does:ann match:@"employer.name != 'A'"]];
}

- (void)testStringOperators
{
    [self assertTrue:[self does:ann match:@"name BEGINSWITH %@", @"An"]];
    [self assertFalse:[self does:ann match:@"name BEGINSWITH %@", @"an"]];
    [self assertTrue:[self does:ann match:@"name BEGINSWITH[c] %@", @"an"]];
    [self assertTrue:[self does:ann match:@"name ==[c] %@", @"ANN"]];
    [self assertFalse:[self does:ann match:@"name == %@", @"ANN"]];
    [self assertTrue:[self does:ann match:@"name CONTAINS %@", @"nn"]];
    [self assertTrue:[self does:ann match:@"name ENDSWITH %@", @"nn"]];
    [self assertTrue:[self does:ann match:@"name LIKE %@", @"A*"]];
}

- (void)testIn
{
    [self assertTrue:[self does:ann match:@"name IN %@", [@"Ann", @"Zed"]]];
    [self assertFalse:[self does:bob match:@"name IN %@", [@"Ann", @"Zed"]]];
    [self assertTrue:[self does:ann match:@"name IN %@", [CPSet setWithObjects:@"Ann", @"Zed"]]];
    [self assertTrue:[self does:ann match:@"SELF IN %@", [ann]]];
    [self assertTrue:[self does:ann match:@"employer IN %@", [acme]]];
}

- (void)testBetween
{
    [self assertTrue:[self does:ann match:@"age BETWEEN {%d, %d}", 18, 30]];
    [self assertFalse:[self does:bob match:@"age BETWEEN {%d, %d}", 18, 30]];
    [self assertTrue:[self does:ann match:@"age BETWEEN %@", [18, 30]]];
}

- (void)testSelf
{
    [self assertTrue:[self does:ann match:@"SELF == %@", ann]];
    [self assertFalse:[self does:ann match:@"SELF == %@", bob]];
    [self assertTrue:[self does:5 match:@"SELF >= 0"]];
    [self assertTrue:[self does:5 match:@"NOT (SELF < 0)"]];
}

- (void)testAnyAndAll
{
    [self assertTrue:[self does:acme match:@"ANY employees.age > %d", 20]];
    [self assertFalse:[self does:acme match:@"ANY employees.age > %d", 40]];
    [self assertFalse:[self does:acme match:@"ALL employees.age > %d", 20]];
    [self assertTrue:[self does:acme match:@"ALL employees.age > %d", 10]];
    [self assertTrue:[self does:acme match:@"ANY employees == %@", ann]];
    [self assertTrue:[self does:acme match:@"ANY employees.name == %@", @"bob"]];
    [self assertTrue:[self does:ann match:@"ANY employer.employees.name == %@", @"bob"]];
}

- (void)testCountOfACollection
{
    [self assertTrue:[self does:acme match:@"employees.@count == %d", 2]];
    [self assertTrue:[self does:acme match:@"employees.@count > %d", 1]];
    [self assertFalse:[self does:acme match:@"employees.@count != 2"]];
}

- (void)testSubquery
{
    [self assertTrue:[self does:acme match:@"SUBQUERY(employees, $e, $e.age > %d).@count > %d", 20, 0]];
    [self assertTrue:[self does:acme match:@"SUBQUERY(employees, $e, $e.age > %d).@count == 0", 40]];
    [self assertTrue:[self does:acme match:@"SUBQUERY(employees, $e, $e.name IN %@ AND $e.age > 15).@count > 0", [@"bob"]]];
}

- (void)testSubqueryReadsTheOuterObject
{
    /* an employee whose name is not the employer's: both of them */
    [self assertTrue:[self does:acme match:@"SUBQUERY(employees, $e, $e.name != name).@count == 2"]];
    [self assertTrue:[self does:ann match:@"SUBQUERY(employer.employees, $x, $x.age < age).@count == 1"]];
}

- (void)testAnyInsideASubquery
{
    var holding = [CPDictionary dictionaryWithObject:[CPSet setWithObject:acme] forKey:@"companies"];

    [self assertTrue:[self does:holding match:@"SUBQUERY(companies, $c, ANY $c.employees.age > 20).@count > 0"]];
    [self assertFalse:[self does:holding match:@"SUBQUERY(companies, $c, ANY $c.employees.age > 40).@count > 0"]];
}

- (void)testSubstitutionVariables
{
    var template = [CPPredicate predicateWithFormat:@"name == $NAME"],
        predicate = [template predicateWithSubstitutionVariables:@{ @"NAME": @"Ann" }];

    [self assertTrue:[predicate evaluateWithObject:ann]];
    [self assertFalse:[predicate evaluateWithObject:bob]];
}

- (void)testValuesThatCompareThemselves
{
    var low = [ann objectForKey:@"uuid"],
        high = [bob objectForKey:@"uuid"];

    [self assertTrue:[self does:ann match:@"uuid == %@", [[CPUUID alloc] initWithUUIDString:[low UUIDString]]]];
    [self assertTrue:[self does:bob match:@"uuid > %@", low]];
    [self assertTrue:[self does:ann match:@"uuid <= %@", low]];
    [self assertFalse:[self does:ann match:@"uuid > %@", high]];
    [self assertTrue:[self does:ann match:@"uuid IN %@", [[[CPUUID alloc] initWithUUIDString:[low UUIDString]]]]];
}

- (void)testFunctionInAFormat
{
    var group = [CPDictionary dictionaryWithObject:[1, 2, 3] forKey:@"name"];

    [self assertTrue:[self does:group match:@"count:(name) > %d", 2]];
    [self assertTrue:[self does:group match:@"sum:(name) == 6"]];
}

- (void)testExpressions
{
    var numbers = [CPDictionary dictionaryWithObject:[1, 2, 3, 6] forKey:@"values"],
        keyPath = [CPExpression expressionForKeyPath:@"values"];

    [self assert:12 equals:[[CPExpression expressionForFunction:@"sum:" arguments:[keyPath]] expressionValueWithObject:numbers context:nil]];
    [self assert:4 equals:[[CPExpression expressionForFunction:@"count:" arguments:[keyPath]] expressionValueWithObject:numbers context:nil]];
    [self assert:1 equals:[[CPExpression expressionForFunction:@"min:" arguments:[keyPath]] expressionValueWithObject:numbers context:nil]];
    [self assert:6 equals:[[CPExpression expressionForFunction:@"max:" arguments:[keyPath]] expressionValueWithObject:numbers context:nil]];
    [self assert:3 equals:[[CPExpression expressionForFunction:@"average:" arguments:[keyPath]] expressionValueWithObject:numbers context:nil]];
    [self assert:5 equals:[[CPExpression expressionWithFormat:@"2 + 3"] expressionValueWithObject:nil context:nil]];
    [self assert:@"Acme" equals:[[CPExpression expressionWithFormat:@"employer.name"] expressionValueWithObject:ann context:nil]];
}

- (void)testAFormatComesBackFromItsPredicate
{
    [self assert:@"name == \"Ann\" AND age > 17" equals:[[CPPredicate predicateWithFormat:@"name == 'Ann' AND age > 17"] predicateFormat]];
}

@end
