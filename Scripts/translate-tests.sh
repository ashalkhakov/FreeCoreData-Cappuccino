#!/bin/sh
# Translates FreeCoreData's test suites again, and finishes by hand what the
# translator leaves (C that has no Objective-J: byte arrays, threads).
#   Scripts/translate-tests.sh [<FreeCoreData checkout>]
cd "$(dirname "$0")/../Tests" || exit 1
FCD=${1:-../../gnustep-coredata}/Tests
translate() { # <FCD file> <port file> [option] [option]
    node ../Scripts/xctest2ojtest.js "$FCD/$1" $3 $4 > "$2.new" && mv "$2.new" "$2" || { rm -f "$2.new"; echo "not translated: $1" >&2; }
}
# The suites FreeCoreData runs on its SQLite store run here on the store
# kept in a file, the JSON one.
for name in ManagedObjectContext CountAndExistingObject PersistentStoreCoordinator \
    PendingChangesFetch ManagedObjectLifecycle ManagedObjectContextParenting \
    DerivedAttribute TransientRelationship UUIDAndOrderedRelationship \
    AsynchronousFetch PersistentContainer; do
    translate "NS${name}Tests.m" "CP${name}Test.j" --store=CDJSONStoreType
done
for name in ManagedObjectPredicate IncrementalStore IncrementalStoreNode \
    PersistentStoreCoordinatorTypeMismatch ManagedObjectValidation MergePolicy \
    ManagedObjectContextUndo FetchedResultsController; do
    translate "NS${name}Tests.m" "CP${name}Test.j"
done
# Batch requests and history are the IndexedDB store's, which stands for
# SQLite there: added at once by Tests/CDIndexedDBTestSupport.j.
for name in BatchRequest PersistentHistory; do
    translate "NS${name}Tests.m" "CP${name}Test.j" --store=CDIDBTestStoreType
done
# Versioning and migration: the XML store's suite and the SQLite store's
# both run on the JSON store.
translate StoreVersioningTests.m StoreVersioningTest.j --xml-store=CDJSONStoreType
translate MappingModelTests.m MappingModelTest.j --store=CDJSONStoreType
# Composite attributes: the SQLite store's tests and the XML store's both
# run on the JSON store.
translate NSCompositeAttributeTests.m CPCompositeAttributeTest.j --store=CDJSONStoreType --xml-store=CDJSONStoreType
translate FetchIndexTests.m FetchIndexTest.j
translate MemoryIncrementalStore.m MemoryIncrementalStore.j
python3 ../Scripts/finish-tests.py
