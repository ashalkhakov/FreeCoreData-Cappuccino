@import <Foundation/Foundation.j>
@import <OJUnit/OJTestCase.j>

@import "../CoreData/CoreData.j"
@import "CDTestSupport.j"

// Translated from FreeCoreData's Tests/NSCompositeAttributeTests.m (CPCompositeAttributeTest).

function attribute(name, type)
{
    var attribute = [[CPAttributeDescription alloc] init];
    [attribute setName:name];
    [attribute setAttributeType:type];
    [attribute setOptional:YES];
    return attribute;
}

function composite(name, elements)
{
    var composite = [[CPCompositeAttributeDescription alloc] init];
    [composite setName:name];
    [composite setOptional:YES];
    [composite setElements:elements];
    return composite;
}

function locationAttribute(name)
{
    return composite(name, [CPArray arrayWithObjects:
        attribute(@"latitude", CPDoubleAttributeType),
        attribute(@"longitude", CPDoubleAttributeType),
        attribute(@"altitude", CPDoubleAttributeType), nil]);
}

/* Place(name, location{latitude, longitude, altitude});
   Trip(name, start{latitude, longitude},
        end{latitude, longitude, meta{label, when}}). */
function compositeModel()
{
    var place = [[CPEntityDescription alloc] init];
    [place setName:@"Place"];
    [place setManagedObjectClassName:@"CPManagedObject"];
    [place setProperties:[CPArray arrayWithObjects:
        attribute(@"name", CPStringAttributeType), locationAttribute(@"location"), nil]];

    var trip = [[CPEntityDescription alloc] init];
    [trip setName:@"Trip"];
    [trip setManagedObjectClassName:@"CPManagedObject"];
    [trip setProperties:[CPArray arrayWithObjects:
        attribute(@"name", CPStringAttributeType),
        composite(@"start", [CPArray arrayWithObjects:
            attribute(@"latitude", CPDoubleAttributeType),
            attribute(@"longitude", CPDoubleAttributeType), nil]),
        composite(@"end", [CPArray arrayWithObjects:
            attribute(@"latitude", CPDoubleAttributeType),
            attribute(@"longitude", CPDoubleAttributeType),
            composite(@"meta", [CPArray arrayWithObjects:
                attribute(@"label", CPStringAttributeType),
                attribute(@"when", CPDateAttributeType), nil]), nil]), nil]];

    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:[CPArray arrayWithObjects:place, trip, nil]];
    return model;
}

function location(latitude, longitude)
{
    return [CPDictionary dictionaryWithObjectsAndKeys:
        [CPNumber numberWithDouble:latitude], @"latitude",
        [CPNumber numberWithDouble:longitude], @"longitude"];
}


/* Hand-translated: FETCH(FUNCTION($manager,
   'fetchRequestForSourceEntityNamed:predicateString:', entity, predicate),
   FUNCTION($manager, 'sourceContext'), NO), built. */
function CDTestSourceExpression(entityName, predicateString)
{
    var manager = [CPExpression expressionForVariable:@"manager"];

    return [CPFetchRequestExpression
        expressionForFetch:[CPExpression expressionForFunction:manager
                                                  selectorName:@"fetchRequestForSourceEntityNamed:predicateString:"
                                                     arguments:[[CPExpression expressionForConstantValue:entityName],
                                                                [CPExpression expressionForConstantValue:predicateString]]]
                   context:[CPExpression expressionForFunction:manager selectorName:@"sourceContext" arguments:[]]
                 countOnly:NO];
}

@implementation CPCompositeAttributeTest : OJTestCase
{
    CPURL storeURL @accessors;
    CPManagedObjectModel model @accessors;
}

- (void)setUp
{
    var name = [CPString stringWithFormat:@"composite-%@.sqlite", [[CPUUID UUID] UUIDString]];
    [self setStoreURL:[CPURL fileURLWithPath:[CPTemporaryDirectory() stringByAppendingPathComponent:name]]];
    [self setModel:compositeModel()];
}

- (void)tearDown
{
    var manager = [CPFileManager defaultManager];
    var directory = [[[self storeURL] path] stringByDeletingLastPathComponent];
    var stem = [[[[self storeURL] path] lastPathComponent] stringByDeletingPathExtension];

    /* The store, and those made beside it (-storeURLNamed:). */
    for (var file of CDEach([manager contentsOfDirectoryAtPath:directory error:nil]))
        if ([file hasPrefix:stem])
            [manager removeItemAtPath:[directory stringByAppendingPathComponent:file] error:nil];
}

