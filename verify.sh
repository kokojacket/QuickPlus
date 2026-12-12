#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app=.build/QuickPlus.app
codesign --verify --deep --strict "$app"
plutil -lint "$app/Contents/Info.plist"
binary="$app/Contents/MacOS/QuickPlus"
lib="$app/Contents/Frameworks"
otool -l "$binary" | grep -F 'path @executable_path/../Frameworks '
for file in "$binary" "$lib"/*.dylib; do
    lipo -verify_arch arm64 "$file"
    deps=$(otool -L "$file" | awk 'NR>1 {print $1}')
    while read -r dep; do
        case "$dep" in
            /usr/lib/*|/System/Library/*) ;;
            @rpath/*) test -f "$lib/${dep#@rpath/}" || exit 1 ;;
            *) echo "Unexpected dependency $dep"; exit 1 ;;
        esac
    done <<< "$deps"
done
if [[ $# -gt 0 ]]; then
    log=$(mktemp)
    trap 'rm -f "$log"' EXIT
    DYLD_PRINT_LIBRARIES=1 "$binary" --test "$@" 2>"$log"
    if grep -E '/Applications/IINA.app/|/opt/homebrew/|/usr/local/' "$log"; then exit 1; fi
    grep -c 'QuickPlus.app/Contents/Frameworks/' "$log"
fi
