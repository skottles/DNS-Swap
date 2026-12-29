#!/bin/bash
# Builds "DNS Swap.app" from DNSSwapApp.swift using swiftc (no Xcode project needed).
# Ad-hoc codesigns the bundle so macOS will run it locally.

set -e
cd "$(dirname "$0")"

# Versioning: line 1 of VERSION is the base version (bump manually when a new
# feature ships); line 2 is the build number, which this script auto-increments
# on every build. Never edit the build number by hand. The build is folded into
# the app's version string — CFBundleShortVersionString becomes "<base>.<build>"
# (e.g. "1.0.144") — so Finder, the Settings panes, and Sparkle all agree.
#
# When you bump the base version (e.g. 1.0 -> 2.0 for a new feature), do NOT
# touch line 2. The build counter only ever climbs, so a 2.0 release might
# ship as "2.0.152" (build 152). Sparkle compares the build number, not the
# version string, so it must never go backwards — a lower build than what's
# installed will be treated as a downgrade and updates will be silently skipped.
SHORT_VERSION="$(sed -n '1p' VERSION)"
BUILD="$(sed -n '2p' VERSION)"

# Sparkle EdDSA public key (base64). Every build embeds it as SUPublicEDKey so
# Sparkle can verify signed updates. The matching private seed is kept out of
# this repo — see README "Updates & Signing" for where it lives.
SPARKLE_PUBLIC_KEY_FILE="sparkle-public-key.txt"
SPARKLE_PUBLIC_KEY="$(sed -n '1p' "$SPARKLE_PUBLIC_KEY_FILE" 2>/dev/null | tr -d '[:space:]')"
if [ -z "$SPARKLE_PUBLIC_KEY" ]; then
    echo "ERROR: $SPARKLE_PUBLIC_KEY_FILE is missing or empty." >&2
    echo "It must contain the base64 Ed25519 public key, e.g.:" >&2
    echo "  echo 'x9TjFseZ...' > $SPARKLE_PUBLIC_KEY_FILE" >&2
    echo "See README (Updates & Signing) for details." >&2
    exit 1
fi
[ -n "$SHORT_VERSION" ] || SHORT_VERSION="1.0"
[ -n "$BUILD" ] || BUILD=0
BUILD=$((BUILD + 1))
printf '%s\n%s\n' "$SHORT_VERSION" "$BUILD" > VERSION

echo "Version: ${SHORT_VERSION} (build ${BUILD})"

ARCH="$(uname -m)"
TARGET="${ARCH}-apple-macos13.0"
APP="DNS Swap.app"

echo "Building for ${ARCH} (target: ${TARGET})..."

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# icon-template.png is a black-on-transparent template mask; macOS recolors
# it per menu bar appearance. App icon artwork: Iconoir DNS glyph (see README).
# sidebar-*.png are white-on-transparent Iconoir glyphs for the Settings pane.
cp assets/icon-template.png assets/AppIcon.icns \
   assets/sidebar-general.png assets/sidebar-manage.png assets/sidebar-about.png \
   "$APP/Contents/Resources/"

# Onboarding step screenshots, flattened into Resources with an onboard- prefix.
for f in assets/onboarding/*.png; do
    cp "$f" "$APP/Contents/Resources/onboard-$(basename "$f")"
done

# Localization: en/es .lproj folders with Localizable.strings. SwiftUI views
# reference semantic keys via Text(LocalizedStringKey("key")); AppKit-side
# strings (window titles, interpolated errors) use NSLocalizedString.
# A missing key falls back to the key itself, so keep both files in sync.
# NOTE: Bundle only recognizes <lang>.lproj directories directly under
# Contents/Resources/ — they must NOT be nested inside another folder.
# Adding a language = drop in a new locales/<lang>.lproj/Localizable.strings;
# this picks it up automatically.
for lproj in locales/*.lproj; do
    cp -R "$lproj" "$APP/Contents/Resources/"
done

# --- Sparkle update framework -------------------------------------------------
# Pinned prebuilt universal binary from Sparkle's SPM distribution. Cached in
# .sparkle-cache (gitignored) so repeat builds work offline; delete the cache
# folder to force a re-fetch. See README → Updates.
SPARKLE_VERSION="2.11.0"
SPARKLE_ZIP_URL="https://github.com/sparkle-project/Sparkle/releases/download/${SPARKLE_VERSION}/Sparkle-for-Swift-Package-Manager.zip"
SPARKLE_CACHE=".sparkle-cache"
SPARKLE_FW="$SPARKLE_CACHE/Sparkle.framework"

if [ ! -x "$SPARKLE_FW/Versions/B/Sparkle" ] || [ "$(cat "$SPARKLE_CACHE/VERSION" 2>/dev/null)" != "$SPARKLE_VERSION" ]; then
    echo "Fetching Sparkle ${SPARKLE_VERSION} (cached in $SPARKLE_CACHE)..."
    mkdir -p "$SPARKLE_CACHE"
    curl -sSL --fail -o "$SPARKLE_CACHE/sparkle.zip" "$SPARKLE_ZIP_URL"
    rm -rf "$SPARKLE_CACHE/extract"
    unzip -q "$SPARKLE_CACHE/sparkle.zip" "Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework/*" -d "$SPARKLE_CACHE/extract"
    mv "$SPARKLE_CACHE/extract/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$SPARKLE_FW"
    rm -rf "$SPARKLE_CACHE/extract" "$SPARKLE_CACHE/sparkle.zip"
    echo "$SPARKLE_VERSION" > "$SPARKLE_CACHE/VERSION"
fi

# Compile against the framework; @loader_path/../Frameworks lets the app find
# it inside Contents/Frameworks at runtime.
xcrun swiftc -O -parse-as-library -target "$TARGET" DNSSwapApp.swift -o "$APP/Contents/MacOS/DNSSwap" \
    -F "$SPARKLE_CACHE" -framework Sparkle \
    -Xlinker -rpath -Xlinker @loader_path/../Frameworks

# Embed the framework (cp -R preserves the Versions symlinks).
mkdir -p "$APP/Contents/Frameworks"
cp -R "$SPARKLE_FW" "$APP/Contents/Frameworks/"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key><string>en</string>
	<key>CFBundleExecutable</key><string>DNSSwap</string>
	<key>CFBundleIconFile</key><string>AppIcon</string>
	<key>CFBundleIconName</key><string>AppIcon</string>
	<key>CFBundleIdentifier</key><string>com.skottles.dnsswap</string>
	<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
	<key>CFBundleName</key><string>DNS Swap</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleShortVersionString</key><string>${SHORT_VERSION}.${BUILD}</string>
	<key>CFBundleVersion</key><string>${BUILD}</string>
	<key>LSMinimumSystemVersion</key><string>13.0</string>
	<key>LSUIElement</key><true/>
	<key>SUPublicEDKey</key><string>${SPARKLE_PUBLIC_KEY}</string>
	<key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
echo "Built: $PWD/$APP (v${SHORT_VERSION} build ${BUILD})"
echo "Run it with:  open \"$APP\""