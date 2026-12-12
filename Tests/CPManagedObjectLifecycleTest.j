@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"
@import "CDRowCacheTestStore.j"

// Translated from FreeCoreData's Tests/NSManagedObjectLifecycleTests.m (CPManagedObjectLifecycleTest).
/* CPManagedObjectLifecycleTests - managed object life cycle tests:
   awakeFromInsert/awakeFromFetch, willSave/didSave, prepareForDeletion,
   faulting callbacks, state flags, changed/committed values, and
   delete-rule propagation. */


var awakeFromInsertCount;
var awakeFromFetchCount;
var willSaveCount;
var didSaveCount;
var prepareForDeletionCount;
var willTurnIntoFaultCount;
var didTurnIntoFaultCount;

/* What an observer of a key heard: how many changes, of which kinds. */

@implementation LifecycleListener : CPObject
{
    CPUInteger heard @accessors;
}
- (void)observeValueForKeyPath:keyPath ofObject:object change:change context:context
{
    [self setHeard:[self heard] + 1];
}
@end


// TRANSLATE: declaration
/* A plain @dynamic subclass over a PROGRAMMATICALLY built model - the
   framework must synthesize these accessors no matter how the model
   was constructed (they historically existed only for models decoded
   // TRANSLATE: dot syntax
   from a compiled file, so pda.sourceText raised
   doesNotRecognizeSelector; found by the Doom3 PDA editor project). */

@implementation DynamicPDA : CPManagedObject


@end

// TRANSLATE: declaration
/* Scalar-typed @dynamic properties - the synthesized accessors must
   match the DECLARED ABI instead of boxing through object-typed IMPs: a
   float getter returning an CPNumber pointer in the integer register
   leaves the caller reading garbage from the FP register, and a BOOL
   getter reading the pointer's low byte is almost always YES.  KVC was
   unaffected, which masked the bug (reported by UDQuakeTools). */

@implementation ScalarSettings : CPManagedObject


@end

/* Custom setters for modelled properties (issue #85): -setValue:forKey:
   calls them, as KVC does and Apple does, and Core Data keeps the
   inverse of a relationship whose setter only sets its primitive value. */
var shelfTitleSetterCalls;
var shelfRankSetterCalls;
var shelfBooksSetterCalls;
var bookShelfSetterCalls;


@implementation AccessorShelf : CPManagedObject


- (void)setTitle:title
{
    shelfTitleSetterCalls++;
    [self willChangeValueForKey:@"title"];
    [self setPrimitiveValue:[title uppercaseString] forKey:@"title"];
    [self didChangeValueForKey:@"title"];
}

- (void)setRank:rank
{
    shelfRankSetterCalls++;
    [self willChangeValueForKey:@"rank"];
    [self setPrimitiveValue:[CPNumber numberWithShort:rank * 10] forKey:@"rank"];
    [self didChangeValueForKey:@"rank"];
}

- (void)setBooks:books
{
    shelfBooksSetterCalls++;
    [self willChangeValueForKey:@"books"];
    [self setPrimitiveValue:books forKey:@"books"];
    [self didChangeValueForKey:@"books"];
}

@end


@implementation AccessorBook : CPManagedObject


- (void)setShelf:shelf
{
    bookShelfSetterCalls++;
    [self willChangeValueForKey:@"shelf"];
    [self setPrimitiveValue:shelf forKey:@"shelf"];
    [self didChangeValueForKey:@"shelf"];
}

@end

/* Shelf(title, rank, books) <->> Book(shelf), with the classes above. */
function AccessorTestModel()
{
    var title = [[CPAttributeDescription alloc] init];
    [title setName:@"title"];
    [title setAttributeType:CPStringAttributeType];
    [title setOptional:YES];

    var rank = [[CPAttributeDescription alloc] init];
    [rank setName:@"rank"];
    [rank setAttributeType:CPInteger16AttributeType];
    [rank setOptional:YES];

    var books = [[CPRelationshipDescription alloc] init];
    [books setName:@"books"];
    [books setMinCount:0];
    [books setMaxCount:0];
    [books setOptional:YES];

    var shelf = [[CPRelationshipDescription alloc] init];
    [shelf setName:@"shelf"];
    [shelf setMinCount:0];
    [shelf setMaxCount:1];
    [shelf setOptional:YES];

    var shelfEntity = [[CPEntityDescription alloc] init];
    [shelfEntity setName:@"Shelf"];
    [shelfEntity setManagedObjectClassName:@"AccessorShelf"];

    var bookEntity = [[CPEntityDescription alloc] init];
    [bookEntity setName:@"Book"];
    [bookEntity setManagedObjectClassName:@"AccessorBook"];

    [books setDestinationEntity:bookEntity];
    [shelf setDestinationEntity:shelfEntity];
    [books setInverseRelationship:shelf];
    [shelf setInverseRelationship:books];
    [shelfEntity setProperties:[CPArray arrayWithObjects:title, rank, books, nil]];
    [bookEntity setProperties:[CPArray arrayWithObject:shelf]];

    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:[CPArray arrayWithObjects:shelfEntity, bookEntity, nil]];
    return model;
}

@implementation LifecyclePerson : CPManagedObject

/* Custom accessor for the transient displayName attribute; -valueForKey:
   must dispatch to it instead of reading the (empty) modeled storage. */
- displayName
{
    return [CPString stringWithFormat:@"%@ \"%@\"",
        [self valueForKey:@"name"], [self valueForKey:@"nickname"]];
}

- (void)awakeFromInsert
{
    [super awakeFromInsert];
    awakeFromInsertCount++;
}

- (void)awakeFromFetch
{
    [super awakeFromFetch];
    awakeFromFetchCount++;
}

- (void)willSave
{
    [super willSave];
    willSaveCount++;
}

- (void)didSave
{
    [super didSave];
    didSaveCount++;
}

- (void)prepareForDeletion
{
    [super prepareForDeletion];
    prepareForDeletionCount++;
}

- (void)willTurnIntoFault
{
    [super willTurnIntoFault];
    willTurnIntoFaultCount++;
}

- (void)didTurnIntoFault
{
    [super didTurnIntoFault];
    didTurnIntoFaultCount++;
}

@end

/* Model: Person(name, nickname[default "buddy"]) <->> Pet(name),
   Person.pets uses the Cascade delete rule. */
function LifecycleTestModel()
{
    var name = [[CPAttributeDescription alloc] init];
    [name setName:@"name"];
    [name setAttributeType:CPStringAttributeType];

    var nickname = [[CPAttributeDescription alloc] init];
    [nickname setName:@"nickname"];
    [nickname setAttributeType:CPStringAttributeType];
    [nickname setDefaultValue:@"buddy"];

    var displayName = [[CPAttributeDescription alloc] init];
    [displayName setName:@"displayName"];
    [displayName setAttributeType:CPStringAttributeType];
    [displayName setTransient:YES];
    [displayName setOptional:YES];

    var petName = [[CPAttributeDescription alloc] init];
    [petName setName:@"name"];
    [petName setAttributeType:CPStringAttributeType];

    var pets =
        [[CPRelationshipDescription alloc] init];
    [pets setName:@"pets"];
    [pets setMinCount:0];
    [pets setMaxCount:0];
    [pets setDeleteRule:CPCascadeDeleteRule];

    var owner =
        [[CPRelationshipDescription alloc] init];
    [owner setName:@"owner"];
    [owner setMinCount:1];
    [owner setMaxCount:1];

    var personEntity = [[CPEntityDescription alloc] init];
    [personEntity setName:@"Person"];
    [personEntity setManagedObjectClassName:@"LifecyclePerson"];
    [personEntity setProperties:
        [CPArray arrayWithObjects:name, nickname, displayName, pets, nil]];

    var petEntity = [[CPEntityDescription alloc] init];
    [petEntity setName:@"Pet"];
    [petEntity setManagedObjectClassName:@"CPManagedObject"];
    [petEntity setProperties:[CPArray arrayWithObjects:petName, owner, nil]];

    [pets setDestinationEntity:petEntity];
    [owner setDestinationEntity:personEntity];
    [pets setInverseRelationship:owner];
    [owner setInverseRelationship:pets];

    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:
        [CPArray arrayWithObjects:personEntity, petEntity, nil]];
    return model;
}

/* Counts what it is told of. */

@implementation LifecycleKVOWatcher : CPObject
{
    int told @accessors;
}
- (void)observeValueForKeyPath:keyPath ofObject:object change:change context:context
{
    [self setTold:[self told] + 1];
}
@end



/* Which changes a context's notification told of, last. */

@implementation ChangesListener : CPObject
{
    CPString told @accessors;
}
- (void)contextChanged:note
{
    var keys = [CPMutableArray array];
    for (var key of CDEach(@[ CPInsertedObjectsKey, CPUpdatedObjectsKey, CPDeletedObjectsKey ]))
        if ([[note userInfo] objectForKey:key] != nil)
            [keys addObject:key];
    [self setTold:[keys componentsJoinedByString:@","]];
}
@end

@implementation CPManagedObjectLifecycleTest : OJTestCase
{
    CPManagedObjectModel model @accessors;
    CPPersistentStoreCoordinator psc @accessors;
    CPManagedObjectContext ctx @accessors;
}

- (void)setUp
{
    awakeFromInsertCount = 0;
    awakeFromFetchCount = 0;
    willSaveCount = 0;
    didSaveCount = 0;
    prepareForDeletionCount = 0;
    willTurnIntoFaultCount = 0;
    didTurnIntoFaultCount = 0;

    [self setModel:LifecycleTestModel()];
    [self setPsc:[[CPPersistentStoreCoordinator alloc]
                   initWithManagedObjectModel:[self model]]];
    var error = nil;
    [[self psc] addPersistentStoreWithType:CPInMemoryStoreType
                           configuration:nil URL:nil options:nil
                                   error:@ref(error)];
    [self setCtx:[[CPManagedObjectContext alloc] init]];
    [[self ctx] setPersistentStoreCoordinator:[self psc]];
}

- (void)tearDown
{
    [self setCtx:nil];
    [self setPsc:nil];
    [self setModel:nil];
}

- insertPersonNamed:name
{
    var person =
        [CPEntityDescription insertNewObjectForEntityForName:@"Person"
                                      inManagedObjectContext:[self ctx]];
    [person setValue:name forKey:@"name"];
    return person;
}

- fetchAllPeopleInContext:ctx
{
    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[[[self model] entitiesByName] objectForKey:@"Person"]];
    var error = nil;
    var result = [ctx executeFetchRequest:fetch error:@ref(error)];
    [self assertNotNull:result];
    return result;
}

/* -- insertion ----------------------------------------------------------- */

- (void)testAwakeFromInsertCalledOnceOnInsertion
{
    var person = [self insertPersonNamed:@"Alice"];

    [self assertNotNull:person];
    [self assert:1 equals:awakeFromInsertCount];
    [self assert:0 equals:(awakeFromFetchCount) || 0];
}

- (void)testDefaultValuesAreAppliedBeforeAwakeFromInsert
{
    var person = [self insertPersonNamed:@"Alice"];

    [self assert:@"buddy" equals:[person valueForKey:@"nickname"]];
}

