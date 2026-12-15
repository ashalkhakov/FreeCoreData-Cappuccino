/* This file is part of FreeCoreData for Cappuccino, a translation of
   FreeCoreData's CoreData/NSCompositeAttributeDescription.m.

   Copyright (c) 2026 the GNUstep CoreData port contributors.
   Released under the MIT license; see LICENSE. */

@import <Foundation/Foundation.j>

@import "CPAttributeDescription.j"

/* An attribute made of other attributes, its elements (Apple: macOS 14,
   iOS 17).  Its value is a dictionary of the elements' values by their
   names, and nil when it has none; an element may itself be a composite,
   whose value is then a dictionary within it.  A key path through it,
   "location.latitude", works in a predicate and a sort descriptor as an
   attribute's own name does.

   Unlike Apple's, whose atomic stores refuse a model with a composite
   attribute ("Core Data provided atomic stores do not support composite
   attributes", seen on macOS), the stores here keep one: the in-memory
   store as the dictionary, the JSON and IndexedDB stores an element at a
   time, each as its own type is kept (CDJSONPersistentStore.j). */
@implementation CPCompositeAttributeDescription : CPAttributeDescription
{
    CPArray _elements;
}

- (id)init
{
    if ((self = [super init]) == nil)
        return nil;

    _attributeType = CPCompositeAttributeType;

    return self;
}

- (id)initWithCoder:(CPCoder)coder
{
    if ((self = [super initWithCoder:coder]) == nil)
        return nil;

    _attributeType = CPCompositeAttributeType;
    _elements = [[coder decodeObjectForKey:@"NSCompositeElements"] copy];

    return self;
}

- (void)encodeWithCoder:(CPCoder)coder
{
    [super encodeWithCoder:coder];

    if (_elements != nil)
        [coder encodeObject:_elements forKey:@"NSCompositeElements"];
}

- (CPString)description
{
    return [CPString stringWithFormat:@"<CPCompositeAttributeDescription: %@ (%@)>", [self name], [[_elements valueForKey:@"name"] componentsJoinedByString:@", "]];
}

/* As Apple's: a dictionary, whatever the model says - Cappuccino's. */
- (CPString)attributeValueClassName
{
    return @"CPDictionary";
}

/* As Apple's: a dictionary of the elements' values, and nothing else -
   not even nil. */
- (void)setDefaultValue:(id)value
{
    if (value == nil || value.isa == nil || ![value isKindOfClass:[CPDictionary class]])
        [CPException raise:CPInvalidArgumentException format:@"Unsupported default value for composite. Must be an NSDictionary."];

    [super setDefaultValue:value];
}

/* The elements: attribute descriptions, composites among them.  An
   element belongs to no entity. */
- (CPArray)elements
{
    return _elements;
}

- (void)setElements:(CPArray)value
{
    if ([_entity _hasBeenInstantiated])
    {
        CPLog(@"Attempt to modify entity after instantiating it.");
        return;
    }

    _elements = [value copy];
}

/* The elements are part of the hash: a composite whose elements change is
   another attribute, which a store has to migrate.  An element's hash is
   written as FreeCoreData's is on GNUstep, an NSData's description there:
   <xxxxxxxx xxxxxxxx xxxxxxxx xxxxxxxx>. */
- (void)_appendVersionHashComponents:(CPMutableArray)components
{
    [super _appendVersionHashComponents:components];

    for (var index = 0; index < [_elements count]; index++)
    {
        var bytes = [[_elements[index] versionHash] bytes],
            hex = @"";

        for (var each = 0; each < bytes.length; each++)
            hex += ((each > 0 && each % 4 === 0) ? " " : "") + (bytes[each] < 16 ? "0" : "") + bytes[each].toString(16);

        [components addObject:@"<" + hex + @">"];
    }
}

@end
