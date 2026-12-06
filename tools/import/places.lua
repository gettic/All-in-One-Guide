-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Places for steps that have a place in the world but no spot of their own (2026-12-06, the user: "way is there no arrow
-- for horde 1-20 step 61?"): an accept / turn-in / train / get-flight-path / set-hearth / learn step that names no
-- map / x / y gets the spot of its NPC (or game object) from spawn data, and the build fills it in (tools\build.lua,
-- PL.Fill), so no such step is ever left without an arrow. The step's own spot always wins.
--
-- Two parts:
--   1. luajit tools/import/places.lua [--questiedb ../.addons/QuestieDB] [--out packs-src/places/places.lua] [--check]
--      reads a LOCAL QuestieDB copy (Questie project, GPL-3.0, credited in CREDITS.txt; read as data only, nothing is
--      run) and writes packs-src\places\places.lua: numbers only (NPC / object id, uiMapID, x, y in map percent, the
--      quests' starters / enders) for the steps of every pack that need one. --check: compares, writes nothing.
--   2. PL.Fill(routes, places, faction, trainers) (build): fills the steps; PL.Missing(routes) lists the ones left.
-- Which spot when the NPC has several: the one nearest the step placed before it on the route (same map first), else
-- the next placed step, else the first. A train step with no NPC: the class trainer (AllinOneGuide\Data\
-- ClassTrainers.lua) of the step's one class on the pack's side nearest those steps (in game Engine\Trainers.lua still
-- picks the nearest one live). Left without a spot on purpose (PL.Exempt, with the reason): a quest started by an item
-- (it starts where the item is used), a learn step with no NPC (a book, a skill), a train step for several classes
-- (picked live). Objective steps: the ones the guide places in game (Engine\Spots.lua, their mobs' spawn spots) keep no
-- fixed spot; the others get the nearest spawn of their quest's mobs / objects / drop sources (objq).
local args = { ... }
local toolsDir = args[2] or "tools"
local PL = { KINDS = { accept = true, turnin = true, train = true, getfp = true, sethearth = true, learn = true },
    QUESTIEDB = "../.addons/QuestieDB", FLAVOR = "Forever", OUT = "packs-src/places/places.lua", MAX = 8 }
local N_SPAWNS, O_SPAWNS, Q_START, Q_END = 7, 4, 2, 3
-- the dungeons' area ids (QuestieDB quest zoneOrSort, field 17): their objectives have no map to stand on
PL.DUNGEON = { [209] = true, [491] = true, [717] = true, [718] = true, [719] = true, [721] = true, [722] = true, [796] = true,
    [978] = true, [1337] = true, [1477] = true, [1581] = true, [1583] = true, [1584] = true, [2017] = true, [2057] = true,
    [2100] = true, [2437] = true, [2557] = true, [3428] = true, [3429] = true, [2677] = true, [2717] = true, [1977] = true }

-- ------------------------------------------------------------------ choosing a spot
local function Dist(a, m, x, y)
    if not (a and a[1] == m) then return nil end
    return math.sqrt((a[2] - x) ^ 2 + (a[3] - y) ^ 2)
end

-- spots = flat { map, x, y, ... }; near = { map, x, y } (the step before), after = the step after. Returns map, x, y.
function PL.Pick(spots, near, after)
    if type(spots) ~= "table" or #spots < 3 then return nil end
    for _, ref in ipairs({ near, after }) do
        local best, bd
        for k = 1, #spots, 3 do
            local d = Dist(ref, spots[k], spots[k + 1], spots[k + 2])
            if d and (not bd or d < bd) then best, bd = k, d end
        end
        if best then return spots[best], spots[best + 1], spots[best + 2] end
    end
    return spots[1], spots[2], spots[3]
end

local function Join(lists)
    local out = {}
    for _, l in ipairs(lists) do
        for k = 1, #(l or {}) do out[#out + 1] = l[k] end
    end
    return out
end

-- the one class of a step's cond ("class=ROGUE", "class=ROGUE and level>=10"); nil for none or several
function PL.Class(cond)
    if type(cond) ~= "string" then return nil end
    local list = cond:match("class=([%u,]+)")
    if not list or list:find(",", 1, true) then return nil end
    local _, n = cond:gsub("class=", "")
    if n ~= 1 or cond:find("not class", 1, true) or cond:find(" or ", 1, true) then return nil end
    return list
end

-- trainers (ClassTrainers flat lists) of one class on one side -> flat spot list
function PL.TrainerSpots(trainers, class, faction)
    local flat, out = trainers and trainers[class], {}
    if type(flat) ~= "table" then return out end
    local side = faction == "Horde" and 2 or (faction == "Alliance" and 1 or 3)
    local k = 1
    while flat[k] do
        local s, n = flat[k + 1], flat[k + 2]
        if s == 3 or s == side or side == 3 then
            for j = 0, n - 1 do
                local b = k + 3 + j * 3
                out[#out + 1], out[#out + 2], out[#out + 3] = flat[b], flat[b + 1], flat[b + 2]
            end
        end
        k = k + 3 + n * 3
    end
    return out
end

-- The spots a step could stand at (flat list) and where they come from; nil, reason when it has no place.
function PL.Spots(s, places, faction, trainers)
    local P = places or {}
    local npc, obj = P.npc or {}, P.obj or {}
    if type(s.npc) == "number" then
        if s.npc > 0 and npc[s.npc] then return npc[s.npc], "npc" end
        if s.npc < 0 and obj[-s.npc] then return obj[-s.npc], "object" end
        return nil, "npc " .. s.npc .. " has no spawn in the data"
    end
    if s.type == "train" then
        local class = PL.Class(s.cond)
        if not class then return nil, "train step for several classes (trainer picked live)" end
        local t = PL.TrainerSpots(trainers, class, faction)
        if #t > 0 then return t, "trainer" end
        return nil, "no " .. class .. " trainer on this side"
    end
    if (s.type == "accept" or s.type == "turnin") and type(s.quest) == "number" then
        local q = P.quest and P.quest[s.quest]
        if q then
            local who = s.type == "accept" and q[1] or q[2]
            local lists = {}
            for _, id in ipairs(who or {}) do
                if id > 0 then lists[#lists + 1] = npc[id] elseif id < 0 then lists[#lists + 1] = obj[-id] end
            end
            local all = Join(lists)
            if #all > 0 then return all, s.type == "accept" and "starter" or "ender" end
        end
        if s.type == "accept" and P.itemStart and P.itemStart[s.quest] then
            return nil, "started by an item (no fixed place)"
        end
        return nil, "quest " .. s.quest .. " has no " .. (s.type == "accept" and "starter" or "ender") .. " in the data"
    end
    if s.type == "getfp" or s.type == "sethearth" then
        local id = P.service and P.service[s.id]
        if id and npc[id] then return npc[id], "service" end
        return nil, "no flight master / innkeeper known for this step"
    end
    if s.type == "learn" then return nil, "learn step with no NPC (a book or a skill)" end
    if s.type == "objective" then
        local lists = {}
        for _, id in ipairs(type(s.quest) == "number" and P.objq and P.objq[s.quest] or {}) do
            if id > 0 then lists[#lists + 1] = npc[id] elseif id < 0 then lists[#lists + 1] = obj[-id] end
        end
        local all = Join(lists)
        if #all == 0 and type(s.quest) == "number" and P.objspot and P.objspot[s.quest] then all = P.objspot[s.quest] end
        -- an escort / fight with no place in the data: where its NPC (the target button's, buttonNpc) stands
        if #all == 0 and type(s.buttonNpc) == "table" and type(s.buttonNpc[1]) == "number" then all = npc[s.buttonNpc[1]] or all end
        if #all > 0 then return all, "objective" end
        if type(s.quest) == "number" and P.dungeon and P.dungeon[s.quest] then
            return nil, "objective inside a dungeon (no map inside; the route's way to the entrance leads there)"
        end
        return nil, "objective with no known place (no mob, object or drop spawn in the data)"
    end
    return nil, "no NPC, quest or class to find a place by"
end

local function Spotless(s)
    return (PL.KINDS[s.type] or s.type == "objective") and (s.map == nil or s.x == nil or s.y == nil)
end

-- The objective steps the guide finds a place for by itself in game (Engine\Spots.lua SP.Stand: the step's mob, or its
-- quest's mobs in Data\QuestMobs.lua, has spawn spots in packs-src\spots\): those keep no fixed spot (the live spot
-- is the better one). live = { quest mobs = QuestMobs table, spots = { [mob id] = true } }.
function PL.Live(s, live)
    if not live then return false end
    local ids = {}
    for _, id in ipairs({ s.targetNpc, s.npc }) do if type(id) == "number" and id > 0 then ids[#ids + 1] = id end end
    if #ids == 0 and type(s.quest) == "number" then
        for _, id in ipairs(live.mobs and live.mobs[s.quest] or {}) do ids[#ids + 1] = id end
    end
    for _, id in ipairs(ids) do if live.spots[id] then return true end end
    return false
end

-- the mob ids that have spawn spots (packs-src\spots\*.lua targets "<id>@<map>") and the quest mobs (addon data)
function PL.LiveData(L, addon)
    local spots = {}
    for _, f in ipairs(L.ListDir("packs-src/spots", "lua")) do
        local d = L.LoadData("packs-src/spots/" .. f)
        for key in pairs(type(d) == "table" and d.targets or {}) do
            local id = tonumber(tostring(key):match("^(%d+)@"))
            if id then spots[id] = true end
        end
    end
    local ns = {}
    local fn = loadfile((addon or "AllinOneGuide") .. "/Data/QuestMobs.lua")
    if fn then pcall(fn, "x", ns) end
    return { spots = spots, mobs = ns.QuestMobs or {} }
end

-- Fills every spotless step it can (in place). Returns filled, left = { { route, id, type, reason } }, live (objective
-- steps the guide places in game).
function PL.Fill(routes, places, faction, trainers, live)
    local filled, left, nLive = 0, {}, 0
    for _, r in ipairs(routes or {}) do
        local steps = r.steps or {}
        for i, s in ipairs(steps) do
            if Spotless(s) and s.type == "objective" and PL.Live(s, live) then
                nLive = nLive + 1
            elseif Spotless(s) then
                local near, after
                for j = i - 1, 1, -1 do
                    local p = steps[j]
                    if p.map and p.x and p.y then near = { p.map, p.x, p.y } break end
                end
                for j = i + 1, #steps do
                    local p = steps[j]
                    if p.map and p.x and p.y then after = { p.map, p.x, p.y } break end
                end
                local spots, why = PL.Spots(s, places, faction, trainers)
                local m, x, y = PL.Pick(spots, near, after)
                if m then
                    s.map, s.x, s.y = m, x, y
                    filled = filled + 1
                else
                    left[#left + 1] = { route = r.id, id = s.id, type = s.type, reason = why }
                end
            end
        end
    end
    return filled, left, nLive
end

-- Left without a spot on purpose: true, reason (anything else left is a build error). An objective with nothing in
-- the data to place it by is a warning (listed by the build), not an error.
function PL.Exempt(reason)
    reason = tostring(reason or "")
    return reason:find("started by an item", 1, true) ~= nil or reason:find("^learn step") ~= nil
        or reason:find("several classes", 1, true) ~= nil or reason:find("inside a dungeon", 1, true) ~= nil
end
function PL.Warn(reason) return tostring(reason or ""):find("^objective with no known place") ~= nil end

-- ------------------------------------------------------------------ making places.lua
local function Num(v) return (("%.2f"):format(v):gsub("%.?0+$", "")) end

function PL.Text(t, meta)
    local o = {
        "-- SPDX-License-Identifier: GPL-3.0-or-later",
        "-- Copyright (C) 2026 gettic",
        "-- Spots for steps with a place but no map / x / y (tools\\import\\places.lua; the build fills them in, PL.Fill).",
        "-- Generated from QuestieDB (Questie project, https://github.com/Questie/Questie, GPL-3.0" ..
            ((meta and meta.Version) and ("; QuestieDB " .. meta.Version) or "") .. ", src = \"questie\"); numbers only:",
        "-- npc / obj [id] = { uiMapID, x, y, ... } (map percent, at most " .. PL.MAX .. " spots), quest[id] = { starters, enders }",
        "-- (negative = game object), itemStart[quest] = true (started by an item), service[step id] = NPC (from",
        "-- AllinOneGuide\\Data\\ServiceNpcs.lua or the nearest flight master / innkeeper), objq[quest] = the objective's",
        "-- mobs / objects / drop sources. Converted and changed by gettic; do not edit. See CREDITS.txt.",
        "return {",
    }
    local function Section(name, map, row)
        local ids = {}
        for id in pairs(map) do ids[#ids + 1] = id end
        table.sort(ids, function(a, b) return tostring(a) < tostring(b) end)
        if type(ids[1]) == "number" then table.sort(ids) end
        o[#o + 1] = "    " .. name .. " = {"
        for _, id in ipairs(ids) do
            local key = type(id) == "number" and ("[" .. id .. "]") or ("[%q]"):format(id)
            o[#o + 1] = "        " .. key .. " = " .. row(map[id]) .. ","
        end
        o[#o + 1] = "    },"
    end
    local function Flat(f)
        local p = {}
        for k = 1, #f, 3 do p[#p + 1] = f[k] .. ", " .. Num(f[k + 1]) .. ", " .. Num(f[k + 2]) end
        return "{ " .. table.concat(p, ", ") .. " }"
    end
    local function Ids(l)
        local p = {}
        for _, v in ipairs(l or {}) do p[#p + 1] = tostring(v) end
        return "{ " .. table.concat(p, ", ") .. (#p > 0 and " }" or "}")
    end
    Section("npc", t.npc, Flat)
    Section("obj", t.obj, Flat)
    Section("quest", t.quest, function(q) return "{ " .. Ids(q[1]) .. ", " .. Ids(q[2]) .. " }" end)
    Section("itemStart", t.itemStart, function() return "true" end)
    Section("service", t.service, function(v) return tostring(v) end)
    Section("objq", t.objq or {}, Ids)
    Section("objspot", t.objspot or {}, Flat)
    Section("dungeon", t.dungeon or {}, function() return "true" end)
    o[#o + 1] = "}"
    return table.concat(o, "\n") .. "\n"
end

local function Cap(flat)
    while #flat > PL.MAX * 3 do flat[#flat] = nil flat[#flat] = nil flat[#flat] = nil end
    return flat
end

local function Low(list)
    local out = {}
    for _, v in ipairs(type(list) == "table" and list or {}) do if type(v) == "number" then out[#out + 1] = v end end
    return out
end

function PL.Main(argv)
    local dir, out, check = PL.QUESTIEDB, PL.OUT, false
    local i = 1
    while i <= #argv do
        local a = argv[i]
        if a == "--questiedb" then dir = argv[i + 1] i = i + 1
        elseif a == "--out" then out = argv[i + 1] i = i + 1
        elseif a == "--check" then check = true end
        i = i + 1
    end
    local PC = assert(loadfile(toolsDir .. "/packcheck.lua"))("--lib", toolsDir)
    local L = PC.Lib()
    local QS = assert(loadfile(toolsDir .. "/import/questie-spawns.lua"))("--lib", toolsDir)
    -- every spotless step of every pack (expanded like the build does)
    local steps, near = {}, {}
    for _, f in ipairs(L.ListDir("packs-src", "lua")) do
        local t = L.LoadData("packs-src/" .. f)
        if L.IsPack(t) then
            for _, r in ipairs((L.Expand(t))) do
                local last
                for _, s in ipairs(r.steps) do
                    if Spotless(s) then
                        steps[#steps + 1] = s
                        near[s] = last
                    elseif s.map and s.x and s.y then
                        last = { s.map, s.x, s.y }
                    end
                end
            end
        end
    end
    local ns = {}
    local svc = loadfile("AllinOneGuide/Data/ServiceNpcs.lua")
    if svc then svc("x", ns) end
    local wantQ, wantN, wantO, wantObj = {}, {}, {}, {}
    local service = {}
    local live = PL.LiveData(L)
    for _, s in ipairs(steps) do
        -- (objectives placed in game, Spots.Stand, need nothing here)
        local placedLive = s.type == "objective" and PL.Live(s, live)
        if placedLive then
            live.count = (live.count or 0) + 1
        elseif s.type == "objective" and type(s.npc) ~= "number" then
            if type(s.quest) == "number" then wantObj[s.quest] = true end
            if type(s.buttonNpc) == "table" and type(s.buttonNpc[1]) == "number" then wantN[s.buttonNpc[1]] = true end
        elseif type(s.npc) == "number" then
            if s.npc > 0 then wantN[s.npc] = true else wantO[-s.npc] = true end
        elseif (s.type == "accept" or s.type == "turnin") and type(s.quest) == "number" then
            wantQ[s.quest] = true
        elseif (s.type == "getfp" or s.type == "sethearth") and type((ns.ServiceNpcs or {})[s.id]) == "number" then
            service[s.id] = ns.ServiceNpcs[s.id]
            wantN[service[s.id]] = true
        end
    end
    local toc = dir .. "/QuestieDB_" .. PL.FLAVOR .. ".toc"
    local areaMaps, err = QS.AreaMaps(dir .. "/support/" .. PL.FLAVOR .. "/Zones/areaIdToUiMapId.lua")
    if not areaMaps then print("ERROR " .. tostring(err)) return 1 end
    local qe = QS.ReadEntities(toc, { Quest = { ids = wantQ, fields = { S = true, [Q_START] = true, [Q_END] = true } } })
    if not qe then print("ERROR can't read " .. toc) return 1 end
    local quest, itemStart = {}, {}
    for q, e in pairs(qe.Quest) do
        local st, en = e[Q_START] or {}, e[Q_END] or {}
        local s, d = {}, {}
        for _, id in ipairs(Low(st[1])) do s[#s + 1] = id wantN[id] = true end
        for _, id in ipairs(Low(st[2])) do s[#s + 1] = -id wantO[id] = true end
        for _, id in ipairs(Low(en[1])) do d[#d + 1] = id wantN[id] = true end
        for _, id in ipairs(Low(en[2])) do d[#d + 1] = -id wantO[id] = true end
        if #s > 0 or #d > 0 then quest[q] = { s, d } end
        if #s == 0 and #Low(st[3]) > 0 then itemStart[q] = true end
    end
    -- objective steps the guide can't place in game: the quest's mobs, objects, and the mobs / objects its items
    -- drop from (QuestieDB quest objectives field 10, item npcDrops 2 / objectDrops 3)
    local objq, objspot, dungeon = {}, {}, {}
    do
        local oe = QS.ReadEntities(toc, { Quest = { ids = wantObj, fields = { S = true, [10] = true, [17] = true } } })
        local items, perQ = {}, {}
        for q, e in pairs(oe and oe.Quest or {}) do
            local o = type(e[10]) == "table" and e[10] or {}
            local ids, it = {}, {}
            for _, c in ipairs(type(o[1]) == "table" and o[1] or {}) do
                if type(c) == "table" and type(c[1]) == "number" then ids[#ids + 1] = c[1] end
            end
            for _, c in ipairs(type(o[2]) == "table" and o[2] or {}) do
                if type(c) == "table" and type(c[1]) == "number" then ids[#ids + 1] = -c[1] end
            end
            for _, k in ipairs(type(o[5]) == "table" and o[5] or {}) do
                if type(k) == "table" and type(k[2]) == "number" then ids[#ids + 1] = k[2] end
            end
            for _, c in ipairs(type(o[3]) == "table" and o[3] or {}) do
                if type(c) == "table" and type(c[1]) == "number" then it[#it + 1] = c[1] items[c[1]] = true end
            end
            perQ[q] = { ids = ids, items = it }
            if PL.DUNGEON[tonumber(e[17]) or 0] then dungeon[q] = true end
            -- an event / exploration objective (escort, "go to"): its own place (triggerEnd, field 10 [4] = { text,
            -- { [areaId] = { { x, y }, ... } } })
            local te = type(o[4]) == "table" and o[4][2]
            if type(te) == "table" then
                local f = QS.Flatten(te, areaMaps, {})
                if #f > 0 then objspot[q] = Cap(f) end
            end
        end
        local ie = QS.ReadEntities(toc, { Item = { ids = items, fields = { S = true, [2] = true, [3] = true } } })
        for q, p in pairs(perQ) do
            local seen = {}
            for _, id in ipairs(p.ids) do seen[id] = true end
            for _, item in ipairs(p.items) do
                local e = ie and ie.Item[item] or {}
                for _, c in ipairs(Low(e[2])) do if not seen[c] then seen[c] = true p.ids[#p.ids + 1] = c end end
                for _, c in ipairs(Low(e[3])) do if not seen[-c] then seen[-c] = true p.ids[#p.ids + 1] = -c end end
            end
            -- at most 12 sources (a common drop has many)
            local keep = {}
            for k = 1, math.min(12, #p.ids) do keep[k] = p.ids[k] end
            if #keep > 0 then
                objq[q] = keep
                for _, id in ipairs(keep) do if id > 0 then wantN[id] = true else wantO[-id] = true end end
            end
        end
    end
    -- get-flight-path / set-hearth steps with no NPC known: the nearest flight master (flag 8) / innkeeper (flag 128)
    -- to the step placed before it, on the same map
    local open = {}
    for _, s in ipairs(steps) do
        if (s.type == "getfp" or s.type == "sethearth") and type(s.npc) ~= "number" and not service[s.id] and near[s] then
            open[#open + 1] = s
        end
    end
    if #open > 0 then
        local bit = require("bit")
        local all = setmetatable({}, { __index = function() return true end })
        local fe = QS.ReadEntities(toc, { Npc = { ids = all, fields = { S = true, [15] = true } } })
        local fm, inn = {}, {}
        for id, e in pairs(fe and fe.Npc or {}) do
            local f = tonumber(e[15]) or 0
            if bit.band(f, 8) ~= 0 then fm[id] = true end
            if bit.band(f, 128) ~= 0 then inn[id] = true end
        end
        local ids = {}
        for id in pairs(fm) do ids[id] = true end
        for id in pairs(inn) do ids[id] = true end
        local se = QS.ReadEntities(toc, { Npc = { ids = ids, fields = { [N_SPAWNS] = true } } })
        for _, s in ipairs(open) do
            local pool, best, bd = s.type == "getfp" and fm or inn, nil, nil
            for id in pairs(pool) do
                local f = se.Npc[id] and QS.Flatten(se.Npc[id][N_SPAWNS], areaMaps, {}) or {}
                for k = 1, #f, 3 do
                    local d = Dist(near[s], f[k], f[k + 1], f[k + 2])
                    if d and (not bd or d < bd) then best, bd = id, d end
                end
            end
            if best and bd < 15 then
                service[s.id] = best
                wantN[best] = true
            end
        end
    end
    local ents, stats, meta = QS.ReadEntities(toc, { Npc = { ids = wantN, fields = { [N_SPAWNS] = true } },
        Object = { ids = wantO, fields = { [O_SPAWNS] = true } } })
    local npc, obj = {}, {}
    stats = stats or {}
    for id, e in pairs(ents.Npc) do
        local f = QS.Flatten(e[N_SPAWNS], areaMaps, stats)
        if #f > 0 then npc[id] = Cap(f) end
    end
    for id, e in pairs(ents.Object) do
        local f = QS.Flatten(e[O_SPAWNS], areaMaps, stats)
        if #f > 0 then obj[id] = Cap(f) end
    end
    local text = PL.Text({ npc = npc, obj = obj, quest = quest, itemStart = itemStart, service = service, objq = objq, objspot = objspot, dungeon = dungeon }, meta)
    local fh = io.open(out, "rb")
    local old = fh and fh:read("*a")
    if fh then fh:close() end
    local nn, no = 0, 0
    for _ in pairs(npc) do nn = nn + 1 end
    for _ in pairs(obj) do no = no + 1 end
    print(("places: %d spotless steps, %d NPCs and %d objects with spots, %d quests, %d bytes"):format(#steps, nn, no,
        (function() local n = 0 for _ in pairs(quest) do n = n + 1 end return n end)(), #text))
    if check then
        if old ~= text then print("ERROR " .. out .. " is out of date: run tools/import/places.lua") return 1 end
        return 0
    end
    if old ~= text then
        local w = assert(io.open(out, "wb"))
        w:write(text)
        w:close()
        print("wrote " .. out)
    end
    return 0
end

if args[1] == "--lib" then return PL end
os.exit(PL.Main(args))