- contextWithStoreType:type URL:url
{
    var coordinator =
        [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:[self model]];
    var error = nil;
    [self assertNotNull:[coordinator addPersistentStoreWithType:type configuration:nil URL:url options:nil error:@ref(error)]];
    var context =
        [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [context setPersistentStoreCoordinator:coordinator];
    return context;
}

- context
{
    return [self contextWithStoreType:CDJSONStoreType URL:[self storeURL]];
}

- insertPlace:name location:value into:context
{
    var place = [CPEntityDescription insertNewObjectForEntityForName:@"Place" inManagedObjectContext:context];
    [place setValue:name forKey:@"name"];
    [place setValue:value forKey:@"location"];
    return place;
}

- namesOf:entity matching:format arguments:arguments
              sortedBy:key ascending:ascending in:context
{
    var request = [CPFetchRequest fetchRequestWithEntityName:entity];
    if (format != nil)
        [request setPredicate:[CPPredicate predicateWithFormat:format argumentArray:arguments]];
    [request setSortDescriptors:[CPArray arrayWithObjects:
        [CPSortDescriptor sortDescriptorWithKey:(key != nil) ? key : @"name" ascending:ascending],
        [CPSortDescriptor sortDescriptorWithKey:@"name" ascending:YES], nil]];
    var error = nil;
    var found = [context executeFetchRequest:request error:@ref(error)];
    [self assertNotNull:found];
    return [found valueForKey:@"name"];
}

- namesOf:entity matching:format in:context
{
    return [self namesOf:entity matching:format arguments:nil sortedBy:nil ascending:YES in:context];
}

- (void)testACompositeIsAnAttributeOfItsOwnType
{
    var place = [[[self model] entitiesByName] objectForKey:@"Place"];
    var location = [[place attributesByName] objectForKey:@"location"];

    [self assertTrue:[location isKindOfClass:[CPCompositeAttributeDescription class]]];
    [self assert:CPCompositeAttributeType equals:[location attributeType]];
    [self assert:2100 equals:CPCompositeAttributeType];
    [self assert:@"CPDictionary" equals:[location attributeValueClassName]];
    [self assert:([CPArray arrayWithObjects:@"latitude", @"longitude", @"altitude", nil]) equals:[[location elements] valueForKey:@"name"]];
    [self assert:CPCompositeAttributeType equals:[[[CPCompositeAttributeDescription alloc] init] attributeType]];
}

- (void)testTheElementsArePartOfTheVersionHash
{
    var doubles = locationAttribute(@"location");
    var same = locationAttribute(@"location");
    var floats = composite(@"location", [CPArray arrayWithObjects:
        attribute(@"latitude", CPFloatAttributeType),
        attribute(@"longitude", CPDoubleAttributeType),
        attribute(@"altitude", CPDoubleAttributeType), nil]);

    [self assert:[same versionHash] equals:[doubles versionHash]];
    [self assert:[floats versionHash] notEqual:[doubles versionHash]];
}

- (void)testACompositeArchivesWithItsElements
{
    var copy = [CPKeyedUnarchiver unarchiveObjectWithData:
        [CPKeyedArchiver archivedDataWithRootObject:[self model]]];
    var trip = [[copy entitiesByName] objectForKey:@"Trip"];
    var end = [[trip attributesByName] objectForKey:@"end"];

    [self assertTrue:[end isKindOfClass:[CPCompositeAttributeDescription class]]];
    [self assert:CPCompositeAttributeType equals:[end attributeType]];
    [self assert:([CPArray arrayWithObjects:@"latitude", @"longitude", @"meta", nil]) equals:[[end elements] valueForKey:@"name"]];
    [self assertTrue:[[[end elements] lastObject] isKindOfClass:[CPCompositeAttributeDescription class]]];
    [self assert:([CPArray arrayWithObjects:@"label", @"when", nil]) equals:[[[[end elements] lastObject] elements] valueForKey:@"name"]];
    [self assert:[[self model] entityVersionHashesByName] equals:[copy entityVersionHashesByName]];
}


- (void)testTheValueIsADictionaryAndNilForANewObject
{
    var context = [self context];
    var place = [CPEntityDescription insertNewObjectForEntityForName:@"Place" inManagedObjectContext:context];

    [self assertNull:[place valueForKey:@"location"]];
    [place setValue:location(46.5, 6.6) forKey:@"location"];
    [self assert:[CPNumber numberWithDouble:46.5] equals:[place valueForKeyPath:@"location.latitude"]];
    [self assert:location(46.5, 6.6) equals:[[place changedValues] objectForKey:@"location"]];
}

- (void)testValuesRoundTripThroughTheSQLiteStore
{
    var context = [self context];
    var when = [CPDate dateWithTimeIntervalSinceReferenceDate:1000];

    [self insertPlace:@"full" location:[CPDictionary dictionaryWithObjectsAndKeys:
        [CPNumber numberWithDouble:46.5], @"latitude", [CPNumber numberWithDouble:6.6], @"longitude",
        [CPNumber numberWithDouble:372], @"altitude"] into:context];
    [self insertPlace:@"partial" location:location(1, 2) into:context];
    [self insertPlace:@"none" location:nil into:context];
    [self insertPlace:@"empty" location:[CPDictionary dictionary] into:context];

    var trip = [CPEntityDescription insertNewObjectForEntityForName:@"Trip" inManagedObjectContext:context];
    [trip setValue:@"trip" forKey:@"name"];
    [trip setValue:[CPDictionary dictionaryWithObject:[CPNumber numberWithDouble:1] forKey:@"latitude"] forKey:@"start"];
    [trip setValue:[CPDictionary dictionaryWithObjectsAndKeys:
        [CPNumber numberWithDouble:2], @"latitude",
        [CPDictionary dictionaryWithObjectsAndKeys:@"x", @"label", when, @"when"], @"meta"] forKey:@"end"];

    var error = nil;
    [self assertTrue:[context save:@ref(error)]];

    var reader = [self context];
    var request = [CPFetchRequest fetchRequestWithEntityName:@"Place"];
    var byName = [CPMutableDictionary dictionary];
    for (var place of CDEach([reader executeFetchRequest:request error:nil]))
        [byName setObject:([place valueForKey:@"location"] != nil) ? [place valueForKey:@"location"] : [CPNull null]
                   forKey:[place valueForKey:@"name"]];

    [self assert:([CPDictionary dictionaryWithObjectsAndKeys:
        [CPNumber numberWithDouble:46.5], @"latitude", [CPNumber numberWithDouble:6.6], @"longitude",
        [CPNumber numberWithDouble:372], @"altitude"]) equals:[byName objectForKey:@"full"]];
    [self assert:location(1, 2) equals:[byName objectForKey:@"partial"] message:@"a missing element is a missing key"];
    [self assert:[CPNull null] equals:[byName objectForKey:@"none"]];
    [self assert:[CPNull null] equals:[byName objectForKey:@"empty"] message:@"no element, no dictionary"];

    var readTrip = [[reader executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Trip"] error:nil] lastObject];
    [self assert:[CPDictionary dictionaryWithObject:[CPNumber numberWithDouble:1] forKey:@"latitude"] equals:[readTrip valueForKey:@"start"]];
    [self assert:@"x" equals:[readTrip valueForKeyPath:@"end.meta.label"]];
    [self assert:when equals:[readTrip valueForKeyPath:@"end.meta.when"]];
    [self assert:[CPNumber numberWithDouble:2] equals:[readTrip valueForKeyPath:@"end.latitude"]];
}

- (void)testAChangedValueIsSavedWhole
{
    var context = [self context];
    var place = [self insertPlace:@"p" location:location(1, 2) into:context];
    [self assertTrue:[context save:nil]];

    [place setValue:[CPDictionary dictionaryWithObject:[CPNumber numberWithDouble:3] forKey:@"altitude"] forKey:@"location"];
    [self assertTrue:[context save:nil]];

    var reader = [self context];
    var read = [[reader executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Place"] error:nil] lastObject];
    [self assert:[CPDictionary dictionaryWithObject:[CPNumber numberWithDouble:3] forKey:@"altitude"] equals:[read valueForKey:@"location"]];

    [place setValue:nil forKey:@"location"];
    [self assertTrue:[context save:nil]];
    reader = [self context];
    read = [[reader executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Place"] error:nil] lastObject];
    [self assertNull:[read valueForKey:@"location"]];
}


- (void)fileStore_testEachElementHasAColumnNamedAsApplesAre
{
    var context = [self context];
    [self insertPlace:@"p" location:location(1, 2) into:context];
    [self assertTrue:[context save:nil]];

    var place = [self columnsOfTable:@"ZPLACE"];
    [self assert:@"FLOAT" equals:[place objectForKey:@"ZLATITUDE"]];
    [self assert:@"FLOAT" equals:[place objectForKey:@"ZLONGITUDE"]];
    [self assert:@"FLOAT" equals:[place objectForKey:@"ZALTITUDE"]];
    [self assertNull:[place objectForKey:@"ZLOCATION"] message:@"the composite has no column of its own"];

    /* end before start: its elements take the plain names. */
    var trip = [self columnsOfTable:@"ZTRIP"];
    var expected = [CPArray arrayWithObjects:@"ZLATITUDE", @"ZLONGITUDE", @"ZLABEL", @"ZWHEN",
                                                  @"ZLATITUDE1", @"ZLONGITUDE1", @"ZNAME", nil];
    for (var column of CDEach(expected))
        [self assertNotNull:[trip objectForKey:column]];
    [self assert:@"TIMESTAMP" equals:[trip objectForKey:@"ZWHEN"]];
    [self assert:@"VARCHAR" equals:[trip objectForKey:@"ZLABEL"]];
    [self assert:[expected count] + 3 equals:[trip count]];
}


- (void)populatePlacesIn:context
{
    [self insertPlace:@"lausanne" location:[CPDictionary dictionaryWithObjectsAndKeys:
        [CPNumber numberWithDouble:46.52], @"latitude", [CPNumber numberWithDouble:6.63], @"longitude",
        [CPNumber numberWithDouble:495], @"altitude"] into:context];
    [self insertPlace:@"geneva" location:location(46.2, 6.14) into:context];
    [self insertPlace:@"zurich" location:location(47.37, 8.54) into:context];
    [self insertPlace:@"nowhere" location:nil into:context];
    var error = nil;
    [self assertTrue:[context save:@ref(error)]];
}

- (void)testPredicatesAskForElements
{
    var context = [self context];
    [self populatePlacesIn:context];
    var reader = [self context];

    [self assert:([CPArray arrayWithObjects:@"lausanne", @"zurich", nil]) equals:[self namesOf:@"Place" matching:@"location.latitude > 46.3" in:reader]];
    [self assert:([CPArray arrayWithObjects:@"geneva", @"lausanne", nil]) equals:[self namesOf:@"Place" matching:@"location.latitude BETWEEN {46, 46.6} AND location.longitude < 7" in:reader]];
    [self assert:([CPArray arrayWithObjects:@"geneva", @"nowhere", @"zurich", nil]) equals:[self namesOf:@"Place" matching:@"location.altitude == nil" in:reader] message:@"an element no value has, and one of no composite, are nil"];
    [self assert:[CPArray arrayWithObject:@"lausanne"] equals:[self namesOf:@"Place" matching:@"location.altitude != nil" in:reader]];
    [self assert:[CPArray arrayWithObjects:@"nowhere", @"zurich", nil] equals:[self namesOf:@"Place" matching:@"NOT (location.latitude < 47)" in:reader] message:@"as memory has it: nil < 47 is false, and its negation true"];
}

- (void)testNestedElementsAreAskedForToo
{
    var context = [self context];
    var labels = [CPArray arrayWithObjects:@"x", @"y", [CPNull null], nil];
    for (var i = 0; i < [labels count]; i++) {
        var trip = [CPEntityDescription insertNewObjectForEntityForName:@"Trip" inManagedObjectContext:context];
        [trip setValue:[CPString stringWithFormat:@"t%d", i] forKey:@"name"];
        if ([labels objectAtIndex:i] != [CPNull null])
            [trip setValue:[CPDictionary dictionaryWithObject:[CPDictionary dictionaryWithObject:[labels objectAtIndex:i] forKey:@"label"] forKey:@"meta"]
                    forKey:@"end"];
        [trip setValue:[CPDictionary dictionaryWithObject:[CPNumber numberWithDouble:i] forKey:@"latitude"] forKey:@"start"];
    }
    [self assertTrue:[context save:nil]];
    var reader = [self context];

    [self assert:[CPArray arrayWithObject:@"t0"] equals:[self namesOf:@"Trip" matching:@"end.meta.label == 'x'" in:reader]];
    [self assert:[CPArray arrayWithObject:@"t2"] equals:[self namesOf:@"Trip" matching:@"end.meta.label == nil" in:reader]];
    [self assert:[CPArray arrayWithObject:@"t1"] equals:[self namesOf:@"Trip" matching:@"start.latitude >= 1 AND end.meta.label BEGINSWITH 'y'" in:reader]];
}

- (void)testFetchesSortByAnElement
{
    var context = [self context];
    [self populatePlacesIn:context];
    var reader = [self context];

    [self assert:([CPArray arrayWithObjects:@"zurich", @"lausanne", @"geneva", nil]) equals:[self namesOf:@"Place" matching:@"location.latitude != nil" arguments:nil sortedBy:@"location.latitude" ascending:NO in:reader]];
    [self assert:([CPArray arrayWithObjects:@"geneva", @"lausanne", @"zurich", nil]) equals:[self namesOf:@"Place" matching:@"location.longitude > 6" arguments:nil sortedBy:@"location.longitude" ascending:YES in:reader]];
}

- (void)testAFetchLimitAppliesAfterTheElementsAreAskedFor
{
    var context = [self context];
    [self populatePlacesIn:context];
    var request = [CPFetchRequest fetchRequestWithEntityName:@"Place"];
    [request setPredicate:[CPPredicate predicateWithFormat:@"location.latitude > 46"]];
    [request setSortDescriptors:[CPArray arrayWithObject:[CPSortDescriptor sortDescriptorWithKey:@"location.latitude" ascending:YES]]];
    [request setFetchLimit:2];

    var reader = [self context];
    [self assert:([CPArray arrayWithObjects:@"geneva", @"lausanne", nil]) equals:[[reader executeFetchRequest:request error:nil] valueForKey:@"name"]];
}


/* The haversine formula on a sphere of 6 371 008.8 m, worked out apart. */
- (void)testDistancesBetweenKnownPoints
{
    [self assertTrue:Math.abs((CDDistanceBetween(46.52, 6.63, 46.2, 6.14)) - (51768.60918093736)) <= (1e-6)];
    [self assertTrue:Math.abs((CDDistanceBetween(46.52, 6.63, 47.37, 8.54)) - (173071.20075603257)) <= (1e-6)];
    [self assertTrue:Math.abs((CDDistanceBetween(0, 179.9, 0, -179.9)) - (22239.016046706758)) <= (1e-6) message:@"across the 180th meridian"];
    [self assertTrue:Math.abs((CDDistanceBetween(0, 0, 0, 180)) - (20015114.442035925)) <= (1e-6) message:@"half way round"];
    [self assert:0 equals:(CDDistanceBetween(46.52, 6.63, 46.52, 6.63)) || 0];
}

/* The function, evaluated in memory on both frameworks: nil for a place
   without a location, which compares as nil does. */
- (void)testTheDistanceEvaluatesInMemory
{
    var context = [self context];
    [self populatePlacesIn:context];
    var places = [context executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Place"] error:nil];
    var fromLausanne = @"FUNCTION(location, 'cd_distanceToLatitude:longitude:', 46.52, 6.63)";
    var names = function(format)
{
        var predicate = [CPPredicate predicateWithFormat:[CPString stringWithFormat:format, fromLausanne]];
        return [[[places filteredArrayUsingPredicate:predicate] valueForKey:@"name"] sortedArrayUsingSelector:@selector(compare:)];
    };

    [self assert:([CPArray arrayWithObjects:@"geneva", @"lausanne", nil]) equals:names(@"%@ < 100000")];
    [self assert:[CPArray arrayWithObject:@"zurich"] equals:names(@"%@ > 100000")];
    [self assert:([CPArray arrayWithObjects:@"geneva", @"lausanne", @"nowhere", @"zurich", nil]) equals:names(@"%@ != 51768")];
    [self assert:[CPArray arrayWithObject:@"nowhere"] equals:names(@"%@ == nil")];

    var expression = CDDistanceExpression(@"location", 46.52, 6.63);
    var geneva = [[places filteredArrayUsingPredicate:[CPPredicate predicateWithFormat:@"name == 'geneva'"]] lastObject];
    [self assertTrue:Math.abs(([[expression expressionValueWithObject:geneva context:nil] doubleValue]) - (51768.60918093736)) <= (1e-6)];
}


/* Apple's: "Unsupported default value for composite. Must be an
   CPDictionary." - nil too. */
- (void)testTheDefaultIsADictionary
{
    var here = locationAttribute(@"location");

    [self assertThrows:function() { [here setDefaultValue:@"here"]; }] /* named CPInvalidArgumentException */;
    [self assertThrows:function() { [here setDefaultValue:nil]; }] /* named CPInvalidArgumentException */;
    [self assertNoThrow:function() { [here setDefaultValue:location(46.5, 6.6)]; }];
    [self assert:location(46.5, 6.6) equals:[here defaultValue]];
}

- (void)testANewObjectHasTheDefault
{
    var place = [[[self model] entitiesByName] objectForKey:@"Place"];
    [[[place attributesByName] objectForKey:@"location"] setDefaultValue:location(46.5, 6.6)];
    var context = [self context];
    var object = [CPEntityDescription insertNewObjectForEntityForName:@"Place" inManagedObjectContext:context];

    [self assert:location(46.5, 6.6) equals:[object valueForKey:@"location"]];
    [object setValue:@"here" forKey:@"name"];
    [self assertTrue:[context save:nil]];
    [self assert:[CPArray arrayWithObject:@"here"] equals:[self namesOf:@"Place" matching:@"location.latitude == 46.5" in:[self context]]];
}

/* Apple's: "Can't create an index element with composite property". */
- (void)testACompositeIsNoIndexElement
{
    [self assertThrows:function() { ([[CPFetchIndexElementDescription alloc] initWithProperty:locationAttribute(@"location")
                                                                             collationType:CPFetchIndexElementTypeBinary]); }] /* named CPInvalidArgumentException */;
    [self assertThrows:function() { ([[CPFetchIndexElementDescription alloc] initWithProperty:locationAttribute(@"location")
                                                                             collationType:CPFetchIndexElementTypeRTree]); }] /* named CPInvalidArgumentException */;
}


/* Place(name, location): location a composite of latitude, longitude and,
   with altitude, altitude - or a Transformable dictionary of the same. */
function pointModel(asComposite, altitude)
{
    var point;

    if (asComposite) {
        var elements = [CPMutableArray arrayWithObjects:
            attribute(@"latitude", CPDoubleAttributeType), attribute(@"longitude", CPDoubleAttributeType), nil];
        if (altitude)
            [elements addObject:attribute(@"altitude", CPDoubleAttributeType)];
        point = composite(@"location", elements);
    } else {
        point = attribute(@"location", CPTransformableAttributeType);
        /* CPSecureUnarchiveFromDataTransformerName, which GNUstep's base
           does not declare. */
        [point setValueTransformerName:@"CPSecureUnarchiveFromData"];
        [point setAttributeValueClassName:@"CPDictionary"];
    }

    var place = [[CPEntityDescription alloc] init];
    [place setName:@"Place"];
    [place setManagedObjectClassName:@"CPManagedObject"];
    [place setProperties:[CPArray arrayWithObjects:attribute(@"name", CPStringAttributeType), point, nil]];
    var model = [[CPManagedObjectModel alloc] init];
    [model setEntities:[CPArray arrayWithObject:place]];
    return model;
}

function lausanne(altitude)
{
    var point = [CPMutableDictionary dictionaryWithDictionary:location(46.52, 6.63)];
    if (altitude)
        [point setObject:[CPNumber numberWithDouble:495] forKey:@"altitude"];
    return point;
}

/* A store of model with lausanne, and nowhere without a point. */
- (void)makeStoreAt:url model:model altitude:altitude
{
    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    var error = nil;
    var store = [coordinator addPersistentStoreWithType:CDJSONStoreType configuration:nil URL:url options:nil error:@ref(error)];
    [self assertNotNull:store];
    var context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [context setPersistentStoreCoordinator:coordinator];
    [self insertPlace:@"lausanne" location:lausanne(altitude) into:context];
    [self insertPlace:@"nowhere" location:nil into:context];
    [self assertTrue:[context save:@ref(error)]];
    [self assertTrue:[coordinator removePersistentStore:store error:@ref(error)]];
}

/* name -> location (CPNull for none) of the places of a store. */
- pointsAt:url model:model options:options
{
    var coordinator = [[CPPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    var error = nil;
    var store = [coordinator addPersistentStoreWithType:CDJSONStoreType configuration:nil URL:url options:options error:@ref(error)];
    [self assertNotNull:store];
    var context = [[CPManagedObjectContext alloc] initWithConcurrencyType:CPMainQueueConcurrencyType];
    [context setPersistentStoreCoordinator:coordinator];
    var points = [CPMutableDictionary dictionary];
    for (var place of CDEach([context executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Place"] error:@ref(error)])) {
        var point = [place valueForKey:@"location"];
        [points setObject:(point != nil) ? point : [CPNull null] forKey:[place valueForKey:@"name"]];
    }
    [coordinator removePersistentStore:store error:nil];
    return points;
}

- storeURLNamed:name
{
    var url = [CPURL fileURLWithPath:[[[[self storeURL] path] stringByDeletingPathExtension] stringByAppendingFormat:@"-%@.sqlite", name]];
    for (var suffix of CDEach([CPArray arrayWithObjects:@"", @"-wal", @"-shm", nil]))
        [[CPFileManager defaultManager] removeItemAtPath:[[url path] stringByAppendingString:suffix] error:nil];
    return url;
}

/* Inferred, as Apple's are: a composite's elements are mapped by their key
   paths, from the source's where it has them; a Transformable becoming a
   composite, or one becoming the other, maps nothing - so a lightweight
   migration loses the point, as Apple's does. */
- (void)testALightweightMigrationMapsElementsByKeyPath
{
    var error = nil;
    var added = [CPMappingModel inferredMappingModelForSourceModel:pointModel(YES, NO) destinationModel:pointModel(YES, YES) error:@ref(error)];
    var mappings = [[[added entityMappings] firstObject] attributeMappings];
    var expressions = [CPMutableDictionary dictionary];

    [self assertNotNull:added];
    for (var mapping of CDEach(mappings))
        [expressions setObject:([mapping valueExpression] != nil) ? [[mapping valueExpression] description] : @"nil" forKey:[mapping name]];
    [self assert:@"FUNCTION($source, \"valueForKey:\" , \"location.latitude\")" equals:[expressions objectForKey:@"location.latitude"]];
    [self assert:@"nil" equals:[expressions objectForKey:@"location.altitude"]];
    [self assertNull:[expressions objectForKey:@"location"]];

    var wrapped = [CPMappingModel inferredMappingModelForSourceModel:pointModel(NO, NO) destinationModel:pointModel(YES, NO) error:@ref(error)];
    for (var mapping of CDEach([[[wrapped entityMappings] firstObject] attributeMappings]))
        if ([[mapping name] hasPrefix:@"location"])
            [self assertNull:[mapping valueExpression]];

    var options = [CPDictionary dictionaryWithObjectsAndKeys:[CPNumber numberWithBool:YES], CPMigratePersistentStoresAutomaticallyOption,
                                                                       [CPNumber numberWithBool:YES], CPInferMappingModelAutomaticallyOption];
    var url = [self storeURLNamed:@"lightweight"];
    [self makeStoreAt:url model:pointModel(YES, YES) altitude:YES];
    [self assert:([CPDictionary dictionaryWithObjectsAndKeys:lausanne(NO), @"lausanne", [CPNull null], @"nowhere"]) equals:[self pointsAt:url model:pointModel(YES, NO) options:options] message:@"altitude dropped, the rest kept"];

    url = [self storeURLNamed:@"lightweight-wrapped"];
    [self makeStoreAt:url model:pointModel(NO, NO) altitude:NO];
    [self assert:([CPDictionary dictionaryWithObjectsAndKeys:[CPNull null], @"lausanne", [CPNull null], @"nowhere"]) equals:[self pointsAt:url model:pointModel(YES, NO) options:options]];
}

/* A mapping that says so moves the point - $source.location, the
   Transformable's dictionary - into the composite, and back, with an
   altitude or without. */
- (void)testAnExplicitMappingMovesAPointBetweenATransformableAndAComposite
{
    var flags = [NO, YES];

    for (var a = 0; a < 2; a++)
        for (var c = 0; c < 2; c++) {
            var altitude = flags[a], toComposite = flags[c];
            var source = pointModel(!toComposite, altitude), destination = pointModel(toComposite, altitude);
            var from = [self storeURLNamed:[CPString stringWithFormat:@"from-%d-%d", a, c]];
            var to = [self storeURLNamed:[CPString stringWithFormat:@"to-%d-%d", a, c]];
            [self makeStoreAt:from model:source altitude:altitude];

            var places = [[CPEntityMapping alloc] init];
            [places setName:@"PlaceToPlace"];
            [places setMappingType:CPCopyEntityMappingType];
            [places setSourceEntityName:@"Place"];
            [places setDestinationEntityName:@"Place"];
            [places setSourceEntityVersionHash:[[[source entitiesByName] objectForKey:@"Place"] versionHash]];
            [places setDestinationEntityVersionHash:[[[destination entitiesByName] objectForKey:@"Place"] versionHash]];
            [places setSourceExpression:CDTestSourceExpression(@"Place", @"TRUEPREDICATE")];
            var attributes = [CPMutableArray array];
            for (var name of CDEach([CPArray arrayWithObjects:@"name", @"location", nil])) {
                var mapping = [[CPPropertyMapping alloc] init];
                [mapping setName:name];
                [mapping setValueExpression:[CPExpression expressionForFunction:[CPExpression expressionForVariable:@"source"] selectorName:@"valueForKeyPath:" arguments:[[CPExpression expressionForConstantValue:name]]]];
                [attributes addObject:mapping];
            }
            [places setAttributeMappings:attributes];
            var mapping = [[CPMappingModel alloc] init];
            [mapping setEntityMappings:[CPArray arrayWithObject:places]];

            var manager = [[CPMigrationManager alloc] initWithSourceModel:source destinationModel:destination];
            var error = nil;
            [self assertTrue:[manager migrateStoreFromURL:from type:CDJSONStoreType options:nil withMappingModel:mapping
                                      toDestinationURL:to destinationType:CDJSONStoreType destinationOptions:nil error:@ref(error)]];
            [self assert:([CPDictionary dictionaryWithObjectsAndKeys:lausanne(altitude), @"lausanne", [CPNull null], @"nowhere"]) equals:[self pointsAt:to model:destination options:nil]];
        }
}



- (void)testTheXMLStoreKeepsComposites
{
    var url = [CPURL fileURLWithPath:[[[[self storeURL] path] stringByDeletingPathExtension] stringByAppendingPathExtension:@"xml"]];
    var context = [self contextWithStoreType:CDJSONStoreType URL:url];
    [self populatePlacesIn:context];

    var reader = [self contextWithStoreType:CDJSONStoreType URL:url];
    [self assert:([CPArray arrayWithObjects:@"lausanne", @"zurich", nil]) equals:[self namesOf:@"Place" matching:@"location.latitude > 46.3" in:reader]];
    var places = [reader executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Place"] error:nil];
    var geneva = [[places filteredArrayUsingPredicate:[CPPredicate predicateWithFormat:@"name == 'geneva'"]] lastObject];
    [self assert:location(46.2, 6.14) equals:[geneva valueForKey:@"location"]];
    [[CPFileManager defaultManager] removeItemAtURL:url error:nil];
}

- (void)testTheInMemoryStoreKeepsComposites
{
    var context = [self contextWithStoreType:CPInMemoryStoreType URL:nil];
    [self populatePlacesIn:context];
    [self assert:([CPArray arrayWithObjects:@"lausanne", @"zurich", nil]) equals:[self namesOf:@"Place" matching:@"location.latitude > 46.3" arguments:nil sortedBy:@"location.latitude" ascending:YES in:context]];
}


- element:keyPath ofEntity:entity type:type
{
    var described = [[[self model] entitiesByName] objectForKey:entity];
    var name = [[keyPath componentsSeparatedByString:@"."] objectAtIndex:0];

    return [CPFetchIndexElementDescription cd_indexElementWithKeyPath:keyPath
                                                          ofComposite:[[described attributesByName] objectForKey:name]
                                                        collationType:type];
}

/* Place gets byPoint, of location.latitude and location.longitude. */
- (void)indexPlacesByPoint:type
{
    var elements = [CPArray arrayWithObjects:
        [self element:@"location.latitude" ofEntity:@"Place" type:type],
        [self element:@"location.longitude" ofEntity:@"Place" type:type], nil];
    var index = [[CPFetchIndexDescription alloc] initWithName:@"byPoint" elements:elements];

    [[[[self model] entitiesByName] objectForKey:@"Place"] setIndexes:[CPArray arrayWithObject:index]];
}

- (void)testAnElementIsIndexedByItsKeyPath
{
    var latitude = [self element:@"location.latitude" ofEntity:@"Place" type:CPFetchIndexElementTypeRTree];

    [self assert:@"location.latitude" equals:[latitude propertyName]];
    [self assert:@"latitude" equals:[[latitude property] name]];
    [self assert:CPFetchIndexElementTypeRTree equals:[latitude collationType] message:@"a Double, which an R-tree of a point's may be"];
    [self assertNoThrow:function() { [self element:@"end.meta.label" ofEntity:@"Trip" type:CPFetchIndexElementTypeBinary]; }];
    [self assertThrows:function() { [self element:@"end.meta.label" ofEntity:@"Trip" type:CPFetchIndexElementTypeRTree]; }] /* named CPInvalidArgumentException */;
    [self assertThrows:function() { [self element:@"end.meta" ofEntity:@"Trip" type:CPFetchIndexElementTypeBinary]; }] /* named CPInvalidArgumentException */;
    [self assertThrows:function() { [self element:@"location.nowhere" ofEntity:@"Place" type:CPFetchIndexElementTypeBinary]; }] /* named CPInvalidArgumentException */;
    [self assertThrows:function() { [self element:@"location" ofEntity:@"Place" type:CPFetchIndexElementTypeBinary]; }] /* named CPInvalidArgumentException */;

    [self indexPlacesByPoint:CPFetchIndexElementTypeRTree];
    var copy = [CPKeyedUnarchiver unarchiveObjectWithData:[CPKeyedArchiver archivedDataWithRootObject:[self model]]];
    var index = [[[[copy entitiesByName] objectForKey:@"Place"] indexes] firstObject];

    [self assert:([CPArray arrayWithObjects:@"location.latitude", @"location.longitude", nil]) equals:[[index elements] valueForKey:@"propertyName"]];
    [self assert:@"longitude" equals:[[[index elements] lastObject] valueForKeyPath:@"property.name"]];
}

- (void)fileStore_testABinaryIndexOfElementsIsOfTheirColumns
{
    [self indexPlacesByPoint:CPFetchIndexElementTypeBinary];
    [self populatePlacesIn:[self context]];

    [self assert:@"CREATE INDEX Z_Place_byPoint ON ZPLACE (ZLATITUDE COLLATE BINARY ASC, ZLONGITUDE COLLATE BINARY ASC)" equals:[[self schemaObjectsOfType:@"index"] objectForKey:@"Z_Place_byPoint"]];
    [self assert:([CPArray arrayWithObjects:@"lausanne", @"zurich", nil]) equals:[self namesOf:@"Place" matching:@"location.latitude > 46.3" in:[self context]]];
}

/* An R-tree of the places that have a point, kept as they change. */
- (void)fileStore_testAnRTreeKeepsThePoints
{
    [self indexPlacesByPoint:CPFetchIndexElementTypeRTree];
    var context = [self context];
    [self populatePlacesIn:context];
    var points = @"SELECT ZNAME FROM ZPLACE WHERE Z_PK IN (SELECT Z_PK FROM Z_Place_byPoint) ORDER BY ZNAME";

    [self assertNotNull:[[self schemaObjectsOfType:@"table"] objectForKey:@"Z_Place_byPoint"]];
    [self assert:([CPArray arrayWithObjects:@"geneva", @"lausanne", @"zurich", nil]) equals:[self rowsOf:points] message:@"none for nowhere, which has no point"];

    var places = [context executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Place"] error:nil];
    var named = function(name)
{
        return [[places filteredArrayUsingPredicate:[CPPredicate predicateWithFormat:@"name == %@", name]] lastObject];
    };

    [named(@"geneva") setValue:nil forKey:@"location"];
    [named(@"nowhere") setValue:location(10, 20) forKey:@"location"];
    [named(@"zurich") setValue:location(-30, -40) forKey:@"location"];
    [context deleteObject:named(@"lausanne")];
    [self assertTrue:[context save:nil]];

    [self assert:([CPArray arrayWithObjects:@"nowhere", @"zurich", nil]) equals:[self rowsOf:points]];
    [self assert:[CPArray arrayWithObject:@"-30.0,-40.0"] equals:[self rowsOf:@"SELECT ZLATITUDE_MIN, ZLONGITUDE_MAX FROM Z_Place_byPoint, ZPLACE WHERE Z_Place_byPoint.Z_PK = ZPLACE.Z_PK AND ZNAME = 'zurich'"]];
}

/* Fetches that bound the point look in the R-tree first - a row taken out
   of it beside the store is not found by them - and find what memory
   does. */
- (void)fileStore_testFetchesLookInTheRTree
{
    [self indexPlacesByPoint:CPFetchIndexElementTypeRTree];
    var context = [self context];
    [self populatePlacesIn:context];
    [self populateFarPlacesIn:context];
    [self insertPlace:@"half" location:[CPDictionary dictionaryWithObject:[CPNumber numberWithDouble:46.25] forKey:@"latitude"] into:context];
    [self assertTrue:[context save:nil]];
    var reader = [self context];
    var from = @"FUNCTION(location, 'cd_distanceToLatitude:longitude:', 46.52, 6.63)";

    /* half has no longitude, so no place in the R-tree: a predicate that
       asks nothing of longitudes finds it without. */
    [self assertPlacesMatching:@"location.latitude BETWEEN {46, 46.6}" are:([CPArray arrayWithObjects:@"geneva", @"half", @"lausanne", nil]) in:reader];
    [self assertPlacesMatching:@"location.latitude BETWEEN {46, 46.6} AND location.longitude > 0" are:([CPArray arrayWithObjects:@"geneva", @"lausanne", nil]) in:reader];
    [self assertPlacesMatching:@"location.latitude > 46.3 AND location.longitude < 7 AND name != 'x'" are:([CPArray arrayWithObjects:@"lausanne", @"pole-a", nil]) in:reader];
    [self assertPlacesMatching:@"46.3 >= location.latitude" are:([CPArray arrayWithObjects:@"east", @"geneva", @"half", @"west", nil]) in:reader];
    [self assertPlacesMatching:@"46.3 >= location.latitude AND location.longitude < 100" are:([CPArray arrayWithObjects:@"geneva", @"west", nil]) in:reader];
    [self assertPlacesMatching:@"location.longitude == 6.14" are:[CPArray arrayWithObject:@"geneva"] in:reader];
    [self assertPlacesMatching:[from stringByAppendingString:@" < 100000"] are:([CPArray arrayWithObjects:@"geneva", @"lausanne", nil]) in:reader];
    [self assertPlacesMatching:[from stringByAppendingString:@" BETWEEN {100000, 200000}"] are:[CPArray arrayWithObject:@"zurich"] in:reader];
    [self assertPlacesMatching:@"FUNCTION(location, 'cd_distanceToLatitude:longitude:', 0, 179.9) < 50000"
                           are:([CPArray arrayWithObjects:@"east", @"west", nil]) in:reader];
    [self assertPlacesMatching:@"FUNCTION(location, 'cd_distanceToLatitude:longitude:', 89.9, 0) < 50000"
                           are:([CPArray arrayWithObjects:@"pole-a", @"pole-b", nil]) in:reader];

    [self rowsOf:@"DELETE FROM Z_Place_byPoint WHERE Z_PK IN (SELECT Z_PK FROM ZPLACE WHERE ZNAME = 'geneva')"];
    [self assert:[CPArray array] equals:[self namesOf:@"Place" matching:@"location.latitude < 46.3 AND location.latitude > 40 AND location.longitude > 0" in:reader] message:@"found in the R-tree"];
    [self assert:([CPArray arrayWithObjects:@"geneva", @"half", nil]) equals:[self namesOf:@"Place" matching:@"location.latitude < 46.3 AND location.latitude > 40" in:reader] message:@"longitudes unbounded: not in the R-tree"];
    [self assert:[CPArray arrayWithObject:@"lausanne"] equals:[self namesOf:@"Place" matching:[from stringByAppendingString:@" < 100000"] in:reader] message:@"found in the R-tree"];
    [self assert:[CPArray arrayWithObject:@"geneva"] equals:[self namesOf:@"Place" matching:@"(location.latitude < 46.3 AND location.latitude > 40 AND location.longitude > 0) OR name == 'x'" in:reader] message:@"an OR bounds nothing"];
}


- (void)populateFarPlacesIn:context
{
    [self insertPlace:@"east" location:location(0, 179.9) into:context];
    [self insertPlace:@"west" location:location(0, -179.9) into:context];
    [self insertPlace:@"pole-a" location:location(89.9, 0) into:context];
    [self insertPlace:@"pole-b" location:location(89.9, 180) into:context];
    [self assertTrue:[context save:nil]];
}

/* What the fetch answers is what memory says, and it is answered in SQL. */
- (void)assertPlacesMatching:format are:expected in:context
{
    var predicate = [CPPredicate predicateWithFormat:format];
    var request = [CPFetchRequest fetchRequestWithEntityName:@"Place"];
    [request setPredicate:predicate];
    var found = [[[context executeFetchRequest:request error:nil] valueForKey:@"name"] sortedArrayUsingSelector:@selector(compare:)];
    var all = [context executeFetchRequest:[CPFetchRequest fetchRequestWithEntityName:@"Place"] error:nil];
    var inMemory = [[[all filteredArrayUsingPredicate:predicate] valueForKey:@"name"] sortedArrayUsingSelector:@selector(compare:)];

    [self assert:expected equals:found];
    [self assert:expected equals:inMemory];
}

- (void)testDistancePredicatesAreAskedInSQL
{
    var context = [self context];
    [self populatePlacesIn:context];
    [self populateFarPlacesIn:context];
    var reader = [self context];
    var from = @"FUNCTION(location, 'cd_distanceToLatitude:longitude:', 46.52, 6.63)";

    [self assertPlacesMatching:[from stringByAppendingString:@" < 100000"] are:([CPArray arrayWithObjects:@"geneva", @"lausanne", nil]) in:reader];
    [self assertPlacesMatching:[from stringByAppendingString:@" <= 100000 AND name != 'lausanne'"] are:[CPArray arrayWithObject:@"geneva"] in:reader];
    [self assertPlacesMatching:[from stringByAppendingString:@" BETWEEN {100000, 200000}"] are:[CPArray arrayWithObject:@"zurich"] in:reader];
    [self assertPlacesMatching:[@"100000 > " stringByAppendingString:from] are:([CPArray arrayWithObjects:@"geneva", @"lausanne", nil]) in:reader];
    [self assertPlacesMatching:[from stringByAppendingString:@" == nil"] are:[CPArray arrayWithObject:@"nowhere"] in:reader];
    [self assertPlacesMatching:[CPString stringWithFormat:@"%@ != 51768 AND %@ > 1000000", from, from]
                           are:([CPArray arrayWithObjects:@"east", @"pole-a", @"pole-b", @"west", nil]) in:reader];

    /* The bounding box minds the 180th meridian and the pole. */
    [self assertPlacesMatching:@"FUNCTION(location, 'cd_distanceToLatitude:longitude:', 0, 179.9) < 50000"
                           are:([CPArray arrayWithObjects:@"east", @"west", nil]) in:reader];
    [self assertPlacesMatching:@"FUNCTION(location, 'cd_distanceToLatitude:longitude:', 89.9, 0) < 50000"
                           are:([CPArray arrayWithObjects:@"pole-a", @"pole-b", nil]) in:reader];
}

/* The nearest first: a dictionary request sorted by its distance. */
- (void)testTheNearestComeFirst
{
    var context = [self context];
    [self populatePlacesIn:context];
    var distance = [[CPExpressionDescription alloc] init];
    [distance setName:@"distance"];
    [distance setExpression:CDDistanceExpression(@"location", 46.52, 6.63)];
    [distance setExpressionResultType:CPDoubleAttributeType];

    var request = [CPFetchRequest fetchRequestWithEntityName:@"Place"];
    [request setResultType:CPDictionaryResultType];
    [request setPropertiesToFetch:[CPArray arrayWithObjects:@"name", distance, nil]];
    [request setPredicate:[CPPredicate predicateWithFormat:@"FUNCTION(location, 'cd_distanceToLatitude:longitude:', 46.52, 6.63) < 500000"]];
    [request setSortDescriptors:[CPArray arrayWithObject:[CPSortDescriptor sortDescriptorWithKey:@"distance" ascending:YES]]];
    [request setFetchLimit:2];

    var reader = [self context];
    var error = nil;
    var rows = [reader executeFetchRequest:request error:@ref(error)];
    [self assert:([CPArray arrayWithObjects:@"lausanne", @"geneva", nil]) equals:[rows valueForKey:@"name"]];
    [self assertTrue:Math.abs(([[[rows lastObject] objectForKey:@"distance"] doubleValue]) - (51768.60918093736)) <= (1e-6)];
}


@end
