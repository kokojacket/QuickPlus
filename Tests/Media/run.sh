#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
test -d .build/QuickPlus.app
dir=$(mktemp -d "$PWD/.build/media.XXXXXXXX")
trap 'rm -rf "$dir"' EXIT
mkdir "$dir/fixtures"
bash Tests/Media/fixtures.sh "$dir/fixtures"
app="$dir/QuickPlus.app"
ditto .build/QuickPlus.app "$app"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier io.github.kokojacket.QuickPlus.MediaTest.$(uuidgen)" "$app/Contents/Info.plist"
binary="$app/Contents/MacOS/QuickPlus"
lib="$app/Contents/Frameworks"
clang -O2 -Wall -Wextra -IThirdParty -c Sources/Engine.c -o "$dir/Engine.o"
sources=()
for file in Sources/*.swift; do
    if [[ "$file" != Sources/main.swift ]]; then sources+=("$file"); fi
done
swiftc -swift-version 5 -import-objc-header Sources/Engine.h "${sources[@]}" Tests/Media/main.swift \
    "$dir/Engine.o" "$lib/libmpv.2.dylib" -Xlinker -rpath -Xlinker '@executable_path/../Frameworks' -o "$binary"
codesign --force --sign - "$app"
"$binary" "$dir/fixtures"
