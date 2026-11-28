-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Writes AllinOneGuide\Data\ServiceNpcs.lua for the 3D view (plans\3d-models\plan.md part D): for the shipped
-- packs' get-flight-path, set-hearth and train steps that name no NPC, the nearest NPC of that service (flight
-- master, innkeeper, your class's trainer) to where the step happens (its own spot, else the last spot before it
-- in its route), on the same zone map and at most MAX_PCT map percent away.
--   ServiceNpcs[step id] = creature id, or { [CLASS] = creature id, ... } for a train step (per class it is for)
-- Source: a LOCAL CMaNGOS classic-db SQL dump (https://github.com/cmangos/classic-db, GPL-3.0), read as TEXT only:
-- creature_template NpcFlags (8 flight master, 128 innkeeper) / TrainerType / TrainerClass, creature spawns (world
-- positions turned into zone percent by tools\import\cmangos.lua's fit against our own packs' NPC spots).
-- Run from the repository folder:
--   luajit tools/service_npcs.lua <ClassicDB.sql> [--routes dir]... [--out file] [--check]
local argv = { ... }
local MI = assert(loadfile("tools/model_ids.lua"))("--lib")
local QG = assert(loadfile("tools/quest_givers.lua"))("--lib")
local CM = assert(loadfile("tools/import/cmangos.lua"))()
local HP = assert(loadfile("tools/import/huntpath.lua"))("--lib", "tools")
local Lib = assert(loadfile("tools/packlib.lua"))()
local SN = { MAX_PCT = 15 }
SN.CLASS = { WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5, SHAMAN = 7, MAGE = 8, WARLOCK = 9, DRUID = 11 }
SN.CLASSES = { "DRUID", "HUNTER", "MAGE", "PALADIN", "PRIEST", "ROGUE", "SHAMAN", "WARLOCK", "WARRIOR" }

-- Steps in file order per route file, with the spot they happen at (own or the last one before).
function SN.Steps(texts)
    local out = {}
    for _, text in ipairs(texts) do
        local lastMap, lastX, lastY
        for row in text:gmatch('\n%s*"([^"\n]*)",?') do
            if select(2, row:gsub("|", "")) >= 12 then
                local f, i = {}, 1
                for part in (row .. "|"):gmatch("([^|]*)|") do f[i] = part i = i + 1 end
                local map, x, y = tonumber(f[5]), tonumber(f[6]), tonumber(f[7])
                if map and x and y then lastMap, lastX, lastY = map, x, y end
                local extra = f[14] or ""
                local npc, target = tonumber(f[4]), tonumber(extra:match("targetNpc=(%d+)"))
                local classes = {}
                for c in (f[12] or ""):gmatch("class=(%u+)") do if SN.CLASS[c] then classes[#classes + 1] = c end end
                out[#out + 1] = { id = f[1], type = f[2], has = (npc and npc > 0) or (target and target > 0),
                    map = map and x and y and map or lastMap, x = map and x and y and x or lastX, y = map and x and y and y or lastY,
                    classes = classes }
            end
        end
    end
    return out
end

function SN.Main(args)
    local sql, routes, outPath, check = nil, {}, "AllinOneGuide/Data/ServiceNpcs.lua", false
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
        io.stderr:write("use: luajit tools/service_npcs.lua <ClassicDB.sql> [--routes dir] [--out file] [--check]\n")
        return 2
    end
    if #routes == 0 then routes = { "AllinOneGuide/Routes", "AllinOneGuide_Horde/Routes", "AllinOneGuide_Alliance/Routes" } end
    local texts = {}
    for _, dir in ipairs(routes) do
        for _, p in ipairs(MI.ListLua(dir)) do texts[#texts + 1] = assert(MI.ReadFile(p)) end
    end
    -- the services: flight masters, innkeepers, class trainers (TrainerType 0 = class)
    local T = assert(QG.Rows(sql, { creature_template = 74 }))
    local fm, inn, trainer = {}, {}, {}
    for _, v in ipairs(T.creature_template) do
        local e, flags = tonumber(v[1]), tonumber(v[17]) or 0
        if flags % 16 >= 8 then fm[#fm + 1] = e end
        if flags % 256 >= 128 then inn[#inn + 1] = e end
        local tclass = tonumber(v[74]) or 0
        if flags % 32 >= 16 and tonumber(v[72]) == 0 and tclass > 0 then
            trainer[tclass] = trainer[tclass] or {}
            local l = trainer[tclass]
            l[#l + 1] = e
        end
    end
    local db = assert(CM.Read(sql))
    local calibrate = {}
    for _, f in ipairs(Lib.ListDir("packs-src", "lua")) do calibrate[#calibrate + 1] = "packs-src/" .. f end
    local fits = CM.Calibrate(HP.Ours(calibrate), db.creatures)
    local function Nearest(list, m, x, y)
        if not (m and x and y) then return nil end
        local best, bd
        for _, e in ipairs(list) do
            for _, p in ipairs(CM.ZonePoints(db, fits, e, m)) do
                local d = math.sqrt((p[1] - x) ^ 2 + (p[2] - y) ^ 2)
                if d <= SN.MAX_PCT and (not bd or d < bd or (d == bd and e < best)) then best, bd = e, d end
            end
        end
        return best
    end
    local out, n, found = {}, 0, 0
    for _, s in ipairs(SN.Steps(texts)) do
        if not s.has and (s.type == "getfp" or s.type == "sethearth" or s.type == "train" or s.type == "learn") then
            n = n + 1
            local v
            if s.type == "getfp" then v = Nearest(fm, s.map, s.x, s.y)
            elseif s.type == "sethearth" then v = Nearest(inn, s.map, s.x, s.y)
            elseif #s.classes > 0 or s.type == "train" then
                local t = {}
                local any = false
                for _, c in ipairs(#s.classes > 0 and s.classes or SN.CLASSES) do
                    local e = Nearest(trainer[SN.CLASS[c]] or {}, s.map, s.x, s.y)
                    if e then t[c] = e any = true end
                end
                v = any and t or nil
            end
            if v then out[s.id] = v found = found + 1 end
        end
    end
    local ids = {}
    for k in pairs(out) do ids[#ids + 1] = k end
    table.sort(ids)
    local lines = {
        "-- SPDX-License-Identifier: GPL-3.0-or-later",
        "-- Copyright (C) 2026 gettic",
        "-- Generated by tools\\service_npcs.lua from a CMaNGOS classic-db dump (https://github.com/cmangos/classic-db,",
        "-- GPL-3.0; creature_template NpcFlags / TrainerClass, creature spawns; src = \"cmangos\"); do not edit. See CREDITS.txt.",
        "-- Step id -> the nearest flight master / innkeeper, or { [CLASS] = class trainer } (3D view of steps without an NPC).",
        "local _, ns = ...",
        "ns.ServiceNpcs = {",
    }
    for _, id in ipairs(ids) do
        local v = out[id]
        if type(v) == "table" then
            local parts = {}
            for _, c in ipairs(SN.CLASSES) do if v[c] then parts[#parts + 1] = ("%s = %d"):format(c, v[c]) end end
            lines[#lines + 1] = ("    [%q] = { %s },"):format(id, table.concat(parts, ", "))
        else
            lines[#lines + 1] = ("    [%q] = %d,"):format(id, v)
        end
    end
    lines[#lines + 1] = "}"
    local text = table.concat(lines, "\n") .. "\n"
    local summary = ("%d of %d service steps without an NPC get one"):format(found, n)
    if check then
        if MI.ReadFile(outPath) ~= text then
            io.stderr:write(outPath .. " is out of date (run tools/service_npcs.lua)\n")
            return 1
        end
        print("service npcs: up to date (" .. summary .. ")")
        return 0
    end
    local fh = assert(io.open(outPath, "wb"))
    fh:write(text)
    fh:close()
    print("service npcs: " .. summary .. " -> " .. outPath)
    return 0
end

if argv[1] == "--lib" then return SN end
os.exit(SN.Main(argv))
