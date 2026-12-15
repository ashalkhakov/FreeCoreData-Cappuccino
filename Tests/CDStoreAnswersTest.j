@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"

/* What FreeCoreData's SQL stores were taught to answer as its stores in
   memory do (its Tests/NSSQLitePersistentStoreTests.m: arrays of values
   asked inside, text ordered by code point, a SUBQUERY over no
   collection), asked of the JSON store, which answers every fetch in
   memory.  What a predicate is expected to hold for is what Apple's
   Foundation holds it for (seen on macOS, 2026-12), which FreeCoreData's
   test compares its SQL with.

   Not here, being SQLite's own: whether a fetch is answered in SQL
   (-_answersFetchRequestInDatabase:), the arrays kept as JSON in a column
   and converted when an attribute is marked (CDArrayElementType) - an
   array is a transformable attribute's value here, archived. */

function arrayDay(day)
{
    return [CPDate dateWithTimeIntervalSinceReferenceDate:day * 86400.0 + 0.25];
}

var CDArrayNames = [@"tags", @"counts", @"smalls", @"scores", @"ratios", @"amounts", @"flags", @"days", @"ids"];

/* A Bag: a name, and an array of values of each element type. */
function arrayModel()
{
    var bag = [[CPEntityDescription alloc] init],
        name = [[CPAttributeDescription alloc] init],
        properties = [name];

    [bag setName:@"Bag"];
    [bag setManagedObjectClassName:@"CPManagedObject"];
    [name setName:@"name"];
    [name setAttributeType:CPStringAttributeType];
    [name setOptional:YES];

    for (var index = 0; index < CDArrayNames.length; index++)
    {
        var attribute = [[CPAttributeDescription alloc] init];

        [attribute setName:CDArrayNames[index]];
        [attribute setAttributeType:CPTransformableAttributeType];
        [attribute setOptional:YES];
        properties.push(attribute);
    }

    [bag setProperties:properties];

    var model = [[CPManagedObjectModel alloc] init];

    [model setEntities:[bag]];

    return model;
}

@implementation CDStoreAnswersTest : OJTestCase
{
    CPURL   storeURL;
    CPArray mismatches;   /* every predicate answered otherwise, told at once */
}

- (void)setUp
{
    storeURL = [CPURL fileURLWithPath:[CPTemporaryDirectory() stringByAppendingPathComponent:
        [CPString stringWithFormat:@"answers-%@.json", [[CPProcessInfo processInfo] globallyUniqueString]]]];
}

- (void)tearDown
{
    [[CPFileManager defaultManager] removeItemAtURL:storeURL error:nil];
}

- (CPManagedObjectContext)contextWithModel:(CPManagedObjectModel)model
{
    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model],
        error = nil;

    [self assertNotNull:[coordinator addPersistentStoreWithType:CDJSONStoreType configuration:nil URL:storeURL options:nil error:@ref(error)]];

    var context = [[CPManagedObjectContext alloc] init];

    [context setPersistentStoreCoordinator:coordinator];

    return context;
}

- (CPArray)fetch:(CPString)entityName in:(CPManagedObjectContext)context predicate:(CPPredicate)predicate sortedBy:(CPString)key
{
    var request = [CPFetchRequest fetchRequestWithEntityName:entityName],
        error = nil;

    [request setPredicate:predicate];

    if (key != nil)
        [request setSortDescriptors:[[CPSortDescriptor sortDescriptorWithKey:key ascending:YES]]];

    var found = [context executeFetchRequest:request error:@ref(error)];

    [self assertNotNull:found];

    return found;
}

/* -- text -------------------------------------------------------------- */

- (CPManagedObjectContext)contextWithNames:(CPArray)names
{
    var model = arrayModel(),
        context = [self contextWithModel:model];

    for (var index = 0; index < names.length; index++)
        [[CPEntityDescription insertNewObjectForEntityForName:@"Bag" inManagedObjectContext:context] setValue:names[index] forKey:@"name"];

    [self assertTrue:[context save:nil]];

    return [self contextWithModel:model];
}

