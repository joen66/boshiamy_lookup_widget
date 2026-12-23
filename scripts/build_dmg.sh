#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="BoshiamyLookup"
RAW_VERSION="${VERSION:-1.0.0}"
APP_VERSION="${RAW_VERSION#v}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
SKIP_APP_BUILD="${SKIP_APP_BUILD:-0}"

DIST_DIR="$PROJECT_DIR/dist"
APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
STAGING_DIR="$DIST_DIR/dmg-staging"
DMG_NAME="${APP_NAME}-v${APP_VERSION}-macOS.dmg"
DMG_PATH="$DIST_DIR/$DMG_NAME"
SHA_PATH="$DMG_PATH.sha256"

if [[ "$SKIP_APP_BUILD" != "1" ]] || [[ ! -d "$APP_BUNDLE" ]]; then
    VERSION="$APP_VERSION" "$PROJECT_DIR/scripts/build_app.sh"
fi

echo "==> Staging DMG contents..."
rm -rf "$STAGING_DIR" "$DMG_PATH" "$SHA_PATH"
mkdir -p "$STAGING_DIR"
cp -R "$APP_BUNDLE" "$STAGING_DIR/"
ln -s /Applications "$STAGING_DIR/Applications"

echo "==> Creating compressed DMG (${DMG_NAME})..."
hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDZO \
    -imagekey zlib-level=9 \
    "$DMG_PATH"

rm -rf "$STAGING_DIR"

if [[ "$SIGN_IDENTITY" != "-" ]]; then
    echo "==> Signing DMG with Developer ID..."
    codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG_PATH"
fi

echo "==> Generating SHA-256 checksum..."
(cd "$DIST_DIR" && shasum -a 256 "$DMG_NAME" > "$(basename "$SHA_PATH")")

echo "==> Done! DMG created at:"
echo "    $DMG_PATH"
ls -lh "$DMG_PATH" "$SHA_PATH"
