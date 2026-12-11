/*
 * NTFolder+Notes.j
 * Notes, a sample of FreeCoreData for Cappuccino
 */

@import "NTFolder+CoreDataProperties.j"
@import "NTNote+Notes.j"

/* What a folder knows and does itself: the application's own, beside the
   properties momc generated (NTFolder+CoreDataProperties.j). */
@implementation NTFolder (Notes)

+ (NTFolder)newFolderNamed:(CPString)name inContext:(CPManagedObjectContext)context
{
    var folder = [CPEntityDescription insertNewObjectForEntityForName:@"Folder" inManagedObjectContext:context];

    [folder setName:name];

    return folder;
}

/* Every folder, by name. */
+ (CPArray)foldersInContext:(CPManagedObjectContext)context
{
    var request = [self fetchRequest];

    [request setSortDescriptors:[[CPSortDescriptor sortDescriptorWithKey:@"name" ascending:YES selector:@selector(caseInsensitiveCompare:)]]];

    return [context executeFetchRequest:request error:nil] || [];
}

- (NTNote)addNoteTitled:(CPString)title
{
    var note = [CPEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:[self managedObjectContext]];

    [note setTitle:title];
    [note setFolder:self];
    [note touch];

    return note;
}

/* Its notes with the words in their title or text (all of them for no
   words), the one changed last first: a fetch, as it would be of a store
   of any size. */
- (CPArray)notesMatching:(CPString)words
{
    var request = [NTNote fetchRequest],
        predicate = [CPPredicate predicateWithFormat:@"folder == %@", self];

    if ([words length] > 0)
        predicate = [CPCompoundPredicate andPredicateWithSubpredicates:[predicate,
            [CPPredicate predicateWithFormat:@"title CONTAINS[cd] %@ OR text CONTAINS[cd] %@", words, words]]];

    [request setPredicate:predicate];
    [request setSortDescriptors:[[CPSortDescriptor sortDescriptorWithKey:@"modified" ascending:NO]]];

    return [[self managedObjectContext] executeFetchRequest:request error:nil] || [];
}

/* A folder goes with its notes (the model's cascade). */
- (void)remove
{
    [[self managedObjectContext] deleteObject:self];
}

@end