/* Text is ordered by code point, sorted and compared, as Core Data's own
   store orders it - not as Apple's -compare: orders it in memory, where a
   precomposed é is e and an accent, before f. */
- (void)testTextIsOrderedByCodePoint
{
    var reopened = [self contextWithNames:[@"z", @"é", @"f", @"ａ", @"e", @"E"]];

    [self assert:[@"E", @"e", @"f", @"z", @"é", @"ａ"]
          equals:[[self fetch:@"Bag" in:reopened predicate:nil sortedBy:@"name"] valueForKey:@"name"]];
    [self assert:[@"E", @"e"]
          equals:[[self fetch:@"Bag" in:reopened predicate:[CPPredicate predicateWithFormat:@"name < 'f'"] sortedBy:@"name"] valueForKey:@"name"]];
}

/* FreeCoreData's, whole: a character past the BMP is after one before it
   by code point.  -[CPString compare:] orders by UTF-16 code unit, where
   its surrogates (U+D83D U+DE00) are before U+FF41. */
- (void)foundation_testTextPastTheBMPIsOrderedByCodePoint
{
    var reopened = [self contextWithNames:[@"z", @"é", @"f", @"😀", @"ａ", @"e", @"E"]];

    [self assert:[@"E", @"e", @"f", @"z", @"é", @"ａ", @"😀"]
          equals:[[self fetch:@"Bag" in:reopened predicate:nil sortedBy:@"name"] valueForKey:@"name"]];
}

/* -- arrays of values -------------------------------------------------- */

- (void)insertBagNamed:(CPString)name values:(Object)values inContext:(CPManagedObjectContext)context
{
    var bag = [CPEntityDescription insertNewObjectForEntityForName:@"Bag" inManagedObjectContext:context];

    [bag setValue:name forKey:@"name"];

    for (var key in values)
        if (values.hasOwnProperty(key))
            [bag setValue:values[key] forKey:key];
}

- (CPManagedObject)bagNamed:(CPString)name inContext:(CPManagedObjectContext)context
{
    return [[self fetch:@"Bag" in:context predicate:[CPPredicate predicateWithFormat:@"name == %@", name] sortedBy:nil] firstObject];
}

/* Each element type comes back as it went in.  A number is JavaScript's:
   FreeCoreData's integers past 2^53 and its Float elements have none. */
- (void)testArraysOfValuesRoundTrip
{
    var model = arrayModel(),
        context = [self contextWithModel:model],
        values = {
            tags: [@"plain", @"it's", @"\"quoted\"", @"back\\slash", @"line\nbreak\ttab", @"é😀", @"", [CPNull null]],
            counts: [0, -1, 9007199254740991, -9007199254740991],
            smalls: [-32768, 32767],
            scores: [0.1, 1.0 / 3.0, 1e300, -5e-324],
            amounts: [[CPDecimalNumber decimalNumberWithString:@"12345678901234567890.123456789"], [CPDecimalNumber decimalNumberWithString:@"-0.5"]],
            flags: [YES, NO, YES],
            days: [[CPDate dateWithTimeIntervalSinceReferenceDate:123456789.125], arrayDay(-400)],
            ids: [[CPUUID UUID], [[CPUUID alloc] initWithUUIDString:@"00000000-0000-0000-0000-000000000000"]]
        };

    [self insertBagNamed:@"full" values:values inContext:context];
    [self insertBagNamed:@"empty" values:{ tags: [] } inContext:context];
    [self insertBagNamed:@"absent" values:{} inContext:context];
    [self assertTrue:[context save:nil]];

    var reopened = [self contextWithModel:model],
        full = [self bagNamed:@"full" inContext:reopened];

    for (var key in values)
        if (values.hasOwnProperty(key))
            [self assert:values[key] equals:[full valueForKey:key] message:key];

    [self assert:[] equals:[[self bagNamed:@"empty" inContext:reopened] valueForKey:@"tags"]];
    [self assertNull:[[self bagNamed:@"empty" inContext:reopened] valueForKey:@"counts"]];
    [self assertNull:[[self bagNamed:@"absent" inContext:reopened] valueForKey:@"tags"]];
}

