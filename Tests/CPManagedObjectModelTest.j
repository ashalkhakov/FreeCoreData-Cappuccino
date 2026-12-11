@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"

// Translated from FreeCoreData's Tests/NSManagedObjectModelTests.m (CPManagedObjectModelTest).
/* CPManagedObjectModelTests - basic CPManagedObjectModel tests. */




/* An entity's class, as a generated class is: its accessors are the
   entity's to add. */
@implementation CDDecodedItem : CPManagedObject
@end

@implementation CPManagedObjectModelTest : OJTestCase

- (void)testModelCreation
{
    var model = [[CPManagedObjectModel alloc] init];
    [self assertNotNull:model];
    [self assertNotNull:[model entities]];
}

/* Article.author <-> Author.articles, with the given names for the Author
   entity and its to-many relationship. */
/* Answers { model, author, articles }. */
function MBTAuthorArticleModel(authorName, articlesName)
{
    var author = [[CPEntityDescription alloc] init];
    [author setName:authorName];
    var article = [[CPEntityDescription alloc] init];
    [article setName:@"Article"];
    var articles = [[CPRelationshipDescription alloc] init];
    [articles setName:articlesName];
    [articles setDestinationEntity:article];
    [articles setMaxCount:0];
    var writer = [[CPRelationshipDescription alloc] init];
    [writer setName:@"author"];
    [writer setDestinationEntity:author];
    [writer setMaxCount:1];
    [articles setInverseRelationship:writer];
    [writer setInverseRelationship:articles];
    [author setProperties:@[ articles ]];
    [article setProperties:@[ writer ]];
    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:@[ author, article ]];
    return { model: model, author: author, articles: articles };
}

/* Renaming a relationship's destination entity or its inverse leaves the
   relationship describing the new names: the version hashes are those of
   a model built with the new names, and an archive round trip resolves to
   them.  (The port cached the names, unretained, when the links were set:
   stale after a rename, and read after the old string was freed.) */
- (void)testRenamingRelatedEntityAndInverseKeepsRelationshipsCurrent
{
    var made = MBTAuthorArticleModel(@"Author", @"articles"),
        author = made.author,
        articles = made.articles,
        model = made.model;
    [model entityVersionHashesByName];

    [author setName:@"Writer"];
    [articles setName:@"writings"];

    var expected = MBTAuthorArticleModel(@"Writer", @"writings").model;
    [self assert:[expected entityVersionHashesByName] equals:[model entityVersionHashesByName]];

    var data = [CPKeyedArchiver archivedDataWithRootObject:model];
    var copy = [CPKeyedUnarchiver unarchiveObjectWithData:data];
    var article2 = [[copy entitiesByName] objectForKey:@"Article"];
    var author2 = [[article2 relationshipsByName] objectForKey:@"author"];
    [self assert:@"Writer" equals:[[author2 destinationEntity] name]];
    [self assert:@"writings" equals:[[author2 inverseRelationship] name]];
}

/* An entity knows its model, and one renamed after it joined the model is
   found under the new name -- Apple re-keys the model. */
- (void)testRenamingEntityRekeysModel
{
    var author = [[CPEntityDescription alloc] init];
    [author setName:@"Author"];
    var article = [[CPEntityDescription alloc] init];
    [article setName:@"Article"];
    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:@[ author, article ]];
    [model entitiesByName];
    [self assert:model equals:[author managedObjectModel]];

    [author setName:@"Writer"];

    [self assert:author equals:[[model entitiesByName] objectForKey:@"Writer"]];
    [self assertNull:[[model entitiesByName] objectForKey:@"Author"]];
    [self assert:article equals:[[model entitiesByName] objectForKey:@"Article"]];
    [self assert:2 equals:[[model entitiesByName] count]];
}

/* A new entity answers with empty collections, as on Apple, so a property
   appended to a fresh entity's properties is kept. */
