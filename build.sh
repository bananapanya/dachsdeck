#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
build="${1:-$PWD/build}"
mkdir -p "$build"
build="$(cd "$build" && pwd)"
out="$build/DachsDeck.app"
scratch="$(mktemp -d "$build/build.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
app="$scratch/DachsDeck.app"
icons="$scratch/DachsDeck.iconset"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$icons"
cp Info.plist "$app/Contents/Info.plist"
xcrun swift Scripts/MakeIcon.swift Assets/DachsDeck.png "$icons"
iconutil -c icns "$icons" -o "$app/Contents/Resources/DachsDeck.icns"
xcrun swiftc -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macos14.0" -O -whole-module-optimization Sources/*.swift -o "$app/Contents/MacOS/DachsDeck"
codesign --force --sign "${SIGN_IDENTITY:--}" --timestamp=none "$app"
codesign --verify --strict "$app"
if [[ -e "$out" ]]; then
  if [[ "$(plutil -extract CFBundleIdentifier raw "$out/Contents/Info.plist")" != "com.bananapanya.dachsdeck" ]]; then
    echo "Destination contains a different app" >&2; exit 1
  fi
  mv "$out" "$scratch/prior.app"
fi
mv "$app" "$out"
echo "$out"
