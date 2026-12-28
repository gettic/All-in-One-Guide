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
ns.WalkerPaths = {       -- [creature] = its walk: "map:x,y x,y ..." in thousandths of the map
    -- Gordo, along the road west of Brill
    [10666] = "1420:411,549 419,551 426,550 434,544 441,549 448,559 454,566 466,570 473,574 482,577 489,579 496,580 503,578 508,572 512,564 517,556 522,548 527,543 532,537 538,531 544,527 551,523 558,525",
    -- Junior Apothecary Holland, between Brill and the graveyard
    [10665] = "1420:583,504 583,499 580,498 578,495 574,493 573,490 574,488 577,484 580,480 585,477 590,471 592,467",
}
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
        [7] = { 1571, 1437, 9.48, 59.7 },   -- Menethil Harbor
        [13] = { 2389, 1424, 60.15, 18.63 },   -- Tarren Mill
        [14] = { 2432, 1424, 49.35, 52.28 },   -- Southshore
        [16] = { 2835, 1417, 45.72, 46.11 },   -- Refuge Pointe
        [559] = { 41861, 2482, 68.62, 44.19 },   -- Summit of Eternity
        [3242] = { 260626, 2482, 55, 82.8 },   -- Tainted Foothills
        [17] = { 2851, 1417, 73.01, 32.72 },   -- Hammerfall
        [18] = { 2858, 1434, 26.87, 77.09 },   -- Booty Bay
        [19] = { 2859, 1434, 27.53, 77.78 },   -- Booty Bay
        [20] = { 1387, 1434, 32.54, 29.35 },   -- Grom'gol
        [21] = { 2861, 1418, 4, 44.77 },   -- Kargath
        [28] = { 4267, 1440, 34.41, 47.99 },   -- Astranaar
        [29] = { 4312, 1442, 45.13, 59.84 },   -- Sun Rock Retreat
        [30] = { 4317, 1441, 45.15, 49.1 },   -- Freewind Post
        [31] = { 4319, 1444, 89.5, 45.85 },   -- Shadebough
        [32] = { 4321, 1445, 67.48, 51.31 },   -- Theramore
        [33] = { 4407, 1442, 36.44, 7.19 },   -- Thal'darah Overlook
        [37] = { 6706, 1443, 64.66, 10.53 },   -- Nijel's Point
        [38] = { 6726, 1443, 21.6, 74.13 },   -- Shadowprey Village
        [39] = { 7823, 1446, 51, 29.34 },   -- Gadgetzan
        [40] = { 7824, 1446, 51.6, 25.44 },   -- Gadgetzan
        [41] = { 8019, 1444, 30.24, 43.24 },   -- Feathermoon
        [42] = { 8020, 1444, 75.45, 44.35 },   -- Camp Mojache
        [43] = { 8018, 1425, 11.07, 46.16 },   -- Aerie Peak
        [44] = { 8610, 1447, 21.96, 49.62 },   -- Valormok
        [45] = { 8609, 1419, 65.53, 24.33 },   -- Nethergarde Keep
        [48] = { 11900, 1448, 34.45, 53.96 },   -- Bloodvenom Post
        [49] = { 10897, 1450, 48.1, 67.35 },   -- Moonglade
        [52] = { 11138, 1452, 62.33, 36.6 },   -- Everlook
        [53] = { 11139, 1452, 60.47, 36.3 },   -- Everlook
        [55] = { 11899, 1445, 35.56, 31.89 },   -- Brackenwall Village
        [56] = { 6026, 1435, 46.07, 54.82 },   -- Stonard
        [58] = { 11901, 1440, 12.24, 33.8 },   -- Zoram'gar Outpost
        [61] = { 12616, 1440, 73.18, 61.59 },   -- Splintertree Post
        [62] = { 11798, 1450, 44.28, 45.88 },   -- Nighthaven
        [63] = { 11800, 1450, 44.14, 45.24 },   -- Nighthaven
        [64] = { 12577, 1447, 11.91, 77.58 },   -- Talrendis Point
        [65] = { 12578, 1448, 62.49, 24.23 },   -- Talonbranch Glade
        [66] = { 12596, 1422, 42.93, 85.06 },   -- Chillwind Camp
        [67] = { 12617, 1423, 71.81, 49.6 },   -- Light's Hope Chapel
        [68] = { 12636, 1423, 70.54, 47.56 },   -- Light's Hope Chapel
        [69] = { 12740, 1450, 32.1, 66.61 },   -- Moonglade
        [70] = { 13177, 1428, 65.68, 24.23 },   -- Flame Crest
        [71] = { 2299, 1428, 84.33, 68.34 },   -- Morgan's Vigil
        [72] = { 15178, 1451, 48.69, 36.69 },   -- Cenarion Hold
        [73] = { 15177, 1451, 50.59, 34.46 },   -- Cenarion Hold
        [74] = { 2941, 1427, 37.94, 30.87 },   -- Thorium Point
        [75] = { 3305, 1427, 34.84, 30.89 },   -- Thorium Point
        [76] = { 4314, 1425, 81.7, 81.76 },   -- Revantusk Village
        [79] = { 10583, 1449, 45.23, 5.82 },   -- Marshal's Refuge
        [3203] = { 255993, 2548, 59.4, 45 },   -- Rog'mar
        [3276] = { 257087, 2548, 60.6, 81.6 },   -- Farholde Keep
    },
    Inn = {}, Flight = {}, Route = {}, Dock = {}, Gossip = {},
    -- ["from>to"] = where it leaves and lands (map, x, y, yards that count as there), minutes between two and on board
    Leg = {
        ["undercity>orgrimmar"] = { kind = "zeppelin", dock = { 1420, 61.23, 58.81, 20 }, to = { 1411, 51.03, 13.92, 60 } },
        ["undercity>gromgol"] = { kind = "zeppelin", dock = { 1420, 61.86, 59.05, 20 }, to = { 1434, 31.5, 29.6, 60 } },
        ["gromgol>undercity"] = { kind = "zeppelin", dock = { 1434, 31.5, 29.4, 20 }, to = { 1420, 61.86, 59.05, 60 } },
        ["orgrimmar>gromgol"] = { kind = "zeppelin", dock = { 1411, 50.6, 12.7, 20 }, to = { 1434, 31.5, 29.6, 60 } },
        ["gromgol>orgrimmar"] = { kind = "zeppelin", dock = { 1434, 31.3, 29.9, 20 }, to = { 1411, 50.6, 12.7, 60 } },
        ["bootybay>ratchet"] = { kind = "boat", dock = { 1434, 25.9, 73.1, 20 }, to = { 1413, 63.7, 38.6, 60 } },
        ["ratchet>bootybay"] = { kind = "boat", dock = { 1413, 63.7, 38.6, 20 }, to = { 1434, 25.9, 73.1, 60 } },
        ["steamwheedle>powderfuse"] = { kind = "boat", dock = { 1446, 67.5, 23, 20 }, to = { 2548, 79.4, 52.6, 60 } },
        ["powderfuse>steamwheedle"] = { kind = "boat", dock = { 2548, 79.4, 52.6, 20 }, to = { 1446, 67.5, 23, 60 } },
        ["auberdine>menethil"] = { kind = "boat", dock = { 1439, 32.4, 43.7, 20 }, to = { 1437, 4.6, 57.2, 60 } },
        ["menethil>auberdine"] = { kind = "boat", dock = { 1437, 4.6, 57.1, 20 }, to = { 1439, 32.4, 43.8, 60 } },
        ["menethil>theramore"] = { kind = "boat", dock = { 1437, 4.98, 63.1, 15 }, to = { 1445, 71.41, 56.3, 60 } },
        ["theramore>menethil"] = { kind = "boat", dock = { 1445, 71.41, 56.3, 15 }, to = { 1437, 4.98, 63.1, 60 } },
        ["feralas>feathermoon"] = { kind = "boat", dock = { 1444, 43.3, 42.8, 20 }, to = { 1444, 31, 39.8, 60 } },
        ["feathermoon>feralas"] = { kind = "boat", dock = { 1444, 31, 39.8, 20 }, to = { 1444, 43.3, 42.8, 60 } },
        ["auberdine>ruttheran"] = { kind = "boat", dock = { 1439, 33.2, 40.1, 20 }, to = { 1438, 54.9, 96.8, 60 } },
        ["orgrimmar>undercity"] = { kind = "zeppelin", dock = { 1411, 51.03, 13.92, 20 }, to = { 1420, 61.23, 58.81, 60 } },
        -- the tram's gates in Tinker Town and the Dwarven District (inside, the game gives no position)
        ["zephras>mulgore"] = { kind = "boat", dock = { 2521, 59.6, 81.2, 40 }, to = { 1412, 34.3, 25.6, 60 } },
        ["zephras>dalaran"] = { kind = "boat", dock = { 2521, 66, 83, 30 }, to = { 1416, 12.5, 51.8, 60 } },
        ["ironforge>stormwind"] = { kind = "tram", dock = { 1455, 76.5, 51.1, 20 }, to = { 1453, 69, 30.9, 60 } },
        ["stormwind>ironforge"] = { kind = "tram", dock = { 1453, 69, 30.9, 20 }, to = { 1455, 76.5, 51.1, 60 } },
    },
}