- (void)testNewEntityHasEmptyCollections
{
    var entity = [[CPEntityDescription alloc] init];
    [self assertNotNull:[entity properties]];
    [self assert:0 equals:[[entity properties] count]];
    [self assertNotNull:[entity propertiesByName]];
    [self assertNotNull:[entity subentities]];
    [self assertNotNull:[entity userInfo]];
    [self assertNotNull:[entity uniquenessConstraints]];

    var attribute = [[CPAttributeDescription alloc] init];
    [attribute setName:@"attribute"];
    [attribute setAttributeType:CPStringAttributeType];
    [entity setProperties:[[entity properties] arrayByAddingObject:attribute]];
    [self assert:1 equals:[[entity properties] count]];
    [self assert:attribute equals:[[entity propertiesByName] objectForKey:@"attribute"]];
}

/* A property renamed after it joined its entity is found under the new
   name, and no longer under the old one -- Apple re-keys the entity. */
- (void)testRenamingPropertyRekeysEntity
{
    var entity = [[CPEntityDescription alloc] init];
    [entity setName:@"Thing"];
    var first = [[CPAttributeDescription alloc] init];
    [first setName:@"attribute"];
    [first setAttributeType:CPStringAttributeType];
    var second = [[CPAttributeDescription alloc] init];
    [second setName:@"attribute2"];
    [second setAttributeType:CPStringAttributeType];
    [entity setProperties:@[ first, second ]];
    [entity propertiesByName];

    [second setName:@"attribute3"];

    [self assert:second equals:[[entity propertiesByName] objectForKey:@"attribute3"]];
    [self assert:second equals:[[entity attributesByName] objectForKey:@"attribute3"]];
    [self assertNull:[[entity propertiesByName] objectForKey:@"attribute2"]];
    [self assert:first equals:[[entity propertiesByName] objectForKey:@"attribute"]];
    [self assert:2 equals:[[entity propertiesByName] count]];
}

- (void)testModelMergeEmpty
{
    var model =
        [CPManagedObjectModel modelByMergingModels:[CPArray array]];
    [self assertNotNull:model];
    [self assert:0 equals:[[model entities] count]];
}

- (void)testFetchRequestTemplate
{
    var model = [[CPManagedObjectModel alloc] init];
    var entity = [[CPEntityDescription alloc] init];
    [entity setName:@"MyEntity"];
    [model setEntities:[CPArray arrayWithObject:entity]];
    var req = [[CPFetchRequest alloc] init];
    [req setEntity:entity];
    [model setFetchRequestTemplate:req forName:@"myTemplate"];
    [self assert:req equals:[model fetchRequestTemplateForName:@"myTemplate"]];
}

- (void)testConfigurations
{
    var model = [[CPManagedObjectModel alloc] init];
    [self assertNotNull:[model configurations]];
}

- (void)testRelationshipIsToManyKeysOffMaxCount
{
    var relationship =
        [[CPRelationshipDescription alloc] init];

    /* To-one: a maximum count of one, regardless of the minimum count. */
    [relationship setMinCount:1];
    [relationship setMaxCount:1];
    [self assertFalse:[relationship isToMany]];

    /* An optional to-one relationship is still to-one. */
    [relationship setMinCount:0];
    [relationship setMaxCount:1];
    [self assertFalse:[relationship isToMany]];

    /* To-many: a maximum count of zero (unbounded) or greater than one. */
    [relationship setMinCount:0];
    [relationship setMaxCount:0];
    [self assertTrue:[relationship isToMany]];

    [relationship setMinCount:1];
    [relationship setMaxCount:5];
    [self assertTrue:[relationship isToMany]];
}

/* A model equivalent to a compiled .xcdatamodel: an abstract parent with a
   concrete subentity, mandatory/optional/transient attributes, a validation
   predicate and an inverse relationship pair. */
