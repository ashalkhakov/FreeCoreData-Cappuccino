/*
 * SBValueTransformers.j
 * Staffbook, a sample of FreeCoreData for Cappuccino
 */

@import <Foundation/Foundation.j>

/* Between a number attribute and the text field that edits it, named by
   the value bindings of EmployeeEditor.xib (the salary, a review's
   rating): what is typed is a string, and the attribute is to have a
   number.

   CAPPUCCINO: this is a number formatter's work, and in Cocoa the field
   would have one in the XIB.  A CPNumberFormatter out of a cib makes
   CPDecimalNumbers of what is typed (generatesDecimalNumbers is YES, and
   nib2cib reads only the style and the bounds), and does not read its
   own grouping separator back: "61,000" is not a number to it. */
@implementation SBNumberTransformer : CPValueTransformer

+ (BOOL)allowsReverseTransformation
{
    return YES;
}

+ (Class)transformedValueClass
{
    return [CPString class];
}

- (id)transformedValue:(id)aValue
{
    return (aValue == nil) ? @"" : aValue + @"";
}

/* The number typed; nothing is the number it was not: 0. */
- (id)reverseTransformedValue:(id)aValue
{
    var number = parseFloat((aValue || @"") + @"");

    return isFinite(number) ? number : 0;
}

@end

[CPValueTransformer setValueTransformer:[[SBNumberTransformer alloc] init] forName:@"SBNumberTransformer"];
