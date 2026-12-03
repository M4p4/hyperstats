#!/bin/bash
# Builds build/HyperStats.app (menu bar app, ad-hoc signed).
#   Scripts/build-app.sh            build
#   Scripts/build-app.sh --install  build, copy to /Applications and launch
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="HyperStats"
BUNDLE_ID="com.m4p4.hyperstats"
VERSION="1.0.0"
OUT="build"
APP="$OUT/$APP_NAME.app"
ARCH="$(uname -m)"
TARGET="$ARCH-apple-macos14.0"

# Recent SDKs implement @State & co. as macros whose compiler plugin ships only with
# Xcode. With just the Command Line Tools installed, pick the newest SDK that still
# type-checks a tiny SwiftUI file.
pick_sdk() {
    local probe; probe="$(mktemp -d)/probe.swift"
    printf 'import SwiftUI\nstruct P: View { @State var x = 0; var body: some View { Text("\\(x)") } }\n' > "$probe"
    local candidates=("$(xcrun --show-sdk-path 2>/dev/null || true)")
    while IFS= read -r sdk; do candidates+=("$sdk"); done < <(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX[0-9]*.sdk 2>/dev/null | sort -t X -k 2 -V -r)
    for sdk in "${candidates[@]}"; do
        [ -d "$sdk" ] || continue
        if swiftc -typecheck -swift-version 5 -target "$TARGET" -sdk "$sdk" "$probe" >/dev/null 2>&1; then
            echo "$sdk"; return 0
        fi
    done
    return 1
}

SDK="$(pick_sdk)" || { echo "error: no usable macOS SDK found. Install Xcode or the Command Line Tools." >&2; exit 1; }
echo "==> SDK: $SDK"

echo "==> Compiling"
mkdir -p "$OUT"
swiftc -O -swift-version 5 -parse-as-library -suppress-warnings \
    -target "$TARGET" -sdk "$SDK" \
    Sources/HyperStats/*.swift -o "$OUT/$APP_NAME"

echo "==> Bundling"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
mv "$OUT/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"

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
    <key>CFBundleVersion</key><string>1</string>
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
echo "==> Built $APP"

if [ "${1:-}" = "--install" ]; then
    pkill -x "$APP_NAME" 2>/dev/null || true
    rm -rf "/Applications/$APP_NAME.app"
    cp -R "$APP" "/Applications/$APP_NAME.app"
    open "/Applications/$APP_NAME.app"
    echo "==> Installed and launched /Applications/$APP_NAME.app"
fi
