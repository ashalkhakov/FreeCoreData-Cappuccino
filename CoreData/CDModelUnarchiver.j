/* This file is part of FreeCoreData for Cappuccino.
   Original file - FreeCoreData has none like it: there a compiled model
   is read by NSKeyedUnarchiver.

   Copyright (c) 2026 the GNUstep CoreData port contributors.
   Released under the MIT license; see LICENSE. */

@import <Foundation/Foundation.j>

@import "CPUUID.j"
@import "CPOrderedSet.j"
@import "CPFetchRequestExpression.j"

/* Reads a compiled model: the keyed archive momc writes (FreeCoreData's
   or Xcode's), as an XML property list.  It is NSKeyedArchiver's, so its
   classes are Foundation's and Core Data's by their NS names and its
   references are CF$UID dictionaries.  The model's own classes decode
   themselves - a CP class reads the keys its NS class wrote - and what
   Foundation archived is read here, by a class for each archived form
   that answers Cappuccino's object in its place. */

var CDArchiveUIDKey = @"CF$UID",
    CDCappuccinoUIDKey = @"CP$UID";

/* A reference is told by its key, which is Cappuccino's own after this. */
var renameReferences = function(/* plist */ value)
{
    if (value == nil || value.isa == nil)
        return;

    if ([value isKindOfClass:[CPDictionary class]])
    {
        var reference = [value objectForKey:CDArchiveUIDKey];

        if (reference != nil && [value count] === 1)
        {
            [value removeObjectForKey:CDArchiveUIDKey];
            [value setObject:reference forKey:CDCappuccinoUIDKey];
            return;
        }

        var keys = [value allKeys];

        for (var index = 0; index < keys.length; index++)
            renameReferences([value objectForKey:keys[index]]);
    }
    else if ([value isKindOfClass:[CPArray class]])
    {
        for (var index = 0; index < value.length; index++)
            renameReferences(value[index]);
    }
};

@implementation CDModelUnarchiver : CPObject

/* The archive's root object, or nil when the data is no keyed archive. */
+ (id)objectWithData:(CPData)data
{
    var archive = nil;

    try
    {
        archive = [data plistObject];
    }
    catch (exception)
    {
        return nil;
    }

    if (archive == nil || ![archive isKindOfClass:[CPDictionary class]] || [archive objectForKey:@"$objects"] == nil)
        return nil;

    renameReferences(archive);

    var unarchiver = [[CPKeyedUnarchiver alloc] initForReadingWithData:data],
        delegate = [[self alloc] init];

    [self _registerArchivedClassesWith:unarchiver];
    [unarchiver setDelegate:delegate];

    var root = [unarchiver decodeObjectForKey:@"root"];

    [unarchiver finishDecoding];

    return root;
}

/* Foundation's archived classes, by their names, each read as the form of
   its own that answers the Cappuccino object. */
+ (Object)_archivedClasses
{
    return {
            NSArray: CDArchivedArray, NSMutableArray: CDArchivedArray,
            NSDictionary: CDArchivedDictionary, NSMutableDictionary: CDArchivedDictionary,
            NSSet: CDArchivedSet, NSMutableSet: CDArchivedSet,
            NSOrderedSet: CDArchivedOrderedSet, NSMutableOrderedSet: CDArchivedOrderedSet,
            NSString: CDArchivedString, NSMutableString: CDArchivedString,
            NSData: CDArchivedData, NSMutableData: CDArchivedData,
            NSDate: CDArchivedDate,
            NSNull: CDArchivedNull,
            NSURL: CDArchivedURL,
            NSUUID: CDArchivedUUID,
            NSDecimalNumber: CDArchivedDecimalNumber,
            NSSortDescriptor: CDArchivedSortDescriptor,

            NSComparisonPredicate: CDArchivedComparisonPredicate,
            NSCompoundPredicate: CDArchivedCompoundPredicate,
            NSTruePredicate: CDArchivedTruePredicate,
            NSFalsePredicate: CDArchivedFalsePredicate,

            NSComparisonPredicateOperator: CDArchivedPredicateOperator,
            NSEqualityPredicateOperator: CDArchivedPredicateOperator,
            NSStringPredicateOperator: CDArchivedPredicateOperator,
            NSSubstringPredicateOperator: CDArchivedPredicateOperator,
            NSLikePredicateOperator: CDArchivedPredicateOperator,
            NSMatchingPredicateOperator: CDArchivedPredicateOperator,
            NSInPredicateOperator: CDArchivedPredicateOperator,
            NSBetweenPredicateOperator: CDArchivedPredicateOperator,

            NSConstantValueExpression: CDArchivedConstantValueExpression,
            NSSelfExpression: CDArchivedSelfExpression,
            NSKeyPathSpecifierExpression: CDArchivedKeyPathSpecifierExpression,
            NSKeyPathExpression: CDArchivedKeyPathExpression,
            NSFunctionExpression: CDArchivedFunctionExpression,
            NSVariableExpression: CDArchivedVariableExpression,
            NSAggregateExpression: CDArchivedAggregateExpression,
            NSFetchRequestExpression: CPFetchRequestExpression
        };
}

