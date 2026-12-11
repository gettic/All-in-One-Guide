-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Contains position facts measured on Shortest Path Forever's walking grid (GPL-3.0-or-later), see CREDITS.txt
-- Smart arrow connectors: the Barrens (uiMapID 1413). Format: packs-src\FORMAT.md, section 8.
-- G18 (round 13; this file: arrow phase 10, 2026-12-07, routes 1-60 and the capitals): every step spot of our routes in this zone that lies under a building's roof or a cave's
-- rock (SPF's ceiling data) gets that building / cave as a room. Its outline follows the building's own covered
-- cells on SPF's grid (8 yd; a cell the street or the open slope also runs through stays out), its door is SPF's
-- own step from the last covered spot (in) to the first open one (out). Own measurement from coordinates (src =
-- "spf"); never another addon's waypoints. All confirmed = false until a tester records them on Forever with
-- /aog rec. Only normal walkable ways: no jumps, no drops that need tricks, nothing out of bounds.
return {
    area = "barrens-g18",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        -- normal-horde-1-20 wc-obj-1486: a building (38 covered cells)
        { id = "bar-g474-338-in", map = 1413, x = 47.45, y = 33.82, r = 3, kind = "door", inside = "bar-g474-338",
          link = { "bar-g474-338-out" }, src = "spf", confirmed = false },
        { id = "bar-g474-338-out", map = 1413, x = 47.37, y = 33.82, r = 3, kind = "door",
          link = { "bar-g474-338-in" }, src = "spf", confirmed = false },
        -- normal-horde-1-20 bar-acc-870@npc: a building (3 covered cells)
        { id = "bar-g522-320-in", map = 1413, x = 52.24, y = 32.05, r = 3, kind = "door", inside = "bar-g522-320",
          link = { "bar-g522-320-out" }, src = "spf", confirmed = false },
        { id = "bar-g522-320-out", map = 1413, x = 52.32, y = 31.93, r = 3, kind = "door",
          link = { "bar-g522-320-in" }, src = "spf", confirmed = false },
        -- (phase 10, by hand from SPF's grid) normal-horde-1-20 bar-acc-850: Regthar Deathgate's raised floor under its roof
        -- (one covered cell z97; its only walk step out is west onto the platform z100; under it a crawl space z91)
        { id = "bar-g453-284-in", map = 1413, x = 45.33, y = 28.40, r = 3, kind = "door", inside = "bar-g453-284",
          link = { "bar-g453-284-out" }, src = "spf", confirmed = false },
        { id = "bar-g453-284-out", map = 1413, x = 45.25, y = 28.40, r = 3, kind = "door",
          link = { "bar-g453-284-in" }, src = "spf", confirmed = false },
    },
    rooms = {
        { id = "bar-g474-338", map = 1413, indoor = true, src = "spf", confirmed = false,
          poly = { { 47.57, 34.23 }, { 47.57, 34.11 }, { 47.65, 34.11 }, { 47.65, 33.88 }, { 47.57, 33.88 }, { 47.57, 33.76 }, { 47.65, 33.76 }, { 47.65, 33.52 }, { 47.57, 33.52 }, { 47.57, 33.40 }, { 47.72, 33.40 }, { 47.72, 33.29 }, { 47.65, 33.29 }, { 47.65, 33.17 }, { 47.57, 33.17 }, { 47.57, 33.05 }, { 47.49, 33.05 }, { 47.49, 32.93 }, { 47.33, 32.93 }, { 47.33, 33.29 }, { 47.25, 33.29 }, { 47.25, 33.76 }, { 47.41, 33.76 }, { 47.41, 33.99 }, { 47.49, 33.99 }, { 47.49, 34.11 }, { 47.41, 34.11 }, { 47.41, 34.23 } } },
        { id = "bar-g522-320", map = 1413, indoor = true, src = "spf", confirmed = false,
          poly = { { 52.28, 32.11 }, { 52.28, 31.75 }, { 52.20, 31.75 }, { 52.20, 32.11 } } },
        { id = "bar-g453-284", map = 1413, indoor = true, src = "spf", confirmed = false,
          poly = { { 45.29, 28.36 }, { 45.37, 28.36 }, { 45.37, 28.44 }, { 45.29, 28.44 } } },
    },
}
