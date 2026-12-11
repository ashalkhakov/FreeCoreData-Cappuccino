@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"

// Translated from FreeCoreData's Tests/NSManagedObjectContextUndoTests.m (CPManagedObjectContextUndoTest).
/* CPManagedObjectContextUndoTests - CPUndoManager integration.

   CoreData registers undo at CHANGE-EVENT granularity: everything that
   happened since the last processPendingChanges undoes as one step -
   attribute changes coalesced to their event-start values, insertions
   removed, deletions resurrected, relationship changes reverted on both
   sides.  Contexts have no undo manager unless one is assigned (Apple
   default since macOS 10.12).  Fault realization (awakeFromFetch)
   registers nothing.  -rollback and -reset clear the undo stack.

   Tests run without a run loop, so CPUndoManager's by-event group
   closing never fires; each test either lets -undo close the one open
   group, or brackets events in explicit begin/endUndoGrouping. */


function UndoTestModel()
{
    var name = [[CPAttributeDescription alloc] init];
    [name setName:@"name"];
    [name setAttributeType:CPStringAttributeType];
    [name setOptional:YES];

    var salary = [[CPAttributeDescription alloc] init];
    [salary setName:@"salary"];
    [salary setAttributeType:CPInteger32AttributeType];
    [salary setOptional:YES];

    var deptName = [[CPAttributeDescription alloc] init];
    [deptName setName:@"name"];
    [deptName setAttributeType:CPStringAttributeType];
    [deptName setOptional:YES];

    var employees =
        [[CPRelationshipDescription alloc] init];
    [employees setName:@"employees"];
    [employees setMinCount:0];
    [employees setMaxCount:0];
    [employees setOptional:YES];
    [employees setDeleteRule:CPNullifyDeleteRule];

    var department =
        [[CPRelationshipDescription alloc] init];
    [department setName:@"department"];
    [department setMinCount:0];
    [department setMaxCount:1];
    [department setOptional:YES];
    [department setDeleteRule:CPNullifyDeleteRule];

    var employee = [[CPEntityDescription alloc] init];
    [employee setName:@"Employee"];
    [employee setManagedObjectClassName:@"CPManagedObject"];
    [employee setProperties:
        [CPArray arrayWithObjects:name, salary, department, nil]];

    var dept = [[CPEntityDescription alloc] init];
    [dept setName:@"Department"];
    [dept setManagedObjectClassName:@"CPManagedObject"];
    [dept setProperties:[CPArray arrayWithObjects:deptName, employees, nil]];

    [employees setDestinationEntity:employee];
    [department setDestinationEntity:dept];
    [employees setInverseRelationship:department];
    [department setInverseRelationship:employees];

    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:[CPArray arrayWithObjects:employee, dept, nil]];
    return model;
}


@implementation CPManagedObjectContextUndoTest : OJTestCase
{
    CPManagedObjectModel model @accessors;
    CPPersistentStoreCoordinator psc @accessors;
    CPManagedObjectContext ctx @accessors;
    CPUndoManager um @accessors;
}

- (void)setUp
{
    [self setModel:UndoTestModel()];
    [self setPsc:[[CPPersistentStoreCoordinator alloc]
                   initWithManagedObjectModel:[self model]]];
    var error = nil;
    [[self psc] addPersistentStoreWithType:CPInMemoryStoreType
                           configuration:nil URL:nil options:nil
                                   error:@ref(error)];
    [self assertNotNull:[[[self psc] persistentStores] firstObject]];
    [self setCtx:[[CPManagedObjectContext alloc] init]];
    [[self ctx] setPersistentStoreCoordinator:[self psc]];
    [self setUm:[[CPUndoManager alloc] init]];
}

- (void)tearDown
{
    /* Break the undo stack's references before the context goes away. */
    [[self ctx] setUndoManager:nil];
    [self setUm:nil];
    [self setCtx:nil];
    [self setPsc:nil];
    [self setModel:nil];
}

