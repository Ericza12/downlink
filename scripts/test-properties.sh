#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/downlink-properties.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

CORE_SOURCES=("$ROOT"/Sources/DownlinkCore/Models/*.swift "$ROOT"/Sources/DownlinkCore/Services/*.swift)
swiftc -O "${CORE_SOURCES[@]}" "$ROOT/Tests/InvariantPropertyTests.swift" -o "$TMP_DIR/downlink-invariant-tests"
"$TMP_DIR/downlink-invariant-tests"
node --test "$ROOT/BrowserExtension/chrome/tests/deep-link.test.cjs"
