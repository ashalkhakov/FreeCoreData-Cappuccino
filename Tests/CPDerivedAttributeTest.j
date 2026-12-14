@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"

// Translated from FreeCoreData's Tests/NSDerivedAttributeTests.m (CPDerivedAttributeTest).
/* CPDerivedAttributeTests - tests for CPDerivedAttributeDescription
   (Apple: macOS 10.15/iOS 13).  These tests are written against Apple's
   documented behavior so they run identically against Apple's CoreData
   on macOS and against the GNUstep port; run them on macOS to validate
   assumptions about Apple's implementation.

   Documented behavior being verified (CPDerivedAttributeDescription
   class documentation):

   - supported derivations: a to-one key path ("name", "author.name"), a
     string transform (uppercase:/lowercase:/canonical: of a string key
     path, canonical: being the case- and diacritic-insensitive
     representation), a to-many aggregate with a *terminal* operator
     ("articles.@count", "articles.wordCount.@sum" - Apple rejects
     operators as intermediate components), and now();
   - derived values are recomputed when the context is saved, and a
     property "does not reflect unsaved changes until you save the
     context and refresh the object" (the tests therefore only assert
     the value after save + refresh, and never assert what is visible
     between save and refresh - Apple leaves it stale there, while this
     port may already show the fresh value);
   - because derived values are persisted, fetch-request predicates can
     compare them inside the store;
   - a non-optional derived attribute fails insert validation with
     CPValidationMissingMandatoryPropertyError (1570), since the value
     only exists after the first save (community-documented Apple
     behavior; the fix on Apple is a default in awakeFromInsert).

   Not asserted, deliberately: whether manually setting a derived
   attribute raises (unverified on Apple).

   Verified on macOS (2026-08): Apple only implements derived attributes
   in the SQLite store (via triggers); adding an XML or in-memory store
   whose model contains one raises CPInvalidArgumentException "Core Data
   provided atomic stores do not support derived properties".  The
   port's store-agnostic engine supports every store type as a
   deliberate superset, so the XML/in-memory tests are GNUstep-only. */



/* ------------------------------------------------------------------ */
/* ------------------------------------------------------------------ */

function stringAttribute(name)
{
    var attribute = [[CPAttributeDescription alloc] init];
    [attribute setName:name];
    [attribute setAttributeType:CPStringAttributeType];
    [attribute setOptional:YES];
    return attribute;
}

function derivedAttribute(name, type, expression)
{
    var attribute =
        [[CPDerivedAttributeDescription alloc] init];
    [attribute setName:name];
    [attribute setAttributeType:type];
    [attribute setOptional:YES];
    [attribute setDerivationExpression:expression];
    return attribute;
}

/* canonical: is not one of Foundation's predefined functions, so Apple
   only accepts it through the format parser; GNUstep-base's format
   parser does not know it, but the port makes expressionForFunction:
   accept it.  The GNUstep name omits the trailing colon: gnustep-base
   only strips a trailing colon from the name since 6f47534 (2026-07-30),
   and on older bases "canonical:" would look up the nonexistent selector
   _eval_canonical:: while "canonical" resolves to _eval_canonical: on
   every version. */
function canonicalExpression(keyPath)
{
    return [CPExpression expressionForFunction:@"canonical:"
                                     arguments:[CPArray arrayWithObject:
        [CPExpression expressionForKeyPath:keyPath]]];
}

/* Same trailing-colon situation as canonicalExpression, but uppercase:
   is predefined on Apple, so there the colon form is required. */
function uppercaseExpression(keyPath)
{
    return [CPExpression expressionForFunction:@"uppercase:"
                                     arguments:[CPArray arrayWithObject:
        [CPExpression expressionForKeyPath:keyPath]]];
}

/* Author(name, articles ->> Article; derived: nameCopy = name,
   nameCanonical = canonical:(name), articlesCount = articles.@count,
   // TRANSLATE: dot syntax
   totalWords = articles.wordCount.@sum, updatedAt = now()) and
   Article(title, wordCount, author -> Author; derived:
   // TRANSLATE: dot syntax
   titleUpper = uppercase:(title), authorName = author.name). */