- makeArchivableModel
{
    var name = [[CPAttributeDescription alloc] init];
    [name setName:@"name"];
    [name setAttributeType:CPStringAttributeType];
    [name setOptional:NO];

    var note = [[CPAttributeDescription alloc] init];
    [note setName:@"note"];
    [note setAttributeType:CPStringAttributeType];
    [note setOptional:YES];
    [note setTransient:YES];

    var amount = [[CPAttributeDescription alloc] init];
    [amount setName:@"amount"];
    [amount setAttributeType:CPInteger32AttributeType];
    [amount setOptional:NO];
    [amount setValidationPredicates:
        [CPArray arrayWithObject:[CPPredicate predicateWithFormat:@"NOT (SELF < 0)"]]
        withValidationWarnings:
        [CPArray arrayWithObject:@"amount must not be negative"]];

    var group = [[CPRelationshipDescription alloc] init];
    [group setName:@"group"];
    [group setMinCount:0];
    [group setMaxCount:1];
    [group setOptional:YES];
    [group setDeleteRule:CPNullifyDeleteRule];

    var items = [[CPRelationshipDescription alloc] init];
    [items setName:@"items"];
    [items setMinCount:0];
    [items setMaxCount:0];
    [items setOptional:YES];
    [items setDeleteRule:CPNullifyDeleteRule];

    var parent = [[CPEntityDescription alloc] init];
    [parent setName:@"Parent"];
    [parent setAbstract:YES];
    [parent setProperties:[CPArray arrayWithObject:name]];

    var item = [[CPEntityDescription alloc] init];
    [item setName:@"Item"];
    [item setProperties:[CPArray arrayWithObjects:note, amount, group, nil]];

    [parent setSubentities:[CPArray arrayWithObject:item]];

    var groupEntity = [[CPEntityDescription alloc] init];
    [groupEntity setName:@"Group"];
    [groupEntity setProperties:[CPArray arrayWithObject:items]];

    [group setDestinationEntity:groupEntity];
    [items setDestinationEntity:item];
    [group setInverseRelationship:items];
    [items setInverseRelationship:group];

    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:[CPArray arrayWithObjects:parent, item, groupEntity, nil]];

    return model;
}

- (void)verifyDecodedModel:decoded
{
    [self assertNotNull:decoded];

    var parent = [[decoded entitiesByName] objectForKey:@"Parent"];
    var item = [[decoded entitiesByName] objectForKey:@"Item"];
    var groupEntity = [[decoded entitiesByName] objectForKey:@"Group"];

    [self assertNotNull:parent];
    [self assertNotNull:item];
    [self assertNotNull:groupEntity];

    [self assertTrue:[parent isAbstract]];
    [self assertFalse:[item isAbstract]];
    [self assert:parent equals:[item superentity]];

    var name = [[item propertiesByName] objectForKey:@"name"];
    [self assertNotNull:name];
    [self assertFalse:[name isOptional]];
    [self assertFalse:[name isTransient]];
    [self assert:CPStringAttributeType equals:[name attributeType]];

    var note = [[item propertiesByName] objectForKey:@"note"];
    [self assertNotNull:note];
    [self assertTrue:[note isOptional]];
    [self assertTrue:[note isTransient]];

    var amount = [[item propertiesByName] objectForKey:@"amount"];
    [self assertNotNull:amount];
    [self assert:CPInteger32AttributeType equals:[amount attributeType]];
    [self assert:1 equals:[[amount validationPredicates] count]];
    [self assert:@"amount must not be negative" equals:[[amount validationWarnings] lastObject]];

    var predicate = [[amount validationPredicates] lastObject];
    [self assertTrue:[predicate evaluateWithObject:[CPNumber numberWithInt:0]]];
    [self assertFalse:[predicate evaluateWithObject:[CPNumber numberWithInt:-1]]];

    var group = [[item propertiesByName] objectForKey:@"group"];
    var items = [[groupEntity propertiesByName] objectForKey:@"items"];
    [self assertNotNull:group];
    [self assertNotNull:items];
    [self assertFalse:[group isToMany]];
    [self assertTrue:[items isToMany]];
    [self assert:groupEntity equals:[group destinationEntity]];
    [self assert:item equals:[items destinationEntity]];
    [self assert:items equals:[group inverseRelationship]];
    [self assert:group equals:[items inverseRelationship]];
    [self assert:CPNullifyDeleteRule equals:[group deleteRule]];
}

/* A relationship made in code nullifies, as on Apple: a customer whose
   contact is deleted no longer names it. */