/* With a bag that has no array at all, and one whose arrays are empty or
   not there - or, without, every bag with every array. */
- (CPManagedObjectContext)filledBagsWithAbsent:(BOOL)withAbsent
{
    var model = arrayModel(),
        context = [self contextWithModel:model],
        decimal = function(string) { return [CPDecimalNumber decimalNumberWithString:string]; },
        a = [[CPUUID alloc] initWithUUIDString:@"00000000-0000-0000-0000-00000000000A"];

    if (withAbsent)
    {
        [self insertBagNamed:@"absent" values:{} inContext:context];
        [self insertBagNamed:@"empty" values:{ tags: [], counts: [], scores: [], flags: [], days: [], ids: [] } inContext:context];
    }
    else
        [self insertBagNamed:@"empty" values:{ tags: [], counts: [], smalls: [], scores: [], ratios: [], amounts: [], flags: [], days: [], ids: [] } inContext:context];

    [self insertBagNamed:@"one" values:{ tags: [@"a"], counts: [3], smalls: [-2], scores: [0.1], ratios: [0.25], amounts: [decimal(@"1.5")],
                                          flags: [YES], days: [arrayDay(3)], ids: [a] } inContext:context];
    [self insertBagNamed:@"several" values:{ tags: [@"abc", @"B", @"it's \"quoted\"", @"zz"], counts: [1, 9007199254740991, -7], smalls: [5, 300],
                                              scores: [0.75, 1e300, -2.5], ratios: [0.75, 2.5], amounts: [decimal(@"12345678901234567890.125")],
                                              flags: [NO, NO], days: [arrayDay(1), arrayDay(10)],
                                              ids: [[[CPUUID alloc] initWithUUIDString:@"F0000000-0000-0000-0000-000000000000"]] } inContext:context];
    [self insertBagNamed:@"mixed" values:{ tags: [@"a", @"ABD", @"é😀"], counts: [3, 4], smalls: [0], scores: [0.5], ratios: [0.1],
                                            amounts: [decimal(@"1.50")], flags: [YES, NO], days: [arrayDay(3), arrayDay(4)], ids: [a] } inContext:context];
    [self assertTrue:[context save:nil]];

    return [self contextWithModel:model];
}

- (void)assertBags:(CPString)expected match:(CPString)format arguments:(CPArray)args inContext:(CPManagedObjectContext)context
{
    var names = nil;

    try
    {
        var predicate = [CPPredicate predicateWithFormat:format argumentArray:args];

        names = [[[self fetch:@"Bag" in:context predicate:predicate sortedBy:nil] valueForKey:@"name"] sortedArrayUsingSelector:@selector(compare:)].join(",");
    }
    catch (exception)
    {
        names = @"RAISES " + exception;
    }

    if (names !== expected)
        mismatches.push(format + @": expected <" + expected + @"> but was <" + names + @">");
}

/* The forms a predicate asks inside an array with, an array that is not
   there among them. */
- (void)testPredicatesOverArrays
{
    mismatches = [];

    var context = [self filledBagsWithAbsent:YES],
        expected = [
            @"'a' IN tags", @"mixed,one",
            @"tags CONTAINS 'B'", @"several",
            @"tags CONTAINS 'b'", @"",
            @"tags == nil", @"absent",
            @"tags != nil", @"empty,mixed,one,several",
            @"tags.@count == 0", @"empty",
            @"tags.@count != 0", @"absent,mixed,one,several",
            @"tags.@count > 1", @"mixed,several",
            @"SUBQUERY(tags, $t, $t BEGINSWITH 'a').@count > 0", @"mixed,one,several",
            @"SUBQUERY(tags, $t, $t == 'a' OR $t == 'zz').@count == 1", @"mixed,one,several",
            @"3 IN counts", @"mixed,one",
            @"SUBQUERY(counts, $c, $c > 0 AND $c < 10).@count == 2", @"mixed",
            @"tags CONTAINS[c] 'b'", @""
        ];

    for (var index = 0; index < expected.length; index += 2)
        [self assertBags:expected[index + 1] match:expected[index] arguments:nil inContext:context];

    [self assertBags:@"several" match:@"%@ IN tags" arguments:[@"it's \"quoted\""] inContext:context];
    [self assertBags:@"several" match:@"%@ IN ids" arguments:[[[CPUUID alloc] initWithUUIDString:@"F0000000-0000-0000-0000-000000000000"]] inContext:context];
    [self assert:@"" equals:mismatches.join(@"\n")];
}

