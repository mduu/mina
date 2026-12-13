#!/usr/bin/env python3
"""Put iPhone simulator screenshots (iPhone 17, 1206 x 2622) into a drawn iPhone frame, side by side.

    scripts/frame-ios.py <output.png> <screenshot.png>…

Needs Pillow. The frame is drawn, not Apple's artwork: a titanium rim, a black bezel, the side buttons and the
Dynamic Island.
"""

import sys

from PIL import Image, ImageDraw

if len(sys.argv) < 3:
    sys.exit(__doc__)

BEZEL, RIM, SCREEN_RADIUS, PAD, GAP, WIDTH = 42, 10, 170, 14, 70, 2000


def framed(path):
    screen = Image.open(path).convert("RGBA")
    w, h = screen.size
    width, height = w + 2 * (BEZEL + RIM) + 2 * PAD, h + 2 * (BEZEL + RIM)
    phone = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    draw = ImageDraw.Draw(phone)
    button = (88, 88, 94, 255)
    for top, bottom in [(470, 560), (650, 830), (870, 1050)]:  # action button, volume
        draw.rounded_rectangle((PAD - 12, top, PAD + 4, bottom), 6, fill=button)
    for top, bottom in [(720, 980), (1500, 1660)]:  # side button, camera control
        draw.rounded_rectangle((width - PAD - 4, top, width - PAD + 12, bottom), 6, fill=button)
    outer = SCREEN_RADIUS + BEZEL + RIM
    draw.rounded_rectangle((PAD, 0, width - PAD - 1, height - 1), outer, fill=(120, 120, 128, 255))
    draw.rounded_rectangle((PAD + 3, 3, width - PAD - 4, height - 4), outer - 3, fill=(64, 64, 70, 255))
    draw.rounded_rectangle(
        (PAD + RIM, RIM, width - PAD - 1 - RIM, height - 1 - RIM), SCREEN_RADIUS + BEZEL, fill=(6, 6, 8, 255))
    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, w - 1, h - 1), SCREEN_RADIUS, fill=255)
    left, top = PAD + RIM + BEZEL, RIM + BEZEL
    phone.paste(screen, (left, top), mask)
    island = (w // 2 - 188, 40, w // 2 + 188, 152)
    draw.rounded_rectangle(
        (left + island[0], top + island[1], left + island[2], top + island[3]), 56, fill=(0, 0, 0, 255))
    return phone


phones = [framed(path) for path in sys.argv[2:]]
pw, ph = phones[0].size
strip = Image.new("RGBA", (pw * len(phones) + GAP * (len(phones) - 1), ph), (0, 0, 0, 0))
for index, phone in enumerate(phones):
    strip.paste(phone, (index * (pw + GAP), 0), phone)
if strip.width > WIDTH:
    strip = strip.resize((WIDTH, round(ph * WIDTH / strip.width)), Image.LANCZOS)
strip.save(sys.argv[1], optimize=True)
print(sys.argv[1])
