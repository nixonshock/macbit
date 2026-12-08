#!/usr/bin/env python3
"""Draw the MacBit app icon and pack it as a complete .icns.

Deliberately carries no Bitcoin mark and no Bitcoin orange: the icon sits in the menu
bar, in login items and on every notification banner, where an orange B announces what
the app is about to anyone glancing at the screen. A graphite tile with an "MB"
monogram is unremarkable at a glance and still legible at 40 px.

Usage: python3 scripts/make-icon.py [out.icns]
"""

import io
import struct
import sys

from PIL import Image, ImageDraw, ImageFont

TOP = (58, 60, 66, 255)      # graphite, slightly lifted
BOTTOM = (24, 25, 28, 255)   # near-black
WHITE = (242, 243, 245, 255)
GLYPH_FONT = "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf"
MASTER = 1024
SUPERSAMPLE = 4

# icns chunk type -> pixel size. Both the 1x and 2x entries are needed: without the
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


def tile(size: int) -> Image.Image:
    """Rounded square with a soft vertical gradient, drawn at 4x then downsampled."""
    scale = SUPERSAMPLE
    canvas = Image.new("RGBA", (size * scale, size * scale), (0, 0, 0, 0))
    gradient = Image.new("RGBA", (1, size * scale))
    for y in range(size * scale):
        t = y / max(1, size * scale - 1)
        gradient.putpixel(
            (0, y),
            tuple(int(TOP[i] * (1 - t) + BOTTOM[i] * t) for i in range(3)) + (255,),
        )
    gradient = gradient.resize((size * scale, size * scale))

    mask = Image.new("L", (size * scale, size * scale), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [(0, 0), (size * scale - 1, size * scale - 1)],
        radius=int(size * scale * 0.2237),
        fill=255,
    )
    canvas.paste(gradient, (0, 0), mask)
    return canvas.resize((size, size), Image.LANCZOS)


def monogram(size: int) -> Image.Image:
    """'MB', optically centred. No currency symbol, no orange."""
    scale = SUPERSAMPLE
    canvas = Image.new("RGBA", (size * scale, size * scale), (0, 0, 0, 0))
    draw = ImageDraw.Draw(canvas)
    font = ImageFont.truetype(GLYPH_FONT, int(size * scale * 0.42))
    text = "MB"

    left, top, right, bottom = draw.textbbox((0, 0), text, font=font)
    width, height = right - left, bottom - top
    # Letter-spacing is negative by nature in a monogram; the bbox already accounts
    # for both glyphs, so only centring is needed here.
    x = (size * scale - width) / 2 - left
    y = (size * scale - height) / 2 - top
    draw.text((x, y), text, font=font, fill=WHITE)
    return canvas.resize((size, size), Image.LANCZOS)


def master() -> Image.Image:
    icon = tile(MASTER)
    icon.alpha_composite(monogram(MASTER))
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