- (void)testNewlyInsertedObjectStateFlags
{
    var person = [self insertPersonNamed:@"Alice"];

    [self assertTrue:[person isInserted]];
    [self assertFalse:[person isDeleted]];
    [self assertFalse:[person isFault]];
    [self assertNotNull:[person managedObjectContext]];
    [self assertTrue:[[person objectID] isTemporaryID]];
}

/* -- saving -------------------------------------------------------------- */

/* An object inserted and then changed is inserted, not updated, until it
   is saved; changed after, it is updated. */
- (void)testAnInsertedObjectChangedIsNotUpdated
{
    var person = [self insertPersonNamed:@"Alice"];
    [person setValue:@"Alicia" forKey:@"name"];
    [[self ctx] processPendingChanges];
    [self assertTrue:[[[self ctx] insertedObjects] containsObject:person]];
    [self assertFalse:[[[self ctx] updatedObjects] containsObject:person]];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];
    [person setValue:@"Ali" forKey:@"name"];
    [self assertTrue:[[[self ctx] updatedObjects] containsObject:person]];
    [self assertFalse:[[[self ctx] insertedObjects] containsObject:person]];
}

- (void)testWillSaveAndDidSaveCalledOnSave
{
    [self insertPersonNamed:@"Alice"];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];
    [self assert:1 equals:willSaveCount];
    [self assert:1 equals:didSaveCount];
}

- (void)testStateFlagsAfterSave
{
    var person = [self insertPersonNamed:@"Alice"];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    [self assertFalse:[person isInserted]];
    [self assertFalse:[person isUpdated]];
    [self assertFalse:[person isDeleted]];
    [self assertFalse:[[person objectID] isTemporaryID]];
}

- (void)testIsUpdatedAfterModification
{
    var person = [self insertPersonNamed:@"Alice"];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    [person setValue:@"Alicia" forKey:@"name"];
    [self assertTrue:[person isUpdated]];
    [self assertFalse:[person isInserted]];

    [self assertTrue:[[self ctx] save:@ref(error)]];
    [self assertFalse:[person isUpdated]];
}

- (void)testChangedValuesTracksModificationsAndResetsOnSave
{
    var person = [self insertPersonNamed:@"Alice"];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    [person setValue:@"Alicia" forKey:@"name"];
    var changed = [person changedValues];
    [self assert:@"Alicia" equals:[changed objectForKey:@"name"]];

    [self assertTrue:[[self ctx] save:@ref(error)]];
    [self assert:0 equals:([[person changedValues] count]) || 0];
    [self assert:@"Alicia" equals:[person valueForKey:@"name"]];
}

- (void)testCommittedValuesForKeysReflectsPersistedState
{
    var person = [self insertPersonNamed:@"Alice"];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    [person setValue:@"Alicia" forKey:@"name"];

    /* Committed values reflect the store, not the pending change. */
    var committed = [person committedValuesForKeys:
        [CPArray arrayWithObject:@"name"]];
    [self assert:@"Alice" equals:[committed objectForKey:@"name"]];

    [self assertTrue:[[self ctx] save:@ref(error)]];
    committed = [person committedValuesForKeys:
        [CPArray arrayWithObject:@"name"]];
    [self assert:@"Alicia" equals:[committed objectForKey:@"name"]];
}

/* -- fetching / faulting -------------------------------------------------- */

- (void)testAwakeFromFetchCalledWhenObjectIsUnfaulted
{
    [self insertPersonNamed:@"Alice"];
    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    /* A second context on the same coordinator faults the object in. */
    var ctx2 = [[CPManagedObjectContext alloc] init];
    [ctx2 setPersistentStoreCoordinator:[self psc]];

    awakeFromFetchCount = 0;
    var people = [self fetchAllPeopleInContext:ctx2];
    [self assert:1 equals:[people count]];

    var fetched = [people objectAtIndex:0];
    [self assert:@"Alice" equals:[fetched valueForKey:@"name"]];
    [self assert:1 equals:awakeFromFetchCount];
    [self assertFalse:[fetched isFault]];
}

- (void)testRefreshObjectTurnsObjectBackIntoFault
{
    var person = [self insertPersonNamed:@"Alice"];
    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    [person setValue:@"Alicia" forKey:@"name"];

    willTurnIntoFaultCount = 0;
    didTurnIntoFaultCount = 0;
    [[self ctx] refreshObject:person mergeChanges:NO];

    [self assertTrue:[person isFault]];
    [self assert:1 equals:willTurnIntoFaultCount];
    [self assert:1 equals:didTurnIntoFaultCount];

    /* The pending change was discarded; unfaulting reloads store data. */
    [self assert:@"Alice" equals:[person valueForKey:@"name"]];
    [self assertFalse:[person isFault]];
}

- (void)testRefreshObjectMergingChangesKeepsPendingEdits
{
    var person = [self insertPersonNamed:@"Alice"];
    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    [person setValue:@"Alicia" forKey:@"name"];
    [[self ctx] refreshObject:person mergeChanges:YES];

    [self assert:@"Alicia" equals:[person valueForKey:@"name"]];
}

/* -- deletion ------------------------------------------------------------ */

- (void)testPrepareForDeletionCalledOnDelete
{
    var person = [self insertPersonNamed:@"Alice"];
    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    [[self ctx] deleteObject:person];
    [self assert:1 equals:prepareForDeletionCount];
    [self assertTrue:[person isDeleted]];

    /* Apple re-invokes the callback on a repeated delete. */
    [[self ctx] deleteObject:person];
    [self assert:2 equals:prepareForDeletionCount];
}

- (void)testDeleteAndSaveRemovesObjectFromStore
{
    var person = [self insertPersonNamed:@"Alice"];
    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    [[self ctx] deleteObject:person];
    [self assertTrue:[[self ctx] save:@ref(error)]];
    [self assertFalse:[person isDeleted]];

    [self assert:0 equals:([[self fetchAllPeopleInContext:[self ctx]] count]) || 0];
}

- (void)testCascadeDeleteRulePropagatesToRelatedObjects
{
    var person = [self insertPersonNamed:@"Alice"];
    var pet =
        [CPEntityDescription insertNewObjectForEntityForName:@"Pet"
                                      inManagedObjectContext:[self ctx]];
    [pet setValue:@"Rex" forKey:@"name"];
    [pet setValue:person forKey:@"owner"];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    [[self ctx] deleteObject:person];
    [self assertTrue:[[self ctx] save:@ref(error)]];

    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[[[self model] entitiesByName] objectForKey:@"Pet"]];
    var pets = [[self ctx] executeFetchRequest:fetch error:@ref(error)];
    [self assert:0 equals:([pets count]) || 0];
}

/* -- rollback ------------------------------------------------------------ */

- (void)testRollbackDiscardsPendingChanges
{
    var person = [self insertPersonNamed:@"Alice"];
    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    [person setValue:@"Alicia" forKey:@"name"];
    var doomed = [self insertPersonNamed:@"Bob"];
    [[self ctx] deleteObject:person];

    [[self ctx] rollback];

    [self assert:0 equals:([[[self ctx] insertedObjects] count]) || 0];
    [self assert:0 equals:([[[self ctx] updatedObjects] count]) || 0];
    [self assert:0 equals:([[[self ctx] deletedObjects] count]) || 0];
    [self assert:@"Alice" equals:[person valueForKey:@"name"]];
    [self assertNull:[[self ctx] objectRegisteredForID:[doomed objectID]]];
}

/* -- custom accessors ----------------------------------------------------- */

- (void)testValueForKeyDispatchesToCustomAccessor
{
    var person = [self insertPersonNamed:@"Alice"];

    /* The transient displayName attribute is computed by the accessor
       implemented on LifecyclePerson. */
    [self assert:@"Alice \"buddy\"" equals:[person valueForKey:@"displayName"]];
    /* Attributes without a custom accessor still read modeled storage. */
    [self assert:@"Alice" equals:[person valueForKey:@"name"]];
}

// TRANSLATE: declaration
/* Direct property messages on a @dynamic subclass, model built in
   code (never through initWithCoder:). */
- (void)testDynamicAccessorsOnProgrammaticModel
{
    var sourceText =
        [[CPAttributeDescription alloc] init];
    [sourceText setName:@"sourceText"];
    [sourceText setAttributeType:CPStringAttributeType];
    [sourceText setOptional:YES];

    var linked =
        [[CPRelationshipDescription alloc] init];
    [linked setName:@"linked"];
    [linked setMinCount:0];
    [linked setMaxCount:1];
    [linked setOptional:YES];
    [linked setDeleteRule:CPNullifyDeleteRule];

    var pdaEntity = [[CPEntityDescription alloc] init];
    [pdaEntity setName:@"PDA"];
    [pdaEntity setManagedObjectClassName:@"DynamicPDA"];
    [pdaEntity setProperties:
        [CPArray arrayWithObjects:sourceText, linked, nil]];
    [linked setDestinationEntity:pdaEntity];

    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:[CPArray arrayWithObject:pdaEntity]];

    var psc = [[CPPersistentStoreCoordinator alloc]
        initWithManagedObjectModel:model];
    var error = nil;
    var store =
        [psc addPersistentStoreWithType:CPInMemoryStoreType
                          configuration:nil
                                    URL:nil
                                options:nil
                                  error:@ref(error)];
    [self assertNotNull:store];

    var ctx = [[CPManagedObjectContext alloc] init];
    [ctx setPersistentStoreCoordinator:psc];

    var pda = [CPEntityDescription insertNewObjectForEntityForName:@"PDA"
                                      inManagedObjectContext:ctx];
    var other = [CPEntityDescription insertNewObjectForEntityForName:@"PDA"
                                      inManagedObjectContext:ctx];

    /* The direct sends that used to raise doesNotRecognizeSelector. */
    [pda setSourceText:@"personal data assistant"];
    [other setSourceText:@"other"];
    [pda setLinked:other];

    [self assert:@"personal data assistant" equals:[pda sourceText]];
    [self assert:other equals:[pda linked]];

    [self assertTrue:[ctx save:@ref(error)]];

    /* And they read persisted state through a fresh context. */
    var ctx2 = [[CPManagedObjectContext alloc] init];
    [ctx2 setPersistentStoreCoordinator:psc];

    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[CPEntityDescription entityForName:@"PDA"
                                 inManagedObjectContext:ctx2]];
    [fetch setPredicate:[CPPredicate predicateWithFormat:
        @"sourceText == %@", @"personal data assistant"]];

    var fetched = [ctx2 executeFetchRequest:fetch error:@ref(error)];
    [self assert:1 equals:[fetched count]];

    var reloaded = [fetched lastObject];
    [self assert:@"personal data assistant" equals:[reloaded sourceText]];
    [self assert:@"other" equals:[[reloaded linked] sourceText]];
}

/* -- custom setters (issue #85) ------------------------------------------- */

