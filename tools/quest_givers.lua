-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Writes AllinOneGuide\Data\QuestGivers.lua for the 3D view (part A): for the shipped
-- packs' steps that name no NPC of their own,
--   QuestGivers[quest] = { starter, ender }: an accept step without an NPC shows the quest's starter, a turn-in
--     step its ender. A creature id (> 0), a game object entry as a NEGATIVE number (a poster, a chest: shown by
--     its model from Data\ObjectModels.lua, else the quest marker), or 0 = none. An item-started quest: starter =
--     { item = id } is written as the item id in QuestItemStart instead.
--   QuestItemStart[quest] = item id (the item that starts it: its 3D model / game icon)
--   QuestObjects[quest] = { entry, ... }: game objects of an objective step with no NPC and no QuestMobs entry
--     (its ReqCreatureOrGOId game objects, then the chests whose loot holds its ReqItemId), at most MAX_OBJ
-- Source: a LOCAL CMaNGOS classic-db SQL dump (https://github.com/cmangos/classic-db, GPL-3.0), read as TEXT only:
-- creature_questrelation / creature_involvedrelation / gameobject_questrelation / gameobject_involvedrelation,
-- item_template entry + startquest, quest_template ReqItemId / ReqCreatureOrGOId, gameobject_template entry / type /
-- data1, gameobject_loot_template entry / item. Numbers only.
-- Run from the repository folder:
--   luajit tools/quest_givers.lua <ClassicDB.sql> [--routes dir]... [--out file] [--check]
-- Library mode: local QG = loadfile("tools/quest_givers.lua")("--lib")
--   QG.Steps(texts) -> steps   QG.ReadSql(path) -> db   QG.Build(steps, db, mobs) -> data   QG.Text(data) -> text
local argv = { ... }
local MI = assert(loadfile("tools/model_ids.lua"))("--lib")
local QG = { MAX_OBJ = 3 }

-- Compiled rows: id|type|quest|npc|map|x|y|r|text|da|flags|cond|src|extra
function QG.Steps(texts)
    local out = {}
    for _, text in ipairs(texts) do
        for row in text:gmatch('\n%s*"([^"\n]*)",?') do
            if select(2, row:gsub("|", "")) >= 12 then
                local f, i = {}, 1
                for part in (row .. "|"):gmatch("([^|]*)|") do f[i] = part i = i + 1 end
                local extra = f[14] or ""
                out[#out + 1] = { id = f[1], type = f[2], quest = tonumber(f[3]), npc = tonumber(f[4]),
                    map = tonumber(f[5]), x = tonumber(f[6]), y = tonumber(f[7]),
                    obj = extra:find("from=object", 1, true) and tonumber(extra:match("obj=(%d+)")) or nil,
                    target = tonumber(extra:match("targetNpc=(%d+)")), model = tonumber(extra:match("model=(%d+)")) }
            end
        end
    end
    return out
end

-- Every VALUES row of the wanted tables: { [table] = { {v1, v2, ...}, ... } } (only the first keep[table] values).
function QG.Rows(path, keep)
    local fh = io.open(path, "rb")
    if not fh then return nil, "can't open " .. tostring(path) end
    local T = {}
    for k in pairs(keep) do T[k] = {} end
    for line in fh:lines() do
        local tbl = line:match("^INSERT INTO `([%w_]+)` VALUES")
        local n0 = tbl and keep[tbl]
        if n0 then
            local i = #("INSERT INTO `" .. tbl .. "` VALUES") + 1
            local list = T[tbl]
            while i <= #line do
                if line:sub(i, i) ~= "(" then i = line:find("(", i, true) if not i then break end end
                i = i + 1
                local vals, n = {}, 0
                while true do
                    local v, j = MI.Field(line, i)
                    n = n + 1
                    if n <= n0 then vals[n] = (v == true) and line:sub(i + 1, j - 2) or v end
                    local c = line:sub(j, j)
                    i = j + 1
                    if c ~= "," then break end
                end
                list[#list + 1] = vals
            end
        end
    end
    fh:close()
    return T
end

function QG.ReadSql(path)
    local T, err = QG.Rows(path, { creature_questrelation = 2, creature_involvedrelation = 2, gameobject_questrelation = 2,
        gameobject_involvedrelation = 2, item_template = 111, quest_template = 60, gameobject_template = 10,
        gameobject_loot_template = 2 })
    if not T then return nil, err end
    local db = { cStart = {}, cEnd = {}, oStart = {}, oEnd = {}, itemStart = {}, reqItems = {}, reqGo = {}, chestsWith = {} }
    -- (the lowest id wins when several give the same quest: deterministic)
    local function Low(t, q, id) if not t[q] or id < t[q] then t[q] = id end end
    for _, v in ipairs(T.creature_questrelation) do Low(db.cStart, tonumber(v[2]), tonumber(v[1])) end
    for _, v in ipairs(T.creature_involvedrelation) do Low(db.cEnd, tonumber(v[2]), tonumber(v[1])) end
    for _, v in ipairs(T.gameobject_questrelation) do Low(db.oStart, tonumber(v[2]), tonumber(v[1])) end
    for _, v in ipairs(T.gameobject_involvedrelation) do Low(db.oEnd, tonumber(v[2]), tonumber(v[1])) end
    for _, v in ipairs(T.item_template) do
        local sq = tonumber(v[111])
        if sq and sq > 0 then Low(db.itemStart, sq, tonumber(v[1])) end
    end
    for _, v in ipairs(T.quest_template) do
        local q = tonumber(v[1])
        local items, gos = {}, {}
        for k = 41, 44 do local it = tonumber(v[k]) if it and it > 0 then items[#items + 1] = it end end
        for k = 57, 60 do local g = tonumber(v[k]) if g and g < 0 then gos[#gos + 1] = -g end end
        db.reqItems[q], db.reqGo[q] = items, gos
    end
    -- chests (type 3): data1 = loot id; loot id -> items
    local lootItems = {}
    for _, v in ipairs(T.gameobject_loot_template) do
        local e, it = tonumber(v[1]), tonumber(v[2])
        lootItems[e] = lootItems[e] or {}
        lootItems[e][it] = true
    end
    for _, v in ipairs(T.gameobject_template) do
        local entry, typ, loot = tonumber(v[1]), tonumber(v[2]), tonumber(v[10])
        if typ == 3 and loot and loot > 0 and lootItems[loot] then
            for it in pairs(lootItems[loot]) do
                db.chestsWith[it] = db.chestsWith[it] or {}
                local l = db.chestsWith[it]
                l[#l + 1] = entry
            end
        end
    end
    for _, l in pairs(db.chestsWith) do table.sort(l) end
    return db
end

local function Has(s) return (s.model and s.model > 0) or (s.target and s.target > 0) or (s.npc and s.npc > 0) end

-- mobs = Data\QuestMobs.lua's QuestMobs table (objective steps it covers need no objects).
function QG.Build(steps, db, mobs)
    local givers, itemStart, objects = {}, {}, {}
    for _, s in ipairs(steps) do
        local q = s.quest
        if q and q > 0 and not Has(s) then
            if s.type == "accept" or s.type == "turnin" then
                local g = givers[q] or { 0, 0 }
                if s.type == "accept" then
                    g[1] = db.cStart[q] or (db.oStart[q] and -db.oStart[q]) or 0
                    if g[1] == 0 and db.itemStart[q] then itemStart[q] = db.itemStart[q] end
                    -- (2026-12-22, 940) the step says it starts at this thing, the classic dump has a person: the thing
                    if s.obj and g[1] > 0 then g[1] = -s.obj end
                else
                    g[2] = db.cEnd[q] or (db.oEnd[q] and -db.oEnd[q]) or 0
                end
                if g[1] ~= 0 or g[2] ~= 0 then givers[q] = g end
            elseif s.type == "objective" and not (mobs and mobs[q]) then
                local list, seen = {}, {}
                local function Add(e) if e and not seen[e] and #list < QG.MAX_OBJ then seen[e] = true list[#list + 1] = e end end
                for _, e in ipairs(db.reqGo[q] or {}) do Add(e) end
                for _, it in ipairs(db.reqItems[q] or {}) do
                    for _, e in ipairs(db.chestsWith[it] or {}) do Add(e) end
                end
                if #list > 0 then objects[q] = list end
            end
        end
    end
    return { givers = givers, itemStart = itemStart, objects = objects }
end

local function Sorted(t)
    local ids = {}
    for k in pairs(t) do ids[#ids + 1] = k end
    table.sort(ids)
    return ids
end

local function Block(lines, name, t, fmt)
    lines[#lines + 1] = "ns." .. name .. " = {"
    local row = {}
    for _, q in ipairs(Sorted(t)) do
        row[#row + 1] = fmt(q, t[q])
        if #row == 5 then lines[#lines + 1] = "    " .. table.concat(row, " ") row = {} end
    end
    if #row > 0 then lines[#lines + 1] = "    " .. table.concat(row, " ") end
    lines[#lines + 1] = "}"
end

function QG.Text(data)
    local lines = {
        "-- SPDX-License-Identifier: GPL-3.0-or-later",
        "-- Copyright (C) 2026 gettic",
        "-- Generated by tools\\quest_givers.lua from a CMaNGOS classic-db dump (https://github.com/cmangos/classic-db,",
        "-- GPL-3.0; quest relations, item_template startquest, quest_template ReqItemId / ReqCreatureOrGOId,",
        "-- gameobject loot; src = \"cmangos\"); do not edit. See CREDITS.txt.",
        "-- Command: luajit tools/quest_givers.lua <ClassicDB.sql> (the packs' steps without an NPC of their own).",
        "-- QuestGivers[quest] = { starter, ender }: creature id, -game object entry, or 0. QuestItemStart[quest] = item.",
        "-- QuestObjects[quest] = { game object entry, ... } for objective steps with no NPC and no QuestMobs entry.",
        "local _, ns = ...",
    }
    Block(lines, "QuestGivers", data.givers, function(q, g) return ("[%d] = { %d, %d },"):format(q, g[1], g[2]) end)
    Block(lines, "QuestItemStart", data.itemStart, function(q, it) return ("[%d] = %d,"):format(q, it) end)
    Block(lines, "QuestObjects", data.objects, function(q, l) return ("[%d] = { %s },"):format(q, table.concat(l, ", ")) end)
    return table.concat(lines, "\n") .. "\n"
end

-- (2026-12-06) quests the dump has no giver / ender for (Forever's own quests): their starter / ender from a LOCAL
-- QuestieDB copy (https://github.com/Questie/Questie, GPL-3.0; quest field 2 startedBy = { creatures, objects,
-- items }, field 3 finishedBy = { creatures, objects }; numbers only). Fills db in place; the lowest id wins.
QG.QUESTIEDB = "../.addons/QuestieDB"
function QG.Questie(db, steps, dir)
    local want, any = {}, false
    for _, s in ipairs(steps) do
        local q = s.quest
        if q and q > 0 and (s.type == "accept" or s.type == "turnin") then
            local has = s.type == "accept" and (db.cStart[q] or db.oStart[q] or db.itemStart[q]) or (s.type == "turnin" and (db.cEnd[q] or db.oEnd[q]))
            if not has then want[q] = true any = true end
        end
    end
    if not any then return 0 end
    local okQS, QS = pcall(function() return assert(loadfile("tools/import/questie-spawns.lua"))("--lib", "tools") end)
    if not okQS then return 0 end
    local ents = QS.ReadEntities(dir .. "/QuestieDB_Forever.toc", { Quest = { ids = want, fields = { S = true, [2] = true, [3] = true } } })
    if not ents then return 0 end
    local function Low(list)
        local best
        if type(list) == "table" then
            for _, v in pairs(list) do if type(v) == "number" and v > 0 and (not best or v < best) then best = v end end
        end
        return best
    end
    local n = 0
    for q, e in pairs(ents.Quest or {}) do
        local sb, fb = type(e[2]) == "table" and e[2] or {}, type(e[3]) == "table" and e[3] or {}
        if not (db.cStart[q] or db.oStart[q] or db.itemStart[q]) then
            db.cStart[q] = Low(sb[1])
            if not db.cStart[q] then db.oStart[q] = Low(sb[2]) end
            if not (db.cStart[q] or db.oStart[q]) then db.itemStart[q] = Low(sb[3]) end
        end
        if not (db.cEnd[q] or db.oEnd[q]) then
            db.cEnd[q] = Low(fb[1])
            if not db.cEnd[q] then db.oEnd[q] = Low(fb[2]) end
        end
        n = n + 1
    end
    return n
end

function QG.Main(args)
    local sql, routes, outPath, check = nil, {}, "AllinOneGuide/Data/QuestGivers.lua", false
    local i = 1
    while i <= #args do
        local a = args[i]
        if a == "--routes" then routes[#routes + 1] = args[i + 1] i = i + 1
        elseif a == "--out" then outPath = args[i + 1] i = i + 1
        elseif a == "--check" then check = true
        else sql = a end
        i = i + 1
    end
    if not sql then
        io.stderr:write("use: luajit tools/quest_givers.lua <ClassicDB.sql> [--routes dir] [--out file] [--check]\n")
        return 2
    end
    if #routes == 0 then routes = { "AllinOneGuide/Routes", "AllinOneGuide_Horde/Routes", "AllinOneGuide_Alliance/Routes" } end
    local texts = {}
    for _, dir in ipairs(routes) do
        for _, p in ipairs(MI.ListLua(dir)) do texts[#texts + 1] = assert(MI.ReadFile(p)) end
    end
    local db, err = QG.ReadSql(sql)
    if not db then io.stderr:write(err .. "\n") return 1 end
    QG.Questie(db, QG.Steps(texts), QG.QUESTIEDB)
    local mobsNs = {}
    local chunk = loadfile("AllinOneGuide/Data/QuestMobs.lua")
    if chunk then chunk("AllinOneGuide", mobsNs) end
    local data = QG.Build(QG.Steps(texts), db, mobsNs.QuestMobs)
    local text = QG.Text(data)
    local n = { 0, 0, 0 }
    for _ in pairs(data.givers) do n[1] = n[1] + 1 end
    for _ in pairs(data.itemStart) do n[2] = n[2] + 1 end
    for _ in pairs(data.objects) do n[3] = n[3] + 1 end
    local summary = ("%d quests with a giver / ender, %d item-started, %d with objects"):format(n[1], n[2], n[3])
    if check then
        if MI.ReadFile(outPath) ~= text then
            io.stderr:write(outPath .. " is out of date (run tools/quest_givers.lua)\n")
            return 1
        end
        print("quest givers: up to date (" .. summary .. ")")
        return 0
    end
    local fh = assert(io.open(outPath, "wb"))
    fh:write(text)
    fh:close()
    print("quest givers: " .. summary .. " -> " .. outPath)
    return 0
end

if argv[1] == "--lib" then return QG end
os.exit(QG.Main(argv))