- insertEmployeeNamed:name
{
    var employee =
        [CPEntityDescription insertNewObjectForEntityForName:@"Employee"
                                      inManagedObjectContext:[self ctx]];
    [employee setValue:name forKey:@"name"];
    return employee;
}

- insertDepartmentNamed:name
{
    var dept =
        [CPEntityDescription insertNewObjectForEntityForName:@"Department"
                                      inManagedObjectContext:[self ctx]];
    [dept setValue:name forKey:@"name"];
    return dept;
}

- (void)saveContext
{
    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];
}

- countOfEntity:entityName
{
    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[[[self model] entitiesByName] objectForKey:entityName]];
    var error = nil;
    var result = [[self ctx] executeFetchRequest:fetch error:@ref(error)];
    [self assertNotNull:result];
    return [result count];
}

/* Contexts have no undo manager unless assigned one (Apple default
   since macOS 10.12 / all of iOS). */
- (void)testUndoManagerIsNilByDefault
{
    [self assertNull:[[self ctx] undoManager]];
}

- (void)testUndoWithoutUndoManagerIsANoOp
{
    var employee = [self insertEmployeeNamed:@"Alice"];
    [[self ctx] processPendingChanges];
    [[self ctx] undo];
    [[self ctx] redo];
    [self assert:@"Alice" equals:[employee valueForKey:@"name"]];
}

- (void)testAttributeChangeUndoAndRedo
{
    var employee = [self insertEmployeeNamed:@"Alice"];
    [self saveContext];

    [[self ctx] setUndoManager:[self um]];

    [employee setValue:@"Bob" forKey:@"name"];
    [[self ctx] processPendingChanges];

    [[self ctx] undo];
    [self assert:@"Alice" equals:[employee valueForKey:@"name"]];

    [[self ctx] redo];
    [self assert:@"Bob" equals:[employee valueForKey:@"name"]];
}

/* All changes between two processPendingChanges undo as one step, and a
   key changed twice restores its event-start value. */
- (void)testEventCoalescesToOneUndoStep
{
    var employee = [self insertEmployeeNamed:@"Alice"];
    [employee setValue:[CPNumber numberWithInt:100] forKey:@"salary"];
    [self saveContext];

    [[self ctx] setUndoManager:[self um]];

    [employee setValue:@"Bob" forKey:@"name"];
    [employee setValue:@"Carol" forKey:@"name"];
    [employee setValue:[CPNumber numberWithInt:200] forKey:@"salary"];
    [[self ctx] processPendingChanges];

    [[self ctx] undo];
    [self assert:@"Alice" equals:[employee valueForKey:@"name"]];
    [self assert:[CPNumber numberWithInt:100] equals:[employee valueForKey:@"salary"]];
}

- (void)testSeparateEventsUndoSeparately
{
    var employee = [self insertEmployeeNamed:@"Alice"];
    [self saveContext];

    /* With groupsByEvent (the default), an explicit beginUndoGrouping
       at level 0 first opens the automatic event group and nests inside
       it - and without a run loop that outer group never closes, so
       every "event" would coalesce into one undo step.  Discrete steps
       without a run loop require explicit grouping only. */
    [[self um] setGroupsByEvent:NO];
    [[self ctx] setUndoManager:[self um]];

    [[self um] beginUndoGrouping];
    [employee setValue:@"Bob" forKey:@"name"];
    [[self ctx] processPendingChanges];
    [[self um] endUndoGrouping];

    [[self um] beginUndoGrouping];
    [employee setValue:@"Carol" forKey:@"name"];
    [[self ctx] processPendingChanges];
    [[self um] endUndoGrouping];

    [[self ctx] undo];
    [self assert:@"Bob" equals:[employee valueForKey:@"name"]];

    [[self ctx] undo];
    [self assert:@"Alice" equals:[employee valueForKey:@"name"]];
}

