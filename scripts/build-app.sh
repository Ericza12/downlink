#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

CONFIG="${CONFIG:-release}"
UNIVERSAL="${UNIVERSAL:-1}"
BUNDLE_ID="${BUNDLE_ID:-com.ericza12.downlink}"
SIGN_IDENTITY="${SIGN_IDENTITY:-}"

swift build -c "$CONFIG" --product Downlink

BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
APP="$ROOT/build/Downlink.app"
mkdir -p "$ROOT/build"

if [[ "$UNIVERSAL" == "1" ]]; then
    swift build -c "$CONFIG" \
        --triple x86_64-apple-macosx13.0 \
        --scratch-path "$ROOT/.build-x86" \
        --product Downlink
    X86_BIN_DIR="$(swift build -c "$CONFIG" \
        --triple x86_64-apple-macosx13.0 \
        --scratch-path "$ROOT/.build-x86" \
        --show-bin-path)"
    BINARY="$ROOT/build/Downlink.universal"
    lipo -create "$BIN_DIR/Downlink" "$X86_BIN_DIR/Downlink" -output "$BINARY"
else
    BINARY="$BIN_DIR/Downlink"
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARY" "$APP/Contents/MacOS/Downlink"
cp "$ROOT/Support/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Support/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleURLTypes:0:CFBundleURLName $BUNDLE_ID" \
    "$APP/Contents/Info.plist"

xattr -cr "$APP" 2>/dev/null || true
if [[ -n "$SIGN_IDENTITY" ]]; then
    codesign --force --deep --options runtime --timestamp \
        --sign "$SIGN_IDENTITY" "$APP"
else
    codesign --force --deep --sign - "$APP"
fi
codesign --verify --deep --strict "$APP"

echo "$APP"
lipo -info "$APP/Contents/MacOS/Downlink"
