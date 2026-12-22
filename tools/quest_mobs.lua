-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Writes AllinOneGuide\Data\QuestMobs.lua: for the shipped packs' objective steps that name no mob of their own
-- (no `npc`, no `targetNpc`), the creatures the quest asks you to kill, with each creature's display id and
-- English name. The 3D viewer (UI\ModelView.lua) shows these mobs on such steps (taking turns when there are
-- several); the target button (UI\TargetButton.lua) uses the name (English clients only).
-- Source: a LOCAL CMaNGOS classic-db SQL dump (https://github.com/cmangos/classic-db, GPL-3.0), read as TEXT
-- only (never loaded into a database). Read: quest_template `entry`, `ReqCreatureOrGOId1..4` (positive = a
-- creature), `ReqItemId1..4`; creature_loot_template `entry`, `item`, `ChanceOrQuestChance` (who drops the quest's
-- items); creature_template `Entry`, `LootId`, `Name`, `ModelId1..4` (the first non-zero one). At most QM.MAX mobs
-- per quest: the kill targets first, then the droppers with the best chance. Reference loot
-- (reference_loot_template via mincountOrRef < 0, 3 levels) counts; droppers under MIN_CHANCE % are kept only when
-- nothing drops the item better. Quests still without a mob: QM.Questie (local QuestieDB, --questiedb dir|none).
-- Run from the repository folder:
--   luajit tools/quest_mobs.lua <ClassicDB.sql> [--routes dir]... [--out AllinOneGuide/Data/QuestMobs.lua]
--   [--check]     write nothing; fail when the file differs (or is missing)
--   [--missing f] also write the objective steps that got no mob (a list for the route writers)
-- Default routes: AllinOneGuide_Horde/Routes, AllinOneGuide_Alliance/Routes, AllinOneGuide/Routes.
-- Library mode: local QM = loadfile("tools/quest_mobs.lua")("--lib")
local argv = { ... }
local QM = { ROUTES = { "AllinOneGuide_Horde/Routes", "AllinOneGuide_Alliance/Routes", "AllinOneGuide/Routes" }, MAX = 4,
    MIN_CHANCE = 1, QUESTIEDB = "../.addons/QuestieDB",
    -- (2026-12-22) what the quest wants is made by a profession; its few droppers stand in other zones: no mobs for the step
    MADE = { [4244] = true } }

-- QuestieDB field numbers (src\meta\*Meta.lua): quest objectives, item npcDrops, NPC friendlyToFaction
local Q_OBJ, I_NPCDROPS, N_STARTS, N_ENDS, N_FLAGS = 10, 2, 10, 11, 15

-- Fallback for the quests cmangos gave no mob (Forever-only quests / items): from a LOCAL QuestieDB copy
-- (GPL-3.0, credited; numbers only, read by tools\import\questie-spawns.lua): the quest's creature objectives
-- and kill-credit mobs first, then the NPCs that drop its item objectives. NPCs with NPC flags or quests of their
-- own are left out (talk / escort credit is no hunt). Returns { [quest] = { creature ids } } or nil, why.
function QM.Questie(dir, quests, have)
    local QS = assert(loadfile("tools/import/questie-spawns.lua"))("--lib", "tools")
    local toc = dir .. "/QuestieDB_Forever.toc"
    local fh = io.open(toc, "rb")
    if not fh then return nil, "no QuestieDB at " .. dir end
    fh:close()
    local need = {}
    for q in pairs(quests) do if not have[q] then need[q] = true end end
    local ents = QS.ReadEntities(toc, { Quest = { ids = need, fields = { [Q_OBJ] = true, S = true } } })
    if not ents then return nil, "can't read " .. toc end
    local function L(v) return type(v) == "table" and v or {} end
    local per, itemIds, npcIds = {}, {}, {}
    for q, e in pairs(ents.Quest) do
        local o = L(e[Q_OBJ])
        local p = { kill = {}, items = {} }
        for _, c in ipairs(L(o[1])) do if type(c) == "table" and type(c[1]) == "number" then p.kill[#p.kill + 1] = c[1] end end
        for _, k in ipairs(L(o[5])) do
            if type(k) == "table" then
                for _, c in ipairs(L(k[1])) do if type(c) == "number" then p.kill[#p.kill + 1] = c end end
                if type(k[2]) == "number" then p.kill[#p.kill + 1] = k[2] end
            end
        end
        for _, it in ipairs(L(o[3])) do
            if type(it) == "table" and type(it[1]) == "number" then p.items[#p.items + 1] = it[1] itemIds[it[1]] = true end
        end
        per[q] = p
        for _, c in ipairs(p.kill) do npcIds[c] = true end
    end
    local items = QS.ReadEntities(toc, { Item = { ids = itemIds, fields = { [I_NPCDROPS] = true, S = true } } }).Item
    for _, e in pairs(items) do for _, c in ipairs(L(e[I_NPCDROPS])) do if type(c) == "number" then npcIds[c] = true end end end
    local npcs = QS.ReadEntities(toc, { Npc = { ids = npcIds, fields = { [N_STARTS] = true, [N_ENDS] = true,
        [N_FLAGS] = true, S = true } } }).Npc
    -- a huntable mob: no NPC flags (gossip, vendor, trainer...) and no quests to give or take. (Questie's
    -- friendlyToFaction is set on neutral beasts too, e.g. the Riverglades' young paletusks, so it can't decide.)
    local function Hostile(c)
        local n = npcs[c]
        return n ~= nil and (tonumber(n[N_FLAGS]) or 0) == 0 and #L(n[N_STARTS]) == 0 and #L(n[N_ENDS]) == 0
    end
    local out = {}
    for q, p in pairs(per) do
        local list, seen = {}, {}
        local function Add(c)
            if not seen[c] and #list < QM.MAX and Hostile(c) then seen[c] = true list[#list + 1] = c end
        end
        for _, c in ipairs(p.kill) do Add(c) end
        for _, it in ipairs(p.items) do
            local d = {}
            for _, c in ipairs(L(items[it] and items[it][I_NPCDROPS])) do if type(c) == "number" then d[#d + 1] = c end end
            table.sort(d)
            for _, c in ipairs(d) do Add(c) end
        end
        if #list > 0 then out[q] = list end
    end
    return out
end

-- A compiled row: id|type|quest|npc|map|x|y|r|text|da|flags|cond|src|extra (texts never hold "|").
local function Fields(row)
    local f, i = {}, 1
    for part in (row .. "|"):gmatch("([^|]*)|") do f[i] = part i = i + 1 end
    return f
end

-- The objective steps without a mob of their own: { { id, quest, text } }, and the set of their quests.
function QM.Steps(texts)
    local steps, quests = {}, {}
    for _, text in ipairs(texts) do
        for row in text:gmatch('\n%s*"([^"\n]*)",?') do
            if row:find("|", 1, true) and select(2, row:gsub("|", "")) >= 12 then
                local f = Fields(row)
                local q = tonumber(f[3])
                local extra = f[14] or ""
                if f[2] == "objective" and q and q > 0 and not tonumber(f[4]) and not extra:match("targetNpc=%d")
                    and not extra:match("model=%d") then
                    steps[#steps + 1] = { id = f[1], quest = q, text = f[9] }
                    quests[q] = true
                end
            end
        end
    end
    return steps, quests
end

-- creature_template rows: Entry, Name (a quoted string), SubName, MinLevel, MaxLevel, ModelId1..4.
local function Creatures(path, want)
    local fh = io.open(path, "rb")
    if not fh then return nil, "can't open " .. path end
    local out = {}
    for line in fh:lines() do
        if line:sub(1, 38) == "INSERT INTO `creature_template` VALUES" then
            local i = 40
            while true do
                i = line:find("(", i, true)
                if not i then break end
                i = i + 1
                local vals, n = {}, 0
                while true do
                    n = n + 1
                    local c = line:sub(i, i)
                    local v, j
                    if c == "'" then
                        local k = i + 1
                        local buf = {}
                        while true do
                            local ch = line:sub(k, k)
                            if ch == "" then break end
                            if ch == "\\" then buf[#buf + 1] = line:sub(k + 1, k + 1) k = k + 2
                            elseif ch == "'" then break
                            else buf[#buf + 1] = ch k = k + 1 end
                        end
                        v, j = table.concat(buf), k + 1
                    else
                        j = line:find("[,)]", i) or (#line + 1)
                        v = line:sub(i, j - 1)
                    end
                    if n <= 9 then vals[n] = v end
                    local d = line:sub(j, j)
                    i = j + 1
                    if d ~= "," then break end
                end
                local entry = tonumber(vals[1])
                if entry and want[entry] then
                    local model
                    for k = 6, 9 do
                        local m = tonumber(vals[k])
                        if m and m > 0 then model = m break end
                    end
                    out[entry] = { model = model, name = vals[2] }
                end
            end
        end
    end
    fh:close()
    return out
end

local function Lua(s) return (("%q"):format(s):gsub("\\\n", "\\n")) end

function QM.Text(mobs, info, fromQuestie)
    fromQuestie = fromQuestie or {}
    local lines = {
        "-- SPDX-License-Identifier: GPL-3.0-or-later",
        "-- Copyright (C) 2026 gettic",
        "-- Generated by tools\\quest_mobs.lua from a CMaNGOS classic-db dump (https://github.com/cmangos/classic-db,",
        "-- GPL-3.0; quest_template ReqCreatureOrGOId1..4 / ReqItemId1..4, creature_loot_template and",
        "-- reference_loot_template (droppers at " .. QM.MIN_CHANCE .. " % or more unless the only source), creature_template",
        "-- Name / ModelId1..4, src = \"cmangos\"). Lines marked \"-- questie\": quests cmangos has no mob for, from QuestieDB",
        "-- (Questie project, GPL-3.0: creature / kill-credit objectives, item npcDrops, no NPCs with flags or quests; src = \"questie\").",
        "-- Converted and changed by gettic; do not edit. See CREDITS.txt.",
        "-- Command: luajit tools/quest_mobs.lua <ClassicDB.sql> (reads the objective steps of the packs' Routes\\*.lua).",
        "-- QuestMobs: quest id -> the creatures it asks you to kill, only for objective steps that name no mob.",
        "-- QuestMobInfo: creature id -> { display id or false, English name } (3D view fallback, target button).",
        "local _, ns = ...",
        "ns.QuestMobs = {",
    }
    local qs = {}
    for q in pairs(mobs) do qs[#qs + 1] = q end
    table.sort(qs)
    local all = {}
    for _, q in ipairs(qs) do
        lines[#lines + 1] = ("    [%d] = { %s },%s"):format(q, table.concat(mobs[q], ", "), fromQuestie[q] and " -- questie" or "")
        for _, c in ipairs(mobs[q]) do all[c] = true end
    end
    lines[#lines + 1] = "}"
    lines[#lines + 1] = "ns.QuestMobInfo = {"
    local cs = {}
    for c in pairs(all) do cs[#cs + 1] = c end
    table.sort(cs)
    for _, c in ipairs(cs) do
        local i = info[c] or {}
        lines[#lines + 1] = ("    [%d] = { %s, %s },"):format(c, i.model and tostring(i.model) or "false", Lua(i.name or ""))
    end
    lines[#lines + 1] = "}"
    return table.concat(lines, "\n") .. "\n"
end

local function ReadFile(p)
    local fh = io.open(p, "rb")
    if not fh then return nil end
    local s = fh:read("*a")
    fh:close()
    return s
end

local function ListLua(dir)
    local out = {}
    local p = io.popen('dir /b "' .. dir:gsub("/", "\\") .. '\\*.lua" 2>nul')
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

function QM.Main(args)
    local sql, routes, outPath, check, missingPath = nil, {}, "AllinOneGuide/Data/QuestMobs.lua", false, nil
    local questiedb = QM.QUESTIEDB
    local i = 1
    while i <= #args do
        local a = args[i]
        if a == "--routes" then routes[#routes + 1] = args[i + 1] i = i + 1
        elseif a == "--questiedb" then questiedb = args[i + 1] i = i + 1
        elseif a == "--out" then outPath = args[i + 1] i = i + 1
        elseif a == "--missing" then missingPath = args[i + 1] i = i + 1
        elseif a == "--check" then check = true
        else sql = a end
        i = i + 1
    end
    if not sql then
        io.stderr:write("use: luajit tools/quest_mobs.lua <ClassicDB.sql> [--routes dir]... [--out file] [--check] [--missing file]\n")
        return 2
    end
    if #routes == 0 then routes = QM.ROUTES end
    local QI = assert(loadfile("tools/import/questitems.lua"))("--lib")
    local texts = {}
    for _, dir in ipairs(routes) do
        for _, p in ipairs(ListLua(dir)) do texts[#texts + 1] = assert(ReadFile(p)) end
    end
    local steps, quests = QM.Steps(texts)
    local mobs, want = {}, {}
    local kills, items, itemSet, lootOf, drops, hunterOnly = {}, {}, {}, {}, {}, {}
    local ok, err = QI.Pass(sql, {
        quest_template = { cols = { "entry", "ReqCreatureOrGOId1", "ReqCreatureOrGOId2", "ReqCreatureOrGOId3",
            "ReqCreatureOrGOId4", "ReqItemId1", "ReqItemId2", "ReqItemId3", "ReqItemId4", "RequiredClasses" }, fn = function(v)
            if quests[v.entry] then
                -- hunter-only quests with nothing to kill or loot are the taming quests: they stay without mobs
                if v.RequiredClasses == 4 then hunterOnly[v.entry] = true end
                local k, it = {}, {}
                for n = 1, 4 do
                    local c = v["ReqCreatureOrGOId" .. n]
                    if c > 0 then k[#k + 1] = c end
                    local item = v["ReqItemId" .. n]
                    if item > 0 then it[#it + 1] = item itemSet[item] = true end
                end
                kills[v.entry], items[v.entry] = k, it
            end
        end } })
    if not ok then io.stderr:write(tostring(err) .. "\n") return 1 end
    -- (a second pass: the loot table comes before quest_template in the dump)
    local refRows, refItems, refRefs = {}, {}, {}
    local function Pct(c) c = math.abs(c) return c == 0 and 100 or c end   -- 0 = equal-chance group / always
    ok, err = QI.Pass(sql, {
        creature_template = { cols = { "Entry", "LootId" }, fn = function(v)
            if v.LootId > 0 then lootOf[v.LootId] = lootOf[v.LootId] or {} table.insert(lootOf[v.LootId], v.Entry) end
        end },
        creature_loot_template = { cols = { "entry", "item", "ChanceOrQuestChance", "mincountOrRef" }, fn = function(v)
            if v.mincountOrRef < 0 then
                -- a reference row: the loot entry rolls reference_loot_template entry -mincountOrRef
                refRows[#refRows + 1] = { loot = v.entry, ref = -v.mincountOrRef, chance = Pct(v.ChanceOrQuestChance) }
            elseif itemSet[v.item] and v.ChanceOrQuestChance ~= 0 then
                drops[v.item] = drops[v.item] or {}
                table.insert(drops[v.item], { loot = v.entry, chance = math.abs(v.ChanceOrQuestChance) })
            end
        end },
        reference_loot_template = { cols = { "entry", "item", "ChanceOrQuestChance", "mincountOrRef" }, fn = function(v)
            if v.mincountOrRef < 0 then
                refRefs[v.entry] = refRefs[v.entry] or {}
                table.insert(refRefs[v.entry], { ref = -v.mincountOrRef, chance = Pct(v.ChanceOrQuestChance) })
            elseif itemSet[v.item] and v.ChanceOrQuestChance ~= 0 then
                refItems[v.entry] = refItems[v.entry] or {}
                table.insert(refItems[v.entry], { item = v.item, chance = math.abs(v.ChanceOrQuestChance) })
            end
        end },
    })
    if not ok then io.stderr:write(tostring(err) .. "\n") return 1 end
    -- reference loot (up to 3 levels deep): the item's chance = the reference row's chance x the item's chance
    local function Resolve(ref, scale, depth, fn)
        for _, e in ipairs(refItems[ref] or {}) do fn(e.item, scale * e.chance / 100) end
        if depth < 3 then for _, r in ipairs(refRefs[ref] or {}) do Resolve(r.ref, scale * r.chance / 100, depth + 1, fn) end end
    end
    for _, r in ipairs(refRows) do
        Resolve(r.ref, r.chance, 1, function(item, chance)
            drops[item] = drops[item] or {}
            table.insert(drops[item], { loot = r.loot, chance = chance })
        end)
    end
    -- kill targets first, then the mobs that drop the quest's items (best chance first; droppers under
    -- QM.MIN_CHANCE % only when nothing drops it better), at most QM.MAX in all
    for q in pairs(quests) do
        if not QM.MADE[q] then
        local list, seen = {}, {}
        local function Add(c)
            if not seen[c] and #list < QM.MAX then seen[c] = true list[#list + 1] = c want[c] = true end
        end
        for _, c in ipairs(kills[q] or {}) do Add(c) end
        for _, item in ipairs(items[q] or {}) do
            local d = drops[item] or {}
            table.sort(d, function(a, b) if a.chance ~= b.chance then return a.chance > b.chance end return a.loot < b.loot end)
            local good = d[1] and d[1].chance >= QM.MIN_CHANCE
            for _, e in ipairs(d) do
                if not good or e.chance >= QM.MIN_CHANCE then
                    local cs = lootOf[e.loot] or {}
                    table.sort(cs)
                    for _, c in ipairs(cs) do Add(c) end
                end
            end
        end
        if #list > 0 then mobs[q] = list end
        end
    end
    -- QuestieDB fallback (Forever-only quests and items cmangos doesn't have)
    local fromQuestie = {}
    if questiedb ~= "none" then
        local skip = {}
        for q in pairs(mobs) do skip[q] = true end
        for q in pairs(hunterOnly) do skip[q] = true end
        for q in pairs(QM.MADE) do skip[q] = true end
        local qm, why = QM.Questie(questiedb, quests, skip)
        if qm then
            for q, list in pairs(qm) do
                mobs[q], fromQuestie[q] = list, true
                for _, c in ipairs(list) do want[c] = true end
            end
        else
            print("quest mobs: " .. tostring(why) .. " (no QuestieDB fallback)")
        end
    end
    local info, err2 = Creatures(sql, want)
    if not info then io.stderr:write(err2 .. "\n") return 1 end
    local text = QM.Text(mobs, info, fromQuestie)
    local nq, nm = 0, 0
    for _ in pairs(mobs) do nq = nq + 1 end
    for _ in pairs(want) do nm = nm + 1 end
    if missingPath then
        local out = { "# objective steps with no npc / targetNpc whose quest has no creature to kill in the cmangos dump",
            "# (collect / use / Forever-only quests): the 3D view shows the step picture there. step | quest | text" }
        local seen = 0
        for _, s in ipairs(steps) do
            if not mobs[s.quest] then out[#out + 1] = ("%s | %d | %s"):format(s.id, s.quest, s.text) seen = seen + 1 end
        end
        local fh = assert(io.open(missingPath, "wb"))
        fh:write(table.concat(out, "\n") .. "\n")
        fh:close()
        print(("quest mobs: %d steps without a mob -> %s"):format(seen, missingPath))
    end
    if check then
        if ReadFile(outPath) ~= text then
            io.stderr:write(outPath .. " is out of date (run tools/quest_mobs.lua)\n")
            return 1
        end
        print(("quest mobs: up to date (%d quests, %d mobs, %d steps)"):format(nq, nm, #steps))
        return 0
    end
    local fh = assert(io.open(outPath, "wb"))
    fh:write(text)
    fh:close()
    print(("quest mobs: %d quests, %d mobs for %d steps -> %s"):format(nq, nm, #steps, outPath))
    return 0
end

if argv[1] == "--lib" then return QM end
os.exit(QM.Main(argv))