function derivedModel(countIsOptional)
{
    var authorName = stringAttribute(@"name");

    var nameCopy =
        derivedAttribute(@"nameCopy", CPStringAttributeType,
                         [CPExpression expressionForKeyPath:@"name"]);
    var nameCanonical =
        derivedAttribute(@"nameCanonical", CPStringAttributeType,
                         canonicalExpression(@"name"));
    var articlesCount =
        derivedAttribute(@"articlesCount", CPInteger64AttributeType,
                         [CPExpression expressionForKeyPath:@"articles.@count"]);
    [articlesCount setOptional:countIsOptional];
    var totalWords =
        derivedAttribute(@"totalWords", CPInteger64AttributeType,
                         [CPExpression expressionForKeyPath:
                                           @"articles.wordCount.@sum"]);
    var updatedAt =
        derivedAttribute(@"updatedAt", CPDateAttributeType,
                         [CPExpression expressionForFunction:@"now:"
                                                   arguments:[CPArray array]]);

    var title = stringAttribute(@"title");

    var wordCount = [[CPAttributeDescription alloc] init];
    [wordCount setName:@"wordCount"];
    [wordCount setAttributeType:CPInteger32AttributeType];
    [wordCount setOptional:YES];

    var titleUpper =
        derivedAttribute(@"titleUpper", CPStringAttributeType,
                         uppercaseExpression(@"title"));
    var authorNameCopy =
        derivedAttribute(@"authorName", CPStringAttributeType,
                         [CPExpression expressionForKeyPath:@"author.name"]);

    var articles =
        [[CPRelationshipDescription alloc] init];
    [articles setName:@"articles"];
    [articles setMinCount:0];
    [articles setMaxCount:0];
    [articles setOptional:YES];

    var author = [[CPRelationshipDescription alloc] init];
    [author setName:@"author"];
    [author setMinCount:1];
    [author setMaxCount:1];
    [author setOptional:YES];

    var authorEntity = [[CPEntityDescription alloc] init];
    [authorEntity setName:@"Author"];
    [authorEntity setManagedObjectClassName:@"CPManagedObject"];

    var articleEntity = [[CPEntityDescription alloc] init];
    [articleEntity setName:@"Article"];
    [articleEntity setManagedObjectClassName:@"CPManagedObject"];

    [articles setDestinationEntity:articleEntity];
    [articles setInverseRelationship:author];
    [author setDestinationEntity:authorEntity];
    [author setInverseRelationship:articles];

    [authorEntity setProperties:[CPArray arrayWithObjects:authorName,
        nameCopy, nameCanonical, articlesCount, totalWords, updatedAt,
        articles, nil]];
    [articleEntity setProperties:[CPArray arrayWithObjects:title, wordCount,
        titleUpper, authorNameCopy, author, nil]];

    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:
        [CPArray arrayWithObjects:authorEntity, articleEntity, nil]];
    return model;
}

@implementation CPDerivedAttributeTest : OJTestCase
{
    CPURL storeURL @accessors;
}

- (void)setUp
{
    var fileName = [[[CPProcessInfo processInfo] globallyUniqueString]
                             stringByAppendingPathExtension:@"store"];
    [self setStoreURL:[CPURL fileURLWithPath:
        [CPTemporaryDirectory() stringByAppendingPathComponent:fileName]]];
}

- (void)tearDown
{
    var fileManager = [CPFileManager defaultManager];

    [fileManager removeItemAtURL:[self storeURL] error:nil];
    [fileManager removeItemAtPath:[[[self storeURL] path]
                                      stringByAppendingString:@"-wal"]
                            error:nil];
    [fileManager removeItemAtPath:[[[self storeURL] path]
                                      stringByAppendingString:@"-shm"]
                            error:nil];
    [self setStoreURL:nil];
}

