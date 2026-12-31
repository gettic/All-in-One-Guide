-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Writes AllinOneGuide\Data\Quests.lua: the quest facts of our routes, read from a checkout of AllTheThings (MIT, see
-- AllinOneGuide\Licenses\CREDITS.txt). Only the quests a pack source uses are taken, and only ids, names and numbers.
--   luajit tools/questfacts.lua <AllTheThings folder> <pack source> ... [--list] [--out AllinOneGuide/Data/Quests.lua]
-- --list prints every quest of the zones instead (giver, limits, goals and places), to write a route from.
-- The zone files are code made for that project's own parser: here they run with an environment that holds nothing but
-- stand-ins, so they can't call anything. The names are in the comments of their lines.
-- They have no field for who takes a quest: that comes from the npc of the pack's own turnin step, or stays 0.
local here = (arg and arg[0] or "tools/questfacts.lua"):gsub("\\", "/"):match("^(.*)/[^/]*$") or "."
local Lib = assert(loadfile(here .. "/packlib.lua"))()
local QF = { ZONES = ".contrib/.db/forever/zones/",
    FILES = { "eastern kingdoms/tirisfal glades.lua", "eastern kingdoms/1 - undercity.lua",
        "eastern kingdoms/silverpine forest.lua", "kalimdor/the barrens.lua", "kalimdor/1 - orgrimmar.lua",
        "kalimdor/durotar.lua", "kalimdor/mulgore.lua", "kalimdor/1 - thunder bluff.lua",
        "eastern kingdoms/elwynn forest.lua", "eastern kingdoms/1 - stormwind city.lua",
        "eastern kingdoms/dun morogh.lua", "eastern kingdoms/1 - ironforge.lua", "kalimdor/teldrassil.lua",
        "kalimdor/1 - darnassus.lua", "kalimdor/moonglade.lua", "kalimdor/darkshore.lua",
        "kalimdor/ashenvale.lua", "eastern kingdoms/loch modan.lua", "eastern kingdoms/westfall.lua",
        "eastern kingdoms/redridge mountains.lua", "eastern kingdoms/duskwood.lua",
        "eastern kingdoms/hillsbrad foothills.lua", "eastern kingdoms/alterac mountains.lua",
        "eastern kingdoms/arathi highlands.lua", "eastern kingdoms/wetlands.lua", "eastern kingdoms/badlands.lua",
        "eastern kingdoms/stranglethorn vale.lua", "eastern kingdoms/swamp of sorrows.lua",
        "eastern kingdoms/the hinterlands.lua", "eastern kingdoms/searing gorge.lua", "eastern kingdoms/blasted lands.lua",
        "eastern kingdoms/riverglades.lua", "kalimdor/stonetalon mountains.lua", "kalimdor/thousand needles.lua",
        "kalimdor/desolace.lua", "kalimdor/dustwallow marsh.lua", "kalimdor/feralas.lua", "kalimdor/tanaris.lua",
        "kalimdor/shendralas.lua", "eastern kingdoms/burning steppes.lua", "eastern kingdoms/western plaguelands.lua",
        "eastern kingdoms/eastern plaguelands.lua", "eastern kingdoms/deadwind pass.lua",
        "eastern kingdoms/blackrock mountain.lua", "kalimdor/azshara.lua", "kalimdor/felwood.lua",
        "kalimdor/un'goro crater.lua", "kalimdor/silithus.lua", "kalimdor/winterspring.lua",
        "kalimdor/mount hyjal.lua", "kalimdor/timbermaw hold.lua",
        "../dungeons & raids/zul'farrak.lua",
        "zephras isle.lua" },
    MAPS = { TIRISFAL_GLADES = 1420, SILVERPINE_FOREST = 1421, UNDERCITY = 1458, EASTERN_KINGDOMS = 1415,
        THE_BARRENS = 1413, ORGRIMMAR = 1454, THUNDER_BLUFF = 1456, DUROTAR = 1411, MULGORE = 1412,
        ELWYNN_FOREST = 1429, STORMWIND_CITY = 1453, DUN_MOROGH = 1426, IRONFORGE = 1455, TELDRASSIL = 1438,
        DARNASSUS = 1457, ZEPHRAS_ISLE = 2521, DARKSHORE = 1439, MOONGLADE = 1450, LOCH_MODAN = 1432, ASHENVALE = 1440,
        WESTFALL = 1436, REDRIDGE_MOUNTAINS = 1433, DUSKWOOD = 1431, HILLSBRAD_FOOTHILLS = 1424,
        ALTERAC_MOUNTAINS = 1416, ARATHI_HIGHLANDS = 1417, WETLANDS = 1437, BADLANDS = 1418, STRANGLETHORN_VALE = 1434,
        SWAMP_OF_SORROWS = 1435, THE_HINTERLANDS = 1425, SEARING_GORGE = 1427, BLASTED_LANDS = 1419,
        STONETALON_MOUNTAINS = 1442, THOUSAND_NEEDLES = 1441, DESOLACE = 1443, DUSTWALLOW_MARSH = 1445, FERALAS = 1444,
        TANARIS = 1446, RIVERGLADES = 2548, SHENDRALAS = 2652, BURNING_STEPPES = 1428,
        WESTERN_PLAGUELANDS = 1422, EASTERN_PLAGUELANDS = 1423, DEADWIND_PASS = 1430, AZSHARA = 1447, FELWOOD = 1448,
        MOUNT_HYJAL = 2482, UNGORO_CRATER = 1449, SILITHUS = 1451, WINTERSPRING = 1452 },
    -- bits as Engine\QuestGiver.lua reads them
    RACES = { HUMAN = 1, ORC = 2, DWARF = 4, NIGHTELF = 8, UNDEAD = 16, TAUREN = 32, GNOME = 64, TROLL = 128 },
    CLASSES = { WARRIOR = 1, PALADIN = 2, HUNTER = 4, ROGUE = 8, PRIEST = 16, SHAMAN = 64, MAGE = 128, WARLOCK = 256,
        DRUID = 1024 },
    -- "comes first" entries that can't be right:
    -- Rediscovering the Light is a level 2 quest after a level 8 one
    -- AllTheThings leaves these out; every player recorded in Forever took them only after the other one, and forever-db
    -- says so too
    PRE = { [98389] = { 376 }, [96656] = { 382 } },
    NO_PRE = { [1093] = true, [455] = true, [305] = true, [90902] = true, [844] = true, [870] = true, [871] = true, [6063] = true, [6064] = true,
        [729] = true, [982] = true },
    GONE = { [785] = true },   -- named as "comes first", but not in the game
    -- one of the quests before it is enough
    ANY = { [6761] = true, [3444] = true, [3761] = true, [4496] = true, [8421] = true, [8412] = true, [5096] = true, [1123] = true, [1124] = true, [6383] = true, [1530] = true, [1508] = true, [2460] = true, [95288] = true, [1799] = true, [322] = true, [1649] = true, [5092] = true, [5149] = true, [8280] = true, [5244] = true, [4490] = true,
        [1882] = true, [794] = true, [1524] = true, [6062] = true, [1639] = true, [1688] = true, [413] = true, [1678] = true,
        [1683] = true, [5921] = true, [5929] = true, [1641] = true, [2281] = true, [1645] = true, [6061] = true, [5922] = true,
        [5930] = true, [92515] = true, [92516] = true, [92517] = true, [92553] = true, [93318] = true, [93319] = true,
        [93951] = true },
}

