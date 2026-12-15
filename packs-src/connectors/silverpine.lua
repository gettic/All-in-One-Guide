-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Contains position facts measured on Shortest Path Forever's walking grid (GPL-3.0-or-later), see CREDITS.txt
-- Smart arrow connectors: Silverpine Forest (uiMapID 1421). Format: packs-src\FORMAT.md, section 8.
-- G18 (round 13): every step spot of our routes in this zone that lies under a building's roof or a cave's
-- rock (SPF's ceiling data) gets that building / cave as a room. Its outline follows the building's own covered
-- cells on SPF's grid (8 yd; a cell the street or the open slope also runs through stays out), its door is SPF's
-- own step from the last covered spot (in) to the first open one (out). Own measurement from coordinates (src =
-- "spf"); never another addon's waypoints. All confirmed = false until a tester records them on Forever with
-- /aog rec. Only normal walkable ways: no jumps, no drops that need tricks, nothing out of bounds.
return {
    area = "silverpine",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        -- normal-horde-20-30 sp-acc-493: a building (21 covered cells)
        { id = "sp-g428-409-in", map = 1421, x = 42.82, y = 40.91, r = 3, kind = "door", inside = "sp-g428-409",
          link = { "sp-g428-409-out" }, src = "spf", confirmed = false },
        { id = "sp-g428-409-out", map = 1421, x = 42.82, y = 40.63, r = 3, kind = "door",
          link = { "sp-g428-409-in" }, src = "spf", confirmed = false },
        -- (round 15) the crypt under it (z 105, the Sepulcher's lower hall, sp-pal-ti-91858): its own way down from the
        -- open ground on the south-west (z 126), SPF's step down at 42.82,41.20 -> 43.01,40.91 (the building's door
        -- above leads to the upper floor only)
        -- (routing round 4, 2026-12-13) the crypt door shares the building's room (2-D outlines can't hold the crypt
        -- apart: its ramp runs under the inn's main hall, sp-acc-493's NPC stands over it), so the graph took it for a
        -- way into the whole building: the walk to the innkeeper (spf-bind) went down into the crypt and back out. Its
        -- link now costs 150 yd each way: every goal of the building is led in by the north / east doors; the crypt
        -- way stays in the graph only as the last way in
        { id = "sp-g428-409-crypt-in", map = 1421, x = 43.01, y = 40.91, r = 3, kind = "door", hint = "VIA_CRYPT_IN",
          inside = "sp-g428-409", link = { { "sp-g428-409-crypt-out", cost = 150 } }, src = "spf", confirmed = false },
        -- (B13 door fix, 2026-12-13) was 42.82,41.25, inside the building's outline (the arrow took you for inside
        -- already); now SPF's next open cell south (z 126), just outside it
        { id = "sp-g428-409-crypt-out", map = 1421, x = 42.82, y = 41.48, r = 3, kind = "door",
          link = { { "sp-g428-409-crypt-in", cost = 150 } }, src = "spf", confirmed = false },
        -- (round 18) its open east side (spf-acc-443, NPC 1952 at 43.5,40.9 z126): SPF's step from the first open spot
        -- 43.76,40.91 (z126) to 43.57,40.91 (z126, in the outline, no roof); the ground floor runs on to the north door
        { id = "sp-g428-409-east-in", map = 1421, x = 43.57, y = 40.91, r = 3, kind = "door", inside = "sp-g428-409",
          link = { "sp-g428-409-east-out" }, src = "spf", confirmed = false },
        { id = "sp-g428-409-east-out", map = 1421, x = 43.76, y = 40.91, r = 3, kind = "door",
          link = { "sp-g428-409-east-in" }, src = "spf", confirmed = false },
        -- normal-horde-20-30 sp-pal-ti-91861: a building (44 covered cells) - left out (round 13): the straight way from its door to the spot inside isn't walkable (walk_all)
        -- normal-start-tirisfal spf-acc-91920: a building (15 covered cells)
        { id = "sp-g532-122-in", map = 1421, x = 53.24, y = 12.20, r = 3, kind = "door", inside = "sp-g532-122",
          link = { "sp-g532-122-out" }, src = "spf", confirmed = false },
        { id = "sp-g532-122-out", map = 1421, x = 53.43, y = 12.20, r = 3, kind = "door",
          link = { "sp-g532-122-in" }, src = "spf", confirmed = false },
        -- normal-start-tirisfal spf-obj-452: a building (20 covered cells)
        { id = "sp-g460-742-in", map = 1421, x = 46.04, y = 74.18, r = 3, kind = "door", inside = "sp-g460-742",
          link = { "sp-g460-742-out" }, src = "spf", confirmed = false },
        { id = "sp-g460-742-out", map = 1421, x = 45.85, y = 73.89, r = 3, kind = "door",
          link = { "sp-g460-742-in" }, src = "spf", confirmed = false },
    },
    rooms = {
        { id = "sp-g428-409", map = 1421, indoor = true, src = "spf", confirmed = false,
          poly = { { 43.48, 41.63 }, { 43.48, 41.06 }, { 43.67, 41.06 }, { 43.67, 40.77 }, { 43.48, 40.77 }, { 43.48, 40.20 }, { 42.91, 40.20 }, { 42.91, 40.77 }, { 42.53, 40.77 }, { 42.53, 41.63 }, { 42.72, 41.63 }, { 42.72, 41.34 }, { 42.91, 41.34 }, { 42.91, 41.63 } } },
        { id = "sp-g532-122", map = 1421, indoor = true, src = "spf", confirmed = false,
          poly = { { 53.71, 13.48 }, { 53.71, 12.34 }, { 53.33, 12.34 }, { 53.33, 12.06 }, { 53.14, 12.06 }, { 53.14, 12.63 }, { 52.96, 12.63 }, { 52.96, 13.20 }, { 53.14, 13.20 }, { 53.14, 13.48 } } },
        { id = "sp-g460-742", map = 1421, indoor = true, src = "spf", confirmed = false,
          poly = { { 46.70, 74.89 }, { 46.70, 73.18 }, { 46.32, 73.18 }, { 46.32, 73.47 }, { 46.13, 73.47 }, { 46.13, 73.75 }, { 45.94, 73.75 }, { 45.94, 74.32 }, { 45.75, 74.32 }, { 45.75, 74.60 }, { 46.13, 74.60 }, { 46.13, 74.89 } } },
    },
}