- contextWithModel:model
                                   storeType:storeType
{
    var psc = [[CPPersistentStoreCoordinator alloc]
        initWithManagedObjectModel:model];
    var error = nil;
    var store = [psc addPersistentStoreWithType:storeType
                                                 configuration:nil
                                                           URL:[self storeURL]
                                                       options:nil
                                                         error:@ref(error)];
    [self assertNotNull:store];

    var ctx = [[CPManagedObjectContext alloc] init];
    [ctx setPersistentStoreCoordinator:psc];
    return ctx;
}

- insertAuthorNamed:name
                             inContext:ctx
{
    var author =
        [CPEntityDescription insertNewObjectForEntityForName:@"Author"
                                      inManagedObjectContext:ctx];
    [author setValue:name forKey:@"name"];
    return author;
}

- insertArticleTitled:title
                                   words:words
                                  author:author
                               inContext:ctx
{
    var article =
        [CPEntityDescription insertNewObjectForEntityForName:@"Article"
                                      inManagedObjectContext:ctx];
    [article setValue:title forKey:@"title"];
    [article setValue:[CPNumber numberWithInt:words] forKey:@"wordCount"];
    [article setValue:author forKey:@"author"];
    return article;
}

- (void)saveContext:ctx
{
    var error = nil;
    [self assertTrue:[ctx save:@ref(error)]];
}

/* Save, then refresh - the state in which Apple documents derived
   values as visible. */
- (void)saveContext:ctx
     refreshObjects:objects
{
    [self saveContext:ctx];
    for (var object of CDEach(objects))
        [ctx refreshObject:object mergeChanges:NO];
}

- fetchEntityNamed:entityName
                    inContext:ctx
                    predicate:predicate
{
    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[CPEntityDescription entityForName:entityName
                                 inManagedObjectContext:ctx]];
    [fetch setPredicate:predicate];

    var error = nil;
    var result = [ctx executeFetchRequest:fetch error:@ref(error)];
    [self assertNotNull:result];
    return result;
}

/* ------------------------------------------------------------------ */
/* ------------------------------------------------------------------ */

- (void)testDerivedAttributeDescriptionAPI
{
    var attribute =
        [[CPDerivedAttributeDescription alloc] init];

    [self assertTrue:[attribute isKindOfClass:[CPAttributeDescription class]] message:@"a derived attribute is an attribute"];
    [self assertNull:[attribute derivationExpression]];

    var expression = [CPExpression expressionForKeyPath:@"name"];
    [attribute setDerivationExpression:expression];
    [self assert:@"name" equals:[[attribute derivationExpression] keyPath]];

    /* Derived attributes appear in the entity's properties like any
       other attribute. */
    var model = derivedModel(YES);
    var author =
        [[model entitiesByName] objectForKey:@"Author"];
    [self assertTrue:[[[author propertiesByName] objectForKey:@"articlesCount"]
                      isKindOfClass:[CPDerivedAttributeDescription class]]];
    [self assertNotNull:[[[author attributesByName] objectForKey:@"updatedAt"]
                        versionHash]];
}

/* A derivation is part of its attribute's version hash, and a model read
   back from its archive - as momc's output is - hashes as it did before:
   a store's model is found among a bundle's versions by these hashes. */
- (void)testADerivationsVersionHashSurvivesArchiving
{
    var model = derivedModel(YES);
    var read = [CPKeyedUnarchiver unarchiveObjectWithData:
        [CPKeyedArchiver archivedDataWithRootObject:model]];

    [self assert:[model entityVersionHashesByName] equals:[read entityVersionHashesByName]];

    var upper =
        derivedAttribute(@"x", CPStringAttributeType, uppercaseExpression(@"title"));
    var folded =
        derivedAttribute(@"x", CPStringAttributeType, canonicalExpression(@"title"));
    var otherKey =
        derivedAttribute(@"x", CPStringAttributeType, uppercaseExpression(@"name"));

    [self assert:[folded versionHash] notEqual:[upper versionHash]];
    [self assert:[otherKey versionHash] notEqual:[upper versionHash]];
}