local function Named(k) return "=" .. k end
local function Const(v) return type(v) == "string" and v:match("^=(.+)$") or nil end

-- One zone file -> its quests as { id, t }, in the order of the file.
function QF.Read(path, names)
    local text = assert(Lib.ReadFile(path), "can't read " .. path)
    local function Name(kind, id, name)
        name = name:gsub("%s*<.->", ""):gsub("%s*%[.-%]", ""):gsub("%s*%(P?QI!%)", ""):gsub("%s+$", "")
        id = tonumber(id)
        if name ~= "" and not names[kind][id] then names[kind][id] = name end
    end
    for line in text:gmatch("[^\r\n]+") do
        local code, note = line:match("^%s*(.-)%s*%-%-%s*(.+)$")
        if code then
            local kind, id = code:match('{%s*"([nio])",%s*(%d+)%s*}')
            if kind then Name(kind, id, note) end
            id = code:match("^qg = (%d+),$") or code:match("^cr = (%d+),$") or code:match("^n%((%d+),")
            if id then Name("n", id, note) end
            id = code:match("^qi = (%d+),$") or code:match("^i%((%d+)")
            if id then Name("i", id, note) end
            id = code:match("^q%((%d+),")
            if id then Name("q", id, note) end
            id = code:match("^(%d+),$")
            if id then Name("bare", id, note) end
        end
    end
    local list = {}
    -- { allianceQuestData = q(..), hordeQuestData = q(..), lvl = .., groups = .. }: one quest per side, the rest holds for both
    local function Sides(t)
        for _, e in ipairs(type(t) == "table" and t or {}) do
            for side, races in pairs(type(e) == "table" and { allianceQuestData = "=ALLIANCE_ONLY", hordeQuestData = "=HORDE_ONLY" } or {}) do
                local own = rawget(e, side)
                own = type(own) == "table" and rawget(own, "ownQuest")
                if own then
                    for k, v in pairs(e) do
                        if k ~= "allianceQuestData" and k ~= "hordeQuestData" and own[k] == nil then own[k] = v end
                    end
                    if own.races == nil then own.races = races end
                end
            end
        end
    end
    local stub
    stub = setmetatable({}, { __index = function() return stub end, __newindex = function() end,
        __call = function(_, a, b)
        Sides(a)
        Sides(b)
        return type(b) == "table" and b or type(a) == "table" and a or setmetatable({}, { __concat = function() return "" end })
    end })
    local map = setmetatable({}, { __index = function(_, k) return Named(k) end })
    local env = setmetatable({ MAP = map, NEUTRAL = 0, HONORED = 9000, REVERED = 21000,   -- some files count with these
        q = function(id, t) list[#list + 1] = { id = id, t = type(t) == "table" and t or {}, file = path }
            return { ownQuest = list[#list].t } end,
        objective = function(n, t) t = type(t) == "table" and t or {} t.goal = n return t end,
    }, { __index = function(_, k) return k:match("^[A-Z][A-Z_%d]+$") and Named(k) or stub end,
        __newindex = function() end })
    local chunk = assert(loadstring(text, "@" .. path))
    setfenv(chunk, env)
    assert(pcall(chunk))
    return list
end

local function List(one, many)
    if type(many) == "table" then return many end
    return one ~= nil and { one } or {}
end

-- The places of an entry as { map id, x, y } lists.
function QF.Places(t)
    local out = {}
    for _, c in ipairs(List(t.coord, t.coords)) do
        local m = type(c) == "table" and QF.MAPS[Const(c[3]) or ""]
        if m then out[#out + 1] = { m, c[1], c[2] } end
    end
    return out
end

local function Bits(list, bits)
    local n = 0
    for _, v in ipairs(type(list) == "table" and list or {}) do n = n + (bits[Const(v) or ""] or 0) end
    return n > 0 and n or nil
end

-- { giver, places, lv, r, c, pre, goals = { { n, mobs, items, objects, people, places } } }
function QF.Quest(q)
    local t = q.t
    local o = { id = q.id, lv = tonumber(t.lvl), places = QF.Places(t), goals = {} }
    local g = List(t.qg, t.qgs)[1]
    for _, p in ipairs(List(t.provider, t.providers)) do
        if not g and p[1] == "n" then g = p[2] elseif not g and p[1] == "o" then g = -p[2] end
        if p[1] == "i" then o.item = p[2] end
    end
    o.giver = g or 0
    o.r = Bits(t.races, QF.RACES)
    if t.races == "=HORDE_PALADINS" then o.r = QF.RACES.UNDEAD end
    o.c = Bits(t.classes, QF.CLASSES)
    local pre = List(t.sourceQuest, t.sourceQuests)
    if #pre == 0 and QF.PRE[q.id] then pre = QF.PRE[q.id] end
    if #pre > 0 and not QF.NO_PRE[q.id] then o[QF.ANY[q.id] and "any" or "pre"] = pre end
    for _, e in ipairs(type(t.groups) == "table" and t.groups or {}) do
        if type(e) == "table" and e.goal then
            local goal = { n = e.goal, mobs = {}, items = {}, objects = {}, people = {}, places = QF.Places(e) }
            for _, p in ipairs(List(e.provider, e.providers)) do
                local to = p[1] == "n" and goal.people or p[1] == "i" and goal.items or goal.objects
                to[#to + 1] = p[2]
            end
            for _, id in ipairs(List(e.cr, e.crs)) do goal.mobs[#goal.mobs + 1] = id end
            for _, c in ipairs(type(e.cost) == "table" and e.cost or {}) do
                if type(c) == "table" and c[1] == "i" then goal.items[#goal.items + 1] = c[2] end
            end
            o.goals[#o.goals + 1] = goal
        end
    end
    return o
end

local function Sorted(t)
    local k = {}
    for id in pairs(t) do k[#k + 1] = id end
    table.sort(k)
    return k
end
local function Join(t) return table.concat(t, ", ") end

function QF.Write(quests, names, enders, trainers)
    local L = { "-- SPDX-License-Identifier: GPL-3.0-or-later", "-- Copyright (C) 2026 gettic",
        "-- Generated by tools\\questfacts.lua: the facts of the quests our routes use. Never edit by hand.",
        "-- What each table holds: Data\\Own.lua.", "local _, ns = ...", "local G, R, M, O, N, I, T = ns.QuestGivers, ns.QuestReq, ns.QuestMobs, ns.QuestMobGoal, ns.MobNames, ns.ItemNames, ns.QuestItems" }
    local mobs, items = {}, {}
    local function Add(...) L[#L + 1] = string.format(...) end
    for _, id in ipairs(Sorted(quests)) do
        local q = quests[id]
        Add("G[%d] = { %d, %d }", id, q.giver, enders[id] or 0)
        if q.giver > 0 then mobs[q.giver] = true end
        if (enders[id] or 0) > 0 then mobs[enders[id]] = true end
        local f = {}
        if q.lv then f[#f + 1] = "lv = " .. q.lv end
        if q.r then f[#f + 1] = "r = " .. q.r end
        if q.c then f[#f + 1] = "c = " .. q.c end
        if q.pre then f[#f + 1] = "pre = { " .. Join(q.pre) .. " }" end
        if q.any then f[#f + 1] = "any = { " .. Join(q.any) .. " }" end
        if #f > 0 then Add("R[%d] = { %s }", id, Join(f)) end
        local kill, seen, goal, most = {}, {}, {}, 0
        for _, g in ipairs(q.goals) do
            for _, list in ipairs({ g.mobs, #g.items == 0 and g.people or {} }) do
                for _, m in ipairs(list) do
                    mobs[m] = true
                    if not seen[m] then seen[m], kill[#kill + 1] = true, m end
                    goal[m] = goal[m] == nil and g.n or goal[m] == g.n and g.n or 0
                    most = math.max(most, g.n)
                end
            end
            for _, i in ipairs(g.items) do items[i] = items[i] or id end
        end
        if #kill > 0 then Add("M[%d] = { %s }", id, Join(kill)) end
        -- which goal each mob is for, where a quest has more than one (0 = several)
        for _, g in ipairs(q.goals) do most = math.max(most, g.n) end
        if #kill > 0 and most > 1 then
            local t = { "n = " .. most }
            for _, m in ipairs(kill) do t[#t + 1] = ("[%d] = %d"):format(m, goal[m]) end
            Add("O[%d] = { %s }", id, Join(t))
        end
    end
    for _, side in ipairs(trainers) do mobs[side] = true end
    for _, id in ipairs(Sorted(mobs)) do
        local n = names.n[id] or names.bare[id]
        if n then Add("N[%d] = %q", id, n) end
    end
    for _, id in ipairs(Sorted(items)) do
        if names.i[id] then Add("I[%d] = %q", id, names.i[id]) end
        Add("T[%d] = { q = %d }", id, items[id])
    end
    return table.concat(L, "\n") .. "\n"
end

function QF.Show(q, names)
    local function Who(id) return (id < 0 and names.o[-id] or names.n[id] or names.bare[id] or "?") .. " " .. id end
    local function Where(places)
        local t = {}
        for i, p in ipairs(places) do if i <= 4 then t[i] = p[1] .. "/" .. p[2] .. "/" .. p[3] end end
        return table.concat(t, " ")
    end
    print(("%d %s | %s | %s | lv %s r %s c %s pre %s"):format(q.id, names.q[q.id] or "?", Who(q.giver), Where(q.places),
        tostring(q.lv), tostring(q.r), tostring(q.c), q.pre and Join(q.pre) or "-"))
    for _, g in ipairs(q.goals) do
        local t = {}
        for _, m in ipairs(g.mobs) do t[#t + 1] = Who(m) end
        for _, m in ipairs(g.people) do t[#t + 1] = Who(m) end
        for _, i in ipairs(g.items) do t[#t + 1] = "item " .. (names.i[i] or "?") .. " " .. i end
        for _, i in ipairs(g.objects) do t[#t + 1] = "object " .. (names.o[i] or "?") .. " " .. i end
        print("    " .. tostring(g.n) .. ": " .. Join(t) .. " | " .. Where(g.places))
    end
end

local function Main(argv)
    local root, packs, out, show = nil, {}, "AllinOneGuide/Data/Quests.lua", false
    local i = 1
    while argv[i] do
        if argv[i] == "--out" then i = i + 1 out = argv[i] elseif argv[i] == "--list" then show = true
        elseif not root then root = argv[i] else packs[#packs + 1] = argv[i] end
        i = i + 1
    end
    assert(root, "usage: luajit tools/questfacts.lua <AllTheThings folder> <pack source> ...")
    local names, all, order = { n = {}, i = {}, o = {}, q = {}, bare = {} }, {}, {}
    for _, f in ipairs(QF.FILES) do
        for _, q in ipairs(QF.Read(root .. "/" .. QF.ZONES .. f, names)) do
            if not all[q.id] then all[q.id], order[#order + 1] = QF.Quest(q), q.id end
        end
    end
    -- a quest before it that isn't in the game anymore can't hold it back
    for _, q in pairs(all) do
        for i = #(q.pre or {}), 1, -1 do if not all[q.pre[i]] and QF.GONE[q.pre[i]] then table.remove(q.pre, i) end end
        if q.pre and #q.pre == 0 then q.pre = nil end
    end
    -- AllTheThings often leaves out what comes first: there the old game's order holds (unless NO_PRE says it can't be)
    local old = assert(loadfile(here .. "/data/oldorder.lua"))()
    for id, first in pairs(old) do
        local q = all[id]
        if q and not q.pre and not q.any and not QF.NO_PRE[id] then
            q[#first > 1 and "any" or "pre"], q.old = first, true
        end
    end
    if show then
        for _, id in ipairs(order) do QF.Show(all[id], names) end
        return
    end
    local used, enders, people, missing = {}, {}, {}, {}
    for _, f in ipairs(packs) do
        local pack = assert(Lib.LoadData(f))
        for _, r in ipairs(pack.routes) do
            for _, s in ipairs(r.sections) do
                for _, st in ipairs(s.steps) do
                    if st.quest then
                        if all[st.quest] then used[st.quest] = all[st.quest] else missing[st.quest] = true end
                        if st.type == "turnin" and st.npc then enders[st.quest] = st.npc end
                    end
                    if st.npc and not st.quest then people[#people + 1] = st.npc end
                end
            end
        end
    end
    -- a quest no route has would hold its follow-up back for good: only say so then
    for _, id in ipairs(Sorted(used)) do
        local q, n = used[id], 0
        if q.old then
            for _, p in ipairs(q.pre or q.any) do if used[p] then n = n + 1 end end
            if n == 0 then
                io.stderr:write(("quest %d needs %s first in the old game, which is in no route\n"):format(id, Join(q.pre or q.any)))
                q.pre, q.any = nil, nil
            end
        end
    end
    for _, id in ipairs(Sorted(missing)) do io.stderr:write("no facts for quest " .. id .. "\n") end
    local f = assert(io.open(out, "wb"))
    f:write(QF.Write(used, names, enders, people))
    f:close()
    print(("%d quests -> %s"):format(#Sorted(used), out))
end

if arg and arg[0] and arg[0]:match("questfacts%.lua$") then Main(arg) end
return QF
