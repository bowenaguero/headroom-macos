#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Renders Resources/icon/AppIcon.svg into Resources/AppIcon.icns.

Needs cairosvg (pip install cairosvg). The .icns is committed, so building
the app does not need this; run it again after changing the SVG.

An .icns file is the 'icns' magic, the total length, then chunks of an
OSType and a length followed by PNG data, one per size.
"""

import pathlib
import struct

import cairosvg

ROOT = pathlib.Path(__file__).resolve().parent.parent
SVG = ROOT / "Resources/icon/AppIcon.svg"
OUT = ROOT / "Resources/AppIcon.icns"

# OSType -> pixel size. ic11-ic14 are the @2x variants of 16, 32, 128 and 256.
TYPES = [
    (b"icp4", 16), (b"ic11", 32), (b"icp5", 32), (b"ic12", 64),
    (b"ic07", 128), (b"ic13", 256), (b"ic08", 256), (b"ic14", 512),
    (b"ic09", 512), (b"ic10", 1024),
]


def main():
    svg = SVG.read_bytes()
    chunks = b""
    for ostype, size in TYPES:
        png = cairosvg.svg2png(bytestring=svg, output_width=size, output_height=size)
        chunks += ostype + struct.pack(">I", len(png) + 8) + png
    OUT.write_bytes(b"icns" + struct.pack(">I", len(chunks) + 8) + chunks)
    (ROOT / "docs/icon.png").write_bytes(cairosvg.svg2png(bytestring=svg, output_width=256, output_height=256))
    print(f"Wrote {OUT.relative_to(ROOT)} ({OUT.stat().st_size} bytes) and docs/icon.png")


if __name__ == "__main__":
    main()
