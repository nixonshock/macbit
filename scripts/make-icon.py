#!/usr/bin/env python3
"""Draw the MacRabbit app icon and pack it as a complete .icns.

The mark is a rabbit head - two tall ears and a round face with the eyes and nose cut
out of it - on a rounded tile.

Two constraints shape it:

* OPSEC. The icon shows in the menu bar, in Login Items and on every notification
  banner. No bitcoin sign, no bitcoin-orange-and-white-B combination: a rabbit says
  nothing about what the app watches.
* It has to survive 16 px. A single silhouette with two hard cut-outs still reads at
  32 px; thin strokes, gradients inside the glyph and lettering do not. The "bit" that
  used to be etched into the face is gone for exactly that reason: it was a smudge
  below 128 px and a stain on the face at 256.

Usage:
    python3 scripts/make-icon.py [out.icns] [orange|black]
    python3 scripts/make-icon.py --preview /tmp/preview.png
"""

import io
import struct
import sys

from PIL import Image, ImageDraw, ImageFilter

MASTER = 512
SUPERSAMPLE = 2
GLOSS = 18

# Two palettes, both without a letterform. "orange" is the loud one; "black" keeps the
# tile quiet and lets the rabbit carry the colour.
VARIANTS = {
    "orange": {"tile": (226, 110, 26, 255), "rabbit": (255, 255, 255, 255)},
    "black": {"tile": (13, 13, 16, 255), "rabbit": (238, 120, 30, 255)},
}
DEFAULT_VARIANT = "orange"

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


def rabbit_layer(size: int, rabbit, tile, face: bool = True) -> Image.Image:
    """Rabbit head as a flat silhouette, eyes and nose cut back to the tile colour.

    `face=False` is the optical-size variant for 16 and 32 px, where three cut-outs
    collapse into a smudge and take the silhouette down with them.
    """
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))

    # Ears: two rounded lozenges, splayed outwards so the gap between them reads as a
    # head notch rather than a single blob.
    ear_w, ear_h = int(size * 0.120), int(size * 0.54)
    for angle, offset in ((-18, -size * 0.140), (18, size * 0.140)):
        ear = Image.new("RGBA", (ear_w, ear_h), (0, 0, 0, 0))
        ImageDraw.Draw(ear).ellipse([(0, 0), (ear_w - 1, ear_h - 1)], fill=rabbit)
        ear = ear.rotate(angle, expand=True, resample=Image.BICUBIC)
        layer.alpha_composite(
            ear,
            (
                int(size * 0.5 - ear.width / 2 + offset),
                int(size * 0.5 - ear.height / 2 - size * 0.100),
            ),
        )

    head_radius = int(size * 0.215)
    # `pen`, not `face`: that name is the boolean parameter, and shadowing it made the
    # optical-size flag silently do nothing.
    pen = ImageDraw.Draw(layer)
    pen.ellipse(
        [
            (size * 0.5 - head_radius, size * 0.56 - head_radius),
            (size * 0.5 + head_radius, size * 0.56 + head_radius),
        ],
        fill=rabbit,
    )

    if not face:
        return layer

    # Eyes and nose in the tile colour, not a lighter tint: at 32 px a low-contrast cut
    # disappears and the face reads as a blob. Two dots plus a small snout is the least
    # that still says "animal" at menu-bar size.
    eye_r = size * 0.030
    for offset in (-size * 0.072, size * 0.072):
        pen.ellipse(
            [
                (size * 0.5 + offset - eye_r, size * 0.545 - eye_r),
                (size * 0.5 + offset + eye_r, size * 0.545 + eye_r),
            ],
            fill=tile,
        )
    nose_w, nose_h = size * 0.034, size * 0.026
    pen.ellipse(
        [
            (size * 0.5 - nose_w, size * 0.625 - nose_h),
            (size * 0.5 + nose_w, size * 0.625 + nose_h),
        ],
        fill=tile,
    )
    return layer


def master(variant: str = DEFAULT_VARIANT, face: bool = True) -> Image.Image:
    colours = VARIANTS[variant]
    tile, rabbit = colours["tile"], colours["rabbit"]

    size = MASTER * SUPERSAMPLE
    mask = rounded_mask(size)
    icon = Image.new("RGBA", (size, size), tile)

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
        icon,
        Image.composite(
            rabbit_layer(size, rabbit, tile, face=face),
            Image.new("RGBA", (size, size), (0, 0, 0, 0)),
            mask,
        ),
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


def build(path: str, variant: str = DEFAULT_VARIANT) -> None:
    # Silhouette only, at every size. Eyes and nose were tried and dropped: at 32 and 16
    # they collapsed into a smudge, and above that a face on a menu-bar icon reads as a
    # mascot rather than a status. One shape, one colour pair, no interior detail.
    art = master(variant, face=False)
    body = b""
    for kind, size in CHUNKS.items():
        payload = png_bytes(art.resize((size, size), Image.LANCZOS))
        body += kind.encode("ascii") + struct.pack(">I", len(payload) + 8) + payload

    with open(path, "wb") as handle:
        handle.write(b"icns" + struct.pack(">I", len(body) + 8) + body)

    print("wrote", path, len(body) + 8, "bytes", len(CHUNKS), "sizes", variant)


def preview(path: str) -> None:
    """Both palettes at five sizes on one sheet, for choosing without a Mac."""
    sizes = [256, 128, 64, 32, 16]
    pad, gap, label_h = 20, 18, 26
    width = pad * 2 + sum(sizes) + gap * (len(sizes) - 1)
    row_h = 256 + label_h
    height = pad * 2 + row_h * len(VARIANTS)
    sheet = Image.new("RGBA", (width, height), (246, 246, 248, 255))
    draw = ImageDraw.Draw(sheet)
    y = pad
    for variant in VARIANTS:
        art = master(variant)
        x = pad
        for size in sizes:
            sheet.alpha_composite(
                art.resize((size, size), Image.LANCZOS), (x, y + (256 - size) // 2)
            )
            x += size + gap
        draw.text((pad, y + 256 + 4), variant, fill=(90, 90, 95, 255))
        y += row_h
    sheet.save(path)
    print("wrote", path, sheet.size)


if __name__ == "__main__":
    args = [a for a in sys.argv[1:]]
    if args and args[0] == "--preview":
        preview(args[1] if len(args) > 1 else "/tmp/icon-preview.png")
    else:
        out = args[0] if args else "Support/AppIcon.icns"
        variant = args[1] if len(args) > 1 else DEFAULT_VARIANT
        build(out, variant)
