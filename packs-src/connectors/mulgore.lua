-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Contains position facts measured on Shortest Path Forever's walking grid (GPL-3.0-or-later), see CREDITS.txt
-- Smart arrow connectors: Mulgore (uiMapID 1412). Format: packs-src\FORMAT.md, section 8.
-- G18 (round 13): every step spot of our routes in this zone that lies under a building's roof or a cave's
-- rock (SPF's ceiling data) gets that building / cave as a room. Its outline follows the building's own covered
-- cells on SPF's grid (8 yd; a cell the street or the open slope also runs through stays out), its door is SPF's
-- own step from the last covered spot (in) to the first open one (out). Own measurement from coordinates (src =
-- "spf"); never another addon's waypoints. All confirmed = false until a tester records them on Forever with
-- /aog rec. Only normal walkable ways: no jumps, no drops that need tricks, nothing out of bounds.
return {
    area = "mulgore",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        -- normal-horde-20-30 gl-acc-96241: a building (3 covered cells)
        { id = "mul-g325-208-in", map = 1412, x = 32.46, y = 20.77, r = 3, kind = "door", inside = "mul-g325-208",
          link = { "mul-g325-208-out" }, src = "spf", confirmed = false },
        { id = "mul-g325-208-out", map = 1412, x = 32.59, y = 20.77, r = 3, kind = "door",
          link = { "mul-g325-208-in" }, src = "spf", confirmed = false },
        -- normal-horde-20-30 gl-acc-96259: a building (17 covered cells)
        { id = "mul-g334-227-in", map = 1412, x = 33.36, y = 22.71, r = 3, kind = "door", inside = "mul-g334-227",
          link = { "mul-g334-227-out" }, src = "spf", confirmed = false },
        -- (routing round 4, 2026-12-13) one outside point on purpose: a 2nd one west at SPF's straight step 33.23,22.71
        -- (the surface 1 yd under the door cell) made the rebaked walks of normal-horde-20-30 start there, run to this
        -- point and fold back west (33.23,22.71 -> 33.36,22.91 -> 33.10,22.71): door hooks 3 -> 9. Put back.
        { id = "mul-g334-227-out", map = 1412, x = 33.36, y = 22.91, r = 3, kind = "door",
          link = { "mul-g334-227-in" }, src = "spf", confirmed = false },
        -- normal-start-mulgore learn: a building (17 covered cells)
        { id = "mul-g462-637-in", map = 1412, x = 46.17, y = 63.66, r = 3, kind = "door", inside = "mul-g462-637",
          link = { "mul-g462-637-out" }, src = "spf", confirmed = false },
        { id = "mul-g462-637-out", map = 1412, x = 46.17, y = 63.46, r = 3, kind = "door",
          link = { "mul-g462-637-in" }, src = "spf", confirmed = false },
        -- normal-start-mulgore nar-acc-96659: a building (12 covered cells)
        { id = "mul-g438-769-in", map = 1412, x = 43.84, y = 76.85, r = 3, kind = "door", inside = "mul-g438-769",
          link = { "mul-g438-769-out" }, src = "spf", confirmed = false },
        { id = "mul-g438-769-out", map = 1412, x = 43.97, y = 76.85, r = 3, kind = "door",
          link = { "mul-g438-769-in" }, src = "spf", confirmed = false },
        -- normal-start-mulgore mul-ti-772: a building (16 covered cells)
        { id = "mul-g347-437-in", map = 1412, x = 34.66, y = 43.67, r = 3, kind = "door", inside = "mul-g347-437",
          link = { "mul-g347-437-out" }, src = "spf", confirmed = false },
        { id = "mul-g347-437-out", map = 1412, x = 34.79, y = 43.48, r = 3, kind = "door",
          link = { "mul-g347-437-in" }, src = "spf", confirmed = false },
        -- normal-start-mulgore mul-obj-765: a building (64 covered cells) - left out (round 13): the straight way from its door to the spot inside isn't walkable (walk_all)
        -- normal-start-mulgore mul-obj-98424: a building (65 covered cells)
        { id = "mul-g594-468-in", map = 1412, x = 59.36, y = 46.78, r = 3, kind = "door", inside = "mul-g594-468",
          link = { "mul-g594-468-out" }, src = "spf", confirmed = false },
        { id = "mul-g594-468-out", map = 1412, x = 59.23, y = 46.97, r = 3, kind = "door",
          link = { "mul-g594-468-in" }, src = "spf", confirmed = false },
    },
    rooms = {
        { id = "mul-g325-208", map = 1412, indoor = true, src = "spf", confirmed = false,
          poly = { { 32.52, 20.87 }, { 32.52, 20.48 }, { 32.26, 20.48 }, { 32.26, 20.68 }, { 32.39, 20.68 }, { 32.39, 20.87 } } },
        { id = "mul-g334-227", map = 1412, indoor = true, src = "spf", confirmed = false,
          poly = { { 33.69, 22.81 }, { 33.69, 22.42 }, { 33.82, 22.42 }, { 33.82, 22.23 }, { 33.69, 22.23 }, { 33.69, 21.84 }, { 33.56, 21.84 }, { 33.56, 22.03 }, { 33.43, 22.03 }, { 33.43, 21.84 }, { 33.30, 21.84 }, { 33.30, 22.23 }, { 33.17, 22.23 }, { 33.17, 22.42 }, { 33.04, 22.42 }, { 33.04, 22.62 }, { 33.30, 22.62 }, { 33.30, 22.81 }, { 33.43, 22.81 }, { 33.43, 22.62 }, { 33.56, 22.62 }, { 33.56, 22.81 } } },
        { id = "mul-g462-637", map = 1412, indoor = true, src = "spf", confirmed = false,
          poly = { { 45.97, 64.73 }, { 45.97, 64.34 }, { 46.10, 64.34 }, { 46.10, 64.14 }, { 46.23, 64.14 }, { 46.23, 63.95 }, { 46.10, 63.95 }, { 46.10, 63.76 }, { 46.23, 63.76 }, { 46.23, 63.56 }, { 45.97, 63.56 }, { 45.97, 63.76 }, { 45.84, 63.76 }, { 45.84, 63.95 }, { 45.72, 63.95 }, { 45.72, 64.34 }, { 45.59, 64.34 }, { 45.59, 64.73 } } },
        { id = "mul-g438-769", map = 1412, indoor = true, src = "spf", confirmed = false,
          poly = { { 43.90, 76.95 }, { 43.90, 76.76 }, { 44.03, 76.76 }, { 44.03, 76.37 }, { 44.16, 76.37 }, { 44.16, 76.18 }, { 43.78, 76.18 }, { 43.78, 76.37 }, { 43.65, 76.37 }, { 43.65, 76.76 }, { 43.52, 76.76 }, { 43.52, 76.95 } } },
        { id = "mul-g347-437", map = 1412, indoor = true, src = "spf", confirmed = false,
          poly = { { 34.72, 43.77 }, { 34.72, 43.19 }, { 34.46, 43.19 }, { 34.46, 42.99 }, { 34.07, 42.99 }, { 34.07, 43.57 }, { 34.20, 43.57 }, { 34.20, 43.77 }, { 34.33, 43.77 }, { 34.33, 43.57 }, { 34.46, 43.57 }, { 34.46, 43.77 } } },
        { id = "mul-g594-468", map = 1412, indoor = true, src = "spf", confirmed = false,
          poly = { { 60.07, 47.84 }, { 60.07, 47.65 }, { 60.20, 47.65 }, { 60.20, 47.45 }, { 60.33, 47.45 }, { 60.33, 47.26 }, { 60.46, 47.26 }, { 60.46, 47.07 }, { 60.59, 47.07 }, { 60.59, 46.68 }, { 60.72, 46.68 }, { 60.72, 46.48 }, { 60.59, 46.48 }, { 60.59, 46.29 }, { 60.46, 46.29 }, { 60.46, 46.10 }, { 60.33, 46.10 }, { 60.33, 45.90 }, { 59.69, 45.90 }, { 59.69, 46.10 }, { 59.56, 46.10 }, { 59.56, 46.29 }, { 59.43, 46.29 }, { 59.43, 46.48 }, { 59.30, 46.48 }, { 59.30, 46.87 }, { 59.56, 46.87 }, { 59.56, 46.68 }, { 59.69, 46.68 }, { 59.69, 46.87 }, { 59.81, 46.87 }, { 59.81, 47.26 }, { 59.56, 47.26 }, { 59.56, 47.45 }, { 59.69, 47.45 }, { 59.69, 47.84 } } },
    },
}
