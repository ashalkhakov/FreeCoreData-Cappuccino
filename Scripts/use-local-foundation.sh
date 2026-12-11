#!/bin/sh
# Builds Foundation from a Cappuccino checkout and puts it in Frameworks/,
# where the tests find it before the one OJTest carries. Needed while fixes
# this framework depends on are not in a Cappuccino release: see
# docs/DESIGN.md, "What is owed by Cappuccino".
#
#   Scripts/use-local-foundation.sh [path to Cappuccino, default ../Cappuccino]
set -e

here=$(cd "$(dirname "$0")/.." && pwd)
cappuccino=$(cd "${1:-$here/../Cappuccino}" && pwd)

export CAPP_BUILD="$here/Build/cappuccino"
(cd "$cappuccino/Foundation" && "$here/node_modules/.bin/jake" release)

mkdir -p "$here/Frameworks"
rm -rf "$here/Frameworks/Foundation"
cp -R "$CAPP_BUILD/Release/Foundation" "$here/Frameworks/Foundation"
echo "Frameworks/Foundation is built from $cappuccino ($(git -C "$cappuccino" rev-parse --short HEAD))"
