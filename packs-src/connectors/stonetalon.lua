-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Contains position facts measured on Shortest Path Forever's walking grid (GPL-3.0-or-later), see CREDITS.txt
-- Smart arrow connectors: Stonetalon Mountains (uiMapID 1442). Format: packs-src\FORMAT.md, section 8.
-- G18 (round 13; this file: arrow phase 10, 2026-12-07, routes 1-60 and the capitals): every step spot of our routes in this zone that lies under a building's roof or a cave's
-- rock (SPF's ceiling data) gets that building / cave as a room. Its outline follows the building's own covered
-- cells on SPF's grid (8 yd; a cell the street or the open slope also runs through stays out), its door is SPF's
-- own step from the last covered spot (in) to the first open one (out). Own measurement from coordinates (src =
-- "spf"); never another addon's waypoints. All confirmed = false until a tester records them on Forever with
-- /aog rec. Only normal walkable ways: no jumps, no drops that need tricks, nothing out of bounds.
return {
    area = "stonetalon",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        -- normal-alliance-20-30 stn-ti-1092: a building (6 covered cells)
        { id = "stm-g591-626-in", map = 1442, x = 59.06, y = 62.55, r = 3, kind = "door", inside = "stm-g591-626",
          link = { "stm-g591-626-out" }, src = "spf", confirmed = false },
        { id = "stm-g591-626-out", map = 1442, x = 58.90, y = 62.31, r = 3, kind = "door",
          link = { "stm-g591-626-in" }, src = "spf", confirmed = false },
        -- normal-alliance-20-30 stn-ti-86574: a building (45 covered cells)
        { id = "stm-g361-56-in", map = 1442, x = 36.07, y = 5.61, r = 3, kind = "door", inside = "stm-g361-56",
          link = { "stm-g361-56-out" }, src = "spf", confirmed = false },
        { id = "stm-g361-56-out", map = 1442, x = 36.07, y = 5.36, r = 3, kind = "door",
          link = { "stm-g361-56-in" }, src = "spf", confirmed = false },
        -- normal-horde-1-20 stm-acc-6523: a building (7 covered cells)
        { id = "stm-g736-860-in", map = 1442, x = 73.57, y = 86.02, r = 3, kind = "door", inside = "stm-g736-860",
          link = { "stm-g736-860-out" }, src = "spf", confirmed = false },
        { id = "stm-g736-860-out", map = 1442, x = 73.73, y = 86.02, r = 3, kind = "door",
          link = { "stm-g736-860-in" }, src = "spf", confirmed = false },
        -- normal-horde-1-20 stm-ti-1060: a building (15 covered cells)
        { id = "stm-g744-973-in", map = 1442, x = 74.38, y = 97.26, r = 3, kind = "door", inside = "stm-g744-973",
          link = { "stm-g744-973-out" }, src = "spf", confirmed = false },
        -- (B13 door fix, 2026-12-13) was 74.22,97.50: the walks reached it past the door and hooked back; now SPF's own step out of the door cell the walks reach straight
        { id = "stm-g744-973-out", map = 1442, x = 74.22, y = 97.26, r = 3, kind = "door",
          link = { "stm-g744-973-in" }, src = "spf", confirmed = false },
        -- (phase 10, by hand from SPF's grid) normal-horde-1-20 stm-acc-6461: the hut at Malaka'jin (3 covered cells,
        -- floor z8-10 about the ground's height; the step's spot is on Xen'Zilla, 71.25,95.02, inside it)
        { id = "stm-g713-948-in", map = 1442, x = 71.28, y = 94.82, r = 3, kind = "door", inside = "stm-g713-948",
          link = { "stm-g713-948-out", "stm-g713-948-n-out" }, src = "spf", confirmed = false },
        { id = "stm-g713-948-out", map = 1442, x = 71.45, y = 94.82, r = 3, kind = "door",
          link = { "stm-g713-948-in" }, src = "spf", confirmed = false },
        -- (routing round 4, 2026-12-13) the door cell also steps straight out north onto 71.28,94.57 (SPF, same
        -- height): two outside points, the graph takes the one on your side
        { id = "stm-g713-948-n-out", map = 1442, x = 71.28, y = 94.57, r = 3, kind = "door",
          link = { "stm-g713-948-in" }, src = "spf", confirmed = false },
    },
    rooms = {
        { id = "stm-g591-626", map = 1442, indoor = true, src = "spf", confirmed = false,
          poly = { { 59.14, 62.92 }, { 59.14, 62.68 }, { 59.30, 62.68 }, { 59.30, 62.43 }, { 59.14, 62.43 }, { 59.14, 62.19 }, { 58.98, 62.19 }, { 58.98, 62.43 }, { 58.81, 62.43 }, { 58.81, 62.92 } } },
        { id = "stm-g361-56", map = 1442, indoor = true, src = "spf", confirmed = false,
          poly = { { 35.83, 7.20 }, { 35.83, 6.95 }, { 36.15, 6.95 }, { 36.15, 6.46 }, { 36.48, 6.46 }, { 36.48, 5.98 }, { 36.32, 5.98 }, { 36.32, 5.49 }, { 35.99, 5.49 }, { 35.99, 5.24 }, { 35.67, 5.24 }, { 35.67, 4.75 }, { 35.50, 4.75 }, { 35.50, 5.24 }, { 35.34, 5.24 }, { 35.34, 5.49 }, { 35.18, 5.49 }, { 35.18, 5.98 }, { 35.34, 5.98 }, { 35.34, 6.46 }, { 35.18, 6.46 }, { 35.18, 6.71 }, { 35.50, 6.71 }, { 35.50, 6.95 }, { 35.67, 6.95 }, { 35.67, 7.20 } } },
        { id = "stm-g736-860", map = 1442, indoor = true, src = "spf", confirmed = false,
          poly = { { 73.65, 86.14 }, { 73.65, 85.89 }, { 73.81, 85.89 }, { 73.81, 85.41 }, { 73.32, 85.41 }, { 73.32, 85.89 }, { 73.49, 85.89 }, { 73.49, 86.14 } } },
        { id = "stm-g744-973", map = 1442, indoor = true, src = "spf", confirmed = false,
          poly = { { 74.79, 98.36 }, { 74.79, 98.12 }, { 74.95, 98.12 }, { 74.95, 97.63 }, { 74.79, 97.63 }, { 74.79, 97.38 }, { 74.63, 97.38 }, { 74.63, 97.14 }, { 74.30, 97.14 }, { 74.30, 98.12 }, { 74.46, 98.12 }, { 74.46, 98.36 } } },
        { id = "stm-g713-948", map = 1442, indoor = true, src = "spf", confirmed = false,
          poly = { { 71.04, 94.74 }, { 71.37, 94.74 }, { 71.37, 95.14 }, { 71.04, 95.14 } } },
    },
}
