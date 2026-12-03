-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Smart arrow connectors: Thunder Bluff (uiMapID 1456) and its two lifts down to Mulgore (1412). Format:
-- packs-src\FORMAT.md, section "Connectors". Minimal for now (the user, 2026-11-30: "Minimal now"): the bridges
-- between the rises come with the v0.3.1 smart arrow rework.
-- Lift spots: Shortest Path Forever v1.41.0 (cjber, GPL-3.0-or-later), Data\Transports.lua lift positions (from
-- the client's TransportAnimation + CMaNGOS classic-db spawns), turned into map percent with its Data\Zones.lua
-- regions by tools\import\travel.lua's TR.ToMap; converted and changed by gettic, 2026-11-30. src = "spf".
-- Re-read from SPF v1.49.2 (2026-12-03, v0.3.1 P2): same spots. `grid = true`: walks inside the city (the bridges
-- between the rises) come from the baked grid walks (packs-src\walks\), the lifts are where they leave it.
-- The whole city map is one walled "room" (not indoor): you leave it by a lift. Link cost = wait and ride in yards.
-- Only normal walkable ways (no jumping off the mesa).
return {
    area = "thunderbluff",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        { id = "tb-lift-w-top", map = 1456, x = 31.6, y = 64.3, r = 5, kind = "lift", inside = "tb-city",
          link = { { "tb-lift-w-bottom", cost = 160 } }, src = "spf", confirmed = false },
        { id = "tb-lift-w-bottom", map = 1412, x = 37.2, y = 38.1, r = 5, kind = "lift", src = "spf", confirmed = false },
        { id = "tb-lift-n-top", map = 1456, x = 53.2, y = 26.2, r = 5, kind = "lift", inside = "tb-city",
          link = { { "tb-lift-n-bottom", cost = 160 } }, src = "spf", confirmed = false },
        { id = "tb-lift-n-bottom", map = 1412, x = 40.9, y = 31.7, r = 5, kind = "lift", src = "spf", confirmed = false },
    },
    rooms = {
        { id = "tb-city", map = 1456, indoor = false, grid = true, subzone = "Thunder Bluff",
          poly = { { 0, 0 }, { 100, 0 }, { 100, 100 }, { 0, 100 } }, src = "own", confirmed = false },
    },
}
