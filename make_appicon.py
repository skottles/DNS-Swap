#!/usr/bin/env python3
"""Regenerates assets/AppIcon.icns from a 1024x1024 source PNG.

Usage: python3 make_appicon.py <source-1024px.png> [output.icns]

Why this script exists (hard-won knowledge):
- `iconutil` is broken on this macOS install ("Invalid Iconset" for any iconset).
- Hand-written icns files that include the legacy `icp*` fourcc slots are
  REJECTED by icon services: Finder shows a generic placeholder app icon even
  though QuickLook/Preview render the file fine. The working reference icns
  (Apple's own, and sips output) never contain `icp*` slots.
- The .icns total-length field must cover the whole file ("icns" magic + this
  field + all chunks); a too-small value is silently tolerated by QuickLook but
  rejected by icon services.

Only stdlib + `sips` (for resizing) are used, so it runs on any Mac with Xcode
CLI tools installed.
"""
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

# Slot set verified to be accepted by icon services on this macOS build.
SLOTS = [("ic04", 16), ("ic07", 128), ("ic11", 64), ("ic13", 256),
         ("ic09", 512), ("ic10", 1024)]


def main() -> int:
    if len(sys.argv) < 2:
        print("usage: make_appicon.py <source-1024px.png> [output.icns]", file=sys.stderr)
        return 2
    src = Path(sys.argv[1])
    out = Path(sys.argv[2]) if len(sys.argv) > 2 else Path(__file__).parent / "assets" / "AppIcon.icns"

    chunks = b""
    with tempfile.TemporaryDirectory() as tmp:
        for fourcc, size in SLOTS:
            resized = Path(tmp) / f"{fourcc}.png"
            subprocess.run(["sips", "-z", str(size), str(size), str(src), "--out", str(resized)],
                           check=True, capture_output=True)
            png = resized.read_bytes()
            chunks += fourcc.encode() + struct.pack(">I", len(png) + 8) + png

    total = 8 + len(chunks)
    out.write_bytes(b"icns" + struct.pack(">I", total) + chunks)
    print(f"wrote {out} ({total} bytes, slots: {[s[0] for s in SLOTS]})")
    return 0


if __name__ == "__main__":
    sys.exit(main())