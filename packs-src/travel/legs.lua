-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Our own short keys for the docks of Shortest Path Forever v1.41.0 (Data\Routes.lua / Transports.lua dock
-- numbers), read by tools\import\travel.lua to name the directed legs "<from>><to>" of the `ride` step (B2).
-- Keys are ids for route writers only; players never see them (the game gives the place names).
-- map = force this uiMapID when the zone regions would pick another (a dock outside a city's walls).
-- Re-check the dock numbers after an SPF update (run: luajit tools/import/travel.lua --docks).
return {
    docks = {
        [1] = { "ratchet" },
        [2] = { "booty-bay" },
        [3] = { "gromgol" },                 -- tower to Orgrimmar
        [4] = { "orgrimmar", map = 1411 },   -- tower to Grom'gol, outside the city walls (Durotar)
        [5] = { "menethil" },                -- pier to Theramore
        [6] = { "theramore" },
        [7] = { "rutheran" },
        [8] = { "auberdine" },               -- pier to Rut'theran
        [9] = { "menethil" },                -- pier to Auberdine (and Southshore)
        [10] = { "auberdine" },              -- pier to Menethil
        [11] = { "gromgol" },                -- tower to the Undercity
        [12] = { "undercity" },              -- tower to Grom'gol (Tirisfal)
        [13] = { "orgrimmar", map = 1411 },  -- tower to the Undercity
        [14] = { "undercity" },              -- tower to Orgrimmar (Tirisfal)
        [15] = { "feathermoon" },
        [16] = { "feralas-coast" },
        [17] = { "southshore" },
        [18] = { "steamwheedle" },
        [19] = { "powderfuse" },
        [24] = { "auberdine" },              -- pier to Stormwind
        [25] = { "stormwind" },              -- harbour
        [1101] = { "ironforge" },            -- Deeprun Tram, Tinker Town entrance
        [1102] = { "stormwind" },            -- Deeprun Tram, Dwarven District entrance
        -- 20 / 21 / 22 / 23: WoW Forever zeppelins to map 2991, which has no zone region yet: no legs
    },
    routes = {
        -- the tram has two trains on one line (SPF 176080 + 176082): one leaves each end about every 72 s
        [176080] = { every = 1.2 },
    },
    skip = {
        [176082] = "the second Deeprun Tram train; its line is route 176080",
    },
    -- Class-only flights started by talking to an NPC (out only, no flight back; v0.3.1 class flights). id =
    -- "<from>><to>"; npc / map / x / y = the NPC (QuestieDB spawn, GPL-3.0); to = the landing taxi node; s = flight
    -- seconds (InFlight, MIT; Classic Era values). The addon only points at the NPC: talking and picking the flight
    -- stay the player's. confirmed = false until the recorder sees one.
    gossip = {
        { id = "nighthaven>rutheran", class = "DRUID", side = "A", npc = 11800, map = 1450, x = 44.2, y = 45.2,
          to = 27, s = 152, src = "inflight+questie", seen = "2026-12", confirmed = false },
        { id = "nighthaven>thunderbluff", class = "DRUID", side = "H", npc = 11798, map = 1450, x = 44.3, y = 45.9,
          to = 22, s = 543, src = "inflight+questie", seen = "2026-12", confirmed = false },
    },
}
