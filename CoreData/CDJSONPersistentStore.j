/* This file is part of FreeCoreData for Cappuccino.
   Original file - it stands where FreeCoreData has its XML store
   (CoreData/NSXMLPersistentStore.m), whose shape it follows.

   Copyright (c) 2026 the GNUstep CoreData port contributors.
   Released under the MIT license; see LICENSE. */

@import <Foundation/Foundation.j>

@import "CoreDataErrors.j"
@import "CPUUID.j"
@import "CPAtomicStoreCacheNode.j"
@import "CPAtomicStore.j"
@import "CPAttributeDescription.j"
@import "CPRelationshipDescription.j"

@class CPManagedObject
@global CPStoreTypeKey
@global CPStoreUUIDKey

/* An atomic store kept as one JSON document: in the browser's local
   storage, under the store's URL, or - under Node, for a file URL - in
   the file.  It is read whole when the store is added and written whole
   at each save, as an atomic store is.

     { "version": 1, "UUID": ..., "nextObjectID": 4, "metadata": {...},
       "objects": [ { "type": "Article", "id": "z1", "values": {...} } ] }

   A value is JSON's own where JSON has one, and tagged where it has not
   ({"$date": milliseconds}, {"$data": base64}, {"$uuid": ...}, ...); a
   to-one is ["Author", "z3"] and a to-many an array of those. */
CDJSONStoreType = @"JSON";

/* ------------------------------------------------------------------ */
/* Where the document is kept */
/* ------------------------------------------------------------------ */

var fileSystem = function(/* CPURL */ url)
{
    var environment = (typeof globalThis !== "undefined") ? globalThis : window;

    if (![url isFileURL] || !environment.process || !environment.process.versions || !environment.process.versions.node)
        return nil;

    return environment.process.mainModule ? environment.process.mainModule.require("fs") : nil;
};

var filePath = function(/* CPURL */ url)
{
    return decodeURIComponent([url path]);
};

/* What reading gives for something at the URL that is no document: a
   store made over it would write a new document in its place. */
CDJSONStoreUnreadable = {};

/* The document at the URL, nil when there is none, or
   CDJSONStoreUnreadable. */
CDJSONStoreReadDocument = function(/* CPURL */ url)
{
    var files = fileSystem(url),
        text = nil;

    try
    {
        if (files)
            text = files.existsSync(filePath(url)) ? files.readFileSync(filePath(url), "utf8") : nil;
        else
            text = window.localStorage.getItem([url absoluteString]);
    }
    catch (exception)
    {
        return nil;
    }

    if (text == nil || !text.length)
        return nil;

    try
    {
        var document = JSON.parse(text);

        return (document !== null && typeof document === "object" && !Array.isArray(document)) ? document : CDJSONStoreUnreadable;
    }
    catch (exception)
    {
        return CDJSONStoreUnreadable;
    }
};

var unreadableError = function(/* CPURL */ url)
{
    return [CPError errorWithDomain:CPCocoaErrorDomain code:CPPersistentStoreOpenError
                           userInfo:@{ CPLocalizedDescriptionKey: [CPString stringWithFormat:@"What is at %@ is not a store's document", [url absoluteString]] }];
};

CDJSONStoreWriteDocument = function(/* CPURL */ url, /* Object */ document)
{
    var files = fileSystem(url),
        text = JSON.stringify(document);

    try
    {
        if (files)
            files.writeFileSync(filePath(url), text, "utf8");
        else
            window.localStorage.setItem([url absoluteString], text);

        return YES;
    }
    catch (exception)
    {
        return NO;
    }
};

CDJSONStoreRemoveDocument = function(/* CPURL */ url)
{
    var files = fileSystem(url);

    try
    {
        if (files)
        {
            if (files.existsSync(filePath(url)))
                files.unlinkSync(filePath(url));
        }
        else
            window.localStorage.removeItem([url absoluteString]);

        return YES;
    }
    catch (exception)
    {
        return NO;
    }
};

/* ------------------------------------------------------------------ */
/* Values */
/* ------------------------------------------------------------------ */

