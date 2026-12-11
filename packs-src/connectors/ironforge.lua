-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Smart arrow connectors: Ironforge (uiMapID 1455): the main gate to Dun Morogh (1426) and the Deeprun Tram to
-- Stormwind (stormwind.lua). Format: packs-src\FORMAT.md, section "Connectors". Minimal for now (the user,
-- 2026-11-30: "Minimal now"); the full room map waits for the v0.3.1 smart arrow rework.
-- Gate: our own estimate (the gate's well-known Dun Morogh spot, about 53.5, 34.6, turned into city map percent
-- with Shortest Path Forever's zone regions), src = "own", confirmed = false: placed again with /aog rec.
-- Tram entrance: Shortest Path Forever v1.41.0 (cjber, GPL-3.0-or-later), Data\Transports.lua (the Tinker Town
-- station's city spot), turned into map percent by tools\import\travel.lua; converted and changed by gettic,
-- 2026-11-30. src = "spf". Tram link cost = about 60 s ride + the wait, in walking yards.
-- The whole city map is one indoor "room": you leave it through the gate or by tram.
return {
    area = "ironforge",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        { id = "if-gate-in", map = 1455, x = 15.0, y = 84.1, r = 8, kind = "gate", hint = "VIA_CITY_GATE",
          inside = "if-city", link = { "dm-if-gate-out" }, src = "own", confirmed = false },
        { id = "dm-if-gate-out", map = 1426, x = 53.3, y = 35.0, r = 8, kind = "gate", hint = "VIA_CITY_GATE",
          src = "own", confirmed = false },
        -- (z 502, 2026-12-07: the Tinker Town floor - SPF's walking grid has that city floor and the mountain top 246 yd
        -- over it in this cell; the walk map pins the landing to the floor)
        { id = "if-tram", map = 1455, x = 78.0, y = 51.4, z = 502, r = 6, kind = "tram", inside = "if-city",
          link = { { "sw-tram", cost = 700 }, "if-gate-in" }, src = "spf", confirmed = false },
    },
    rooms = {
        { id = "if-city", map = 1455, indoor = true, grid = true, subzone = "Ironforge",
          poly = { { 0, 0 }, { 100, 0 }, { 100, 100 }, { 0, 100 } }, src = "own", confirmed = false },
    },
}
