#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

PORT="${PORT:-18766}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/downlink-smoke.XXXXXX")"
SERVER_PID=""

cleanup() {
    if [[ -n "$SERVER_PID" ]]; then
        kill "$SERVER_PID" 2>/dev/null || true
    fi
    rm -rf "$TMP"
}
trap cleanup EXIT

mkdir -p "$TMP/serve" "$TMP/out"

ffmpeg -hide_banner -loglevel error -y \
    -f lavfi -i testsrc2=size=640x360:rate=30 \
    -f lavfi -i sine=frequency=440:sample_rate=44100 \
    -t 3 \
    -c:v libx264 -pix_fmt yuv420p -preset ultrafast \
    -c:a aac -shortest \
    "$TMP/serve/sample.mp4"

python3 -m http.server "$PORT" \
    --bind 127.0.0.1 \
    --directory "$TMP/serve" \
    >"$TMP/http.log" 2>&1 &
SERVER_PID=$!

for _ in {1..30}; do
    if curl -fsS "http://127.0.0.1:$PORT/sample.mp4" -o /dev/null; then
        break
    fi
    sleep 0.2
done

echo "-- resolve --"
swift run downlink-cli resolve "http://127.0.0.1:$PORT/sample.mp4"

echo "-- download video --"
swift run downlink-cli download \
    "http://127.0.0.1:$PORT/sample.mp4" \
    best \
    "$TMP/out"

echo "-- download mp3 --"
swift run downlink-cli download \
    "http://127.0.0.1:$PORT/sample.mp4" \
    audioMP3 \
    "$TMP/out"

echo "-- download m4a --"
swift run downlink-cli download \
    "http://127.0.0.1:$PORT/sample.mp4" \
    audioM4A \
    "$TMP/out"

echo "-- output --"
find "$TMP/out" -maxdepth 1 -type f -print -exec ls -lh {} \;

if ! find "$TMP/out" -maxdepth 1 -type f -name '*.mp4' | grep -q .; then
    echo "missing mp4 output" >&2
    exit 1
fi

if ! find "$TMP/out" -maxdepth 1 -type f -name '*.mp3' | grep -q .; then
    echo "missing mp3 output" >&2
    exit 1
fi

if ! find "$TMP/out" -maxdepth 1 -type f -name '*.m4a' | grep -q .; then
    echo "missing m4a output" >&2
    exit 1
fi

echo "smoke-test-ok"