- accessorContext
{
    shelfTitleSetterCalls = 0;
    shelfRankSetterCalls = 0;
    shelfBooksSetterCalls = 0;
    bookShelfSetterCalls = 0;

    var psc = [[CPPersistentStoreCoordinator alloc]
        initWithManagedObjectModel:AccessorTestModel()];
    [psc addPersistentStoreWithType:CPInMemoryStoreType configuration:nil
                                URL:nil options:nil error:nil];
    var context = [[CPManagedObjectContext alloc] init];
    [context setPersistentStoreCoordinator:psc];
    return context;
}

- (void)testSetValueForKeyCallsCustomAttributeSetter
{
    var context = [self accessorContext];
    var shelf = [CPEntityDescription
        insertNewObjectForEntityForName:@"Shelf" inManagedObjectContext:context];

    [shelf setTitle:@"a"];
    [self assert:1 equals:shelfTitleSetterCalls];

    [shelf setValue:@"b" forKey:@"title"];
    [self assert:2 equals:shelfTitleSetterCalls];
    [self assert:@"B" equals:[shelf valueForKey:@"title"]];

    [shelf setValue:@"c" forKeyPath:@"title"];
    [self assert:3 equals:shelfTitleSetterCalls];

    var values = [CPDictionary dictionaryWithObject:@"d" forKey:@"title"];
    [shelf setValuesForKeysWithDictionary:values];
    [self assert:4 equals:shelfTitleSetterCalls];
    [self assert:@"D" equals:[shelf title]];

    [shelf setValue:nil forKey:@"title"];
    [self assert:5 equals:shelfTitleSetterCalls];
    [self assertNull:[shelf title]];
}

/* A scalar setter is given the value unboxed, as KVC gives it. */
- (void)testSetValueForKeyCallsCustomScalarSetter
{
    var context = [self accessorContext];
    var shelf = [CPEntityDescription
        insertNewObjectForEntityForName:@"Shelf" inManagedObjectContext:context];

    [shelf setValue:[CPNumber numberWithInt:3] forKey:@"rank"];
    [self assert:1 equals:shelfRankSetterCalls];
    [self assert:[CPNumber numberWithInt:30] equals:[shelf valueForKey:@"rank"]];
}

/* A to-one setter that only sets the primitive value, as objects: the
   inverse follows, and the old owner lets the book go. */
- (void)testSetValueForKeyCallsCustomToOneSetterAndKeepsTheInverse
{
    var context = [self accessorContext];
    var first = [CPEntityDescription
        insertNewObjectForEntityForName:@"Shelf" inManagedObjectContext:context];
    var second = [CPEntityDescription
        insertNewObjectForEntityForName:@"Shelf" inManagedObjectContext:context];
    var book = [CPEntityDescription
        insertNewObjectForEntityForName:@"Book" inManagedObjectContext:context];

    [book setValue:first forKey:@"shelf"];
    [self assert:1 equals:bookShelfSetterCalls];
    [self assert:first equals:[book valueForKey:@"shelf"]];
    [self assertTrue:[[first valueForKey:@"books"] containsObject:book]];

    [book setValue:second forKey:@"shelf"];
    [self assert:2 equals:bookShelfSetterCalls];
    [self assert:second equals:[book valueForKey:@"shelf"]];
    [self assertTrue:[[second valueForKey:@"books"] containsObject:book]];
    [self assert:0 equals:([[first valueForKey:@"books"] count]) || 0];

    [book setValue:nil forKey:@"shelf"];
    [self assert:3 equals:bookShelfSetterCalls];
    [self assertNull:[book valueForKey:@"shelf"]];
    [self assert:0 equals:([[second valueForKey:@"books"] count]) || 0];

    var error = nil;
    [self assertTrue:[context save:@ref(error)]];
}

/* A to-one set to the object it already names changes nothing of that
   object's to-many inverse, and its observers hear nothing: as on Apple,
   where a list bound to the inverse keeps what is chosen. Both ways a
   relationship is set: a class's own setter, and CPManagedObject's. */
- (void)testAToOneSetToWhatItIsTellsTheInverseNothing
{
    var context = [self accessorContext];
    var shelf = [CPEntityDescription
        insertNewObjectForEntityForName:@"Shelf" inManagedObjectContext:context];
    var other = [CPEntityDescription
        insertNewObjectForEntityForName:@"Shelf" inManagedObjectContext:context];
    var book = [CPEntityDescription
        insertNewObjectForEntityForName:@"Book" inManagedObjectContext:context];
    [book setValue:shelf forKey:@"shelf"];
    var listener = [[LifecycleListener alloc] init];
    [shelf addObserver:listener forKeyPath:@"books" options:0 context:nil];
    [book setValue:shelf forKey:@"shelf"];
    [self assert:0 equals:([listener heard]) || 0 message:@"the shelf's books are as they were"];
    [self assertTrue:[[shelf valueForKey:@"books"] containsObject:book]];
    [book setValue:other forKey:@"shelf"];
    [self assert:1 equals:[listener heard] message:@"moved to another shelf: heard once"];
    [self assert:0 equals:([[shelf valueForKey:@"books"] count]) || 0];
    [shelf removeObserver:listener forKeyPath:@"books"];

    var vehicle = [[CPEntityDescription alloc] init];
    [vehicle setName:@"Vehicle"];
    var record = [[CPEntityDescription alloc] init];
    [record setName:@"Record"];
    var records = [[CPRelationshipDescription alloc] init];
    [records setName:@"records"];
    [records setDestinationEntity:record];
    [records setMinCount:0];
    [records setMaxCount:0];
    var of = [[CPRelationshipDescription alloc] init];
    [of setName:@"vehicle"];
    [of setDestinationEntity:vehicle];
    [of setMinCount:0];
    [of setMaxCount:1];
    [records setInverseRelationship:of];
    [of setInverseRelationship:records];
    [vehicle setProperties:@[ records ]];
    [record setProperties:@[ of ]];
    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:@[ vehicle, record ]];
    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    var error = nil;
    [self assertNotNull:[coordinator addPersistentStoreWithType:CPInMemoryStoreType configuration:nil URL:nil options:nil error:@ref(error)]];
    var plain = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [plain setPersistentStoreCoordinator:coordinator];
    var car = [CPEntityDescription insertNewObjectForEntityForName:@"Vehicle" inManagedObjectContext:plain];
    var fillUp = [CPEntityDescription insertNewObjectForEntityForName:@"Record" inManagedObjectContext:plain];
    [fillUp setValue:car forKey:@"vehicle"];
    [self assertTrue:[plain save:@ref(error)]];
    var carListener = [[LifecycleListener alloc] init];
    [car addObserver:carListener forKeyPath:@"records" options:0 context:nil];
    [fillUp setValue:car forKey:@"vehicle"];
    [plain processPendingChanges];
    [self assert:0 equals:([carListener heard]) || 0 message:@"the vehicle's records are as they were"];
    [self assert:1 equals:[[car valueForKey:@"records"] count]];
    [car removeObserver:carListener forKeyPath:@"records"];
}

- (void)testSetValueForKeyCallsCustomToManySetterAndKeepsTheInverse
{
    var context = [self accessorContext];
    var first = [CPEntityDescription
        insertNewObjectForEntityForName:@"Shelf" inManagedObjectContext:context];
    var second = [CPEntityDescription
        insertNewObjectForEntityForName:@"Shelf" inManagedObjectContext:context];
    var one = [CPEntityDescription
        insertNewObjectForEntityForName:@"Book" inManagedObjectContext:context];
    var two = [CPEntityDescription
        insertNewObjectForEntityForName:@"Book" inManagedObjectContext:context];

    [one setValue:first forKey:@"shelf"];
    [second setValue:[CPSet setWithObjects:one, two, nil] forKey:@"books"];
    [self assert:1 equals:shelfBooksSetterCalls];
    [self assert:second equals:[one shelf]];
    [self assert:second equals:[two shelf]];
    [self assert:0 equals:([[first valueForKey:@"books"] count]) || 0];
    [self assert:2 equals:[[second valueForKey:@"books"] count]];

    var error = nil;
    [self assertTrue:[context save:@ref(error)]];

    var reader = [[CPManagedObjectContext alloc] init];
    [reader setPersistentStoreCoordinator:[context persistentStoreCoordinator]];
    var saved = [reader existingObjectWithID:[second objectID] error:nil];
    [self assert:2 equals:[[saved valueForKey:@"books"] count]];
}

/* Called directly, not through KVC, a custom relationship setter that
   only sets the primitive value keeps the inverse too. */
- (void)testCustomRelationshipSettersCalledDirectlyKeepTheInverse
{
    var context = [self accessorContext];
    var first = [CPEntityDescription
        insertNewObjectForEntityForName:@"Shelf" inManagedObjectContext:context];
    var second = [CPEntityDescription
        insertNewObjectForEntityForName:@"Shelf" inManagedObjectContext:context];
    var one = [CPEntityDescription
        insertNewObjectForEntityForName:@"Book" inManagedObjectContext:context];
    var two = [CPEntityDescription
        insertNewObjectForEntityForName:@"Book" inManagedObjectContext:context];

    [one setShelf:first];
    [self assert:1 equals:bookShelfSetterCalls];
    [self assert:first equals:[one shelf]];
    [self assertTrue:[[first books] containsObject:one]];

    [second setBooks:[CPSet setWithObjects:one, two, nil]];
    [self assert:1 equals:shelfBooksSetterCalls];
    [self assert:second equals:[one shelf]];
    [self assert:second equals:[two shelf]];
    [self assert:0 equals:([[first books] count]) || 0];

    [two setShelf:nil];
    [self assert:1 equals:[[second books] count]];
    [self assertFalse:[[second books] containsObject:two]];

    var error = nil;
    [self assertTrue:[context save:@ref(error)]];

    var reader = [[CPManagedObjectContext alloc] init];
    [reader setPersistentStoreCoordinator:[context persistentStoreCoordinator]];
    var saved = [reader existingObjectWithID:[one objectID] error:nil];
    [self assert:[second objectID] equals:[[saved valueForKey:@"shelf"] objectID]];
}

/* An observed object - whose class key-value observing may have swapped
   for one with notifying setters of its own - calls the class's setter
   once, and its observer is told. */
- (void)testSetValueForKeyCallsCustomSetterOfAnObservedObject
{
    var context = [self accessorContext];
    var shelf = [CPEntityDescription
        insertNewObjectForEntityForName:@"Shelf" inManagedObjectContext:context];
    var book = [CPEntityDescription
        insertNewObjectForEntityForName:@"Book" inManagedObjectContext:context];
    var watcher = [[LifecycleKVOWatcher alloc] init];

    [shelf addObserver:watcher forKeyPath:@"title" options:CPKeyValueObservingOptionNew context:nil];
    [book addObserver:watcher forKeyPath:@"shelf" options:CPKeyValueObservingOptionNew context:nil];
    [shelf setValue:@"a" forKey:@"title"];
    [book setValue:shelf forKey:@"shelf"];
    [shelf removeObserver:watcher forKeyPath:@"title"];
    [book removeObserver:watcher forKeyPath:@"shelf"];

    [self assert:1 equals:shelfTitleSetterCalls];
    [self assert:1 equals:bookShelfSetterCalls];
    [self assert:@"A" equals:[shelf title]];
    [self assertTrue:[[shelf valueForKey:@"books"] containsObject:book]];
    [self assertTrue:([watcher told]) >= (2)];
}

