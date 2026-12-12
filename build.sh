#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
lib="${MPV_FRAMEWORKS:-/Applications/IINA.app/Contents/Frameworks}"
if [[ ! -f "$lib/libmpv.2.dylib" ]]; then
  echo "Set MPV_FRAMEWORKS to a directory containing libmpv.2.dylib and its dependencies." >&2
  exit 1
fi
mkdir -p .build
tmp=$(mktemp -d .build/build.XXXXXX)
trap 'rm -rf "$tmp"' EXIT
app="$tmp/QuickPlus.app/Contents"
mkdir -p "$app"/{MacOS,Frameworks,Resources}
python3 Scripts/runtime.py "$lib" "$app/Frameworks"
clang -arch arm64 -mmacosx-version-min=14.0 -O2 -Wall -Wextra -IThirdParty -c Sources/Engine.c -o "$tmp/Engine.o"
swiftc -target arm64-apple-macosx14.0 -O -swift-version 5 -import-objc-header Sources/Engine.h Sources/*.swift \
  "$tmp/Engine.o" "$app/Frameworks/libmpv.2.dylib" \
  -Xlinker -rpath -Xlinker '@executable_path/../Frameworks' -o "$app/MacOS/QuickPlus"
cp Resources/Info.plist "$app/"
cp -R Resources/Icons Resources/*.lproj Resources/QuickPlus.icns "$app/Resources/"
cp LICENSE THIRD_PARTY.md "$app/Resources/"
if [[ -n "${MEDIA_NOTICES:-}" ]]; then
  cp -R "$MEDIA_NOTICES" "$app/Resources/Notices"
fi
codesign --force --sign - "$tmp/QuickPlus.app"
codesign --verify --deep --strict "$tmp/QuickPlus.app"
if [[ -e .build/QuickPlus.app ]]; then
  mv .build/QuickPlus.app "$tmp/previous.app"
fi
mv "$tmp/QuickPlus.app" .build/
echo "Built .build/QuickPlus.app"
