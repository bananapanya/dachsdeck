#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
build="${1:-$PWD/build}"
mkdir -p "$build"
tmp="$(mktemp -d "$build/test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
# The app and the window test share no output, so compile them side by side.
xcrun swiftc -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macos14.0" Sources/Core.swift Sources/WindowBridge.swift Sources/SwitchPlan.swift Sources/WindowRules.swift Sources/LinkedPair.swift Sources/WindowShots.swift Sources/BrowserTabs.swift Tests/BridgeTest.swift -o "$tmp/BridgeTest" &
bridge=$!
./build.sh "$build"
wait "$bridge"
"$build/DachsDeck.app/Contents/MacOS/DachsDeck" --check
"$tmp/BridgeTest"
