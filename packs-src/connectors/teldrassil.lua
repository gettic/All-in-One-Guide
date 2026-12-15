-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Contains position facts measured on Shortest Path Forever's walking grid (GPL-3.0-or-later), see CREDITS.txt
-- Smart arrow connectors: Teldrassil (uiMapID 1438). Format: packs-src\FORMAT.md, section 8.
-- G18 (round 13): every step spot of our routes in this zone that lies under a building's roof or a cave's
-- rock (SPF's ceiling data) gets that building / cave as a room. Its outline follows the building's own covered
-- cells on SPF's grid (8 yd; a cell the street or the open slope also runs through stays out), its door is SPF's
-- own step from the last covered spot (in) to the first open one (out). Own measurement from coordinates (src =
-- "spf"); never another addon's waypoints. All confirmed = false until a tester records them on Forever with
-- /aog rec. Only normal walkable ways: no jumps, no drops that need tricks, nothing out of bounds.
return {
    area = "teldrassil",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        -- normal-alliance-20-30 dar2-fly: a building (20 covered cells)
        { id = "tel-g586-938-in", map = 1438, x = 58.59, y = 93.79, r = 3, kind = "door", inside = "tel-g586-938",
          link = { "tel-g586-938-out" }, src = "spf", confirmed = false },
        { id = "tel-g586-938-out", map = 1438, x = 58.43, y = 93.55, r = 3, kind = "door",
          link = { "tel-g586-938-in" }, src = "spf", confirmed = false },
        -- normal-alliance-40-50 dar-ti-3022: a building (24 covered cells)
        { id = "tel-g558-917-in", map = 1438, x = 55.77, y = 91.68, r = 3, kind = "door", inside = "tel-g558-917",
          link = { "tel-g558-917-out" }, src = "spf", confirmed = false },
        -- (B13 door fix, 2026-12-13) was 55.77,91.91: the walks reached it past the door and hooked back; now SPF's own step out of the door cell the walks reach straight
        { id = "tel-g558-917-out", map = 1438, x = 55.93, y = 91.68, r = 3, kind = "door",
          link = { "tel-g558-917-in" }, src = "spf", confirmed = false },
        -- normal-start-teldrassil learn: a building (25 covered cells)
        { id = "tel-g553-565-in", map = 1438, x = 55.30, y = 56.49, r = 3, kind = "door", inside = "tel-g553-565",
          link = { "tel-g553-565-out" }, src = "spf", confirmed = false },
        -- (B13 door fix, 2026-12-13) was 55.30,56.25: the walks reached it past the door and hooked back; now SPF's own step out of the door cell the walks reach straight
        { id = "tel-g553-565-out", map = 1438, x = 55.15, y = 56.49, r = 3, kind = "door",
          link = { "tel-g553-565-in" }, src = "spf", confirmed = false },
        -- normal-start-teldrassil sg-ti-920: a building (27 covered cells) - left out (round 13): the straight way from its door to the spot inside isn't walkable (walk_all)
        -- normal-start-teldrassil tel-obj-483: a building (48 covered cells)
        { id = "tel-g455-591-in", map = 1438, x = 45.45, y = 59.07, r = 3, kind = "door", inside = "tel-g455-591",
          link = { "tel-g455-591-out" }, src = "spf", confirmed = false },
        { id = "tel-g455-591-out", map = 1438, x = 45.45, y = 58.83, r = 3, kind = "door",
          link = { "tel-g455-591-in" }, src = "spf", confirmed = false },
        -- normal-start-teldrassil tel-acc-99053: a building (10 covered cells)
        { id = "tel-g450-588-in", map = 1438, x = 44.98, y = 58.83, r = 3, kind = "door", inside = "tel-g450-588",
          link = { "tel-g450-588-out" }, src = "spf", confirmed = false },
        { id = "tel-g450-588-out", map = 1438, x = 44.98, y = 58.60, r = 3, kind = "door",
          link = { "tel-g450-588-in" }, src = "spf", confirmed = false },
        -- normal-start-teldrassil tel-ti-99053: a building (49 covered cells)
        { id = "tel-g556-595-in", map = 1438, x = 55.61, y = 59.54, r = 3, kind = "door", inside = "tel-g556-595",
          link = { "tel-g556-595-out" }, src = "spf", confirmed = false },
        { id = "tel-g556-595-out", map = 1438, x = 55.61, y = 59.30, r = 3, kind = "door",
          link = { "tel-g556-595-in" }, src = "spf", confirmed = false },
    },
    rooms = {
        { id = "tel-g586-938", map = 1438, indoor = true, src = "spf", confirmed = false,
          poly = { { 58.51, 94.38 }, { 58.51, 94.14 }, { 58.66, 94.14 }, { 58.66, 93.67 }, { 58.19, 93.67 }, { 58.19, 93.44 }, { 58.04, 93.44 }, { 58.04, 93.67 }, { 57.88, 93.67 }, { 57.88, 93.20 }, { 57.57, 93.20 }, { 57.57, 93.91 }, { 57.73, 93.91 }, { 57.73, 94.14 }, { 58.19, 94.14 }, { 58.19, 94.38 } } },
        { id = "tel-g558-917", map = 1438, indoor = true, src = "spf", confirmed = false,
          poly = { { 55.54, 92.73 }, { 55.54, 92.50 }, { 55.69, 92.50 }, { 55.69, 91.79 }, { 55.85, 91.79 }, { 55.85, 91.56 }, { 55.69, 91.56 }, { 55.69, 91.33 }, { 55.54, 91.33 }, { 55.54, 91.09 }, { 55.22, 91.09 }, { 55.22, 91.33 }, { 55.07, 91.33 }, { 55.07, 91.56 }, { 54.91, 91.56 }, { 54.91, 91.79 }, { 55.07, 91.79 }, { 55.07, 92.26 }, { 55.22, 92.26 }, { 55.22, 92.50 }, { 55.38, 92.50 }, { 55.38, 92.73 } } },
        { id = "tel-g553-565", map = 1438, indoor = true, src = "spf", confirmed = false,
          poly = { { 56.01, 57.54 }, { 56.01, 56.84 }, { 55.85, 56.84 }, { 55.85, 56.37 }, { 55.22, 56.37 }, { 55.22, 56.60 }, { 55.07, 56.60 }, { 55.07, 57.31 }, { 55.38, 57.31 }, { 55.38, 57.54 } } },
        { id = "tel-g455-591", map = 1438, indoor = true, src = "spf", confirmed = false,
          poly = { { 44.75, 61.30 }, { 44.75, 60.83 }, { 44.59, 60.83 }, { 44.59, 60.36 }, { 45.06, 60.36 }, { 45.06, 60.59 }, { 45.38, 60.59 }, { 45.38, 60.36 }, { 45.69, 60.36 }, { 45.69, 60.12 }, { 45.84, 60.12 }, { 45.84, 59.42 }, { 45.69, 59.42 }, { 45.69, 58.95 }, { 45.38, 58.95 }, { 45.38, 58.71 }, { 45.22, 58.71 }, { 45.22, 59.18 }, { 45.38, 59.18 }, { 45.38, 59.65 }, { 45.22, 59.65 }, { 45.22, 59.89 }, { 45.06, 59.89 }, { 45.06, 59.65 }, { 44.28, 59.65 }, { 44.28, 60.12 }, { 44.12, 60.12 }, { 44.12, 60.59 }, { 44.28, 60.59 }, { 44.28, 60.83 }, { 44.44, 60.83 }, { 44.44, 61.06 }, { 44.59, 61.06 }, { 44.59, 61.30 } } },
        { id = "tel-g450-588", map = 1438, indoor = true, src = "spf", confirmed = false,
          poly = { { 44.91, 59.18 }, { 44.91, 58.95 }, { 45.06, 58.95 }, { 45.06, 58.71 }, { 44.91, 58.71 }, { 44.91, 58.48 }, { 44.44, 58.48 }, { 44.44, 59.18 } } },
        { id = "tel-g556-595", map = 1438, indoor = true, src = "spf", confirmed = false,
          poly = { { 56.47, 60.59 }, { 56.47, 60.36 }, { 56.63, 60.36 }, { 56.63, 59.42 }, { 56.47, 59.42 }, { 56.47, 58.71 }, { 56.32, 58.71 }, { 56.32, 58.48 }, { 56.16, 58.48 }, { 56.16, 58.71 }, { 56.01, 58.71 }, { 56.01, 58.48 }, { 55.85, 58.48 }, { 55.85, 58.71 }, { 55.69, 58.71 }, { 55.69, 59.42 }, { 55.38, 59.42 }, { 55.38, 60.12 }, { 55.54, 60.12 }, { 55.54, 60.36 }, { 55.69, 60.36 }, { 55.69, 60.12 }, { 56.01, 60.12 }, { 56.01, 60.59 } } },
    },
}
