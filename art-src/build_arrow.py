# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 gettic
# The guide's arrow: a solid arrow lying flat, seen from behind and a little above. Our own drawing, made here in code.
# Writes AllinOneGuide/GGA/Arrow.tga (1024x1024). Run from the repository root: python -B art-src/build_arrow.py
# Needs Pillow (the other scripts here don't).
#
# 10 x 12 cells of 100x84 from the top left. Cells 0-59: the arrow in greys, tinted in the game, turned clockwise from
# straight ahead (0) to straight back (59). Cells 60-119: the light on its top in white, laid over cells 0-59, untinted.
# Turned to the left is the same cell mirrored, so the light comes straight from the front.
# AllinOneGuide/GGA/Display.lua has the same numbers.
import math, os
from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "AllinOneGuide", "GGA", "Arrow.tga")
COLUMNS, CELL_W, CELL_H, STEPS = 10, 100, 84, 60
SS = 6                      # drawn this many times larger
W, H = CELL_W * SS, CELL_H * SS
UNIT = 46.0 * SS            # pixels for 1.0 of the shape
THICK, TILT = 0.20, math.radians(52)
SHAPE = [(0, .83), (.62, .07), (.27, .07), (.27, -.77), (-.27, -.77), (-.27, .07), (-.62, .07)]
TOP = [(0, .73), (.48, .10), (.21, .10), (.21, -.73), (-.21, -.73), (-.21, .10), (-.48, .10)]


def frame(angle):
    sin, cos = math.sin(-angle), math.cos(-angle)

    def at(p, z):
        x, y = p[0] * cos - p[1] * sin, p[0] * sin + p[1] * cos
        up = y * math.sin(TILT) + z * math.cos(TILT)
        far = 1 / (1 + .16 * (y * math.cos(TILT) - z * math.sin(TILT)))
        return W / 2 + x * far * UNIT, H / 2 - up * far * UNIT

    body = Image.new("L", (W, H))
    solid = Image.new("L", (W, H))
    d, s = ImageDraw.Draw(body), ImageDraw.Draw(solid)
    sides = []
    for i, a in enumerate(SHAPE):
        b = SHAPE[(i + 1) % len(SHAPE)]
        # the way out of this side (the shape goes round clockwise)
        ox, oy = -(b[1] - a[1]), b[0] - a[0]
        size = math.hypot(ox, oy)
        rx, ry = (ox * cos - oy * sin) / size, (ox * sin + oy * cos) / size
        if ry < .02:
            depth = (a[0] + b[0]) * sin + (a[1] + b[1]) * cos
            sides.append((depth, [at(a, -THICK / 2), at(b, -THICK / 2), at(b, THICK / 2), at(a, THICK / 2)], .34 - .16 * ry))
    for _, points, grey in sorted(sides, key=lambda f: -f[0]):
        d.polygon(points, fill=int(255 * grey))
        s.polygon(points, fill=255)
    d.polygon([at(p, THICK / 2) for p in SHAPE], fill=int(255 * .62))
    s.polygon([at(p, THICK / 2) for p in SHAPE], fill=255)
    inner = Image.new("L", (W, H))
    ImageDraw.Draw(inner).polygon([at(p, THICK / 2) for p in TOP], fill=255)
    body.paste(255, (0, 0), inner)
    # a dark rim and a soft shadow, so it shows on snow as well as at night
    rim = solid.filter(ImageFilter.MaxFilter(2 * SS + 5)).filter(ImageFilter.GaussianBlur(2))
    shadow = solid.filter(ImageFilter.MaxFilter(2 * SS + 1)).filter(ImageFilter.GaussianBlur(2 * SS)).point(lambda v: int(v * .55))
    alpha = ImageChops.lighter(rim, shadow)
    light = ImageChops.multiply(inner, Image.linear_gradient("L").resize((W, H)).point(lambda v: int((255 - v) * .55)))
    small = (CELL_W, CELL_H)
    return [im.resize(small, Image.BOX) for im in (body, alpha, light)]


def build():
    sheet = Image.new("RGBA", (1024, 1024))
    for k in range(STEPS):
        body, alpha, light = frame(math.pi * k / (STEPS - 1))
        white = Image.new("L", body.size, 255)
        # (straight alpha: the greys are not darkened by the empty pixels beside them)
        for cell, im in ((k, Image.merge("RGBA", (body, body, body, alpha))),
                         (k + STEPS, Image.merge("RGBA", (white, white, white, light)))):
            box = im.getchannel("A").getbbox()
            assert box and box[0] > 0 and box[1] > 0 and box[2] < CELL_W and box[3] < CELL_H, (cell, box)
            sheet.paste(im, (cell % COLUMNS * CELL_W, cell // COLUMNS * CELL_H))
    return sheet


if __name__ == "__main__":
    im = build().transpose(Image.FLIP_TOP_BOTTOM)
    r, g, b, a = im.split()
    head = bytes([0, 0, 2] + [0] * 9 + [0, 4, 0, 4, 32, 8])     # 32-bit BGRA, from the bottom left
    with open(OUT, "wb") as f:
        f.write(head + Image.merge("RGBA", (b, g, r, a)).tobytes())
    print("Arrow.tga written")
