/*
 * SBChartView.j
 * Staffbook, a sample of FreeCoreData for Cappuccino
 */

@import <Foundation/Foundation.j>
@import <AppKit/AppKit.j>

var SBChartInset = 8.0,
    SBChartLabelWidth = 100.0,
    SBChartBarGap = 6.0;

/* A very simple horizontal bar chart: one bar a dictionary of label,
   value (a number) and detail (shown after the value).  Bars scale to
   the largest value; no bars draw a hint instead.  This is the one view
   of the application drawn in code. */
@implementation SBChartView : CPView
{
    CPArray _bars @accessors(getter=bars);
}

- (void)setBars:(CPArray)bars
{
    _bars = [bars copy];
    [self setNeedsDisplay:YES];
}

- (void)drawRect:(CGRect)dirtyRect
{
    var context = [[CPGraphicsContext currentContext] graphicsPort],
        bounds = [self bounds],
        count = [_bars count];

    CGContextSetFillColor(context, [CPColor whiteColor]);
    CGContextFillRect(context, bounds);
    CGContextSelectFont(context, [CPFont systemFontOfSize:11.0]);

    if (!count)
    {
        CGContextSetFillColor(context, [CPColor grayColor]);
        CGContextShowTextAtPoint(context, SBChartInset, SBChartInset + 8.0, @"No data yet - add employees, or insert sample data.");
        return;
    }

    var largest = 1.0;

    for (var index = 0; index < count; index++)
        largest = MAX(largest, [_bars[index] objectForKey:@"value"]);

    var rowHeight = MIN(24.0, (CGRectGetHeight(bounds) - 2.0 * SBChartInset) / count),
        barRoom = CGRectGetWidth(bounds) - SBChartLabelWidth - 90.0 - 2.0 * SBChartInset,
        y = SBChartInset;

    for (var index = 0; index < count; index++)
    {
        var bar = _bars[index],
            value = [bar objectForKey:@"value"],
            barRect = CGRectMake(SBChartInset + SBChartLabelWidth, y + 3.0, MAX(2.0, barRoom * value / largest), rowHeight - SBChartBarGap),
            middle = y + rowHeight / 2.0;

        /* text is drawn about its middle line */
        CGContextSetFillColor(context, [CPColor blackColor]);
        CGContextShowTextAtPoint(context, SBChartInset, middle, [bar objectForKey:@"label"]);

        CGContextSetFillColor(context, [CPColor colorWithHexString:@"3478F6"]);
        CGContextFillRect(context, barRect);

        CGContextSetFillColor(context, [CPColor grayColor]);
        CGContextShowTextAtPoint(context, CGRectGetMaxX(barRect) + 6.0, middle, Math.round(value) + @"  (" + ([bar objectForKey:@"detail"] || @"") + @")");

        y += rowHeight;
    }
}

@end
