/*
 * CDTestSupport.j
 * FreeCoreData for Cappuccino
 *
 * What the tests translated from FreeCoreData's lean on that Objective-J
 * does not have.
 */

@import <Foundation/Foundation.j>

/* What Objective-C's fast enumeration goes over, as an array: a
   dictionary's keys, a set's or an enumerator's objects, an array's own. */
function CDEach(aCollection)
{
    if (aCollection == nil)
        return [];

    if ([aCollection isKindOfClass:[CPDictionary class]])
        return [aCollection allKeys];

    if ([aCollection isKindOfClass:[CPArray class]])
        return [aCollection copy];

    if ([aCollection respondsToSelector:@selector(nextObject)])
    {
        var objects = [],
            object;

        while ((object = [aCollection nextObject]) != nil)
            objects.push(object);

        return objects;
    }

    return [aCollection allObjects];
}