/* Waits for the coordinator and the context, or for momc: see docs/DESIGN.md. */
- (void)testANewRelationshipNullifies
{
    var contact = [[CPRelationshipDescription alloc] init];
    var customer = [[CPRelationshipDescription alloc] init];
    [self assert:CPNullifyDeleteRule equals:[contact deleteRule]];
    [contact setName:@"contact"];
    [contact setMaxCount:1];
    [customer setName:@"customer"];
    [customer setMaxCount:1];
    var customerEntity = [[CPEntityDescription alloc] init];
    [customerEntity setName:@"Customer"];
    [customerEntity setProperties:[CPArray arrayWithObject:contact]];
    var contactEntity = [[CPEntityDescription alloc] init];
    [contactEntity setName:@"Contact"];
    [contactEntity setProperties:[CPArray arrayWithObject:customer]];
    [contact setDestinationEntity:contactEntity];
    [customer setDestinationEntity:customerEntity];
    [contact setInverseRelationship:customer];
    [customer setInverseRelationship:contact];
    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:[CPArray arrayWithObjects:customerEntity, contactEntity, nil]];

    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    var error = nil;
    [self assertNotNull:[coordinator addPersistentStoreWithType:CPInMemoryStoreType configuration:nil URL:nil options:nil error:@ref(error)]];
    var context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [context setPersistentStoreCoordinator:coordinator];
    var ann = [CPEntityDescription insertNewObjectForEntityForName:@"Customer" inManagedObjectContext:context];
    var card = [CPEntityDescription insertNewObjectForEntityForName:@"Contact" inManagedObjectContext:context];
    [ann setValue:card forKey:@"contact"];
    [self assertTrue:[context save:@ref(error)]];
    [context deleteObject:card];
    [context processPendingChanges];
    [self assertNull:[ann valueForKey:@"contact"] message:@"nullified"];
    [self assertTrue:[context save:@ref(error)]];
}

- (void)testModelKeyedArchivingRoundTrip
{
    var model = [self makeArchivableModel];

    var data = [CPData data];
    var archiver =
        [[CPKeyedArchiver alloc] initForWritingWithMutableData:data];
    [archiver encodeObject:model forKey:@"root"];
    [archiver finishEncoding];

    [self assertTrue:[data length] > 0];

    var unarchiver =
        [[CPKeyedUnarchiver alloc] initForReadingWithData:data];
    var decoded = [unarchiver decodeObjectForKey:@"root"];

    [self verifyDecodedModel:decoded];
}

/* Waits for the coordinator and the context, or for momc: see docs/DESIGN.md. */
- (void)later_testModelLoadsFromMomdBundle
{
    var model = [self makeArchivableModel];

    var momdPath = [CPTemporaryDirectory()
        stringByAppendingPathComponent:@"ModelTests.momd"];
    var fileManager = [CPFileManager defaultManager];

    [fileManager removeItemAtPath:momdPath error:nil];
    [self assertTrue:[fileManager createDirectoryAtPath:momdPath
                              withIntermediateDirectories:YES
                              attributes:nil
                              error:nil]];

    var data = [CPData data];
    var archiver =
        [[CPKeyedArchiver alloc] initForWritingWithMutableData:data];
    [archiver encodeObject:model forKey:@"root"];
    [archiver finishEncoding];

    [self assertTrue:[data writeToFile:
        [momdPath stringByAppendingPathComponent:@"ModelTests.mom"] atomically:YES]];

    var versionInfo = [CPDictionary dictionaryWithObjectsAndKeys:
        @"ModelTests", @"CPManagedObjectModel_CurrentVersionName", nil];
    [self assertTrue:[versionInfo writeToFile:
        [momdPath stringByAppendingPathComponent:@"VersionInfo.plist"] atomically:YES]];

    var loaded = [[CPManagedObjectModel alloc]
        initWithContentsOfURL:[NSURL fileURLWithPath:momdPath]];

    [self verifyDecodedModel:loaded];

    [fileManager removeItemAtPath:momdPath error:nil];
}

/* What Apple actually guarantees about -properties order: NOTHING.
   The arbitration run on macOS returned dictionary hash order (input
   zeta/alpha/middle/beta came back alpha/zeta/middle/beta), not
   setProperties: order - Apple stores a dictionary internally, and
   Xcode's own generator preserves editing order only because it works
   from its editor document, not from CPEntityDescription.  So the
   shared assertions here are the invariants both platforms hold: the
   set of properties, hash invariance under reordering, and order
   stability across an archive round trip.  The port additionally
   promises insertion order (its deterministic instance of
   "unspecified", carried through archives by GSPropertyOrder) - those
   assertions are port-only. */
