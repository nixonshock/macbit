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

from PIL import Image, ImageDraw, ImageFilter, ImageFont

TILE = (30, 34, 51, 255)          # deep navy - neutral, not crypto-coded
RABBIT = (252, 253, 255, 255)
FONT_PATH = "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf"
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


def rabbit_layer(size: int, colour=TILE, label: str = "bit") -> Image.Image:
    """Rabbit head as a flat silhouette."""
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))

    # Ears: two rounded lozenges, splayed outwards so the gap between them reads as
    # a head notch rather than a single blob.
    ear_w, ear_h = int(size * 0.120), int(size * 0.54)
    for angle, offset in ((-18, -size * 0.140), (18, size * 0.140)):
        ear = Image.new("RGBA", (ear_w, ear_h), (0, 0, 0, 0))
        ImageDraw.Draw(ear).ellipse([(0, 0), (ear_w - 1, ear_h - 1)], fill=RABBIT)
        ear = ear.rotate(angle, expand=True, resample=Image.BICUBIC)
        layer.alpha_composite(
            ear,
            (
                int(size * 0.5 - ear.width / 2 + offset),
                int(size * 0.5 - ear.height / 2 - size * 0.100),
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

    # "bit" cut out of the head. At 128 px and above it names the app; below that it
    # closes up into part of the silhouette, which is the point - a mark that degrades
    # into a clean shape rather than into mush.
    if label:
        draw = ImageDraw.Draw(layer)
        font = ImageFont.truetype(FONT_PATH, int(size * 0.115))
        box = font.getbbox(label)
        draw.text(
            (size * 0.5 - (box[2] - box[0]) / 2 - box[0], size * 0.60 - (box[3] - box[1]) / 2 - box[1]),
            label,
            font=font,
            fill=colour,
        )
    return layer


def master(label: str = "bit") -> Image.Image:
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
        icon, Image.composite(rabbit_layer(size, label=label), Image.new("RGBA", (size, size), (0, 0, 0, 0)), mask)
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
    # Optical sizing: the wordmark only exists where it can be read. Below 256 px it
    # collapses into a dark smudge on the face, so those chunks get the plain
    # silhouette instead.
    detailed = master("bit")
    plain = master("")

    body = b""
    for kind, size in CHUNKS.items():
        base = detailed if size >= 256 else plain
        payload = png_bytes(base.resize((size, size), Image.LANCZOS))
        body += kind.encode("ascii") + struct.pack(">I", len(payload) + 8) + payload

    with open(path, "wb") as handle:
        handle.write(b"icns" + struct.pack(">I", len(body) + 8) + body)

    print("wrote", path, len(body) + 8, "bytes", len(CHUNKS), "sizes")


if __name__ == "__main__":
    build(sys.argv[1] if len(sys.argv) > 1 else "Support/AppIcon.icns")
