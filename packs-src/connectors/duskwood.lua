-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Contains position facts measured on Shortest Path Forever's walking grid (GPL-3.0-or-later), see CREDITS.txt
-- Smart arrow connectors: Duskwood (uiMapID 1431). Format: packs-src\FORMAT.md, section 8.
-- G18 (round 13; this file: arrow phase 10, 2026-12-07, routes 1-60 and the capitals): every step spot of our routes in this zone that lies under a building's roof or a cave's
-- rock (SPF's ceiling data) gets that building / cave as a room. Its outline follows the building's own covered
-- cells on SPF's grid (8 yd; a cell the street or the open slope also runs through stays out), its door is SPF's
-- own step from the last covered spot (in) to the first open one (out). Own measurement from coordinates (src =
-- "spf"); never another addon's waypoints. All confirmed = false until a tester records them on Forever with
-- /aog rec. Only normal walkable ways: no jumps, no drops that need tricks, nothing out of bounds.
return {
    area = "duskwood",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        -- normal-alliance-1-20 dw-go-darkshire: a building (26 covered cells)
        { id = "dw-g743-455-in", map = 1431, x = 74.34, y = 45.46, r = 3, kind = "door", inside = "dw-g743-455",
          link = { "dw-g743-455-out" }, src = "spf", confirmed = false },
        { id = "dw-g743-455-out", map = 1431, x = 74.34, y = 45.90, r = 3, kind = "door",
          link = { "dw-g743-455-in" }, src = "spf", confirmed = false },
        -- normal-alliance-1-20 dw-acc-163: a building (14 covered cells)
        { id = "dw-g755-481-in", map = 1431, x = 75.52, y = 48.12, r = 3, kind = "door", inside = "dw-g755-481",
          link = { "dw-g755-481-out" }, src = "spf", confirmed = false },
        -- (B13 door fix, 2026-12-13) was 75.22,47.67: the walks reached it past the door and hooked back; now SPF's own step out of the door cell the walks reach straight
        { id = "dw-g755-481-out", map = 1431, x = 75.52, y = 47.67, r = 3, kind = "door",
          link = { "dw-g755-481-in" }, src = "spf", confirmed = false },
        -- normal-alliance-1-20 dw3-ti-145: a building (14 covered cells)
        { id = "dw-g726-477-in", map = 1431, x = 72.57, y = 47.67, r = 3, kind = "door", inside = "dw-g726-477",
          link = { "dw-g726-477-out" }, src = "spf", confirmed = false },
        { id = "dw-g726-477-out", map = 1431, x = 72.57, y = 47.23, r = 3, kind = "door",
          link = { "dw-g726-477-in" }, src = "spf", confirmed = false },
        -- normal-alliance-20-30 a2r8-acc-174: a building (4 covered cells)
        { id = "dw-g799-477-in", map = 1431, x = 79.94, y = 47.67, r = 3, kind = "door", inside = "dw-g799-477",
          link = { "dw-g799-477-out", "dw-g799-477-e-out" }, src = "spf", confirmed = false },
        -- (B13 door fix, 2026-12-13) was 80.23,48.12: the walks reached it past the door and hooked back; now SPF's own step out of the door cell the walks reach straight
        { id = "dw-g799-477-out", map = 1431, x = 79.94, y = 47.23, r = 3, kind = "door",
          link = { "dw-g799-477-in" }, src = "spf", confirmed = false },
        -- (routing round 4, 2026-12-13) the door cell also steps straight out east onto 80.23,47.67 (SPF, same
        -- height): two outside points, the graph takes the one on your side
        { id = "dw-g799-477-e-out", map = 1431, x = 80.23, y = 47.67, r = 3, kind = "door",
          link = { "dw-g799-477-in" }, src = "spf", confirmed = false },
        -- normal-alliance-20-30 a2r8-ti-175: a building (3 covered cells)
        { id = "dw-g817-592-in", map = 1431, x = 81.71, y = 59.17, r = 3, kind = "door", inside = "dw-g817-592",
          link = { "dw-g817-592-out" }, src = "spf", confirmed = false },
        { id = "dw-g817-592-out", map = 1431, x = 82.00, y = 58.73, r = 3, kind = "door",
          link = { "dw-g817-592-in" }, src = "spf", confirmed = false },
        -- normal-alliance-20-30 a2r8-obj-177: a building (12 covered cells)
        { id = "dw-g802-711-in", map = 1431, x = 80.23, y = 71.11, r = 3, kind = "door", inside = "dw-g802-711",
          link = { "dw-g802-711-out" }, src = "spf", confirmed = false },
        -- (B13 door fix round 2, 2026-12-13) was 80.23,71.55: the walks hooked back; now SPF's straight step out of the door cell
        { id = "dw-g802-711-out", map = 1431, x = 79.94, y = 71.11, r = 3, kind = "door",
          link = { "dw-g802-711-in" }, src = "spf", confirmed = false },
        -- normal-alliance-20-30 dw4-obj-96139: a building (3 covered cells)
        { id = "dw-g210-556-in", map = 1431, x = 20.98, y = 55.63, r = 3, kind = "door", inside = "dw-g210-556",
          link = { "dw-g210-556-out" }, src = "spf", confirmed = false },
        -- (B13 door fix, 2026-12-13) was 20.98,56.08: the walks reached it past the door and hooked back; now SPF's own step out of the door cell the walks reach straight
        { id = "dw-g210-556-out", map = 1431, x = 20.68, y = 55.63, r = 3, kind = "door",
          link = { "dw-g210-556-in" }, src = "spf", confirmed = false },
        -- normal-alliance-20-30 dw4-ti-265: a building (3 covered cells)
        { id = "dw-g729-468-in", map = 1431, x = 72.86, y = 46.79, r = 3, kind = "door", inside = "dw-g729-468",
          link = { "dw-g729-468-out" }, src = "spf", confirmed = false },
        { id = "dw-g729-468-out", map = 1431, x = 72.57, y = 47.23, r = 3, kind = "door",
          link = { "dw-g729-468-in" }, src = "spf", confirmed = false },
    },
    rooms = {
        { id = "dw-g743-455", map = 1431, indoor = true, src = "spf", confirmed = false,
          poly = { { 74.19, 46.13 }, { 74.19, 45.68 }, { 74.49, 45.68 }, { 74.49, 43.91 }, { 73.90, 43.91 }, { 73.90, 43.47 }, { 74.49, 43.47 }, { 74.49, 43.03 }, { 73.90, 43.03 }, { 73.90, 42.59 }, { 73.31, 42.59 }, { 73.31, 45.68 }, { 73.60, 45.68 }, { 73.60, 46.13 } } },
        { id = "dw-g755-481", map = 1431, indoor = true, src = "spf", confirmed = false,
          poly = { { 75.66, 49.66 }, { 75.66, 48.78 }, { 75.96, 48.78 }, { 75.96, 47.89 }, { 74.78, 47.89 }, { 74.78, 49.66 } } },
        { id = "dw-g726-477", map = 1431, indoor = true, src = "spf", confirmed = false,
          poly = { { 72.42, 48.34 }, { 72.42, 47.89 }, { 72.72, 47.89 }, { 72.72, 47.45 }, { 72.42, 47.45 }, { 72.42, 46.57 }, { 72.13, 46.57 }, { 72.13, 46.13 }, { 71.54, 46.13 }, { 71.54, 47.89 }, { 71.83, 47.89 }, { 71.83, 48.34 } } },
        { id = "dw-g799-477", map = 1431, indoor = true, src = "spf", confirmed = false,
          poly = { { 80.09, 48.34 }, { 80.09, 47.45 }, { 79.50, 47.45 }, { 79.50, 48.34 } } },
        { id = "dw-g817-592", map = 1431, indoor = true, src = "spf", confirmed = false,
          poly = { { 81.86, 59.83 }, { 81.86, 59.39 }, { 82.15, 59.39 }, { 82.15, 58.95 }, { 81.56, 58.95 }, { 81.56, 59.83 } } },
        { id = "dw-g802-711", map = 1431, indoor = true, src = "spf", confirmed = false,
          poly = { { 81.27, 72.66 }, { 81.27, 72.22 }, { 81.56, 72.22 }, { 81.56, 71.33 }, { 81.27, 71.33 }, { 81.27, 70.89 }, { 80.09, 70.89 }, { 80.09, 71.33 }, { 80.38, 71.33 }, { 80.38, 71.78 }, { 80.68, 71.78 }, { 80.68, 72.22 }, { 80.97, 72.22 }, { 80.97, 72.66 } } },
        { id = "dw-g210-556", map = 1431, indoor = true, src = "spf", confirmed = false,
          poly = { { 21.42, 55.85 }, { 21.42, 55.41 }, { 21.12, 55.41 }, { 21.12, 54.97 }, { 20.83, 54.97 }, { 20.83, 55.85 } } },
        { id = "dw-g729-468", map = 1431, indoor = true, src = "spf", confirmed = false,
          poly = { { 73.01, 47.45 }, { 73.01, 46.57 }, { 72.42, 46.57 }, { 72.42, 47.01 }, { 72.72, 47.01 }, { 72.72, 47.45 } } },
    },
}
