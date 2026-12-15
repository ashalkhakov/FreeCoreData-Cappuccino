/* This file is part of FreeCoreData for Cappuccino, a translation of
   FreeCoreData's CoreData/CDDistance.m.

   Copyright (c) 2026 the GNUstep CoreData port contributors.
   Released under the MIT license; see LICENSE. */

@import <Foundation/Foundation.j>

/* The distance between two points on the Earth, for predicates and sorts.

   A point is a composite attribute with a latitude and a longitude element
   (degrees, Double or Float), such as Place.location.  Its distance from a
   point is the function expression

       FUNCTION(location, 'cd_distanceToLatitude:longitude:', 46.52, 6.63)

   in metres, measured with the haversine formula on a sphere of radius
   6 371 008.8 m, the altitude ignored.  It is nil when the point has no
   latitude or longitude, and compares as nil does.

   It is the method below, on the composite's dictionary: the stores here
   answer a fetch in memory, where FreeCoreData's SQL stores write the
   expression as SQL.  A dictionary request can sort by an expression
   description of it: "the ten nearest". */

/* The function's selector name, as the expression has it. */
CDDistanceFunctionName = @"cd_distanceToLatitude:longitude:";

/* The sphere's radius, in metres: the mean radius of the Earth. */
CDDistanceEarthRadius = 6371008.8;

/* The distance in metres between two points given in degrees. */
function CDDistanceBetween(/* double */ latitude1, /* double */ longitude1, /* double */ latitude2, /* double */ longitude2)
{
    var radians = Math.PI / 180.0,
        phi1 = latitude1 * radians,
        phi2 = latitude2 * radians,
        halfLatitude = Math.sin((phi2 - phi1) / 2.0),
        halfLongitude = Math.sin((longitude2 - longitude1) * radians / 2.0),
        a = halfLatitude * halfLatitude + Math.cos(phi1) * Math.cos(phi2) * halfLongitude * halfLongitude;

    /* Rounding can carry a past 1 for points opposite each other. */
    return 2.0 * CDDistanceEarthRadius * Math.asin(Math.sqrt(Math.min(1.0, a)));
}

/* The expression for the distance of the point at keyPath - a composite
   with latitude and longitude - from the point given. */
function CDDistanceExpression(/* CPString */ keyPath, /* double */ latitude, /* double */ longitude)
{
    return [CPExpression expressionForFunction:[CPExpression expressionForKeyPath:keyPath]
                                  selectorName:CDDistanceFunctionName
                                     arguments:[[CPExpression expressionForConstantValue:latitude],
                                                [CPExpression expressionForConstantValue:longitude]]];
}

@implementation CPDictionary (CDDistance)

/* The distance in metres from the point this dictionary's "latitude" and
   "longitude" give to the one given, or nil when either is missing. */
- (CPNumber)cd_distanceToLatitude:(CPNumber)latitude longitude:(CPNumber)longitude
{
    var ownLatitude = [self objectForKey:@"latitude"],
        ownLongitude = [self objectForKey:@"longitude"];

    if (typeof ownLatitude !== "number" || typeof ownLongitude !== "number" ||
        typeof latitude !== "number" || typeof longitude !== "number")
        return nil;

    return CDDistanceBetween(ownLatitude, ownLongitude, latitude, longitude);
}

@end
