#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
build="${1:-$PWD/build}"
./build.sh "$build"
"$build/DachsDeck.app/Contents/MacOS/DachsDeck" --check
tmp="$(mktemp -d "$build/test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
xcrun swiftc -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macos14.0" Sources/Core.swift Sources/WindowBridge.swift Sources/SwitchPlan.swift Sources/WindowRules.swift Sources/LinkedPair.swift Sources/WindowShots.swift Tests/BridgeTest.swift -o "$tmp/BridgeTest"
"$tmp/BridgeTest"
