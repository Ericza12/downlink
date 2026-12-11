#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="${APP:-$ROOT/build/Downlink.app}"

if [[ ! -d "$APP" ]]; then
    echo "missing app: $APP" >&2
    exit 1
fi

echo "app: $APP"
lipo -info "$APP/Contents/MacOS/Downlink"
codesign -dv --verbose=2 "$APP" 2>&1 | sed -n '1,18p'

if spctl --assess --type execute --verbose=2 "$APP" 2>&1; then
    echo "gatekeeper: accepted"
else
    echo "gatekeeper: rejected (ad-hoc/local build; public release needs Developer ID + notarization)"
fi

if xcrun stapler validate "$APP" 2>&1; then
    echo "notarization: stapled"
else
    echo "notarization: not stapled"
fi

for TOOL in yt-dlp ffmpeg; do
    if command -v "$TOOL" >/dev/null 2>&1; then
        echo "$TOOL: $(command -v "$TOOL")"
    else
        echo "$TOOL: missing"
    fi
done
