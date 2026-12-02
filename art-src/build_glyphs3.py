# SPDX-License-Identifier: GPL-3.0-or-later
# All-in-One Guide - third glyph sheet (ride step: boat, zeppelin, tram).
# Copyright (C) 2026 All-in-One Guide contributors
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; see the GNU
# General Public License for details: <https://www.gnu.org/licenses/>.
#
# Plain Python 3, deterministic. Run: python -B art-src/build_glyphs3.py
# Writes only AllinOneGuide/media/glyphs3.tga: 256x32, one row of 8 cells of
# 32x32 (cell i: l = i/8, r = (i+1)/8, t = 0, b = 1), like glyphs2.tga.
#   cells 0-2: 32 px step glyphs (white + baked 1 px dark rim, inside the
#              middle 28x28), glyphs.tga style
#   cell 3:    four 16x16 tile symbols (round.tga style, no rim, drawn on
#              tile.base): top left boat, top right zeppelin, bottom left
#              tram, bottom right empty
#   cells 4-7: empty (free for later)
# Coordinates: art-src/MANIFEST.md.
import math, os
from aog_art import MEDIA, Mask, capsule, circle, compose, down, poly, rrect, write_tga
import build_glyphs as BG
import build_round as BR

W, H = 256, 32


def u(v):            # 16 px grid -> unit
    return v / 16.0


def ellipse(cx, cy, rx, ry, n=64):
    return poly([(cx + rx * math.cos(2 * math.pi * k / n), cy + ry * math.sin(2 * math.pi * k / n)) for k in range(n)])


# ------------------------------------------------------------------ symbols (drawn on the 16 px grid, unit coords)
def s_boat(m):       # sailing ship, side view, bow right: main sail on the mast, a jib with a clear gap, hull below
    m.add(poly([(u(1.6), u(9.8)), (u(14.6), u(9.8)), (u(12.4), u(13.1)), (u(3.6), u(13.1))]))
    m.add(rrect(u(7.4), u(1.4), u(8.6), u(9.8), u(0.4)))
    m.add(poly([(u(8.4), u(1.6)), (u(13.6), u(8.6)), (u(8.4), u(8.6))]))
    m.add(poly([(u(6.3), u(3.4)), (u(6.3), u(8.6)), (u(2.4), u(8.6))]))


def s_zeppelin(m):   # airship, side view, nose right: long envelope, swept tail fins, gondola on two struts
    m.add(ellipse(u(9.4), u(5.4), u(5.4), u(2.9)))
    m.add(poly([(u(6.2), u(5.4)), (u(2.4), u(1.1)), (u(0.9), u(1.1)), (u(2.9), u(5.4)), (u(0.9), u(9.7)), (u(2.4), u(9.7))]))
    m.add(capsule((u(8.4), u(7.6)), (u(8.4), u(10.6)), u(0.9)))
    m.add(capsule((u(11.2), u(7.6)), (u(11.2), u(10.6)), u(0.9)))
    m.add(rrect(u(7.2), u(10.2), u(12.4), u(12.8), u(0.8)))


def s_tram(m):       # tram car, front view: wide windscreen, two lamps, legs down to the rail
    m.add(rrect(u(3.0), u(1.6), u(13.0), u(11.4), u(2.2)))
    m.sub(rrect(u(4.6), u(3.4), u(11.4), u(7.2), u(0.8)))
    m.sub(circle(u(5.9), u(9.3), u(1.0)))
    m.sub(circle(u(10.1), u(9.3), u(1.0)))
    m.add(capsule((u(5.4), u(11.0)), (u(4.2), u(13.4)), u(1.3)))
    m.add(capsule((u(10.6), u(11.0)), (u(11.8), u(13.4)), u(1.3)))
    m.add(rrect(u(1.8), u(13.1), u(14.2), u(14.3), u(0.5)))


GLYPH_SCALE = 0.90   # the 32 px glyph is the same drawing made a little smaller, so it and its rim keep the 2 px padding


def glyph32(fn, key):
    m = Mask(BG.N)
    fn(BG.XMask(m, GLYPH_SCALE, 0.5, 0.5))
    cell = down(compose(m, BG.SS, BG.RIM), BG.N, 32)
    if any((min(i, j) < 2 or max(i, j) > 29) and cell[j * 32 + i][3] > 0 for j in range(32) for i in range(32)):
        raise SystemExit("%s touches its 2 px padding" % key)
    return cell


# cell, key, drawing, description (MANIFEST.md)
GLYPHS = [
    (0, "glyph.step.boat", s_boat, "ride by boat: sailing ship"),
    (1, "glyph.step.zeppelin", s_zeppelin, "ride by zeppelin: airship"),
    (2, "glyph.step.tram", s_tram, "ride the tram: tram car, front view"),
]
# cell 3 quadrant (0 TL, 1 TR, 2 BL, 3 BR), key, drawing
TILES = [
    (0, "tile.boat", s_boat),
    (1, "tile.zeppelin", s_zeppelin),
    (2, "tile.tram", s_tram),
]


def build():
    out = [(0, 0, 0, 0)] * (W * H)

    def put(ox, oy, w, px):
        for j in range(w):
            out[(oy + j) * W + ox:(oy + j) * W + ox + w] = px[j * w:(j + 1) * w]

    for cell, key, fn, _ in GLYPHS:
        put(cell * 32, 0, 32, glyph32(fn, key))
    for q, _, fn in TILES:
        put(96 + (q % 2) * 16, (q // 2) * 16, 16, BR.symbol(fn))
    return out


if __name__ == "__main__":
    os.makedirs(MEDIA, exist_ok=True)
    write_tga(os.path.join(MEDIA, "glyphs3.tga"), W, H, build())
    print("glyphs3.tga written (%d glyphs, %d tiles)" % (len(GLYPHS), len(TILES)))