var encodeValue = function(value)
{
    if (value == nil || value === [CPNull null])
        return null;

    if (typeof value === "string" || typeof value === "number" || typeof value === "boolean")
        return value;

    if ([value isKindOfClass:[CPDate class]])
        return { "$date": value.getTime() };

    if ([value isKindOfClass:[CPData class]])
        return { "$data": [value base64] };

    if ([value isKindOfClass:[CPUUID class]])
        return { "$uuid": [value UUIDString] };

    if ([value isKindOfClass:[CPURL class]])
        return { "$url": [value absoluteString] };

    if ([value isKindOfClass:[CPArray class]])
        return value.map(encodeValue);

    if ([value isKindOfClass:[CPSet class]])
        return { "$set": [value allObjects].map(encodeValue) };

    if ([value isKindOfClass:[CPDictionary class]])
    {
        var keys = [value allKeys],
            members = {};

        for (var index = 0; index < keys.length; index++)
            members[keys[index]] = encodeValue([value objectForKey:keys[index]]);

        return { "$dictionary": members };
    }

    return { "$description": [value description] };
};

var decodeValue = function(encoded)
{
    if (encoded === null || encoded === undefined)
        return nil;

    if (typeof encoded !== "object")
        return encoded;

    if (Array.isArray(encoded))
        return encoded.map(decodeValue);

    if ("$date" in encoded)
        return new Date(encoded["$date"]);

    if ("$data" in encoded)
        return [CPData dataWithBase64:encoded["$data"]];

    if ("$uuid" in encoded)
        return [[CPUUID alloc] initWithUUIDString:encoded["$uuid"]];

    if ("$url" in encoded)
        return [CPURL URLWithString:encoded["$url"]];

    if ("$set" in encoded)
        return [CPSet setWithArray:encoded["$set"].map(decodeValue)];

    if ("$dictionary" in encoded)
    {
        var members = encoded["$dictionary"],
            dictionary = [CPMutableDictionary dictionary];

        for (var key in members)
            if (members.hasOwnProperty(key))
                [dictionary setObject:decodeValue(members[key]) forKey:key];

        return dictionary;
    }

    return nil;
};

/* A transformable attribute's value is kept as its transformer's data. */
var encodeAttributeValue = function(/* CPAttributeDescription */ attribute, value)
{
    if (value == nil || value === [CPNull null])
        return null;

    if ([attribute attributeType] === CPTransformableAttributeType)
        return { "$transformed": [[attribute _dataFromTransformableValue:value] rawString] };

    return encodeValue(value);
};

var decodeAttributeValue = function(/* CPAttributeDescription */ attribute, encoded)
{
    if (encoded !== null && typeof encoded === "object" && "$transformed" in encoded)
        return [attribute _transformableValueFromData:[CPData dataWithRawString:encoded["$transformed"]]];

    return decodeValue(encoded);
};

/* ------------------------------------------------------------------ */
/* The store */
/* ------------------------------------------------------------------ */

@implementation CDJSONPersistentStore : CPAtomicStore
{
    Object _document;   /* what was read, until it is loaded */
    int    _nextReference;
    BOOL   _unreadable;
}

/* Where the document is kept: a subclass keeps it elsewhere
   (CDIndexedDBPersistentStore) and is of a type of its own. */
+ (CPString)_storeType
{
    return CDJSONStoreType;
}

+ (Object)_readDocumentAtURL:(CPURL)url
{
    return CDJSONStoreReadDocument(url);
}

+ (BOOL)_writeDocument:(Object)document atURL:(CPURL)url
{
    return CDJSONStoreWriteDocument(url, document);
}

+ (BOOL)_removeDocumentAtURL:(CPURL)url
{
    return CDJSONStoreRemoveDocument(url);
}

+ (CPDictionary)metadataForPersistentStoreWithURL:(CPURL)url error:(@ref)error
{
    var document = (url != nil) ? [self _readDocumentAtURL:url] : nil;

    if (document === CDJSONStoreUnreadable)
    {
        if (error)
            @deref(error) = unreadableError(url);

        return nil;
    }

    if (document == nil)
        return nil;

    var result = [CPMutableDictionary dictionary],
        metadata = decodeValue(document.metadata);

    if (metadata != nil)
        [result addEntriesFromDictionary:metadata];

    if (document.UUID != nil)
        [result setObject:document.UUID forKey:CPStoreUUIDKey];

    [result setObject:[self _storeType] forKey:CPStoreTypeKey];

    return result;
}

