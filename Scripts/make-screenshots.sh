#!/bin/bash
# Re-renders the README images in docs/ from the app's demo account:
# a made-up wallet with made-up positions, orders and alerts, priced off live
# public market data. No real wallet is involved.
set -euo pipefail
cd "$(dirname "$0")/.."

Scripts/build-app.sh
source Scripts/sdk.sh

RAW="$(mktemp -d)"
trap 'rm -rf "$RAW"' EXIT
OUT="docs/screenshots"
mkdir -p "$OUT"

echo "==> Rendering frames (takes about a minute)"
build/HyperStats.app/Contents/MacOS/HyperStats --snapshot "$RAW" --demo >/dev/null

echo "==> App icon"
swiftc -swift-version 5 -suppress-warnings -target "$TARGET" -sdk "$SDK" Scripts/make-icon.swift -o "$RAW/make-icon"
mkdir -p "$RAW/iconset"
"$RAW/make-icon" "$RAW/iconset"
cp "$RAW/iconset/icon_256x256@2x.png" docs/icon.png

swiftc -O -swift-version 5 -suppress-warnings -target "$TARGET" -sdk "$SDK" Scripts/readme-images.swift -o "$RAW/readme-images"
IMG="$RAW/readme-images"

echo "==> Stills"
# Round the window's corners the way the popover does on screen (the frames are 2x).
"$IMG" round "$RAW/window-1-btc.png" "$OUT/window.png" 28
"$IMG" round "$RAW/window-4-markets.png" "$OUT/markets.png" 28
"$IMG" round "$RAW/window-6-alert.png" "$OUT/chart-alert.png" 28
"$IMG" round "$RAW/window-8-alerts.png" "$OUT/alerts.png" 28
"$IMG" round "$RAW/window-9-alarm.png" "$OUT/alarm.png" 28
"$IMG" round "$RAW/window-10-settings.png" "$OUT/settings.png" 28
"$IMG" round "$RAW/window-11-update.png" "$OUT/update.png" 28

echo "==> Menu bar GIF"
# Each market at rest, then its coin flip to the next one, drawn into a mock menu bar so it is
# clear where HyperStats lives. The last frame of a flip is the next market at rest, so skip it.
bars=()
for market in 0 1 2; do
    for frame in 0 1 2 3 4 5 6 7; do
        "$IMG" menubar "$RAW/flip-$market-$frame.png" "$RAW/bar-$market-$frame.png" 820
        bars+=("$RAW/bar-$market-$frame.png")
    done
done
"$IMG" filmstrip "$OUT/menubar.gif" 1640 1.7 0.0625 8 "${bars[@]}"

echo "==> Tour GIF"
"$IMG" gif "$OUT/tour.gif" 900 2.4 0.36 \
    "$RAW/window-1-btc.png" "$RAW/window-2-eth.png" "$RAW/window-3-watchlist.png" "$RAW/window-4-markets.png" \
    "$RAW/window-5-chart.png" "$RAW/window-6-alert.png" "$RAW/window-7-alert-moved.png" "$RAW/window-9-alarm.png" \
    "$RAW/window-8-alerts.png" "$RAW/window-10-settings.png"

ls -lh docs/icon.png "$OUT"
