/*
 * SBEmployee+Staffbook.j
 * Staffbook, a sample of FreeCoreData for Cappuccino
 */

@import "SBEmployee+CoreDataProperties.j"
@import "SBReview+Staffbook.j"

var SBSampleFirstNames = [@"Ada", @"Grace", @"Edsger", @"Barbara", @"Donald", @"Radia", @"Ken", @"Adele", @"Dennis", @"Frances"],
    SBSampleLastNames = [@"Lovelace", @"Hopper", @"Dijkstra", @"Liskov", @"Knuth", @"Perlman", @"Thompson", @"Goldberg", @"Ritchie", @"Allen"];

/* What an employee knows and does itself, and what the class knows of
   all of them: the application's own, beside the properties momc
   generated (SBEmployee+CoreDataProperties.j).  The controllers ask
   here for every request they execute. */
@implementation SBEmployee (Staffbook)

/* The one list every department popup and chart bar works from. */
+ (CPArray)departments
{
    return [@"Engineering", @"Design", @"Sales", @"Support", @"Operations"];
}

/* A new employee: hired today. */
+ (SBEmployee)newEmployeeInContext:(CPManagedObjectContext)context
{
    var employee = [CPEntityDescription insertNewObjectForEntityForName:@"Employee" inManagedObjectContext:context];

    [employee setHireDate:[CPDate date]];

    return employee;
}

/* The order the roster starts in: by name. */
+ (CPArray)sortDescriptors
{
    return [[CPSortDescriptor sortDescriptorWithKey:@"name" ascending:YES selector:@selector(caseInsensitiveCompare:)]];
}

/* The employees with the words in their name or department (nil, which
   is all of them, for no words).  It is over attributes only, so the
   roster filters with it and a batch request finds its rows with it. */
+ (CPPredicate)predicateForEmployeesMatching:(CPString)words
{
    var needle = [(words || @"") stringByTrimmingWhitespace];

    if ([needle length] == 0)
        return nil;

    return [CPPredicate predicateWithFormat:@"name CONTAINS[cd] %@ OR department CONTAINS[cd] %@", needle, needle];
}

/* --- the batch three --------------------------------------------------- */

/* CPBatchInsertRequest, the dictionary-handler flavour: the handler is
   given a dictionary a row, fills it and answers NO, or answers YES when
   there are no more (that dictionary is not inserted).  The rows go
   straight into the store: no managed objects, no validation.  Ten
   people, spread over the departments from where `existing` employees
   left off. */
+ (CPBatchInsertRequest)batchInsertRequestForSampleEmployeesAfter:(int)existing
{
    var departments = [self departments],
        row = 0;

    var request = [[CPBatchInsertRequest alloc] initWithEntityName:@"Employee" dictionaryHandler:function(/* CPMutableDictionary */ values)
    {
        if (row === SBSampleFirstNames.length)
            return YES;

        [values setObject:SBSampleFirstNames[row] + @" " + SBSampleLastNames[row] forKey:@"name"];
        [values setObject:departments[(existing + row) % departments.length] forKey:@"department"];
        [values setObject:52000 + ((existing + row) * 7150) % 48000 forKey:@"salary"];
        [values setObject:[CPDate dateWithTimeIntervalSinceNow:-(existing + row + 1) * 47.0 * 86400.0] forKey:@"hireDate"];
        row++;

        return NO;
    }];

    [request setResultType:CPBatchInsertRequestResultTypeObjectIDs];

    return request;
}

/* CPBatchUpdateRequest: every row the predicate finds (nil: every row)
   is given the department, without one of them being loaded. */
+ (CPBatchUpdateRequest)batchUpdateRequestMovingEmployeesMatching:(CPPredicate)predicate toDepartment:(CPString)department
{
    var request = [[CPBatchUpdateRequest alloc] initWithEntityName:@"Employee"];

    [request setPredicate:predicate];
    [request setPropertiesToUpdate:@{ @"department": [CPExpression expressionForConstantValue:department] }];
    [request setResultType:CPUpdatedObjectIDsResultType];

    return request;
}

/* CPBatchDeleteRequest: the rows a fetch request would find are deleted
   in the store, and no object is made of any. */
+ (CPBatchDeleteRequest)batchDeleteRequestForEmployeesMatching:(CPPredicate)predicate
{
    var fetch = [self fetchRequest];

    [fetch setPredicate:predicate];

    var request = [[CPBatchDeleteRequest alloc] initWithFetchRequest:fetch];

    [request setResultType:CPBatchDeleteResultTypeObjectIDs];

    return request;
}

/* --- the chart's figures ----------------------------------------------- */

/* Every employee's department and salary as plain rows: dictionaries, so
   no object is registered just to be counted. */
+ (CPFetchRequest)fetchRequestForSalaries
{
    var fetch = [self fetchRequest];

    [fetch setResultType:CPDictionaryResultType];
    [fetch setPropertiesToFetch:[@"department", @"salary"]];

    return fetch;
}

/* Of such rows, a dictionary for each department that has anybody, in
   the departments' order: its name (department), how many are in it
   (count) and what they earn on average (averageSalary). */
+ (CPArray)salarySummariesOfRows:(CPArray)rows
{
    var totals = {},
        counts = {};

    for (var index = 0; index < [rows count]; index++)
    {
        var department = [rows[index] objectForKey:@"department"];

        if (department == nil)
            continue;

        totals[department] = (totals[department] || 0) + ([rows[index] objectForKey:@"salary"] || 0);
        counts[department] = (counts[department] || 0) + 1;
    }

    var departments = [self departments],
        summaries = [];

    for (var index = 0; index < departments.length; index++)
    {
        var department = departments[index];

        if (!counts[department])
            continue;

        summaries.push(@{ @"department": department, @"count": counts[department], @"averageSalary": totals[department] / counts[department] });
    }

    return summaries;
}

/* --- one employee ------------------------------------------------------ */

/* For the roster's Reviews column: a column's binding applies its key
   path a row, so it cannot carry reviews.@count. */
+ (CPSet)keyPathsForValuesAffectingReviewCount
{
    return [CPSet setWithObject:@"reviews"];
}

- (CPNumber)reviewCount
{
    return [[self reviews] count] || 0;
}

/* An employee needs a name. */
- (BOOL)hasName
{
    return [[([self name] || @"") stringByTrimmingWhitespace] length] > 0;
}

/* A review of this employee, written now: dated today, rated in the
   middle (the model's default), nothing said yet.  It is in the
   employee's own context, so it is saved with the employee or not at
   all. */
- (SBReview)addReview
{
    var review = [CPEntityDescription insertNewObjectForEntityForName:@"Review" inManagedObjectContext:[self managedObjectContext]];

    [review setDate:[CPDate date]];
    [review setSummary:@""];
    [review setEmployee:self];

    return review;
}

@end
