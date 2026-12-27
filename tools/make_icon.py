"""Zeichnet das Addon-Symbol (Torbogen mit Fallgitter, eine blaue Marke) als TGA 64 px und PNG 400 px."""
from __future__ import annotations

import sys
from pathlib import Path

from PIL import Image, ImageDraw

SURFACE, INK, ACCENT = (22, 23, 26, 255), (236, 235, 230, 255), (64, 208, 255, 255)


def draw(size: int) -> Image.Image:
    n = 1024
    image = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(image)
    d.ellipse((8, 8, n - 8, n - 8), fill=SURFACE)
    left, right, top, bottom, w = 270, 754, 210, 790, 60
    d.arc((left, top, right, top + right - left), 180, 360, fill=INK, width=w)
    middle = top + (right - left) // 2
    d.rectangle((left, middle, left + w, bottom), fill=INK)
    d.rectangle((right - w, middle, right, bottom), fill=INK)
    for x in (432, 552):
        d.rectangle((x, top + 40, x + 40, 690), fill=INK)
    d.rounded_rectangle((left - 60, 540, right + 60, 620), 30, fill=SURFACE)
    d.rounded_rectangle((left - 40, 555, right + 40, 605), 20, fill=ACCENT)
    return image.resize((size, size), Image.Resampling.LANCZOS)


if __name__ == "__main__":
    root = Path(__file__).resolve().parent.parent
    draw(64).save(root / "src" / "Media" / "icon.tga")
    draw(400).save(root / "docs" / "icon-400.png")
    sys.stdout.write("icon.tga, icon-400.png\n")
