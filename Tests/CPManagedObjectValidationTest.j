@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"

// Translated from FreeCoreData's Tests/NSManagedObjectValidationTests.m (CPManagedObjectValidationTest).
/* CPManagedObjectValidationTests - object validation tests, mirroring
   Apple's "Object Validation" Core Data programming guide chapter. */


/* Employee subclass with a custom -validate<Key>:error: method, as
   described in Apple's object validation documentation. */

@implementation ValidationEmployee : CPManagedObject

- validateSalary:(@ref)value error:(@ref)error
{
    if (@deref(value) != nil && [@deref(value) intValue] > 1000000) {
        if (error != nil) {
            @deref(error) = [CPError errorWithDomain:@"ValidationEmployeeDomain"
                                         code:4242
                                     userInfo:nil];
        }
        return NO;
    }
    return YES;
}

@end

/* Model:
   Employee: name (string, required, length >= 2),
             salary (int32, optional, must be >= 0),
             department (to-one, optional)
   Department: name (string, optional),
               employees (to-many, max 2, delete rule Deny) */
function ValidationTestModel()
{
    var name = [[CPAttributeDescription alloc] init];
    [name setName:@"name"];
    [name setAttributeType:CPStringAttributeType];
    [name setOptional:NO];
    [name setValidationPredicates:
              [CPArray arrayWithObject:
                  [CPPredicate predicateWithFormat:@"length >= 2"]]
        withValidationWarnings:
              [CPArray arrayWithObject:@"Name is too short."]];

    var salary = [[CPAttributeDescription alloc] init];
    [salary setName:@"salary"];
    [salary setAttributeType:CPInteger32AttributeType];
    [salary setOptional:YES];
    [salary setValidationPredicates:
                [CPArray arrayWithObject:
                    [CPPredicate predicateWithFormat:@"SELF >= 0"]]
        withValidationWarnings:
                [CPArray arrayWithObject:@"Salary may not be negative."]];

    var departmentName =
        [[CPAttributeDescription alloc] init];
    [departmentName setName:@"name"];
    [departmentName setAttributeType:CPStringAttributeType];
    [departmentName setOptional:YES];

    var department =
        [[CPRelationshipDescription alloc] init];
    [department setName:@"department"];
    [department setMinCount:1];
    [department setMaxCount:1];
    [department setOptional:YES];

    var employees =
        [[CPRelationshipDescription alloc] init];
    [employees setName:@"employees"];
    [employees setMinCount:0];
    [employees setMaxCount:2];
    [employees setOptional:YES];
    [employees setDeleteRule:CPDenyDeleteRule];

    var employeeEntity = [[CPEntityDescription alloc] init];
    [employeeEntity setName:@"Employee"];
    [employeeEntity setManagedObjectClassName:@"ValidationEmployee"];
    [employeeEntity setProperties:
        [CPArray arrayWithObjects:name, salary, department, nil]];

    var departmentEntity =
        [[CPEntityDescription alloc] init];
    [departmentEntity setName:@"Department"];
    [departmentEntity setManagedObjectClassName:@"CPManagedObject"];
    [departmentEntity setProperties:
        [CPArray arrayWithObjects:departmentName, employees, nil]];

    [department setDestinationEntity:departmentEntity];
    [employees setDestinationEntity:employeeEntity];
    [department setInverseRelationship:employees];
    [employees setInverseRelationship:department];

    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:
        [CPArray arrayWithObjects:employeeEntity, departmentEntity, nil]];
    return model;
}


@implementation CPManagedObjectValidationTest : OJTestCase
{
    CPManagedObjectModel model @accessors;
    CPPersistentStoreCoordinator psc @accessors;
    CPManagedObjectContext ctx @accessors;
}

