-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Spawn spot arrow (v0.3): on a kill / collect step whose
-- mob has spawn spots (Routes\Spots.lua, made by tools\import\spots.lua from CMaNGOS spawn facts), the arrow leads
-- round the spots in a fixed order, "Spawn spot 1 of n", "2 of n", ... (v0.3.1 fix: it used to jump to the nearest
-- spot, and only after you walked away from it). It joins the round at the nearest open spot; reaching a spot (within
-- ARRIVE yd) clears it at once and the arrow moves on to the next open spot of the round. A cleared spot stays grey
-- for its respawn time (an estimate from the data) and is skipped until then.
-- The order is the spot list's tour (Routes\Spots.lua RegisterTours, tools\import\spottour.lua on Shortest Path
-- Forever's walking grid): spots under a roof or boxed in by walls (in a house) are left out when the camp has enough
-- open ones,
-- and a leg that can't be walked straight carries a baked walk, which the smart arrow (Engine\SmartRoute.lua) follows
-- to the spot (round the house, through the gate). No tour data: the round is worked out here (straight legs).
-- Display only, like the hunt loops: static pack data + the player's own position.
-- Never a live mob position, unit, nameplate, target, GUID or the combat log; nothing moves or targets for you.
-- In combat the target is held and no new hint shows (no "next spot" in combat); clearing is noted quietly.
--   ns.Spots.Register(packId, { ["npc@map"] = "x,y,r;..." })   .RegisterTours({ [key] = { o, d, w, e } })
--   .For(t) -> spots in round order | nil   .Has(t)
--   ns.Spots.Aim(t, map, x, y) -> point, info | nil   (called by ns.Hunt.Aim)   .Active(t)   .Ahead(t)   .Reset()
--   .List() -> spots of the arrow's step target, target index, open(i) (for UI\SpotDots.lua)   .Cleared(spot)
--   saved: char module "spots" { cleared = { [spot id] = until (server time) } }
local _, ns = ...
local Co = ns.Compat
local SP = {
    ARRIVE = 20,         -- yards: this close to a spot = reached (cleared, the arrow moves on to the next one)
    ACTIVE = 60,         -- within this of a spot (or inside the step's radius) = the spot arrow starts
    OUT = 120,           -- farther than this from every spot ...
    OUT_POLLS = 2,       -- ... for this many polls = back to the smart arrow
    MIN_RESP = 120, MAX_RESP = 900, MAX_SAVE = 200,
    cache = {}, cleared = {}, state = nil, inCombat = false, clears = 0,   -- (data / maps / tours: made on first read)
    stats = { polls = 0, picks = 0, advances = 0, cleared = 0 },
}
SP.CLEAR_R = SP.ARRIVE   -- (old name, kept for the stand-in radius and older tests)
ns.Spots = SP

local sqrt, floor = math.sqrt, math.floor
local function Num(v) return type(v) == "number" and v == v end
local entries = {}   -- parsed entry walks per list key (Entries below; cleared by RegisterTours)

-- ------------------------------------------------------------------ data
-- (login speed fix 2026-12-05) Routes\Spots.lua hands its data over as one packed text (SP.Later): unpacked into the
-- same Register / RegisterTours calls on the first spot lookup (For / Stand / Check) or the next Register, not at
-- login. Same calls, same order. Format: tools\import\spots.lua SP.Compile (tab-separated lines P / target / T / W).
SP.later, SP.unpackBad = {}, 0
function SP.Unpack(text)
    local packs, tours, bad = {}, {}, 0
    local targets, tour
    for line in text:gmatch("[^\r\n]+") do
        local k = line:sub(1, 1)
        if k:match("%d") then
            local key, v = line:match("^(%d+@%d+)\t(.*)$")
            if key and targets then targets[key] = v else bad = bad + 1 end
        elseif k == "P" then
            local pack = line:match("^P\t(.+)$")
            if pack then
                targets = {}
                packs[#packs + 1] = { pack, targets }
            else bad = bad + 1 end
        elseif k == "T" then
            local key, o, d, e = line:match("^T\t([^\t]+)\t([^\t]+)\t([^\t]*)\t(.*)$")
            if key then
                tour = { o = o }
                if d ~= "" then tour.d = d end
                if e ~= "" then tour.e = e end
                tours[key] = tour
            else tour = nil bad = bad + 1 end
        elseif k == "W" then
            local s, walk = line:match("^W\t([^\t]+)\t(.+)$")
            if s and tour then
                tour.w = tour.w or {}
                tour.w[s] = walk
            else bad = bad + 1 end
        else
            bad = bad + 1
        end
    end
    return packs, next(tours) and tours or nil, bad
end
local function Expand()
    if not SP.later[1] then return end
    local list = SP.later
    SP.later = {}
    for _, text in ipairs(list) do
        local ok, packs, tours, bad = pcall(SP.Unpack, text)
        if ok then
            for _, p in ipairs(packs) do SP.Register(p[1], p[2]) end
            if tours then SP.RegisterTours(tours) end
            SP.unpackBad = SP.unpackBad + bad
        else
            SP.unpackBad = SP.unpackBad + 1
        end
    end
end
SP.Expand = Expand
-- SP.data / SP.maps / SP.tours appear on their first read, with the packed data unpacked into them (any reader:
-- the lookups below, the self-test, tools and tests)
local LAZY = { data = true, maps = true, tours = true }
setmetatable(SP, { __index = function(t, k)
    if not LAZY[k] then return nil end
    rawset(t, "data", rawget(t, "data") or {})
    rawset(t, "maps", rawget(t, "maps") or {})
    rawset(t, "tours", rawget(t, "tours") or {})
    Expand()
    return rawget(t, k)
end })
function SP.Later(text)
    if type(text) ~= "string" then return false end
    SP.later[#SP.later + 1] = text
    SP.cache, SP.stand = {}, {}
    return true
end

function SP.Register(packId, targets)
    Expand()
    if type(packId) ~= "string" or type(targets) ~= "table" then return false end
    for k, v in pairs(targets) do
        if type(k) == "string" and type(v) == "string" and k:match("^%d+@%d+$") then
            SP.data[k] = v
            local id, m = k:match("^(%d+)@(%d+)$")
            id, m = tonumber(id), tonumber(m)
            SP.maps[id] = SP.maps[id] or {}
            SP.maps[id][m] = true
        end
    end
    SP.cache = {}
    SP.stand = {}
    return true
end

-- The rounds (tools\import\spottour.lua), per spot list key ("npc|npc@map", as For builds it):
-- o = "npc#i npc#i ..." (the round), d = spots left out (boxed in), w = { ["npc#i"] = "x,y[,HINT];..." } the
-- walk from the spot before in the round to this one (map %; a hint key only where it changes).
function SP.RegisterTours(tours)
    Expand()
    if type(tours) ~= "table" then return false end
    for k, v in pairs(tours) do
        if type(k) == "string" and type(v) == "table" and type(v.o) == "string" then SP.tours[k] = v end
    end
    entries = {}
    SP.cache = {}
    SP.stand = {}
    return true
end

-- ------------------------------------------------------------------ geometry (world positions cached on our points)
local function World(p)
    if p.c == nil then
        local c, wx, wy = ns.Geo.World(p.map, p.x, p.y)
        p.c, p.wx, p.wy = c or false, wx, wy
    end
    if not p.c then return nil end
    return p.c, p.wx, p.wy
end

local function Yards(a, b)
    local ca, ax, ay = World(a)
    local cb, bx, by = World(b)
    if not ca or ca ~= cb then return nil end
    return sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
end
SP.Yards = Yards

-- The step's mobs, in order, no repeats: targetNpc, npc, else (v0.2.10) every mob of its quest from
-- Data\QuestMobs.lua (a kill step that names no mob, like the Tirisfal zombies dk-obj-364), or nil.
local function Mobs(t)
    if not t or t.type ~= "objective" then return nil end
    local ids, seen = {}, {}
    local function Add(id)
        if Num(id) and id > 0 and not seen[id] then seen[id] = true ids[#ids + 1] = id end
    end
    Add(t.targetNpc)
    Add(t.npc)
    if #ids == 0 and Num(t.quest) and type(ns.QuestMobs) == "table" then
        local mobs = ns.QuestMobs[t.quest]
        if type(mobs) == "table" then for _, id in ipairs(mobs) do Add(id) end end
    end
    return #ids > 0 and ids or nil
end
function SP.Ids(t)
    if not t or not Num(t.map) then return nil end
    return Mobs(t)
end

-- The round from the tour data: the listed spots in its order, each with its walk from the spot before; nil when
-- the data doesn't match the list (another pack's spots for the mob, older data): then the round is worked out here.
local function Toured(list, tour, map)
    local byShort, used, out = {}, {}, {}
    for _, s in ipairs(list) do byShort[s.short] = s end
    for tok in tour.o:gmatch("%S+") do
        local s = byShort[tok]
        if not s or used[tok] then return nil end
        used[tok] = true
        out[#out + 1] = s
    end
    for tok in (type(tour.d) == "string" and tour.d or ""):gmatch("%S+") do
        if not byShort[tok] or used[tok] then return nil end
        used[tok] = true
    end
    for _, s in ipairs(list) do if not used[s.short] then return nil end end
    if #out == 0 then return nil end
    local w = type(tour.w) == "table" and tour.w or {}
    for k, s in ipairs(out) do
        local text = w[s.short]
        if type(text) == "string" and #out > 1 then
            local prev = out[k - 1] or out[#out]
            local walk = { { map = map, x = prev.x * 100, y = prev.y * 100 } }
            -- "x,y[,HINT][,f<floor>][,m<map>]" (map % )
            for part in text:gmatch("[^;]+") do
                local x, y, rest = part:match("^([%d%.]+),([%d%.]+)(.*)$")
                if x then
                    local q = { map = map, x = tonumber(x), y = tonumber(y) }
                    for tok in rest:gmatch("[^,]+") do
                        if tok:match("^VIA_") then q.hint = tok
                        elseif tok:match("^f[%d%.]+$") then q.floor = tonumber(tok:sub(2))
                        elseif tok:match("^m%d+$") then q.map = tonumber(tok:sub(2)) end
                    end
                    walk[#walk + 1] = q
                end
            end
            if #walk > 1 then s.walk, s.noFoot = walk, true end
        end
    end
    return out
end

-- Entry walks (smart walk, 2026-12-03): tour.e = "x,y>npc#i>x,y[,HINT];...|..." - where an "as you go" kill step
-- starts (the step before it, map %), the spot of the round it joins at, and the walk there (its first point is
-- where the walk starts: a building's way out; empty = straight). Parsed once per list key.
SP.ENTRY = 60   -- yards: the player this close to an entry's start uses it
local function Entries(key, map)
    if SP.later[1] then Expand() end
    local hit = entries[key]
    if hit ~= nil then return hit or nil end
    local tour = SP.tours[key]
    local out = {}
    if tour and type(tour.e) == "string" then
        for part in tour.e:gmatch("[^|]+") do
            local fx, fy, short, text = part:match("^([%d%.]+),([%d%.]+)>(%d+#%d+)>(.*)$")
            if fx then
                local walk = {}
                for pt in text:gmatch("[^;]+") do
                    local x, y, rest = pt:match("^([%d%.]+),([%d%.]+)(.*)$")
                    if x then
                        local q = { map = map, x = tonumber(x), y = tonumber(y) }
                        for tok in rest:gmatch("[^,]+") do
                            if tok:match("^VIA_") then q.hint = tok
                            elseif tok:match("^f[%d%.]+$") then q.floor = tonumber(tok:sub(2))
                            elseif tok:match("^m%d+$") then q.map = tonumber(tok:sub(2)) end
                        end
                        walk[#walk + 1] = q
                    end
                end
                out[#out + 1] = { from = { map = map, x = tonumber(fx) / 100, y = tonumber(fy) / 100 }, short = short,
                    walk = #walk > 1 and walk or nil }
            end
        end
    end
    entries[key] = #out > 0 and out or false
    return #out > 0 and out or nil
end

-- No tour data: a round worked out here (nearest neighbour from the first spot, then 2-opt), straight legs.
local function Round(list)
    local n = #list
    if n < 4 then return list end
    for _, s in ipairs(list) do if not World(s) then return list end end
    local function D(a, b) return Yards(list[a], list[b]) or 0 end
    local order, used = { 1 }, { [1] = true }
    for _ = 2, n do
        local last, best, bd = order[#order], nil, nil
        for j = 1, n do
            if not used[j] then
                local d = D(last, j)
                if not bd or d < bd then best, bd = j, d end
            end
        end
        order[#order + 1], used[best] = best, true
    end
    local improved, passes = true, 0
    while improved and passes < 50 do
        improved, passes = false, passes + 1
        for i = 1, n - 2 do
            for k = i + 1, n - 1 do
                local a, b, c, e = order[i], order[i + 1], order[k], order[k + 1]
                if D(a, b) + D(c, e) > D(a, c) + D(b, e) + 0.01 then
                    local lo, hi = i + 1, k
                    while lo < hi do order[lo], order[hi] = order[hi], order[lo] lo, hi = lo + 1, hi - 1 end
                    improved = true
                end
            end
        end
    end
    local out = {}
    for k, i in ipairs(order) do out[k] = list[i] end
    return out
end

-- The step's spots in round order (our own tables, cached per mob list + map), or nil.
function SP.For(t)
    if SP.later[1] then Expand() end
    local ids = SP.Ids(t)
    if not ids then return nil end
    local key = table.concat(ids, "|") .. "@" .. t.map
    local hit = SP.cache[key]
    if hit ~= nil then return hit or nil end
    local list = {}
    for _, id in ipairs(ids) do
        local s = SP.data[id .. "@" .. t.map]
        if s then
            local i = 0
            for x, y, r in s:gmatch("(%d+),(%d+),(%d+)") do
                i = i + 1
                local resp = math.max(SP.MIN_RESP, math.min(SP.MAX_RESP, tonumber(r) * 10))
                list[#list + 1] = { map = t.map, x = tonumber(x) / 1000, y = tonumber(y) / 1000, resp = resp,
                    id = id .. "@" .. t.map .. "#" .. i, short = id .. "#" .. i, r = SP.ARRIVE }
            end
        end
    end
    if #list > 0 then
        local tour = SP.tours[key]
        list = (tour and Toured(list, tour, t.map)) or Round(list)
        for k, s in ipairs(list) do s.spot = k end
    end
    SP.cache[key] = #list > 0 and list or false
    return #list > 0 and list or nil
end

function SP.Has(t) return SP.For(t) ~= nil end

-- 2026-12-06 (target button, a kill step with several mobs): the mob id of the step's spawn spot nearest the player
-- (static spot data + the player's position, same continent), or nil. Only the step's own mobs are looked at.
function SP.NearestMob(t)
    local spots = t and Num(t.map) and SP.For(t)
    if not spots then return nil end
    local map, x, y = ns.Geo.Player()
    if not map then return nil end
    local me, best, bestD = { map = map, x = x, y = y }, nil, nil
    for _, s in ipairs(spots) do
        local d = Yards(me, s)
        if d and (not bestD or d < bestD) then best, bestD = s, d end
    end
    return best and tonumber(best.short:match("^(%d+)#")) or nil
end

-- A kill step with no place of its own ("as you go", like the Tirisfal skeletons dk-obj-3901) gets a stand-in
-- target on the map its mobs' spots are on (the player's map first): the step's fields, plus map / x / y = the spot
-- nearest the player (else the first one). One stand-in per step and map, so the arrow sees a steady target.
-- Returns the step itself when it has a place, the stand-in, or nil (no spots anywhere).
SP.stand = {}
function SP.Stand(t)
    if type(t) ~= "table" or (Num(t.map) and Num(t.x) and Num(t.y)) then return t end
    local ids = Mobs(t)
    if not ids then return nil end
    if SP.later[1] then Expand() end
    local pm, px, py
    if ns.Geo and ns.Geo.Player then pm, px, py = ns.Geo.Player() end
    local maps = {}
    for _, id in ipairs(ids) do for m in pairs(SP.maps[id] or {}) do maps[#maps + 1] = m end end
    if #maps == 0 then return nil end
    table.sort(maps)
    local map = maps[1]
    for _, m in ipairs(maps) do if m == pm then map = m end end
    -- keyed by step id (the engine may hand over a fresh copy of the same step)
    local sk = tostring(t.id or t)
    local per = SP.stand[sk] or {}
    SP.stand[sk] = per
    if per[map] then return per[map] end
    local p = setmetatable({ map = map }, { __index = t })
    local spots = SP.For(p)
    if not spots then return nil end
    local best, bd = spots[1], nil
    if map == pm and Num(px) and Num(py) then
        for _, s in ipairs(spots) do
            local d = (s.x - px) ^ 2 + (s.y - py) ^ 2
            if not bd or d < bd then best, bd = s, d end
        end
        -- (smart walk) started where the route comes from: the baked entry's spot and its walk (out of the building,
        -- along the road where it leads that way)
        local key = table.concat(SP.Ids(p) or {}, "|") .. "@" .. map
        local player = { map = map, x = px, y = py }
        for _, e in ipairs(Entries(key, map) or {}) do
            local d = Yards(player, e.from)
            if d and d <= SP.ENTRY then
                for _, s in ipairs(spots) do
                    if s.short == e.short then best, p.walk, p.entry = s, e.walk, s.short end
                end
                if p.entry then break end
            end
        end
    end
    p.x, p.y, p.r, p.standIn = best.x, best.y, SP.CLEAR_R, true
    per[map] = p
    return p
end

-- ------------------------------------------------------------------ cleared marks
local function Now() return Co.Now() end

function SP.Cleared(spot)
    local u = SP.cleared[spot.id]
    return u ~= nil and u > Now()
end

-- seconds until the spot is open again (0 = open)
function SP.Left(spot)
    local u = SP.cleared[spot.id]
    if not u then return 0 end
    return math.max(0, u - Now())
end

local function Clear(spot)
    SP.cleared[spot.id] = Now() + spot.resp
    SP.clears = SP.clears + 1   -- (the path line's trail is built again)
    SP.stats.cleared = SP.stats.cleared + 1
    SP.dirty = true
end

local function Saved(create)
    local root = ns.DB.char
    if not root or type(root.modules) ~= "table" or ns.DB.readOnly.char or ns.safeMode then return nil end
    local m = root.modules.spots
    if type(m) ~= "table" then
        if not create then return nil end
        m = ns.DB.Module("spots", "char", 1)
    end
    return m
end

-- Logout: marks still running, as server time (a /reload keeps them); at most MAX_SAVE.
function SP.Save()
    local st = Co.ServerTime()
    local now = Now()
    local list = {}
    for id, u in pairs(SP.cleared) do
        if type(id) == "string" and Num(u) and u > now then list[#list + 1] = { id = id, left = u - now } end
    end
    local m = Saved(#list > 0)
    if not m then return end
    m.cleared = nil
    if not st or #list == 0 then return end
    table.sort(list, function(a, b) if a.left ~= b.left then return a.left > b.left end return a.id < b.id end)
    m.cleared = {}
    for k = 1, math.min(#list, SP.MAX_SAVE) do m.cleared[list[k].id] = floor(st + list[k].left + 0.5) end
end

function SP.Load()
    local m = Saved(false)
    local st = Co.ServerTime()
    if not m or type(m.cleared) ~= "table" or not st then return end
    local now = Now()
    for id, u in pairs(m.cleared) do
        if type(id) == "string" and Num(u) and u > st and u - st <= SP.MAX_RESP then SP.cleared[id] = now + (u - st) end
    end
end

-- ------------------------------------------------------------------ the poll
local function SetActive(st, on)
    if st.active == on then return end
    st.active = on
    local MV = ns.ModelView
    if MV and type(MV.SetTarget) == "function" then
        local t = st.target
        ns.Errors.Call("model", MV.SetTarget, on and (t.targetNpc or t.npc) or nil, "hunt")
    end
    ns.Bus.Fire("HuntChanged", on and "start" or "stop")
end

local function Key(t)
    return ("%s:%s:%s:%s"):format(tostring(t.id), tostring(t.map), tostring(t.x), tostring(t.y))
end

function SP.Reset()
    local st = SP.state
    SP.state = nil
    if st then SetActive(st, false) end
end

function SP.Active(t)
    local st = SP.state
    return st ~= nil and st.active and (t == nil or st.target == t)
end

-- nearest open spot (index, yards); none open = nil
local function NearestOpen(st, d)
    local best, bd
    for i, s in ipairs(st.spots) do
        if d[i] and not SP.Cleared(s) and (not bd or d[i] < bd) then best, bd = i, d[i] end
    end
    return best, bd
end

-- the spot that opens first (all cleared)
local function Soonest(st)
    local best, bl
    for i, s in ipairs(st.spots) do
        local l = SP.Left(s)
        if not bl or l < bl then best, bl = i, l end
    end
    return best
end

local function OpenCount(st)
    local n = 0
    for _, s in ipairs(st.spots) do if not SP.Cleared(s) then n = n + 1 end end
    return n
end

-- The round's k-th spot from the current one, in the way you go round it (st.dir: 1 = the tour's order, -1 = back
-- along it).
local function Step(st, k)
    return (st.cur - 1 + k * (st.dir or 1)) % #st.spots + 1
end

-- (2026-12-07, phase 3, routing_steady: Valley of Trials, you joined the boars' round at 3098#18, the next spot was
-- 3098#39 in a pocket and then the round's closing leg to 3098#1 - back the way you came) Which way round from the
-- spot you join at: the tour's own order (a fixed round, never nearest-first), except when its next two legs take the
-- round's closing leg (from the list's last spot back to its first: where the tour ends, not a leg it chose) and the
-- other way's next two open spots are clearly shorter (DIR_GAIN, straight yd).
SP.DIR_GAIN = 0.7
local function Direction(st)
    local n = #st.spots
    if n < 3 then return 1 end
    local function Len(dir)
        local sum, prev, found, wraps, pi = 0, st.spots[st.cur], 0, false, st.cur
        for k = 1, n - 1 do
            local j = (st.cur - 1 + k * dir) % n + 1
            local s = st.spots[j]
            if not SP.Cleared(s) then
                local d = Yards(prev, s)
                if not d then return nil end
                if (dir == 1 and j < pi) or (dir == -1 and j > pi) then wraps = true end
                sum, prev, found, pi = sum + d, s, found + 1, j
                if found == 2 then break end
            end
        end
        return found > 0 and sum or nil, wraps
    end
    local fwd, fwdWraps = Len(1)
    local back, backWraps = Len(-1)
    if fwd and back and fwdWraps and not backWraps and back < fwd * SP.DIR_GAIN then return -1 end
    return 1
end

-- A spot's walk the other way round: the walk TO the spot after it in the tour, backwards (from that spot), "up"
-- read as "down". Cached on the state (one table per spot: the smart arrow keys its plan on it).
local SWAP = { VIA_WALK_UP = "VIA_WALK_DOWN", VIA_WALK_DOWN = "VIA_WALK_UP" }
local function BackAim(st, i)
    st.back = st.back or {}
    local hit = st.back[i]
    if hit then return hit end
    local n, p = #st.spots, st.spots[i]
    local from = st.spots[i % n + 1]
    local walk
    if type(from.walk) == "table" and #from.walk > 1 then
        walk = { { map = from.map, x = from.x * 100, y = from.y * 100 } }
        for w = #from.walk, 2, -1 do
            local q = from.walk[w]
            walk[#walk + 1] = { map = q.map, x = q.x, y = q.y, floor = q.floor, hint = q.hint and (SWAP[q.hint] or q.hint) }
        end
    end
    hit = setmetatable({ walk = walk or false, noFoot = walk and true or nil }, { __index = p })
    st.back[i] = hit
    return hit
end

-- "Spawn spot 3 of 15": the place in this round (1 = where you joined it)
local function Place(st)
    return (st.pos - 1) % #st.spots + 1
end

local function Hint(st)
    local L = ns.L
    if SP.inCombat then return L.HUNT_COMBAT end
    if OpenCount(st) == 0 then
        local s = st.spots[st.cur]
        local min = math.max(1, math.ceil(SP.Left(s) / 60))
        return ns.U.Fill(L.SPOT_RESPAWN, { min = min })
    end
    return ns.U.Fill(L.SPOT_HINT, { i = Place(st), n = #st.spots })
end

-- The point to aim at: the current spot, or (smart arrow) the next point of the way to it: a baked walk round a
-- house or fence between two spots, a room's door. info.index stays the spot's place in the list (the arrow pulses
-- when it changes).
local function Info(st, map, x, y)
    local p = st.spots[st.cur]
    local info = { via = true, hunt = true, spot = true, point = p, hint = Hint(st), color = "arrowHunt", index = st.cur,
        n = #st.spots, place = Place(st), route = { p } }
    local SR = ns.SmartRoute
    if SR and SR.Aim and SR.On() and Num(map) then
        -- (the first spot after an entry walk: still along that walk)
        local aim = (st.entryT and st.entryAt == st.cur and st.pos == 1) and st.entryT or p
        if aim == p and st.dir == -1 then aim = BackAim(st, st.cur) end
        local ok, a, v = ns.Errors.Call("smartarrow", SR.Aim, aim, map, x, y)
        if ok and a and v then
            info.point, info.way, info.goalYards = a, v, v.goalYards
            if not SP.inCombat and v.hint then info.hint = ns.U.Fill(ns.L.SPOT_VIA, { spot = info.hint, way = v.hint }) end
            return a, info
        end
    end
    return p, info
end

-- Joins the round at the nearest open spot (place 1); none open: waits at the spot that opens first.
-- (smart walk) a stand-in that came with an entry walk joins at that walk's spot while it is open and not far off
-- (ENTRY_KEEP), and the arrow goes on along the entry walk (st.entryT: the spot with the entry walk as its walk).
SP.ENTRY_KEEP = 200
local Next   -- (below)
local function Start(st, d)
    SP.stats.picks = SP.stats.picks + 1
    local t = st.target
    st.entryAt, st.entryT = nil, nil
    if t and t.entry then
        for i, s in ipairs(st.spots) do
            if s.short == t.entry and not SP.Cleared(s) and d[i] and d[i] <= SP.ENTRY_KEEP then
                st.waiting, st.cur, st.pos = false, i, 1
                if t.walk then
                    st.entryAt = i
                    st.entryT = setmetatable({ walk = t.walk, noFoot = false }, { __index = s })
                end
                return
            end
        end
    end
    -- (2026-12-07) standing at a spot of the round: the round starts there and goes on from it; else (a /reload
    -- mid-round, back from a vendor) on from the spot cleared last, when it is near (OUT yd): the order is kept
    local from = st.reached
    st.reached = nil
    st.dir = 1
    if not from then
        local lt
        for k, s in ipairs(st.spots) do
            local u = SP.cleared[s.id]
            if u and u > Now() and d[k] and d[k] <= SP.OUT then
                local tc = u - (s.resp or 0)
                if not lt or tc > lt then from, lt = k, tc end
            end
        end
    end
    if from then
        st.cur, st.pos, st.waiting = from, 1, false
        st.dir = Direction(st)
        if SP.Cleared(st.spots[from]) then Next(st) end
        return
    end
    local i = NearestOpen(st, d)
    st.waiting = i == nil
    st.cur, st.pos = i or Soonest(st), 1
    if i then st.dir = Direction(st) end
end

-- On to the next open spot of the round (cleared ones are skipped); none open: wait at the one that opens first.
function Next(st)
    local n = #st.spots
    for k = 1, n do
        local j = Step(st, k)
        if not SP.Cleared(st.spots[j]) then
            st.cur, st.pos, st.waiting = j, st.pos + k, false
            SP.stats.advances = SP.stats.advances + 1
            return
        end
    end
    st.waiting, st.cur = true, Soonest(st)
end

function SP.Aim(t, map, x, y)
    local spots = SP.For(t)
    if not spots then
        if SP.state then SP.Reset() end
        return nil
    end
    if not (Num(map) and Num(x) and Num(y)) then return nil end
    SP.stats.polls = SP.stats.polls + 1
    local st, key = SP.state, Key(t)
    if not st or st.key ~= key then
        SP.Reset()
        st = { key = key, target = t, spots = spots, active = false, out = 0, pos = 1 }
        SP.state = st
    end
    st.target = t
    local player = { map = map, x = x, y = y }
    if not World(player) then return nil end
    local d, near = {}, math.huge
    for i, s in ipairs(st.spots) do
        d[i] = Yards(player, s)
        if d[i] and d[i] < near then near = d[i] end
    end
    if near == math.huge then
        SetActive(st, false)
        return nil
    end
    -- reached = cleared at once (v0.3.1 fix: it waited until you walked away again); also in combat, noted quietly
    -- and shown after the fight
    -- (2026-12-07, the user: "Instead of removing a point when I go to it, you should just continue from there
    -- instead") the spot you come to - any spot of the round, not only the one the arrow points at - is where the
    -- round goes on from: st.reached (the nearest within ARRIVE, once per arrival; taken out of combat)
    local at, ad
    for i, s in ipairs(st.spots) do
        if d[i] and d[i] <= SP.ARRIVE then
            if not SP.Cleared(s) then Clear(s) end
            if not ad or d[i] < ad then at, ad = i, d[i] end
        end
    end
    if at and at ~= st.atSpot then st.reached = at end
    st.atSpot = at
    if not st.active then
        if not st.spot and Num(t.x) and Num(t.y) then st.spot = { map = t.map, x = t.x, y = t.y } end
        local sd = st.spot and Yards(player, st.spot)
        local r = Num(t.r) and t.r or ns.Format.DEFAULT_RADIUS
        if not ((sd and sd <= r) or near <= SP.ACTIVE) then return nil end
        if SP.inCombat then return nil end   -- no new target in combat
        st.out = 0
        Start(st, d)
        SetActive(st, true)
        return Info(st, map, x, y)
    end
    if near > SP.OUT then
        st.out = st.out + 1
        if st.out >= SP.OUT_POLLS then
            SetActive(st, false)
            return nil
        end
    else
        st.out = 0
    end
    if SP.inCombat then return Info(st, map, x, y) end   -- holds its spot, no new hint
    -- at another spot of the round than the one aimed at: the round goes on from that one (the next open spot after
    -- it in the round's order); never back to one you skipped, never a jump past the next one
    if st.reached then
        local j = st.reached
        st.reached = nil
        -- (phase 6, spot_arrow "pacing in the middle": back and forth between two cleared spots the round went on
        -- from each in turn to the same next spot - its place number "spot i of n" changed every few steps) a cleared
        -- spot whose next open spot is the one aimed at already: nothing changes
        if j ~= st.cur and SP.Cleared(st.spots[j]) and not st.waiting then
            local n = #st.spots
            for k = 1, n do
                local q = (j - 1 + k * (st.dir or 1)) % n + 1
                if not SP.Cleared(st.spots[q]) then
                    if q == st.cur then j = st.cur end
                    break
                end
            end
        end
        if j ~= st.cur then
            local n = #st.spots
            st.pos = st.pos + ((j - st.cur) * (st.dir or 1)) % n
            st.cur = j
            SP.stats.rejoins = (SP.stats.rejoins or 0) + 1
            if not SP.Cleared(st.spots[j]) then st.waiting = false end
        end
    end
    if st.waiting then
        -- all cleared: wait at the spot that opens first, until one is open again (then on round the order)
        if not SP.Cleared(st.spots[st.cur]) then st.waiting = false
        elseif OpenCount(st) > 0 then Next(st) end
    elseif SP.Cleared(st.spots[st.cur]) then
        Next(st)
    end
    return Info(st, map, x, y)
end

-- The smart arrow's way to the current spot (its route state), when it leads by points first; else nil.
local function Way(st)
    local SR, p = ns.SmartRoute, st.spots[st.cur]
    local sr = SR and SR.state
    local own = sr and (sr.target == p or (st.entryT ~= nil and sr.target == st.entryT)
        or (st.back ~= nil and sr.target == st.back[st.cur]))
    if not (own and type(sr.route) == "table" and sr.i and sr.i < #sr.route and SR.On()) then return nil end
    return sr
end

-- For the path line (UI\PathLine.lua): the way to the current spot (its walk points still ahead, then the spot), then
-- the rest of the round from there (the user, 2026-12-03: "the dotted line between the spawn points ... remove the
-- dotted line between the spawn points we're leading to"): every open spot after it in round order, once round,
-- each with its baked walk when it follows the spot before it in the round. out.roundFrom = the current spot's
-- index in out (the way there is a go-to line; the legs after it are the round's dots). Built once per change
-- (the current spot, a spot cleared, the way moved on); the same table is the re-lay key (SP.RouteKey).
local function Trail(st)
    local p, sr = st.spots[st.cur], Way(st)
    local key = ("%d:%d:%s:%d:%d"):format(st.cur, SP.clears, tostring(sr and sr.route), sr and sr.i or 0, st.dir or 1)
    if st.trail and st.trailKey == key then return st.trail end
    local out = {}
    if sr then for k = sr.i, #sr.route - 1 do out[#out + 1] = sr.route[k] end end
    out[#out + 1] = p
    out.roundFrom = #out
    local n, prev = #st.spots, st.cur
    for k = 1, n - 1 do
        local j = Step(st, k)
        local s = st.spots[j]
        if not SP.Cleared(s) then
            if (st.dir or 1) == 1 and s.walk and prev == (j - 2) % n + 1 then
                for w = 2, #s.walk do
                    local q = s.walk[w]
                    out[#out + 1] = { map = q.map, x = q.x / 100, y = q.y / 100, floor = q.floor }
                end
            elseif st.dir == -1 and prev == j % n + 1 and st.spots[prev].walk then
                -- (back along the round: the walk to the spot before it, backwards)
                local wk = st.spots[prev].walk
                for w = #wk, 2, -1 do
                    local q = wk[w]
                    out[#out + 1] = { map = q.map, x = q.x / 100, y = q.y / 100, floor = q.floor }
                end
            end
            out[#out + 1] = s
            prev = j
        end
    end
    st.trail, st.trailKey = out, key
    return out
end

function SP.Ahead(t)
    local st = SP.state
    if not (st and st.active and st.target == t) then return nil end
    return Trail(st)
end

-- For the path line's re-lay key: the trail table (a new one whenever it changes) + the current spot.
function SP.RouteKey()
    local st = SP.state
    if not (st and st.active) then return nil, 0 end
    return Trail(st), st.cur
end

-- For UI\SpotDots.lua: the arrow's step target's spots (also before the spot arrow starts), the current spot.
function SP.List()
    local A = ns.Arrow
    local t = A and A.target
    if not t or (A.source ~= nil and A.source ~= "step") then return nil end
    local H = ns.Hunt
    if not (H and H.On() and H.centreFor ~= t and H.Kind(t) == "spots") then return nil end
    local spots = SP.For(t)
    if not spots then return nil end
    local st = SP.state
    local cur = st and st.active and st.target == t and st.cur or nil
    return spots, cur, t
end

-- The arrow's target changed: a spot hunt for any other target ends.
function SP.Check()
    local st, A = SP.state, ns.Arrow
    if not st then return end
    local same = A and A.target ~= nil and (A.target == st.target or Key(A.target) == st.key)
    if not (same and (A.source == nil or A.source == "step")) then SP.Reset() end
end

-- ------------------------------------------------------------------ wiring
ns.Bus.On("CombatStarted", SP, function() SP.inCombat = true end, "spots")
ns.Bus.On("CombatEnded", SP, function() SP.inCombat = false end, "spots")
ns.Bus.On("Login", SP, function()
    SP.inCombat = ns.Compat.InCombat() == true
    SP.Load()
end, "spots", 60)
ns.Events.On("PLAYER_LOGOUT", SP, function() SP.Save() end, "spots")

-- In-game self-test: data loaded, the state is sane.
ns.SelfChecks[#ns.SelfChecks + 1] = { label = "spots", fn = function(h)
    h.Count()
    Expand()
    local n = 0
    for _ in pairs(SP.data) do n = n + 1 end
    if SP.unpackBad > 0 then h.Problem(("spots: %d bad lines in the packed data"):format(SP.unpackBad)) end
    local st = SP.state
    if st and st.active and (not st.cur or st.cur < 1 or st.cur > #st.spots) then h.Problem("spots: target outside the list") end
    if st and st.active and not (ns.Arrow and ns.Arrow.target == st.target) then
        h.Problem("spots: hunting for a target the arrow doesn't have")
    end
    h.Info(("spots: %d targets, %s, %d polls, %d cleared"):format(n, st and st.active and ("spot " .. st.cur .. "/" .. #st.spots)
        or "off", SP.stats.polls, SP.stats.cleared))
end }