/* ------------------------------------------------------------------ */
/* ------------------------------------------------------------------ */

- (void)testCopyAndStringTransformDerivations
{
    var ctx = [self contextWithModel:derivedModel(YES)
                                               storeType:CDJSONStoreType];
    var author = [self insertAuthorNamed:@"Héllo Wörld"
                                            inContext:ctx];
    var article = [self insertArticleTitled:@"Grand Café"
                                                   words:12
                                                  author:author
                                               inContext:ctx];

    [self saveContext:ctx refreshObjects:
        [CPArray arrayWithObjects:author, article, nil]];

    /* Same-table copy (a stored generated column in the SQLite store). */
    [self assert:@"Héllo Wörld" equals:[author valueForKey:@"nameCopy"]];

    /* canonical: is the case- and diacritic-insensitive representation. */
    [self assert:@"hello world" equals:[author valueForKey:@"nameCanonical"]];

    /* uppercase: uses full Unicode semantics, not ASCII-only. */
    [self assert:@"GRAND CAFÉ" equals:[article valueForKey:@"titleUpper"]];

    /* Copy across a to-one relationship. */
    [self assert:@"Héllo Wörld" equals:[article valueForKey:@"authorName"]];
}

/* ------------------------------------------------------------------ */
/* ------------------------------------------------------------------ */

- (void)testAggregateDerivationsRecomputeOnSave
{
    var ctx = [self contextWithModel:derivedModel(YES)
                                               storeType:CDJSONStoreType];
    var author = [self insertAuthorNamed:@"Alice" inContext:ctx];

    [self insertArticleTitled:@"one" words:10 author:author inContext:ctx];
    [self insertArticleTitled:@"two" words:32 author:author inContext:ctx];

    [self saveContext:ctx refreshObjects:[CPArray arrayWithObject:author]];
    [self assert:2 equals:[[author valueForKey:@"articlesCount"] longLongValue]];
    [self assert:42 equals:[[author valueForKey:@"totalWords"] longLongValue]];

    /* Adding to the relationship updates the aggregates at the next
       save, because the owning object is itself marked updated. */
    var third = [self insertArticleTitled:@"three"
                                                 words:8
                                                author:author
                                             inContext:ctx];
    [self saveContext:ctx refreshObjects:[CPArray arrayWithObject:author]];
    [self assert:3 equals:[[author valueForKey:@"articlesCount"] longLongValue]];
    [self assert:50 equals:[[author valueForKey:@"totalWords"] longLongValue]];

    /* So does deleting a related object. */
    [ctx deleteObject:third];
    [self saveContext:ctx refreshObjects:[CPArray arrayWithObject:author]];
    [self assert:2 equals:[[author valueForKey:@"articlesCount"] longLongValue]];
    [self assert:42 equals:[[author valueForKey:@"totalWords"] longLongValue]];
}

/* ------------------------------------------------------------------ */
/* ------------------------------------------------------------------ */

- (void)testNowDerivationTracksSaves
{
    var ctx = [self contextWithModel:derivedModel(YES)
                                               storeType:CDJSONStoreType];
    var author = [self insertAuthorNamed:@"Alice" inContext:ctx];

    [self saveContext:ctx refreshObjects:[CPArray arrayWithObject:author]];

    var firstSave = [author valueForKey:@"updatedAt"];
    [self assertNotNull:firstSave];
    [self assertTrue:Math.abs([firstSave timeIntervalSinceNow]) < 30.0];

    [CPThread sleepForTimeInterval:1.1];

    /* Saving the object again moves the timestamp forward. */
    [author setValue:@"Alicia" forKey:@"name"];
    [self saveContext:ctx refreshObjects:[CPArray arrayWithObject:author]];

    var secondSave = [author valueForKey:@"updatedAt"];
    [self assertTrue:[secondSave timeIntervalSinceDate:firstSave] > 0.5];
}

/* ------------------------------------------------------------------ */
/* ------------------------------------------------------------------ */

