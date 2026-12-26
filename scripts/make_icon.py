#!/usr/bin/env python3
"""Generate Resources/AppIcon.icns for TokenPlanBar (requires Pillow + iconutil)."""

import math
import shutil
import subprocess
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / "Resources"
SIZE = 1024


def gradient(size: int) -> Image.Image:
    y = np.linspace(0.0, 1.0, size)[:, None]
    x = np.linspace(0.0, 1.0, size)[None, :]
    top = np.array([56, 189, 248], dtype=np.float64)
    bottom = np.array([37, 99, 235], dtype=np.float64)
    violet = np.array([67, 56, 202], dtype=np.float64)
    arr = top[None, None, :] * (1 - y[..., None]) + bottom[None, None, :] * y[..., None]
    arr = arr * (1 - 0.35 * x[..., None]) + violet[None, None, :] * (0.35 * x[..., None])
    return Image.fromarray(arr.round().astype(np.uint8), "RGB").convert("RGBA")


def make_icon() -> Image.Image:
    scale = 2
    s = SIZE * scale
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    mask = Image.new("L", (s, s), 0)
    margin = int(s * 0.045)
    radius = int(s * 0.225)
    ImageDraw.Draw(mask).rounded_rectangle([margin, margin, s - margin, s - margin], radius=radius, fill=255)
    img.paste(gradient(s), (0, 0), mask)

    cx, cy = s * 0.5, s * 0.54
    r = s * 0.255
    width = int(s * 0.085)
    bbox = [cx - r, cy - r, cx + r, cy + r]
    start, end = 140, 400
    progress_end = start + (end - start) * 0.72

    # Gauge track (semi-transparent white) composited properly.
    track = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    td = ImageDraw.Draw(track)
    td.arc(bbox, start=start, end=end, fill=(255, 255, 255, 80), width=width)
    for angle in (start, end):
        rad = math.radians(angle)
        px, py = cx + r * math.cos(rad), cy + r * math.sin(rad)
        td.ellipse([px - width / 2, py - width / 2, px + width / 2, py + width / 2], fill=(255, 255, 255, 80))
    img.alpha_composite(track)

    # Filled gauge (solid white).
    fill = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    fd = ImageDraw.Draw(fill)
    fd.arc(bbox, start=start, end=progress_end, fill=(255, 255, 255, 255), width=width)
    for angle in (start, progress_end):
        rad = math.radians(angle)
        px, py = cx + r * math.cos(rad), cy + r * math.sin(rad)
        fd.ellipse([px - width / 2, py - width / 2, px + width / 2, py + width / 2], fill=(255, 255, 255, 255))
    img.alpha_composite(fill)

    # Center "TP" label.
    font = ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial Bold.ttf", int(s * 0.195))
    text = "TP"
    text_layer = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    text_draw = ImageDraw.Draw(text_layer)
    left, top_, right, bottom_ = text_draw.textbbox((0, 0), text, font=font)
    tw, th = right - left, bottom_ - top_
    text_draw.text((cx - tw / 2 - left, cy - th / 2 - top_), text, font=font, fill=(255, 255, 255, 255))
    img.alpha_composite(text_layer)

    return img.resize((SIZE, SIZE), Image.LANCZOS)


def main() -> None:
    img = make_icon()
    RES.mkdir(exist_ok=True)
    img.save(RES / "AppIcon-1024.png")
    tmp = Path(tempfile.mkdtemp(prefix="TokenPlanBar-icon-"))
    iconset = tmp / "AppIcon.iconset"
    iconset.mkdir()
    specs = [
        ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
        ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
    ]
    for name, px in specs:
        img.resize((px, px), Image.LANCZOS).save(iconset / name)
    subprocess.run(["iconutil", "-c", "icns", str(iconset), "-o", str(RES / "AppIcon.icns")], check=True)
    shutil.rmtree(tmp, ignore_errors=True)
    print("Wrote", RES / "AppIcon.icns")


if __name__ == "__main__":
    main()
