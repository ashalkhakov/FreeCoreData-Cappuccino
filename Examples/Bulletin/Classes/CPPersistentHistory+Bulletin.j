/*
 * CPPersistentHistory+Bulletin.j
 * Bulletin, a sample of FreeCoreData for Cappuccino
 *
 * How the history's own objects are shown in the log: the History
 * window's columns are bound to these.
 */

@import <Foundation/Foundation.j>
@import <CoreData/CoreData.j>

@import "BLTime.j"

@implementation CPPersistentHistoryChange (Bulletin)

/* One change in a few signs: +Post, ~Post(text), −Post (was “…”). */
- (CPString)summary
{
    var entityName = [[[self changedObjectID] entity] name];

    switch ([self changeType])
    {
        case CPPersistentHistoryChangeTypeInsert:
            return @"+" + entityName;

        case CPPersistentHistoryChangeTypeUpdate:
            var names = [[[[self updatedProperties] allObjects] valueForKey:@"name"] sortedArrayUsingSelector:@selector(compare:)];

            return @"~" + entityName + ([names count] > 0 ? @"(" + [names componentsJoinedByString:@","] + @")" : @"");

        case CPPersistentHistoryChangeTypeDelete:
            /* The model marks Post.text Preserve After Deletion, so the
               deletion's tombstone still has the words. */
            var lastText = [[self tombstone] objectForKey:@"text"];

            return @"−" + entityName + (lastText != nil ? @" (was “" + lastText + @"”)" : @"");
    }

    return @"?";
}

@end

@implementation CPPersistentHistoryTransaction (Bulletin)

/* Who wrote it, as the log shows it. */
- (CPString)authorName
{
    return [self author] || @"?";
}

- (CPString)timeDescription
{
    return BLTimeOfDay([self timestamp]);
}

/* Its changes, one after another, tombstones included. */
- (CPString)changesSummary
{
    return [[[self changes] valueForKey:@"summary"] componentsJoinedByString:@"  "];
}

@end
