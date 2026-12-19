#!/bin/bash
# Builds "DNS Swap.app" from DNSSwapApp.swift using swiftc (no Xcode project needed).
# Ad-hoc codesigns the bundle so macOS will run it locally.

set -e
cd "$(dirname "$0")"

# Versioning: line 1 of VERSION is the short version (bump manually when a new
# feature ships); line 2 is the build number, which this script auto-increments
# on every build. Never edit the build number by hand.
SHORT_VERSION="$(sed -n '1p' VERSION)"
BUILD="$(sed -n '2p' VERSION)"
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

xcrun swiftc -O -parse-as-library -target "$TARGET" DNSSwapApp.swift -o "$APP/Contents/MacOS/DNSSwap"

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
	<key>CFBundleShortVersionString</key><string>${SHORT_VERSION}</string>
	<key>CFBundleVersion</key><string>${BUILD}</string>
	<key>LSMinimumSystemVersion</key><string>13.0</string>
	<key>LSUIElement</key><true/>
	<key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
echo "Built: $PWD/$APP (v${SHORT_VERSION} build ${BUILD})"
echo "Run it with:  open \"$APP\""