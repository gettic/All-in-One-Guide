-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Contains position facts measured on Shortest Path Forever's walking grid (GPL-3.0-or-later), see CREDITS.txt
-- Smart arrow connectors: Tirisfal Glades (more) (uiMapID 1420). Format: packs-src\FORMAT.md, section 8.
-- G18 (round 13): every step spot of our routes in this zone that lies under a building's roof or a cave's
-- rock (SPF's ceiling data) gets that building / cave as a room. Its outline follows the building's own covered
-- cells on SPF's grid (8 yd; a cell the street or the open slope also runs through stays out), its door is SPF's
-- own step from the last covered spot (in) to the first open one (out). Own measurement from coordinates (src =
-- "spf"); never another addon's waypoints. All confirmed = false until a tester records them on Forever with
-- /aog rec. Only normal walkable ways: no jumps, no drops that need tricks, nothing out of bounds.
return {
    area = "tirisfal-more",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        -- normal-horde-20-30 sp-pal-acc-91858: a building (48 covered cells)
        { id = "tir-g216-443-in", map = 1420, x = 21.59, y = 44.27, r = 3, kind = "door", inside = "tir-g216-443",
          link = { "tir-g216-443-out" }, src = "spf", confirmed = false },
        { id = "tir-g216-443-out", map = 1420, x = 21.41, y = 44.54, r = 3, kind = "door",
          link = { "tir-g216-443-in" }, src = "spf", confirmed = false },
        -- normal-start-tirisfal learn: a building (21 covered cells)
        { id = "tir-g618-530-in", map = 1420, x = 61.76, y = 52.99, r = 3, kind = "door", inside = "tir-g618-530",
          link = { "tir-g618-530-out" }, src = "spf", confirmed = false },
        { id = "tir-g618-530-out", map = 1420, x = 61.93, y = 53.26, r = 3, kind = "door",
          link = { "tir-g618-530-in" }, src = "spf", confirmed = false },
        -- (round 14) its west door: SPF's own step in, the shortest way from the innkeeper's spot out
        { id = "tir-g618-530-w-in", map = 1420, x = 61.58, y = 52.73, r = 3, kind = "door", inside = "tir-g618-530",
          link = { "tir-g618-530-w-out" }, src = "spf", confirmed = false },
        { id = "tir-g618-530-w-out", map = 1420, x = 61.41, y = 52.99, r = 3, kind = "door",
          link = { "tir-g618-530-w-in" }, src = "spf", confirmed = false },
        -- normal-start-tirisfal war: a building (14 covered cells); round 14: its east door on SPF's own step into the
        -- hall (the old inner point was a side corner the hall can't be walked from)
        { id = "tir-g327-657-in", map = 1420, x = 32.51, y = 65.94, r = 3, kind = "door", inside = "tir-g327-657",
          link = { "tir-g327-657-out" }, src = "spf", confirmed = false },
        { id = "tir-g327-657-out", map = 1420, x = 32.69, y = 65.94, r = 3, kind = "door",
          link = { "tir-g327-657-in" }, src = "spf", confirmed = false },
        -- (round 14) its south door: SPF's own step in, the shortest way from the trainer's spot out
        { id = "tir-g327-657-s-in", map = 1420, x = 32.16, y = 65.94, r = 3, kind = "door", inside = "tir-g327-657",
          link = { "tir-g327-657-s-out" }, src = "spf", confirmed = false },
        -- (B13 door fix, 2026-12-13) was 32.16,66.21: the walks reached it past the door and hooked back; now SPF's own step out of the door cell the walks reach straight
        { id = "tir-g327-657-s-out", map = 1420, x = 31.98, y = 65.94, r = 3, kind = "door",
          link = { "tir-g327-657-s-in" }, src = "spf", confirmed = false },
        -- normal-start-tirisfal br-ti-365: a building (9 covered cells)
        { id = "tir-g595-525-in", map = 1420, x = 59.47, y = 52.47, r = 3, kind = "door", inside = "tir-g595-525",
          link = { "tir-g595-525-out" }, src = "spf", confirmed = false },
        { id = "tir-g595-525-out", map = 1420, x = 59.64, y = 52.20, r = 3, kind = "door",
          link = { "tir-g595-525-in" }, src = "spf", confirmed = false },
        -- normal-start-tirisfal br-acc-358: a building (18 covered cells)
        -- (routing round 4, 2026-12-13) the doorway opens south AND west (SPF: the door cell steps straight out onto
        -- 61.05,51.94 and 60.88,51.67, same floor, open): two outside points, the graph takes the one on your side (br-acc-398
        -- / br-ti-398 came from the west and hooked round the south point)
        { id = "tir-g611-517-in", map = 1420, x = 61.05, y = 51.67, r = 3, kind = "door", inside = "tir-g611-517",
          link = { "tir-g611-517-out", "tir-g611-517-w-out" }, src = "spf", confirmed = false },
        { id = "tir-g611-517-w-out", map = 1420, x = 60.88, y = 51.67, r = 3, kind = "door",
          link = { "tir-g611-517-in" }, src = "spf", confirmed = false },
        -- (B13 door fix, 2026-12-13) was 61.23,51.41: the walks reached it past the door and hooked back; now SPF's own step out of the door cell the walks reach straight
        { id = "tir-g611-517-out", map = 1420, x = 61.05, y = 51.94, r = 3, kind = "door",
          link = { "tir-g611-517-in" }, src = "spf", confirmed = false },
    },
    rooms = {
        { id = "tir-g216-443", map = 1420, indoor = true, src = "spf", confirmed = false,
          poly = { { 22.38, 46.26 }, { 22.38, 45.73 }, { 22.56, 45.73 }, { 22.56, 45.20 }, { 22.73, 45.20 }, { 22.73, 44.67 }, { 22.56, 44.67 }, { 22.56, 44.41 }, { 22.20, 44.41 }, { 22.20, 44.14 }, { 22.03, 44.14 }, { 22.03, 43.88 }, { 21.85, 43.88 }, { 21.85, 43.61 }, { 21.50, 43.61 }, { 21.50, 44.67 }, { 21.32, 44.67 }, { 21.32, 45.46 }, { 21.50, 45.46 }, { 21.50, 45.73 }, { 21.85, 45.73 }, { 21.85, 45.99 }, { 22.03, 45.99 }, { 22.03, 46.26 } } },
        { id = "tir-g618-530", map = 1420, indoor = true, src = "spf", confirmed = false,
          poly = { { 62.02, 53.13 }, { 62.02, 52.60 }, { 62.20, 52.60 }, { 62.20, 52.07 }, { 62.02, 52.07 }, { 62.02, 51.81 }, { 61.85, 51.81 }, { 61.85, 51.54 }, { 61.49, 51.54 }, { 61.49, 52.33 }, { 61.32, 52.33 }, { 61.32, 52.86 }, { 61.49, 52.86 }, { 61.49, 53.13 } } },
        { id = "tir-g327-657", map = 1420, indoor = true, src = "spf", confirmed = false,
          poly = { { 32.42, 66.61 }, { 32.42, 66.08 }, { 32.60, 66.08 }, { 32.60, 65.81 }, { 32.77, 65.81 }, { 32.77, 65.28 }, { 32.42, 65.28 }, { 32.42, 65.02 }, { 32.25, 65.02 }, { 32.25, 65.28 }, { 32.07, 65.28 }, { 32.07, 66.08 }, { 32.25, 66.08 }, { 32.25, 66.61 } } },
        { id = "tir-g595-525", map = 1420, indoor = true, src = "spf", confirmed = false,
          poly = { { 60.08, 52.86 }, { 60.08, 52.07 }, { 59.91, 52.07 }, { 59.91, 52.33 }, { 59.56, 52.33 }, { 59.56, 52.07 }, { 59.38, 52.07 }, { 59.38, 52.60 }, { 59.56, 52.60 }, { 59.56, 52.86 } } },
        { id = "tir-g611-517", map = 1420, indoor = true, src = "spf", confirmed = false,
          poly = { { 61.14, 51.81 }, { 61.14, 51.01 }, { 61.32, 51.01 }, { 61.32, 50.48 }, { 61.14, 50.48 }, { 61.14, 50.22 }, { 60.44, 50.22 }, { 60.44, 50.75 }, { 60.79, 50.75 }, { 60.79, 51.01 }, { 60.61, 51.01 }, { 60.61, 51.28 }, { 60.79, 51.28 }, { 60.79, 51.54 }, { 60.96, 51.54 }, { 60.96, 51.81 } } },
    },
}
