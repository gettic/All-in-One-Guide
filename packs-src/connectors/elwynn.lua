-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Contains position facts from CMaNGOS classic-db (GPL-3.0) and from Shortest Path Forever's walking grid
-- (GPL-3.0-or-later), see CREDITS.txt
-- Smart arrow connectors: Northshire Valley and Elwynn Forest (uiMapID 1429). Format: packs-src\FORMAT.md,
-- section 8. src = "own": our own estimate from public facts (the step spots in our packs and the general
-- layout); src = "cmangos": a bare position fact from CMaNGOS classic-db (a gate game object, or a mine's size
-- from where its dwellers spawn, snapped to 0.5 %; never paths or waypoints). All confirmed = false until a
-- tester records them on Forever with /aog rec. No point is copied from any other addon's waypoint data.
-- Only normal walkable ways: no jumps, no drops that need tricks, nothing out of bounds.
return {
    area = "elwynn",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        -- Northshire Abbey: front door on the west side (the deputy stands outside it). CMaNGOS has no door
        -- object here (an open doorway). Round 14: moved onto Shortest Path Forever's walking grid's own step into the
        -- hall (src = "spf"; own measurement, the step from the last open spot to the first spot under the roof).
        -- Round 16: the step straight north (48.25,42.33 -> 48.25,41.98), not the diagonal one: a walk joining the
        -- pair from the east cut the diagonal into the wall; the outline follows the hall's covered cells there
        -- (west wall x 48.13, the open strip south of the west part left out; its edge 2 yd inside the wall line, y 42.10,
        -- so standing in the doorway never flips in and out of the outline)
        { id = "nsh-abbey-door-in", map = 1429, x = 48.25, y = 41.98, r = 3, kind = "door", hint = "VIA_ABBEY_DOOR",
          inside = "nsh-abbey", link = { "nsh-abbey-door-out", "nsh-abbey-door-w-out" }, src = "spf", confirmed = false },
        { id = "nsh-abbey-door-out", map = 1429, x = 48.25, y = 42.33, r = 3, kind = "door", hint = "VIA_ABBEY_DOOR",
          link = { "nsh-abbey-door-in" }, src = "spf", confirmed = false },
        -- (routing round 4, 2026-12-13) the door cell also steps straight out west onto 48.02,41.98 (SPF, same height,
        -- open, in no outline): two outside points, the graph takes the one on your side
        { id = "nsh-abbey-door-w-out", map = 1429, x = 48.02, y = 41.98, r = 3, kind = "door", hint = "VIA_ABBEY_DOOR",
          link = { "nsh-abbey-door-in" }, src = "spf", confirmed = false },
        -- Echo Ridge Mine (north of the abbey): the kobold laborers are inside.
        { id = "nsh-echo-mine-in", map = 1429, x = 47.6, y = 31.2, r = 5, kind = "cave", hint = "VIA_MINE_ENTRANCE",
          inside = "nsh-echo-mine", link = { "nsh-echo-mine-out" }, src = "own", confirmed = false },
        { id = "nsh-echo-mine-out", map = 1429, x = 47.5, y = 32.2, r = 5, kind = "cave", hint = "VIA_MINE_ENTRANCE",
          link = { "nsh-echo-mine-in" }, src = "own", confirmed = false },
        -- Goldshire: the Lion's Pride Inn (innkeeper inside), door on the road side. No door object in CMaNGOS.
        { id = "gsh-inn-door-in", map = 1429, x = 43.4, y = 65.7, r = 3, kind = "door", hint = "VIA_INN_DOOR",
          inside = "gsh-inn", link = { "gsh-inn-door-out" }, src = "own", confirmed = false },
        { id = "gsh-inn-door-out", map = 1429, x = 43.0, y = 65.6, r = 3, kind = "door", hint = "VIA_INN_DOOR",
          link = { "gsh-inn-door-in" }, src = "own", confirmed = false },
        -- Fargodeep Mine (south-west of Goldshire): its only walkable mouth is on the hill's west side (2026-12-07,
        -- measured on SPF's grid: roofed floor z14-18 steps out to open ground z16 at 38.2-38.4, 82.2-82.6; the
        -- old estimate 39.3/40.3, 80.8 stood on the hill top over the tunnels, z74).
        { id = "eln-fargodeep-in", map = 1429, x = 38.45, y = 82.3, r = 5, kind = "cave", hint = "VIA_MINE_ENTRANCE",
          inside = "eln-fargodeep", link = { "eln-fargodeep-out" }, src = "spf", confirmed = false },
        { id = "eln-fargodeep-out", map = 1429, x = 37.9, y = 82.62, r = 5, kind = "cave", hint = "VIA_MINE_ENTRANCE",
          link = { "eln-fargodeep-in" }, src = "spf", confirmed = false },
        -- Jasperlode Mine (north-east of Goldshire): the mine runs north, the camp is south of its mouth.
        { id = "eln-jasperlode-in", map = 1429, x = 61.2, y = 53.0, r = 5, kind = "cave", hint = "VIA_MINE_ENTRANCE",
          inside = "eln-jasperlode", link = { "eln-jasperlode-out" }, src = "own", confirmed = false },
        { id = "eln-jasperlode-out", map = 1429, x = 61.4, y = 54.0, r = 5, kind = "cave", hint = "VIA_MINE_ENTRANCE",
          link = { "eln-jasperlode-in" }, src = "own", confirmed = false },
        -- Stormwind's main gate, Elwynn side: the south-easternmost "Stormwind Gate" game object in CMaNGOS (which
        -- of the gate objects is the main gate is our judgement). The city side is in stormwind.lua.
        { id = "eln-sw-gate-out", map = 1429, x = 26.5, y = 38.5, r = 8, kind = "gate", hint = "VIA_CITY_GATE",
          link = { "sw-gate-in" }, src = "cmangos", confirmed = false },
    },
    rooms = {
        -- the abbey: main hall plus the north wing (the trainers in our packs stand inside)
        { id = "nsh-abbey", map = 1429, indoor = true, subzone = "Northshire Abbey",
          poly = { { 48.4, 40.8 }, { 49.3, 40.8 }, { 49.3, 39.3 }, { 50.2, 39.3 }, { 50.2, 40.8 }, { 50.7, 40.8 },
              { 50.7, 42.5 }, { 48.83, 42.5 }, { 48.83, 42.10 }, { 48.13, 42.10 }, { 48.13, 41.47 }, { 48.4, 41.47 } }, src = "own", confirmed = false },
        { id = "nsh-echo-mine", map = 1429, indoor = true, subzone = "Echo Ridge Mine",
          poly = { { 46.5, 27.0 }, { 50.5, 27.0 }, { 50.5, 31.4 }, { 46.5, 31.4 } }, src = "own", confirmed = false },
        { id = "gsh-inn", map = 1429, indoor = true, subzone = "Lion's Pride Inn",
          -- (phase 12) the roofed ground cells on SPF's grid (was a box 43.2-44.6 x 65.0-66.6 that took in the open
          -- ground north-east and east of the house: a walk round it to the door "entered" the inn there and was led
          -- through the east wall)
          poly = { { 43.09, 65.20 }, { 44.01, 65.20 }, { 44.01, 65.55 }, { 44.47, 65.55 }, { 44.47, 66.24 }, { 44.01, 66.24 },
              { 44.01, 66.58 }, { 43.09, 66.58 } }, src = "own", confirmed = false },
        -- the roofed tunnels on SPF's grid (2026-12-07; was a box round the CMaNGOS tunneler spawns that took in
        -- the open ground west of the hill and left out Goldtooth's end of the mine)
        { id = "eln-fargodeep", map = 1429, indoor = true, subzone = "Fargodeep Mine",
          poly = { { 38.0, 82.9 }, { 39.1, 82.9 }, { 39.1, 83.6 }, { 39.8, 83.6 }, { 40.5, 83.1 }, { 40.9, 82.6 },
                   { 42.1, 82.2 }, { 42.1, 77.1 }, { 40.3, 76.9 }, { 39.8, 77.3 }, { 39.3, 78.3 }, { 39.3, 80.0 },
                   { 38.6, 80.1 }, { 38.2, 81.0 }, { 38.0, 82.0 } }, src = "spf", confirmed = false },
        -- sized from where the kobold miners and geomancers spawn north of the camp (CMaNGOS, 0.5 % grid)
        { id = "eln-jasperlode", map = 1429, indoor = true, subzone = "Jasperlode Mine",
          poly = { { 59.8, 48.5 }, { 62.2, 48.5 }, { 62.2, 53.3 }, { 59.8, 53.3 } }, src = "cmangos", confirmed = false },
    },
}
