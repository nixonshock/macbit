#!/usr/bin/env python3
"""Draw the MacBit app icon and pack it as a complete .icns.

Two constraints shape this:

* OPSEC - no bitcoin sign, no Bitcoin orange. The icon shows in the menu bar, in
  Login Items and on every notification banner, and an orange B there announces what
  the app watches to anyone glancing at the screen. A monogram says nothing.
* It has to survive 16 px. A "MB" at maximum contrast on a deep gradient still reads
  at 64 px; a two-tone or abstract mark turns to mush.

The look is a macOS-style squircle: deep indigo-to-near-black gradient, a soft light
bloom in the upper left, a hairline rim, and the letters lifted by a blurred shadow.

Usage: python3 scripts/make-icon.py [out.icns]
"""

import io
import struct
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

TILE = (30, 34, 51, 255)      # deep navy - neutral, not crypto-coded
GLOSS = 16
LETTER = (248, 249, 252, 255)
FONT = "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf"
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


def vertical_gradient(size: int, top, bottom) -> Image.Image:
    strip = Image.new("RGBA", (1, size))
    for y in range(size):
        t = y / max(1, size - 1)
        strip.putpixel(
            (0, y),
            tuple(int(top[i] * (1 - t) + bottom[i] * t) for i in range(3)) + (255,),
        )
    return strip.resize((size, size))


def draw_centered(canvas: Image.Image, text: str, font, fill, dy: int = 0) -> None:
    draw = ImageDraw.Draw(canvas)
    left, top, right, bottom = draw.textbbox((0, 0), text, font=font)
    x = (canvas.width - (right - left)) / 2 - left
    y = (canvas.height - (bottom - top)) / 2 - top + dy
    draw.text((x, y), text, font=font, fill=fill)


def master() -> Image.Image:
    size = MASTER * SUPERSAMPLE
    mask = rounded_mask(size)

    icon = Image.new("RGBA", (size, size), TILE)

    # A wide soft highlight across the upper half: the only lighting on the tile.
    # Enough to read as a surface, not enough to look like a 2010 gradient button.
    gloss = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    ImageDraw.Draw(gloss).ellipse(
        [(-size * 0.3, -size * 0.75), (size * 1.3, size * 0.38)],
        fill=(255, 255, 255, GLOSS),
    )
    gloss = gloss.filter(ImageFilter.GaussianBlur(size * 0.06))
    icon = Image.alpha_composite(icon, Image.composite(gloss, Image.new("RGBA", (size, size), (0, 0, 0, 0)), mask))

    # Monogram with optical tracking. No drop shadow: at 40 px a shadow reads as
    # blur, and modern macOS marks are flat.
    draw = ImageDraw.Draw(icon)
    font = ImageFont.truetype(FONT, int(size * 0.40))
    text = "MB"
    widths = [draw.textlength(char, font=font) for char in text]
    tracking = size * 0.015
    total = sum(widths) + tracking * (len(text) - 1)
    box = font.getbbox(text)
    x = (size - total) / 2
    y = (size - (box[3] - box[1])) / 2 - box[1]
    letters = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    pen = ImageDraw.Draw(letters)
    for char, width in zip(text, widths):
        pen.text((x, y), char, font=font, fill=LETTER)
        x += width + tracking
    icon = Image.alpha_composite(icon, Image.composite(letters, Image.new("RGBA", (size, size), (0, 0, 0, 0)), mask))

    # Hairline rim, inside the shape, the way macOS draws a lit edge.
    rim = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    ImageDraw.Draw(rim).rounded_rectangle(
        [(size * 0.007, size * 0.007), (size * 0.993, size * 0.993)],
        radius=int(size * 0.2237),
        outline=(255, 255, 255, 40),
        width=max(2, size // 256),
    )
    icon = Image.alpha_composite(icon, Image.composite(rim, Image.new("RGBA", (size, size), (0, 0, 0, 0)), mask))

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
