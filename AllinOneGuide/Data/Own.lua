-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Our own game facts: quests, people, mobs, items, spells and travel. Empty until we have recorded them ourselves
-- (Dev\RouteRec.lua keeps a run, tools\routebuild.lua turns it into a guide). Nothing from other projects goes in here.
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
ns.ClassTrainers = {}    -- [CLASS] = { id, side, spots, map, x, y, ... }
ns.ClassSpells = {}      -- [CLASS] = { spell, level, cost, needs, rank, teaching spell, side, ... }
ns.WalkerPaths = {}      -- [creature] = its walk
ns.ModelIds = {}         -- [creature] = display id
ns.ModelFit = {}         -- [creature] = "w" wide, "b" big
ns.ObjectModels = {}     -- [object] = model file id
ns.ObjectFit = {}        -- [object] = "w" wide

-- Flight masters, inns, flight times, boats, zeppelins and the tram.
ns.Travel = { FP = {}, Inn = {}, Flight = {}, Route = {}, Dock = {}, Leg = {}, Gossip = {} }