/* The collection proxies change a relationship as Apple's do, without
   the class's setter, and keep the inverse. */
- (void)testMutableSetProxyDoesNotCallCustomSetter
{
    var context = [self accessorContext];
    var shelf = [CPEntityDescription
        insertNewObjectForEntityForName:@"Shelf" inManagedObjectContext:context];
    var book = [CPEntityDescription
        insertNewObjectForEntityForName:@"Book" inManagedObjectContext:context];

    [[shelf mutableSetValueForKey:@"books"] addObject:book];
    [self assert:0 equals:(shelfBooksSetterCalls) || 0];
    [self assert:shelf equals:[book shelf]];

    [[shelf mutableSetValueForKey:@"books"] removeObject:book];
    [self assert:0 equals:(shelfBooksSetterCalls) || 0];
    [self assertNull:[book shelf]];
}

// TRANSLATE: declaration
/* Scalar-typed @dynamic properties read and write correctly through
   direct property syntax - the synthesized IMPs must match the
   declared ABI (float returned in the FP register, etc.), not box
   everything as objects.  The UDQuakeTools repro: a Float attribute
   defaulting to 1.5 read 1.5 via KVC but garbage via the property. */
- (void)testScalarDynamicAccessors
{
    var depthHack = [[CPAttributeDescription alloc] init];
    [depthHack setName:@"depthHack"];
    [depthHack setAttributeType:CPFloatAttributeType];
    [depthHack setDefaultValue:[CPNumber numberWithFloat:1.5]];
    [depthHack setOptional:YES];

    var ratio = [[CPAttributeDescription alloc] init];
    [ratio setName:@"ratio"];
    [ratio setAttributeType:CPDoubleAttributeType];
    [ratio setOptional:YES];

    var enabled = [[CPAttributeDescription alloc] init];
    [enabled setName:@"enabled"];
    [enabled setAttributeType:CPBooleanAttributeType];
    [enabled setOptional:YES];

    var hitCount = [[CPAttributeDescription alloc] init];
    [hitCount setName:@"hitCount"];
    [hitCount setAttributeType:CPInteger32AttributeType];
    [hitCount setOptional:YES];

    var bigCount = [[CPAttributeDescription alloc] init];
    [bigCount setName:@"bigCount"];
    [bigCount setAttributeType:CPInteger64AttributeType];
    [bigCount setOptional:YES];

    var label = [[CPAttributeDescription alloc] init];
    [label setName:@"label"];
    [label setAttributeType:CPStringAttributeType];
    [label setOptional:YES];

    var entity = [[CPEntityDescription alloc] init];
    [entity setName:@"Settings"];
    [entity setManagedObjectClassName:@"ScalarSettings"];
    [entity setProperties:[CPArray arrayWithObjects:
        depthHack, ratio, enabled, hitCount, bigCount, label, nil]];

    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:[CPArray arrayWithObject:entity]];

    var psc = [[CPPersistentStoreCoordinator alloc]
        initWithManagedObjectModel:model];
    var error = nil;
    var store =
        [psc addPersistentStoreWithType:CPInMemoryStoreType
                          configuration:nil
                                    URL:nil
                                options:nil
                                  error:@ref(error)];
    [self assertNotNull:store];

    var ctx = [[CPManagedObjectContext alloc] init];
    [ctx setPersistentStoreCoordinator:psc];

    var settings = [CPEntityDescription insertNewObjectForEntityForName:@"Settings"
                                      inManagedObjectContext:ctx];

    /* The repro itself: the modeled default must come back through the
       property exactly as it does through KVC. */
    [self assert:1.5 equals:[settings depthHack]];
    [self assert:1.5 equals:[[settings valueForKey:@"depthHack"] floatValue]];

    /* Unset scalar properties read as zero/NO, not as the low bits of
       an CPNumber pointer (the old BOOL bug: almost always YES). */
    [self assertFalse:[settings enabled]];
    [self assert:0 equals:([settings ratio]) || 0];
    [self assert:0 equals:([settings hitCount]) || 0];

    [settings setDepthHack:0.25];
    [settings setRatio:2.75];
    [settings setEnabled:YES];
    [settings setHitCount:-42];
    [settings setBigCount:1 << 40];
    [settings setLabel:@"pda"];

    [self assert:0.25 equals:[settings depthHack]];
    [self assert:2.75 equals:[settings ratio]];
    [self assertTrue:[settings enabled]];
    [self assert:-42 equals:[settings hitCount]];
    [self assert:(1 << 40) equals:[settings bigCount]];
    [self assert:@"pda" equals:[settings label]];

    /* Property writes and KVC reads agree (and vice versa). */
    [self assert:[CPNumber numberWithDouble:2.75] equals:[settings valueForKey:@"ratio"]];
    [settings setValue:[CPNumber numberWithInt:7] forKey:@"hitCount"];
    [self assert:7 equals:[settings hitCount]];

    [self assertTrue:[ctx save:@ref(error)]];

    /* Persisted values come back through the typed accessors in a
       fresh context. */
    var ctx2 = [[CPManagedObjectContext alloc] init];
    [ctx2 setPersistentStoreCoordinator:psc];

    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[CPEntityDescription entityForName:@"Settings"
                                 inManagedObjectContext:ctx2]];

    var reloadedSettings =
        [[ctx2 executeFetchRequest:fetch error:@ref(error)] lastObject];
    [self assertNotNull:reloadedSettings];
    [self assert:0.25 equals:[reloadedSettings depthHack]];
    [self assert:2.75 equals:[reloadedSettings ratio]];
    [self assertTrue:[reloadedSettings enabled]];
    [self assert:7 equals:[reloadedSettings hitCount]];
    [self assert:(1 << 40) equals:[reloadedSettings bigCount]];
    [self assert:@"pda" equals:[reloadedSettings label]];
}

/* The to-many set returned by -valueForKey: is mutable, and mutating
   it edits the relationship through the model - change tracking and
   inverse maintenance included.  This is the CPArrayController
   contentSet-binding scenario from UDQuakeTools: GNUstep's
   -[CPArrayController remove:] mutates the bound collection in place,
   which used to raise doesNotRecognizeSelector on the immutable
   relationship set and wedge the app mid-event.  Apple's relationship
   set (_NSFaultingMutableSet) accepts the same mutations. */
- (void)testToManyRelationshipSetIsMutable
{
    var person = [self insertPersonNamed:@"Alice"];
    var pet1 =
        [CPEntityDescription insertNewObjectForEntityForName:@"Pet"
                                      inManagedObjectContext:[self ctx]];
    [pet1 setValue:@"Rex" forKey:@"name"];
    [pet1 setValue:person forKey:@"owner"];
    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    var pets = [person valueForKey:@"pets"];
    [self assertTrue:[pets isKindOfClass:[CPMutableSet class]]];
    [self assert:1 equals:[pets count]];

    /* -member: answers with the managed object itself. */
    [self assert:pet1 equals:[pets member:pet1]];
    [self assertTrue:[pets containsObject:pet1]];

    /* The "+" flow: add through the collection. */
    var pet2 =
        [CPEntityDescription insertNewObjectForEntityForName:@"Pet"
                                      inManagedObjectContext:[self ctx]];
    [pet2 setValue:@"Fido" forKey:@"name"];
    [pets addObject:pet2];

    [self assert:2 equals:[pets count]];
    [self assertTrue:[pets containsObject:pet2]];

    /* The port routes the mutation through -setValue:forKey:, so the
       inverse is wired and the change is tracked. */
    [self assert:person equals:[pet2 valueForKey:@"owner"]];
    [self assertTrue:[person isUpdated]];

    /* The "-" flow that used to hang: remove the selected row through
       the same collection. */
    [pets removeObject:pet2];

    [self assert:1 equals:[pets count]];
    [self assertTrue:[pets containsObject:pet1]];
    [self assertNull:[pet2 valueForKey:@"owner"]];

    /* Removing a non-member is a no-op, not an error. */
    [pets removeObject:pet2];
    [self assert:1 equals:[pets count]];

    /* pet2 is detached but still inserted; discard it so the save does
       not trip owner's minCount validation. */
    [[self ctx] deleteObject:pet2];

    [self assertTrue:[[self ctx] save:@ref(error)]];

    var ctx2 = [[CPManagedObjectContext alloc] init];
    [ctx2 setPersistentStoreCoordinator:[self psc]];
    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[[[self model] entitiesByName] objectForKey:@"Person"]];
    var reloaded =
        [[ctx2 executeFetchRequest:fetch error:@ref(error)] lastObject];
    var reloadedPets = [reloaded valueForKey:@"pets"];
    [self assert:1 equals:[reloadedPets count]];
    [self assert:@"Rex" equals:[[reloadedPets anyObject] valueForKey:@"name"]];
}

/* Pending changes process on an ordinary run loop turn - the
   objects-did-change notification must not wait for an explicit
   -processPendingChanges or a save.  (The port's deferred processing
   was filed under CPRunLoopCommonModes, which GNUstep's run loop
   matches literally, so the performer never fired; reported by
   UDQuakeTools.) */
- (void)testPendingChangesProcessOnRunLoopTurn
{
    var person = [self insertPersonNamed:@"Alice"];
    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    var notified = NO;
    var personListed = NO;
    var observer = [[CPNotificationCenter defaultCenter]
        addObserverForName:CPManagedObjectContextObjectsDidChangeNotification
                    object:[self ctx]
                     queue:nil
                usingBlock:function(note)
{
        notified = YES;
        personListed = [[[note userInfo]
            objectForKey:CPUpdatedObjectsKey] containsObject:person];
    }];

    [person setValue:@"Bob" forKey:@"name"];

    /* No explicit processPendingChanges - just turn the run loop. */
    var deadline = [CPDate dateWithTimeIntervalSinceNow:2.0];
    while (!notified && [deadline timeIntervalSinceNow] > 0)
        [[CPRunLoop mainRunLoop]
            runMode:CPDefaultRunLoopMode
         beforeDate:[CPDate dateWithTimeIntervalSinceNow:0.05]];

    [[CPNotificationCenter defaultCenter] removeObserver:observer];

    [self assertTrue:notified message:@"objects-did-change never fired on a run loop turn"];
    [self assertTrue:personListed];
}

/* An object inserted and deleted before any save never reaches a store:
   Apple takes it out of its context when it processes pending changes.  Relating another object to
   it afterwards is relating objects in different contexts, which Apple
   refuses with CPInvalidArgumentException rather than saving a
   relationship to a row that will never exist. */
- (void)testDeletingAnUnsavedObjectTakesItOutOfItsContext
{
    var person =
        [CPEntityDescription insertNewObjectForEntityForName:@"Person"
                                      inManagedObjectContext:[self ctx]];
    [person setValue:@"Ann" forKey:@"name"];

    [[self ctx] deleteObject:person];
    [[self ctx] processPendingChanges];

    [self assertNull:[person managedObjectContext]];
    [self assertFalse:[[[self ctx] registeredObjects] containsObject:person]];
    [self assertFalse:[[[self ctx] insertedObjects] containsObject:person]];
    [self assertFalse:[[[self ctx] deletedObjects] containsObject:person]];

    var pet =
        [CPEntityDescription insertNewObjectForEntityForName:@"Pet"
                                      inManagedObjectContext:[self ctx]];
    [pet setValue:@"Rex" forKey:@"name"];
    [self assertThrows:function() { [pet setValue:person forKey:@"owner"]; }] /* named CPInvalidArgumentException */;
}

