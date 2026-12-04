#!/bin/bash
# Builds build/HyperStats.app (menu bar app, ad-hoc signed).
#   Scripts/build-app.sh            build
#   Scripts/build-app.sh --install  build, copy to /Applications and launch
# Environment: VERSION, BUILD_NUMBER, ARCHS (see below).
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="HyperStats"
BUNDLE_ID="com.m4p4.hyperstats"
# Version: $VERSION, else the latest git tag (v1.2.3 -> 1.2.3), else 0.0.0.
VERSION="${VERSION:-$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null | sed 's/^v//' || true)}"
VERSION="${VERSION:-0.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
OUT="build"
APP="$OUT/$APP_NAME.app"
# Architectures to build, e.g. ARCHS="arm64 x86_64" for a universal binary. Default: this Mac's.
ARCHS="${ARCHS:-$(uname -m)}"

mkdir -p "$OUT"
SLICES=()
for ARCH in $ARCHS; do
    source Scripts/sdk.sh
    echo "==> Compiling $VERSION ($ARCH) with $SDK"
    swiftc -O -swift-version 5 -parse-as-library -suppress-warnings \
        -target "$TARGET" -sdk "$SDK" \
        Sources/HyperStats/*.swift -o "$OUT/$APP_NAME-$ARCH"
    SLICES+=("$OUT/$APP_NAME-$ARCH")
done
if [ "${#SLICES[@]}" -gt 1 ]; then
    lipo -create "${SLICES[@]}" -output "$OUT/$APP_NAME"
    rm -f "${SLICES[@]}"
else
    mv "${SLICES[0]}" "$OUT/$APP_NAME"
fi

echo "==> Bundling"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
mv "$OUT/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"

# The icon is drawn by a small tool that has to run here, so build it for this Mac.
ARCH="$(uname -m)"; source Scripts/sdk.sh
if swiftc -swift-version 5 -suppress-warnings -target "$TARGET" -sdk "$SDK" Scripts/make-icon.swift -o "$OUT/make-icon" 2>/dev/null; then
    ICONSET="$OUT/AppIcon.iconset"
    rm -rf "$ICONSET"; mkdir -p "$ICONSET"
    "$OUT/make-icon" "$ICONSET" && iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns" || echo "warning: app icon skipped"
    rm -rf "$ICONSET" "$OUT/make-icon"
else
    echo "warning: app icon skipped"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>$APP_NAME</string>
    <key>CFBundleDisplayName</key><string>$APP_NAME</string>
    <key>CFBundleExecutable</key><string>$APP_NAME</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>LSApplicationCategoryType</key><string>public.app-category.finance</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>Unofficial. Not affiliated with Hyperliquid.</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP" >/dev/null
echo "==> Built $APP ($VERSION, $(lipo -archs "$APP/Contents/MacOS/$APP_NAME"))"

if [ "${1:-}" = "--install" ]; then
    pkill -x "$APP_NAME" 2>/dev/null || true
    rm -rf "/Applications/$APP_NAME.app"
    cp -R "$APP" "/Applications/$APP_NAME.app"
    open "/Applications/$APP_NAME.app"
    echo "==> Installed and launched /Applications/$APP_NAME.app"
fi
