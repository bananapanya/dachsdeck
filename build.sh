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
archs="${ARCHS:-$(uname -m)}"
binaries=()
for arch in $archs; do
  case "$arch" in arm64|x86_64) ;; *) echo "Unsupported architecture: $arch" >&2; exit 1;; esac
  xcrun swiftc -parse-as-library -swift-version 5 -target "$arch-apple-macos14.0" -O -whole-module-optimization Sources/*.swift -o "$scratch/$arch"
  binaries+=("$scratch/$arch")
done
xcrun lipo -create "${binaries[@]}" -output "$app/Contents/MacOS/DachsDeck"
if [[ -n "${SIGN_IDENTITY:-}" && "$SIGN_IDENTITY" != "-" ]]; then
  codesign --force --options runtime --sign "$SIGN_IDENTITY" --timestamp "$app"
else
  codesign --force --sign - --timestamp=none "$app"
fi
codesign --verify --strict "$app"
if [[ -e "$out" ]]; then
  if [[ "$(plutil -extract CFBundleIdentifier raw "$out/Contents/Info.plist")" != "com.bananapanya.dachsdeck" ]]; then
    echo "Destination contains a different app" >&2; exit 1
  fi
  mv "$out" "$scratch/prior.app"
fi
mv "$app" "$out"
echo "$out"