- (void)testInsertUndoRemovesObjectAndRedoRestoresIt
{
    [[self ctx] setUndoManager:[self um]];

    var employee = [self insertEmployeeNamed:@"Alice"];
    [[self ctx] processPendingChanges];
    [self assert:1 equals:[[[self ctx] insertedObjects] count]];

    [[self ctx] undo];
    [self assert:0 equals:([[[self ctx] insertedObjects] count]) || 0];
    [self assert:0 equals:([self countOfEntity:@"Employee"]) || 0];

    [[self ctx] redo];
    [self assert:1 equals:[self countOfEntity:@"Employee"]];
    [self assert:@"Alice" equals:[employee valueForKey:@"name"]];
    [self saveContext];
}

- (void)testDeleteUndoBeforeSaveRestoresObject
{
    var employee = [self insertEmployeeNamed:@"Alice"];
    [self saveContext];

    [[self ctx] setUndoManager:[self um]];

    [[self ctx] deleteObject:employee];
    [[self ctx] processPendingChanges];
    [self assertTrue:[employee isDeleted]];

    [[self ctx] undo];
    [self assertFalse:[employee isDeleted]];
    [self assert:0 equals:([[[self ctx] deletedObjects] count]) || 0];
    [self assert:@"Alice" equals:[employee valueForKey:@"name"]];
    [self assert:1 equals:[self countOfEntity:@"Employee"]];

    [[self ctx] redo];
    [self assertTrue:[employee isDeleted]];
    [self saveContext];
    [self assert:0 equals:([self countOfEntity:@"Employee"]) || 0];
}

/* Undoing past a save: the deletion has hit the store, so undo brings
   the object back as a new insertion carrying its old values, and the
   next save persists it again. */
- (void)testDeleteUndoAfterSaveResurrectsObject
{
    var employee = [self insertEmployeeNamed:@"Alice"];
    [employee setValue:[CPNumber numberWithInt:100] forKey:@"salary"];
    [self saveContext];

    [[self ctx] setUndoManager:[self um]];

    [[self ctx] deleteObject:employee];
    [[self ctx] processPendingChanges];
    [self saveContext];
    [self assert:0 equals:([self countOfEntity:@"Employee"]) || 0];

    [[self ctx] undo];
    [self saveContext];
    [self assert:1 equals:[self countOfEntity:@"Employee"]];

    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[[[self model] entitiesByName] objectForKey:@"Employee"]];
    var error = nil;
    var fetched =
        [[[self ctx] executeFetchRequest:fetch error:@ref(error)] firstObject];
    [self assert:@"Alice" equals:[fetched valueForKey:@"name"]];
    [self assert:[CPNumber numberWithInt:100] equals:[fetched valueForKey:@"salary"]];
}

- (void)testToOneRelationshipUndoRestoresBothSides
{
    var sales = [self insertDepartmentNamed:@"Sales"];
    var hr = [self insertDepartmentNamed:@"HR"];
    var employee = [self insertEmployeeNamed:@"Alice"];
    [employee setValue:sales forKey:@"department"];
    [self saveContext];

    [[self ctx] setUndoManager:[self um]];

    [employee setValue:hr forKey:@"department"];
    [[self ctx] processPendingChanges];
    [self assert:hr equals:[employee valueForKey:@"department"]];

    [[self ctx] undo];
    [self assert:sales equals:[employee valueForKey:@"department"]];
    [self assertTrue:[[sales valueForKey:@"employees"] containsObject:employee]];
    [self assertFalse:[[hr valueForKey:@"employees"] containsObject:employee]];

    [[self ctx] redo];
    [self assert:hr equals:[employee valueForKey:@"department"]];
    [self assertTrue:[[hr valueForKey:@"employees"] containsObject:employee]];
    [self assertFalse:[[sales valueForKey:@"employees"] containsObject:employee]];
}