/* Apple refuses a relationship between objects of different contexts
   however it is established, not only through -setValue:forKey:.  An
   object deleted before it was ever saved has left its context, so it is
   refused the same way. */
- (void)testRelatingAcrossContextsIsRefusedThroughEveryMutator
{
    var person =
        [CPEntityDescription insertNewObjectForEntityForName:@"Person"
                                      inManagedObjectContext:[self ctx]];
    var gone =
        [CPEntityDescription insertNewObjectForEntityForName:@"Pet"
                                      inManagedObjectContext:[self ctx]];
    [[self ctx] deleteObject:gone];
    [[self ctx] processPendingChanges];
    [self assertNull:[gone managedObjectContext]];

    [self assertThrows:function() { [person setValue:[CPSet setWithObject:gone] forKey:@"pets"]; }] /* named CPInvalidArgumentException */;
    [self assertThrows:function() { [[person mutableSetValueForKey:@"pets"] addObject:gone]; }] /* named CPInvalidArgumentException */;

    /* And an object of another live context, which is the general rule. */
    var other = [[CPManagedObjectContext alloc] init];
    [other setPersistentStoreCoordinator:[[self ctx] persistentStoreCoordinator]];

    var stranger =
        [CPEntityDescription insertNewObjectForEntityForName:@"Pet"
                                      inManagedObjectContext:other];

    [self assertThrows:function() { [person setValue:[CPSet setWithObject:stranger] forKey:@"pets"]; }] /* named CPInvalidArgumentException */;
    [self assertThrows:function() { [[person mutableSetValueForKey:@"pets"] addObject:stranger]; }] /* named CPInvalidArgumentException */;
    [self assertThrows:function() { [stranger setValue:person forKey:@"owner"]; }] /* named CPInvalidArgumentException */;

    /* Relating objects of one context still works.  Only membership is
       asserted, not the count: Apple raises but leaves the refused
       objects in the set (three members here, observed on macOS
       2026-09-29), where this framework refuses before mutating and has
       one.  Letting bad data in and complaining afterwards is not worth
       copying. */
    var pet =
        [CPEntityDescription insertNewObjectForEntityForName:@"Pet"
                                      inManagedObjectContext:[self ctx]];
    [self assertNoThrow:function() { [[person mutableSetValueForKey:@"pets"] addObject:pet]; }];
    [self assertTrue:[[person valueForKey:@"pets"] containsObject:pet]];
}

/* What an object and its context hold is let go of with them: the values
   a fetched object read from its row (a server's every request reads
   rows; kept, they add up), and the context's merge policy. */
- (void)later_testAnObjectAndItsContextLetGoOfWhatTheyHeld
{
    var entity = [[CPEntityDescription alloc] init];
    [entity setName:@"Blob"];
    var data = [[CPAttributeDescription alloc] init];
    [data setName:@"data"];
    [data setAttributeType:CPBinaryDataAttributeType];
    [data setOptional:YES];
    [entity setProperties:@[ data ]];
    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:@[ entity ]];
    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    var url = [CPURL fileURLWithPath:[CPTemporaryDirectory() stringByAppendingPathComponent:
                                            [CPString stringWithFormat:@"letgo-%@.sqlite", [[CPProcessInfo processInfo] globallyUniqueString]]]];
    var error = nil;
    [self assertNotNull:[coordinator addPersistentStoreWithType:CDJSONStoreType configuration:nil URL:url options:nil error:@ref(error)]];
    var writer = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPPrivateQueueConcurrencyType];
    [writer setPersistentStoreCoordinator:coordinator];
    [writer performBlockAndWait:function()
{
        var blob = [CPEntityDescription insertNewObjectForEntityForName:@"Blob" inManagedObjectContext:writer];
        [blob setValue:[CPMutableData dataWithLength:4096] forKey:@"data"];
        [self assertTrue:[writer save:nil]];
        [writer reset];
    }];

    var weakValue = nil;
    var weakPolicy = nil;
    {
        var reader = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPPrivateQueueConcurrencyType];
        [reader setPersistentStoreCoordinator:coordinator];
        var policy = [[CPMergePolicy alloc] initWithMergeType:CPMergeByPropertyObjectTrumpMergePolicyType];
        [reader setMergePolicy:policy];
        weakPolicy = policy;
        policy = nil;
        var read = nil;
        [reader performBlockAndWait:function()
{
            var blob = [[reader executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Blob"] error:nil] firstObject];
            read = [blob valueForKey:@"data"];
        }];
        [self assert:4096 equals:[read length]];
        weakValue = read;
        read = nil;
        reader = nil;
    }
    // A private queue's last block may still be finishing.
    for (var i = 0; i < 100 && (weakValue || weakPolicy); i++) [CPThread sleepForTimeInterval:0.01];
    [self assertNull:weakValue message:@"the row's values, let go of with the object"];
    [self assertNull:weakPolicy message:@"the merge policy, with its context"];
    for (var suffix of CDEach(@[ @"", @"-wal", @"-shm" ]))
        [[CPFileManager defaultManager] removeItemAtPath:[[url path] stringByAppendingString:suffix] error:nil];
}

/* A context that related a new object to one it fetched (setting a
   to-one whose inverse is a to-many) is let go of like any other. Its
   observation of the related object kept it alive before. */
- (void)later_testAContextThatRelatedObjectsIsLetGoOf
{
    var parent = [[CPEntityDescription alloc] init], child = [[CPEntityDescription alloc] init];
    [parent setName:@"LetGoParent"];
    [child setName:@"LetGoChild"];
    var name = [[CPAttributeDescription alloc] init];
    [name setName:@"name"];
    [name setAttributeType:CPStringAttributeType];
    [name setOptional:YES];
    var childName = [name copy];
    var children = [[CPRelationshipDescription alloc] init], up = [[CPRelationshipDescription alloc] init];
    [children setName:@"children"];
    [children setDestinationEntity:child];
    [children setMinCount:0];
    [children setMaxCount:0];
    [children setOptional:YES];
    [children setDeleteRule:CPCascadeDeleteRule];
    [up setName:@"parent"];
    [up setDestinationEntity:parent];
    [up setMinCount:0];
    [up setMaxCount:1];
    [up setOptional:YES];
    [up setDeleteRule:CPNullifyDeleteRule];
    [children setInverseRelationship:up];
    [up setInverseRelationship:children];
    [parent setProperties:@[ name, children ]];
    [child setProperties:@[ childName, up ]];
    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:@[ parent, child ]];
    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    var url = [CPURL fileURLWithPath:[CPTemporaryDirectory() stringByAppendingPathComponent:
                                            [CPString stringWithFormat:@"relate-%@.sqlite", [[CPProcessInfo processInfo] globallyUniqueString]]]];
    var error = nil;
    [self assertNotNull:[coordinator addPersistentStoreWithType:CDJSONStoreType configuration:nil URL:url options:nil error:@ref(error)]];
    var writer = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPPrivateQueueConcurrencyType];
    [writer setPersistentStoreCoordinator:coordinator];
    [writer performBlockAndWait:function()
{
        [[CPEntityDescription insertNewObjectForEntityForName:@"LetGoParent" inManagedObjectContext:writer] setValue:@"p" forKey:@"name"];
        [self assertTrue:[writer save:nil]];
    }];

    var weakContext = nil;
    {
        var relating = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPPrivateQueueConcurrencyType];
        [relating setPersistentStoreCoordinator:coordinator];
        weakContext = relating;
        [relating performBlockAndWait:function()
{
            var p = [[relating executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"LetGoParent"] error:nil] firstObject];
            var c = [CPEntityDescription insertNewObjectForEntityForName:@"LetGoChild" inManagedObjectContext:relating];
            [c setValue:p forKey:@"parent"];
            [self assertTrue:[relating save:nil]];
        }];
        relating = nil;
    }
    for (var i = 0; i < 100 && weakContext; i++) [CPThread sleepForTimeInterval:0.01];
    [self assertNull:weakContext message:@"the context, let go of"];
    for (var suffix of CDEach(@[ @"", @"-wal", @"-shm" ]))
        [[CPFileManager defaultManager] removeItemAtPath:[[url path] stringByAppendingString:suffix] error:nil];
}

/* A model of one entity with a name, and a SQLite store of it with a few
   rows saved: for the tests of what a fetch does. */
- coordinatorWithItems:names url:(@ref)urlOut
{
    return [self coordinatorOfType:CDJSONStoreType withItems:names url:urlOut];
}

/* Hand-added: the same on a store of another type. */
- coordinatorOfType:type withItems:names url:(@ref)urlOut
{
    [CPPersistentStoreCoordinator registerStoreClass:[CDRowCacheTestStore class] forStoreType:CDRowCacheTestStoreType];
    var item = [[CPEntityDescription alloc] init];
    [item setName:@"FetchedItem"];
    var name = [[CPAttributeDescription alloc] init];
    [name setName:@"name"];
    [name setAttributeType:CPStringAttributeType];
    [name setOptional:YES];
    [item setProperties:@[ name ]];
    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:@[ item ]];
    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    var url = [CPURL fileURLWithPath:[CPTemporaryDirectory() stringByAppendingPathComponent:
                                            [CPString stringWithFormat:@"fetched-%@.sqlite", [[CPProcessInfo processInfo] globallyUniqueString]]]];
    var error = nil;
    [self assertNotNull:[coordinator addPersistentStoreWithType:type configuration:nil URL:url options:nil error:@ref(error)]];
    var writer = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPPrivateQueueConcurrencyType];
    [writer setPersistentStoreCoordinator:coordinator];
    [writer performBlockAndWait:function()
{
        for (var n of CDEach(names)) [[CPEntityDescription insertNewObjectForEntityForName:@"FetchedItem" inManagedObjectContext:writer] setValue:n forKey:@"name"];
        [self assertTrue:[writer save:nil]];
    }];
    @deref(urlOut) = url;
    return coordinator;
}

- (void)removeStoreAt:url
{
    for (var suffix of CDEach(@[ @"", @"-wal", @"-shm" ]))
        [[CPFileManager defaultManager] removeItemAtPath:[[url path] stringByAppendingString:suffix] error:nil];
}

/* Its context does not observe a fetched object (Apple's does not either):
   the object tells it of its changes. */
- (void)later_testAFetchedObjectIsNotObserved
{
    var url = nil;
    var coordinator = [self coordinatorWithItems:@[ @"a", @"b" ] url:@ref(url)];
    var context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPPrivateQueueConcurrencyType];
    [context setPersistentStoreCoordinator:coordinator];
    [context performBlockAndWait:function()
{
        var items = [context executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"FetchedItem"] error:nil];
        [self assert:2 equals:[items count]];
        for (var item of CDEach(items)) {
            [item valueForKey:@"name"];
            [self assertTrue:[item observationInfo] == nil];
        }
        [items[0] setValue:@"changed" forKey:@"name"];
        [self assertTrue:[[context updatedObjects] containsObject:items[0]] message:@"its change known to its context all the same"];
        [self assertTrue:[context hasChanges]];
    }];
    [self removeStoreAt:url];
}

