#!/bin/bash
# Compiles the app's sources (minus the app entry point) together with Tests/*.swift
# and runs the result. No Xcode, SwiftPM or XCTest needed; nothing touches the network.
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/sdk.sh

OUT="build"
mkdir -p "$OUT"

SOURCES=()
for f in Sources/HyperStats/*.swift; do
    case "$(basename "$f")" in
        Main.swift|Snapshotter.swift) ;;     # the app's @main and the screenshot tool that drives it
        *) SOURCES+=("$f") ;;
    esac
done

echo "==> SDK: $SDK"
echo "==> Compiling tests"
swiftc -swift-version 5 -parse-as-library -suppress-warnings \
    -target "$TARGET" -sdk "$SDK" \
    "${SOURCES[@]}" Tests/*.swift -o "$OUT/HyperStatsTests"

echo "==> Running tests"
"$OUT/HyperStatsTests"
