-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Contains position facts measured on Shortest Path Forever's walking grid (GPL-3.0-or-later), see CREDITS.txt
-- Smart arrow connectors: Darkshore (uiMapID 1439). Format: packs-src\FORMAT.md, section 8.
-- G18 (round 13): every step spot of our routes in this zone that lies under a building's roof or a cave's
-- rock (SPF's ceiling data) gets that building / cave as a room. Its outline follows the building's own covered
-- cells on SPF's grid (8 yd; a cell the street or the open slope also runs through stays out), its door is SPF's
-- own step from the last covered spot (in) to the first open one (out). Own measurement from coordinates (src =
-- "spf"); never another addon's waypoints. All confirmed = false until a tester records them on Forever with
-- /aog rec. Only normal walkable ways: no jumps, no drops that need tricks, nothing out of bounds.
return {
    area = "darkshore",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        -- normal-alliance-20-30 dks2-fp: a building (18 covered cells)
        -- (routing round 4, 2026-12-13) one outside point on purpose: a 2nd one south at SPF's straight step
        -- 36.23,46.01 gave normal-start-teldrassil dks-ti-985 a baked piece 36.23,46.01 -> 36.47,46.37 that
        -- routing_walk_all finds not walkable (offline tester ticket 20261213-181153-056d r8arrow, its only new FAIL). Put back.
        { id = "dks-g362-458-in", map = 1439, x = 36.23, y = 45.82, r = 3, kind = "door", inside = "dks-g362-458",
          link = { "dks-g362-458-out" }, src = "spf", confirmed = false },
        { id = "dks-g362-458-out", map = 1439, x = 36.11, y = 45.64, r = 3, kind = "door",
          link = { "dks-g362-458-in" }, src = "spf", confirmed = false },
        -- normal-alliance-20-30 dks2-acc-4740: a building (43 covered cells)
        -- (routing round 4, 2026-12-13) the door cell also steps straight out east onto 37.32,44.18 (SPF, 2 yd under
        -- the door cell): two outside points, the graph takes the one on your side
        { id = "dks-g372-442-in", map = 1439, x = 37.20, y = 44.18, r = 3, kind = "door", inside = "dks-g372-442",
          link = { "dks-g372-442-out", "dks-g372-442-e-out" }, src = "spf", confirmed = false },
        { id = "dks-g372-442-out", map = 1439, x = 37.20, y = 44.37, r = 3, kind = "door",
          link = { "dks-g372-442-in" }, src = "spf", confirmed = false },
        { id = "dks-g372-442-e-out", map = 1439, x = 37.32, y = 44.18, r = 3, kind = "door",
          link = { "dks-g372-442-in" }, src = "spf", confirmed = false },
        -- normal-alliance-20-30 dks2-acc-965: a building (22 covered cells)
        -- (routing round 4, 2026-12-13) the door cell also steps straight out south onto 39.26,44.00 (SPF, same
        -- height): two outside points, the graph takes the one on your side
        { id = "dks-g393-438-in", map = 1439, x = 39.26, y = 43.82, r = 3, kind = "door", inside = "dks-g393-438",
          link = { "dks-g393-438-out", "dks-g393-438-s-out" }, src = "spf", confirmed = false },
        { id = "dks-g393-438-out", map = 1439, x = 39.14, y = 43.82, r = 3, kind = "door",
          link = { "dks-g393-438-in" }, src = "spf", confirmed = false },
        { id = "dks-g393-438-s-out", map = 1439, x = 39.26, y = 44.00, r = 3, kind = "door",
          link = { "dks-g393-438-in" }, src = "spf", confirmed = false },
        -- normal-start-teldrassil ti-6122: a building (60 covered cells)
        { id = "dks-g379-405-in", map = 1439, x = 37.93, y = 40.54, r = 3, kind = "door", inside = "dks-g379-405",
          link = { "dks-g379-405-out" }, src = "spf", confirmed = false },
        { id = "dks-g379-405-out", map = 1439, x = 37.81, y = 40.35, r = 3, kind = "door",
          link = { "dks-g379-405-in" }, src = "spf", confirmed = false },
        -- normal-start-teldrassil obj-6001: a building (16 covered cells)
        { id = "dks-g432-458-in", map = 1439, x = 43.15, y = 45.82, r = 3, kind = "door", inside = "dks-g432-458",
          link = { "dks-g432-458-out" }, src = "spf", confirmed = false },
        { id = "dks-g432-458-out", map = 1439, x = 43.03, y = 45.64, r = 3, kind = "door",
          link = { "dks-g432-458-in" }, src = "spf", confirmed = false },
        -- normal-start-teldrassil dks-acc-963: a building (27 covered cells)
        { id = "dks-g359-436-in", map = 1439, x = 35.86, y = 43.64, r = 3, kind = "door", inside = "dks-g359-436",
          link = { "dks-g359-436-out" }, src = "spf", confirmed = false },
        -- (B13 door fix, 2026-12-13) was 35.74,43.82: the walks reached it past the door and hooked back; now SPF's own step out of the door cell the walks reach straight
        { id = "dks-g359-436-out", map = 1439, x = 35.86, y = 43.82, r = 3, kind = "door",
          link = { "dks-g359-436-in" }, src = "spf", confirmed = false },
    },
    rooms = {
        { id = "dks-g362-458", map = 1439, indoor = true, src = "spf", confirmed = false,
          poly = { { 36.65, 46.10 }, { 36.65, 45.19 }, { 36.29, 45.19 }, { 36.29, 45.37 }, { 36.17, 45.37 }, { 36.17, 45.91 }, { 36.29, 45.91 }, { 36.29, 46.10 } } },
        { id = "dks-g372-442", map = 1439, indoor = true, src = "spf", confirmed = false,
          poly = { { 36.90, 45.00 }, { 36.90, 44.82 }, { 37.02, 44.82 }, { 37.02, 44.64 }, { 37.14, 44.64 }, { 37.14, 44.27 }, { 37.26, 44.27 }, { 37.26, 43.36 }, { 37.14, 43.36 }, { 37.14, 43.18 }, { 37.02, 43.18 }, { 37.02, 43.36 }, { 36.77, 43.36 }, { 36.77, 43.54 }, { 36.65, 43.54 }, { 36.65, 43.73 }, { 36.53, 43.73 }, { 36.53, 44.64 }, { 36.65, 44.64 }, { 36.65, 45.00 } } },
        { id = "dks-g393-438", map = 1439, indoor = true, src = "spf", confirmed = false,
          poly = { { 39.45, 43.91 }, { 39.45, 43.73 }, { 39.57, 43.73 }, { 39.57, 43.18 }, { 39.45, 43.18 }, { 39.45, 43.00 }, { 39.33, 43.00 }, { 39.33, 42.82 }, { 39.20, 42.82 }, { 39.20, 43.00 }, { 39.08, 43.00 }, { 39.08, 43.36 }, { 38.84, 43.36 }, { 38.84, 43.73 }, { 39.20, 43.73 }, { 39.20, 43.91 } } },
        { id = "dks-g379-405", map = 1439, indoor = true, src = "spf", confirmed = false,
          poly = { { 37.75, 41.72 }, { 37.75, 41.54 }, { 37.99, 41.54 }, { 37.99, 41.36 }, { 38.11, 41.36 }, { 38.11, 40.99 }, { 37.99, 40.99 }, { 37.99, 40.81 }, { 38.11, 40.81 }, { 38.11, 40.63 }, { 38.35, 40.63 }, { 38.35, 40.26 }, { 38.23, 40.26 }, { 38.23, 40.08 }, { 38.11, 40.08 }, { 38.11, 40.26 }, { 37.99, 40.26 }, { 37.99, 40.45 }, { 37.75, 40.45 }, { 37.75, 40.08 }, { 37.62, 40.08 }, { 37.62, 39.90 }, { 37.50, 39.90 }, { 37.50, 40.08 }, { 37.14, 40.08 }, { 37.14, 40.63 }, { 37.26, 40.63 }, { 37.26, 40.99 }, { 37.02, 40.99 }, { 37.02, 41.17 }, { 37.14, 41.17 }, { 37.14, 41.36 }, { 37.50, 41.36 }, { 37.50, 41.72 } } },
        { id = "dks-g432-458", map = 1439, indoor = true, src = "spf", confirmed = false,
          poly = { { 43.70, 46.28 }, { 43.70, 45.73 }, { 43.58, 45.73 }, { 43.58, 45.55 }, { 43.46, 45.55 }, { 43.46, 45.73 }, { 43.34, 45.73 }, { 43.34, 45.37 }, { 43.21, 45.37 }, { 43.21, 45.55 }, { 43.09, 45.55 }, { 43.09, 45.91 }, { 43.21, 45.91 }, { 43.21, 46.10 }, { 43.34, 46.10 }, { 43.34, 46.28 } } },
        { id = "dks-g359-436", map = 1439, indoor = true, src = "spf", confirmed = false,
          poly = { { 36.41, 44.09 }, { 36.41, 43.91 }, { 36.53, 43.91 }, { 36.53, 43.54 }, { 36.04, 43.54 }, { 36.04, 43.36 }, { 35.80, 43.36 }, { 35.80, 43.18 }, { 35.32, 43.18 }, { 35.32, 43.00 }, { 35.19, 43.00 }, { 35.19, 43.54 }, { 35.56, 43.54 }, { 35.56, 43.73 }, { 35.92, 43.73 }, { 35.92, 43.91 }, { 36.29, 43.91 }, { 36.29, 44.09 } } },
    },
}
