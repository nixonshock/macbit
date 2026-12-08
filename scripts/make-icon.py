#!/usr/bin/env python3
"""Draw the MacBit app icon and pack it as a complete .icns.

The mark is a rabbit head - two tall ears and a round face - in white on a deep navy
tile, with the eyes and nose cut out of the silhouette in the tile colour.

Two constraints shape it:

* OPSEC. The icon shows in the menu bar, in Login Items and on every notification
  banner. No bitcoin sign, no bitcoin orange: a rabbit says nothing about what the
  app watches.
* It has to survive 16 px. A single silhouette with two hard cut-outs still reads at
  32 px; thin strokes, gradients inside the glyph and two-tone letters do not.

Usage: python3 scripts/make-icon.py [out.icns]
"""

import io
import struct
import sys

from PIL import Image, ImageDraw, ImageFilter

TILE = (30, 34, 51, 255)          # deep navy - neutral, not crypto-coded
RABBIT = (252, 253, 255, 255)
GLOSS = 16
MASTER = 512
SUPERSAMPLE = 2

# Both the 1x and 2x entries are needed: without the small ones macOS has nothing to
# draw in a notification banner and falls back to a blank placeholder.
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


def rounded_mask(size: int) -> Image.Image:
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [(0, 0), (size - 1, size - 1)], radius=int(size * 0.2237), fill=255
    )
    return mask


def rabbit_layer(size: int, colour=TILE) -> Image.Image:
    """Rabbit head as a silhouette, with eyes and nose punched in `colour`."""
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))

    # Ears: two rounded lozenges, splayed outwards so the gap between them reads as
    # a head notch rather than a single blob.
    ear_w, ear_h = int(size * 0.135), int(size * 0.46)
    for angle, offset in ((-14, -size * 0.115), (14, size * 0.115)):
        ear = Image.new("RGBA", (ear_w, ear_h), (0, 0, 0, 0))
        ImageDraw.Draw(ear).ellipse([(0, 0), (ear_w - 1, ear_h - 1)], fill=RABBIT)
        ear = ear.rotate(angle, expand=True, resample=Image.BICUBIC)
        layer.alpha_composite(
            ear,
            (
                int(size * 0.5 - ear.width / 2 + offset),
                int(size * 0.5 - ear.height / 2 - size * 0.085),
            ),
        )

    head_radius = int(size * 0.215)
    ImageDraw.Draw(layer).ellipse(
        [
            (size * 0.5 - head_radius, size * 0.56 - head_radius),
            (size * 0.5 + head_radius, size * 0.56 + head_radius),
        ],
        fill=RABBIT,
    )

    # Face cut-outs, in the tile colour so they read as holes rather than paint.
    draw = ImageDraw.Draw(layer)
    eye = size * 0.019
    for dx in (-0.075, 0.075):
        cx, cy = size * (0.5 + dx), size * 0.545
        draw.ellipse([(cx - eye, cy - eye), (cx + eye, cy + eye)], fill=colour)
    draw.polygon(
        [
            (size * 0.5 - size * 0.020, size * 0.615),
            (size * 0.5 + size * 0.020, size * 0.615),
            (size * 0.5, size * 0.645),
        ],
        fill=colour,
    )
    return layer


def master() -> Image.Image:
    size = MASTER * SUPERSAMPLE
    mask = rounded_mask(size)

    icon = Image.new("RGBA", (size, size), TILE)

    gloss = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    ImageDraw.Draw(gloss).ellipse(
        [(-size * 0.3, -size * 0.75), (size * 1.3, size * 0.38)],
        fill=(255, 255, 255, GLOSS),
    )
    gloss = gloss.filter(ImageFilter.GaussianBlur(size * 0.06))
    icon = Image.alpha_composite(
        icon, Image.composite(gloss, Image.new("RGBA", (size, size), (0, 0, 0, 0)), mask)
    )

    icon = Image.alpha_composite(
        icon, Image.composite(rabbit_layer(size), Image.new("RGBA", (size, size), (0, 0, 0, 0)), mask)
    )

    rim = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    ImageDraw.Draw(rim).rounded_rectangle(
        [(size * 0.007, size * 0.007), (size * 0.993, size * 0.993)],
        radius=int(size * 0.2237),
        outline=(255, 255, 255, 40),
        width=max(2, size // 256),
    )
    icon = Image.alpha_composite(
        icon, Image.composite(rim, Image.new("RGBA", (size, size), (0, 0, 0, 0)), mask)
    )

    return icon.resize((MASTER, MASTER), Image.LANCZOS)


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
