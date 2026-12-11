@import <Foundation/Foundation.j>
@import <CoreData/CoreData.j>

/* The project's own class of a Category/Extension entity: momc generates
   its properties beside it, CGBBook+CoreDataProperties.j. */
@implementation CGBBook : CPManagedObject

- (CPString)shelfMark
{
    return [[self title] uppercaseString] + @"/" + [self pages];
}

@end
