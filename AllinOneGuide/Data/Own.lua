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
    MAGE = { 2124, 2, 1, 1420, 30.9, 66.1, 2128, 2, 1, 1420, 61.8, 52.4, 4568, 2, 1, 1458, 85, 10.2 },
}
-- [CLASS] = { spell, level, cost, needs, rank, teaching spell (its own id where we don't know it), side, ... }
-- From memory of the old game, not checked in Forever; the trainer's own window corrects it (Engine\Training.lua).
ns.ClassSpells = {
    MAGE = {
        1459,1,10,0,1,1459,3, 116,4,100,0,1,116,3, 5504,4,100,0,1,5504,3, 143,6,100,133,2,143,3, 587,6,100,0,1,587,3,
        2136,6,100,0,1,2136,3, 118,8,200,0,1,118,3, 205,8,200,116,2,205,3, 5143,8,200,0,1,5143,3, 122,10,400,0,1,122,3,
        5505,10,400,5504,2,5505,3, 7300,10,400,168,2,7300,3, 130,12,600,0,0,130,3, 145,12,600,143,3,145,3,
        597,12,600,587,2,597,3, 604,12,600,0,1,604,3,
    },
}
ns.WalkerPaths = {}      -- [creature] = its walk
ns.ModelIds = {}         -- [creature] = display id
ns.ModelFit = {}         -- [creature] = "w" wide, "b" big
ns.ObjectModels = {}     -- [object] = model file id
ns.ObjectFit = {}        -- [object] = "w" wide

-- Flight masters, inns, flight times, boats, zeppelins and the tram.
ns.Travel = { FP = {}, Inn = {}, Flight = {}, Route = {}, Dock = {}, Leg = {}, Gossip = {} }
