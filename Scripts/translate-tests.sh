#!/bin/sh
# Translates FreeCoreData's test suites again, and finishes by hand what the
# translator leaves (C that has no Objective-J: byte arrays, threads).
#   Scripts/translate-tests.sh [<FreeCoreData checkout>]
cd "$(dirname "$0")/../Tests" || exit 1
FCD=${1:-../../gnustep-coredata}/Tests
translate() { # <FCD file> <port file> [option]
    node ../Scripts/xctest2ojtest.js "$FCD/$1" $3 > "$2.new" && mv "$2.new" "$2" || { rm -f "$2.new"; echo "not translated: $1" >&2; }
}
for name in ManagedObjectContext CountAndExistingObject ManagedObjectPredicate \
    PersistentStoreCoordinator IncrementalStore IncrementalStoreNode \
    PersistentStoreCoordinatorTypeMismatch ManagedObjectValidation MergePolicy \
    ManagedObjectContextUndo; do
    translate "NS${name}Tests.m" "CP${name}Test.j"
done
translate NSPendingChangesFetchTests.m CPPendingChangesFetchTest.j --store=CPInMemoryStoreType
translate NSManagedObjectLifecycleTests.m CPManagedObjectLifecycleTest.j --store=CPInMemoryStoreType
translate NSDerivedAttributeTests.m CPDerivedAttributeTest.j --store=CPInMemoryStoreType
translate NSTransientRelationshipTests.m CPTransientRelationshipTest.j --store=CPInMemoryStoreType
translate NSManagedObjectContextParentingTests.m CPManagedObjectContextParentingTest.j --store=CPInMemoryStoreType
translate NSUUIDAndOrderedRelationshipTests.m CPUUIDAndOrderedRelationshipTest.j --store=CPInMemoryStoreType
translate MemoryIncrementalStore.m MemoryIncrementalStore.j
python3 ../Scripts/finish-tests.py
