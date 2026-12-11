#!/bin/sh
# Compiles a model for a Cappuccino application: momc's bundle, with its
# keyed archives and its VersionInfo.plist as XML property lists, which is
# what Cappuccino reads (CoreData/CDModelUnarchiver.j).
#   Scripts/momc-for-cappuccino.sh <Model.xcdatamodeld> <Model.momd>
# MOMC names the compiler (FreeCoreData's momc, or Xcode's by default on
# macOS); plutil turns its property lists into XML.
set -e
[ $# -eq 2 ] || { echo "usage: $0 <Model.xcdatamodeld> <Model.momd>" >&2; exit 2; }
source=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
mkdir -p "$(dirname "$2")"
output=$(cd "$(dirname "$2")" && pwd)/$(basename "$2")
if [ -z "$MOMC" ]; then
    if command -v xcrun >/dev/null 2>&1; then MOMC="xcrun momc"; else MOMC=momc; fi
fi
rm -rf "$output"
$MOMC "$source" "$output"
# Xcode's optimized models are for its own Core Data.
find "$output" -name '*.omo' -delete
find "$output" \( -name '*.mom' -o -name 'VersionInfo.plist' \) -print | while IFS= read -r file; do
    plutil -convert xml1 "$file"
done
