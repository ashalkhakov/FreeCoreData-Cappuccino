/*
 * CPManagedObjectID.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/NSManagedObjectID.m.
 * Copyright (c) 2008 Dan Knapp
 * Portions Copyright (c) Christopher J. W. Lloyd / Cocotron Project (https://github.com/cjwl/cocotron)
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

@import <Foundation/Foundation.j>

@import "CoreDataUtilities.j"
@import "CPUUID.j"
@import "CDValueMap.j"

@class CPEntityDescription
@class CPPersistentStore

/* The reference object may be any copyable value - Apple's stores use
   numbers and strings, and custom incremental stores may use data (an
   OData-backed store keying rows by JSON, for example).  Verified on
   macOS: Apple's URI carries "p" + the reference's -description for
   every reference type, escaped with standard URL *path* rules - so
   spaces and braces are percent-escaped while "/" survives, and a
   reference containing "/" therefore spans path components. */
function URIComponentFromReferenceObject(reference)
{
    var description = (typeof reference === "object" && reference !== null && reference.isa) ? [reference description] : String(reference);

    return _CPCoreDataStringByAddingPathPercentEncoding(@"p" + description);
}

/* -stringByAddingPercentEncodingWithAllowedCharacters: with
   URLPathAllowedCharacterSet: everything but the letters, the digits and
   !$&'()*+,-./:=@_~ is escaped, as its UTF-8. */
function _CPCoreDataStringByAddingPathPercentEncoding(/* CPString */ aString)
{
    return aString.replace(/[^A-Za-z0-9!$&'()*+,\-.\/:=@_~]+/g, function(run)
    {
        return encodeURIComponent(run).replace(/[!'()*]/g, function(character)
        {
            return "%" + character.charCodeAt(0).toString(16).toUpperCase();
        });
    });
}

@implementation CPManagedObjectID : CPObject
{
    CPEntityDescription _entity;
    BOOL                _isTemporaryID;
    CPString            _storeIdentifier;
    id                  _referenceObject;
    CPPersistentStore   _persistentStore;
    CPString            _valueUID;   /* its UID while it is permanent, made when first asked */
}

- (id)initWithEntity:(CPEntityDescription)entity
{
    if (self = [super init])
    {
        _entity = entity;
        _isTemporaryID = YES;
        _storeIdentifier = nil;
        _referenceObject = [[CPUUID UUID] UUIDString];
    }

    return self;
}

/* As on Apple, a permanent object ID is equal to another for the same
   row: of the same entity, in the same store, with an equal reference
   object - whichever instance a store gave.  A temporary ID is equal only
   to itself.  An ID never changes once made: an inserted object takes the
   permanent ID its store gives it (see CPManagedObjectContext), so the UID
   stays what it was when the ID went into a set or a map.

   The UID is what -hash is on FreeCoreData: sets, and CDValueMap, find an
   ID by it.  It names the store by its identifier, as -isEqual: does: an
   ID that another coordinator's store on the same database gave finds the
   row here. */
- (CPString)UID
{
    if (_isTemporaryID || _referenceObject == nil)
        return [super UID];

    if (_valueUID == nil)
        _valueUID = @"CPManagedObjectID\x1f" + ((_storeIdentifier != nil) ? _storeIdentifier : [_persistentStore UID]) +
                    @"\x1f" + [_entity name] + @"\x1f" + CDValueMapKey(_referenceObject);

    return _valueUID;
}

- (BOOL)isEqual:(id)other
{
    if (other === self)
        return YES;
    if (![other isKindOfClass:[CPManagedObjectID class]])
        return NO;

    if (_isTemporaryID || other._isTemporaryID || _referenceObject == nil)
        return NO;
    if (_entity !== other._entity && ![[_entity name] isEqualToString:[other._entity name]])
        return NO;
    if (_persistentStore !== other._persistentStore && ![_storeIdentifier isEqual:other._storeIdentifier])
        return NO;

    return CDValueMapKey(_referenceObject) === CDValueMapKey(other._referenceObject);
}

- (id)copy
{
    return self;
}

- (CPEntityDescription)entity
{
    return _entity;
}

- (CPString)storeIdentifier
{
    return _storeIdentifier;
}

- (BOOL)isTemporaryID
{
    return _isTemporaryID;
}

/* Do not use referenceObject directly except for debugging.
   Use -[CPAtomicStore referenceObjectForObjectID:] as this needs to unique the ID. */
- (id)referenceObject
{
    return _referenceObject;
}

- (CPURL)URIRepresentation
{
    var host = _isTemporaryID ? @"" : _storeIdentifier,
        string = @"x-coredata://" + ((host != nil) ? host : @"") + @"/" +
                 _CPCoreDataStringByAddingPathPercentEncoding([_entity name]) + @"/" +
                 URIComponentFromReferenceObject(_referenceObject);

    return [CPURL URLWithString:string];
}

- (CPPersistentStore)persistentStore
{
    return _persistentStore;
}

- (void)setStoreIdentifier:(CPString)value
{
    _storeIdentifier = [value copy];
    _valueUID = nil;
}

- (void)setReferenceObject:(id)value
{
    _isTemporaryID = NO;
    _referenceObject = value;
    _valueUID = nil;
}

- (void)setPersistentStore:(CPPersistentStore)store
{
    _persistentStore = store;
    _valueUID = nil;
}

- (CPString)description
{
    return [CPString stringWithFormat:@"<%@ %@ temp=%d, ref=%@>", CPStringFromClass([self class]), [super UID], _isTemporaryID ? 1 : 0, _referenceObject];
}

@end
