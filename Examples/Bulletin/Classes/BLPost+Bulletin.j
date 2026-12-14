/*
 * BLPost+Bulletin.j
 * Bulletin, a sample of FreeCoreData for Cappuccino
 *
 * What a post knows and decides.  The class and its accessors are
 * momc's, generated from the model (BLPost+CoreData*.j); "text" is
 * marked Preserve After Deletion there, so the history's change for a
 * deleted post carries its last text in its tombstone.
 */

@import "BLPost+CoreDataProperties.j"
@import "BLTime.j"

@implementation BLPost (Bulletin)

/* The order a board lists its posts in: as they were written, and those
   of one moment (two tabs can write at once) by their author and their
   words, so that every board lists them the same. */
+ (CPArray)sortDescriptors
{
    return [[CPSortDescriptor sortDescriptorWithKey:@"createdAt" ascending:YES],
            [CPSortDescriptor sortDescriptorWithKey:@"author" ascending:YES],
            [CPSortDescriptor sortDescriptorWithKey:@"text" ascending:YES]];
}

/* A post of the author's, written now; nil for words that are none:
   there is no empty post. */
+ (BLPost)newPostWithText:(CPString)text author:(CPString)author inContext:(CPManagedObjectContext)context
{
    var words = [(text || @"") stringByTrimmingCharactersInSet:[CPCharacterSet whitespaceCharacterSet]];

    if (![words length])
        return nil;

    var post = [CPEntityDescription insertNewObjectForEntityForName:@"Post" inManagedObjectContext:context];

    [post setText:words];
    [post setAuthor:author];
    [post setCreatedAt:[CPDate date]];

    return post;
}

+ (CPSet)keyPathsForValuesAffectingTimeDescription
{
    return [CPSet setWithObject:@"createdAt"];
}

/* When it was written, as a board shows it. */
- (CPString)timeDescription
{
    return BLTimeOfDay([self createdAt]);
}

@end
