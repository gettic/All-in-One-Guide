-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Our own game facts: quests, people, mobs, items, spells and travel. Data\Quests.lua fills in the quests of our routes;
-- what is written here is our own. A recorded run (Dev\RouteRec.lua, tools\routebuild.lua) can add to both.
-- Every table is keyed by the game's own ids. The code that reads a table does without what is missing.
local _, ns = ...

ns.QuestGivers = {}      -- [quest] = { starter, ender }: creature id, -object id, or 0
ns.QuestItemStart = {}   -- [quest] = the item that starts it
ns.QuestObjects = {}     -- [quest] = { object ids }
ns.QuestItems = {}       -- [item] = { q = quest or list, again = can be got again }
ns.QuestLevels = {}      -- [quest] = level
ns.QuestReq = {}         -- [quest] = { lv, r = races, c = classes, pre = all of, any = one of, ex = closed by }
ns.QuestMobs = {}        -- [quest] = { creature ids }
ns.QuestMobGoal = {}     -- [quest] = { n = goals, [creature] = the goal it is for, 0 = several }
ns.QuestMobInfo = {}     -- [creature] = { display id or false, name }
ns.QuestGroup = {}       -- [quest] = suggested players
ns.QuestGroupType = {}   -- [quest] = true: a group quest of unknown size
ns.MobNames = {}         -- [creature] = name
ns.MobLevels = {}        -- [creature] = { min, max, rank }
ns.MobsBrought = {}      -- [creature] = what brings it
ns.ItemNames = {}        -- [item] = name
ns.ServiceNpcs = {}      -- [step id] = flight master, innkeeper or trainer
-- [CLASS] = { id, side (2 = Horde), spots, map, x, y, ... }
ns.ClassTrainers = {
    MAGE = { 2124, 2, 1, 1420, 30.9, 66.1, 2128, 2, 1, 1420, 61.8, 52.4, 4568, 2, 1, 1458, 85, 10.2,
        5885, 2, 1, 1454, 38.6, 86, 7311, 2, 1, 1454, 39, 86 },
}
-- [CLASS] = { spell, level, cost, needs, rank, teaching spell (its own id where we don't know it), side, ... }
-- Levels and prices of the old game, not checked in Forever; the trainer's own window corrects it (Engine\Training.lua).
ns.ClassSpells = {
    MAGE = {
        1459,1,10,0,1,1459,3, 116,4,100,0,1,116,3, 5504,4,100,0,1,5504,3, 143,6,100,133,2,143,3, 587,6,100,0,1,587,3,
        2136,6,100,0,1,2136,3, 118,8,200,0,1,118,3, 205,8,200,116,2,205,3, 5143,8,200,0,1,5143,3, 122,10,400,0,1,122,3,
        5505,10,400,5504,2,5505,3, 7300,10,400,168,2,7300,3, 130,12,600,0,0,130,3, 145,12,600,143,3,145,3,
        597,12,600,587,2,597,3, 604,12,600,0,1,604,3,
        1449,14,900,0,1,1449,3, 1460,14,900,1459,2,1460,3, 2137,14,900,2136,2,2137,3, 837,14,900,205,3,837,3,
        5144,16,1500,5143,2,5144,3, 2855,16,1500,0,1,2855,3, 2120,16,1500,0,1,2120,3,
        475,18,1800,0,0,475,3, 1008,18,1800,0,1,1008,3, 3140,18,1800,145,4,3140,3,
        1953,20,2000,0,0,1953,3, 10,20,2000,0,1,10,3, 5506,20,2000,5505,3,5506,3, 12051,20,2000,0,0,12051,3,
        543,20,2000,0,1,543,3, 7322,20,2000,837,4,7322,3, 7301,20,2000,7300,3,7301,3, 1463,20,2000,0,1,1463,3,
        12824,20,2000,118,2,12824,3,
    },
}
ns.WalkerPaths = {}      -- [creature] = its walk
ns.ModelIds = {}         -- [creature] = display id
ns.ModelFit = {}         -- [creature] = "w" wide, "b" big
ns.ObjectModels = {}     -- [object] = model file id
ns.ObjectFit = {}        -- [object] = "w" wide

-- Flight masters, inns, flight times, boats, zeppelins and the tram.
ns.Travel = {
    -- [flight point] = { flight master, map, x, y }
    FP = {
        [2] = { 352, 1453, 70.9, 72.5 }, [6] = { 1573, 1455, 55.6, 48 }, [4] = { 523, 1436, 56.4, 52.6 },
        [5] = { 931, 1433, 25.5, 59.4 }, [12] = { 2409, 1431, 77.5, 44.3 }, [22] = { 2995, 1456, 46.8, 49.9 }, [8] = { 1572, 1432, 34, 51 }, [10] = { 2226, 1421, 45.6, 42.5 }, [11] = { 4551, 1458, 63.6, 48.6 }, [23] = { 3310, 1454, 45.2, 63.8 },
        [25] = { 3615, 1413, 51.5, 30.3 }, [77] = { 10378, 1413, 44.5, 59.1 },
        [80] = { 16227, 1413, 63.09, 37.16 }, [26] = { 3841, 1439, 36.34, 45.57 }, [27] = { 3838, 1438, 58.4, 94 },
    },
    Inn = {}, Flight = {}, Route = {}, Dock = {}, Gossip = {},
    -- ["from>to"] = where it leaves and lands (map, x, y, yards that count as there), minutes between two and on board
    Leg = {
        ["undercity>orgrimmar"] = { kind = "zeppelin", dock = { 1420, 61.23, 58.81, 20 }, to = { 1411, 51.03, 13.92, 60 } },
        ["orgrimmar>undercity"] = { kind = "zeppelin", dock = { 1411, 51.03, 13.92, 20 }, to = { 1420, 61.23, 58.81, 60 } },
        -- the tram's gates in Tinker Town and the Dwarven District (inside, the game gives no position)
        ["ironforge>stormwind"] = { kind = "tram", dock = { 1455, 76.5, 51.1, 20 }, to = { 1453, 69, 30.9, 60 } },
        ["stormwind>ironforge"] = { kind = "tram", dock = { 1453, 69, 30.9, 20 }, to = { 1455, 76.5, 51.1, 60 } },
    },
}