- (void)testDerivedValueRequiresSaveToExist
{
    var ctx = [self contextWithModel:derivedModel(YES)
                                               storeType:CDJSONStoreType];
    var author = [self insertAuthorNamed:@"Alice" inContext:ctx];

    [self insertArticleTitled:@"one" words:10 author:author inContext:ctx];

    /* Before the first save there is nothing derived yet. */
    [self assertNull:[author valueForKey:@"articlesCount"]];
    [self assertNull:[author valueForKey:@"updatedAt"]];

    /* (What is visible between save and refresh is deliberately not
       asserted: Apple documents the property as stale until the object
       is refreshed, while this port may already show the new value.) */
    [self saveContext:ctx refreshObjects:[CPArray arrayWithObject:author]];
    [self assert:1 equals:[[author valueForKey:@"articlesCount"] longLongValue]];
}

- (void)testDerivedValuesPersistAndAreQueryable
{
    var author=nil;
    {
        var ctx =
            [self contextWithModel:derivedModel(YES)
                         storeType:CDJSONStoreType];
        author = [self insertAuthorNamed:@"Héllo Wörld" inContext:ctx];
        [self insertArticleTitled:@"one" words:10 author:author inContext:ctx];
        [self insertArticleTitled:@"two" words:32 author:author inContext:ctx];
        [self saveContext:ctx];
    }

    /* A fresh stack sees the derived values without recomputation, and
       - the point of derived attributes - fetch predicates can compare
       them inside the store. */
    var ctx2 = [self contextWithModel:derivedModel(YES)
                                                storeType:CDJSONStoreType];

    var byCount = [self fetchEntityNamed:@"Author"
                                    inContext:ctx2
                                    predicate:[CPPredicate predicateWithFormat:
                                                  @"articlesCount == 2"]];
    [self assert:1 equals:[byCount count]];
    [self assert:@"Héllo Wörld" equals:[[byCount lastObject] valueForKey:@"name"]];

    /* Case- and diacritic-insensitive search against the canonical
       column. */
    var byCanonical = [self fetchEntityNamed:@"Author"
                                        inContext:ctx2
                                        predicate:[CPPredicate predicateWithFormat:
                                                      @"nameCanonical == %@",
                                                      @"hello world"]];
    [self assert:1 equals:[byCanonical count]];

    var bySum = [self fetchEntityNamed:@"Author"
                                  inContext:ctx2
                                  predicate:[CPPredicate predicateWithFormat:
                                                @"totalWords == 42"]];
    [self assert:1 equals:[bySum count]];
}

/* ------------------------------------------------------------------ */
/* ------------------------------------------------------------------ */

- (void)testNonOptionalDerivedAttributeFailsInsertValidation
{
    /* The derived value only exists once the object has been saved, so
       a non-optional derived attribute cannot pass insert validation
       (Apple fails with CPValidationMissingMandatoryPropertyError; the
       usual fix is a placeholder default set in awakeFromInsert). */
    var ctx = [self contextWithModel:derivedModel(NO)
                                               storeType:CDJSONStoreType];
    [self insertAuthorNamed:@"Alice" inContext:ctx];

    var error = nil;
    [self assertFalse:[ctx save:@ref(error)]];
    [self assert:CPValidationMissingMandatoryPropertyError equals:[error code]];
}

