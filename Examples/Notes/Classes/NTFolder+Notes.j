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

/* Whether there is a folder at all. */
+ (BOOL)hasFoldersInContext:(CPManagedObjectContext)context
{
    return [context countForFetchRequest:[self fetchRequest] error:nil] > 0;
}

/* The order folders are listed in: by name. */
+ (CPArray)sortDescriptors
{
    return [[CPSortDescriptor sortDescriptorWithKey:@"name" ascending:YES selector:@selector(caseInsensitiveCompare:)]];
}

- (NTNote)addNoteTitled:(CPString)title
{
    var note = [CPEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:[self managedObjectContext]];

    [note setTitle:title];
    [note setFolder:self];

    return note;
}

@end
