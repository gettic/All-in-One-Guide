-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Contains position facts from CMaNGOS classic-db (GPL-3.0) and from Shortest Path Forever's walking grid
-- (GPL-3.0-or-later), see CREDITS.txt
-- Smart arrow connectors: Valley of Trials and Durotar (uiMapID 1411). Format: packs-src\FORMAT.md, section 8.
-- src = "own": our own estimate from public facts (the step spots in our packs and the general layout);
-- src = "cmangos": a bare position fact from CMaNGOS classic-db (a gate game object, or a cave's size from where
-- its dwellers spawn, snapped to 0.5 %; never paths or waypoints). All confirmed = false until a tester records
-- them on Forever with /aog rec. No point is copied from any other addon's waypoint data.
-- Only normal walkable ways: no jumps, no drops that need tricks, nothing out of bounds.
return {
    area = "durotar",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        -- Valley of Trials: the Den (Gornek inside), entrance on the east side. Round 14: on Shortest Path Forever's
        -- walking grid's own step into it at the floor's height (z 40; the Den's roof is a
        -- walkable surface 30 yd over it) (src = "spf"; own measurement)
        { id = "vot-den-in", map = 1411, x = 42.45, y = 68.34, r = 4, kind = "cave", hint = "VIA_DEN_ENTRANCE",
          inside = "vot-den", link = { "vot-den-out" }, src = "spf", confirmed = false },
        { id = "vot-den-out", map = 1411, x = 42.66, y = 68.34, r = 4, kind = "cave", hint = "VIA_DEN_ENTRANCE",
          link = { "vot-den-in" }, src = "spf", confirmed = false },
        -- Burning Blade Coven (north of the valley): the cave mouth, the warlock at the back. (round 25) Moved onto
        -- Shortest Path Forever's walking grid's own way in (open ground 45.16,56.50 z66 -> roofed 45.31,56.15 z69 ->
        -- 45.31,55.92): the old estimate (44.6,55.4) was on the hill over the cave (z 74), the walk ended up there
        { id = "vot-coven-in", map = 1411, x = 45.3, y = 55.9, r = 4, kind = "cave", hint = "VIA_CAVE_ENTRANCE",
          inside = "vot-coven", link = { "vot-coven-out" }, src = "spf", confirmed = false },
        { id = "vot-coven-out", map = 1411, x = 45.2, y = 56.6, r = 4, kind = "cave", hint = "VIA_CAVE_ENTRANCE",
          link = { "vot-coven-in" }, src = "spf", confirmed = false },
        -- Razor Hill: the inn (innkeeper inside), door on the road side.
        { id = "rzh-inn-door-in", map = 1411, x = 51.8, y = 41.8, r = 3, kind = "door", hint = "VIA_INN_DOOR",
          inside = "rzh-inn", link = { "rzh-inn-door-out" }, src = "own", confirmed = false },
        { id = "rzh-inn-door-out", map = 1411, x = 52.2, y = 41.9, r = 3, kind = "door", hint = "VIA_INN_DOOR",
          link = { "rzh-inn-door-in" }, src = "own", confirmed = false },
        -- Dustwind Cave (north of Razor Hill): the cultists are inside, the mouth faces the road to the south.
        { id = "dur-dustwind-in", map = 1411, x = 52.3, y = 27.3, r = 5, kind = "cave", hint = "VIA_CAVE_ENTRANCE",
          inside = "dur-dustwind", link = { "dur-dustwind-out" }, src = "own", confirmed = false },
        { id = "dur-dustwind-out", map = 1411, x = 52.3, y = 28.2, r = 5, kind = "cave", hint = "VIA_CAVE_ENTRANCE",
          link = { "dur-dustwind-in" }, src = "own", confirmed = false },
        -- Skull Rock (east of Orgrimmar's gate): the Burning Blade inside; the mouth on the east side is our estimate.
        { id = "dur-skullrock-in", map = 1411, x = 52.7, y = 9.5, r = 5, kind = "cave", hint = "VIA_CAVE_ENTRANCE",
          inside = "dur-skullrock", link = { "dur-skullrock-out" }, src = "own", confirmed = false },
        { id = "dur-skullrock-out", map = 1411, x = 53.4, y = 9.5, r = 5, kind = "cave", hint = "VIA_CAVE_ENTRANCE",
          link = { "dur-skullrock-in" }, src = "own", confirmed = false },
        -- Orgrimmar's main gate, Durotar side: the outer "Orgrimmar Main Gate" game object in CMaNGOS. The city side
        -- is in orgrimmar.lua.
        { id = "dur-org-gate-out", map = 1411, x = 42.3, y = 6.7, r = 8, kind = "gate", hint = "VIA_CITY_GATE",
          link = { "org-gate-in" }, src = "cmangos", confirmed = false },
    },
    rooms = {
        -- (round 25, the user 2026-12-06: "for rouge step 44 on 1-20 horde it cant find the rainer in the cave, the
        -- arrow wants me to go to the other side of a mounten") west edge 41.4 -> 40.3: the Den's floor (z 38-45 under
        -- its roof) runs west to x 40.35 (own measurement: Shortest Path Forever's grid, the roofed floor joined to the
        -- way in); Rwag (rogue, CMaNGOS 41.28,67.99 z41) and Nartok (warlock, 40.66,68.51 z43) stand there. Left out of
        -- the room, their spots were walked to on the hill over the Den (z 74-76). (The overhangs north and south of
        -- the mouth are their own rooms, durotar-more.lua.)
        { id = "vot-den", map = 1411, indoor = true, subzone = "The Den",
          poly = { { 40.3, 67.6 }, { 42.6, 67.6 }, { 42.6, 68.9 }, { 40.3, 68.9 } }, src = "spf", confirmed = false },
        -- sized from where the felstalkers and the warlock spawn (CMaNGOS, 0.5 % grid); (round 25) out to the roofed
        -- mouth (x 45.1-45.6 to y 56.05; own measurement on the walking grid: roofed there, open ground west of it)
        { id = "vot-coven", map = 1411, indoor = true, subzone = "Burning Blade Coven",
          poly = { { 41.8, 51.0 }, { 45.6, 51.0 }, { 45.6, 55.95 }, { 45.1, 55.95 }, { 45.1, 55.7 }, { 41.8, 55.7 } },
          src = "cmangos", confirmed = false },
        { id = "rzh-inn", map = 1411, indoor = true, subzone = "Razor Hill",
          poly = { { 51.1, 41.1 }, { 52.0, 41.1 }, { 52.0, 42.0 }, { 51.1, 42.0 } }, src = "own", confirmed = false },
        -- sized from where the Burning Blade cultists spawn (CMaNGOS, 0.5 % grid)
        { id = "dur-dustwind", map = 1411, indoor = true, subzone = "Dustwind Cave",
          poly = { { 51.5, 24.0 }, { 53.0, 24.0 }, { 53.0, 27.6 }, { 51.5, 27.6 } }, src = "cmangos", confirmed = false },
        -- sized from where the Burning Blade and their leader spawn (CMaNGOS, 0.5 % grid)
        { id = "dur-skullrock", map = 1411, indoor = true, subzone = "Skull Rock",
          poly = { { 50.8, 7.5 }, { 52.9, 7.5 }, { 52.9, 11.5 }, { 50.8, 11.5 } }, src = "cmangos", confirmed = false },
    },
    ramps = {
        -- (round 16) the zeppelin tower north of Orgrimmar, the Undercity side (dock 51.03,13.92 z54): a spiral ramp
        -- climbing round one spot three times (up to 4 heights per 8 yd spot), so the arrow walks it point by point.
        -- Our own measurements from Shortest Path Forever's walking grid (each point a cell middle on the ramp, every
        -- pair one of its steps straight ahead, the one a walker takes; z for the checker): in at the south-west foot
        -- (z24), round the spiral, out onto the platform (z54); down = the way down (the walker's steps differ on the
        -- way down). (round 18) The Grom'gol zeppelin boards from the same platform (its master, CMaNGOS creature
        -- 12136, stands on it at z53.6; travel legs.lua dock 4): this ramp leads there too. The z72 surface north-west
        -- of it has no walk up in the grid and is not used.
        { id = "dur-zep-tower-uc", map = 1411, hint = "VIA_RAMP_UP", hintDown = "VIA_RAMP_DOWN",
          pins = { "dock:orgrimmar>undercity", "dock:orgrimmar>gromgol" },
          points = { { 50.583, 13.692, 24 }, { 50.583, 13.466, 26 }, { 50.733, 13.466, 25 }, { 50.733, 13.240, 25 },
              { 50.733, 13.014, 26 }, { 50.884, 13.014, 28 }, { 51.034, 13.014, 30 }, { 51.034, 13.240, 30 },
              { 50.884, 13.240, 31 }, { 50.884, 13.466, 31 }, { 50.733, 13.466, 32 }, { 50.733, 13.240, 34 },
              { 50.733, 13.014, 35 }, { 50.884, 13.014, 38 }, { 50.884, 13.240, 41 }, { 50.733, 13.240, 54 },
              { 50.733, 13.466, 54 }, { 50.733, 13.692, 54 }, { 50.733, 13.917, 54 }, { 50.884, 13.917, 54 } },
          down = { { 51.034, 13.692, 54 }, { 50.884, 13.692, 54 }, { 50.733, 13.692, 54 }, { 50.733, 13.466, 54 },
              { 50.733, 13.240, 54 }, { 50.884, 13.240, 50 }, { 50.884, 13.014, 47 }, { 50.733, 13.014, 45 },
              { 50.733, 13.240, 43 }, { 50.884, 13.240, 41 }, { 50.884, 13.014, 38 }, { 50.733, 13.014, 35 },
              { 50.733, 13.240, 34 }, { 50.884, 13.240, 31 }, { 50.884, 13.014, 28 }, { 50.733, 13.014, 26 },
              { 50.733, 13.240, 25 }, { 50.733, 13.466, 25 }, { 50.583, 13.466, 26 }, { 50.583, 13.692, 24 } },
          src = "spf", confirmed = false },
    },
}
