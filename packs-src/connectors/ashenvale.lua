-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Contains position facts measured on Shortest Path Forever's walking grid (GPL-3.0-or-later), see CREDITS.txt
-- Smart arrow connectors: Ashenvale (uiMapID 1440). Format: packs-src\FORMAT.md, section 8.
-- G18 (round 13; this file: arrow phase 10, 2026-12-07, routes 1-60 and the capitals): every step spot of our routes in this zone that lies under a building's roof or a cave's
-- rock (SPF's ceiling data) gets that building / cave as a room. Its outline follows the building's own covered
-- cells on SPF's grid (8 yd; a cell the street or the open slope also runs through stays out), its door is SPF's
-- own step from the last covered spot (in) to the first open one (out). Own measurement from coordinates (src =
-- "spf"); never another addon's waypoints. All confirmed = false until a tester records them on Forever with
-- /aog rec. Only normal walkable ways: no jumps, no drops that need tricks, nothing out of bounds.
return {
    area = "ashenvale",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        -- normal-alliance-20-30 ash2-start: a building (46 covered cells)
        { id = "ash-g364-494-in", map = 1440, x = 36.45, y = 49.40, r = 3, kind = "door", inside = "ash-g364-494",
          link = { "ash-g364-494-out" }, src = "spf", confirmed = false },
        { id = "ash-g364-494-out", map = 1440, x = 36.59, y = 49.19, r = 3, kind = "door",
          link = { "ash-g364-494-in" }, src = "spf", confirmed = false },
        -- normal-alliance-20-30 ash2-ti-1020: a building (5 covered cells)
        -- (routing round 4, 2026-12-13) the door cell also steps straight out north onto 37.14,51.68 (SPF, same
        -- height): two outside points, the graph takes the one on your side
        { id = "ash-g371-519-in", map = 1440, x = 37.14, y = 51.88, r = 3, kind = "door", inside = "ash-g371-519",
          link = { "ash-g371-519-out", "ash-g371-519-n-out" }, src = "spf", confirmed = false },
        -- (B13 door fix, 2026-12-13) was 37.28,52.09: the walks reached it past the door and hooked back; now SPF's own step out of the door cell the walks reach straight
        { id = "ash-g371-519-out", map = 1440, x = 37.00, y = 52.09, r = 3, kind = "door",
          link = { "ash-g371-519-in" }, src = "spf", confirmed = false },
        { id = "ash-g371-519-n-out", map = 1440, x = 37.14, y = 51.68, r = 3, kind = "door",
          link = { "ash-g371-519-in" }, src = "spf", confirmed = false },
        -- normal-alliance-20-30 ash2-acc-1016: a building (56 covered cells)
        { id = "ash-g498-676-in", map = 1440, x = 49.84, y = 67.62, r = 3, kind = "door", inside = "ash-g498-676",
          link = { "ash-g498-676-out" }, src = "spf", confirmed = false },
        -- (B13 door fix, 2026-12-13) was 49.70,67.41: the walks reached it past the door and hooked back; now SPF's own step out of the door cell the walks reach straight
        { id = "ash-g498-676-out", map = 1440, x = 49.70, y = 67.62, r = 3, kind = "door",
          link = { "ash-g498-676-in" }, src = "spf", confirmed = false },
        -- normal-alliance-20-30 stn-acc-1070: a building (21 covered cells)
        { id = "ash-g347-502-in", map = 1440, x = 34.65, y = 50.23, r = 3, kind = "door", inside = "ash-g347-502",
          link = { "ash-g347-502-out" }, src = "spf", confirmed = false },
        { id = "ash-g347-502-out", map = 1440, x = 34.79, y = 50.02, r = 3, kind = "door",
          link = { "ash-g347-502-in" }, src = "spf", confirmed = false },
        -- normal-alliance-20-30 stn-tunnel: a building (20 covered cells)
        { id = "ash-g422-713-in", map = 1440, x = 42.25, y = 71.35, r = 3, kind = "door", inside = "ash-g422-713",
          link = { "ash-g422-713-out" }, src = "spf", confirmed = false },
        { id = "ash-g422-713-out", map = 1440, x = 42.25, y = 71.14, r = 3, kind = "door",
          link = { "ash-g422-713-in" }, src = "spf", confirmed = false },
        -- normal-horde-20-30 as-ti-6482: a building (17 covered cells)
        { id = "ash-g739-608-in", map = 1440, x = 73.85, y = 60.79, r = 3, kind = "door", inside = "ash-g739-608",
          link = { "ash-g739-608-out" }, src = "spf", confirmed = false },
        { id = "ash-g739-608-out", map = 1440, x = 73.72, y = 60.99, r = 3, kind = "door",
          link = { "ash-g739-608-in" }, src = "spf", confirmed = false },
        -- normal-horde-20-30 as-ti-824: a building (3 covered cells)
        { id = "ash-g117-343-in", map = 1440, x = 11.74, y = 34.28, r = 3, kind = "door", inside = "ash-g117-343",
          link = { "ash-g117-343-out" }, src = "spf", confirmed = false },
        { id = "ash-g117-343-out", map = 1440, x = 11.88, y = 34.49, r = 3, kind = "door",
          link = { "ash-g117-343-in" }, src = "spf", confirmed = false },
        -- normal-horde-20-30 as-obj-6462: a building (22 covered cells)
        { id = "ash-g409-337-in", map = 1440, x = 40.87, y = 33.66, r = 3, kind = "door", inside = "ash-g409-337",
          link = { "ash-g409-337-out" }, src = "spf", confirmed = false },
        { id = "ash-g409-337-out", map = 1440, x = 40.73, y = 33.45, r = 3, kind = "door",
          link = { "ash-g409-337-in" }, src = "spf", confirmed = false },
    },
    rooms = {
        { id = "ash-g364-494", map = 1440, indoor = true, src = "spf", confirmed = false,
          poly = { { 37.21, 50.54 }, { 37.21, 50.12 }, { 37.35, 50.12 }, { 37.35, 49.71 }, { 37.21, 49.71 }, { 37.21, 49.29 }, { 37.35, 49.29 }, { 37.35, 49.09 }, { 37.21, 49.09 }, { 37.21, 48.88 }, { 36.79, 48.88 }, { 36.79, 49.09 }, { 36.66, 49.09 }, { 36.66, 49.29 }, { 36.52, 49.29 }, { 36.52, 49.09 }, { 36.38, 49.09 }, { 36.38, 49.50 }, { 36.24, 49.50 }, { 36.24, 50.12 }, { 36.52, 50.12 }, { 36.52, 50.33 }, { 36.79, 50.33 }, { 36.79, 50.54 } } },
        { id = "ash-g371-519", map = 1440, indoor = true, src = "spf", confirmed = false,
          poly = { { 37.48, 51.99 }, { 37.48, 51.57 }, { 37.21, 51.57 }, { 37.21, 51.78 }, { 37.07, 51.78 }, { 37.07, 51.99 } } },
        { id = "ash-g498-676", map = 1440, indoor = true, src = "spf", confirmed = false,
          poly = { { 50.32, 68.14 }, { 50.32, 67.93 }, { 50.46, 67.93 }, { 50.46, 67.31 }, { 50.60, 67.31 }, { 50.60, 66.90 }, { 50.46, 66.90 }, { 50.46, 66.48 }, { 50.32, 66.48 }, { 50.32, 66.28 }, { 50.18, 66.28 }, { 50.18, 66.07 }, { 50.04, 66.07 }, { 50.04, 66.28 }, { 49.77, 66.28 }, { 49.77, 66.48 }, { 49.91, 66.48 }, { 49.91, 66.69 }, { 49.35, 66.69 }, { 49.35, 66.90 }, { 49.22, 66.90 }, { 49.22, 67.31 }, { 49.77, 67.31 }, { 49.77, 68.14 } } },
        { id = "ash-g347-502", map = 1440, indoor = true, src = "spf", confirmed = false,
          poly = { { 34.72, 50.33 }, { 34.72, 49.92 }, { 35.00, 49.92 }, { 35.00, 49.50 }, { 34.72, 49.50 }, { 34.72, 49.29 }, { 34.31, 49.29 }, { 34.31, 49.50 }, { 34.17, 49.50 }, { 34.17, 50.12 }, { 34.45, 50.12 }, { 34.45, 50.33 } } },
        { id = "ash-g422-713", map = 1440, indoor = true, src = "spf", confirmed = false,
          poly = { { 42.04, 72.49 }, { 42.04, 72.28 }, { 42.18, 72.28 }, { 42.18, 71.87 }, { 42.31, 71.87 }, { 42.31, 71.25 }, { 42.04, 71.25 }, { 42.04, 70.83 }, { 41.90, 70.83 }, { 41.90, 71.66 }, { 41.76, 71.66 }, { 41.76, 72.07 }, { 41.62, 72.07 }, { 41.62, 72.28 }, { 41.90, 72.28 }, { 41.90, 72.49 } } },
        { id = "ash-g739-608", map = 1440, indoor = true, src = "spf", confirmed = false,
          poly = { { 74.20, 61.10 }, { 74.20, 60.89 }, { 74.34, 60.89 }, { 74.34, 60.27 }, { 74.20, 60.27 }, { 74.20, 60.06 }, { 73.79, 60.06 }, { 73.79, 60.27 }, { 73.65, 60.27 }, { 73.65, 60.89 }, { 73.79, 60.89 }, { 73.79, 61.10 } } },
        { id = "ash-g117-343", map = 1440, indoor = true, src = "spf", confirmed = false,
          poly = { { 11.81, 34.38 }, { 11.81, 34.18 }, { 11.40, 34.18 }, { 11.40, 34.38 } } },
        { id = "ash-g409-337", map = 1440, indoor = true, src = "spf", confirmed = false,
          poly = { { 41.07, 34.80 }, { 41.07, 34.59 }, { 41.35, 34.59 }, { 41.35, 34.38 }, { 41.49, 34.38 }, { 41.49, 34.18 }, { 41.35, 34.18 }, { 41.35, 33.76 }, { 41.21, 33.76 }, { 41.21, 33.56 }, { 41.07, 33.56 }, { 41.07, 33.35 }, { 40.80, 33.35 }, { 40.80, 33.56 }, { 40.66, 33.56 }, { 40.66, 33.76 }, { 40.80, 33.76 }, { 40.80, 33.97 }, { 40.93, 33.97 }, { 40.93, 34.59 }, { 40.80, 34.59 }, { 40.80, 34.80 } } },
    },
}
