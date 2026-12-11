-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Contains position facts measured on Shortest Path Forever's walking grid (GPL-3.0-or-later), see CREDITS.txt
-- Smart arrow connectors: Moonglade (uiMapID 1450). Format: packs-src\FORMAT.md, section 8.
-- G18 (round 13; this file: arrow phase 10, 2026-12-07, routes 1-60 and the capitals): every step spot of our routes in this zone that lies under a building's roof or a cave's
-- rock (SPF's ceiling data) gets that building / cave as a room. Its outline follows the building's own covered
-- cells on SPF's grid (8 yd; a cell the street or the open slope also runs through stays out), its door is SPF's
-- own step from the last covered spot (in) to the first open one (out). Own measurement from coordinates (src =
-- "spf"); never another addon's waypoints. All confirmed = false until a tester records them on Forever with
-- /aog rec. Only normal walkable ways: no jumps, no drops that need tricks, nothing out of bounds.
return {
    area = "moonglade",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        -- normal-alliance-20-30 dar2-ti-98393: a building (21 covered cells)
        { id = "mg-g569-307-in", map = 1450, x = 56.89, y = 30.66, r = 3, kind = "door", inside = "mg-g569-307",
          link = { "mg-g569-307-out" }, src = "spf", confirmed = false },
        { id = "mg-g569-307-out", map = 1450, x = 56.54, y = 31.17, r = 3, kind = "door",
          link = { "mg-g569-307-in" }, src = "spf", confirmed = false },
        -- normal-alliance-50-60 a5r6-go-mg: a building (2 covered cells)
        { id = "mg-g517-451-in", map = 1450, x = 51.72, y = 45.13, r = 3, kind = "door", inside = "mg-g517-451",
          link = { "mg-g517-451-out" }, src = "spf", confirmed = false },
        { id = "mg-g517-451-out", map = 1450, x = 51.72, y = 45.65, r = 3, kind = "door",
          link = { "mg-g517-451-in" }, src = "spf", confirmed = false },
        -- normal-alliance-50-60 a5r7-ti-6844: a building (20 covered cells)
        { id = "mg-g452-363-in", map = 1450, x = 45.17, y = 36.34, r = 3, kind = "door", inside = "mg-g452-363",
          link = { "mg-g452-363-out" }, src = "spf", confirmed = false },
        { id = "mg-g452-363-out", map = 1450, x = 45.51, y = 35.82, r = 3, kind = "door",
          link = { "mg-g452-363-in" }, src = "spf", confirmed = false },
    },
    rooms = {
        { id = "mg-g569-307", map = 1450, indoor = true, src = "spf", confirmed = false,
          poly = { { 56.37, 31.43 }, { 56.37, 30.91 }, { 57.06, 30.91 }, { 57.06, 30.40 }, { 57.40, 30.40 }, { 57.40, 29.36 }, { 57.06, 29.36 }, { 57.06, 28.33 }, { 56.37, 28.33 }, { 56.37, 28.85 }, { 55.68, 28.85 }, { 55.68, 29.88 }, { 56.03, 29.88 }, { 56.03, 30.40 }, { 55.68, 30.40 }, { 55.68, 31.43 } } },
        { id = "mg-g517-451", map = 1450, indoor = true, src = "spf", confirmed = false,
          poly = { { 51.89, 45.39 }, { 51.89, 44.87 }, { 51.20, 44.87 }, { 51.20, 45.39 } } },
        { id = "mg-g452-363", map = 1450, indoor = true, src = "spf", confirmed = false,
          poly = { { 45.34, 38.67 }, { 45.34, 35.57 }, { 43.27, 35.57 }, { 43.27, 36.08 }, { 44.30, 36.08 }, { 44.30, 38.15 }, { 44.65, 38.15 }, { 44.65, 38.67 } } },
    },
}