- (void)testPropertiesPreserveTheirOrder
{
    /* deliberately non-alphabetical */
    var names = [CPArray arrayWithObjects:
        @"zeta", @"alpha", @"middle", @"beta", nil];
    var properties = [CPMutableArray array];
    for (var name of CDEach(names)) {
        var attribute = [[CPAttributeDescription alloc] init];
        [attribute setName:name];
        [attribute setAttributeType:CPStringAttributeType];
        [attribute setOptional:YES];
        [properties addObject:attribute];
    }

    var entity = [[CPEntityDescription alloc] init];
    [entity setName:@"Ordered"];
    [entity setManagedObjectClassName:@"CPManagedObject"];
    [entity setProperties:properties];

    [self assert:[CPSet setWithArray:names] equals:[CPSet setWithArray:[[entity properties] valueForKey:@"name"]] message:@"every property is present, whatever the order"];
    [self assert:names equals:[[entity properties] valueForKey:@"name"] message:@"port guarantee: -properties returns setProperties: order"];

    /* reordering must not disturb the version hash (macOS-verified) */
    var hashBefore = [entity versionHash];
    var reversed = [CPMutableArray array];
    for (var property of CDEach([[entity properties] reverseObjectEnumerator]))
        [reversed addObject:property];
    [entity setProperties:reversed];
    [self assert:hashBefore equals:[entity versionHash] message:@"property order is not part of the version hash"];
    [entity setProperties:properties];

    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:[CPArray arrayWithObject:entity]];

    var data = [CPData data];
    var archiver =
        [[CPKeyedArchiver alloc] initForWritingWithMutableData:data];
    [archiver encodeObject:model forKey:@"root"];
    [archiver finishEncoding];

    var unarchiver =
        [[CPKeyedUnarchiver alloc] initForReadingWithData:data];
    var decoded = [unarchiver decodeObjectForKey:@"root"];
    var decodedEntity =
        [[decoded entitiesByName] objectForKey:@"Ordered"];

    [self assert:[[entity properties] valueForKey:@"name"] equals:[[decodedEntity properties] valueForKey:@"name"] message:@"whatever the order is, an archive round trip keeps it"];
    [self assert:names equals:[[decodedEntity properties] valueForKey:@"name"] message:@"port guarantee: insertion order survives the archive (GSPropertyOrder)"];
}

- (void)testUniquenessConstraintsStorageAndVersionHash
{
    var code = [[CPAttributeDescription alloc] init];
    [code setName:@"code"];
    [code setAttributeType:CPStringAttributeType];

    var entity = [[CPEntityDescription alloc] init];
    [entity setName:@"Thing"];
    [entity setProperties:[CPArray arrayWithObject:code]];

    /* Default: an empty array, not nil, matching Apple. */
    [self assert:[CPArray array] equals:[entity uniquenessConstraints]];

    var hashWithout = [entity versionHash];

    var constraints = [CPArray arrayWithObject:
        [CPArray arrayWithObject:@"code"]];
    [entity setUniquenessConstraints:constraints];
    [self assert:constraints equals:[entity uniquenessConstraints]];

    /* Matching Apple: "This value forms part of the entity's version
       hash." */
    [self assert:hashWithout notEqual:[entity versionHash]];

    [entity setCompoundIndexes:constraints];
    /* The port keeps the stored value for callers of the old API. */
    [self assert:constraints equals:[entity compoundIndexes]];
}

/* A model with what a copy has to carry: an inverse pair, a sub-entity,
   userInfo, a configuration, a fetch request template, version
   identifiers. */
