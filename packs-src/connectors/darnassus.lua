-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Smart arrow connectors: the portal between Darnassus (uiMapID 1457) and Rut'theran Village (Teldrassil, 1438).
-- Format: packs-src\FORMAT.md, section "Connectors". Minimal for now (the user, 2026-11-30: "Minimal now").
-- Portal spots: Shortest Path Forever v1.41.0 (cjber, GPL-3.0-or-later), Data\Portals.lua (from the client's
-- AreaTrigger 527 / 542 + CMaNGOS classic-db areatrigger_teleport), turned into map percent with its
-- Data\Zones.lua regions by tools\import\travel.lua's TR.ToMap; converted and changed by gettic, 2026-11-30.
-- Each end is a real portal to the other one, so the link goes both ways; cost = the 5 s loading, in yards.
return {
    area = "darnassus",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        { id = "dar-portal", map = 1457, x = 29.1, y = 41.2, r = 5, kind = "portal",
          link = { { "rut-portal", cost = 40 } }, src = "spf", confirmed = false },
        { id = "rut-portal", map = 1438, x = 55.9, y = 89.3, r = 5, kind = "portal", src = "spf", confirmed = false },
    },
}
