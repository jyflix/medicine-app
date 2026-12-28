"""Draws the app icon for iOS and Android 7, and the splash images for iOS.

Run from the repository root after changing the shapes or colours below:

    pip install pillow
    python3 tool/icons.py

The icon of Android 8 and newer, and the splash of every Android, are the vector drawables in
android/app/src/main/res/drawable. So change the shapes there too, and the colours in
values/colors.xml.
"""

import json
import math
from pathlib import Path

from PIL import Image, ImageDraw

GREEN = (0x08, 0x7F, 0x5B)
BUTTER = (0xFF, 0xD4, 0x5E)
WHITE = (0xFF, 0xFF, 0xFF)

# Must match Boot.markSize and the capsule proportions in lib/app/boot.dart, so the
# start-up animation picks up exactly where the system splash stops.
SPLASH_MARK = 116
SPLASH_ASPECT = 2.3

ANDROID = Path("android/app/src/main/res")
IOS = Path("ios/Runner/Assets.xcassets")
SMOOTH = 4


def capsule(size, length, thick, left, right, tilt=0.0):
    """A two-colour capsule in the middle of a transparent square."""
    # Drawn on a larger square, so a tilted capsule is not cut off before it turns.
    canvas = size * 2
    big = canvas * SMOOTH
    image = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    mid, half, reach = big / 2, thick * SMOOTH / 2, length * SMOOTH / 2
    box = (mid - reach, mid - half, mid + reach, mid + half)
    ImageDraw.Draw(image).rounded_rectangle(box, radius=half, fill=left)
    cover = Image.new("L", (big, big), 0)
    ImageDraw.Draw(cover).rectangle((mid, 0, big, big), fill=255)
    other = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    ImageDraw.Draw(other).rounded_rectangle(box, radius=half, fill=right)
    image.paste(other, (0, 0), cover)
    if tilt:
        image = image.rotate(tilt, resample=Image.BICUBIC)
    margin = (canvas - size) // 2
    return image.resize((canvas, canvas), Image.LANCZOS).crop(
        (margin, margin, margin + size, margin + size)
    )


def icon(size):
    """The doors, shut: two colours meeting in the middle, and the capsule across them."""
    image = Image.new("RGB", (size, size), GREEN)
    edge = size / 2
    draw = ImageDraw.Draw(image)
    draw.rectangle((math.ceil(edge), 0, size, size), fill=BUTTER)
    if size % 2:
        blend = tuple((a + b) // 2 for a, b in zip(GREEN, BUTTER))
        draw.line((size // 2, 0, size // 2, size), fill=blend)
    mark = capsule(size, size * 0.62, size * 0.27, BUTTER, GREEN)
    image.paste(mark, (0, 0), mark)
    return image


def rounded(size):
    """For Android 7, which does not cut icons to shape itself."""
    inset = round(size * 0.04)
    inner = size - inset * 2
    shape = Image.new("L", (inner * SMOOTH, inner * SMOOTH), 0)
    ImageDraw.Draw(shape).rounded_rectangle(
        (0, 0, inner * SMOOTH - 1, inner * SMOOTH - 1), radius=inner * SMOOTH * 0.24, fill=255
    )
    image = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    image.paste(icon(inner), (inset, inset), shape.resize((inner, inner), Image.LANCZOS))
    return image


def splash(scale):
    thick = SPLASH_MARK / ((SPLASH_ASPECT - 1) * math.sqrt(0.5) + 1)
    size = SPLASH_MARK * scale
    return capsule(size, thick * SPLASH_ASPECT * scale, thick * scale, BUTTER, WHITE, tilt=45)


def main():
    for density, size in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
        rounded(size).save(ANDROID / f"mipmap-{density}/ic_launcher.png", optimize=True)

    icons = IOS / "AppIcon.appiconset"
    for entry in json.loads((icons / "Contents.json").read_text())["images"]:
        points, scale = float(entry["size"].split("x")[0]), int(entry["scale"][0])
        icon(round(points * scale)).save(icons / entry["filename"], optimize=True)

    for scale, suffix in {1: "", 2: "@2x", 3: "@3x"}.items():
        splash(scale).save(IOS / f"LaunchImage.imageset/LaunchImage{suffix}.png", optimize=True)


if __name__ == "__main__":
    main()
