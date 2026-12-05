-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Contains position facts measured on Shortest Path Forever's walking grid (GPL-3.0-or-later), see CREDITS.txt
-- Smart arrow connectors: Stranglethorn Vale (uiMapID 1434). Format: packs-src\FORMAT.md, section 8.
-- Own measurement from coordinates (src = "spf"); never another addon's waypoints. Only normal walkable ways: no
-- jumps, no drops that need tricks, nothing out of bounds.
return {
    area = "stranglethorn",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {},
    rooms = {},
    ramps = {
        -- (round 18) the zeppelin tower at Grom'gol (both docks on its platform, z32): a spiral inside the tower. Up,
        -- the live walk finds the way itself (round 16: the fixed spiral was longer than the grid's way), so upLead =
        -- false; down from the platform the walk map's own steps take a 28-yd drop off the edge, so the arrow walks
        -- the spiral down point by point. Points: Shortest Path Forever's walking grid, cell middles on the ramp, foot
        -- (z2) to the platform (z32); every pair of the way down is one of SPF's steps (checked both ways).
        { id = "stv-zep-tower-gromgol", map = 1434, hint = "VIA_RAMP_UP", hintDown = "VIA_RAMP_DOWN", upLead = false,
          pins = { "dock:gromgol>orgrimmar", "dock:gromgol>undercity" },
          points = { { 31.501, 29.265, 2 }, { 31.376, 29.265, 2 }, { 31.501, 29.452, 3 }, { 31.625, 29.639, 6 },
              { 31.625, 29.826, 8 }, { 31.501, 29.639, 12 }, { 31.625, 29.639, 16 }, { 31.625, 29.826, 20 },
              { 31.501, 29.639, 21 }, { 31.625, 29.452, 24 }, { 31.625, 29.639, 26 }, { 31.501, 29.639, 30 },
              { 31.376, 29.826, 32 } },
          down = { { 31.376, 29.826, 32 }, { 31.501, 29.639, 30 }, { 31.625, 29.639, 26 }, { 31.625, 29.452, 24 },
              { 31.501, 29.639, 21 }, { 31.625, 29.826, 20 }, { 31.625, 29.639, 16 }, { 31.501, 29.639, 12 },
              { 31.625, 29.826, 8 }, { 31.625, 29.639, 6 }, { 31.501, 29.452, 3 }, { 31.376, 29.265, 2 },
              { 31.501, 29.265, 2 } },
          src = "spf", confirmed = false },
    },
}
