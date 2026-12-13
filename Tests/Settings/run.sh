#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
dir=$(mktemp -d "$PWD/.build/settings.XXXXXX")
trap 'rm -rf "$dir"' EXIT
app="$dir/QuickPlus.app"
ditto .build/QuickPlus.app "$app"
domain="io.github.kokojacket.QuickPlus.SettingsTest.$(uuidgen)"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $domain" "$app/Contents/Info.plist"
binary="$app/Contents/MacOS/QuickPlus"
lib="$app/Contents/Frameworks"
clang -O2 -IThirdParty -c Sources/Engine.c -o "$dir/Engine.o"
sources=()
for file in Sources/*.swift; do
    if [[ "$file" != Sources/main.swift ]]; then sources+=("$file"); fi
done
swiftc -swift-version 5 -import-objc-header Sources/Engine.h "${sources[@]}" Tests/Settings/main.swift \
  "$dir/Engine.o" "$lib/libmpv.2.dylib" -Xlinker -rpath -Xlinker '@executable_path/../Frameworks' -o "$binary"
codesign --force --sign - "$app"
"$binary" first zh-Hans -AppleLanguages '(zh-Hans, en)'
"$binary" second ja -AppleLanguages '(en)'
"$binary" last en -AppleLanguages '(en)'
