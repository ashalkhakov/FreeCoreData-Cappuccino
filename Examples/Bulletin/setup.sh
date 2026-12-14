#!/bin/sh
# Puts together what the sample runs on, then says how to open it:
#   Frameworks/Objective-J, AppKit   from the Cappuccino npm package
#   Frameworks/Foundation            the one this repository is tested with
#                                    (Scripts/use-local-foundation.sh)
#   Frameworks/CoreData              this framework, built here
# and makes again what is made of sources when the tools are there: the
# compiled model and the classes (MOMC names FreeCoreData's momc), and
# the cibs (nib2cib).
#   Examples/Bulletin/setup.sh
set -e
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
dist="$root/node_modules/@objj/cappuccino/dist"

[ -d "$root/Frameworks/Foundation" ] || { echo "run Scripts/use-local-foundation.sh first" >&2; exit 1; }

(cd "$root" && BUILD_PATH="$root/Build" node_modules/.bin/jake release >/dev/null)

rm -rf "$here/Frameworks"
mkdir -p "$here/Frameworks"
cp -R "$dist/objective-j/Frameworks/Objective-J" "$here/Frameworks/Objective-J"
cp -R "$dist/cappuccino/Frameworks/AppKit" "$here/Frameworks/AppKit"
cp -R "$root/Frameworks/Foundation" "$here/Frameworks/Foundation"
cp -R "$root/Build/Release/CoreData" "$here/Frameworks/CoreData"

if [ -n "$MOMC" ]; then
    rm -rf "$here/Resources/Bulletin.momd"
    $MOMC --xml "$here/Resources/Bulletin.xcdatamodeld" "$here/Resources/Bulletin.momd"
    $MOMC --codegen --objj "$here/Resources/Bulletin.xcdatamodeld" "$here/Classes" >/dev/null
fi

if command -v nib2cib >/dev/null 2>&1; then
    for name in MainMenu BoardWindow HistoryWindow; do
        nib2cib "$here/Resources/$name.xib" >/dev/null
    done
fi

echo "Ready. Serve it and open it in a browser:"
echo "  (cd \"$here\" && python3 -m http.server 8646)"
echo "  http://localhost:8646/"