function CopyableModel()
{
    var department = [[CPEntityDescription alloc] init];
    [department setName:@"Department"];
    var employee = [[CPEntityDescription alloc] init];
    [employee setName:@"Employee"];
    var manager = [[CPEntityDescription alloc] init];
    [manager setName:@"Manager"];
    [employee setSubentities:@[ manager ]];

    var name = [[CPAttributeDescription alloc] init];
    [name setName:@"name"];
    [name setAttributeType:CPStringAttributeType];
    [name setOptional:YES];
    [name setUserInfo:@{ @"key": @"value" }];
    var works = [[CPRelationshipDescription alloc] init];
    [works setName:@"department"];
    [works setDestinationEntity:department];
    [works setMaxCount:1];
    [works setOptional:YES];
    var staff = [[CPRelationshipDescription alloc] init];
    [staff setName:@"employees"];
    [staff setDestinationEntity:employee];
    [staff setMaxCount:0];
    [staff setOptional:YES];
    [works setInverseRelationship:staff];
    [staff setInverseRelationship:works];
    [employee setProperties:@[ name, works ]];
    [department setProperties:@[ staff ]];

    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:@[ department, employee, manager ]];
    [model setVersionIdentifiers:[CPSet setWithObject:@"7"]];
    [model setEntities:@[ employee ] forConfiguration:@"Staff"];
    var template = [[CPFetchRequest alloc] init];
    [template setEntity:employee];
    [template setPredicate:[CPPredicate predicateWithFormat:@"name == $NAME"]];
    [model setFetchRequestTemplate:template forName:@"ByName"];
    return model;
}

- (void)testCopyIsDeepAndPointsIntoItself
{
    /* Apple's model conforms to CPCopying, and its copy is deep: new
       entities and properties, each referring to the copy's. */
    var model = CopyableModel();
    [self assertTrue:[model respondsToSelector:@selector(copy)]];
    var copy = [model copy];
    [self assertNotNull:copy];
    [self assertTrue:copy != model];

    var employee = [[copy entitiesByName] objectForKey:@"Employee"];
    var department = [[copy entitiesByName] objectForKey:@"Department"];
    var manager = [[copy entitiesByName] objectForKey:@"Manager"];
    [self assert:3 equals:[[copy entities] count]];
    [self assertTrue:employee != [[model entitiesByName] objectForKey:@"Employee"]];
    [self assertTrue:[employee managedObjectModel] == copy];

    var works = [[employee relationshipsByName] objectForKey:@"department"];
    [self assertTrue:[works destinationEntity] == department];
    [self assertTrue:[works inverseRelationship] == [[department relationshipsByName] objectForKey:@"employees"]];
    [self assertTrue:[[employee subentities] firstObject] == manager];
    [self assertTrue:[manager superentity] == employee];

    var name = [[employee attributesByName] objectForKey:@"name"];
    [self assertTrue:name != [[[[model entitiesByName] objectForKey:@"Employee"] attributesByName] objectForKey:@"name"]];
    [self assert:@{ @"key": @"value" } equals:[name userInfo]];

    [self assert:[CPSet setWithObject:@"7"] equals:[copy versionIdentifiers]];
    [self assert:@[ @"Employee" ] equals:[[copy entitiesForConfiguration:@"Staff"] valueForKey:@"name"]];
    var template = [copy fetchRequestTemplateForName:@"ByName"];
    [self assert:[[[model fetchRequestTemplateForName:@"ByName"] predicate] predicateFormat] equals:[[template predicate] predicateFormat]];
    [self assertTrue:[template entity] == employee];
    [self assert:[model entityVersionHashesByName] equals:[copy entityVersionHashesByName]];
}

