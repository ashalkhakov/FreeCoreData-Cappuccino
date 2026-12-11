/*
 * CoreDataErrors.j
 * FreeCoreData for Cappuccino
 *
 * Translated from FreeCoreData's CoreData/CoreDataErrors.m.
 * Copyright (c) 2026 the GNUstep CoreData port contributors.
 * MIT licence: see LICENSE and LICENSE-Cocotron.txt.
 */

/* The keys' values are Apple's, so that an error reads the same
   everywhere. */
CPAffectedStoresErrorKey = @"NSAffectedStoresErrorKey";
CPDetailedErrorsKey = @"NSDetailedErrors";
CPValidationObjectErrorKey = @"NSValidationErrorObject";
CPValidationKeyErrorKey = @"NSValidationErrorKey";
CPValidationPredicateErrorKey = @"NSValidationErrorPredicate";
CPValidationValueErrorKey = @"NSValidationErrorValue";
/* Apple uses the literal string "conflictList" for this key. */
CPPersistentStoreSaveConflictsErrorKey = @"conflictList";

CPManagedObjectValidationError = 1550;
CPManagedObjectConstraintValidationError = 1551;
CPValidationMultipleErrorsError = 1560;
CPValidationMissingMandatoryPropertyError = 1570;
CPValidationRelationshipLacksMinimumCountError = 1580;
CPValidationRelationshipExceedsMaximumCountError = 1590;
CPValidationRelationshipDeniedDeleteError = 1600;
CPValidationNumberTooLargeError = 1610;
CPValidationNumberTooSmallError = 1620;
CPValidationDateTooLateError = 1630;
CPValidationDateTooSoonError = 1640;
CPValidationInvalidDateError = 1650;
CPValidationStringTooLongError = 1660;
CPValidationStringTooShortError = 1670;
CPValidationStringPatternMatchingError = 1680;
CPManagedObjectContextLockingError = 132000;
CPPersistentStoreCoordinatorLockingError = 132010;
CPManagedObjectReferentialIntegrityError = 133000;
CPManagedObjectExternalRelationshipError = 133010;
CPManagedObjectMergeError = 133020;
CPManagedObjectConstraintMergeError = 133021;
CPPersistentStoreInvalidTypeError = 134000;
CPPersistentStoreTypeMismatchError = 134010;
CPPersistentStoreIncompatibleSchemaError = 134020;
CPPersistentStoreSaveError = 134030;
CPPersistentStoreIncompleteSaveError = 134040;
/* An unresolved merge conflict during a save; Apple lists the
   conflicts under CPPersistentStoreSaveConflictsErrorKey.  A store
   backed by an optimistically locked service should report failed
   preconditions (e.g. HTTP 412) with this code. */
CPPersistentStoreSaveConflictsError = 134050;
CPPersistentStoreOperationError = 134070;
CPPersistentStoreOpenError = 134080;
CPPersistentStoreTimeoutError = 134090;
/* A store was asked to execute a request type it does not support. */
CPPersistentStoreUnsupportedRequestTypeError = 134091;
CPPersistentStoreIncompatibleVersionHashError = 134100;
CPMigrationError = 134110;
CPMigrationCancelledError = 134120;
CPMigrationMissingSourceModelError = 134130;
CPMigrationMissingMappingModelError = 134140;
CPMigrationManagerSourceStoreError = 134150;
CPMigrationManagerDestinationStoreError = 134160;
CPEntityMigrationPolicyError = 134170;
CPInferredMappingModelError = 134190;
/* A history fetch given a token whose transaction has since been
   purged; the consumer has to start again from whatever it can. */
CPPersistentHistoryTokenExpiredError = 134301;
