@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"

/* Decimal numbers as macOS archives them (a model's validation constants,
   Xcode's momc's): Tests/Fixtures/AppleDecimalNumbers.plist, NSKeyedArchiver's
   archive of a dictionary of them, in XML. Their class is named
   NSDecimalNumberPlaceholder, NSDecimalNumber only among its superclasses. */
@implementation CDArchivedDecimalNumberTest : OJTestCase

- (void)testMacOSsDecimalNumbersAreRead
{
    var path = process.cwd() + @"/Tests/Fixtures/AppleDecimalNumbers.plist",
        data = [CPData dataWithRawString:process.mainModule.require("fs").readFileSync(path, "utf8")],
        numbers = [CDModelUnarchiver objectWithData:data];

    [self assertNotNull:numbers];
    [self assert:0 equals:[numbers objectForKey:@"zero"]];
    [self assert:12.5 equals:[numbers objectForKey:@"price"]];
    [self assert:-0.25 equals:[numbers objectForKey:@"negative"]];
}

@end