- (void)setUp
{
    [self setModel:ValidationTestModel()];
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

- insertEmployeeNamed:name
{
    var employee =
        [CPEntityDescription insertNewObjectForEntityForName:@"Employee"
                                      inManagedObjectContext:[self ctx]];
    if (name != nil)
        [employee setValue:name forKey:@"name"];
    return employee;
}

/* -- property-level validation ------------------------------------------ */

- (void)testMissingMandatoryPropertyFailsValidateForInsert
{
    var employee = [self insertEmployeeNamed:nil];

    var error = nil;
    [self assertFalse:[employee validateForInsert:@ref(error)]];
    [self assertNotNull:error];
    [self assert:CPCocoaErrorDomain equals:[error domain]];
    [self assert:CPValidationMissingMandatoryPropertyError equals:[error code]];
    [self assert:@"name" equals:[[error userInfo] objectForKey:CPValidationKeyErrorKey]];
    [self assert:employee equals:[[error userInfo] objectForKey:CPValidationObjectErrorKey]];
}

- (void)testValidationPredicateFailureReportsPredicateAndValue
{
    var employee = [self insertEmployeeNamed:@"A"];

    var error = nil;
    [self assertFalse:[employee validateForInsert:@ref(error)]];
    [self assertNotNull:error];
    [self assert:CPManagedObjectValidationError equals:[error code]];
    [self assert:@"name" equals:[[error userInfo] objectForKey:CPValidationKeyErrorKey]];
    [self assert:@"A" equals:[[error userInfo] objectForKey:CPValidationValueErrorKey]];
    [self assertNotNull:[[error userInfo] objectForKey:CPValidationPredicateErrorKey]];
    [self assert:@"Name is too short." equals:[error localizedDescription]];
}

- (void)testValidateValueForKeyDirectly
{
    var employee = [self insertEmployeeNamed:@"Alice"];

    var value = [CPNumber numberWithInt:-5];
    var error = nil;
    [self assertFalse:[employee validateValue:@ref(value)
                                    forKey:@"salary" error:@ref(error)]];
    [self assert:CPManagedObjectValidationError equals:[error code]];

    value = [CPNumber numberWithInt:50];
    error = nil;
    [self assertTrue:[employee validateValue:@ref(value)
                                   forKey:@"salary" error:@ref(error)]];
    [self assertNull:error];
}

- (void)testMultipleValidationErrorsAreCombined
{
    var employee = [self insertEmployeeNamed:nil];
    [employee setValue:[CPNumber numberWithInt:-1] forKey:@"salary"];

    var error = nil;
    [self assertFalse:[employee validateForInsert:@ref(error)]];
    [self assertNotNull:error];
    [self assert:CPValidationMultipleErrorsError equals:[error code]];

    var detailed = [[error userInfo] objectForKey:CPDetailedErrorsKey];
    [self assert:2 equals:[detailed count]];
}

- (void)testCustomValidationMethodIsInvoked
{
    var employee = [self insertEmployeeNamed:@"Alice"];
    [employee setValue:[CPNumber numberWithInt:2000000] forKey:@"salary"];

    var error = nil;
    [self assertFalse:[employee validateForInsert:@ref(error)]];
    [self assertNotNull:error];
    [self assert:@"ValidationEmployeeDomain" equals:[error domain]];
    [self assert:4242 equals:[error code]];
}

- (void)testValidateForUpdateChecksProperties
{
    var employee = [self insertEmployeeNamed:@"Alice"];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    [employee setValue:nil forKey:@"name"];
    error = nil;
    [self assertFalse:[employee validateForUpdate:@ref(error)]];
    [self assert:CPValidationMissingMandatoryPropertyError equals:[error code]];
}

/* -- relationship count validation -------------------------------------- */

- (void)testRelationshipExceedingMaximumCountFailsValidation
{
    var department =
        [CPEntityDescription insertNewObjectForEntityForName:@"Department"
                                      inManagedObjectContext:[self ctx]];
    var employees = [CPMutableSet set];
    [employees addObject:[self insertEmployeeNamed:@"Alice"]];
    [employees addObject:[self insertEmployeeNamed:@"Bob"]];
    [employees addObject:[self insertEmployeeNamed:@"Carol"]];
    [department setValue:employees forKey:@"employees"];

    var error = nil;
    [self assertFalse:[department validateForInsert:@ref(error)]];
    [self assert:CPValidationRelationshipExceedsMaximumCountError equals:[error code]];
    [self assert:@"employees" equals:[[error userInfo] objectForKey:CPValidationKeyErrorKey]];
}

/* -- delete validation --------------------------------------------------- */

- (void)testValidateForDeleteHonorsDenyDeleteRule
{
    var department =
        [CPEntityDescription insertNewObjectForEntityForName:@"Department"
                                      inManagedObjectContext:[self ctx]];
    var employee = [self insertEmployeeNamed:@"Alice"];
    [employee setValue:department forKey:@"department"];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    [[self ctx] deleteObject:department];
    error = nil;
    [self assertFalse:[department validateForDelete:@ref(error)]];
    [self assert:CPValidationRelationshipDeniedDeleteError equals:[error code]];

    /* Deleting the related employee as well lifts the denial. */
    [[self ctx] deleteObject:employee];
    error = nil;
    [self assertTrue:[department validateForDelete:@ref(error)]];
    [self assertNull:error];
}

/* -- validation during -save: -------------------------------------------- */

- (void)testSaveFailsAndReportsValidationError
{
    [self insertEmployeeNamed:nil];

    var error = nil;
    [self assertFalse:[[self ctx] save:@ref(error)]];
    [self assertNotNull:error];
    [self assert:CPValidationMissingMandatoryPropertyError equals:[error code]];
}

- (void)testSaveWithDeniedDeleteFails
{
    var department =
        [CPEntityDescription insertNewObjectForEntityForName:@"Department"
                                      inManagedObjectContext:[self ctx]];
    var employee = [self insertEmployeeNamed:@"Alice"];
    [employee setValue:department forKey:@"department"];

    var error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];

    [[self ctx] deleteObject:department];
    error = nil;
    [self assertFalse:[[self ctx] save:@ref(error)]];
    [self assert:CPValidationRelationshipDeniedDeleteError equals:[error code]];
}

- (void)testSaveSucceedsAfterFixingValidationError
{
    var employee = [self insertEmployeeNamed:nil];

    var error = nil;
    [self assertFalse:[[self ctx] save:@ref(error)]];

    [employee setValue:@"Alice" forKey:@"name"];
    error = nil;
    [self assertTrue:[[self ctx] save:@ref(error)]];
    [self assertNull:error];
}

@end
