/*
 * NTNote+Notes.j
 * Notes, a sample of FreeCoreData for Cappuccino
 */

@import "NTNote+CoreDataProperties.j"

@implementation NTNote (Notes)

/* It was changed now. */
- (void)touch
{
    [self setModified:[CPDate date]];
}

- (void)rename:(CPString)title
{
    if ([self title] === title)
        return;

    [self setTitle:title];
    [self touch];
}

- (void)write:(CPString)text
{
    if (([self text] || @"") === (text || @""))
        return;

    [self setText:text];
    [self touch];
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

- (void)remove
{
    [[self managedObjectContext] deleteObject:self];
}

@end
