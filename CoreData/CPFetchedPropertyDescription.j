/*
 * CPFetchedPropertyDescription.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSFetchedPropertyDescription.m.
 * Copyright (c) 2008 Dan Knapp
 * Portions Copyright (c) Christopher J. W. Lloyd / Cocotron Project (https://github.com/cjwl/cocotron)
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import "CPPropertyDescription.j"

@class CPFetchRequest

@implementation CPFetchedPropertyDescription : CPPropertyDescription
{
    CPFetchRequest _fetchRequest;
}

- (CPFetchRequest)fetchRequest
{
    return _fetchRequest;
}

- (void)setFetchRequest:(CPFetchRequest)value
{
    _fetchRequest = [value copy];
}

@end
