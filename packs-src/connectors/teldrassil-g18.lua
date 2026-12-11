-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Contains position facts measured on Shortest Path Forever's walking grid (GPL-3.0-or-later), see CREDITS.txt
-- Smart arrow connectors: Teldrassil (uiMapID 1438). Format: packs-src\FORMAT.md, section 8.
-- G18 (round 13; this file: arrow phase 10, 2026-12-07, routes 1-60 and the capitals): every step spot of our routes in this zone that lies under a building's roof or a cave's
-- rock (SPF's ceiling data) gets that building / cave as a room. Its outline follows the building's own covered
-- cells on SPF's grid (8 yd; a cell the street or the open slope also runs through stays out), its door is SPF's
-- own step from the last covered spot (in) to the first open one (out). Own measurement from coordinates (src =
-- "spf"); never another addon's waypoints. All confirmed = false until a tester records them on Forever with
-- /aog rec. Only normal walkable ways: no jumps, no drops that need tricks, nothing out of bounds.
return {
    area = "teldrassil-g18",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        -- normal-start-teldrassil war: a building (21 covered cells)
        { id = "tel-g597-382-in", map = 1438, x = 59.68, y = 38.19, r = 3, kind = "door", inside = "tel-g597-382",
          link = { "tel-g597-382-out" }, src = "spf", confirmed = false },
        { id = "tel-g597-382-out", map = 1438, x = 59.84, y = 38.19, r = 3, kind = "door",
          link = { "tel-g597-382-in" }, src = "spf", confirmed = false },
    },
    rooms = {
        { id = "tel-g597-382", map = 1438, indoor = true, src = "spf", confirmed = false,
          poly = { { 59.60, 39.48 }, { 59.60, 39.24 }, { 59.76, 39.24 }, { 59.76, 39.01 }, { 59.91, 39.01 }, { 59.91, 38.77 }, { 60.07, 38.77 }, { 60.07, 38.54 }, { 59.91, 38.54 }, { 59.91, 38.30 }, { 59.76, 38.30 }, { 59.76, 37.83 }, { 59.45, 37.83 }, { 59.45, 38.07 }, { 59.29, 38.07 }, { 59.29, 38.30 }, { 59.13, 38.30 }, { 59.13, 38.54 }, { 59.29, 38.54 }, { 59.29, 38.77 }, { 59.45, 38.77 }, { 59.45, 39.48 } } },
    },
}
