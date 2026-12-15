-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Contains position facts measured on Shortest Path Forever's walking grid (GPL-3.0-or-later), see CREDITS.txt
-- Smart arrow connectors: Dun Morogh (uiMapID 1426). Format: packs-src\FORMAT.md, section 8.
-- G18 (round 13): every step spot of our routes in this zone that lies under a building's roof or a cave's
-- rock (SPF's ceiling data) gets that building / cave as a room. Its outline follows the building's own covered
-- cells on SPF's grid (8 yd; a cell the street or the open slope also runs through stays out), its door is SPF's
-- own step from the last covered spot (in) to the first open one (out). Own measurement from coordinates (src =
-- "spf"); never another addon's waypoints. All confirmed = false until a tester records them on Forever with
-- /aog rec. Only normal walkable ways: no jumps, no drops that need tricks, nothing out of bounds.
return {
    area = "dunmorogh",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        -- normal-start-dunmorogh go: a building (30 covered cells)
        { id = "dm-g469-518-in", map = 1426, x = 46.85, y = 51.76, r = 3, kind = "door", inside = "dm-g469-518",
          link = { "dm-g469-518-out" }, src = "spf", confirmed = false },
        { id = "dm-g469-518-out", map = 1426, x = 46.69, y = 52.00, r = 3, kind = "door",
          link = { "dm-g469-518-in" }, src = "spf", confirmed = false },
        -- normal-start-dunmorogh dm-acc-98321: a building (22 covered cells)
        { id = "dm-g456-522-in", map = 1426, x = 45.56, y = 52.24, r = 3, kind = "door", inside = "dm-g456-522",
          link = { "dm-g456-522-out" }, src = "spf", confirmed = false },
        -- (B13 door fix, 2026-12-13) was 45.40,52.48: the walks reached it past the door and hooked back; now SPF's own step out of the door cell the walks reach straight
        { id = "dm-g456-522-out", map = 1426, x = 45.56, y = 52.48, r = 3, kind = "door",
          link = { "dm-g456-522-in" }, src = "spf", confirmed = false },
        -- normal-start-dunmorogh dm-obj-98321: a building (43 covered cells) - left out (round 13): the straight way from its door to the spot inside isn't walkable (walk_all)
        -- normal-start-dunmorogh dm-obj-312: a building (13 covered cells)
        { id = "dm-g381-537-in", map = 1426, x = 38.12, y = 53.69, r = 3, kind = "door", inside = "dm-g381-537",
          link = { "dm-g381-537-out" }, src = "spf", confirmed = false },
        { id = "dm-g381-537-out", map = 1426, x = 37.96, y = 53.94, r = 3, kind = "door",
          link = { "dm-g381-537-in" }, src = "spf", confirmed = false },
        -- normal-start-dunmorogh dm-obj-95214: a building (47 covered cells)
        { id = "dm-g721-530-in", map = 1426, x = 72.07, y = 52.97, r = 3, kind = "door", inside = "dm-g721-530",
          link = { "dm-g721-530-out" }, src = "spf", confirmed = false },
        { id = "dm-g721-530-out", map = 1426, x = 72.23, y = 52.72, r = 3, kind = "door",
          link = { "dm-g721-530-in" }, src = "spf", confirmed = false },
        -- (2026-12-07, phase 9) normal-start-dunmorogh cv-trn-av4 (Anvilmar's class trainers): a building (50
        -- covered cells); same G18 rule (round 13 tool, arrow work phase 9); its north hall
        -- (priest / mage trainers, roofed z393-400 at 28.4-29.06, 66.08-66.9) added by hand from the same grid
        -- (routing round 4, 2026-12-13, measured) a 2nd outside point at SPF's south step 28.75,69.70 made the bake
        -- worse (normal-start-dunmorogh: no walk 1 -> 2, walks over themselves 0 -> 2): one outside point kept
        { id = "dm-g287-695-in", map = 1426, x = 28.75, y = 69.46, r = 3, kind = "door", inside = "dm-g287-695",
          link = { "dm-g287-695-out" }, src = "spf", confirmed = false },
        -- (B13 door fix, 2026-12-13) kept at 28.91,69.70: SPF's straight step 28.75,69.70 left 7 Coldridge legs with no
        -- walk out of Anvilmar
        { id = "dm-g287-695-out", map = 1426, x = 28.91, y = 69.70, r = 3, kind = "door",
          link = { "dm-g287-695-in" }, src = "spf", confirmed = false },
    },
    rooms = {
        { id = "dm-g287-695", map = 1426, indoor = true, src = "spf", confirmed = false,
          poly = { { 28.99, 69.58 }, { 28.99, 68.85 }, { 29.15, 68.85 }, { 29.15, 68.12 }, { 29.32, 68.12 }, { 29.32, 67.15 }, { 29.15, 67.15 }, { 29.15, 66.20 }, { 28.99, 66.20 }, { 28.99, 65.98 }, { 28.51, 65.98 }, { 28.51, 66.20 }, { 28.35, 66.20 }, { 28.35, 67.15 }, { 28.18, 67.15 }, { 28.18, 67.88 }, { 28.35, 67.88 }, { 28.35, 68.36 }, { 28.51, 68.36 }, { 28.51, 68.85 }, { 28.67, 68.85 }, { 28.67, 69.58 } } },
        { id = "dm-g469-518", map = 1426, indoor = true, src = "spf", confirmed = false,
          poly = { { 47.58, 53.09 }, { 47.58, 52.85 }, { 47.74, 52.85 }, { 47.74, 52.60 }, { 47.90, 52.60 }, { 47.90, 52.12 }, { 47.74, 52.12 }, { 47.74, 51.63 }, { 47.42, 51.63 }, { 47.42, 51.88 }, { 47.26, 51.88 }, { 47.26, 51.63 }, { 46.77, 51.63 }, { 46.77, 52.36 }, { 46.93, 52.36 }, { 46.93, 52.85 }, { 47.42, 52.85 }, { 47.42, 53.09 } } },
        { id = "dm-g456-522", map = 1426, indoor = true, src = "spf", confirmed = false,
          poly = { { 45.80, 52.36 }, { 45.80, 52.12 }, { 45.96, 52.12 }, { 45.96, 51.63 }, { 45.80, 51.63 }, { 45.80, 51.39 }, { 45.48, 51.39 }, { 45.48, 51.15 }, { 45.16, 51.15 }, { 45.16, 51.63 }, { 44.99, 51.63 }, { 44.99, 52.12 }, { 45.16, 52.12 }, { 45.16, 52.36 } } },
        { id = "dm-g381-537", map = 1426, indoor = true, src = "spf", confirmed = false,
          poly = { { 38.69, 54.54 }, { 38.69, 53.57 }, { 38.04, 53.57 }, { 38.04, 54.06 }, { 38.21, 54.06 }, { 38.21, 54.30 }, { 38.37, 54.30 }, { 38.37, 54.54 } } },
        { id = "dm-g721-530", map = 1426, indoor = true, src = "spf", confirmed = false,
          poly = { { 73.28, 54.30 }, { 73.28, 54.06 }, { 73.44, 54.06 }, { 73.44, 53.57 }, { 73.28, 53.57 }, { 73.28, 53.09 }, { 73.12, 53.09 }, { 73.12, 52.85 }, { 72.79, 52.85 }, { 72.79, 52.60 }, { 72.31, 52.60 }, { 72.31, 52.85 }, { 71.82, 52.85 }, { 71.82, 53.09 }, { 71.99, 53.09 }, { 71.99, 53.57 }, { 72.15, 53.57 }, { 72.15, 53.82 }, { 72.31, 53.82 }, { 72.31, 54.06 }, { 72.47, 54.06 }, { 72.47, 54.30 } } },
    },
}
