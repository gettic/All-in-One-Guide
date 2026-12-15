-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Contains position facts measured on Shortest Path Forever's walking grid (GPL-3.0-or-later), see CREDITS.txt
-- Smart arrow connectors: Redridge Mountains (uiMapID 1433). Format: packs-src\FORMAT.md, section 8.
-- G18 (round 13; this file: arrow phase 10, 2026-12-07, routes 1-60 and the capitals): every step spot of our routes in this zone that lies under a building's roof or a cave's
-- rock (SPF's ceiling data) gets that building / cave as a room. Its outline follows the building's own covered
-- cells on SPF's grid (8 yd; a cell the street or the open slope also runs through stays out), its door is SPF's
-- own step from the last covered spot (in) to the first open one (out). Own measurement from coordinates (src =
-- "spf"); never another addon's waypoints. All confirmed = false until a tester records them on Forever with
-- /aog rec. Only normal walkable ways: no jumps, no drops that need tricks, nothing out of bounds.
return {
    area = "redridge",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        -- normal-alliance-1-20 rr-ti-130: a building (4 covered cells)
        { id = "rr-g166-463-in", map = 1433, x = 16.62, y = 46.32, r = 3, kind = "door", inside = "rr-g166-463",
          link = { "rr-g166-463-out" }, src = "spf", confirmed = false },
        -- (B13 door fix, 2026-12-13) was 16.99,46.32: the walks reached it past the door and hooked back; now SPF's own step out of the door cell the walks reach straight
        { id = "rr-g166-463-out", map = 1433, x = 16.62, y = 46.87, r = 3, kind = "door",
          link = { "rr-g166-463-in" }, src = "spf", confirmed = false },
        -- normal-alliance-1-20 rr2-ti-121: a building (14 covered cells)
        { id = "rr-g243-458-in", map = 1433, x = 24.32, y = 45.77, r = 3, kind = "door", inside = "rr-g243-458",
          link = { "rr-g243-458-out" }, src = "spf", confirmed = false },
        { id = "rr-g243-458-out", map = 1433, x = 23.95, y = 45.22, r = 3, kind = "door",
          link = { "rr-g243-458-in" }, src = "spf", confirmed = false },
        -- normal-alliance-20-30 rr4-obj-91: a building (21 covered cells)
        { id = "rr-g757-491-in", map = 1433, x = 75.65, y = 49.07, r = 3, kind = "door", inside = "rr-g757-491",
          link = { "rr-g757-491-out" }, src = "spf", confirmed = false },
        { id = "rr-g757-491-out", map = 1433, x = 76.02, y = 49.07, r = 3, kind = "door",
          link = { "rr-g757-491-in" }, src = "spf", confirmed = false },
    },
    rooms = {
        { id = "rr-g166-463", map = 1433, indoor = true, src = "spf", confirmed = false,
          poly = { { 16.80, 46.60 }, { 16.80, 45.50 }, { 16.44, 45.50 }, { 16.44, 44.95 }, { 16.07, 44.95 }, { 16.07, 46.05 }, { 16.44, 46.05 }, { 16.44, 46.60 } } },
        { id = "rr-g243-458", map = 1433, indoor = true, src = "spf", confirmed = false,
          poly = { { 24.50, 46.05 }, { 24.50, 44.95 }, { 25.24, 44.95 }, { 25.24, 43.85 }, { 23.04, 43.85 }, { 23.04, 44.40 }, { 23.40, 44.40 }, { 23.40, 45.50 }, { 23.77, 45.50 }, { 23.77, 44.95 }, { 24.14, 44.95 }, { 24.14, 46.05 } } },
        { id = "rr-g757-491", map = 1433, indoor = true, src = "spf", confirmed = false,
          poly = { { 75.10, 49.90 }, { 75.10, 49.35 }, { 75.83, 49.35 }, { 75.83, 48.25 }, { 75.47, 48.25 }, { 75.47, 47.70 }, { 75.10, 47.70 }, { 75.10, 47.15 }, { 74.00, 47.15 }, { 74.00, 47.70 }, { 73.63, 47.70 }, { 73.63, 49.35 }, { 74.00, 49.35 }, { 74.00, 49.90 } } },
    },
}
