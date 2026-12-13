-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Writes AllinOneGuide\Data\ClassSpells.lua (live brain S2, live training; the user's answer Q7, 2026-12-12: "which
-- spells come at which level and cost from CMaNGOS"):
--   ns.ClassSpells[CLASS] = flat list, 7 numbers per class spell a class trainer teaches:
--     learned spell id (what the spell book knows), level, cost (copper), the learned id it needs first (the previous
--     rank, or CS.NEEDS' quest spell; 0 = none), rank (0 = no rank), the trainer's own teaching spell id, the factions
--     whose class trainers teach it (1 Alliance, 2 Horde, 3 both)
-- Sources (numbers only, no names or texts), a LOCAL CMaNGOS classic-db SQL dump (https://github.com/cmangos/classic-db,
-- GPL-3.0), read as TEXT only:
--   creature_template: class trainers (TrainerType 0, TrainerClass > 0) and their TrainerTemplateId; only those in
--   AllinOneGuide\Data\ClassTrainers.lua ("<Class> Trainer" NPCs, with their factions; never a portal trainer)
--   npc_trainer / npc_trainer_template: spell, cost, level (rows that need no skill only: reqskill 0)
--   spell_template: a teaching spell (Effect 36 "learn spell") -> the spell it teaches (EffectTriggerSpell)
--   spell_chain: the previous rank and the rank number of the taught spell
-- A spell many trainers teach is listed once, at its lowest cost.
-- Run from the repository folder:
--   luajit tools/classspells.lua <ClassicDB.sql> [--out file] [--trainers ClassTrainers.lua] [--check]
--   (--check: write nothing; fail when the file differs or is missing)
-- Library mode: local CS = loadfile("tools/classspells.lua")("--lib");  CS.Read(sql [, classTrainers]) -> list[class] =
--   { { learned, level, cost, prev, rank, teach, side }, ... } sorted by level, then learned id
local argv = { ... }
local CS = {}

CS.CLASS = { [1] = "WARRIOR", [2] = "PALADIN", [3] = "HUNTER", [4] = "ROGUE", [5] = "PRIEST", [7] = "SHAMAN",
    [8] = "MAGE", [9] = "WARLOCK", [11] = "DRUID" }
CS.LEARN_SPELL = 36   -- SPELL_EFFECT_LEARN_SPELL

-- the values of every "(...)" row after `from` in one INSERT line, strings unquoted; cb(row) per row
local function Rows(line, from, cb)
    local i, n = from, #line
    local row, cur, inStr = nil, {}, false
    while i <= n do
        local c = line:sub(i, i)
        if inStr then
            if c == "\\" then cur[#cur + 1] = line:sub(i + 1, i + 1) i = i + 1
            elseif c == "'" then inStr = false
            else cur[#cur + 1] = c end
        elseif c == "'" then inStr = true
        elseif c == "(" and not row then row, cur = {}, {}
        elseif c == "," and row then row[#row + 1] = table.concat(cur) cur = {}
        elseif c == ")" and row then
            row[#row + 1] = table.concat(cur)
            cb(row)
            row, cur = nil, {}
        elseif row then cur[#cur + 1] = c end
        i = i + 1
    end
end

-- column numbers of a CREATE TABLE block (1-based), read from the dump itself
local function Columns(lines, first)
    local cols, k = {}, 0
    for j = first + 1, #lines do
        local name = lines[j]:match("^%s+`([%w_]+)`")
        if not name then break end
        k = k + 1
        cols[name] = k
    end
    return cols
end

-- A trainer spell that needs a spell learned elsewhere (a class quest) before the trainer offers it, where the dump
-- has no spell_chain row for it (the game's own chain lives in its client data): learned id -> the spell it needs.
--   Dire Bear Form (9634) replaces Bear Form (5487, from the druid's bear quest)
CS.NEEDS = { [9634] = 5487 }

-- ns.ClassTrainers from AllinOneGuide\Data\ClassTrainers.lua (tools\class_trainers.lua): { [npc] = { class, side } },
-- side 1 Alliance, 2 Horde, 3 both
function CS.LoadClassTrainers(path)
    local f = loadfile(path)
    if not f then return nil end
    local ns = {}
    f(nil, ns)
    local out = {}
    for class, flat in pairs(type(ns.ClassTrainers) == "table" and ns.ClassTrainers or {}) do
        local k = 1
        while type(flat[k]) == "number" do
            out[flat[k]] = { class = class, side = flat[k + 1] }
            k = k + 3 + (flat[k + 2] or 0) * 3
        end
    end
    return out
end

-- classTrainers (CS.LoadClassTrainers): only those trainers, with their factions; nil = every class trainer of the
-- dump, both factions (the teaching -> learned id and rank facts are the same either way)
function CS.Read(sql, classTrainers)
    local fh = assert(io.open(sql, "rb"))
    local trainers, tmpl, npcs, chain = {}, {}, {}, {}
    local spellCols
    local createBuf, inCreate = nil, nil
    -- (every spell's effects are kept; the join with the trainer rows is made after the whole file is read)
    local effects = {}   -- spell -> { effect1..3, trigger1..3 }
    local byName, rankOf, nameKey = {}, {}, {}
    for line in fh:lines() do
        if inCreate then
            createBuf[#createBuf + 1] = line
            if line:find("^%)") then
                if inCreate == "spell_template" then spellCols = Columns(createBuf, 1) end
                inCreate = nil
            end
        else
            local ct = line:match("^CREATE TABLE `([%w_]+)`")
            if ct == "spell_template" then inCreate, createBuf = ct, { line } end
            local tbl = line:match("^INSERT INTO `([%w_]+)` VALUES ")
            if tbl == "creature_template" then
                -- counted from the row's end (the dump's columns, as plans' make_trainer_key reads them):
                -- ... TrainerType, TrainerSpell, TrainerClass, TrainerRace, TrainerTemplateId, VendorTemplateId,
                -- GossipMenuId, InteractionPauseTimer, CorpseDecay, SpellList, StringId1, StringId2,
                -- EquipmentTemplateId, Civilian, AIName, ScriptName
                Rows(line, 30, function(r)
                    local cls = tonumber(r[#r - 15]) == 0 and CS.CLASS[tonumber(r[#r - 13]) or 0]
                    if cls then trainers[tonumber(r[1])] = { class = cls, tmpl = tonumber(r[#r - 11]) or 0 } end
                end)
            elseif tbl == "npc_trainer" or tbl == "npc_trainer_template" then
                local into = tbl == "npc_trainer" and npcs or tmpl
                -- (entry, spell, spellcost, reqskill, reqskillvalue, reqlevel, ...)
                Rows(line, 30, function(r)
                    local e, sp, cost, skill, lvl = tonumber(r[1]), tonumber(r[2]), tonumber(r[3]), tonumber(r[4]), tonumber(r[6])
                    if e and sp and skill == 0 and lvl and lvl > 0 then
                        into[e] = into[e] or {}
                        table.insert(into[e], { sp, lvl, cost or 0 })
                    end
                end)
            elseif tbl == "spell_template" then
                assert(spellCols, "spell_template rows before its CREATE TABLE")
                local c = spellCols
                Rows(line, 30, function(r)
                    local id = tonumber(r[1])
                    effects[id] = { tonumber(r[c.Effect1]), tonumber(r[c.Effect2]), tonumber(r[c.Effect3]),
                        tonumber(r[c.EffectTriggerSpell1]), tonumber(r[c.EffectTriggerSpell2]), tonumber(r[c.EffectTriggerSpell3]) }
                    -- (the name, rank text and spell family only to find a previous rank spell_chain doesn't list)
                    local rank = tonumber((r[c.Rank1] or ""):match("^Rank (%d+)$"))
                    local fam = tonumber(r[c.SpellFamilyName]) or 0
                    if rank and fam > 0 then
                        local key = fam .. "|" .. tostring(r[c.SpellName]) .. "|" .. rank
                        byName[key] = byName[key] or {}
                        table.insert(byName[key], id)
                        rankOf[id], nameKey[id] = rank, fam .. "|" .. tostring(r[c.SpellName])
                    end
                end)
            elseif tbl == "spell_chain" then
                -- (spell_id, prev_spell, first_spell, rank, req_spell)
                Rows(line, 30, function(r) chain[tonumber(r[1])] = { prev = tonumber(r[2]) or 0, rank = tonumber(r[4]) or 0 } end)
            end
        end
    end
    fh:close()
    -- teaching spell -> taught spell
    local function Taught(sp)
        local e = effects[sp]
        if not e then return sp end
        for k = 1, 3 do
            if e[k] == CS.LEARN_SPELL and (e[k + 3] or 0) > 0 then return e[k + 3] end
        end
        return sp
    end
    -- spell_chain lists only some chains: else the spell's "Rank N" text and the same-named "Rank N-1" spell of the
    -- same spell family (a class's own spells; a talent's first rank is never on a trainer, so its later ranks
    -- need it). Several candidates: the lowest id.
    local function PrevByName(learned)
        local rank = rankOf[learned]
        if not rank then return { prev = 0, rank = 0 } end
        if rank < 2 then return { prev = 0, rank = rank } end
        local list = byName[nameKey[learned] .. "|" .. (rank - 1)]
        local best
        for _, id in ipairs(list or {}) do if id ~= learned and (not best or id < best) then best = id end end
        return { prev = best or 0, rank = rank }
    end
    -- only the class trainers players train at (ns.ClassTrainers: "<Class> Trainer", with the factions it serves);
    -- never the capitals' portal trainers (teleports and portals, one city each) or unspawned ones
    local per, sides, seen = {}, {}, {}
    for id, tr in pairs(trainers) do
        local ct = classTrainers and classTrainers[id]
        if ct == nil and not classTrainers then ct = { class = tr.class, side = 3 } end
        if ct and ct.class == tr.class then
            per[tr.class] = per[tr.class] or {}
            sides[tr.class] = sides[tr.class] or {}
            seen[tr.class] = (seen[tr.class] or 0)
            if ct.side % 2 == 1 and seen[tr.class] % 2 == 0 then seen[tr.class] = seen[tr.class] + 1 end
            if ct.side >= 2 and seen[tr.class] < 2 then seen[tr.class] = seen[tr.class] + 2 end
            local into, side = per[tr.class], sides[tr.class]
            for _, src in ipairs({ tmpl[tr.tmpl] or {}, npcs[id] or {} }) do
                for _, s in ipairs(src) do
                    local learned = Taught(s[1])
                    local have = into[learned]
                    if not have or s[3] < have[3] or (s[3] == have[3] and s[2] < have[2]) then
                        local ch = chain[learned] or PrevByName(learned)
                        local prev = ch.prev
                        if prev == 0 and CS.NEEDS[learned] then prev = CS.NEEDS[learned] end
                        into[learned] = { learned, s[2], s[3], prev, ch.rank, s[1] }
                    end
                    local was = side[learned] or 0
                    if ct.side % 2 == 1 and was % 2 == 0 then was = was + 1 end
                    if ct.side >= 2 and was < 2 then was = was + 2 end
                    side[learned] = was
                end
            end
        end
    end
    local list = {}
    for class, set in pairs(per) do
        local l = {}
        -- a faction with no trainer of the class in the dump (Forever's own, e.g. Horde paladins, Alliance shamans):
        -- the class's spells as the other faction's trainers teach them
        local missing = 3 - (seen[class] or 0)
        for learned, e in pairs(set) do
            local s = sides[class][learned] or 3
            if missing == 1 and s % 2 == 0 then s = s + 1 end
            if missing == 2 and s < 2 then s = s + 2 end
            e[7] = s
            l[#l + 1] = e
        end
        table.sort(l, function(a, b) if a[2] ~= b[2] then return a[2] < b[2] end return a[1] < b[1] end)
        list[class] = l
    end
    return list
end

function CS.Text(list)
    local w = {}
    w[#w + 1] = "-- SPDX-License-Identifier: GPL-3.0-or-later"
    w[#w + 1] = "-- Copyright (C) 2026 gettic"
    w[#w + 1] = "-- Generated by tools\\classspells.lua from CMaNGOS classic-db (https://github.com/cmangos/classic-db, GPL-3.0;"
    w[#w + 1] = "-- numbers only: class trainers' spells, levels, costs, ranks); do not edit. See CREDITS.txt."
    w[#w + 1] = "-- ClassSpells[CLASS] = flat list, 7 numbers per spell: learned spell id, level, cost (copper), the learned id it"
    w[#w + 1] = "-- needs first (previous rank or a quest spell; 0 = none), rank (0 = none), the trainer's teaching spell id, the"
    w[#w + 1] = "-- factions whose class trainers teach it (1 Alliance, 2 Horde, 3 both). Used by Engine\\Training.lua."
    w[#w + 1] = "local _, ns = ..."
    w[#w + 1] = "ns.ClassSpells = {"
    local classes = {}
    for c in pairs(list) do classes[#classes + 1] = c end
    table.sort(classes)
    for _, c in ipairs(classes) do
        w[#w + 1] = "    " .. c .. " = {"
        local row = {}
        for _, e in ipairs(list[c]) do
            row[#row + 1] = ("%d,%d,%d,%d,%d,%d,%d,"):format(e[1], e[2], e[3], e[4], e[5], e[6], e[7] or 3)
            if #row == 6 then
                w[#w + 1] = "        " .. table.concat(row, " ")
                row = {}
            end
        end
        if #row > 0 then w[#w + 1] = "        " .. table.concat(row, " ") end
        w[#w + 1] = "    },"
    end
    w[#w + 1] = "}"
    return table.concat(w, "\n") .. "\n"
end

if argv[1] == "--lib" then return CS end

local sql, out, check = nil, "AllinOneGuide/Data/ClassSpells.lua", false
local trainersFile = "AllinOneGuide/Data/ClassTrainers.lua"
local i = 1
while argv[i] do
    local a = argv[i]
    if a == "--out" then out = argv[i + 1] i = i + 1
    elseif a == "--trainers" then trainersFile = argv[i + 1] i = i + 1
    elseif a == "--check" then check = true
    else sql = a end
    i = i + 1
end
if not sql then
    io.stderr:write("usage: luajit tools/classspells.lua <ClassicDB.sql> [--out file] [--check]\n")
    os.exit(2)
end
local classTrainers = CS.LoadClassTrainers(trainersFile)
if not (classTrainers and next(classTrainers)) then
    io.stderr:write("can't read the class trainers: " .. trainersFile .. "\n")
    os.exit(2)
end
local text = CS.Text(CS.Read(sql, classTrainers))
if check then
    local fh = io.open(out, "rb")
    local old = fh and fh:read("*a")
    if fh then fh:close() end
    if old ~= text then
        io.stderr:write(out .. " differs from the dump (run tools/classspells.lua again)\n")
        os.exit(1)
    end
    print(out .. ": up to date")
    return
end
local oh = assert(io.open(out, "wb"))
oh:write(text)
oh:close()
local nc, ns = 0, 0
for _ in text:gmatch("\n    %u+ = {") do nc = nc + 1 end
for _ in text:gmatch("%d+,%d+,%d+,%d+,%d+,%d+,%d+,") do ns = ns + 1 end
print(("class spells: %d classes, %d spells -> %s"):format(nc, ns, out))
