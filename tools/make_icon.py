#!/usr/bin/env python3
"""Generate the Mm Code app icon (original artwork, drawn with PIL).

Design: dark teal rounded square, white "</>" code glyphs, and a small
amber cursor dot. Outputs Android mipmap PNGs, the macOS AppIcon set,
and a multi-size Windows .ico.

Run from anywhere:  python3 tools/make_icon.py
Requires: Pillow, DejaVuSans-Bold.ttf.
"""

from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

APP_ROOT = Path(__file__).resolve().parent.parent
FONT_PATH = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"

TEAL_DARK = (7, 59, 64, 255)      # deep teal background
TEAL_LIGHT = (13, 92, 99, 255)    # subtle vertical gradient end
WHITE = (255, 255, 255, 255)
AMBER = (245, 166, 35, 255)

MASTER = 1024


def draw_master(size=MASTER):
    """Draw the icon at `size` px (supersampled shapes, no resampling)."""
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    # Vertical teal gradient, clipped to a rounded square.
    gradient = Image.new("RGBA", (size, size))
    gdraw = ImageDraw.Draw(gradient)
    for y in range(size):
        t = y / max(size - 1, 1)
        color = tuple(
            round(TEAL_DARK[i] + (TEAL_LIGHT[i] - TEAL_DARK[i]) * t)
            for i in range(3)
        ) + (255,)
        gdraw.line([(0, y), (size, y)], fill=color)
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [0, 0, size - 1, size - 1], radius=round(size * 0.22), fill=255
    )
    img.paste(gradient, (0, 0), mask)

    draw = ImageDraw.Draw(img)
    # "</>" glyphs, centered slightly above middle to leave room for the dot.
    font = ImageFont.truetype(FONT_PATH, round(size * 0.42))
    text = "</>"
    bbox = draw.textbbox((0, 0), text, font=font)
    tw, th = bbox[2] - bbox[0], bbox[3] - bbox[1]
    x = (size - tw) / 2 - bbox[0]
    y = (size - th) / 2 - bbox[1] - size * 0.06
    draw.text((x, y), text, font=font, fill=WHITE)

    # Amber cursor dot under the glyphs.
    r = size * 0.045
    cx, cy = size / 2, size * 0.80
    draw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=AMBER)
    return img


def save_png(master, dest, size):
    dest.parent.mkdir(parents=True, exist_ok=True)
    master.resize((size, size), Image.LANCZOS).save(dest, "PNG")
    print(f"  {dest.relative_to(APP_ROOT)} ({size}x{size})")


def main():
    master = draw_master()

    print("Android mipmaps:")
    for folder, size in [
        ("mipmap-mdpi", 48),
        ("mipmap-hdpi", 72),
        ("mipmap-xhdpi", 96),
        ("mipmap-xxhdpi", 144),
        ("mipmap-xxxhdpi", 192),
    ]:
        save_png(
            master,
            APP_ROOT / "android/app/src/main/res" / folder / "ic_launcher.png",
            size,
        )

    print("macOS AppIcon set:")
    iconset = APP_ROOT / "macos/Runner/Assets.xcassets/AppIcon.appiconset"
    for size in (16, 32, 64, 128, 256, 512, 1024):
        save_png(master, iconset / f"app_icon_{size}.png", size)

    print("Windows icon:")
    ico = APP_ROOT / "windows/runner/resources/app_icon.ico"
    ico.parent.mkdir(parents=True, exist_ok=True)
    master.save(
        ico,
        format="ICO",
        sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64),
               (128, 128), (256, 256)],
    )
    print(f"  {ico.relative_to(APP_ROOT)} (multi-size ICO)")


if __name__ == "__main__":
    main()
