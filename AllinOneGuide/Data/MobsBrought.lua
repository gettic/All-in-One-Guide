-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Mobs without a spawn of their own: they only come when something brings them, so there is no time after which they
-- are back, and the arrow never says "All cleared: they respawn here in ~x min" for them (Engine\Spots.lua).
-- EVERY ENTRY HERE COMES FROM THE CLASSIC GAME'S DATA (CMaNGOS classic-db, https://github.com/cmangos/classic-db,
-- GPL-3.0: creature, creature_ai_scripts, dbscripts_on_relay, spell_template), not from WoW Forever itself, where it may
-- differ. Converted and changed by gettic, kept by hand. See CREDITS.txt.
--   by    = the mobs whose death brings it (only where the data names them; never a guess): the arrow leads round these
--   who   = what to call them, name = who comes, in "Kill the {who} until {name} comes"
--   at    = map, x, y: where it comes, when that is always the same place
--   spots = where those mobs stand: "npc@map" = "x,y,respawn;..." (x, y in 0.1 %, respawn in 10 s), spawns within 20 yd as one
--   an empty entry = brought by a thing you use, a spell or an event, or the data doesn't say: only no waiting time
local _, ns = ...
ns.MobsBrought = {
    -- classic data: each dead Rot Hide Gladerunner / Mystic brings her at 10 %, for 5 min
    [1983] = { by = { 1772, 1773 }, who = "gnolls", name = "Nightlash", at = { 1421, 45.4, 21.2 },
        spots = {
            ["1772@1421"] = "447,204,28;439,200,28;454,198,28;446,228,28;457,190,28;465,218,28;442,236,28;449,238,28;457,234,28;462,235,28",
            ["1773@1421"] = "442,217,28;444,196,28;456,193,28;441,224,28;450,229,28;457,227,28;451,236,28",
        } },
    -- classic data: each dead Kolkar Stormer / Pack Runner / Marauder brings him at 5 %, unless he is there already
    [3395] = { by = { 3273, 3274, 3275 }, who = "centaurs", name = "Verog the Dervish", at = { 1413, 52.8, 41.8 },
        spots = {
            ["3273@1413"] = "534,402,28;536,400,28;537,373,28;528,366,28;548,371,28;569,406,28;570,412,28",
            ["3274@1413"] = "533,409,28;534,428,28;537,434,28;527,389,28;531,448,28;527,448,28;556,453,30",
            ["3275@1413"] = "533,419,28;530,423,28;537,429,28;539,430,28;531,446,28;550,410,28;537,456,28;560,439,28;563,429,28;543,468,28;545,467,28;566,437,28;558,458,28",
        } },
    -- classic data: each dead Cannibal Ghoul / Gibbering Ghoul / Diseased Flayer leaves one, where it died
    [11064] = { by = { 8530, 8531, 8532 }, who = "ghouls", name = "a Darrowshire Spirit",
        spots = {
            ["8530@1423"] = "325,292,34;331,282,34;319,260,34;310,266,34;362,260,34;316,227,34;277,271,34;300,225,34;262,275,34;368,215,34;355,202,34;264,244,34;317,176,34;362,187,34;311,167,34",
            ["8531@1423"] = "525,625,34;532,619,34;509,619,34;517,583,34;543,573,34;534,565,34;527,548,34;541,551,34",
        } },
    -- not brought by a kill in the classic data, and no spawn of their own there:
    [4358] = {},    -- Mirefin Puddlejumper: the data doesn't say
    [4360] = {},    -- Mirefin Warrior: the data doesn't say
    [4396] = {},    -- Mudrock Tortoise: the data doesn't say
    [4490] = {},    -- Grenka Bloodscreech: an event (747)
    [8612] = {},    -- Screecher Spirit: the data doesn't say
    [9683] = {},    -- Lar'korwi Mate: the data doesn't say
    [10717] = {},   -- Temporal Parasite: the data doesn't say
    [11627] = {},   -- Tamed Kodo: the data doesn't say
    [11937] = {},   -- Demon Portal Guardian: using a demon portal
    [12299] = {},   -- Cured Deer: a spell on a sickly deer
    [14603] = {},   -- Zapped Shore Strider: a spell on a shore strider
}
