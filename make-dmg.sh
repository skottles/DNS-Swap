#!/bin/bash
#
# make-dmg.sh — produce a styled DNS Swap DMG.
#
# Usage:
#   ./make-dmg.sh              # uses base.build from VERSION (e.g. 1.0.145)
#   ./make-dmg.sh 1.0.145      # explicit version
#
# NOTE: run this from Terminal. The styling is applied by create-dmg via
# Finder AppleScript, which needs Finder automation permissions — it will
# fail with "Not authorized to send Apple events to Finder (-1743)" if run
# from a context that lacks them.

set -e
cd "$(dirname "$0")"

APP="DNS Swap.app"
DMG_BASE="DNS-Swap"

# Resolve version: explicit argument wins, otherwise read VERSION (base.build)
if [ -n "$1" ]; then
  VERSION="$1"
else
  SHORT_VERSION="$(sed -n '1p' VERSION)"
  BUILD="$(sed -n '2p' VERSION)"
  VERSION="${SHORT_VERSION}.${BUILD}"
fi

DMG="${DMG_BASE}-${VERSION}.dmg"

if [ ! -d "$APP" ]; then
  echo "ERROR: '$APP' not found. Run ./build.sh first to build the app." >&2
  exit 1
fi

if ! command -v create-dmg >/dev/null 2>&1; then
  echo "ERROR: create-dmg not found. Install it with: brew install create-dmg" >&2
  exit 1
fi

echo "==> Creating styled DMG: $DMG"
rm -f "$DMG"

create-dmg \
  --volname "DNS Swap" \
  --window-pos 200 120 \
  --window-size 600 400 \
  --icon-size 100 \
  --icon "$APP" 175 190 \
  --hide-extension "$APP" \
  --app-drop-link 425 190 \
  --no-internet-enable \
  "$DMG" \
  "$APP"

echo
echo "==> Done: $DMG"
echo "    Open it and drag 'DNS Swap.app' into Applications to install."