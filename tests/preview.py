"""Baut die Oberfläche offline auf und zeichnet je Seite ein PNG (Aufruf: uv run --with pillow python tests/preview.py <Zielordner>)."""
from __future__ import annotations

import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
MEDIA = ROOT / "src" / "Media"
SCALE, MARGIN = 2, 20
FONTS = ("Barlow-Medium.ttf", "Archivo-Black.ttf")
PAGES = ("whispers", "invites", "exceptions", "general", "log", "empty")


def write_widths(path: Path) -> None:
    chars = [chr(c) for c in [*range(32, 127), *range(160, 384), 0x2026] if chr(c) not in '"\\']
    lines = ["return {"]
    for name in FONTS:
        font = ImageFont.truetype(str(MEDIA / name), 1000)
        lines.append(f'["{name}"] = {{' + ",".join(f'["{c}"]={font.getlength(c) / 1000:.4f}' for c in chars) + "},")
    path.write_text("\n".join([*lines, "}"]), encoding="utf-8")


def tint(image: Image.Image, color: list[float]) -> Image.Image:
    bands = image.convert("RGBA").split()
    return Image.merge("RGBA", [band.point(lambda v, f=f: int(v * f)) for band, f in zip(bands, color)])


def render(rows: list[list[str]], target: Path) -> None:
    size = (int(760 + 2 * MARGIN) * SCALE, int(560 + 2 * MARGIN) * SCALE)
    canvas = Image.new("RGBA", size, (70, 82, 70, 255))
    for row in sorted(rows, key=lambda r: (int(r[0]), int(r[1]))):
        left, top, right, bottom = ((float(v) + MARGIN) * SCALE for v in row[3:7])
        color = [float(v) for v in row[7:11]]
        layer = Image.new("RGBA", size, (0, 0, 0, 0))
        if row[2] == "X":
            box = (round(left), round(top), max(round(right), round(left) + 1), max(round(bottom), round(top) + 1))
            if row[11] == "WHITE8x8":
                texture = Image.new("RGBA", (8, 8), (255, 255, 255, 255))
            else:
                texture = Image.open(MEDIA / f"{row[11]}.tga").convert("RGBA")
            u0, u1, v0, v1 = (float(v) for v in row[13].split(","))
            w, h = texture.size
            part = texture.crop((round(u0 * w), round(v0 * h), round(u1 * w), round(v1 * h)))
            part = part.resize((box[2] - box[0], box[3] - box[1]), Image.Resampling.BILINEAR)
            layer.paste(tint(part, color), box[:2])
        else:
            font = ImageFont.truetype(str(MEDIA / (row[11] if row[11] in FONTS else FONTS[0])), round(float(row[12]) * SCALE))
            text, lines = row[15], []
            if row[14] == "1":
                for word in text.split():
                    if lines and font.getlength(f"{lines[-1]} {word}") <= right - left:
                        lines[-1] += f" {word}"
                    else:
                        lines.append(word)
            else:
                while font.getlength(text) > (right - left) * 1.02 + 2 and len(text) > 1:
                    text = text.rstrip("…")[:-1] + "…"
                lines = [text]
            draw = ImageDraw.Draw(layer)
            step = float(row[12]) * 1.2 * SCALE
            for i, line in enumerate(lines):
                x = {"CENTER": (left + right) / 2, "RIGHT": right}.get(row[13], left)
                y = (top + bottom) / 2 if len(lines) == 1 else top + step * (i + 0.5)
                draw.text((x, y), line, font=font, anchor={"CENTER": "mm", "RIGHT": "rm"}.get(row[13], "lm"), fill=tuple(int(c * 255) for c in color))
        canvas.alpha_composite(layer)
    canvas.convert("RGB").save(target)


def main() -> int:
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    widths = out / "widths.lua"
    write_widths(widths)
    failed = False
    for locale in ("deDE", "enUS"):
        for page in PAGES:
            run = subprocess.run(["lua", "tests/preview.lua", locale, page, str(widths)], cwd=ROOT, capture_output=True, encoding="utf-8")
            sys.stdout.write(f"{locale} {page}: Exit {run.returncode} {run.stderr.strip()}\n")
            failed |= run.returncode != 0
            if run.returncode == 0:
                render([line.split("\t") for line in run.stdout.splitlines()], out / f"{locale}-{page}.png")
    return int(failed)


if __name__ == "__main__":
    raise SystemExit(main())
