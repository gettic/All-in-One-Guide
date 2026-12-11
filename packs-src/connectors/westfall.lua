-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Contains position facts measured on Shortest Path Forever's walking grid (GPL-3.0-or-later), see CREDITS.txt
-- Smart arrow connectors: Westfall (uiMapID 1436). Format: packs-src\FORMAT.md, section 8.
-- G18 (round 13; this file: arrow phase 10, 2026-12-07, routes 1-60 and the capitals): every step spot of our routes in this zone that lies under a building's roof or a cave's
-- rock (SPF's ceiling data) gets that building / cave as a room. Its outline follows the building's own covered
-- cells on SPF's grid (8 yd; a cell the street or the open slope also runs through stays out), its door is SPF's
-- own step from the last covered spot (in) to the first open one (out). Own measurement from coordinates (src =
-- "spf"); never another addon's waypoints. All confirmed = false until a tester records them on Forever with
-- /aog rec. Only normal walkable ways: no jumps, no drops that need tricks, nothing out of bounds.
return {
    area = "westfall",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        -- normal-alliance-1-20 wfl-ti-36: a building (14 covered cells)
        { id = "wfl-g567-302-in", map = 1436, x = 56.75, y = 30.24, r = 3, kind = "door", inside = "wfl-g567-302",
          link = { "wfl-g567-302-out" }, src = "spf", confirmed = false },
        { id = "wfl-g567-302-out", map = 1436, x = 56.52, y = 29.90, r = 3, kind = "door",
          link = { "wfl-g567-302-in" }, src = "spf", confirmed = false },
        -- normal-alliance-1-20 wfl-acc-92742: a building (6 covered cells)
        { id = "wfl-g527-531-in", map = 1436, x = 52.65, y = 53.10, r = 3, kind = "door", inside = "wfl-g527-531",
          link = { "wfl-g527-531-out" }, src = "spf", confirmed = false },
        { id = "wfl-g527-531-out", map = 1436, x = 52.65, y = 53.44, r = 3, kind = "door",
          link = { "wfl-g527-531-in" }, src = "spf", confirmed = false },
        -- normal-alliance-1-20 wfl-obj-64: a building (2 covered cells)
        { id = "wfl-g495-190-in", map = 1436, x = 49.47, y = 18.98, r = 3, kind = "door", inside = "wfl-g495-190",
          link = { "wfl-g495-190-out" }, src = "spf", confirmed = false },
        { id = "wfl-g495-190-out", map = 1436, x = 49.70, y = 19.32, r = 3, kind = "door",
          link = { "wfl-g495-190-in" }, src = "spf", confirmed = false },
        -- normal-alliance-1-20 wfl-acc-153: a building (25 covered cells)
        { id = "wfl-g542-531-in", map = 1436, x = 54.25, y = 53.10, r = 3, kind = "door", inside = "wfl-g542-531",
          link = { "wfl-g542-531-out" }, src = "spf", confirmed = false },
        { id = "wfl-g542-531-out", map = 1436, x = 54.02, y = 52.76, r = 3, kind = "door",
          link = { "wfl-g542-531-in" }, src = "spf", confirmed = false },
    },
    rooms = {
        { id = "wfl-g567-302", map = 1436, indoor = true, src = "spf", confirmed = false,
          poly = { { 56.41, 31.43 }, { 56.41, 31.09 }, { 56.63, 31.09 }, { 56.63, 30.75 }, { 56.86, 30.75 }, { 56.86, 30.07 }, { 55.95, 30.07 }, { 55.95, 30.41 }, { 55.72, 30.41 }, { 55.72, 30.75 }, { 55.95, 30.75 }, { 55.95, 31.43 } } },
        { id = "wfl-g527-531", map = 1436, indoor = true, src = "spf", confirmed = false,
          poly = { { 52.54, 53.61 }, { 52.54, 53.27 }, { 52.77, 53.27 }, { 52.77, 52.93 }, { 52.54, 52.93 }, { 52.54, 52.59 }, { 52.31, 52.59 }, { 52.31, 52.93 }, { 51.86, 52.93 }, { 51.86, 53.27 }, { 52.31, 53.27 }, { 52.31, 53.61 } } },
        { id = "wfl-g495-190", map = 1436, indoor = true, src = "spf", confirmed = false,
          poly = { { 49.58, 19.49 }, { 49.58, 18.81 }, { 49.36, 18.81 }, { 49.36, 19.49 } } },
        { id = "wfl-g542-531", map = 1436, indoor = true, src = "spf", confirmed = false,
          poly = { { 54.36, 54.98 }, { 54.36, 54.63 }, { 54.59, 54.63 }, { 54.59, 54.29 }, { 54.81, 54.29 }, { 54.81, 53.95 }, { 54.59, 53.95 }, { 54.59, 52.93 }, { 53.68, 52.93 }, { 53.68, 53.27 }, { 53.45, 53.27 }, { 53.45, 54.29 }, { 53.68, 54.29 }, { 53.68, 54.63 }, { 54.13, 54.63 }, { 54.13, 54.98 } } },
    },
}
