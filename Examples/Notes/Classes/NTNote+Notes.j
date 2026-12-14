/*
 * NTNote+Notes.j
 * Notes, a sample of FreeCoreData for Cappuccino
 */

@import "NTNote+CoreDataProperties.j"

@implementation NTNote (Notes)

/* The notes of a folder with the words in their title or text (all of
   them for no words; none for no folder): what a list of notes is
   fetched with, as it would be of a store of any size. */
+ (CPPredicate)predicateForNotesInFolder:(NTFolder)folder matching:(CPString)words
{
    if (folder == nil)
        return [CPPredicate predicateWithValue:NO];

    var predicate = [CPPredicate predicateWithFormat:@"folder == %@", folder];

    if ([words length] > 0)
        predicate = [CPCompoundPredicate andPredicateWithSubpredicates:[predicate,
            [CPPredicate predicateWithFormat:@"title CONTAINS[cd] %@ OR text CONTAINS[cd] %@", words, words]]];

    return predicate;
}

/* The order notes are listed in: the one changed last first. */
+ (CPArray)sortDescriptors
{
    return [[CPSortDescriptor sortDescriptorWithKey:@"modified" ascending:NO]];
}

/* A list shows when it was changed, and again when that changes. */
+ (CPSet)keyPathsForValuesAffectingModifiedDescription
{
    return [CPSet setWithObject:@"modified"];
}

/* It was changed now. */
- (void)touch
{
    [self setModified:[CPDate date]];
}

/* A note whose title or text is set to another was changed now, whoever
   sets it: a field bound to it, a table's cell, the application.  So the
   setters are the class's own, not the entity's. */
- (void)_setWriting:(CPString)value forKey:(CPString)key
{
    if (([self primitiveValueForKey:key] || @"") === (value || @""))
        return;

    [self willChangeValueForKey:key];
    [self setPrimitiveValue:value forKey:key];
    [self didChangeValueForKey:key];
    [self touch];
}

- (void)setTitle:(CPString)title
{
    [self _setWriting:title forKey:@"title"];
}

- (void)setText:(CPString)text
{
    [self _setWriting:text forKey:@"text"];
}

/* When it was changed, as a list shows it. */
- (CPString)modifiedDescription
{
    var modified = [self modified];

    if (modified == nil)
        return @"";

    var pad = function(number)
    {
        return (number < 10 ? @"0" : @"") + number;
    };

    return modified.getFullYear() + @"-" + pad(modified.getMonth() + 1) + @"-" + pad(modified.getDate()) + @" " +
           pad(modified.getHours()) + @":" + pad(modified.getMinutes());
}

@end
