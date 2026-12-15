-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Contains position facts measured on Shortest Path Forever's walking grid (GPL-3.0-or-later), see CREDITS.txt
-- Smart arrow connectors: the Barrens (uiMapID 1413). Format: packs-src\FORMAT.md, section 8.
-- G18 (round 13): every step spot of our routes in this zone that lies under a building's roof or a cave's
-- rock (SPF's ceiling data) gets that building / cave as a room. Its outline follows the building's own covered
-- cells on SPF's grid (8 yd; a cell the street or the open slope also runs through stays out), its door is SPF's
-- own step from the last covered spot (in) to the first open one (out). Own measurement from coordinates (src =
-- "spf"); never another addon's waypoints. All confirmed = false until a tester records them on Forever with
-- /aog rec. Only normal walkable ways: no jumps, no drops that need tricks, nothing out of bounds.
return {
    area = "barrens",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        -- normal-alliance-30-40 war3-ti-1718: a building (10 covered cells)
        { id = "bar-g687-493-in", map = 1413, x = 68.74, y = 49.25, r = 3, kind = "door", inside = "bar-g687-493",
          link = { "bar-g687-493-out" }, src = "spf", confirmed = false },
        { id = "bar-g687-493-out", map = 1413, x = 68.66, y = 49.13, r = 3, kind = "door",
          link = { "bar-g687-493-in" }, src = "spf", confirmed = false },
        -- normal-horde-1-20 hearth1: a building (15 covered cells)
        { id = "bar-g520-300-in", map = 1413, x = 52.01, y = 30.05, r = 3, kind = "door", inside = "bar-g520-300",
          link = { "bar-g520-300-out" }, src = "spf", confirmed = false },
        { id = "bar-g520-300-out", map = 1413, x = 51.93, y = 30.16, r = 3, kind = "door",
          link = { "bar-g520-300-in" }, src = "spf", confirmed = false },
        -- normal-horde-1-20 bar-acc-871: a building (14 covered cells)
        { id = "bar-g517-311-in", map = 1413, x = 51.69, y = 31.11, r = 3, kind = "door", inside = "bar-g517-311",
          link = { "bar-g517-311-out", "bar-g517-311-e-out" }, src = "spf", confirmed = false },
        { id = "bar-g517-311-out", map = 1413, x = 51.77, y = 30.99, r = 3, kind = "door",
          link = { "bar-g517-311-in" }, src = "spf", confirmed = false },
        -- (routing round 4, 2026-12-13) the door cell also steps straight out east onto 51.77,31.11 (SPF, same
        -- height): two outside points, the graph takes the one on your side
        { id = "bar-g517-311-e-out", map = 1413, x = 51.77, y = 31.11, r = 3, kind = "door",
          link = { "bar-g517-311-in" }, src = "spf", confirmed = false },
        -- normal-horde-1-20 bar-acc-865: a building (3 covered cells)
        { id = "bar-g623-375-in", map = 1413, x = 62.30, y = 37.47, r = 3, kind = "door", inside = "bar-g623-375",
          link = { "bar-g623-375-out" }, src = "spf", confirmed = false },
        { id = "bar-g623-375-out", map = 1413, x = 62.22, y = 37.59, r = 3, kind = "door",
          link = { "bar-g623-375-in" }, src = "spf", confirmed = false },
        -- normal-horde-1-20 wc-obj-1486: a building (38 covered cells) - left out (round 13): the straight way from its door to the spot inside isn't walkable (walk_all)
        -- normal-horde-1-20 bar2-ti-6541: a building (13 covered cells)
        { id = "bar-g482-51-in", map = 1413, x = 48.16, y = 5.07, r = 3, kind = "door", inside = "bar-g482-51",
          link = { "bar-g482-51-out" }, src = "spf", confirmed = false },
        { id = "bar-g482-51-out", map = 1413, x = 48.08, y = 5.07, r = 3, kind = "door",
          link = { "bar-g482-51-in" }, src = "spf", confirmed = false },
        -- normal-horde-20-30 xr-acc-868: a building (2 covered cells)
        { id = "bar-g510-298-in", map = 1413, x = 50.98, y = 29.81, r = 3, kind = "door", inside = "bar-g510-298",
          link = { "bar-g510-298-out" }, src = "spf", confirmed = false },
        { id = "bar-g510-298-out", map = 1413, x = 51.06, y = 29.69, r = 3, kind = "door",
          link = { "bar-g510-298-in" }, src = "spf", confirmed = false },
        -- normal-horde-20-30 bs-bind: a building (18 covered cells)
        { id = "bar-g457-591-in", map = 1413, x = 45.72, y = 59.15, r = 3, kind = "door", inside = "bar-g457-591",
          link = { "bar-g457-591-out" }, src = "spf", confirmed = false },
        -- (B13 door fix, 2026-12-13) was 45.80,59.03: the walks reached it past the door and hooked back; now SPF's own step out of the door cell the walks reach straight
        { id = "bar-g457-591-out", map = 1413, x = 45.72, y = 59.27, r = 3, kind = "door",
          link = { "bar-g457-591-in" }, src = "spf", confirmed = false },
        -- normal-horde-20-30 bs-obj-878: a building (3 covered cells)
        { id = "bar-g470-535-in", map = 1413, x = 46.98, y = 53.49, r = 3, kind = "door", inside = "bar-g470-535",
          link = { "bar-g470-535-out" }, src = "spf", confirmed = false },
        { id = "bar-g470-535-out", map = 1413, x = 47.06, y = 53.49, r = 3, kind = "door",
          link = { "bar-g470-535-in" }, src = "spf", confirmed = false },
        -- normal-horde-20-30 bs-sha-ti-1530: a building (3 covered cells)
        { id = "bar-g434-774-in", map = 1413, x = 43.36, y = 77.41, r = 3, kind = "door", inside = "bar-g434-774",
          link = { "bar-g434-774-out" }, src = "spf", confirmed = false },
        { id = "bar-g434-774-out", map = 1413, x = 43.44, y = 77.29, r = 3, kind = "door",
          link = { "bar-g434-774-in" }, src = "spf", confirmed = false },
        -- normal-horde-20-30 bs-obj-846: a building (77 covered cells) - left out (round 13): the straight way from its door to the spot inside isn't walkable (walk_all)
        -- normal-horde-20-30 ms-rog-obj-2478: a building (28 covered cells)
        { id = "bar-g548-54-in", map = 1413, x = 54.83, y = 5.42, r = 3, kind = "door", inside = "bar-g548-54",
          link = { "bar-g548-54-out" }, src = "spf", confirmed = false },
        -- (B13 door fix, 2026-12-13) was 54.91,5.42: the walks reached it past the door and hooked back; now SPF's own step out of the door cell the walks reach straight
        { id = "bar-g548-54-out", map = 1413, x = 54.83, y = 5.30, r = 3, kind = "door",
          link = { "bar-g548-54-in" }, src = "spf", confirmed = false },
        -- normal-horde-30-40 rt3-ti-1178: a building (6 covered cells)
        { id = "bar-g628-363-in", map = 1413, x = 62.77, y = 36.29, r = 3, kind = "door", inside = "bar-g628-363",
          link = { "bar-g628-363-out" }, src = "spf", confirmed = false },
        { id = "bar-g628-363-out", map = 1413, x = 62.77, y = 36.41, r = 3, kind = "door",
          link = { "bar-g628-363-in" }, src = "spf", confirmed = false },
    },
    rooms = {
        { id = "bar-g687-493", map = 1413, indoor = true, src = "spf", confirmed = false,
          poly = { { 68.78, 49.43 }, { 68.78, 49.19 }, { 68.39, 49.19 }, { 68.39, 49.43 } } },
        { id = "bar-g520-300", map = 1413, indoor = true, src = "spf", confirmed = false,
          poly = { { 52.05, 30.22 }, { 52.05, 30.10 }, { 52.12, 30.10 }, { 52.12, 29.63 }, { 52.05, 29.63 }, { 52.05, 29.52 }, { 51.97, 29.52 }, { 51.97, 29.63 }, { 51.81, 29.63 }, { 51.81, 30.10 }, { 51.97, 30.10 }, { 51.97, 30.22 } } },
        { id = "bar-g517-311", map = 1413, indoor = true, src = "spf", confirmed = false,
          poly = { { 51.73, 31.28 }, { 51.73, 30.81 }, { 51.50, 30.81 }, { 51.50, 30.93 }, { 51.42, 30.93 }, { 51.42, 31.17 }, { 51.50, 31.17 }, { 51.50, 31.28 } } },
        { id = "bar-g623-375", map = 1413, indoor = true, src = "spf", confirmed = false,
          poly = { { 62.34, 37.65 }, { 62.34, 37.41 }, { 62.18, 37.41 }, { 62.18, 37.53 }, { 62.26, 37.53 }, { 62.26, 37.65 } } },
        { id = "bar-g482-51", map = 1413, indoor = true, src = "spf", confirmed = false,
          poly = { { 48.27, 5.48 }, { 48.27, 5.13 }, { 48.20, 5.13 }, { 48.20, 5.01 }, { 48.12, 5.01 }, { 48.12, 5.13 }, { 47.96, 5.13 }, { 47.96, 5.48 } } },
        { id = "bar-g510-298", map = 1413, indoor = true, src = "spf", confirmed = false,
          poly = { { 51.10, 29.87 }, { 51.10, 29.75 }, { 50.95, 29.75 }, { 50.95, 29.87 } } },
        { id = "bar-g457-591", map = 1413, indoor = true, src = "spf", confirmed = false,
          poly = { { 45.68, 59.33 }, { 45.68, 59.21 }, { 45.76, 59.21 }, { 45.76, 58.97 }, { 45.68, 58.97 }, { 45.68, 58.85 }, { 45.60, 58.85 }, { 45.60, 58.74 }, { 45.45, 58.74 }, { 45.45, 58.62 }, { 45.37, 58.62 }, { 45.37, 58.74 }, { 45.29, 58.74 }, { 45.29, 58.85 }, { 45.37, 58.85 }, { 45.37, 59.09 }, { 45.53, 59.09 }, { 45.53, 59.21 }, { 45.60, 59.21 }, { 45.60, 59.33 } } },
        { id = "bar-g470-535", map = 1413, indoor = true, src = "spf", confirmed = false,
          poly = { { 46.94, 53.67 }, { 46.94, 53.55 }, { 47.02, 53.55 }, { 47.02, 53.43 }, { 46.86, 53.43 }, { 46.86, 53.67 } } },
        { id = "bar-g434-774", map = 1413, indoor = true, src = "spf", confirmed = false,
          poly = { { 43.48, 77.47 }, { 43.48, 77.35 }, { 43.25, 77.35 }, { 43.25, 77.47 } } },
        { id = "bar-g548-54", map = 1413, indoor = true, src = "spf", confirmed = false,
          poly = { { 54.72, 6.07 }, { 54.72, 5.95 }, { 54.95, 5.95 }, { 54.95, 5.83 }, { 55.03, 5.83 }, { 55.03, 5.72 }, { 54.95, 5.72 }, { 54.95, 5.48 }, { 54.87, 5.48 }, { 54.87, 5.36 }, { 54.56, 5.36 }, { 54.56, 5.60 }, { 54.48, 5.60 }, { 54.48, 5.83 }, { 54.56, 5.83 }, { 54.56, 5.95 }, { 54.64, 5.95 }, { 54.64, 6.07 } } },
        { id = "bar-g628-363", map = 1413, indoor = true, src = "spf", confirmed = false,
          poly = { { 62.73, 36.47 }, { 62.73, 36.35 }, { 62.81, 36.35 }, { 62.81, 36.11 }, { 62.65, 36.11 }, { 62.65, 36.23 }, { 62.57, 36.23 }, { 62.57, 36.35 }, { 62.65, 36.35 }, { 62.65, 36.47 } } },
    },
}