+ (void)_registerArchivedClassesWith:(CPKeyedUnarchiver)unarchiver
{
    var classes = [self _archivedClasses];

    for (var name in classes)
        if (classes.hasOwnProperty(name))
            [unarchiver setClass:classes[name] forClassName:name];
}

/* A class archived under a name of its own (Apple's
   NSDecimalNumberPlaceholder) is read as the first of its superclasses that
   has an archived form; else a class of the model's is Cappuccino's of the
   same name: CP for NS. */
- (Class)unarchiver:(CPKeyedUnarchiver)unarchiver cannotDecodeObjectOfClassName:(CPString)name originalClasses:(CPArray)classNames
{
    var names = [name].concat(classNames || []),
        archived = [[self class] _archivedClasses];

    for (var index = 0; index < names.length; index++)
        if (archived.hasOwnProperty(names[index]))
            return archived[names[index]];

    for (var index = 0; index < names.length; index++)
    {
        var aClass = [names[index] hasPrefix:@"NS"] ? CPClassFromString(@"CP" + names[index].substring(2)) : Nil;

        if (aClass != Nil)
            return aClass;
    }

    return Nil;
}

@end

/* ------------------------------------------------------------------ */
/* Foundation's archived forms */
/* ------------------------------------------------------------------ */

/* The archived forms are never themselves in the object graph: each
   answers, from -initWithCoder:, the object that takes its place. */
@implementation CDArchivedObject : CPObject

+ (CPArray)_objectsOf:(CPCoder)coder forKey:(CPString)key
{
    /* an array of references decodes as its objects */
    return [coder decodeObjectForKey:key] || [];
}

@end

@implementation CDArchivedArray : CDArchivedObject

- (id)initWithCoder:(CPCoder)coder
{
    return [CPMutableArray arrayWithArray:[CDArchivedObject _objectsOf:coder forKey:@"NS.objects"]];
}

@end

@implementation CDArchivedDictionary : CDArchivedObject

- (id)initWithCoder:(CPCoder)coder
{
    var keys = [CDArchivedObject _objectsOf:coder forKey:@"NS.keys"],
        objects = [CDArchivedObject _objectsOf:coder forKey:@"NS.objects"],
        dictionary = [CPMutableDictionary dictionary];

    for (var index = 0; index < keys.length; index++)
        [dictionary setObject:objects[index] forKey:keys[index]];

    return dictionary;
}

@end

@implementation CDArchivedSet : CDArchivedObject

- (id)initWithCoder:(CPCoder)coder
{
    return [CPMutableSet setWithArray:[CDArchivedObject _objectsOf:coder forKey:@"NS.objects"]];
}

@end

@implementation CDArchivedOrderedSet : CDArchivedObject

- (id)initWithCoder:(CPCoder)coder
{
    var objects = [CDArchivedObject _objectsOf:coder forKey:@"NS.objects"];

    /* Apple's has a key for each member. */
    for (var index = 0; [coder containsValueForKey:@"NS.object." + index]; index++)
        objects.push([coder decodeObjectForKey:@"NS.object." + index]);

    return [CPMutableOrderedSet orderedSetWithArray:objects];
}

@end

@implementation CDArchivedString : CDArchivedObject

- (id)initWithCoder:(CPCoder)coder
{
    if ([coder containsValueForKey:@"NS.string"])
        return [coder decodeObjectForKey:@"NS.string"];

    var bytes = [coder decodeObjectForKey:@"NS.bytes"];

    return (bytes != nil) ? decodeURIComponent(escape(String.fromCharCode.apply(null, [bytes bytes]))) : @"";
}

@end

@implementation CDArchivedData : CDArchivedObject