/* An object fetched as a fault, its row saved anew by another context
   before it is read: it reads the new row, not what its fetch read. */
- (void)testAFaultReadsTheRowAsItIsWhenItFires
{
    var url = nil;
    var coordinator = [self coordinatorWithItems:@[ @"old" ] url:@ref(url)];
    var reader = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPPrivateQueueConcurrencyType];
    [reader setPersistentStoreCoordinator:coordinator];
    var writer = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPPrivateQueueConcurrencyType];
    [writer setPersistentStoreCoordinator:coordinator];
    var fault = nil;
    [reader performBlockAndWait:function()
{
        fault = [[reader executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"FetchedItem"] error:nil] firstObject];
        [self assertTrue:[fault isFault]];
    }];
    [writer performBlockAndWait:function()
{
        var same = [[writer executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"FetchedItem"] error:nil] firstObject];
        [same setValue:@"new" forKey:@"name"];
        [self assertTrue:[writer save:nil]];
    }];
    [reader performBlockAndWait:function()
{
        [self assert:@"new" equals:[fault valueForKey:@"name"]];
    }];
    [self removeStoreAt:url];
}

- hundredNames
{
    var names = [CPMutableArray array];
    for (var i = 0; i < 100; i++) [names addObject:[CPString stringWithFormat:@"i%02d", i]];
    return names;
}

- batchedRequest
{
    var request = [CPFetchRequest fetchRequestWithEntityName:@"FetchedItem"];
    [request setSortDescriptors:@[ [CPSortDescriptor sortDescriptorWithKey:@"name" ascending:YES] ]];
    [request setFetchBatchSize:10];
    return request;
}

/* A fetch with a batch size registers no object until one is asked for,
   and then the ten of its batch, still faults. */
- (void)testABatchedFetchRegistersAnObjectsBatchWhenItIsAskedFor
{
    var url = nil;
    var coordinator = [self coordinatorOfType:CDRowCacheTestStoreType withItems:[self hundredNames] url:@ref(url)];
    var context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPPrivateQueueConcurrencyType];
    [context setPersistentStoreCoordinator:coordinator];
    [context performBlockAndWait:function()
{
        [self assert:0 equals:[[CPFetchRequest fetchRequestWithEntityName:@"FetchedItem"] fetchBatchSize]];
        var found = [context executeFetchRequest:[self batchedRequest] error:nil];
        [self assert:100 equals:[found count]];
        [self assert:0 equals:([[context registeredObjects] count]) || 0];

        var item = found[15];
        [self assert:10 equals:[[context registeredObjects] count]];
        [self assertTrue:[item isFault]];
        [self assert:@"i15" equals:[item valueForKey:@"name"]];
        [self assert:15 equals:[found indexOfObject:item]];
        [self assert:10 equals:[[context registeredObjects] count]];

        var names = [CPMutableArray array];
        for (var each of CDEach(found)) [names addObject:[each valueForKey:@"name"]];
        [self assert:[self hundredNames] equals:names];
        [self assert:100 equals:[[context registeredObjects] count]];
    }];
    [self removeStoreAt:url];
}

/* A batched fetch keeps to its predicate, its limit and its offset. */
- (void)testABatchedFetchKeepsItsPredicateLimitAndOffset
{
    var url = nil;
    var coordinator = [self coordinatorOfType:CDRowCacheTestStoreType withItems:[self hundredNames] url:@ref(url)];
    var context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPPrivateQueueConcurrencyType];
    [context setPersistentStoreCoordinator:coordinator];
    [context performBlockAndWait:function()
{
        var request = [self batchedRequest];
        [request setFetchLimit:25];
        var limited = [context executeFetchRequest:request error:nil];
        [self assert:25 equals:[limited count]];
        [self assert:@"i24" equals:[[limited lastObject] valueForKey:@"name"]];

        [request setFetchLimit:0];
        [request setFetchOffset:5];
        var offset = [context executeFetchRequest:request error:nil];
        [self assert:95 equals:[offset count]];
        [self assert:@"i05" equals:[[offset firstObject] valueForKey:@"name"]];

        [request setFetchOffset:0];
        [request setPredicate:[CPPredicate predicateWithFormat:@"name BEGINSWITH %@", @"i1"]];
        var matching = [context executeFetchRequest:request error:nil];
        [self assert:10 equals:[matching count]];
        [self assert:@"i19" equals:[matching[9] valueForKey:@"name"]];
    }];
    [self removeStoreAt:url];
}

/* A batched fetch made with changes pending answers with them. */
- (void)testABatchedFetchIncludesPendingChanges
{
    var url = nil;
    var coordinator = [self coordinatorOfType:CDRowCacheTestStoreType withItems:[self hundredNames] url:@ref(url)];
    var context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPPrivateQueueConcurrencyType];
    [context setPersistentStoreCoordinator:coordinator];
    [context performBlockAndWait:function()
{
        [[CPEntityDescription insertNewObjectForEntityForName:@"FetchedItem" inManagedObjectContext:context] setValue:@"a" forKey:@"name"];
        var found = [context executeFetchRequest:[self batchedRequest] error:nil];
        [self assert:101 equals:[found count]];
        [self assert:@"a" equals:[[found firstObject] valueForKey:@"name"]];
        [self assert:@"i99" equals:[[found lastObject] valueForKey:@"name"]];
    }];
    [self removeStoreAt:url];
}

/* A batched fetch that does not return faults realizes each batch as it
   is read. */
- (void)testABatchedFetchRealizesABatchWhenAskedTo
{
    var url = nil;
    var coordinator = [self coordinatorOfType:CDRowCacheTestStoreType withItems:[self hundredNames] url:@ref(url)];
    var context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPPrivateQueueConcurrencyType];
    [context setPersistentStoreCoordinator:coordinator];
    [context performBlockAndWait:function()
{
        var request = [self batchedRequest];
        [request setReturnsObjectsAsFaults:NO];
        var found = [context executeFetchRequest:request error:nil];
        var item = found[42];
        [self assertFalse:[item isFault]];
        [self assert:10 equals:[[context registeredObjects] count]];
        [self assert:@"i42" equals:[item valueForKey:@"name"]];
    }];
    [self removeStoreAt:url];
}

/* A context holding a saved node with a name, a number, a parent and a
   child. */
- contextWithSavedNode:(@ref)nodeOut parent:(@ref)parentOut url:(@ref)urlOut
{
    var node = [[CPEntityDescription alloc] init];
    [node setName:@"SameNode"];
    var name = [[CPAttributeDescription alloc] init];
    [name setName:@"name"];
    [name setAttributeType:CPStringAttributeType];
    [name setOptional:YES];
    var number = [[CPAttributeDescription alloc] init];
    [number setName:@"number"];
    [number setAttributeType:CPInteger32AttributeType];
    [number setOptional:YES];
    var parent = [[CPRelationshipDescription alloc] init];
    [parent setName:@"parent"];
    [parent setDestinationEntity:node];
    [parent setMaxCount:1];
    [parent setOptional:YES];
    var children = [[CPRelationshipDescription alloc] init];
    [children setName:@"children"];
    [children setDestinationEntity:node];
    [children setMaxCount:0];
    [children setOptional:YES];
    [parent setInverseRelationship:children];
    [children setInverseRelationship:parent];
    [node setProperties:@[ name, number, parent, children ]];
    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:@[ node ]];
    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    var url = [CPURL fileURLWithPath:[CPTemporaryDirectory() stringByAppendingPathComponent:
                                            [CPString stringWithFormat:@"same-%@.sqlite", [[CPProcessInfo processInfo] globallyUniqueString]]]];
    [self assertNotNull:[coordinator addPersistentStoreWithType:CDJSONStoreType configuration:nil URL:url options:nil error:nil]];
    var context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [context setPersistentStoreCoordinator:coordinator];
    var up = [CPEntityDescription insertNewObjectForEntityForName:@"SameNode" inManagedObjectContext:context];
    var down = [CPEntityDescription insertNewObjectForEntityForName:@"SameNode" inManagedObjectContext:context];
    [down setValue:@"x" forKey:@"name"];
    [down setValue:5 forKey:@"number"];
    [down setValue:up forKey:@"parent"];
    var child = [CPEntityDescription insertNewObjectForEntityForName:@"SameNode" inManagedObjectContext:context];
    [child setValue:down forKey:@"parent"];
    [self assertTrue:[context save:nil]];
    @deref(nodeOut) = down;
    @deref(parentOut) = up;
    @deref(urlOut) = url;
    return context;
}

/* A saved value set again is no changed value, though the object is
   updated still, as on Apple. */
- (void)testSettingASavedValueAgainChangesNoValue
{
    var node = nil, parent = nil;
    var url = nil;
    var context = [self contextWithSavedNode:@ref(node) parent:@ref(parent) url:@ref(url)];
    [node setValue:[CPString stringWithString:@"x"] forKey:@"name"];
    [node setValue:5.0 forKey:@"number"];
    [node setValue:parent forKey:@"parent"];
    [node setValue:[CPSet setWithSet:[node valueForKey:@"children"]] forKey:@"children"];
    [self assert:@{} equals:[node changedValues]];
    [self assertFalse:[node hasPersistentChangedValues]];
    [self assertTrue:[node isUpdated]];
    [self assertTrue:[context hasChanges]];
    [self assertTrue:[context save:nil]];
    [self removeStoreAt:url];
}

/* A value changed and set back to what was saved is no changed value;
   one that differs is. */
- (void)testAValueSetBackToItsSavedValueIsNoChangedValue
{
    var node = nil, parent = nil;
    var url = nil;
    var context = [self contextWithSavedNode:@ref(node) parent:@ref(parent) url:@ref(url)];
    [node setValue:nil forKey:@"name"];
    [node setValue:nil forKey:@"parent"];
    [self assert:([CPSet setWithObjects:@"name", @"parent", nil]) equals:[CPSet setWithArray:[[node changedValues] allKeys]]];
    [self assertTrue:[node hasPersistentChangedValues]];
    [node setValue:@"x" forKey:@"name"];
    [node setValue:parent forKey:@"parent"];
    [self assert:@{} equals:[node changedValues]];
    [node setValue:@"y" forKey:@"name"];
    [self assert:@{ @"name" : @"y" } equals:[node changedValues]];
    [self assertTrue:[node hasPersistentChangedValues]];
    [self assertTrue:[context save:nil]];
    [self assert:@{} equals:[node changedValues]];
    [self removeStoreAt:url];
}

/* An object not yet saved has every value it was given changed. */
- (void)testAnInsertedObjectHasTheValuesItWasGivenChanged
{
    var node = nil, parent = nil;
    var url = nil;
    var context = [self contextWithSavedNode:@ref(node) parent:@ref(parent) url:@ref(url)];
    var inserted = [CPEntityDescription insertNewObjectForEntityForName:@"SameNode" inManagedObjectContext:context];
    [inserted setValue:@"z" forKey:@"name"];
    [self assert:@{ @"name" : @"z" } equals:[inserted changedValues]];
    [self assertTrue:[inserted hasPersistentChangedValues]];
    [self removeStoreAt:url];
}

