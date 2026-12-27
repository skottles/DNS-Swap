#!/bin/bash
# Builds tools/signer/sign-update: a minimal Ed25519 signer for Sparkle
# appcasts. It compiles the vendored ed25519 C sources and the Swift tool,
# then links them into a single binary.
#
# The binary is gitignored (like the a11y helper) and is rebuilt on demand by
# release.sh if it is missing.

set -e
cd "$(dirname "$0")"

OUT="sign-update"
BUILD_DIR="build"

echo "==> Building sign-update..."

rm -rf "$BUILD_DIR"
rm -f "$OUT"
mkdir -p "$BUILD_DIR"

# Compile the vendored ed25519 C sources into object files.
for c_file in ed25519/*.c; do
    obj_name="$(basename "$c_file" .c).o"
    xcrun clang -O2 -std=c11 -Wall -Ied25519 -c "$c_file" -o "$BUILD_DIR/$obj_name"
done

# Compile the Swift tool with the C headers exposed via the bridging header,
# and link against the ed25519 object files.
xcrun swiftc -O main.swift \
    -o "$OUT" \
    -import-objc-header Bridging-Header.h \
    "$BUILD_DIR"/*.o

chmod +x "$OUT"
echo "Built: $PWD/$OUT"
echo
echo "Usage:"
echo "  ./$OUT --ed-key-file <seed-file> <update-file>"
echo "  ./$OUT --verify --ed-key-file <seed-file> <update-file> <base64-signature>"