/* Waits for the coordinator and the context, or for momc: see docs/DESIGN.md. */
- (void)testCopyOfAModelInUseCanBeEdited
{
    /* A model a coordinator uses can no longer be changed; its copy can,
       and changing the copy leaves the original as it was. */
    var model = CopyableModel();
    var coordinator =
        [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    var error = nil;
    [self assertNotNull:[coordinator addPersistentStoreWithType:CPInMemoryStoreType
                                              configuration:nil
                                                        URL:nil
                                                    options:nil
                                                      error:@ref(error)]];

    var copy = [model copy];
    var employee = [[copy entitiesByName] objectForKey:@"Employee"];
    [self assertNoThrow:function() { [employee setManagedObjectClassName:@"MBTEmployee"]; }];
    [self assert:@"MBTEmployee" equals:[employee managedObjectClassName]];
    [self assert:@"CPManagedObject" equals:[[[model entitiesByName] objectForKey:@"Employee"] managedObjectClassName]];
}

/* Waits for the coordinator and the context, or for momc: see docs/DESIGN.md. */
- (void)testCopyServesAStore
{
    var copy = [CopyableModel() copy];
    var coordinator =
        [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:copy];
    var error = nil;
    [self assertNotNull:[coordinator addPersistentStoreWithType:CPInMemoryStoreType
                                              configuration:nil
                                                        URL:nil
                                                    options:nil
                                                      error:@ref(error)]];
    var context = [[CPManagedObjectContext alloc]
        initWithConcurrencyType:CPMainQueueConcurrencyType];
    [context setPersistentStoreCoordinator:coordinator];
    var sales = [CPEntityDescription insertNewObjectForEntityForName:@"Department"
                                                           inManagedObjectContext:context];
    var ann = [CPEntityDescription insertNewObjectForEntityForName:@"Manager"
                                                         inManagedObjectContext:context];
    [ann setValue:@"Ann" forKey:@"name"];
    [ann setValue:sales forKey:@"department"];
    [self assertTrue:[context save:@ref(error)]];
    [self assert:[CPSet setWithObject:@"Ann"] equals:[[sales valueForKey:@"employees"] valueForKey:@"name"]];
}

/* Employee, and Manager under it, with a shadowed property and an
   inherited relationship. */
function InheritanceEntities()
{
    var employee = [[CPEntityDescription alloc] init];
    [employee setName:@"Employee"];
    var manager = [[CPEntityDescription alloc] init];
    [manager setName:@"Manager"];
    var department = [[CPEntityDescription alloc] init];
    [department setName:@"Department"];

    var name = [[CPAttributeDescription alloc] init];
    [name setName:@"name"];
    [name setAttributeType:CPStringAttributeType];
    var title = [[CPAttributeDescription alloc] init];
    [title setName:@"title"];
    [title setAttributeType:CPStringAttributeType];
    var managerTitle = [[CPAttributeDescription alloc] init];
    [managerTitle setName:@"title"];
    [managerTitle setAttributeType:CPStringAttributeType];
    var budget = [[CPAttributeDescription alloc] init];
    [budget setName:@"budget"];
    [budget setAttributeType:CPDecimalAttributeType];
    var works = [[CPRelationshipDescription alloc] init];
    [works setName:@"department"];
    [works setDestinationEntity:department];
    [works setMaxCount:1];
    var staff = [[CPRelationshipDescription alloc] init];
    [staff setName:@"staff"];
    [staff setDestinationEntity:employee];
    [staff setMaxCount:0];
    [works setInverseRelationship:staff];
    [staff setInverseRelationship:works];

    [employee setProperties:@[ name, title, works ]];
    [manager setProperties:@[ budget, managerTitle ]];
    [department setProperties:@[ staff ]];
    [employee setSubentities:@[ manager ]];
    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:@[ employee, manager, department ]];
    return @[ employee, manager, department, model ];
}

- (void)testSubentityPropertiesIncludeWhatItInherits
{
    /* Apple's -properties of a subentity includes its superentity's, each
       once: a property the subentity declares again shadows the inherited
       one. The order is unspecified. */
    var entities = InheritanceEntities();
    var manager = entities[1];
    var names = [[manager properties] valueForKey:@"name"];
    [self assert:([CPSet setWithObjects:@"budget", @"title", @"name", @"department", nil]) equals:[CPSet setWithArray:names]];
    [self assert:4 equals:[names count] message:@"each once"];
    [self assert:[[manager propertiesByName] count] equals:[[manager properties] count]];
    [self assert:([CPSet setWithObjects:@"name", @"title", @"department", nil]) equals:[CPSet setWithArray:[[entities[0] properties] valueForKey:@"name"]] message:@"a superentity is unchanged"];
}