/* One who observes a managed object (a binding) is told of its changes
   still, though its context is not an observer. */
- (void)testObserversOfAnObjectAreToldOfItsChanges
{
    var url = nil;
    var coordinator = [self coordinatorWithItems:@[ @"a" ] url:@ref(url)];
    var context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPPrivateQueueConcurrencyType];
    [context setPersistentStoreCoordinator:coordinator];
    [context performBlockAndWait:function()
{
        var item = [[context executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"FetchedItem"] error:nil] firstObject];
        var watcher = [[LifecycleKVOWatcher alloc] init];
        [item addObserver:watcher forKeyPath:@"name" options:CPKeyValueObservingOptionNew context:nil];
        [item setValue:@"b" forKey:@"name"];
        [item removeObserver:watcher forKeyPath:@"name"];
        [self assertTrue:([watcher told]) >= (1) message:@"told of the change"];
        [self assertTrue:[[context updatedObjects] containsObject:item]];
    }];
    [self removeStoreAt:url];
}


/* An owner and its parts, with the delete rules asked for, in memory:
   PropagatedOwner.parts <->> PropagatedPart.owner. */
- contextWithPartsRule:partsRule ownerRule:ownerRule
{
    var owner = [[CPEntityDescription alloc] init], part = [[CPEntityDescription alloc] init];
    [owner setName:@"PropagatedOwner"];
    [part setName:@"PropagatedPart"];
    var name = [[CPAttributeDescription alloc] init];
    [name setName:@"name"];
    [name setAttributeType:CPStringAttributeType];
    [name setOptional:YES];
    var parts = [[CPRelationshipDescription alloc] init], up = [[CPRelationshipDescription alloc] init];
    [parts setName:@"parts"];
    [parts setDestinationEntity:part];
    [parts setMinCount:0];
    [parts setMaxCount:0];
    [parts setOptional:YES];
    [parts setDeleteRule:partsRule];
    [up setName:@"owner"];
    [up setDestinationEntity:owner];
    [up setMinCount:0];
    [up setMaxCount:1];
    [up setOptional:YES];
    [up setDeleteRule:ownerRule];
    [parts setInverseRelationship:up];
    [up setInverseRelationship:parts];
    [owner setProperties:@[ parts ]];
    [part setProperties:@[ name, up ]];
    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:@[ owner, part ]];
    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    var error = nil;
    [self assertNotNull:[coordinator addPersistentStoreWithType:CPInMemoryStoreType configuration:nil URL:nil options:nil error:@ref(error)]];
    var context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [context setPersistentStoreCoordinator:coordinator];
    return context;
}

/* An owner and two parts, saved; the owner returned, the parts in it. */
- savedOwnerWithTwoPartsIn:context
{
    var owner = [CPEntityDescription insertNewObjectForEntityForName:@"PropagatedOwner" inManagedObjectContext:context];
    for (var name of CDEach(@[ @"a", @"b" ])) {
        var part = [CPEntityDescription insertNewObjectForEntityForName:@"PropagatedPart" inManagedObjectContext:context];
        [part setValue:name forKey:@"name"];
        [part setValue:owner forKey:@"owner"];
    }
    var error = nil;
    [self assertTrue:[context save:@ref(error)]];
    [context processPendingChanges];
    return owner;
}

- partNamed:name of:owner
{
    for (var part of CDEach([owner valueForKey:@"parts"]))
        if ([[part valueForKey:@"name"] isEqualToString:name])
            return part;
    return nil;
}

/* As on Apple: -deleteObject: only marks the object; processing the
   event's changes applies the delete rules - a nullify relationship's
   inverse no longer holds it, its owner is updated, and it is not. */
- (void)testProcessingPendingChangesTakesADeletedObjectOutOfItsOwner
{
    var context = [self contextWithPartsRule:CPNullifyDeleteRule ownerRule:CPNullifyDeleteRule];
    var owner = [self savedOwnerWithTwoPartsIn:context];
    var a = [self partNamed:@"a" of:owner];

    [context deleteObject:a];
    [self assertTrue:[a isDeleted]];
    [self assertTrue:[[owner valueForKey:@"parts"] containsObject:a] message:@"not before the event ends"];
    [self assert:owner equals:[a valueForKey:@"owner"]];

    [context processPendingChanges];
    [self assertFalse:[[owner valueForKey:@"parts"] containsObject:a]];
    [self assert:1 equals:[[owner valueForKey:@"parts"] count]];
    [self assertNull:[a valueForKey:@"owner"]];
    [self assertTrue:[[context updatedObjects] containsObject:owner]];
    [self assertFalse:[[context updatedObjects] containsObject:a]];
    [self assertTrue:[[context deletedObjects] containsObject:a]];

    var error = nil;
    [self assertTrue:[context save:@ref(error)]];
    [self assert:1 equals:[[owner valueForKey:@"parts"] count]];
}

/* So does a fetch, or a count, that sees pending changes - and not one of
   dictionaries, which sees only the store. */
- (void)testAFetchAppliesTheDeleteRulesFirst
{
    var context = [self contextWithPartsRule:CPNullifyDeleteRule ownerRule:CPNullifyDeleteRule];
    var owner = [self savedOwnerWithTwoPartsIn:context];
    var a = [self partNamed:@"a" of:owner];

    [context deleteObject:a];
    var rows = [CPFetchRequest fetchRequestWithEntityName:@"PropagatedOwner"];
    [rows setResultType:CPDictionaryResultType];
    [context executeFetchRequest:rows error:nil];
    [self assertTrue:[[owner valueForKey:@"parts"] containsObject:a] message:@"dictionaries leave it pending"];
    var saved = [CPFetchRequest fetchRequestWithEntityName:@"PropagatedOwner"];
    [saved setIncludesPendingChanges:NO];
    [context executeFetchRequest:saved error:nil];
    [self assertTrue:[[owner valueForKey:@"parts"] containsObject:a] message:@"so does a fetch without pending changes"];

    var fetch = [CPFetchRequest fetchRequestWithEntityName:@"PropagatedPart"];
    [fetch setPredicate:[CPPredicate predicateWithFormat:@"owner == %@", owner]];
    [self assert:1 equals:[context countForFetchRequest:fetch error:nil]];
    [self assertFalse:[[owner valueForKey:@"parts"] containsObject:a]];
    [self assertNull:[a valueForKey:@"owner"]];
}

/* What the context told of while it fetched (or counted), or "nothing". */
- changesToldByFetching:request count:count in:context
{
    var listener = [[ChangesListener alloc] init];
    [listener setTold:@"nothing"];
    [[CPNotificationCenter defaultCenter] addObserver:listener selector:@selector(contextChanged:)
                                                 name:CPManagedObjectContextObjectsDidChangeNotification object:context];
    if (count)
        [context countForFetchRequest:request error:nil];
    else
        [context executeFetchRequest:request error:nil];
    [[CPNotificationCenter defaultCenter] removeObserver:listener];
    return [listener told];
}

/* Only a pending deletion makes a fetch or a count process the event's
   changes first; inserts and updates alone are left pending, to be told
   of as the event ends.  An array controller following its context adds
   what it is told was inserted: told by a fetch made inside its own
   -newObject, before -add: had added the object, it listed it twice. */
- (void)testOnlyADeletionMakesAFetchProcessPendingChanges
{
    var context = [self contextWithPartsRule:CPNullifyDeleteRule ownerRule:CPNullifyDeleteRule];
    var owner = [self savedOwnerWithTwoPartsIn:context];
    var parts = [CPFetchRequest fetchRequestWithEntityName:@"PropagatedPart"];
    var listener = [[ChangesListener alloc] init];

    var inserted = [CPEntityDescription insertNewObjectForEntityForName:@"PropagatedPart" inManagedObjectContext:context];
    [self assert:@"nothing" equals:[self changesToldByFetching:parts count:NO in:context] message:@"an insert"];
    [self assert:@"nothing" equals:[self changesToldByFetching:parts count:YES in:context] message:@"an insert, counted"];
    [self assert:3 equals:[[context executeFetchRequest:parts error:nil] count] message:@"the fetch sees the insert"];
    [[CPNotificationCenter defaultCenter] addObserver:listener selector:@selector(contextChanged:)
                                                 name:CPManagedObjectContextObjectsDidChangeNotification object:context];
    [context processPendingChanges];
    [[CPNotificationCenter defaultCenter] removeObserver:listener];
    [self assert:CPInsertedObjectsKey equals:[listener told] message:@"the insert is told of as the event ends"];

    [[self partNamed:@"a" of:owner] setValue:@"c" forKey:@"name"];
    [self assert:@"nothing" equals:[self changesToldByFetching:parts count:NO in:context] message:@"an update"];
    [context processPendingChanges];

    [CPEntityDescription insertNewObjectForEntityForName:@"PropagatedPart" inManagedObjectContext:context];
    [context deleteObject:inserted];
    [self assert:@"inserted,deleted" equals:[self changesToldByFetching:parts count:NO in:context] message:@"a deletion is processed with the rest"];
    [CPEntityDescription insertNewObjectForEntityForName:@"PropagatedPart" inManagedObjectContext:context];
    [self assert:@"nothing" equals:[self changesToldByFetching:parts count:NO in:context] message:@"not one processed already"];
    [context processPendingChanges];

    [context setPropagatesDeletesAtEndOfEvent:NO];
    [CPEntityDescription insertNewObjectForEntityForName:@"PropagatedPart" inManagedObjectContext:context];
    [context deleteObject:[self partNamed:@"b" of:owner]];
    [self assert:@"inserted,deleted" equals:[self changesToldByFetching:parts count:YES in:context] message:@"whether or not deletions propagate"];
    [CPEntityDescription insertNewObjectForEntityForName:@"PropagatedPart" inManagedObjectContext:context];
    [self assert:@"nothing" equals:[self changesToldByFetching:parts count:NO in:context] message:@"nor one processed already while they do not"];
}

/* A cascade deletes the parts as the event ends, and they leave the
   owner's to-many too. */
- (void)testProcessingPendingChangesCascades
{
    var context = [self contextWithPartsRule:CPCascadeDeleteRule ownerRule:CPNullifyDeleteRule];
    var owner = [self savedOwnerWithTwoPartsIn:context];
    var a = [self partNamed:@"a" of:owner], b = [self partNamed:@"b" of:owner];

    [context deleteObject:owner];
    [self assertFalse:[a isDeleted]];
    [context processPendingChanges];
    [self assertTrue:[a isDeleted]];
    [self assertTrue:[b isDeleted]];
    [self assert:3 equals:[[context deletedObjects] count]];
    [self assert:0 equals:([[owner valueForKey:@"parts"] count]) || 0];
    [self assertNull:[a valueForKey:@"owner"]];
    [self assert:0 equals:([[context updatedObjects] count]) || 0 message:@"deleted objects are not updated ones"];
    var error = nil;
    [self assertTrue:[context save:@ref(error)]];
}

