/*
 * SBReview+Staffbook.j
 * Staffbook, a sample of FreeCoreData for Cappuccino
 */

@import "SBReview+CoreDataProperties.j"

/* What a review knows itself, beside the properties momc generated
   (SBReview+CoreDataProperties.j). */
@implementation SBReview (Staffbook)

/* The reviews of an employee: what the editor's list is fetched with,
   in the editor's own context. */
+ (CPPredicate)predicateForReviewsOfEmployee:(SBEmployee)employee
{
    if (employee == nil)
        return [CPPredicate predicateWithValue:NO];

    return [CPPredicate predicateWithFormat:@"employee == %@", employee];
}

/* The order reviews are listed in: the latest first. */
+ (CPArray)sortDescriptors
{
    return [[CPSortDescriptor sortDescriptorWithKey:@"date" ascending:NO]];
}

@end
