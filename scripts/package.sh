#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

CONFIG="${CONFIG:-release}"
OUTPUT_DIR="${OUTPUT_DIR:-$ROOT/outputs}"

CONFIG="$CONFIG" "$ROOT/scripts/build-app.sh" >/dev/null

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' \
    "$ROOT/build/Downlink.app/Contents/Info.plist")"
NAME="Downlink-macOS-$VERSION"
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/downlink-package.XXXXXX")"
DESTINATION="$STAGE/$NAME"

mkdir -p "$DESTINATION"

for ITEM in Sources Tests docs BrowserExtension Support scripts Package.swift README.md .gitignore; do
    if [[ -e "$ROOT/$ITEM" ]]; then
        ditto "$ROOT/$ITEM" "$DESTINATION/$ITEM"
    fi
done
ditto "$ROOT/build/Downlink.app" "$DESTINATION/Downlink.app"

ZIP="$STAGE/$NAME.zip"
ditto -c -k --sequesterRsrc --keepParent "$DESTINATION" "$ZIP"
unzip -tq "$ZIP" >/dev/null

mkdir -p "$OUTPUT_DIR"
cp "$ZIP" "$OUTPUT_DIR/Downlink-macOS-MVP.zip"

echo "package: $OUTPUT_DIR/Downlink-macOS-MVP.zip"
du -sh "$OUTPUT_DIR/Downlink-macOS-MVP.zip"
shasum -a 256 "$OUTPUT_DIR/Downlink-macOS-MVP.zip"
echo "staging: $STAGE"
