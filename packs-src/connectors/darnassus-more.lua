-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Contains position facts measured on Shortest Path Forever's walking grid (GPL-3.0-or-later), see CREDITS.txt
-- Smart arrow connectors: Darnassus (more) (uiMapID 1457). Format: packs-src\FORMAT.md, section 8.
-- G18 (round 13; this file: arrow phase 10, 2026-12-07, routes 1-60 and the capitals): every step spot of our routes in this zone that lies under a building's roof or a cave's
-- rock (SPF's ceiling data) gets that building / cave as a room. Its outline follows the building's own covered
-- cells on SPF's grid (8 yd; a cell the street or the open slope also runs through stays out), its door is SPF's
-- own step from the last covered spot (in) to the first open one (out). Own measurement from coordinates (src =
-- "spf"); never another addon's waypoints. All confirmed = false until a tester records them on Forever with
-- /aog rec. Only normal walkable ways: no jumps, no drops that need tricks, nothing out of bounds.
return {
    area = "darnassus-more",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        -- normal-alliance-50-60 a5r6-acc-1047: a building (54 covered cells)
        { id = "dar-g456-832-in", map = 1457, x = 45.58, y = 83.16, r = 3, kind = "door", inside = "dar-g456-832",
          link = { "dar-g456-832-out" }, src = "spf", confirmed = false },
        { id = "dar-g456-832-out", map = 1457, x = 44.83, y = 82.03, r = 3, kind = "door",
          link = { "dar-g456-832-in" }, src = "spf", confirmed = false },
        -- normal-start-teldrassil jman: a building (9 covered cells)
        -- (routing round 4, 2026-12-13) the door cell also steps straight out east onto 53.11,12.02 (SPF, same
        -- height): two outside points, the graph takes the one on your side
        { id = "dar-g524-120-in", map = 1457, x = 52.36, y = 12.02, r = 3, kind = "door", inside = "dar-g524-120",
          link = { "dar-g524-120-out", "dar-g524-120-e-out" }, src = "spf", confirmed = false },
        { id = "dar-g524-120-out", map = 1457, x = 52.36, y = 10.89, r = 3, kind = "door",
          link = { "dar-g524-120-in" }, src = "spf", confirmed = false },
        { id = "dar-g524-120-e-out", map = 1457, x = 53.11, y = 12.02, r = 3, kind = "door",
          link = { "dar-g524-120-in" }, src = "spf", confirmed = false },
        -- normal-start-teldrassil ti-741: a building (68 covered cells)
        { id = "dar-g328-843-in", map = 1457, x = 32.79, y = 84.29, r = 3, kind = "door", inside = "dar-g328-843",
          link = { "dar-g328-843-out" }, src = "spf", confirmed = false },
        { id = "dar-g328-843-out", map = 1457, x = 33.55, y = 84.29, r = 3, kind = "door",
          link = { "dar-g328-843-in" }, src = "spf", confirmed = false },
        -- normal-start-teldrassil ti-6103: a building (17 covered cells)
        { id = "dar-g411-98-in", map = 1457, x = 41.07, y = 9.77, r = 3, kind = "door", inside = "dar-g411-98",
          link = { "dar-g411-98-out" }, src = "spf", confirmed = false },
        -- (B13 door fix, 2026-12-13) was 40.32,9.77: the walks reached it past the door and hooked back; now SPF's own step out of the door cell the walks reach straight
        { id = "dar-g411-98-out", map = 1457, x = 41.07, y = 10.89, r = 3, kind = "door",
          link = { "dar-g411-98-in" }, src = "spf", confirmed = false },
    },
    rooms = {
        { id = "dar-g456-832", map = 1457, indoor = true, src = "spf", confirmed = false,
          poly = { { 50.47, 87.11 }, { 50.47, 85.98 }, { 51.23, 85.98 }, { 51.23, 84.85 }, { 50.47, 84.85 }, { 50.47, 80.33 }, { 47.46, 80.33 }, { 47.46, 79.21 }, { 46.71, 79.21 }, { 46.71, 76.95 }, { 44.46, 76.95 }, { 44.46, 79.21 }, { 43.70, 79.21 }, { 43.70, 81.46 }, { 45.21, 81.46 }, { 45.21, 87.11 } } },
        { id = "dar-g524-120", map = 1457, indoor = true, src = "spf", confirmed = false,
          poly = { { 52.73, 13.72 }, { 52.73, 11.46 }, { 51.98, 11.46 }, { 51.98, 10.33 }, { 50.47, 10.33 }, { 50.47, 11.46 }, { 49.72, 11.46 }, { 49.72, 12.59 }, { 50.47, 12.59 }, { 50.47, 13.72 } } },
        { id = "dar-g328-843", map = 1457, indoor = true, src = "spf", confirmed = false,
          poly = { { 33.17, 90.50 }, { 33.17, 81.46 }, { 34.67, 81.46 }, { 34.67, 80.33 }, { 33.92, 80.33 }, { 33.92, 79.21 }, { 33.17, 79.21 }, { 33.17, 78.08 }, { 30.91, 78.08 }, { 30.91, 80.33 }, { 30.16, 80.33 }, { 30.16, 81.46 }, { 27.15, 81.46 }, { 27.15, 88.24 }, { 27.90, 88.24 }, { 27.90, 89.37 }, { 28.66, 89.37 }, { 28.66, 87.11 }, { 29.41, 87.11 }, { 29.41, 88.24 }, { 30.16, 88.24 }, { 30.16, 89.37 }, { 30.91, 89.37 }, { 30.91, 90.50 } } },
        { id = "dar-g411-98", map = 1457, indoor = true, src = "spf", confirmed = false,
          poly = { { 43.70, 11.46 }, { 43.70, 8.07 }, { 44.46, 8.07 }, { 44.46, 6.94 }, { 42.95, 6.94 }, { 42.95, 9.20 }, { 41.45, 9.20 }, { 41.45, 6.94 }, { 38.44, 6.94 }, { 38.44, 10.33 }, { 39.19, 10.33 }, { 39.19, 8.07 }, { 39.94, 8.07 }, { 39.94, 9.20 }, { 40.69, 9.20 }, { 40.69, 10.33 }, { 41.45, 10.33 }, { 41.45, 11.46 }, { 42.20, 11.46 }, { 42.20, 10.33 }, { 42.95, 10.33 }, { 42.95, 11.46 } } },
    },
}
