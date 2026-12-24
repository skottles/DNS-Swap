#!/bin/bash
# Cuts a Sparkle-compatible release for DNS Swap.
#
# 1. Runs ./build.sh (which auto-increments the build number in VERSION).
# 2. Packages "DNS Swap.app" into DNS-Swap-<short>.<build>.zip.
# 3. Regenerates appcast.xml with a single entry for the new build.
# 4. Prints the remaining manual steps (commit/push, GitHub release, Pages).

set -e
cd "$(dirname "$0")"

echo "==> Building..."
./build.sh

SHORT_VERSION="$(sed -n '1p' VERSION)"
BUILD="$(sed -n '2p' VERSION)"
TAG="v${SHORT_VERSION}.${BUILD}"
ZIP="DNS-Swap-${SHORT_VERSION}.${BUILD}.zip"
APPCAST="appcast.xml"

echo "==> Packaging..."
rm -f "$ZIP"
zip -q -r "$ZIP" "DNS Swap.app"
SIZE="$(stat -f%z "$ZIP")"
HASH="$(shasum -a 256 "$ZIP" | cut -d' ' -f1)"
NOW="$(date -u +'%a, %d %b %Y %H:%M:%S GMT')"

cat > "$APPCAST" <<XML
<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:sparkle="http://www.andymatuschek.org/xmlns">
  <channel>
    <title>DNS Swap updates</title>
    <link>https://github.com/skottles/DNS-Swap</link>
    <description>Update feed for DNS Swap, a macOS menu bar DNS switcher.</description>
    <item>
      <title>DNS Swap ${SHORT_VERSION} (${BUILD})</title>
      <pubDate>${NOW}</pubDate>
      <guid isPermaLink="false">${TAG}</guid>
      <description>DNS Swap ${SHORT_VERSION} (build ${BUILD})</description>
      <enclosure
        url="https://github.com/skottles/DNS-Swap/releases/download/${TAG}/${ZIP}"
        length="${SIZE}"
        type="application/zip"
        sparkle:version="${SHORT_VERSION}.${BUILD}"
        sparkle:shortVersionString="${SHORT_VERSION}"/>
    </item>
  </channel>
</rss>
XML

echo
echo "Release ${TAG} is ready."
echo "  Zip:        $ZIP (${SIZE} bytes)"
echo "  SHA-256:    ${HASH}"
echo "  Appcast:    $APPCAST rewritten for build ${BUILD}"
echo
echo "Remaining steps:"
echo "  1. Commit and push:  git add -A && git commit -m 'Release ${TAG}' && git push"
echo "  2. Create a GitHub release tagged '${TAG}' and attach $ZIP."
echo "     (One-time only: enable GitHub Pages — repo Settings → Pages → Source: main.)"
echo
echo "The app checks https://skottles.github.io/DNS-Swap/appcast.xml by default."