/* Waits for the coordinator and the context, or for momc: see docs/DESIGN.md. */
- (void)testPropertiesByNameAreTheSameOnceTheModelIsInUse
{
    /* The dictionaries answer alike before the model is attached to a
       coordinator and after, inherited properties included, however
       often they are asked. */
    var entities = InheritanceEntities();
    var manager = entities[1];
    var kinds = function(byName)
{
        var result = [CPMutableDictionary dictionary];
        for (var name of CDEach(byName))
            [result setObject:[[byName objectForKey:name] isKindOfClass:[CPRelationshipDescription class]] ? @"relationship" : @"attribute" forKey:name];
        return result;
    };
    var properties = kinds([manager propertiesByName]);
    var attributes = kinds([manager attributesByName]);
    var relationships = kinds([manager relationshipsByName]);
    [self assert:([CPSet setWithObjects:@"budget", @"title", @"name", @"department", nil]) equals:[CPSet setWithArray:[properties allKeys]]];
    [self assert:([CPSet setWithObjects:@"budget", @"title", @"name", nil]) equals:[CPSet setWithArray:[attributes allKeys]]];
    [self assert:[CPSet setWithObject:@"department"] equals:[CPSet setWithArray:[relationships allKeys]]];

    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:entities[3]];
    var error = nil;
    [self assertNotNull:[coordinator addPersistentStoreWithType:CPInMemoryStoreType configuration:nil URL:nil options:nil error:@ref(error)]];
    for (var asked = 0; asked < 2; asked++) {
        [self assert:properties equals:kinds([manager propertiesByName])];
        [self assert:attributes equals:kinds([manager attributesByName])];
        [self assert:relationships equals:kinds([manager relationshipsByName])];
    }
}

- (void)testIsKindOfEntity
{
    var entities = InheritanceEntities();
    var employee = entities[0], manager = entities[1], department = entities[2];
    [self assertTrue:[manager isKindOfEntity:employee]];
    [self assertTrue:[manager isKindOfEntity:manager]];
    [self assertFalse:[employee isKindOfEntity:manager]];
    [self assertFalse:[manager isKindOfEntity:department]];
}

- (void)testRelationshipsToADestinationIncludeInheritedOnes
{
    /* By destination: the relationships that lead to Department. */
    var entities = InheritanceEntities();
    [self assert:@[ @"department" ] equals:[[entities[1] relationshipsWithDestinationEntity:entities[2]] valueForKey:@"name"]];
    [self assert:@[ @"staff" ] equals:[[entities[2] relationshipsWithDestinationEntity:entities[0]] valueForKey:@"name"]];
    [self assert:@[] equals:[entities[2] relationshipsWithDestinationEntity:entities[2]]];
}

/* An archive can reach a property before its entity: decoding the
   property decodes its entity while the property is half made, its name
   not read yet, and the entity, decoded, takes it in among its own. That
   is how a FreeCoreData store's cached model comes back (Apple's
   unarchiver refuses such an archive, so only here). The property decodes
   whole, and an object of the entity has its value once the model is in
   use. */
/* Waits for the coordinator and the context, or for momc: see docs/DESIGN.md. */
- (void)testAPropertyArchivedAheadOfItsEntityDecodes
{
    var entity = [[CPEntityDescription alloc] init];
    [entity setName:@"Item"];
    [entity setManagedObjectClassName:@"CDDecodedItem"];
    var attribute = [[CPAttributeDescription alloc] init];
    [attribute setName:@"title"];
    [attribute setAttributeType:CPStringAttributeType];
    [attribute setOptional:YES];
    [entity setProperties:@[ attribute ]];

    var decoded = [CPKeyedUnarchiver unarchiveObjectWithData:
        [CPKeyedArchiver archivedDataWithRootObject:@[ attribute, entity ]]];
    var title = [decoded objectAtIndex:0];
    var item = [decoded objectAtIndex:1];
    [self assert:@"title" equals:[title name]];
    [self assert:item equals:[title entity]];
    [self assert:title equals:[[item propertiesByName] objectForKey:@"title"]];

    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:@[ item ]];
    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    var error = nil;
    [self assertNotNull:[coordinator addPersistentStoreWithType:CPInMemoryStoreType configuration:nil URL:nil options:nil error:@ref(error)]];
    var context = [[CPManagedObjectContext alloc] init];
    [context setPersistentStoreCoordinator:coordinator];
    var object = [CPEntityDescription insertNewObjectForEntityForName:@"Item" inManagedObjectContext:context];
    [object setTitle:@"kept"];
    [self assert:@"kept" equals:[object title]];
}

@end

