@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"

/* What FreeCoreData's SQL stores were taught to answer as its stores in
   memory do (its Tests/NSSQLitePersistentStoreTests.m: arrays of values
   asked inside, text ordered by code point, a SUBQUERY over no
   collection; and its Backends' tests of counts), asked of the JSON store, which answers every fetch in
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

/* Companies and the people they employ, who have friends: a to-many with
   its to-one, and a to-many with a to-many. */
function staffModel()
{
    function entity(name)
    {
        var made = [[CPEntityDescription alloc] init];

        [made setName:name];
        [made setManagedObjectClassName:@"CPManagedObject"];

        return made;
    }

    function attribute(name, type)
    {
        var made = [[CPAttributeDescription alloc] init];

        [made setName:name];
        [made setAttributeType:type];
        [made setOptional:YES];

        return made;
    }

    function relationship(name, destination, toMany)
    {
        var made = [[CPRelationshipDescription alloc] init];

        [made setName:name];
        [made setDestinationEntity:destination];
        [made setOptional:YES];
        [made setMinCount:0];
        [made setMaxCount:toMany ? 0 : 1];
        [made setDeleteRule:CPNullifyDeleteRule];

        return made;
    }

    var company = entity(@"Company"),
        person = entity(@"Person"),
        employees = relationship(@"employees", person, YES),
        employer = relationship(@"employer", company, NO),
        friends = relationship(@"friends", person, YES),
        friendOf = relationship(@"friendOf", person, YES);

    [employees setInverseRelationship:employer];
    [employer setInverseRelationship:employees];
    [friends setInverseRelationship:friendOf];
    [friendOf setInverseRelationship:friends];

    [company setProperties:[attribute(@"name", CPStringAttributeType), employees]];
    [person setProperties:[attribute(@"name", CPStringAttributeType), attribute(@"age", CPInteger32AttributeType), employer, friends, friendOf]];

    var model = [[CPManagedObjectModel alloc] init];

    [model setEntities:[company, person]];

    return model;
}

/* count:(employees) or count:(SUBQUERY(employees, $e, ...)), the function
   over the collection - which is how ODataKit writes an OData any(), all()
   or $count - compared with a number. */