/* Mutations through the mutable-collection proxy funnel through the
   same change paths and must be equally undoable. */
- (void)testToManyProxyMutationUndo
{
    var sales = [self insertDepartmentNamed:@"Sales"];
    var alice = [self insertEmployeeNamed:@"Alice"];
    var bob = [self insertEmployeeNamed:@"Bob"];
    [alice setValue:sales forKey:@"department"];
    [self saveContext];

    [[self ctx] setUndoManager:[self um]];

    [[sales mutableSetValueForKey:@"employees"] addObject:bob];
    [[self ctx] processPendingChanges];
    [self assert:2 equals:[[sales valueForKey:@"employees"] count]];

    [[self ctx] undo];
    [self assert:1 equals:[[sales valueForKey:@"employees"] count]];
    [self assertTrue:[[sales valueForKey:@"employees"] containsObject:alice]];
    [self assertNull:[bob valueForKey:@"department"]];

    [[self ctx] redo];
    [self assert:2 equals:[[sales valueForKey:@"employees"] count]];
    [self assert:sales equals:[bob valueForKey:@"department"]];
}

/* Firing a fault realizes stored values; nothing about that is a
   user-visible change, so it must not create undo work. */
- (void)testFaultFiringRegistersNoUndo
{
    var employee = [self insertEmployeeNamed:@"Alice"];
    [self saveContext];
    var objectID = [employee objectID];

    var ctx2 = [[CPManagedObjectContext alloc] init];
    [ctx2 setPersistentStoreCoordinator:[self psc]];
    var um2 = [[CPUndoManager alloc] init];
    [ctx2 setUndoManager:um2];

    var fault = [ctx2 objectWithID:objectID];
    [self assert:@"Alice" equals:[fault valueForKey:@"name"]];
    [ctx2 processPendingChanges];

    [self assertFalse:[um2 canUndo]];
    [ctx2 setUndoManager:nil];
}

- (void)testRollbackClearsUndoStack
{
    var employee = [self insertEmployeeNamed:@"Alice"];
    [self saveContext];

    [[self ctx] setUndoManager:[self um]];

    [employee setValue:@"Bob" forKey:@"name"];
    [[self ctx] processPendingChanges];
    [self assertTrue:[[self um] canUndo]];

    [[self ctx] rollback];
    [self assertFalse:[[self um] canUndo]];
    [self assert:@"Alice" equals:[employee valueForKey:@"name"]];
}

- (void)testResetClearsUndoStack
{
    var employee = [self insertEmployeeNamed:@"Alice"];
    [self saveContext];

    [[self ctx] setUndoManager:[self um]];

    [employee setValue:@"Bob" forKey:@"name"];
    [[self ctx] processPendingChanges];
    [self assertTrue:[[self um] canUndo]];

    [[self ctx] reset];
    [self assertFalse:[[self um] canUndo]];
}

/* Undo works across a save of UPDATES: undoing restores the pre-save
   values as pending changes, and saving again persists them. */
- (void)testUndoAcrossSaveOfUpdates
{
    var employee = [self insertEmployeeNamed:@"Alice"];
    [self saveContext];

    [[self ctx] setUndoManager:[self um]];

    [employee setValue:@"Bob" forKey:@"name"];
    [[self ctx] processPendingChanges];
    [self saveContext];

    [[self ctx] undo];
    [self assert:@"Alice" equals:[employee valueForKey:@"name"]];
    [self assertTrue:[[[self ctx] updatedObjects] containsObject:employee]];
    [self saveContext];

    var fetch = [[CPFetchRequest alloc] init];
    [fetch setEntity:[[[self model] entitiesByName] objectForKey:@"Employee"]];
    var error = nil;
    var fetched =
        [[[self ctx] executeFetchRequest:fetch error:@ref(error)] firstObject];
    [self assert:@"Alice" equals:[fetched valueForKey:@"name"]];
}

@end
