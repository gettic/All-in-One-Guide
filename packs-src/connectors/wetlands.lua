-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Contains position facts measured on Shortest Path Forever's walking grid (GPL-3.0-or-later), see CREDITS.txt
-- Smart arrow connectors: Wetlands (uiMapID 1437). Format: packs-src\FORMAT.md, section 8.
-- G18 (round 13; this file: arrow phase 10, 2026-12-07, routes 1-60 and the capitals): every step spot of our routes in this zone that lies under a building's roof or a cave's
-- rock (SPF's ceiling data) gets that building / cave as a room. Its outline follows the building's own covered
-- cells on SPF's grid (8 yd; a cell the street or the open slope also runs through stays out), its door is SPF's
-- own step from the last covered spot (in) to the first open one (out). Own measurement from coordinates (src =
-- "spf"); never another addon's waypoints. All confirmed = false until a tester records them on Forever with
-- /aog rec. Only normal walkable ways: no jumps, no drops that need tricks, nothing out of bounds.
return {
    area = "wetlands",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        -- normal-alliance-20-30 wet2-acc-470: a building (8 covered cells)
        { id = "wet-g118-577-in", map = 1437, x = 11.84, y = 57.67, r = 3, kind = "door", inside = "wet-g118-577",
          link = { "wet-g118-577-out" }, src = "spf", confirmed = false },
        -- (B13 door fix, 2026-12-13) was 11.65,57.96: the walks reached it past the door and hooked back; now SPF's own step out of the door cell the walks reach straight
        { id = "wet-g118-577-out", map = 1437, x = 11.65, y = 57.67, r = 3, kind = "door",
          link = { "wet-g118-577-in" }, src = "spf", confirmed = false },
        -- normal-alliance-20-30 wet2-acc-279: a building (6 covered cells)
        { id = "wet-g82-588-in", map = 1437, x = 8.18, y = 58.82, r = 3, kind = "door", inside = "wet-g82-588",
          link = { "wet-g82-588-out" }, src = "spf", confirmed = false },
        { id = "wet-g82-588-out", map = 1437, x = 7.99, y = 58.53, r = 3, kind = "door",
          link = { "wet-g82-588-in" }, src = "spf", confirmed = false },
        -- normal-alliance-20-30 wet2-obj-98282: a building (36 covered cells)
        { id = "wet-g527-629-in", map = 1437, x = 52.65, y = 62.87, r = 3, kind = "door", inside = "wet-g527-629",
          link = { "wet-g527-629-out" }, src = "spf", confirmed = false },
        { id = "wet-g527-629-out", map = 1437, x = 52.65, y = 63.16, r = 3, kind = "door",
          link = { "wet-g527-629-in" }, src = "spf", confirmed = false },
        -- normal-alliance-20-30 w4-obj-289: a building (16 covered cells)
        { id = "wet-g134-302-in", map = 1437, x = 13.38, y = 30.23, r = 3, kind = "door", inside = "wet-g134-302",
          link = { "wet-g134-302-out" }, src = "spf", confirmed = false },
        { id = "wet-g134-302-out", map = 1437, x = 13.57, y = 29.94, r = 3, kind = "door",
          link = { "wet-g134-302-in" }, src = "spf", confirmed = false },
        -- normal-alliance-30-40 dm3-acc-87491: a building (20 covered cells)
        { id = "wet-g461-169-in", map = 1437, x = 46.11, y = 16.94, r = 3, kind = "door", inside = "wet-g461-169",
          link = { "wet-g461-169-out" }, src = "spf", confirmed = false },
        -- (B13 door fix, 2026-12-13) was 45.91,17.23: the walks reached it past the door and hooked back; now SPF's own step out of the door cell the walks reach straight
        { id = "wet-g461-169-out", map = 1437, x = 46.30, y = 16.94, r = 3, kind = "door",
          link = { "wet-g461-169-in" }, src = "spf", confirmed = false },
        -- normal-alliance-30-40 dm3-ti-631: a building (12 covered cells)
        { id = "wet-g511-80-in", map = 1437, x = 51.11, y = 7.99, r = 3, kind = "door", inside = "wet-g511-80",
          link = { "wet-g511-80-out" }, src = "spf", confirmed = false },
        { id = "wet-g511-80-out", map = 1437, x = 51.30, y = 7.70, r = 3, kind = "door",
          link = { "wet-g511-80-in" }, src = "spf", confirmed = false },
    },
    rooms = {
        { id = "wet-g118-577", map = 1437, indoor = true, src = "spf", confirmed = false,
          poly = { { 12.13, 58.97 }, { 12.13, 57.81 }, { 11.94, 57.81 }, { 11.94, 57.52 }, { 11.74, 57.52 }, { 11.74, 58.10 }, { 11.94, 58.10 }, { 11.94, 58.39 }, { 11.74, 58.39 }, { 11.74, 58.97 } } },
        { id = "wet-g82-588", map = 1437, indoor = true, src = "spf", confirmed = false,
          poly = { { 8.66, 59.83 }, { 8.66, 59.26 }, { 8.47, 59.26 }, { 8.47, 58.68 }, { 8.09, 58.68 }, { 8.09, 58.97 }, { 8.28, 58.97 }, { 8.28, 59.54 }, { 8.47, 59.54 }, { 8.47, 59.83 } } },
        { id = "wet-g527-629", map = 1437, indoor = true, src = "spf", confirmed = false,
          poly = { { 52.56, 63.59 }, { 52.56, 63.01 }, { 52.94, 63.01 }, { 52.94, 62.43 }, { 52.56, 62.43 }, { 52.56, 62.14 }, { 51.98, 62.14 }, { 51.98, 61.57 }, { 51.59, 61.57 }, { 51.59, 61.86 }, { 51.40, 61.86 }, { 51.40, 63.59 }, { 51.59, 63.59 }, { 51.59, 63.30 }, { 51.79, 63.30 }, { 51.79, 63.59 }, { 51.98, 63.59 }, { 51.98, 63.30 }, { 52.36, 63.30 }, { 52.36, 63.59 } } },
        { id = "wet-g134-302", map = 1437, indoor = true, src = "spf", confirmed = false,
          poly = { { 13.86, 31.24 }, { 13.86, 30.95 }, { 14.05, 30.95 }, { 14.05, 30.08 }, { 14.25, 30.08 }, { 14.25, 29.80 }, { 13.86, 29.80 }, { 13.86, 30.08 }, { 13.28, 30.08 }, { 13.28, 30.95 }, { 13.48, 30.95 }, { 13.48, 31.24 } } },
        { id = "wet-g461-169", map = 1437, indoor = true, src = "spf", confirmed = false,
          poly = { { 45.82, 17.38 }, { 45.82, 17.09 }, { 46.20, 17.09 }, { 46.20, 16.80 }, { 46.40, 16.80 }, { 46.40, 16.22 }, { 46.20, 16.22 }, { 46.20, 15.93 }, { 45.43, 15.93 }, { 45.43, 16.22 }, { 45.24, 16.22 }, { 45.24, 16.51 }, { 45.43, 16.51 }, { 45.43, 17.09 }, { 45.63, 17.09 }, { 45.63, 17.38 } } },
        { id = "wet-g511-80", map = 1437, indoor = true, src = "spf", confirmed = false,
          poly = { { 51.59, 8.42 }, { 51.59, 8.13 }, { 51.79, 8.13 }, { 51.79, 7.84 }, { 50.44, 7.84 }, { 50.44, 8.42 }, { 50.82, 8.42 }, { 50.82, 8.13 }, { 51.02, 8.13 }, { 51.02, 8.42 } } },
    },
}
