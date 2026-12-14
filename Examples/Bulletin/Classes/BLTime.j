/*
 * BLTime.j
 * Bulletin, a sample of FreeCoreData for Cappuccino
 */

@import <Foundation/Foundation.j>

/* A moment as a list shows it: its time of day. */
function BLTimeOfDay(/* CPDate */ date)
{
    if (date == nil)
        return @"";

    var pad = function(number)
    {
        return (number < 10 ? @"0" : @"") + number;
    };

    return pad(date.getHours()) + @":" + pad(date.getMinutes()) + @":" + pad(date.getSeconds());
}