/* An owner deleted whose parts nullify: they are left without it. */
- (void)testProcessingPendingChangesNullifiesTheParts
{
    var context = [self contextWithPartsRule:CPNullifyDeleteRule ownerRule:CPNullifyDeleteRule];
    var owner = [self savedOwnerWithTwoPartsIn:context];
    var a = [self partNamed:@"a" of:owner];

    [context deleteObject:owner];
    [context processPendingChanges];
    [self assertFalse:[a isDeleted]];
    [self assertNull:[a valueForKey:@"owner"]];
    [self assertTrue:[[context updatedObjects] containsObject:a]];
    var fetch = [CPFetchRequest fetchRequestWithEntityName:@"PropagatedPart"];
    [fetch setPredicate:[CPPredicate predicateWithFormat:@"owner == %@", owner]];
    [self assert:0 equals:([context countForFetchRequest:fetch error:nil]) || 0];
}

/* Deny and no action are left as they are, for the save. */
- (void)testDenyAndNoActionAreLeftForTheSave
{
    var context = [self contextWithPartsRule:CPDenyDeleteRule ownerRule:CPNoActionDeleteRule];
    var owner = [self savedOwnerWithTwoPartsIn:context];
    var a = [self partNamed:@"a" of:owner];

    [context deleteObject:a];
    [context processPendingChanges];
    [self assertTrue:[[owner valueForKey:@"parts"] containsObject:a] message:@"no action"];
    [self assert:owner equals:[a valueForKey:@"owner"]];
    [context rollback];

    [context deleteObject:owner];
    [context processPendingChanges];
    [self assert:2 equals:[[owner valueForKey:@"parts"] count] message:@"deny"];
    [self assertFalse:[a isDeleted]];
    [self assertFalse:[context save:nil]];
}

/* A part made and deleted in one change leaves its owner as it leaves
   the context. */
- (void)testAnUnsavedPartDeletedLeavesItsOwner
{
    var context = [self contextWithPartsRule:CPNullifyDeleteRule ownerRule:CPNullifyDeleteRule];
    var owner = [self savedOwnerWithTwoPartsIn:context];
    var c = [CPEntityDescription insertNewObjectForEntityForName:@"PropagatedPart" inManagedObjectContext:context];
    [c setValue:owner forKey:@"owner"];

    [context deleteObject:c];
    [context processPendingChanges];
    [self assertNull:[c managedObjectContext]];
    [self assertFalse:[[owner valueForKey:@"parts"] containsObject:c]];
    [self assert:2 equals:[[owner valueForKey:@"parts"] count]];
}

/* The rules' changes are the event's: undone with the deletion, and
   made again with its redo. */
- (void)testUndoingADeletionPutsItBackInItsOwner
{
    var context = [self contextWithPartsRule:CPNullifyDeleteRule ownerRule:CPNullifyDeleteRule];
    [context setUndoManager:[[CPUndoManager alloc] init]];
    var owner = [self savedOwnerWithTwoPartsIn:context];
    [[context undoManager] removeAllActions];
    var a = [self partNamed:@"a" of:owner];

    [context deleteObject:a];
    [context processPendingChanges];
    [self assertFalse:[[owner valueForKey:@"parts"] containsObject:a]];

    [[context undoManager] undo];
    [context processPendingChanges];
    [self assertFalse:[a isDeleted]];
    [self assertTrue:[[owner valueForKey:@"parts"] containsObject:a]];
    [self assert:owner equals:[a valueForKey:@"owner"]];

    [[context undoManager] redo];
    [context processPendingChanges];
    [self assertTrue:[a isDeleted]];
    [self assertFalse:[[owner valueForKey:@"parts"] containsObject:a]];
    [self assertNull:[a valueForKey:@"owner"]];
}

/* A deletion merged from another context's save is that context's: its
   rules were applied there.  The receiving context takes the part out of
   its owner's to-many, as Apple's does, but the owner is not one of its
   changes - it would write it again, over the saving context's write. */
- (void)testAMergedDeletionLeavesItsOwnerUnchanged
{
    var saving = [self contextWithPartsRule:CPNullifyDeleteRule ownerRule:CPNullifyDeleteRule];
    var owner = [self savedOwnerWithTwoPartsIn:saving];
    var merging = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [merging setPersistentStoreCoordinator:[saving persistentStoreCoordinator]];
    var mergingOwner = [merging existingObjectWithID:[owner objectID] error:nil];
    /* The part to be deleted is one it has read. */
    var saved = [self partNamed:@"a" of:owner];
    var read = [merging existingObjectWithID:[saved objectID] error:nil];
    [self assert:@"a" equals:[read valueForKey:@"name"]];
    [self assert:2 equals:[[mergingOwner valueForKey:@"parts"] count]];

    var observer = [[CPNotificationCenter defaultCenter] addObserverForName:CPManagedObjectContextDidSaveNotification
                                                                    object:saving queue:nil usingBlock:function(note)
{
        [merging mergeChangesFromContextDidSaveNotification:note];
    }];
    [saving deleteObject:saved];
    var error = nil;
    [self assertTrue:[saving save:@ref(error)]];
    [[CPNotificationCenter defaultCenter] removeObserver:observer];

    [merging processPendingChanges];
    [self assert:1 equals:[[mergingOwner valueForKey:@"parts"] count]];
    [self assert:0 equals:([[merging updatedObjects] count]) || 0];
    [self assert:1 equals:[[merging deletedObjects] count]];
}

/* An object changed in one event and deleted in a later one is a deleted
   object, not an updated one, as on Apple; its owner is the updated one. */
- (void)testAnObjectChangedThenDeletedIsNotUpdated
{
    var context = [self contextWithPartsRule:CPNullifyDeleteRule ownerRule:CPNullifyDeleteRule];
    var owner = [self savedOwnerWithTwoPartsIn:context];
    var a = [self partNamed:@"a" of:owner];

    [a setValue:@"a2" forKey:@"name"];
    [context processPendingChanges];
    [self assertTrue:[[context updatedObjects] containsObject:a]];

    var userInfo = nil;
    var observer = [[CPNotificationCenter defaultCenter] addObserverForName:CPManagedObjectContextObjectsDidChangeNotification
                                                                    object:context queue:nil usingBlock:function(note)
{
        userInfo = [note userInfo];
    }];
    [context deleteObject:a];
    [context processPendingChanges];
    [[CPNotificationCenter defaultCenter] removeObserver:observer];

    [self assert:[CPSet setWithObject:owner] equals:[context updatedObjects]];
    [self assert:[CPSet setWithObject:a] equals:[context deletedObjects]];
    [self assert:[CPSet setWithObject:owner] equals:[userInfo objectForKey:CPUpdatedObjectsKey]];
    [self assert:[CPSet setWithObject:a] equals:[userInfo objectForKey:CPDeletedObjectsKey]];
}


/* Once a save is told, an object it deleted has no context, as on Apple:
   still its context while the did-save notification is posted, nil when
   the save returns - for a root context's save and a child's. */
- (void)testADeletedObjectHasNoContextOnceSaved
{
    var context = [self contextWithPartsRule:CPNullifyDeleteRule ownerRule:CPNullifyDeleteRule];
    var owner = [self savedOwnerWithTwoPartsIn:context];
    var a = [self partNamed:@"a" of:owner];
    var duringNotification = nil;
    var observer = [[CPNotificationCenter defaultCenter] addObserverForName:CPManagedObjectContextDidSaveNotification
                                                                    object:context queue:nil usingBlock:function(note)
{
        duringNotification = [[[[note userInfo] objectForKey:CPDeletedObjectsKey] anyObject] managedObjectContext];
    }];

    [context deleteObject:a];
    [self assert:context equals:[a managedObjectContext]];
    var error = nil;
    [self assertTrue:[context save:@ref(error)]];
    [[CPNotificationCenter defaultCenter] removeObserver:observer];
    [self assert:context equals:duringNotification];
    [self assertNull:[a managedObjectContext]];
    [self assert:context equals:[owner managedObjectContext]];

    var child = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [child setParentContext:context];
    var b = [child existingObjectWithID:[[self partNamed:@"b" of:owner] objectID] error:nil];
    [self assertNotNull:b];
    [child deleteObject:b];
    [self assertTrue:[child save:@ref(error)]];
    [self assertNull:[b managedObjectContext]];
}

/* A part moved to another owner: as on Apple, the old owner's to-many
   loses it at once, and the part's committed and changed values give the
   owners themselves - not their object IDs - so the old one can be found
   before the save. */
- (void)testAPartMovedLeavesItsOldOwnerAtOnceAndRemembersIt
{
    var context = [self contextWithPartsRule:CPNullifyDeleteRule ownerRule:CPNullifyDeleteRule];
    var owner = [self savedOwnerWithTwoPartsIn:context];
    var other = [CPEntityDescription insertNewObjectForEntityForName:@"PropagatedOwner" inManagedObjectContext:context];
    var lone = [CPEntityDescription insertNewObjectForEntityForName:@"PropagatedPart" inManagedObjectContext:context];
    [self assert:@{} equals:[lone committedValuesForKeys:nil] message:@"nothing saved of an unsaved object"];
    var error = nil;
    [self assertTrue:[context save:@ref(error)]];
    var a = [self partNamed:@"a" of:owner];

    [a setValue:other forKey:@"owner"];
    [self assertFalse:[[owner valueForKey:@"parts"] containsObject:a]];
    [self assertTrue:[[other valueForKey:@"parts"] containsObject:a]];
    [self assert:owner equals:[[a committedValuesForKeys:@[ @"owner" ]] objectForKey:@"owner"]];
    [self assert:owner equals:[[a committedValuesForKeys:nil] objectForKey:@"owner"]];
    [self assert:other equals:[[a changedValues] objectForKey:@"owner"]];
    var saved = [[owner committedValuesForKeys:@[ @"parts" ]] objectForKey:@"parts"];
    [self assertTrue:[saved isKindOfClass:[CPSet class]]];
    [self assertTrue:[saved containsObject:a]];
    [self assert:[CPSet setWithObject:[self partNamed:@"b" of:owner]] equals:[[owner changedValues] objectForKey:@"parts"]];
    /* Nothing is CPNull. */
    var nothing = [lone committedValuesForKeys:@[ @"owner", @"name" ]];
    [self assert:[CPNull null] equals:[nothing objectForKey:@"owner"]];
    [self assert:[CPNull null] equals:[nothing objectForKey:@"name"]];
    [self assert:[CPNull null] equals:[[lone committedValuesForKeys:nil] objectForKey:@"name"]];
    [a setValue:nil forKey:@"owner"];
    [self assert:[CPNull null] equals:[[a changedValues] objectForKey:@"owner"]];

    [self assertTrue:[context save:@ref(error)]];
    [self assert:[CPNull null] equals:[[a committedValuesForKeys:@[ @"owner" ]] objectForKey:@"owner"]];
    [self assert:[CPSet setWithObject:[self partNamed:@"b" of:owner]] equals:[[owner committedValuesForKeys:@[ @"parts" ]] objectForKey:@"parts"]];
}

@end
