#!/usr/bin/env python3
"""Draw the MacBit app icon and pack it as a complete .icns.

The mark is drawn, not typed: DejaVu has no U+20BF, so an earlier attempt rendered a
tofu box at every size. Liberation Sans Bold does carry the glyph, and the icon is
built from its outline at high resolution then downsampled, which keeps it crisp at
the 16 pt sizes Finder and Notification Center ask for.

Usage: python3 scripts/make-icon.py [out.icns]
"""

import io
import struct
import sys

from PIL import Image, ImageDraw, ImageFont

ORANGE = (247, 147, 26, 255)
WHITE = (255, 255, 255, 255)
GLYPH_FONT = "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf"
FONT_SIZE = 1024
SUPERSAMPLE = 4

# icns chunk type -> pixel size. The 1x and 2x entries are both needed: without the
# small ones macOS has nothing to draw in a notification banner and falls back to a
# blank placeholder.
CHUNKS = {
    "icp4": 16,
    "icp5": 32,
    "icp6": 64,
    "ic07": 128,
    "ic08": 256,
    "ic09": 512,
    "ic10": 1024,
    "ic11": 32,
    "ic12": 64,
    "ic13": 256,
    "ic14": 512,
}


def rounded_square(size: int) -> Image.Image:
    """The squircle macOS expects, at 4x then downsampled for clean corners."""
    scale = SUPERSAMPLE
    canvas = Image.new("RGBA", (size * scale, size * scale), (0, 0, 0, 0))
    draw = ImageDraw.Draw(canvas)
    radius = int(size * scale * 0.2237)
    draw.rounded_rectangle(
        [(0, 0), (size * scale - 1, size * scale - 1)],
        radius=radius,
        fill=ORANGE,
    )
    return canvas.resize((size, size), Image.LANCZOS)


def glyph(size: int) -> Image.Image:
    """The bitcoin sign alone, on transparency, optically centred."""
    scale = SUPERSAMPLE
    canvas = Image.new("RGBA", (size * scale, size * scale), (0, 0, 0, 0))
    draw = ImageDraw.Draw(canvas)
    font = ImageFont.truetype(GLYPH_FONT, int(size * scale * 0.66))
    text = "\u20bf"

    left, top, right, bottom = draw.textbbox((0, 0), text, font=font)
    width, height = right - left, bottom - top
    x = (size * scale - width) / 2 - left
    y = (size * scale - height) / 2 - top
    draw.text((x, y), text, font=font, fill=WHITE)
    return canvas.resize((size, size), Image.LANCZOS)


def master() -> Image.Image:
    icon = rounded_square(FONT_SIZE)
    icon.alpha_composite(glyph(FONT_SIZE))
    return icon


def png_bytes(image: Image.Image) -> bytes:
    buffer = io.BytesIO()
    image.save(buffer, format="PNG", optimize=True)
    return buffer.getvalue()


def build(path: str) -> None:
    base = master()
    body = b""
    for kind, size in CHUNKS.items():
        payload = png_bytes(base.resize((size, size), Image.LANCZOS))
        body += kind.encode("ascii") + struct.pack(">I", len(payload) + 8) + payload

    with open(path, "wb") as handle:
        handle.write(b"icns" + struct.pack(">I", len(body) + 8) + body)

    print("wrote", path, len(body) + 8, "bytes", len(CHUNKS), "sizes")


if __name__ == "__main__":
    build(sys.argv[1] if len(sys.argv) > 1 else "Support/AppIcon.icns")
