#!/bin/bash
# Cuts a Sparkle-compatible release for DNS Swap.
#
# 1. Runs ./build.sh (which auto-increments the build number in VERSION).
# 1b. If CHANGELOG.md has no entry for this build, drafts one from the commit
#     log since the previous tag (see update-changelog.sh). Review before
#     releasing if you want the notes to read better.
# 2. Packages "DNS Swap.app" into DNS-Swap-<short>.<build>.zip.
# 3. Signs the zip with the private Ed25519 seed (tools/signer) and embeds
#    the signature in appcast.xml as sparkle:edSignature.
# 4. Regenerates appcast.xml with a single entry for the new build.
# 5. Prints the remaining manual steps (commit/push, GitHub release, Pages).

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

echo "==> Signing..."
# Build the minimal EdDSA signer on demand if it is missing (it is gitignored).
SIGNER="tools/signer/sign-update"
if [ ! -x "$SIGNER" ]; then
    ./tools/signer/build.sh
fi

# Private Ed25519 seed. It is intentionally kept outside the repo; override the
# location with DNS_SWAP_SIGNING_KEY if you store it elsewhere. See README
# "Updates & Signing" for details.
SIGNING_KEY_FILE="${DNS_SWAP_SIGNING_KEY:-$HOME/Desktop/Safe Place/DNS Swap Sparkle Private Key/dnsswap-seed.txt}"
if [ ! -f "$SIGNING_KEY_FILE" ]; then
    echo "ERROR: signing key file not found: $SIGNING_KEY_FILE" >&2
    echo "Set DNS_SWAP_SIGNING_KEY to the path of your seed file. See README (Updates & Signing)." >&2
    exit 1
fi

SIGNATURE_LINE="$("$SIGNER" --ed-key-file "$SIGNING_KEY_FILE" "$ZIP")"
ED_SIGNATURE="$(printf '%s' "$SIGNATURE_LINE" | sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p')"
if [ -z "$ED_SIGNATURE" ]; then
    echo "ERROR: could not sign $ZIP" >&2
    exit 1
fi

echo "==> Ensuring CHANGELOG has an entry for ${SHORT_VERSION}.${BUILD}..."
if ! grep -q "^## \[.*${SHORT_VERSION}\.${BUILD}" CHANGELOG.md; then
    ./update-changelog.sh
fi

echo "==> Collecting release notes..."
# Pull this version's section out of CHANGELOG.md (everything between the
# "## [vX.Y.Z](...)" heading and the next "## " heading) and embed it as the
# appcast item's <description>. Sparkle renders that field as Markdown in the
# update prompt's release-notes area. Falls back to a one-line note if the
# changelog has no entry for this build yet.
# Matches the heading with or without a leading "v" (CHANGELOG.md writes
# "[1.0.151]" while git tags are "v1.0.151"). The sparkle:format="markdown"
# attribute tells Sparkle's update prompt to render the description as
# Markdown instead of plain text.
NOTES="$(awk -v ver="${SHORT_VERSION}.${BUILD}" '
    /^## \[/ && index($0, ver) { insec = 1; next }
    insec && /^## / { exit }
    insec { print }
' CHANGELOG.md)"
if [ -z "$NOTES" ]; then
    NOTES="DNS Swap ${SHORT_VERSION}.${BUILD}"
fi
# Escape XML special characters for safe embedding in appcast.xml.
NOTES="$(printf '%s' "$NOTES" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g')"

cat > "$APPCAST" <<XML
<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:sparkle="http://www.andymatuschek.org/xmlns">
  <channel>
    <title>DNS Swap updates</title>
    <link>https://github.com/skottles/DNS-Swap</link>
    <description>Update feed for DNS Swap, a macOS menu bar DNS switcher.</description>
    <item>
      <title>DNS Swap ${SHORT_VERSION}.${BUILD}</title>
      <pubDate>${NOW}</pubDate>
      <guid isPermaLink="false">${TAG}</guid>
      <description sparkle:format="markdown">${NOTES}</description>
      <enclosure
        url="https://github.com/skottles/DNS-Swap/releases/download/${TAG}/${ZIP}"
        length="${SIZE}"
        type="application/zip"
        sparkle:version="${BUILD}"
        sparkle:shortVersionString="${SHORT_VERSION}.${BUILD}"
        sparkle:edSignature="${ED_SIGNATURE}"/>
    </item>
  </channel>
</rss>
XML

echo
echo "Release ${TAG} is ready."
echo "  Zip:        $ZIP (${SIZE} bytes)"
echo "  SHA-256:    ${HASH}"
echo "  Appcast:    $APPCAST rewritten for build ${BUILD} (EdDSA-signed)"
echo
echo "Remaining steps:"
echo "  1. Commit and push:  git add -A && git commit -m 'Release ${TAG}' && git push"
echo "  2. Create a GitHub release tagged '${TAG}' and attach $ZIP."
echo "     (One-time only: enable GitHub Pages — repo Settings → Pages → Source: main.)"
echo "  3. To produce the styled DMG for this release, run (in Terminal): ./make-dmg.sh"
echo "     It builds DNS-Swap-${SHORT_VERSION}.${BUILD}.dmg with the icon layout."
echo
echo "The app checks https://skottles.github.io/DNS-Swap/appcast.xml by default."