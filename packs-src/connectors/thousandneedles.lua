-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Smart arrow connectors: the lifts of Thousand Needles (uiMapID 1441): Freewind Post (mesa top <-> canyon floor)
-- and the Great Lift (The Barrens side top <-> Thousand Needles canyon floor; both on 1441's map). Format: packs-src\FORMAT.md, section
-- "Connectors". No rooms: the walks baked from the grid (packs-src\walks\) go to a lift and on from its other
-- landing (v0.3.1 P2).
-- z = a landing's height (for the walk map's pins, FORMAT.md section 11): Shortest Path Forever's walkable node there
-- (or its Data\Transports.lua lift height). Lift spots: Shortest Path Forever v1.49.2 (cjber, GPL-3.0-or-later), Data\Transports.lua lift positions (from
-- the client's TransportAnimation + CMaNGOS classic-db spawns), turned into map percent with its Data\Zones.lua
-- regions; converted and changed by gettic, 2026-12-03. src = "spf".
-- Link cost = the lift's wait and ride in yards. Only normal walkable ways.
return {
    area = "thousandneedles",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        { id = "tn-freewind-lift-top", map = 1441, x = 46.91, y = 48.55, z = 89, r = 5, kind = "lift",
          link = { { "tn-freewind-lift-bottom", cost = 160 } }, src = "spf", confirmed = false },
        { id = "tn-freewind-lift-bottom", map = 1441, x = 46.91, y = 48.55, z = -40, r = 5, kind = "lift", src = "spf",
          confirmed = false },
        -- the top as Thousand Needles shows it (The Barrens 1413 44.03, 92.96 is the same spot): a player at the top
        -- reads 1441 too, so a two-map lift would count them as already down
        { id = "tn-great-lift-top", map = 1441, x = 31.95, y = 23.9, z = 85, r = 5, kind = "lift",
          link = { { "tn-great-lift-bottom", cost = 160 } }, src = "spf", confirmed = false },
        { id = "tn-great-lift-bottom", map = 1441, x = 31.95, y = 23.9, z = -44, r = 5, kind = "lift", src = "spf",
          confirmed = false },
    },
    rooms = {},
}