/* ANY, ALL and NONE, of bags that have every array (see the next). */
- (void)testAnyAllAndNoneOverArrays
{
    mismatches = [];

    var context = [self filledBagsWithAbsent:NO],
        expected = [
            @"ANY tags == 'a'", @"mixed,one",
            @"ANY tags != 'a'", @"mixed,several",
            @"ANY tags ==[c] 'b'", @"several",
            @"ANY tags BEGINSWITH 'ab'", @"several",
            @"ANY tags ENDSWITH 'c'", @"several",
            @"ANY tags CONTAINS 'quote'", @"several",
            @"ANY tags LIKE 'a*'", @"mixed,one,several",
            @"ANY tags < 'b'", @"mixed,one,several",
            @"ANY tags >= 'b'", @"mixed,several",
            @"ANY tags IN {'zz', 'B'}", @"several",
            @"ANY tags BETWEEN {'a', 'b'}", @"mixed,one,several",
            @"ALL tags != 'a'", @"empty,several",
            @"ALL tags BEGINSWITH 'a'", @"empty,one",
            @"NONE tags == 'a'", @"empty,several",
            @"NOT (ANY tags == 'zz')", @"empty,mixed,one",
            @"ANY counts > 3", @"mixed,several",
            @"ANY counts BETWEEN {2, 4}", @"mixed,one",
            @"ALL counts >= 0", @"empty,mixed,one",
            @"ANY counts IN {-7, 4}", @"mixed,several",
            @"ANY smalls < 0", @"one",
            @"ANY scores > 0.5", @"several",
            @"ANY scores == 0.1", @"one",
            @"ANY scores < -1", @"several",
            @"ANY ratios == 0.25", @"one",
            @"name BEGINSWITH 's' AND ANY counts < 0", @"several",
            @"ANY amounts > 1.5", @"several",
            @"ANY tags == nil", @""
        ];

    for (var index = 0; index < expected.length; index += 2)
        [self assertBags:expected[index + 1] match:expected[index] arguments:nil inContext:context];

    [self assertBags:@"several" match:@"ANY counts == %@" arguments:[9007199254740991] inContext:context];
    [self assertBags:@"mixed,several" match:@"ANY days > %@" arguments:[arrayDay(3)] inContext:context];
    [self assertBags:@"empty,mixed,one" match:@"ALL days < %@" arguments:[arrayDay(5)] inContext:context];
    [self assertBags:@"mixed,one" match:@"ANY ids == %@" arguments:[[[CPUUID alloc] initWithUUIDString:@"00000000-0000-0000-0000-00000000000A"]] inContext:context];
    [self assert:@"" equals:mismatches.join(@"\n")];
}

/* And of Booleans.  Cappuccino's CPComparisonPredicate makes a number of
   a Boolean it compares, but not of the members of a collection it
   compares under ANY or ALL: none of [YES, NO] is equal to YES. */
- (void)foundation_testAnyAndAllOverArraysOfBooleans
{
    mismatches = [];

    var context = [self filledBagsWithAbsent:NO];

    [self assertBags:@"mixed,one" match:@"ANY flags == YES" arguments:nil inContext:context];
    [self assertBags:@"empty,several" match:@"ALL flags == NO" arguments:nil inContext:context];
    [self assertBags:@"mixed,several" match:@"ANY flags != YES" arguments:nil inContext:context];
    [self assert:@"" equals:mismatches.join(@"\n")];
}

