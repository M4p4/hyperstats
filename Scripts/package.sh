#!/bin/bash
# Packages build/HyperStats.app for a release:
#   dist/HyperStats.dmg   drag-to-Applications disk image
#   dist/HyperStats.zip   the bare app
#   dist/checksums.txt    SHA-256 of both
# Run Scripts/build-app.sh first.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="HyperStats"
APP="build/$APP_NAME.app"
DIST="dist"
[ -d "$APP" ] || { echo "error: $APP not found. Run Scripts/build-app.sh first." >&2; exit 1; }
codesign --verify --deep --strict "$APP"

rm -rf "$DIST"
mkdir -p "$DIST"

echo "==> Zipping"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$DIST/$APP_NAME.zip"

echo "==> Building disk image"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/$APP_NAME.app"
ln -s /Applications "$STAGE/Applications"
# hdiutil occasionally fails with "Resource busy" on CI runners; a retry gets past it.
for attempt in 1 2 3; do
    if hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DIST/$APP_NAME.dmg" >/dev/null; then
        break
    fi
    [ "$attempt" -lt 3 ] || { echo "error: hdiutil failed three times" >&2; exit 1; }
    sleep 5
done

(cd "$DIST" && shasum -a 256 "$APP_NAME.dmg" "$APP_NAME.zip" > checksums.txt)
echo "==> Packaged:"
ls -lh "$DIST"
cat "$DIST/checksums.txt"
