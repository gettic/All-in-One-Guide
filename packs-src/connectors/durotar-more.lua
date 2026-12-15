-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Contains position facts measured on Shortest Path Forever's walking grid (GPL-3.0-or-later), see CREDITS.txt
-- Smart arrow connectors: Durotar (more) (uiMapID 1411). Format: packs-src\FORMAT.md, section 8.
-- G18 (round 13): every step spot of our routes in this zone that lies under a building's roof or a cave's
-- rock (SPF's ceiling data) gets that building / cave as a room. Its outline follows the building's own covered
-- cells on SPF's grid (8 yd; a cell the street or the open slope also runs through stays out), its door is SPF's
-- own step from the last covered spot (in) to the first open one (out). Own measurement from coordinates (src =
-- "spf"); never another addon's waypoints. All confirmed = false until a tester records them on Forever with
-- /aog rec. Only normal walkable ways: no jumps, no drops that need tricks, nothing out of bounds.
return {
    area = "durotar-more",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        -- durotar dur-acc-4402: a building (15 covered cells)
        { id = "drt-g426-672-in", map = 1411, x = 42.60, y = 67.21, r = 3, kind = "door", inside = "drt-g426-672",
          link = { "drt-g426-672-out" }, src = "spf", confirmed = false },
        { id = "drt-g426-672-out", map = 1411, x = 42.76, y = 67.44, r = 3, kind = "door",
          link = { "drt-g426-672-in" }, src = "spf", confirmed = false },
        -- durotar dur-acc-792: a building (17 covered cells)
        { id = "drt-g429-692-in", map = 1411, x = 42.91, y = 69.24, r = 3, kind = "door", inside = "drt-g429-692",
          link = { "drt-g429-692-out" }, src = "spf", confirmed = false },
        -- (B13 door fix, 2026-12-13) was 42.91,69.02: the walks reached it past the door and hooked back; now SPF's own step out of the door cell the walks reach straight
        { id = "drt-g429-692-out", map = 1411, x = 43.06, y = 69.24, r = 3, kind = "door",
          link = { "drt-g429-692-in" }, src = "spf", confirmed = false },
        -- durotar dur-obj-5441: a building (14 covered cells)
        { id = "drt-g431-711-in", map = 1411, x = 43.06, y = 71.05, r = 3, kind = "door", inside = "drt-g431-711",
          link = { "drt-g431-711-out" }, src = "spf", confirmed = false },
        -- (B13 door fix, 2026-12-13) was 43.06,71.28: the walks reached it past the door and hooked back; now SPF's own step out of the door cell the walks reach straight
        { id = "drt-g431-711-out", map = 1411, x = 43.21, y = 71.05, r = 3, kind = "door",
          link = { "drt-g431-711-in" }, src = "spf", confirmed = false },
        -- normal-horde-1-20 learn: a building (26 covered cells)
        { id = "drt-g533-426-in", map = 1411, x = 53.29, y = 42.60, r = 3, kind = "door", inside = "drt-g533-426",
          link = { "drt-g533-426-out" }, src = "spf", confirmed = false },
        { id = "drt-g533-426-out", map = 1411, x = 53.14, y = 42.37, r = 3, kind = "door",
          link = { "drt-g533-426-in" }, src = "spf", confirmed = false },
        -- normal-horde-1-20 hun: a building (3 covered cells)
        { id = "drt-g519-435-in", map = 1411, x = 51.94, y = 43.50, r = 3, kind = "door", inside = "drt-g519-435",
          link = { "drt-g519-435-out" }, src = "spf", confirmed = false },
        { id = "drt-g519-435-out", map = 1411, x = 51.94, y = 43.27, r = 3, kind = "door",
          link = { "drt-g519-435-in" }, src = "spf", confirmed = false },
        -- normal-horde-1-20 go-ridge: a building (14 covered cells)
        { id = "drt-g388-320-in", map = 1411, x = 38.84, y = 31.98, r = 3, kind = "door", inside = "drt-g388-320",
          link = { "drt-g388-320-out" }, src = "spf", confirmed = false },
        { id = "drt-g388-320-out", map = 1411, x = 38.99, y = 32.21, r = 3, kind = "door",
          link = { "drt-g388-320-in" }, src = "spf", confirmed = false },
        -- normal-horde-1-20 dur-acc-99123: a building (6 covered cells)
        { id = "drt-g465-790-in", map = 1411, x = 46.52, y = 78.95, r = 3, kind = "door", inside = "drt-g465-790",
          link = { "drt-g465-790-out" }, src = "spf", confirmed = false },
        -- (B13 door fix, 2026-12-13) was 46.37,78.95: the walks reached it past the door and hooked back; now SPF's own step out of the door cell the walks reach straight
        { id = "drt-g465-790-out", map = 1411, x = 46.52, y = 79.18, r = 3, kind = "door",
          link = { "drt-g465-790-in" }, src = "spf", confirmed = false },
    },
    rooms = {
        { id = "drt-g426-672", map = 1411, indoor = true, src = "spf", confirmed = false,
          poly = { { 43.28, 67.32 }, { 43.28, 67.10 }, { 42.98, 67.10 }, { 42.98, 66.87 }, { 42.83, 66.87 }, { 42.83, 66.65 }, { 42.08, 66.65 }, { 42.08, 67.10 }, { 42.38, 67.10 }, { 42.38, 66.87 }, { 42.53, 66.87 }, { 42.53, 67.32 } } },
        { id = "drt-g429-692", map = 1411, indoor = true, src = "spf", confirmed = false,
          poly = { { 43.13, 70.03 }, { 43.13, 69.81 }, { 43.28, 69.81 }, { 43.28, 69.58 }, { 42.98, 69.58 }, { 42.98, 69.13 }, { 42.83, 69.13 }, { 42.83, 69.36 }, { 42.68, 69.36 }, { 42.68, 69.58 }, { 42.53, 69.58 }, { 42.53, 69.36 }, { 42.38, 69.36 }, { 42.38, 69.13 }, { 42.08, 69.13 }, { 42.08, 69.58 }, { 42.23, 69.58 }, { 42.23, 69.81 }, { 42.68, 69.81 }, { 42.68, 70.03 } } },
        { id = "drt-g431-711", map = 1411, indoor = true, src = "spf", confirmed = false,
          poly = { { 42.98, 71.39 }, { 42.98, 71.16 }, { 43.13, 71.16 }, { 43.13, 70.71 }, { 42.98, 70.71 }, { 42.98, 70.94 }, { 42.38, 70.94 }, { 42.38, 70.71 }, { 42.23, 70.71 }, { 42.23, 70.94 }, { 42.08, 70.94 }, { 42.08, 71.16 }, { 42.23, 71.16 }, { 42.23, 71.39 } } },
        { id = "drt-g533-426", map = 1411, indoor = true, src = "spf", confirmed = false,
          poly = { { 54.42, 43.16 }, { 54.42, 42.94 }, { 54.57, 42.94 }, { 54.57, 42.03 }, { 54.42, 42.03 }, { 54.42, 41.81 }, { 53.67, 41.81 }, { 53.67, 42.03 }, { 53.52, 42.03 }, { 53.52, 42.48 }, { 53.22, 42.48 }, { 53.22, 42.71 }, { 53.67, 42.71 }, { 53.67, 42.94 }, { 53.82, 42.94 }, { 53.82, 43.16 } } },
        { id = "drt-g519-435", map = 1411, indoor = true, src = "spf", confirmed = false,
          poly = { { 52.01, 43.84 }, { 52.01, 43.39 }, { 51.71, 43.39 }, { 51.71, 43.61 }, { 51.86, 43.61 }, { 51.86, 43.84 } } },
        { id = "drt-g388-320", map = 1411, indoor = true, src = "spf", confirmed = false,
          poly = { { 38.92, 32.32 }, { 38.92, 32.10 }, { 39.07, 32.10 }, { 39.07, 31.87 }, { 38.92, 31.87 }, { 38.92, 31.64 }, { 39.22, 31.64 }, { 39.22, 31.19 }, { 39.07, 31.19 }, { 39.07, 30.97 }, { 38.92, 30.97 }, { 38.92, 30.74 }, { 38.77, 30.74 }, { 38.77, 30.97 }, { 38.62, 30.97 }, { 38.62, 31.19 }, { 38.77, 31.19 }, { 38.77, 32.32 } } },
        { id = "drt-g465-790", map = 1411, indoor = true, src = "spf", confirmed = false,
          poly = { { 46.74, 79.29 }, { 46.74, 78.62 }, { 46.29, 78.62 }, { 46.29, 78.84 }, { 46.44, 78.84 }, { 46.44, 79.07 }, { 46.59, 79.07 }, { 46.59, 79.29 } } },
    },
}
