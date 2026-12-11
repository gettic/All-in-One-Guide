-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Writes AllinOneGuide\Data\MobLevels.lua (basics batch P1 / P18):
--   ns.MobLevels[npc] = { min, max, rank }   rank: 0 normal, 1 elite, 2 rare elite, 3 boss, 4 rare
--   ns.QuestGroup[quest] = n                 suggested group size, only when >= 2
--   ns.QuestGroupType[quest] = true          Type 1 group quest with no size in the dump (QuestGroup = 2 fallback)
--   ns.CreatureType[npc] = type              creature_template CreatureType (R4 enemy types, cmangos only)
--   ns.CreatureFamily[npc] = family          creature_template Family, only when set (beasts, warlock pets)
-- for the enemies the window's kill-step line reads (UI\Window.lua UI.StepMobs): the `npc` of objective / grind /
-- kill steps, every `targetNpc` / `buttonNpc`, and the quest mobs of Data\QuestMobs.lua (run quest_mobs.lua first);
-- QuestGroup for every quest a shipped pack step names.
-- Sources (numbers only, no names or texts):
--   a LOCAL CMaNGOS classic-db SQL dump (https://github.com/cmangos/classic-db, GPL-3.0), read as TEXT only:
--     creature_template Entry / MinLevel / MaxLevel / Rank / CreatureType / Family, quest_template entry /
--     SuggestedPlayers / Type
--     (column places are read from the dump's own CREATE TABLE lines);
--   NPCs the dump doesn't have (Forever's own): a LOCAL QuestieDB copy (https://github.com/Questie/Questie, GPL-3.0;
--     NPC fields 4 minLevel, 5 maxLevel, 6 rank; --questiedb dir|none, default ../.addons/QuestieDB).
-- Run from the repository folder (after quest_mobs.lua):
--   luajit tools/mob_levels.lua <ClassicDB.sql> [--routes dir]... [--questiedb dir|none] [--out file] [--check]
--   (--check: write nothing; fail when the file differs or is missing)
-- Library mode: local ML = loadfile("tools/mob_levels.lua")("--lib")
--   ML.PackIds(texts, questMobs) -> mob ids, quest ids
--   ML.ReadSql(path, wantMob, wantQuest) -> levels, groups, groupType, types ({ [npc] = { type, family|nil } })
--   ML.Text(levels, groups, mobIds, questIds, src, groupType, types) -> file text
local argv = { ... }
-- TYPE_GROUP: cmangos quest_template Type 1 = "Group" (elite) quest. SuggestedPlayers is rarely set in the dump, so a
-- Type 1 quest without it counts as a group quest of the smallest group, 2 (the user, 2026-12-11: "Yes, count as
-- group"). Type 81 (dungeon) is not counted here.
local ML = { QUESTIEDB = "../.addons/QuestieDB", TYPE_GROUP = 1, TYPE_GROUP_SIZE = 2 }

-- ------------------------------------------------------------------ the ids the packs need
-- A compiled row: id|type|quest|npc|map|x|y|r|text|da|flags|cond|src|extra (texts never hold "|").
local function Fields(row)
    local f, i = {}, 1
    for part in (row .. "|"):gmatch("([^|]*)|") do f[i] = part i = i + 1 end
    return f
end

local KILL = { objective = true, grind = true, kill = true }

-- texts = compiled Routes\*.lua contents; questMobs = { [quest] = { ids } } (Data\QuestMobs.lua). Returns sorted
-- mob ids and sorted quest ids.
function ML.PackIds(texts, questMobs)
    local mobs, quests = {}, {}
    for _, text in ipairs(texts) do
        for row in text:gmatch('\n%s*"([^"\n]*)",?') do
            if row:find("|", 1, true) and select(2, row:gsub("|", "")) >= 12 then
                local f = Fields(row)
                local q = tonumber(f[3])
                if q and q > 0 then quests[q] = true end
                local npc = tonumber(f[4])
                if KILL[f[2]] and npc and npc > 0 then mobs[npc] = true end
                local extra = f[14] or ""
                for _, key in ipairs({ "targetNpc", "buttonNpc" }) do
                    for id in (extra:match(key .. "=([%d,]+)") or ""):gmatch("%d+") do
                        id = tonumber(id)
                        if id > 0 then mobs[id] = true end
                    end
                end
            end
        end
    end
    for _, list in pairs(questMobs or {}) do
        if type(list) == "table" then
            for _, id in ipairs(list) do if type(id) == "number" and id > 0 then mobs[id] = true end end
        end
    end
    local m, q = {}, {}
    for id in pairs(mobs) do m[#m + 1] = id end
    for id in pairs(quests) do q[#q + 1] = id end
    table.sort(m)
    table.sort(q)
    return m, q
end

-- ------------------------------------------------------------------ the SQL dump
-- One field from position i (a quoted string with \ escapes, NULL or a bare number). Returns value, next i.
local function Field(s, i)
    if s:sub(i, i) == "'" then
        local j = i + 1
        while true do
            local c = s:sub(j, j)
            if c == "" then return nil, j end
            if c == "\\" then j = j + 2
            elseif c == "'" then return "", j + 1   -- texts are never kept
            else j = j + 1 end
        end
    end
    local j = s:find("[,)]", i)
    if not j then return nil, #s + 1 end
    return s:sub(i, j - 1), j
end

-- Every tuple of one INSERT line: calls each(vals) with vals[k] = field k (only the columns in keep).
local function Tuples(line, start, keep, each)
    local i = start
    while i <= #line do
        if line:sub(i, i) ~= "(" then
            i = line:find("(", i, true)
            if not i then break end
        end
        i = i + 1
        local vals, n = {}, 0
        while true do
            local v, j = Field(line, i)
            n = n + 1
            if keep[n] then vals[n] = v end
            local c = line:sub(j, j)
            i = j + 1
            if c ~= "," then break end
        end
        each(vals)
    end
end

-- wantMob / wantQuest = { [id] = true }. Returns levels { [npc] = { min, max, rank } }, groups { [quest] = n },
-- or nil, error. Column places come from the CREATE TABLE lines (fails when a column is missing).
function ML.ReadSql(path, wantMob, wantQuest)
    local fh = io.open(path, "rb")
    if not fh then return nil, "can't open " .. tostring(path) end
    local cols, table_, n = { creature_template = {}, quest_template = {} }, nil, 0
    local levels, groups, groupType, types = {}, {}, {}, {}
    local C, Q
    for line in fh:lines() do
        local t = line:match("^CREATE TABLE `([%w_]+)`")
        if t then
            table_ = cols[t] and t or nil
            n = 0
        elseif table_ then
            local c = line:match("^%s+`([%w_]+)`")
            if c then
                n = n + 1
                cols[table_][c] = n
            elseif not line:match("^%s") then
                table_ = nil
            end
        end
        if line:sub(1, 38) == "INSERT INTO `creature_template` VALUES" then
            local ct = cols.creature_template
            if not C then
                C = { ct.Entry, ct.MinLevel, ct.MaxLevel, ct.Rank, ct.CreatureType, ct.Family }
                for k = 1, 6 do if not C[k] then fh:close() return nil, "creature_template: missing column" end end
                C.keep = {}
                for k = 1, 6 do C.keep[C[k]] = true end
            end
            Tuples(line, 40, C.keep, function(v)
                local id = tonumber(v[C[1]])
                if id and wantMob[id] then
                    local lo, hi, rank = tonumber(v[C[2]]), tonumber(v[C[3]]), tonumber(v[C[4]]) or 0
                    if lo and lo > 0 then levels[id] = { lo, math.max(hi or lo, lo), rank } end
                    local ctype, family = tonumber(v[C[5]]), tonumber(v[C[6]]) or 0
                    if ctype and ctype > 0 then types[id] = { ctype, family > 0 and family or nil } end
                end
            end)
        elseif line:sub(1, 35) == "INSERT INTO `quest_template` VALUES" then
            local qt = cols.quest_template
            if not Q then
                Q = { qt.entry, qt.SuggestedPlayers, qt.Type }
                if not (Q[1] and Q[2] and Q[3]) then fh:close() return nil, "quest_template: missing column" end
                Q.keep = { [Q[1]] = true, [Q[2]] = true, [Q[3]] = true }
            end
            Tuples(line, 37, Q.keep, function(v)
                local id, sp, qtype = tonumber(v[Q[1]]), tonumber(v[Q[2]]), tonumber(v[Q[3]])
                if id and wantQuest[id] then
                    if sp and sp >= 2 then groups[id] = sp
                    elseif qtype == ML.TYPE_GROUP then groups[id] = ML.TYPE_GROUP_SIZE groupType[id] = true end
                end
            end)
        end
    end
    fh:close()
    return levels, groups, groupType, types
end

-- ------------------------------------------------------------------ QuestieDB (NPCs the dump doesn't have)
-- want = { [npc] = true }. Returns { [npc] = { min, max, rank } } or nil, why. Only NPC fields 4, 5, 6 (numbers).
function ML.Questie(dir, want)
    local toc = dir .. "/QuestieDB_Forever.toc"
    local fh = io.open(toc, "rb")
    if not fh then return nil, "no QuestieDB at " .. dir end
    fh:close()
    local QS = assert(loadfile("tools/import/questie-spawns.lua"))("--lib", "tools")
    local ents = QS.ReadEntities(toc, { Npc = { ids = want, fields = { S = true, [4] = true, [5] = true, [6] = true } } })
    if not ents then return nil, "can't read " .. toc end
    local out = {}
    for id, e in pairs(ents.Npc or {}) do
        local lo, hi, rank = tonumber(e[4]), tonumber(e[5]), tonumber(e[6]) or 0
        if lo and lo > 0 and lo % 1 == 0 then out[id] = { lo, math.max(hi or lo, lo), rank } end
    end
    return out
end

-- ------------------------------------------------------------------ the generated file
function ML.Text(levels, groups, mobIds, questIds, src, groupType, types)
    local lines = {
        "-- SPDX-License-Identifier: GPL-3.0-or-later",
        "-- Copyright (C) 2026 gettic",
        "-- Generated by tools\\mob_levels.lua from a CMaNGOS classic-db dump (https://github.com/cmangos/classic-db,",
        "-- GPL-3.0; creature_template MinLevel / MaxLevel / Rank / CreatureType / Family and quest_template",
        "-- SuggestedPlayers / Type, src = \"cmangos\")",
        "-- and, for NPCs it doesn't have, QuestieDB (Questie project, GPL-3.0; NPC minLevel / maxLevel / rank; lines",
        "-- marked \"-- questie\"). Converted and changed by gettic, 2026-12-11; do not edit. See CREDITS.txt.",
        "-- Command: luajit tools/mob_levels.lua <ClassicDB.sql> (reads the steps of the packs' Routes\\*.lua).",
        "--   ns.MobLevels[npcId] = { min, max, rank }   (rank: 0 normal, 1 elite, 2 rare elite, 3 boss, 4 rare)",
        "--   ns.QuestGroup[questId] = n                  (suggested group size, only when >= 2; lines marked",
        "--                                                \"-- type 1\": a Group quest with no size given, counted as 2)",
        "--   ns.QuestGroupType[questId] = true           (those \"-- type 1\" quests: group, but no real size known)",
        "--   ns.CreatureType[npcId] = type               (1 beast, 2 dragonkin, 3 demon, 4 elemental, 5 giant, 6 undead,",
        "--                                                7 humanoid, 8 critter, 9 mechanical, 10 not specified)",
        "--   ns.CreatureFamily[npcId] = family           (beast family, only when set: 1 wolf, 2 cat, 3 spider, 4 bear,",
        "--                                                5 boar, 6 crocolisk, 7 carrion bird, 8 crab, 9 gorilla, 11 raptor,",
        "--                                                12 tallstrider, 15 felhunter, 16 voidwalker, 17 succubus,",
        "--                                                19 doomguard, 20 scorpid, 21 turtle, 23 imp, 24 bat, 25 hyena,",
        "--                                                26 owl, 27 wind serpent)",
        "-- Readers always nil-check (a missing id = level not known).",
        "local _, ns = ...",
        "ns.MobLevels = {",
    }
    for _, id in ipairs(mobIds) do
        local l = levels[id]
        if l then
            lines[#lines + 1] = ("    [%d] = { %d, %d, %d },%s"):format(id, l[1], l[2], l[3],
                src and src[id] == "questie" and " -- questie" or "")
        end
    end
    lines[#lines + 1] = "}"
    lines[#lines + 1] = "ns.QuestGroup = {"
    for _, id in ipairs(questIds) do
        if groups[id] then
            lines[#lines + 1] = ("    [%d] = %d,%s"):format(id, groups[id],
                groupType and groupType[id] and " -- type 1" or "")
        end
    end
    lines[#lines + 1] = "}"
    lines[#lines + 1] = "ns.QuestGroupType = {"
    for _, id in ipairs(questIds) do
        if groups[id] and groupType and groupType[id] then lines[#lines + 1] = ("    [%d] = true,"):format(id) end
    end
    lines[#lines + 1] = "}"
    -- enemy types (the user, 2026-12-11, R4: "Yes, from CMaNGOS (Recommended)"): numbers only, no type names
    lines[#lines + 1] = "ns.CreatureType = {"
    for _, id in ipairs(mobIds) do
        local t = types and types[id]
        if t then lines[#lines + 1] = ("    [%d] = %d,"):format(id, t[1]) end
    end
    lines[#lines + 1] = "}"
    lines[#lines + 1] = "ns.CreatureFamily = {"
    for _, id in ipairs(mobIds) do
        local t = types and types[id]
        if t and t[2] then lines[#lines + 1] = ("    [%d] = %d,"):format(id, t[2]) end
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
            if name and name ~= "Connectors.lua" then out[#out + 1] = dir .. "/" .. name end
        end
        p:close()
    end
    table.sort(out)
    return out
end

function ML.Main(args)
    local sql, routes, outPath, check = nil, {}, "AllinOneGuide/Data/MobLevels.lua", false
    local questiedb = ML.QUESTIEDB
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
        io.stderr:write("use: luajit tools/mob_levels.lua <ClassicDB.sql> [--routes dir]... [--questiedb dir|none] [--out file] [--check]\n")
        return 2
    end
    if #routes == 0 then routes = { "AllinOneGuide/Routes", "AllinOneGuide_Horde/Routes", "AllinOneGuide_Alliance/Routes" } end
    local texts = {}
    for _, dir in ipairs(routes) do
        for _, p in ipairs(ListLua(dir)) do texts[#texts + 1] = assert(ReadFile(p)) end
    end
    local qns = {}
    local qmText = ReadFile("AllinOneGuide/Data/QuestMobs.lua")
    local qmFn = qmText and loadstring(qmText)
    if qmFn then qmFn("x", qns) end
    local mobIds, questIds = ML.PackIds(texts, qns.QuestMobs)
    local wantMob, wantQuest = {}, {}
    for _, id in ipairs(mobIds) do wantMob[id] = true end
    for _, id in ipairs(questIds) do wantQuest[id] = true end
    local levels, groups, groupType, types = ML.ReadSql(sql, wantMob, wantQuest)
    if not levels then io.stderr:write(groups .. "\n") return 1 end
    local src, rest = {}, {}
    for _, id in ipairs(mobIds) do if not levels[id] then rest[id] = true end end
    if questiedb ~= "none" and next(rest) then
        local ql, why = ML.Questie(questiedb, rest)
        if ql then
            for id, l in pairs(ql) do levels[id], src[id] = l, "questie" end
        else
            print("mob levels: " .. tostring(why) .. " (cmangos levels only)")
        end
    end
    local text = ML.Text(levels, groups, mobIds, questIds, src, groupType, types)
    local found, elite, grp, typ, ntypes, nfam = 0, 0, 0, 0, 0, 0
    for _, t in pairs(types) do
        ntypes = ntypes + 1
        if t[2] then nfam = nfam + 1 end
    end
    for _, l in pairs(levels) do
        found = found + 1
        if l[3] == 1 or l[3] == 2 or l[3] == 3 then elite = elite + 1 end
    end
    for _ in pairs(groups) do grp = grp + 1 end
    for _ in pairs(groupType) do typ = typ + 1 end
    local stats = ("%d of %d pack mobs (%d elite / rare elite / boss), %d group quests of %d (%d from Type 1), %d types (%d families)")
        :format(found, #mobIds, elite, grp, #questIds, typ, ntypes, nfam)
    if check then
        if ReadFile(outPath) ~= text then
            io.stderr:write(outPath .. " is out of date (run tools/mob_levels.lua)\n")
            return 1
        end
        print("mob levels: up to date (" .. stats .. ")")
        return 0
    end
    local fh = assert(io.open(outPath, "wb"))
    fh:write(text)
    fh:close()
    print("mob levels: " .. stats .. " -> " .. outPath)
    return 0
end

if argv[1] == "--lib" then return ML end
os.exit(ML.Main(argv))
