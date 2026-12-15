-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Contains position facts measured on Shortest Path Forever's walking grid (GPL-3.0-or-later), see CREDITS.txt
-- Smart arrow connectors: Loch Modan (uiMapID 1432). Format: packs-src\FORMAT.md, section 8.
-- G18 (round 13; this file: arrow phase 10, 2026-12-07, routes 1-60 and the capitals): every step spot of our routes in this zone that lies under a building's roof or a cave's
-- rock (SPF's ceiling data) gets that building / cave as a room. Its outline follows the building's own covered
-- cells on SPF's grid (8 yd; a cell the street or the open slope also runs through stays out), its door is SPF's
-- own step from the last covered spot (in) to the first open one (out). Own measurement from coordinates (src =
-- "spf"); never another addon's waypoints. All confirmed = false until a tester records them on Forever with
-- /aog rec. Only normal walkable ways: no jumps, no drops that need tricks, nothing out of bounds.
return {
    area = "lochmodan",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        -- normal-alliance-1-20 lch-acc-263: a building (26 covered cells)
        { id = "lch-g237-752-in", map = 1432, x = 23.67, y = 75.18, r = 3, kind = "door", inside = "lch-g237-752",
          link = { "lch-g237-752-out" }, src = "spf", confirmed = false },
        { id = "lch-g237-752-out", map = 1432, x = 23.96, y = 75.62, r = 3, kind = "door",
          link = { "lch-g237-752-in" }, src = "spf", confirmed = false },
        -- normal-alliance-1-20 lch-go-thelsamar: a building (6 covered cells)
        -- (routing round 4, 2026-12-13) the doorway opens west AND north (SPF: the door cell z327 steps out onto
        -- 36.66,47.05 z328 and 36.94,46.62 z326): two outside points, the graph takes the one on your side
        { id = "lch-g369-470-in", map = 1432, x = 36.94, y = 47.05, r = 3, kind = "door", inside = "lch-g369-470",
          link = { "lch-g369-470-out", "lch-g369-470-n-out" }, src = "spf", confirmed = false },
        -- (B13 door fix, 2026-12-13) was 36.94,46.62: the walks reached it past the door and hooked back; now SPF's own step out of the door cell the walks reach straight
        { id = "lch-g369-470-out", map = 1432, x = 36.66, y = 47.05, r = 3, kind = "door",
          link = { "lch-g369-470-in" }, src = "spf", confirmed = false },
        { id = "lch-g369-470-n-out", map = 1432, x = 36.94, y = 46.62, r = 3, kind = "door",
          link = { "lch-g369-470-in" }, src = "spf", confirmed = false },
        -- normal-alliance-1-20 lch-acc-385: a building (29 covered cells)
        { id = "lch-g817-635-in", map = 1432, x = 81.68, y = 63.50, r = 3, kind = "door", inside = "lch-g817-635",
          link = { "lch-g817-635-out" }, src = "spf", confirmed = false },
        { id = "lch-g817-635-out", map = 1432, x = 81.68, y = 63.06, r = 3, kind = "door",
          link = { "lch-g817-635-in" }, src = "spf", confirmed = false },
        -- normal-alliance-1-20 lch-ti-1339: a building (27 covered cells)
        { id = "lch-g251-176-in", map = 1432, x = 25.11, y = 17.62, r = 3, kind = "door", inside = "lch-g251-176",
          link = { "lch-g251-176-out" }, src = "spf", confirmed = false },
        { id = "lch-g251-176-out", map = 1432, x = 25.11, y = 17.18, r = 3, kind = "door",
          link = { "lch-g251-176-in" }, src = "spf", confirmed = false },
        -- normal-alliance-40-50 a4r4-acc-2500: a building (9 covered cells)
        { id = "lch-g367-488-in", map = 1432, x = 36.66, y = 48.78, r = 3, kind = "door", inside = "lch-g367-488",
          link = { "lch-g367-488-out" }, src = "spf", confirmed = false },
        { id = "lch-g367-488-out", map = 1432, x = 36.37, y = 49.21, r = 3, kind = "door",
          link = { "lch-g367-488-in" }, src = "spf", confirmed = false },
        -- normal-alliance-1-20 lch-acc-257: a building (30 covered cells)
        { id = "lch-g831-657-in", map = 1432, x = 83.12, y = 65.66, r = 3, kind = "door", inside = "lch-g831-657",
          link = { "lch-g831-657-out" }, src = "spf", confirmed = false },
        { id = "lch-g831-657-out", map = 1432, x = 82.84, y = 65.23, r = 3, kind = "door",
          link = { "lch-g831-657-in" }, src = "spf", confirmed = false },
    },
    rooms = {
        { id = "lch-g237-752", map = 1432, indoor = true, src = "spf", confirmed = false,
          poly = { { 23.81, 75.83 }, { 23.81, 75.40 }, { 24.10, 75.40 }, { 24.10, 74.97 }, { 23.81, 74.97 }, { 23.81, 74.54 }, { 24.10, 74.54 }, { 24.10, 74.10 }, { 23.81, 74.10 }, { 23.81, 73.24 }, { 22.66, 73.24 }, { 22.66, 73.67 }, { 22.37, 73.67 }, { 22.37, 74.97 }, { 22.66, 74.97 }, { 22.66, 75.40 }, { 23.52, 75.40 }, { 23.52, 75.83 } } },
        { id = "lch-g369-470", map = 1432, indoor = true, src = "spf", confirmed = false,
          poly = { { 37.38, 48.13 }, { 37.38, 46.83 }, { 36.80, 46.83 }, { 36.80, 48.13 } } },
        { id = "lch-g817-635", map = 1432, indoor = true, src = "spf", confirmed = false,
          poly = { { 82.40, 64.15 }, { 82.40, 63.71 }, { 82.69, 63.71 }, { 82.69, 63.28 }, { 83.27, 63.28 }, { 83.27, 62.42 }, { 82.40, 62.42 }, { 82.40, 61.55 }, { 82.11, 61.55 }, { 82.11, 61.12 }, { 81.54, 61.12 }, { 81.54, 61.55 }, { 81.25, 61.55 }, { 81.25, 61.98 }, { 81.54, 61.98 }, { 81.54, 62.85 }, { 82.11, 62.85 }, { 82.11, 63.28 }, { 80.96, 63.28 }, { 80.96, 63.71 }, { 81.25, 63.71 }, { 81.25, 64.15 } } },
        { id = "lch-g251-176", map = 1432, indoor = true, src = "spf", confirmed = false,
          poly = { { 24.97, 19.13 }, { 24.97, 18.70 }, { 25.26, 18.70 }, { 25.26, 17.40 }, { 24.97, 17.40 }, { 24.97, 16.97 }, { 24.68, 16.97 }, { 24.68, 16.53 }, { 24.10, 16.53 }, { 24.10, 16.97 }, { 23.81, 16.97 }, { 23.81, 17.40 }, { 23.24, 17.40 }, { 23.24, 17.83 }, { 23.52, 17.83 }, { 23.52, 18.26 }, { 23.81, 18.26 }, { 23.81, 18.70 }, { 24.10, 18.70 }, { 24.10, 19.13 } } },
        { id = "lch-g367-488", map = 1432, indoor = true, src = "spf", confirmed = false,
          poly = { { 37.38, 49.86 }, { 37.38, 48.56 }, { 36.80, 48.56 }, { 36.80, 48.13 }, { 36.22, 48.13 }, { 36.22, 48.56 }, { 36.51, 48.56 }, { 36.51, 49.00 }, { 36.80, 49.00 }, { 36.80, 49.86 } } },
        { id = "lch-g831-657", map = 1432, indoor = true, src = "spf", confirmed = false,
          poly = { { 83.56, 66.31 }, { 83.56, 65.88 }, { 83.85, 65.88 }, { 83.85, 65.01 }, { 83.56, 65.01 }, { 83.56, 64.58 }, { 83.85, 64.58 }, { 83.85, 64.15 }, { 83.56, 64.15 }, { 83.56, 63.71 }, { 83.85, 63.71 }, { 83.85, 63.28 }, { 83.56, 63.28 }, { 83.56, 62.85 }, { 83.27, 62.85 }, { 83.27, 63.28 }, { 82.98, 63.28 }, { 82.98, 63.71 }, { 82.11, 63.71 }, { 82.11, 64.58 }, { 81.83, 64.58 }, { 81.83, 65.88 }, { 82.11, 65.88 }, { 82.11, 65.01 }, { 82.98, 65.01 }, { 82.98, 65.88 }, { 83.27, 65.88 }, { 83.27, 66.31 } } },
    },
}