+ (BOOL)setMetadata:(CPDictionary)metadata forPersistentStoreWithURL:(CPURL)url error:(@ref)error
{
    var document = (url != nil) ? [self _readDocumentAtURL:url] : nil;

    if (document === CDJSONStoreUnreadable)
    {
        if (error)
            @deref(error) = unreadableError(url);

        return NO;
    }

    if (document == nil)
    {
        if (error)
            @deref(error) = [CPError errorWithDomain:CPCocoaErrorDomain code:CPPersistentStoreOpenError
                                            userInfo:@{ CPLocalizedDescriptionKey: @"There is no store at the URL" }];

        return NO;
    }

    document.metadata = encodeValue(metadata);

    if ([metadata objectForKey:CPStoreUUIDKey] != nil)
        document.UUID = [metadata objectForKey:CPStoreUUIDKey];

    return [self _writeDocument:document atURL:url];
}

/* What the coordinator destroys or replaces a store with: nothing left
   at the URL.  YES when there was nothing. */
+ (BOOL)destroyStoreAtURL:(CPURL)url options:(CPDictionary)options error:(@ref)error
{
    return [self _removeDocumentAtURL:url];
}

- (CPString)type
{
    return [[self class] _storeType];
}

- (id)initWithPersistentStoreCoordinator:(CPPersistentStoreCoordinator)coordinator configurationName:(CPString)configurationName URL:(CPURL)url options:(CPDictionary)options
{
    if ([super initWithPersistentStoreCoordinator:coordinator configurationName:configurationName URL:url options:options] == nil)
        return nil;

    _document = ([self URL] != nil) ? [[self class] _readDocumentAtURL:[self URL]] : nil;

    /* -load: says so, and nothing is written over it */
    if (_document === CDJSONStoreUnreadable)
    {
        _unreadable = YES;
        _document = nil;
    }
    _nextReference = (_document != nil && _document.nextObjectID) ? _document.nextObjectID : 1;

    /* A document with no UUID of its own keeps the one the store was made
       with, written into it at the first save. */
    if (_document != nil && _document.UUID != nil)
        [self setIdentifier:_document.UUID];

    var initialMetadata = [CPMutableDictionary dictionary],
        kept = (_document != nil) ? decodeValue(_document.metadata) : nil;

    if (kept != nil)
        [initialMetadata addEntriesFromDictionary:kept];

    [initialMetadata setObject:[self identifier] forKey:CPStoreUUIDKey];
    [initialMetadata setObject:[self type] forKey:CPStoreTypeKey];
    [self setMetadata:initialMetadata];

    return self;
}

- (BOOL)load:(@ref)error
{
    if (_unreadable)
    {
        if (error)
            @deref(error) = unreadableError([self URL]);

        return NO;
    }

    var objects = (_document != nil && _document.objects) ? _document.objects : [],
        entitiesByName = [[[self persistentStoreCoordinator] managedObjectModel] entitiesByName],
        nodes = [],
        newNodes = [CPMutableSet set],
        index;

    /* Every object's node first, of the object's own entity: a
       relationship is to a node. */
    for (index = 0; index < objects.length; index++)
    {
        var entity = [entitiesByName objectForKey:objects[index].type],
            node = nil;

        if (entity != nil && objects[index].id != nil)
        {
            node = [[CPAtomicStoreCacheNode alloc] initWithObjectID:[self objectIDForEntity:entity referenceObject:objects[index].id]];
            [newNodes addObject:node];
        }

        nodes.push(node);
    }

    [self addCacheNodes:newNodes];

    for (index = 0; index < objects.length; index++)
    {
        if (nodes[index] == nil)
            continue;

        var entity = [[nodes[index] objectID] entity],
            values = objects[index].values || {},
            attributes = [entity attributesByName],
            relationships = [entity relationshipsByName];

        for (var name in values)
        {
            if (!values.hasOwnProperty(name))
                continue;

            var attribute = [attributes objectForKey:name],
                relationship = [relationships objectForKey:name];

            if (attribute != nil)
                [nodes[index] setValue:decodeAttributeValue(attribute, values[name]) forKey:name];
            else if (relationship != nil && ![relationship isToMany])
                [nodes[index] setValue:[self _nodeForReference:values[name] entitiesByName:entitiesByName] forKey:name];
            else if (relationship != nil)
            {
                var members = [relationship isOrdered] ? [CPMutableArray array] : [CPMutableSet set],
                    references = values[name] || [];

                for (var each = 0; each < references.length; each++)
                {
                    var member = [self _nodeForReference:references[each] entitiesByName:entitiesByName];

                    if (member != nil)
                        [members addObject:member];
                }

                [nodes[index] setValue:members forKey:name];
            }
        }
    }

    _document = nil;

    return YES;
}

