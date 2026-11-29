-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Writes AllinOneGuide\Data\QuestReq.lua: what a route accept quest needs before its NPC offers it (v0.3 C3, the
-- quest giver check's cause guess):
--   ns.QuestReq[q] = { lv = min level, r = race mask, c = class mask, pre = { all of }, any = { one of }, ex = { closed by } }
-- Only fields that matter are written. Two sources, both GPL-3.0 and credited in CREDITS.txt:
--   * a LOCAL CMaNGOS classic-db SQL dump (https://github.com/cmangos/classic-db): quest_template MinLevel,
--     RequiredRaces, RequiredClasses, PrevQuestId, ExclusiveGroup (numbers only, tools\import\questitems.lua's reader)
--   * a LOCAL QuestieDB copy (https://github.com/Questie/Questie): quest fields requiredLevel (4), requiredRaces (6),
--     requiredClasses (7), preQuestGroup (12), preQuestSingle (13), exclusiveTo (16) (tools\import\questie-spawns.lua)
-- Race / class masks and "closed by" are written only when BOTH sources agree (they hide a step up front): r / c =
-- the union of both masks when both limit it (left out when r covers a whole faction); ex = the quests Questie's exclusiveTo lists that cmangos puts in the
-- same positive ExclusiveGroup. Level and pre-quests only change WHEN a quest comes back, so one source is enough
-- (level: cmangos, else Questie; pre: cmangos PrevQuestId > 0 plus Questie preQuestGroup; any: preQuestSingle).
-- Run from the repository folder:
--   luajit tools/quest_req.lua <ClassicDB.sql> [--questiedb dir] [--routes dir]... [--out file] [--check]
-- Library mode: local QR = loadfile("tools/quest_req.lua")("--lib")
--   QR.Merge(cm, qs) -> entry or nil     QR.Text(map, ids) -> file text
local argv = { ... }
local QR = { ROUTES = { "AllinOneGuide_Horde/Routes", "AllinOneGuide_Alliance/Routes", "AllinOneGuide/Routes" },
    QUESTIEDB = "../.addons/QuestieDB", MAXLEVEL = 80, MAXLIST = 8 }
local Q_LEVEL, Q_RACES, Q_CLASSES, Q_PREG, Q_PRES, Q_EXCL = 4, 6, 7, 12, 13, 16

local function Fields(row)
    local f, i = {}, 1
    for part in (row .. "|"):gmatch("([^|]*)|") do f[i] = part i = i + 1 end
    return f
end

-- The accept quests of the compiled route files.
function QR.PackQuests(texts)
    local set = {}
    for _, text in ipairs(texts) do
        for row in text:gmatch('\n%s*"([^"\n]*)",?') do
            if row:find("|", 1, true) and select(2, row:gsub("|", "")) >= 12 then
                local f = Fields(row)
                local q = tonumber(f[3])
                if f[2] == "accept" and q and q > 0 then set[q] = true end
            end
        end
    end
    local ids = {}
    for id in pairs(set) do ids[#ids + 1] = id end
    table.sort(ids)
    return ids
end

local function Nums(v)
    local out = {}
    if type(v) == "table" then
        for _, x in ipairs(v) do if type(x) == "number" and x > 0 then out[#out + 1] = x end end
    elseif type(v) == "number" and v > 0 then
        out[1] = v
    end
    return out
end

local function Sorted(set, max)
    local out = {}
    for k in pairs(set) do out[#out + 1] = k end
    table.sort(out)
    while #out > max do table.remove(out) end
    return out
end

-- cm = { lv, r, c, prev, group, groupMates = { quest ids } } (cmangos), qs = the Questie entry (field number ->
-- value) or nil. Returns the entry to write, or nil when nothing matters.
function QR.Merge(cm, qs)
    cm = cm or {}
    qs = qs or {}
    local e = {}
    local lv = (cm.lv and cm.lv > 1 and cm.lv) or (type(qs[Q_LEVEL]) == "number" and qs[Q_LEVEL] > 1 and qs[Q_LEVEL]) or nil
    if lv and lv <= QR.MAXLEVEL then e.lv = lv end
    local qr, qc = tonumber(qs[Q_RACES]) or 0, tonumber(qs[Q_CLASSES]) or 0
    local cr, cc = cm.r or 0, cm.c or 0
    if cr > 0 and qr > 0 then
        local r = bit.bor(cr, qr)
        -- a whole faction's classic races (Alliance 77, Horde 178): the route's faction already decides
        if bit.band(r, 77) ~= 77 and bit.band(r, 178) ~= 178 then e.r = r end
    end
    if cc > 0 and qc > 0 then e.c = bit.bor(cc, qc) end
    local pre = {}
    if cm.prev and cm.prev > 0 then pre[cm.prev] = true end
    for _, p in ipairs(Nums(qs[Q_PREG])) do pre[p] = true end
    if next(pre) then e.pre = Sorted(pre, QR.MAXLIST) end
    local any = {}
    for _, p in ipairs(Nums(qs[Q_PRES])) do any[p] = true end
    for p in pairs(any) do if pre[p] then any = {} break end end   -- one of them is needed anyway
    if next(any) then e.any = Sorted(any, QR.MAXLIST) end
    local mates = {}
    for _, m in ipairs(cm.groupMates or {}) do mates[m] = true end
    local ex = {}
    for _, x in ipairs(Nums(qs[Q_EXCL])) do if mates[x] then ex[x] = true end end
    if next(ex) then e.ex = Sorted(ex, QR.MAXLIST) end
    if next(e) == nil then return nil end
    return e
end

local function List(t) return "{ " .. table.concat(t, ", ") .. " }" end

function QR.Text(map, ids)
    local lines = {
        "-- SPDX-License-Identifier: GPL-3.0-or-later",
        "-- Copyright (C) 2026 gettic",
        "-- Generated by tools\\quest_req.lua from a CMaNGOS classic-db dump (https://github.com/cmangos/classic-db, GPL-3.0;",
        "-- quest_template MinLevel / RequiredRaces / RequiredClasses / PrevQuestId / ExclusiveGroup) and QuestieDB",
        "-- (https://github.com/Questie/Questie, GPL-3.0; quest requiredLevel / requiredRaces / requiredClasses /",
        "-- preQuestGroup / preQuestSingle / exclusiveTo); do not edit. See CREDITS.txt.",
        "-- Quest id -> { lv = min level, r = race mask, c = class mask, pre = all of, any = one of, ex = closed by }, only",
        "-- for the quests the shipped guide packs accept. r / c / ex only where both sources agree. Used by the quest",
        "-- giver check (Engine\\QuestGiver.lua) to tell why an NPC doesn't offer a quest.",
        "local _, ns = ...",
        "ns.QuestReq = {",
    }
    for _, id in ipairs(ids) do
        local e = map[id]
        if e then
            local parts = {}
            if e.lv then parts[#parts + 1] = "lv = " .. e.lv end
            if e.r then parts[#parts + 1] = "r = " .. e.r end
            if e.c then parts[#parts + 1] = "c = " .. e.c end
            if e.pre then parts[#parts + 1] = "pre = " .. List(e.pre) end
            if e.any then parts[#parts + 1] = "any = " .. List(e.any) end
            if e.ex then parts[#parts + 1] = "ex = " .. List(e.ex) end
            lines[#lines + 1] = ("    [%d] = { %s },"):format(id, table.concat(parts, ", "))
        end
    end
    lines[#lines + 1] = "}"
    return table.concat(lines, "\n") .. "\n"
end

-- ------------------------------------------------------------------ command line
local function ReadFile(p)
    local fh = io.open(p, "rb")
    if not fh then return nil end
    local s = fh:read("*a")
    fh:close()
    return s
end

local function ListLua(dir)
    local out = {}
    local sep = package.config:sub(1, 1)
    local cmd = sep == "\\" and ('dir /b "' .. dir:gsub("/", "\\") .. '\\*.lua" 2>nul') or ('ls "' .. dir .. '"/*.lua 2>/dev/null')
    local p = io.popen(cmd)
    if p then
        for name in p:lines() do
            name = name:match("([^/\\]+)$")
            if name and name ~= "Connectors.lua" and name ~= "Spots.lua" then out[#out + 1] = dir .. "/" .. name end
        end
        p:close()
    end
    table.sort(out)
    return out
end

function QR.Main(args)
    local sql, routes, outPath, check, questiedb = nil, {}, "AllinOneGuide/Data/QuestReq.lua", false, QR.QUESTIEDB
    local i = 1
    while i <= #args do
        local a = args[i]
        if a == "--routes" then routes[#routes + 1] = args[i + 1] i = i + 1
        elseif a == "--questiedb" then questiedb = args[i + 1] i = i + 1
        elseif a == "--out" then outPath = args[i + 1] i = i + 1
        elseif a == "--check" then check = true
        else sql = a end
        i = i + 1
    end
    if not sql then
        io.stderr:write("use: luajit tools/quest_req.lua <ClassicDB.sql> [--questiedb dir] [--routes dir]... [--out file] [--check]\n")
        return 2
    end
    if #routes == 0 then routes = QR.ROUTES end
    local QI = assert(loadfile("tools/import/questitems.lua"))("--lib")
    local texts = {}
    for _, dir in ipairs(routes) do
        for _, p in ipairs(ListLua(dir)) do texts[#texts + 1] = assert(ReadFile(p)) end
    end
    local ids = QR.PackQuests(texts)
    local want = {}
    for _, id in ipairs(ids) do want[id] = true end
    local cm, groups = {}, {}
    local ok, err = QI.Pass(sql, { quest_template = { cols = { "entry", "MinLevel", "RequiredRaces", "RequiredClasses",
        "PrevQuestId", "ExclusiveGroup" }, fn = function(v)
        if v.ExclusiveGroup > 0 then
            groups[v.ExclusiveGroup] = groups[v.ExclusiveGroup] or {}
            table.insert(groups[v.ExclusiveGroup], v.entry)
        end
        if want[v.entry] then
            cm[v.entry] = { lv = v.MinLevel, r = v.RequiredRaces, c = v.RequiredClasses, prev = v.PrevQuestId,
                group = v.ExclusiveGroup }
        end
    end } })
    if not ok then io.stderr:write(tostring(err) .. "\n") return 1 end
    for q, e in pairs(cm) do
        if e.group > 0 then
            local mates = {}
            for _, m in ipairs(groups[e.group]) do if m ~= q then mates[#mates + 1] = m end end
            e.groupMates = mates
        end
    end
    local qs = {}
    if questiedb ~= "none" then
        local QS = assert(loadfile("tools/import/questie-spawns.lua"))("--lib", "tools")
        local toc = questiedb .. "/QuestieDB_Forever.toc"
        local fh = io.open(toc, "rb")
        if fh then
            fh:close()
            local ents = QS.ReadEntities(toc, { Quest = { ids = want, fields = { [Q_LEVEL] = true, [Q_RACES] = true,
                [Q_CLASSES] = true, [Q_PREG] = true, [Q_PRES] = true, [Q_EXCL] = true, S = true } } })
            qs = ents and ents.Quest or {}
        else
            print("quest req: no QuestieDB at " .. questiedb .. " (cmangos only: no race / class / closed entries)")
        end
    end
    local map, found = {}, 0
    for _, id in ipairs(ids) do
        map[id] = QR.Merge(cm[id], qs[id])
        if map[id] then found = found + 1 end
    end
    local text = QR.Text(map, ids)
    if check then
        if ReadFile(outPath) ~= text then
            io.stderr:write(outPath .. " is out of date (run tools/quest_req.lua)\n")
            return 1
        end
        print(("quest req: up to date (%d of %d pack quests)"):format(found, #ids))
        return 0
    end
    local fh = assert(io.open(outPath, "wb"))
    fh:write(text)
    fh:close()
    print(("quest req: %d of %d pack quests -> %s"):format(found, #ids, outPath))
    return 0
end

if argv[1] == "--lib" then return QR end
os.exit(QR.Main(argv))
