-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Contains position facts measured on Shortest Path Forever's walking grid (GPL-3.0-or-later), see CREDITS.txt
-- Smart arrow connectors: Elwynn Forest (more) (uiMapID 1429). Format: packs-src\FORMAT.md, section 8.
-- G18 (round 13): every step spot of our routes in this zone that lies under a building's roof or a cave's
-- rock (SPF's ceiling data) gets that building / cave as a room. Its outline follows the building's own covered
-- cells on SPF's grid (8 yd; a cell the street or the open slope also runs through stays out), its door is SPF's
-- own step from the last covered spot (in) to the first open one (out). Own measurement from coordinates (src =
-- "spf"); never another addon's waypoints. All confirmed = false until a tester records them on Forever with
-- /aog rec. Only normal walkable ways: no jumps, no drops that need tricks, nothing out of bounds.
return {
    area = "elwynn-more",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        -- normal-alliance-1-20 acc-1638: a building (5 covered cells)
        { id = "eln-g411-657-in", map = 1429, x = 41.14, y = 65.72, r = 3, kind = "door", inside = "eln-g411-657",
          link = { "eln-g411-657-out" }, src = "spf", confirmed = false },
        { id = "eln-g411-657-out", map = 1429, x = 41.14, y = 66.06, r = 3, kind = "door",
          link = { "eln-g411-657-in" }, src = "spf", confirmed = false },
        -- normal-alliance-1-20 rog: a building (8 covered cells)
        { id = "eln-g503-396-in", map = 1429, x = 50.32, y = 39.57, r = 3, kind = "door", inside = "eln-g503-396",
          link = { "eln-g503-396-out" }, src = "spf", confirmed = false },
        -- (B13 door fix, 2026-12-13) was 50.09,39.92, inside Northshire Abbey's outline (nsh-abbey); now SPF's own
        -- open step north out of the door cell, outside both buildings
        { id = "eln-g503-396-out", map = 1429, x = 50.32, y = 39.23, r = 3, kind = "door",
          link = { "eln-g503-396-in" }, src = "spf", confirmed = false },
        -- normal-alliance-1-20 obj-1688: a building (2 covered cells)
        { id = "eln-g710-805-in", map = 1429, x = 70.96, y = 80.51, r = 3, kind = "door", inside = "eln-g710-805",
          link = { "eln-g710-805-out" }, src = "spf", confirmed = false },
        { id = "eln-g710-805-out", map = 1429, x = 70.73, y = 80.51, r = 3, kind = "door",
          link = { "eln-g710-805-in" }, src = "spf", confirmed = false },
        -- normal-alliance-1-20 eln-go-maclure: a building (4 covered cells)
        { id = "eln-g430-895-in", map = 1429, x = 42.97, y = 89.45, r = 3, kind = "door", inside = "eln-g430-895",
          link = { "eln-g430-895-out" }, src = "spf", confirmed = false },
        -- (B13 door fix, 2026-12-13) was 43.20,89.11: the walks reached it past the door and hooked back; now SPF's own step out of the door cell the walks reach straight
        { id = "eln-g430-895-out", map = 1429, x = 42.97, y = 89.11, r = 3, kind = "door",
          link = { "eln-g430-895-in" }, src = "spf", confirmed = false },
        -- normal-alliance-1-20 eln-ti-111: a building (4 covered cells)
        { id = "eln-g347-839-in", map = 1429, x = 34.72, y = 83.95, r = 3, kind = "door", inside = "eln-g347-839",
          link = { "eln-g347-839-out" }, src = "spf", confirmed = false },
        { id = "eln-g347-839-out", map = 1429, x = 34.95, y = 84.29, r = 3, kind = "door",
          link = { "eln-g347-839-in" }, src = "spf", confirmed = false },
        -- normal-alliance-1-20 eln-acc-91723: a building (4 covered cells)
        { id = "eln-g648-702-in", map = 1429, x = 64.77, y = 70.19, r = 3, kind = "door", inside = "eln-g648-702",
          link = { "eln-g648-702-out" }, src = "spf", confirmed = false },
        { id = "eln-g648-702-out", map = 1429, x = 64.54, y = 69.85, r = 3, kind = "door",
          link = { "eln-g648-702-in" }, src = "spf", confirmed = false },
        -- normal-alliance-1-20 eln-acc-83: a building (4 covered cells)
        { id = "eln-g792-688-in", map = 1429, x = 79.22, y = 68.81, r = 3, kind = "door", inside = "eln-g792-688",
          link = { "eln-g792-688-out" }, src = "spf", confirmed = false },
        { id = "eln-g792-688-out", map = 1429, x = 79.45, y = 68.47, r = 3, kind = "door",
          link = { "eln-g792-688-in" }, src = "spf", confirmed = false },
        -- normal-alliance-1-20 rr-ti-91740: a building (9 covered cells)
        { id = "eln-g845-795-in", map = 1429, x = 84.50, y = 79.48, r = 3, kind = "door", inside = "eln-g845-795",
          link = { "eln-g845-795-out" }, src = "spf", confirmed = false },
        { id = "eln-g845-795-out", map = 1429, x = 84.73, y = 79.13, r = 3, kind = "door",
          link = { "eln-g845-795-in" }, src = "spf", confirmed = false },
        -- normal-alliance-1-20 gs4-ti-91746: a building (10 covered cells)
        { id = "eln-g466-623-in", map = 1429, x = 46.65, y = 62.28, r = 3, kind = "door", inside = "eln-g466-623",
          link = { "eln-g466-623-out" }, src = "spf", confirmed = false },
        { id = "eln-g466-623-out", map = 1429, x = 46.42, y = 62.62, r = 3, kind = "door",
          link = { "eln-g466-623-in" }, src = "spf", confirmed = false },
    },
    rooms = {
        { id = "eln-g411-657", map = 1429, indoor = true, src = "spf", confirmed = false,
          poly = { { 41.94, 65.89 }, { 41.94, 65.55 }, { 41.71, 65.55 }, { 41.71, 65.20 }, { 41.48, 65.20 }, { 41.48, 65.55 }, { 41.02, 65.55 }, { 41.02, 65.89 } } },
        { id = "eln-g503-396", map = 1429, indoor = true, src = "spf", confirmed = false,
          poly = { { 50.66, 40.43 }, { 50.66, 40.09 }, { 50.89, 40.09 }, { 50.89, 39.75 }, { 50.66, 39.75 }, { 50.66, 39.40 }, { 50.20, 39.40 }, { 50.20, 40.09 }, { 49.97, 40.09 }, { 49.97, 40.43 } } },
        { id = "eln-g710-805", map = 1429, indoor = true, src = "spf", confirmed = false,
          poly = { { 71.08, 81.03 }, { 71.08, 80.34 }, { 70.85, 80.34 }, { 70.85, 81.03 } } },
        { id = "eln-g430-895", map = 1429, indoor = true, src = "spf", confirmed = false,
          poly = { { 43.32, 89.97 }, { 43.32, 89.28 }, { 42.86, 89.28 }, { 42.86, 89.97 } } },
        { id = "eln-g347-839", map = 1429, indoor = true, src = "spf", confirmed = false,
          poly = { { 35.29, 84.12 }, { 35.29, 83.78 }, { 35.06, 83.78 }, { 35.06, 83.43 }, { 34.83, 83.43 }, { 34.83, 83.78 }, { 34.60, 83.78 }, { 34.60, 84.12 } } },
        { id = "eln-g648-702", map = 1429, indoor = true, src = "spf", confirmed = false,
          poly = { { 64.88, 71.05 }, { 64.88, 70.02 }, { 64.65, 70.02 }, { 64.65, 70.36 }, { 64.42, 70.36 }, { 64.42, 70.71 }, { 64.65, 70.71 }, { 64.65, 71.05 } } },
        { id = "eln-g792-688", map = 1429, indoor = true, src = "spf", confirmed = false,
          poly = { { 79.56, 69.33 }, { 79.56, 68.64 }, { 79.11, 68.64 }, { 79.11, 69.33 } } },
        { id = "eln-g845-795", map = 1429, indoor = true, src = "spf", confirmed = false,
          poly = { { 85.07, 79.99 }, { 85.07, 78.96 }, { 84.84, 78.96 }, { 84.84, 79.31 }, { 84.15, 79.31 }, { 84.15, 79.99 } } },
        { id = "eln-g466-623", map = 1429, indoor = true, src = "spf", confirmed = false,
          poly = { { 46.30, 62.79 }, { 46.30, 62.45 }, { 46.76, 62.45 }, { 46.76, 61.76 }, { 46.30, 61.76 }, { 46.30, 61.42 }, { 45.84, 61.42 }, { 45.84, 62.11 }, { 46.07, 62.11 }, { 46.07, 62.79 } } },
    },
}