/* The node of ["Entity", "z1"], when it is in the store. */
- (CPAtomicStoreCacheNode)_nodeForReference:(Array)reference entitiesByName:(CPDictionary)entitiesByName
{
    if (reference == nil || reference.length !== 2)
        return nil;

    var entity = [entitiesByName objectForKey:reference[0]];

    if (entity == nil)
        return nil;

    return [self cacheNodeForObjectID:[self objectIDForEntity:entity referenceObject:reference[1]]];
}

- (Array)_referenceToNode:(CPAtomicStoreCacheNode)node
{
    var objectID = [node objectID];

    return [[[objectID entity] name], [self referenceObjectForObjectID:objectID]];
}

/* A node as the document has it: its entity, its reference, its values. */
- (Object)_recordOfNode:(CPAtomicStoreCacheNode)node
{
    var entity = [[node objectID] entity],
        attributes = [entity attributesByName],
        relationships = [entity relationshipsByName],
        names = [attributes allKeys],
        values = {},
        each;

    for (each = 0; each < names.length; each++)
    {
        var attribute = [attributes objectForKey:names[each]];

        if ([attribute isTransient])
            continue;

        var encoded = encodeAttributeValue(attribute, [node valueForKey:names[each]]);

        if (encoded !== null)
            values[names[each]] = encoded;
    }

    names = [relationships allKeys];

    for (each = 0; each < names.length; each++)
    {
        var relationship = [relationships objectForKey:names[each]],
            value = [node valueForKey:names[each]];

        if ([relationship isTransient] || value == nil)
            continue;

        if (![relationship isToMany])
            values[names[each]] = [self _referenceToNode:value];
        else
        {
            var members = [value isKindOfClass:[CPArray class]] ? value : [value allObjects],
                references = [];

            for (var member = 0; member < members.length; member++)
                references.push([self _referenceToNode:members[member]]);

            if (![relationship isOrdered])
                references.sort();

            values[names[each]] = references;
        }
    }

    return { "type": [entity name], "id": [self referenceObjectForObjectID:[node objectID]], "values": values };
}

/* What the document says of the store itself. */
- (Object)_documentHeader
{
    return {
        "version": 1,
        "UUID": [self identifier],
        "nextObjectID": _nextReference,
        "metadata": encodeValue([self metadata])
    };
}

- (BOOL)save:(@ref)error
{
    var objects = [],
        nodes = [[self cacheNodes] allObjects],
        index;

    /* in the order they were given their references, so that the document
       of a store is the same from save to save */
    var orderOf = function(node)
    {
        return parseInt(String([self referenceObjectForObjectID:[node objectID]]).substring(1), 10) || 0;
    };

    nodes.sort(function(first, second)
    {
        return orderOf(first) - orderOf(second);
    });

    for (index = 0; index < nodes.length; index++)
        objects.push([self _recordOfNode:nodes[index]]);

    var document = [self _documentHeader];

    document.objects = objects;

    var written = [[self class] _writeDocument:document atURL:[self URL]];

    if (!written && error)
        @deref(error) = [CPError errorWithDomain:CPCocoaErrorDomain code:CPPersistentStoreSaveError
                                        userInfo:@{ CPLocalizedDescriptionKey: @"The store's document could not be written" }];

    return written;
}

- (id)newReferenceObjectForManagedObject:(CPManagedObject)managedObject
{
    return @"z" + (_nextReference++);
}

@end
