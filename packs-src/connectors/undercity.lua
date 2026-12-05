-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Smart arrow connectors: the Undercity (uiMapID 1458) and its three lifts up to the Ruins of Lordaeron (Tirisfal
-- Glades, 1420). Format: packs-src\FORMAT.md, section "Connectors". Minimal for now (the user, 2026-11-30:
-- "Minimal now"); the full room map waits for the v0.3.1 smart arrow rework.
-- Lift landings (2026-12-04): the walkable spot next to each shaft where you wait, measured on SPF's walking
-- grid (the nearest node at the landing's height), so a live walk can end there.
-- z = a landing's height (for the walk map's pins, FORMAT.md section 11): Shortest Path Forever's walkable node there
-- (or its Data\Transports.lua lift height). Lift spots: Shortest Path Forever v1.41.0 (cjber, GPL-3.0-or-later), Data\Transports.lua lift positions (from
-- the client's TransportAnimation + CMaNGOS classic-db spawns), turned into map percent with its Data\Zones.lua
-- regions by tools\import\travel.lua's TR.ToMap; converted and changed by gettic, 2026-11-30. src = "spf".
-- Re-read from SPF v1.49.2 (2026-12-03, v0.3.1 P2): same spots. `grid = true`: walks inside the city come from the
-- baked grid walks (packs-src\walks\), the lifts are where they leave it.
-- The whole city map is one indoor "room": you leave it by a lift. Link cost = the lift's wait and ride in yards.
-- Only normal walkable ways; no point is copied from any other addon's walking data.
return {
    area = "undercity",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        { id = "uc-lift-w-bottom", map = 1458, x = 60.6, y = 44.0, z = -42, r = 5, kind = "lift", inside = "uc-city",
          link = { { "uc-lift-w-top", cost = 120 } }, src = "spf", confirmed = false },
        { id = "uc-lift-w-top", map = 1420, x = 60.9, y = 74.4, z = 56, r = 5, kind = "lift", src = "spf", confirmed = false },
        { id = "uc-lift-e-bottom", map = 1458, x = 71.4, y = 44.2, z = -42, r = 5, kind = "lift", inside = "uc-city",
          link = { { "uc-lift-e-top", cost = 120 } }, src = "spf", confirmed = false },
        { id = "uc-lift-e-top", map = 1420, x = 62.8, y = 74.4, z = 56, r = 5, kind = "lift", src = "spf", confirmed = false },
        { id = "uc-lift-s-bottom", map = 1458, x = 65.7, y = 52.8, z = -42, r = 5, kind = "lift", inside = "uc-city",
          link = { { "uc-lift-s-top", cost = 120 } }, src = "spf", confirmed = false },
        { id = "uc-lift-s-top", map = 1420, x = 61.8, y = 75.7, z = 56, r = 5, kind = "lift", src = "spf", confirmed = false },
    },
    rooms = {
        { id = "uc-city", map = 1458, indoor = true, grid = true, subzone = "Undercity",
          poly = { { 0, 0 }, { 100, 0 }, { 100, 100 }, { 0, 100 } }, src = "own", confirmed = false },
    },
}