/* The same with a bag that has no array: ANY holds for none of nothing,
   ALL and NONE for all of it.  Cappuccino's CPComparisonPredicate raises
   instead ("The left hand side for an ALL or ANY operator must be either
   a CPArray or a CPSet"). */
- (void)foundation_testAnyAllAndNoneOverNoArray
{
    mismatches = [];

    var context = [self filledBagsWithAbsent:YES],
        expected = [
            @"ANY tags == 'a'", @"mixed,one",
            @"ANY tags != 'a'", @"mixed,several",
            @"ANY tags ==[c] 'b'", @"several",
            @"ANY tags BEGINSWITH 'ab'", @"several",
            @"ANY tags ENDSWITH 'c'", @"several",
            @"ANY tags CONTAINS 'quote'", @"several",
            @"ANY tags LIKE 'a*'", @"mixed,one,several",
            @"ANY tags < 'b'", @"mixed,one,several",
            @"ANY tags >= 'b'", @"mixed,several",
            @"ANY tags IN {'zz', 'B'}", @"several",
            @"ANY tags BETWEEN {'a', 'b'}", @"mixed,one,several",
            @"ALL tags != 'a'", @"absent,empty,several",
            @"ALL tags BEGINSWITH 'a'", @"absent,empty,one",
            @"NONE tags == 'a'", @"absent,empty,several",
            @"NOT (ANY tags == 'zz')", @"absent,empty,mixed,one",
            @"ANY counts > 3", @"mixed,several",
            @"ANY counts BETWEEN {2, 4}", @"mixed,one",
            @"ALL counts >= 0", @"absent,empty,mixed,one",
            @"ANY counts IN {-7, 4}", @"mixed,several",
            @"ANY smalls < 0", @"one",
            @"ANY scores > 0.5", @"several",
            @"ANY scores == 0.1", @"one",
            @"ANY scores < -1", @"several",
            @"ANY ratios == 0.25", @"one",
            @"ANY flags == YES", @"mixed,one",
            @"ALL flags == NO", @"absent,empty,several",
            @"ANY flags != YES", @"mixed,several",
            @"name BEGINSWITH 's' AND ANY counts < 0", @"several",
            @"ANY amounts > 1.5", @"several",
            @"ANY tags == nil", @""
        ];

    for (var index = 0; index < expected.length; index += 2)
        [self assertBags:expected[index + 1] match:expected[index] arguments:nil inContext:context];

    [self assertBags:@"several" match:@"ANY counts == %@" arguments:[9007199254740991] inContext:context];
    [self assertBags:@"mixed,several" match:@"ANY days > %@" arguments:[arrayDay(3)] inContext:context];
    [self assertBags:@"absent,empty,mixed,one" match:@"ALL days < %@" arguments:[arrayDay(5)] inContext:context];
    [self assertBags:@"mixed,one" match:@"ANY ids == %@" arguments:[[[CPUUID alloc] initWithUUIDString:@"00000000-0000-0000-0000-00000000000A"]] inContext:context];
    [self assert:@"" equals:mismatches.join(@"\n")];
}

/* A SUBQUERY over no array at all counts nil, as Foundation has it in
   memory: != 0 holds for it, == 0 and < 1 do not, == nil does.
   Cappuccino's _CPSubqueryExpression answers an empty array for no
   collection, which counts 0. */
- (void)foundation_testASubqueryOverNoArrayCountsNil
{
    mismatches = [];

    var context = [self filledBagsWithAbsent:YES];

    [self assertBags:@"absent,mixed,several" match:@"SUBQUERY(tags, $t, $t != 'a').@count != 0" arguments:nil inContext:context];
    [self assertBags:@"empty,one" match:@"SUBQUERY(tags, $t, $t != 'a').@count == 0" arguments:nil inContext:context];
    [self assertBags:@"empty,one" match:@"SUBQUERY(tags, $t, $t != 'a').@count < 1" arguments:nil inContext:context];
    [self assertBags:@"absent" match:@"SUBQUERY(tags, $t, $t != 'a').@count == nil" arguments:nil inContext:context];
    [self assert:@"" equals:mismatches.join(@"\n")];
}

@end
