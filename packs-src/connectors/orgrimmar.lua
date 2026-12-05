-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Smart arrow connectors: Orgrimmar (uiMapID 1454). Format: packs-src\FORMAT.md, section "Connectors".
-- Rough first estimates of our own (the city's general layout), src = "own", confirmed = false: none of the
-- current routes goes into the city yet, so these are placed again with /aog rec before a route uses them.
-- The whole city map is one walled "room" (not indoor): you leave it through the gate.
-- No point is copied from any other addon's data. Only normal walkable ways.
return {
    area = "orgrimmar",
    formatVersion = 1,
    license = "GPL-3.0-or-later",
    connectors = {
        -- main gate, city side (the Durotar side is in durotar.lua)
        { id = "org-gate-in", map = 1454, x = 49.0, y = 92.0, r = 6, kind = "gate", hint = "VIA_CITY_GATE",
          inside = "org-city", link = { "dur-org-gate-out", "org-strength" }, src = "own", confirmed = false },
        { id = "org-strength", map = 1454, x = 50.0, y = 72.0, r = 10, kind = "path", hint = "VIA_VALLEY_STRENGTH",
          inside = "org-city", link = { "org-drag", "org-cleft" }, src = "own", confirmed = false },
        { id = "org-cleft", map = 1454, x = 50.0, y = 58.0, r = 6, kind = "ramp", hint = "VIA_CLEFT_RAMP",
          inside = "org-city", src = "own", confirmed = false },
        { id = "org-drag", map = 1454, x = 40.0, y = 50.0, r = 10, kind = "path", hint = "VIA_THE_DRAG",
          inside = "org-city", link = { "org-hold-door-out" }, src = "own", confirmed = false },
        -- the Hold's way in faces east: a ramp from the terrace in front (z ~31) up into the entry hall (z ~41)
        -- (2026-12-04, own measurement from Shortest Path Forever's walking grid; was a guess at 37.0,41.5 / 36.0,40.0,
        -- which is the ground under the Hold)
        { id = "org-hold-door-out", map = 1454, x = 42.6, y = 37.1, r = 4, kind = "door", hint = "VIA_HOLD_DOOR",
          inside = "org-city", link = { "org-hold-door-in" }, src = "own", confirmed = false },
        { id = "org-hold-door-in", map = 1454, x = 40.0, y = 37.1, r = 4, kind = "door", hint = "VIA_HOLD_DOOR",
          inside = "org-hold", src = "own", confirmed = false },
    },
    rooms = {
        { id = "org-city", map = 1454, indoor = false, grid = true, subzone = "Orgrimmar",
          poly = { { 0, 0 }, { 100, 0 }, { 100, 100 }, { 0, 100 } }, src = "own", confirmed = false },
        -- east edge 40.6 (2026-12-04): the Hold's floor (z ~42, Thrall z 43) runs to the top of its entry ramp at x ~40.5;
        -- Zor Lonetree (38.9, 38.4) and Searn Firewarder (38.0, 37.7) stand on that floor (CMaNGOS spawns z 42) under
        -- its roof (SPF), in the entry hall. (v0.3.1 P2 had cut the edge to 37.5 because the old door guess led onto the
        -- ground under the Hold; with the door at the real way in that is no longer needed.)
        { id = "org-hold", map = 1454, indoor = true, subzone = "Grommash Hold",
          poly = { { 30.0, 33.5 }, { 40.6, 33.5 }, { 40.6, 41.0 }, { 30.0, 41.0 } }, src = "own", confirmed = false },
    },
}