- (id)initWithCoder:(CPCoder)coder
{
    var data = [coder decodeObjectForKey:@"NS.data"];

    if (data == nil)
        data = [coder decodeObjectForKey:@"NS.bytes"];

    return (data != nil) ? data : [CPData data];
}

@end

@implementation CDArchivedDate : CDArchivedObject

- (id)initWithCoder:(CPCoder)coder
{
    /* seconds since the first of January 2001 */
    return [CPDate dateWithTimeIntervalSinceReferenceDate:[coder decodeDoubleForKey:@"NS.time"]];
}

@end

@implementation CDArchivedNull : CDArchivedObject

- (id)initWithCoder:(CPCoder)coder
{
    return [CPNull null];
}

@end

@implementation CDArchivedURL : CDArchivedObject

- (id)initWithCoder:(CPCoder)coder
{
    var base = [coder decodeObjectForKey:@"NS.base"],
        relative = [coder decodeObjectForKey:@"NS.relative"];

    return (base != nil) ? [CPURL URLWithString:relative relativeToURL:base] : [CPURL URLWithString:relative];
}

@end

@implementation CDArchivedUUID : CDArchivedObject

- (id)initWithCoder:(CPCoder)coder
{
    var bytes = [[coder decodeObjectForKey:@"NS.uuidbytes"] bytes],
        hex = @"";

    for (var index = 0; index < 16; index++)
    {
        var octet = (bytes[index] || 0).toString(16);

        hex += (octet.length < 2 ? "0" : "") + octet;

        if (index === 3 || index === 5 || index === 7 || index === 9)
            hex += "-";
    }

    return [[CPUUID alloc] initWithUUIDString:hex];
}

@end

@implementation CDArchivedDecimalNumber : CDArchivedObject

- (id)initWithCoder:(CPCoder)coder
{
    /* The mantissa's 16-bit words, in the byte order the archive names
       (1 is little-endian), times ten to the exponent. */
    var bytes = [[coder decodeObjectForKey:@"NS.mantissa"] bytes] || [],
        littleEndian = [coder decodeIntForKey:@"NS.mantissa.bo"] !== 2,
        length = [coder decodeIntForKey:@"NS.length"],
        mantissa = 0;

    for (var word = length - 1; word >= 0; word--)
    {
        var low = bytes[word * 2 + (littleEndian ? 0 : 1)] || 0,
            high = bytes[word * 2 + (littleEndian ? 1 : 0)] || 0;

        mantissa = mantissa * 65536 + high * 256 + low;
    }

    /* through the decimal string, so that 12 x 10^-1 is 1.2 exactly */
    var value = parseFloat(mantissa + "e" + [coder decodeIntForKey:@"NS.exponent"]);

    return [coder decodeBoolForKey:@"NS.negative"] ? -value : value;
}

@end

@implementation CDArchivedSortDescriptor : CDArchivedObject

- (id)initWithCoder:(CPCoder)coder
{
    var key = [coder decodeObjectForKey:@"NSKey"],
        ascending = [coder decodeBoolForKey:@"NSAscending"],
        selectorName = [coder decodeObjectForKey:@"NSSelector"];

    if (selectorName != nil && selectorName !== @"compare:")
        return [CPSortDescriptor sortDescriptorWithKey:key ascending:ascending selector:CPSelectorFromString(selectorName)];

    return [CPSortDescriptor sortDescriptorWithKey:key ascending:ascending];
}

@end

/* ------------------------------------------------------------------ */
/* Predicates and expressions */
/* ------------------------------------------------------------------ */

/* What a comparison is made with, which Foundation archives as an object
   of its own: kept until the predicate that holds it is read. */
@implementation CDArchivedPredicateOperator : CPObject
{
    int _type      @accessors(getter=type);
    int _modifier  @accessors(getter=modifier);
    int _options   @accessors(getter=options);
}

- (id)initWithCoder:(CPCoder)coder
{
    _type = [coder decodeIntForKey:@"NSOperatorType"];
    _modifier = [coder decodeIntForKey:@"NSModifier"];
    _options = [coder containsValueForKey:@"NSOptions"] ? [coder decodeIntForKey:@"NSOptions"] : [coder decodeIntForKey:@"NSFlags"];

    return self;
}

@end

@implementation CDArchivedComparisonPredicate : CDArchivedObject

