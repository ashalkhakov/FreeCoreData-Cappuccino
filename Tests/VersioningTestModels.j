@import <Foundation/Foundation.j>
@import "../CoreData/CoreData.j"

// Translated from FreeCoreData's Tests/VersioningTestModels.m.
/* VersioningTestModels - two versions of an Employee/Department model
   shared by the versioning, mapping model, and store migration tests. */


/* Version 1 model: Employee(name, salary, hireDate) <->> Department(name). */
function VersioningTestModelV1()
{
    var employeeName = [[CPAttributeDescription alloc] init];
    [employeeName setName:@"name"];
    [employeeName setAttributeType:CPStringAttributeType];
    [employeeName setOptional:YES];

    var salary = [[CPAttributeDescription alloc] init];
    [salary setName:@"salary"];
    [salary setAttributeType:CPInteger32AttributeType];
    [salary setOptional:YES];

    var hireDate = [[CPAttributeDescription alloc] init];
    [hireDate setName:@"hireDate"];
    [hireDate setAttributeType:CPDateAttributeType];
    [hireDate setOptional:YES];

    var departmentName = [[CPAttributeDescription alloc] init];
    [departmentName setName:@"name"];
    [departmentName setAttributeType:CPStringAttributeType];
    [departmentName setOptional:YES];

    var department = [[CPRelationshipDescription alloc] init];
    [department setName:@"department"];
    [department setMinCount:1];
    [department setMaxCount:1];
    [department setOptional:YES];

    var employees = [[CPRelationshipDescription alloc] init];
    [employees setName:@"employees"];
    [employees setMinCount:0];
    [employees setMaxCount:0];
    [employees setOptional:YES];

    var employeeEntity = [[CPEntityDescription alloc] init];
    [employeeEntity setName:@"Employee"];
    [employeeEntity setManagedObjectClassName:@"CPManagedObject"];
    [employeeEntity setProperties:
        [CPArray arrayWithObjects:employeeName, salary, hireDate, department, nil]];

    var departmentEntity = [[CPEntityDescription alloc] init];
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

/* Version 2 model: adds Employee.title, drops Employee.hireDate. */
function VersioningTestModelV2()
{
    var employeeName = [[CPAttributeDescription alloc] init];
    [employeeName setName:@"name"];
    [employeeName setAttributeType:CPStringAttributeType];
    [employeeName setOptional:YES];

    var salary = [[CPAttributeDescription alloc] init];
    [salary setName:@"salary"];
    [salary setAttributeType:CPInteger32AttributeType];
    [salary setOptional:YES];

    var title = [[CPAttributeDescription alloc] init];
    [title setName:@"title"];
    [title setAttributeType:CPStringAttributeType];
    [title setOptional:YES];

    var departmentName = [[CPAttributeDescription alloc] init];
    [departmentName setName:@"name"];
    [departmentName setAttributeType:CPStringAttributeType];
    [departmentName setOptional:YES];

    var department = [[CPRelationshipDescription alloc] init];
    [department setName:@"department"];
    [department setMinCount:1];
    [department setMaxCount:1];
    [department setOptional:YES];

    var employees = [[CPRelationshipDescription alloc] init];
    [employees setName:@"employees"];
    [employees setMinCount:0];
    [employees setMaxCount:0];
    [employees setOptional:YES];

    var employeeEntity = [[CPEntityDescription alloc] init];
    [employeeEntity setName:@"Employee"];
    [employeeEntity setManagedObjectClassName:@"CPManagedObject"];
    [employeeEntity setProperties:
        [CPArray arrayWithObjects:employeeName, salary, title, department, nil]];

    var departmentEntity = [[CPEntityDescription alloc] init];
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
