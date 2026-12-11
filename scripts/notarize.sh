#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

: "${DEVELOPER_ID_APPLICATION:?Set DEVELOPER_ID_APPLICATION to a Developer ID Application certificate}"
: "${BUNDLE_ID:?Set BUNDLE_ID to your real reverse-DNS identifier}"
: "${APPLE_ID:?Set APPLE_ID to the Apple ID used for notarization}"
: "${APP_SPECIFIC_PASSWORD:?Set APP_SPECIFIC_PASSWORD to an app-specific password}"
: "${TEAM_ID:?Set TEAM_ID to your Apple Developer Team ID}"

SIGN_IDENTITY="$DEVELOPER_ID_APPLICATION" \
BUNDLE_ID="$BUNDLE_ID" \
UNIVERSAL=1 \
CONFIG=release \
"$ROOT/scripts/build-app.sh"

APP="$ROOT/build/Downlink.app"
ZIP="$ROOT/build/Downlink-notarize.zip"

rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

xcrun notarytool submit "$ZIP" \
    --apple-id "$APPLE_ID" \
    --team-id "$TEAM_ID" \
    --password "$APP_SPECIFIC_PASSWORD" \
    --wait

xcrun stapler staple "$APP"
spctl --assess --type execute --verbose=2 "$APP"

echo "notarized: $APP"