- (void)testIntermediateOperatorIsRejectedWhenAddingStore
{
    /* Apple rejects "articles.@sum.wordCount" ("The derivation
       expression key path uses an operator as an intermediate
       component"); the operator must be terminal, as in
       "articles.wordCount.@sum".  The port reports this when a store is
       added.  GNUstep-only until the exact Apple failure mode (error vs
       exception, and when) is verified on macOS. */
    var name = stringAttribute(@"name");
    var invalid =
        derivedAttribute(@"badSum", CPInteger64AttributeType,
                         [CPExpression expressionForKeyPath:
                                           @"articles.@sum.wordCount"]);

    var author = [[CPEntityDescription alloc] init];
    [author setName:@"Author"];
    [author setManagedObjectClassName:@"CPManagedObject"];
    [author setProperties:[CPArray arrayWithObjects:name, invalid, nil]];

    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:[CPArray arrayWithObject:author]];

    var psc = [[CPPersistentStoreCoordinator alloc]
        initWithManagedObjectModel:model];
    var error = nil;
    var store = [psc addPersistentStoreWithType:CDJSONStoreType
                                                 configuration:nil
                                                           URL:[self storeURL]
                                                       options:nil
                                                         error:@ref(error)];
    [self assertNull:store];
    [self assertNotNull:error];
    [self assertTrue:[[error localizedDescription]
                      // TRANSLATE: dot syntax
                      rangeOfString:@"intermediate"].location != CPNotFound];
}

- (void)fileStore_testSameTableCopyUsesGeneratedColumn
{
    /* The port declares same-table plain copies as SQLite stored
       generated columns (GNUstep-only: Apple implements derived
       attributes with triggers instead). */
    var ctx = [self contextWithModel:derivedModel(YES)
                                               storeType:CDJSONStoreType];
    [self insertAuthorNamed:@"Alice" inContext:ctx];
    [self saveContext:ctx];

    var file = [CPData dataWithContentsOfFile:[[self storeURL] path]];
    var needle = "GENERATED ALWAYS AS";
    var needleData = [CPData dataWithBytes:needle length:strlen(needle)];
    [self assertTrue:[file rangeOfData:needleData
                            options:0
                              // TRANSLATE: dot syntax
                              range:CPMakeRange(0, [file length])].location
                      != CPNotFound message:@"expected a generated column in the schema"];
}

/* ------------------------------------------------------------------ */
/* ------------------------------------------------------------------ */

/* The port computes derived values with one shared engine for every
   store type - a deliberate superset of Apple, whose atomic stores
   raise CPInvalidArgumentException "Core Data provided atomic stores do
   not support derived properties" when the store is added (verified on
   macOS 2026-08).  These two tests are therefore GNUstep-only. */

- (void)fileStore_testDerivationsInXMLStore
{
    var author=nil;
    {
        var ctx = [self contextWithModel:derivedModel(YES)
                                                   storeType:CPXMLStoreType];
        author = [self insertAuthorNamed:@"Héllo Wörld" inContext:ctx];
        [self insertArticleTitled:@"one" words:10 author:author inContext:ctx];
        [self saveContext:ctx refreshObjects:[CPArray arrayWithObject:author]];

        [self assert:@"hello world" equals:[author valueForKey:@"nameCanonical"]];
        [self assert:1 equals:[[author valueForKey:@"articlesCount"] longLongValue]];
    }

    /* And the values round-trip through the file. */
    var ctx2 = [self contextWithModel:derivedModel(YES)
                                                storeType:CPXMLStoreType];
    var authors = [self fetchEntityNamed:@"Author"
                                    inContext:ctx2
                                    predicate:nil];
    [self assert:1 equals:[authors count]];
    [self assert:@"Héllo Wörld" equals:[[authors lastObject] valueForKey:@"nameCopy"]];
    [self assert:1 equals:[[[authors lastObject] valueForKey:@"articlesCount"]
                       longLongValue]];
}

- (void)testDerivationsInInMemoryStore
{
    var ctx = [self contextWithModel:derivedModel(YES)
                                               storeType:CPInMemoryStoreType];
    var author = [self insertAuthorNamed:@"Héllo Wörld"
                                            inContext:ctx];
    [self insertArticleTitled:@"one" words:10 author:author inContext:ctx];

    [self saveContext:ctx refreshObjects:[CPArray arrayWithObject:author]];

    [self assert:@"hello world" equals:[author valueForKey:@"nameCanonical"]];
    [self assert:1 equals:[[author valueForKey:@"articlesCount"] longLongValue]];
    [self assertNotNull:[author valueForKey:@"updatedAt"]];
}

@end