function countFunction(collection, format, operator, number)
{
    var counted = [CPExpression expressionForKeyPath:collection];

    if (format != nil)
        counted = [CPExpression expressionForSubquery:counted usingIteratorVariable:@"e" predicate:[CPPredicate predicateWithFormat:format]];

    return [CPComparisonPredicate predicateWithLeftExpression:[CPExpression expressionForFunction:@"count:" arguments:[counted]]
                                              rightExpression:[CPExpression expressionForConstantValue:number]
                                                     modifier:CPDirectPredicateModifier
                                                         type:operator
                                                      options:0];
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
   by code point, though its surrogates (U+D83D U+DE00) are before U+FF41. */
- (void)testTextPastTheBMPIsOrderedByCodePoint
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

/* And of Booleans, a member compared with YES and NO as a Boolean value
   is. */
- (void)testAnyAndAllOverArraysOfBooleans
{
    mismatches = [];

    var context = [self filledBagsWithAbsent:NO];

    [self assertBags:@"mixed,one" match:@"ANY flags == YES" arguments:nil inContext:context];
    [self assertBags:@"empty,several" match:@"ALL flags == NO" arguments:nil inContext:context];
    [self assertBags:@"mixed,several" match:@"ANY flags != YES" arguments:nil inContext:context];
    [self assert:@"" equals:mismatches.join(@"\n")];
}

/* The same with a bag that has no array: ANY holds for none of nothing,
   ALL and NONE for all of it. */
- (void)testAnyAllAndNoneOverNoArray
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
   memory: != 0 holds for it, == 0 and < 1 do not, == nil does. */
- (void)testASubqueryOverNoArrayCountsNil
{
    mismatches = [];

    var context = [self filledBagsWithAbsent:YES];

    [self assertBags:@"absent,mixed,several" match:@"SUBQUERY(tags, $t, $t != 'a').@count != 0" arguments:nil inContext:context];
    [self assertBags:@"empty,one" match:@"SUBQUERY(tags, $t, $t != 'a').@count == 0" arguments:nil inContext:context];
    [self assertBags:@"empty,one" match:@"SUBQUERY(tags, $t, $t != 'a').@count < 1" arguments:nil inContext:context];
    [self assertBags:@"absent" match:@"SUBQUERY(tags, $t, $t != 'a').@count == nil" arguments:nil inContext:context];
    [self assert:@"" equals:mismatches.join(@"\n")];
}

/* -- counts ------------------------------------------------------------ */

- (CPManagedObject)insert:(CPString)entityName named:(CPString)name in:(CPManagedObjectContext)context
{
    var object = [CPEntityDescription insertNewObjectForEntityForName:entityName inManagedObjectContext:context];

    [object setValue:name forKey:@"name"];

    return object;
}

- (CPManagedObject)insertPersonNamed:(CPString)name age:(int)age employer:(CPManagedObject)employer in:(CPManagedObjectContext)context
{
    var person = [self insert:@"Person" named:name in:context];

    [person setValue:age forKey:@"age"];

    if (employer != nil)
        [person setValue:employer forKey:@"employer"];

    return person;
}

- (void)assert:(CPString)entityName matching:(CPPredicate)predicate are:(CPArray)expected inContext:(CPManagedObjectContext)context
{
    [self assert:expected equals:[[self fetch:entityName in:context predicate:predicate sortedBy:@"name"] valueForKey:@"name"]
         message:[predicate predicateFormat]];
}

/* FreeCoreData's SQL stores' (Backends, testCountFunctionsOfARelationship):
   the function over a relationship counts as the key path's @count does,
   a SUBQUERY of it too, with the number on either side. */
- (void)testCountFunctionsOfARelationship
{
    var model = staffModel(),
        context = [self contextWithModel:model],
        mixed = [self insert:@"Company" named:@"Mixed" in:context],
        seniors = [self insert:@"Company" named:@"Seniors" in:context];

    [self insert:@"Company" named:@"Empty" in:context];
    [self insertPersonNamed:@"Ada" age:36 employer:mixed in:context];
    [self insertPersonNamed:@"Joan" age:44 employer:mixed in:context];
    [self insertPersonNamed:@"Grace" age:45 employer:seniors in:context];
    [self insertPersonNamed:@"alan" age:41 employer:seniors in:context];

    var idle = [self insertPersonNamed:@"Idle" age:30 employer:nil in:context],
        loner = [self insertPersonNamed:@"Loner" age:50 employer:nil in:context];

    [idle setValue:[CPSet setWithObject:loner] forKey:@"friends"];
    [self assertTrue:[context save:nil]];

    context = [self contextWithModel:model];

    [self assert:@"Company" matching:countFunction(@"employees", nil, CPEqualToPredicateOperatorType, 0) are:[@"Empty"] inContext:context];
    [self assert:@"Company" matching:countFunction(@"employees", nil, CPGreaterThanPredicateOperatorType, 1) are:[@"Mixed", @"Seniors"] inContext:context];
    [self assert:@"Company" matching:countFunction(@"employees", nil, CPNotEqualToPredicateOperatorType, 2) are:[@"Empty"] inContext:context];
    [self assert:@"Company" matching:countFunction(@"employees", @"$e.age > 40", CPEqualToPredicateOperatorType, 1) are:[@"Mixed"] inContext:context];
    [self assert:@"Company" matching:countFunction(@"employees", @"$e.age > 40", CPGreaterThanOrEqualToPredicateOperatorType, 2) are:[@"Seniors"] inContext:context];
    [self assert:@"Company" matching:countFunction(@"employees", @"$e.age > 40", CPLessThanPredicateOperatorType, 1) are:[@"Empty"] inContext:context];
    [self assert:@"Company" matching:countFunction(@"employees", @"$e.name == 'Ada' OR $e.name BEGINSWITH 'G'", CPLessThanOrEqualToPredicateOperatorType, 0)
             are:[@"Empty"] inContext:context];
    [self assert:@"Company" matching:countFunction(@"employees", @"$e.name IN {'alan', 'Joan'}", CPEqualToPredicateOperatorType, 1)
             are:[@"Mixed", @"Seniors"] inContext:context];
    [self assert:@"Company" matching:countFunction(@"employees", @"$e.age > 100", CPEqualToPredicateOperatorType, 0)
             are:[@"Empty", @"Mixed", @"Seniors"] inContext:context];

    /* Through a to-many with a to-many, and to the same entity. */
    [self assert:@"Person" matching:countFunction(@"friends", @"$e.age > 40", CPGreaterThanPredicateOperatorType, 0) are:[@"Idle"] inContext:context];
    [self assert:@"Person" matching:countFunction(@"friendOf", nil, CPGreaterThanPredicateOperatorType, 0) are:[@"Loner"] inContext:context];

    /* The number on the left. */
    var counted = countFunction(@"employees", @"$e.age > 40", CPGreaterThanPredicateOperatorType, 1);

    [self assert:@"Company"
        matching:[CPComparisonPredicate predicateWithLeftExpression:[counted rightExpression] rightExpression:[counted leftExpression]
                                                           modifier:CPDirectPredicateModifier type:CPLessThanPredicateOperatorType options:0]
             are:[@"Seniors"] inContext:context];
}

/* And testCountsAreComparedAsInMemory: a number that is not whole is not
   cut short, and the count through a to-one that is not set is nil, which
   no number but != holds for. */
- (void)testCountsAreComparedAsInMemory
{
    var model = staffModel(),
        context = [self contextWithModel:model],
        acme = [self insert:@"Company" named:@"Acme" in:context],
        alone = [self insert:@"Company" named:@"Alone" in:context];

    [self insertPersonNamed:@"Ada" age:36 employer:acme in:context];
    [self insertPersonNamed:@"Grace" age:45 employer:acme in:context];
    [self insertPersonNamed:@"Joan" age:44 employer:alone in:context];
    [self insertPersonNamed:@"Idle" age:30 employer:nil in:context];
    [self assertTrue:[context save:nil]];

    context = [self contextWithModel:model];

    var expected = [
            @"Company", @"employees.@count < 1.5", [@"Alone"],
            @"Company", @"employees.@count == 1.5", [],
            @"Company", @"employees.@count == 1.0", [@"Alone"],
            @"Person", @"employer.employees.@count == 2", [@"Ada", @"Grace"],
            @"Person", @"employer.employees.@count < 2", [@"Joan"],
            @"Person", @"employer.employees.@count == 0", [],
            @"Person", @"employer.employees.@count != 2", [@"Idle", @"Joan"],
            @"Person", @"SUBQUERY(employer.employees, $e, $e.age > 40).@count == 0", []
        ];

    for (var index = 0; index < expected.length; index += 3)
        [self assert:expected[index] matching:[CPPredicate predicateWithFormat:expected[index + 1]] are:expected[index + 2] inContext:context];

    /* As ODataKit asks it: of those there are. */
    var none = countFunction(@"employer.employees", @"$e.age > 44", CPEqualToPredicateOperatorType, 0);

    [self assert:@"Person"
        matching:[CPCompoundPredicate andPredicateWithSubpredicates:[[CPPredicate predicateWithFormat:@"employer != nil"], none]]
             are:[@"Joan"] inContext:context];
}

@end
