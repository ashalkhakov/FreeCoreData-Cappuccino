#!/bin/sh
# Builds Foundation from the Cappuccino fork's `patched` branch and puts it
# in Frameworks/, where the tests find it before the one OJTest carries.
# Needed while fixes this framework depends on are not in a Cappuccino
# release: see docs/DESIGN.md, "What is owed by Cappuccino".
#
#   Scripts/use-local-foundation.sh [checkout of github.com/ashalkhakov/cappuccino,
#                                    default ../Cappuccino-fork]
#
# Cappuccino.pin names the commit of `patched` this repository is tested with.
set -e

here=$(cd "$(dirname "$0")/.." && pwd)
cappuccino=$(cd "${1:-$here/../Cappuccino-fork}" && pwd)
pin=$(cat "$here/Cappuccino.pin")
head=$(git -C "$cappuccino" rev-parse HEAD)

if [ "$head" != "$pin" ]; then
    echo "warning: $cappuccino is at $head, Cappuccino.pin says $pin" >&2
fi

export CAPP_BUILD="$here/Build/cappuccino"
# Cappuccino's build starts jake and objj again, by name.
PATH="$here/node_modules/.bin:$PATH"; export PATH
(cd "$cappuccino/Foundation" && "$here/node_modules/.bin/jake" release)

mkdir -p "$here/Frameworks"
rm -rf "$here/Frameworks/Foundation"
cp -R "$CAPP_BUILD/Release/Foundation" "$here/Frameworks/Foundation"
echo "Frameworks/Foundation is built from $cappuccino ($head)"