- (id)initWithCoder:(CPCoder)coder
{
    var comparison = [coder decodeObjectForKey:@"NSPredicateOperator"];

    return [CPComparisonPredicate predicateWithLeftExpression:[coder decodeObjectForKey:@"NSLeftExpression"]
                                              rightExpression:[coder decodeObjectForKey:@"NSRightExpression"]
                                                     modifier:[comparison modifier] || 0
                                                         type:[comparison type] || 0
                                                      options:[comparison options] || 0];
}

@end

@implementation CDArchivedCompoundPredicate : CDArchivedObject

- (id)initWithCoder:(CPCoder)coder
{
    return [[CPCompoundPredicate alloc] initWithType:[coder decodeIntForKey:@"NSCompoundPredicateType"]
                                       subpredicates:[coder decodeObjectForKey:@"NSSubpredicates"]];
}

@end

@implementation CDArchivedTruePredicate : CDArchivedObject

- (id)initWithCoder:(CPCoder)coder
{
    return [CPPredicate predicateWithValue:YES];
}

@end

@implementation CDArchivedFalsePredicate : CDArchivedObject

- (id)initWithCoder:(CPCoder)coder
{
    return [CPPredicate predicateWithValue:NO];
}

@end

@implementation CDArchivedConstantValueExpression : CDArchivedObject

- (id)initWithCoder:(CPCoder)coder
{
    /* A class for a constant is the functions' own: what a function
       expression of Foundation's is sent to. */
    if ([coder containsValueForKey:@"NSConstantValueClassName"])
        return [CPExpression expressionForConstantValue:[CPPredicateUtilities class]];

    return [CPExpression expressionForConstantValue:[coder decodeObjectForKey:@"NSConstantValue"]];
}

@end

@implementation CDArchivedSelfExpression : CDArchivedObject

- (id)initWithCoder:(CPCoder)coder
{
    return [CPExpression expressionForEvaluatedObject];
}

@end

/* A key path's name, the argument of the expression that follows it. */
@implementation CDArchivedKeyPathSpecifierExpression : CDArchivedObject

- (id)initWithCoder:(CPCoder)coder
{
    return [CPExpression expressionForConstantValue:[coder decodeObjectForKey:@"NSKeyPath"]];
}

@end

@implementation CDArchivedKeyPathExpression : CDArchivedObject

- (id)initWithCoder:(CPCoder)coder
{
    var operand = [coder decodeObjectForKey:@"NSOperand"],
        args = [coder decodeObjectForKey:@"NSArguments"],
        keyPath = [args count] ? [args[0] constantValue] : [coder decodeObjectForKey:@"NSKeyPath"];

    /* the key path of what another expression answers, when it is not
       the evaluated object's own */
    if (operand != nil && [operand expressionType] === CPKeyPathExpressionType)
        return [CPExpression expressionForKeyPath:[operand keyPath] + @"." + keyPath];

    /* or of what a variable or a function answers: a mapping model's
       $source.text, $manager.sourceContext */
    if (operand != nil && [operand expressionType] !== CPEvaluatedObjectExpressionType)
        return [CPExpression expressionForFunction:operand selectorName:@"valueForKeyPath:" arguments:[[CPExpression expressionForConstantValue:keyPath]]];

    return [CPExpression expressionForKeyPath:keyPath];
}

@end

@implementation CDArchivedFunctionExpression : CDArchivedObject

- (id)initWithCoder:(CPCoder)coder
{
    var operand = [coder decodeObjectForKey:@"NSOperand"],
        selectorName = [coder decodeObjectForKey:@"NSSelectorName"],
        args = [coder decodeObjectForKey:@"NSArguments"] || [];

    if (operand == nil || ([operand expressionType] === CPConstantValueExpressionType && [operand constantValue] === [CPPredicateUtilities class]))
        return [CPExpression expressionForFunction:selectorName arguments:args];

    return [CPExpression expressionForFunction:operand selectorName:selectorName arguments:args];
}

@end

@implementation CDArchivedVariableExpression : CDArchivedObject

- (id)initWithCoder:(CPCoder)coder
{
    return [CPExpression expressionForVariable:[coder decodeObjectForKey:@"NSVariable"]];
}

@end

@implementation CDArchivedAggregateExpression : CDArchivedObject

- (id)initWithCoder:(CPCoder)coder
{
    return [CPExpression expressionForAggregate:[coder decodeObjectForKey:@"NSCollection"]];
}

@end
