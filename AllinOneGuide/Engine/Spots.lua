-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Spawn spot arrow: on a kill / collect step whose mob has spawn spots (Routes\Spots.lua, made by
-- tools\import\spots.lua from CMaNGOS spawn facts), the arrow leads to a small group of camps near you, planned live
-- from where you stand (2026-12-11 rewrite, routing; the user on beta.9: "the arrow is ... stuck on spawn point 1 out
-- of 71. First of all, that's way too many spawn points. Cut that down. And it still wants me to go inside a wall";
-- "the arrow keeps me in a little loop on like the first 5"; "it actually wants me to go far back, even though
-- there's plenty of open field"):
--   * spots close together are one camp (MERGE yd), so a mob's 71 spots are a few camps;
--   * the plan is at most CAP camps: the open one nearest you, then the nearest open one from there (HOP yd at most);
--     planned again from where you stand once the group is used up, or when you walk off to other camps;
--   * a camp you reach (any of its spots within ARRIVE yd) is cleared for its respawn time and never led to again
--     until then; a camp the arrow led to and left without you reaching it (you went for another, it was skipped) stays
--     out of the plan for a while too, and none of the last RECENT camps leads again while another about as near is open;
--   * the number under the arrow is the quest's own counter ("Scavenger Paw: 3 of 6"; the user, 2026-12-12: "Plan
--     <=8, show quest count"), never a camp number; once the step's counters are full the spot hunt ends;
--   * the way to a camp is always the smart arrow's live walk from where you stand (Engine\SmartRoute.lua): no baked
--     walk between spots is replayed (the old round's walks from the spot before sent you back the old way);
--   * a camp the live walk can't get to (it ends more than UNREACH yd short) or that you don't get closer to while
--     you walk (STUCK_S) is skipped (SKIP_KEEP s) and the next one leads: never stuck on one spot;
--   * a camp whose mobs' kill objectives are all done is left out (the quest log, read only).
-- The tour data (tools\import\spottour.lua) is read only for its left-out spots (under a roof / boxed in by walls
-- while the camp has enough open ones); its baked walks are not used.
-- Display only: static pack data + the player's own position. Never a live mob position, unit, nameplate, target,
-- GUID or the combat log; nothing moves or targets for you. In combat the target is held (no new hint).
--   ns.Spots.Register(packId, { ["npc@map"] = "x,y,r;..." })   .RegisterTours({ [key] = { o, d, w, e } })
--   .For(t) -> camps | nil   .Has(t)   .Planned(t) -> camps that would be planned from where you stand
--   ns.Spots.Aim(t, map, x, y) -> point, info | nil   (called by ns.Hunt.Aim)   .Active(t)   .Ahead(t)   .Reset()
--   .List() -> camps to draw, target index, t (for UI\SpotDots.lua)   .Cleared(camp)
--   saved: char module "spots" { cleared = { [camp id] = until (server time) } }
local _, ns = ...
local Co = ns.Compat
local SP = {
    ARRIVE = 20,         -- yards: this close to one of a camp's spots = reached (cleared, on to the next camp)
    ACTIVE = 60,         -- within this of a spot (or inside the step's radius) = the spot arrow starts
    OUT = 120,           -- farther than this from every spot ...
    OUT_POLLS = 2,       -- ... for this many polls = back to the smart arrow
    MIN_RESP = 120, MAX_RESP = 900, MAX_SAVE = 200,
    MERGE = 35,          -- yards: spots this close to a camp's first spot belong to that camp
    CAP = 6,             -- camps planned (and drawn) at a time (the user's pick, 2026-12-11: "About 6 nearby")
    CAP_THIN = 8,        -- ... up to this many when the mobs are spread thin: the planned camps hold fewer than
    THIN = 1.5,          -- ... CAP x THIN spawn spots in all (mostly camps of one spot)
    HOP = 160,           -- yards: the plan chains a camp only this close to the one before it
    REGROUP = 150,       -- yards: back on the step this far from every planned camp = planned again from here
    SWITCH = 0.5,        -- an open camp nearer than this share of the target's distance ...
    SWITCH_YD = 25,      -- ... and this many yards nearer, for SWITCH_POLLS polls = you went for it: planned from here
    SWITCH_POLLS = 4,    -- (2026-12-12: 4 polls in a row walking away from the target, towards the other; was 2)
    UNREACH = 12,        -- yards: a live walk that ends this much farther than ARRIVE from the camp = can't get there
    STUCK_S = 15,        -- s of walking without getting STUCK_GAIN yd closer to the camp = skipped
    STUCK_GAIN = 5,
    SLOW_S = 45,         -- s of walking (+ the camp's distance / SLOW_YPS) on one camp at most = skipped
    SLOW_YPS = 4,
    MOVED = 0.5,         -- yards a poll: walking (the stuck clocks only run while you walk)
    SKIP_KEEP = 300,     -- s a skipped camp (or one the arrow left without you reaching it) stays out of the plan
    RECENT = 5,          -- the last camps led to: none of them leads again while another camp is open ...
    FAR_X = 1.5,         -- ... about as near: within FAR_X x + FAR_YD yd of the nearest open one
    FAR_YD = 30,
    RESP_SLACK = 30,     -- s added to a camp's respawn (the data's estimate; a camp reached in a fight is left later)
    cache = {}, cleared = {}, skipped = {}, recent = {}, state = nil, inCombat = false, clears = 0,
    stats = { polls = 0, picks = 0, advances = 0, cleared = 0, skips = 0, unreach = 0, plans = 0 },
}
SP.CLEAR_R = SP.ARRIVE   -- (old name, kept for the stand-in radius and older tests)
ns.Spots = SP

local sqrt, floor = math.sqrt, math.floor
local function Num(v) return type(v) == "number" and v == v end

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

-- The tour data per spot list key ("npc|npc@map", as For builds it): o = the spots kept, d = spots left out (under a
-- roof / boxed in by walls). Only d is used (the order and the baked walks w / e are not: the way is planned live).
function SP.RegisterTours(tours)
    Expand()
    if type(tours) ~= "table" then return false end
    for k, v in pairs(tours) do
        if type(k) == "string" and type(v) == "table" and type(v.o) == "string" then SP.tours[k] = v end
    end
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

-- The spots kept by the tour data (its left-out ones dropped; all of them when it leaves out every one).
local function Kept(list, tour)
    if not (tour and type(tour.d) == "string" and tour.d ~= "") then return list end
    local out = {}
    for _, s in ipairs(list) do
        if not (" " .. tour.d .. " "):find(" " .. s.short .. " ", 1, true) then out[#out + 1] = s end
    end
    return out[1] and out or list
end

-- Spots close together as camps (in the data's order, nearest the step's spot first): a spot within MERGE yd of a
-- camp's first spot joins it. The camp's point is its spot nearest the camp's middle (a real spawn spot: never a
-- point between two that may be in a wall). Each camp: map, x, y, r, id ("npc@map#c<k>"), short ("npc#c<k>"), resp
-- (the longest of its spots: the camp is only full again when all of them are back), mobs (set), spots (its spots),
-- camp (its index).
local function Camps(list, map, key)
    local camps = {}
    for _, s in ipairs(list) do
        local home
        for _, c in ipairs(camps) do
            local d = Yards(c.seed, s)
            if d and d <= SP.MERGE then home = c break end
        end
        if not home then
            home = { seed = s, spots = {}, mobs = {} }
            camps[#camps + 1] = home
        end
        home.spots[#home.spots + 1] = s
        home.mobs[s.mob] = true
    end
    for k, c in ipairs(camps) do
        local mx, my, resp = 0, 0, nil
        for _, s in ipairs(c.spots) do
            mx, my = mx + s.x, my + s.y
            if not resp or s.resp > resp then resp = s.resp end
        end
        mx, my = mx / #c.spots, my / #c.spots
        local best, bd = c.spots[1], nil
        for _, s in ipairs(c.spots) do
            local d = (s.x - mx) ^ 2 + (s.y - my) ^ 2
            if not bd or d < bd then best, bd = s, d end
        end
        c.map, c.x, c.y, c.r, c.resp, c.camp = map, best.x, best.y, SP.ARRIVE, resp, k
        c.mob = best.mob
        c.id = key .. "#c" .. k
        c.short = best.mob .. "#c" .. k
        c.seed = nil
    end
    return camps
end

-- The step's camps (our own tables, cached per mob list + map), or nil.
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
                    short = id .. "#" .. i, mob = id }
            end
        end
    end
    local camps
    if #list > 0 then camps = Camps(Kept(list, SP.tours[key]), t.map, key) end
    if camps and camps[1] then camps.tourKey = key end
    SP.cache[key] = camps and camps[1] and camps or false
    return camps and camps[1] and camps or nil
end

function SP.Has(t) return SP.For(t) ~= nil end

-- 2026-12-06 (target button, a kill step with several mobs): the mob id of the step's camp nearest the player
-- (static spot data + the player's position, same continent), or nil. Only the step's own mobs are looked at.
function SP.NearestMob(t)
    local spots = t and Num(t.map) and SP.For(t)
    if not spots then return nil end
    local map, x, y = ns.Geo.Player()
    if not map then return nil end
    local me, best, bestD = { map = map, x = x, y = y }, nil, nil
    for _, c in ipairs(spots) do
        for _, s in ipairs(c.spots) do
            local d = Yards(me, s)
            if d and (not bestD or d < bestD) then best, bestD = s, d end
        end
    end
    return best and best.mob or nil
end

-- A kill step with no place of its own ("as you go", like the Tirisfal skeletons dk-obj-3901) gets a stand-in
-- target on the map its mobs' spots are on (the player's map first): the step's fields, plus map / x / y = the camp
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
    local camps = SP.For(p)
    if not camps then return nil end
    local best, bd = camps[1], nil
    if map == pm and Num(px) and Num(py) then
        for _, c in ipairs(camps) do
            local d = (c.x - px) ^ 2 + (c.y - py) ^ 2
            if not bd or d < bd then best, bd = c, d end
        end
        -- (B07) starting in a building: the camp its best way out (by the road) leads to
        local ei = SP.EntryCamp and SP.EntryCamp(camps, { map = pm, x = px, y = py }, nil)
        if ei then best, p.entryCamp = camps[ei], ei end
    end
    p.x, p.y, p.r, p.standIn = best.x, best.y, SP.CLEAR_R, true
    per[map] = p
    return p
end

-- ------------------------------------------------------------------ cleared / skipped marks
local function Now() return Co.Now() end

function SP.Cleared(camp)
    local u = SP.cleared[camp.id]
    return u ~= nil and u > Now()
end

-- seconds until the camp is open again (0 = open)
function SP.Left(camp)
    local u = SP.cleared[camp.id]
    if not u then return 0 end
    return math.max(0, u - Now())
end

local function Clear(camp)
    SP.cleared[camp.id] = Now() + camp.resp + SP.RESP_SLACK
    SP.clears = SP.clears + 1   -- (the path line's trail is built again)
    SP.stats.cleared = SP.stats.cleared + 1
    SP.dirty = true
end

local function Skipped(camp)
    local u = SP.skipped[camp.id]
    return u ~= nil and u > Now()
end
SP.Skipped = Skipped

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

-- Logout: marks still running, as server time (a /reload keeps them); at most MAX_SAVE. (2026-12-12) the camps left
-- out (skipped / left) and the last RECENT camps led to are kept too: after a /reload the arrow doesn't lead back.
local function Running(marks)
    local now, list = Now(), {}
    for id, u in pairs(marks) do
        if type(id) == "string" and Num(u) and u > now then list[#list + 1] = { id = id, left = u - now } end
    end
    table.sort(list, function(a, b) if a.left ~= b.left then return a.left > b.left end return a.id < b.id end)
    return list
end
function SP.Save()
    local st = Co.ServerTime()
    local list, skips = Running(SP.cleared), Running(SP.skipped)
    local m = Saved(#list > 0 or #skips > 0 or SP.recent[1] ~= nil)
    if not m then return end
    m.cleared, m.skipped, m.recent = nil, nil, nil
    if not st then return end
    if #list > 0 then
        m.cleared = {}
        for k = 1, math.min(#list, SP.MAX_SAVE) do m.cleared[list[k].id] = floor(st + list[k].left + 0.5) end
    end
    if #skips > 0 then
        m.skipped = {}
        for k = 1, math.min(#skips, SP.MAX_SAVE) do m.skipped[skips[k].id] = floor(st + skips[k].left + 0.5) end
    end
    if SP.recent[1] then
        m.recent = {}
        for k = 1, math.min(#SP.recent, SP.RECENT) do m.recent[k] = SP.recent[k] end
    end
end

function SP.Load()
    local m = Saved(false)
    local st = Co.ServerTime()
    if not m or not st then return end
    local now = Now()
    local keep = SP.MAX_RESP + SP.RESP_SLACK
    for _, pair in ipairs({ { m.cleared, SP.cleared }, { m.skipped, SP.skipped } }) do
        if type(pair[1]) == "table" then
            for id, u in pairs(pair[1]) do
                if type(id) == "string" and Num(u) and u > st and u - st <= keep then pair[2][id] = now + (u - st) end
            end
        end
    end
    if type(m.recent) == "table" then
        SP.recent = {}
        for k = 1, SP.RECENT do
            if type(m.recent[k]) == "string" then SP.recent[#SP.recent + 1] = m.recent[k] end
        end
    end
end

-- ------------------------------------------------------------------ the plan
-- The quest's mob kinds whose kill objective is done (UI\TargetButton.lua's reader; at least one kind stays open).
local function DoneMobs(t)
    local TB = ns.TargetButton
    if not (TB and type(TB.DoneKinds) == "function" and Num(t.quest)) then return nil end
    local mobs = Mobs(t)
    if not mobs or #mobs < 2 then return nil end
    local ok, done = pcall(TB.DoneKinds, t.quest, mobs)
    return ok and type(done) == "table" and next(done) and done or nil
end

-- (2026-12-12, B03 "it still wants me to go inside a wall"; routing_spot_hunt dm-obj-168: a camp deep in a mine) a
-- camp none of whose spots has walkable ground on the walking map within a cell (the map keeps no surface there: inside
-- rock, a mine or a building the map has no way into) can't be walked to: never planned. Known only when the walking
-- map is loaded for that continent (else every camp counts as walkable); worked out once per camp.
local function Walkable(camp)
    if camp.ground ~= nil then return camp.ground end
    local LW = ns.LiveWalk
    if not (LW and LW.Ctx and LW.Cell and LW.NL) then return true end
    local c = World(camp)
    local ctx = c and LW.Ctx(c)
    if not (ctx and ctx.V and ctx.D) then return true end
    local ok, any = pcall(function()
        for _, s in ipairs(camp.spots) do
            local sc, wx, wy = World(s)
            if sc == c then
                local gx, gy = LW.Cell(ctx.D, wx, wy)
                for dx = -1, 1 do
                    for dy = -1, 1 do
                        if LW.NL(ctx.V, gx + dx, gy + dy) > 0 then return true end
                    end
                end
            end
        end
        return false
    end)
    camp.ground = not ok or any
    if not camp.ground then SP.stats.noGround = (SP.stats.noGround or 0) + 1 end
    return camp.ground
end
SP.Walkable = Walkable

local function Open(camp, done)
    if SP.Cleared(camp) or Skipped(camp) or not Walkable(camp) then return false end
    if done then
        for m in pairs(camp.mobs) do if not done[m] then return true end end
        return false
    end
    return true
end
SP.Open = Open

-- (2026-12-12, B07: the user on Deathknell step 9, "it would make sense that I went down the road close to the spawn
-- area") Where a hunt starts in a building (the step before it), the tour data names the camp whose way out goes best
-- by the road (tools\import\spottour.lua ST.Entry: walk length less half its road yards, of the nearest few). Only
-- that choice of camp is read: the way there is the live walk from where you stand, never the baked one.
-- tour.e = "x,y>npc#i>walk|..." (x,y = where the step starts, map %; npc#i = a spot of the camp).
SP.ENTRY = 60   -- yards: the player this close to an entry's start uses its camp first
local entryMemo = {}
local function EntryCamp(camps, player, done)
    local key = camps.tourKey
    local tour = key and SP.tours[key]
    if not (tour and type(tour.e) == "string" and player and Num(player.x)) then return nil end
    local list = entryMemo[tour.e]
    if not list then
        list = {}
        for part in tour.e:gmatch("[^|]+") do
            local fx, fy, short = part:match("^([%d%.]+),([%d%.]+)>(%d+#%d+)>")
            if fx then list[#list + 1] = { x = tonumber(fx) / 100, y = tonumber(fy) / 100, short = short } end
        end
        entryMemo[tour.e] = list
    end
    local nearest
    for _, c in ipairs(camps) do
        if Open(c, done) then
            local d = Yards(player, c)
            if d and (not nearest or d < nearest) then nearest = d end
        end
    end
    for _, e in ipairs(list) do
        local d = Yards(player, { map = camps[1].map, x = e.x, y = e.y })
        if d and d <= SP.ENTRY then
            for i, c in ipairs(camps) do
                for _, s in ipairs(c.spots) do
                    if s.short == e.short then
                        -- (only when about as near as the nearest open camp: never a far pick for the road)
                        local dc = Yards(player, c)
                        if Open(c, done) and dc and nearest and dc <= SP.FAR_X * nearest + SP.FAR_YD then return i end
                        return nil
                    end
                end
            end
        end
    end
    return nil
end
SP.EntryCamp = EntryCamp


-- The step's quest counter, read from the shared quest log snapshot (Data\GameState.lua): the first of the step's
-- objectives (its `obj` list, else all of them) that isn't full, else its last one -> { have, need, text, obj, full }
-- (full = every counter of the step is full); an item step with no quest counter: its item count. nil = no counter
-- known (the quest isn't in the log yet, no objective data).
local function Counter(t)
    local GS = ns.GameState
    if not (GS and type(GS.Quest) == "function") then return nil end
    local qs = Num(t.quest) and GS.Quest(t.quest)
    if type(qs) == "table" and type(qs.need) == "table" then
        local idx, P = {}, ns.Packs
        if P and P.Len and P.Len(t.obj) > 0 then
            for _, i in P.Each(t.obj) do if qs.need[i] then idx[#idx + 1] = i end end
        else
            for i = 1, #qs.need do idx[#idx + 1] = i end
        end
        local first, last
        for _, i in ipairs(idx) do
            local need = qs.need[i]
            if Num(need) and need > 0 then
                last = last or i
                if (Num(qs.have[i]) and qs.have[i] or 0) < need and not first then first = i end
            end
        end
        local i = first or last
        if i then
            local text = qs.text and qs.text[i]
            return { have = math.min(Num(qs.have[i]) and qs.have[i] or 0, qs.need[i]), need = qs.need[i], obj = i,
                text = type(text) == "string" and text ~= "" and text or nil, full = first == nil }
        end
    end
    if Num(t.item) and t.item > 0 and GS.watched and GS.watched[t.item] and GS.ItemCount then
        local need = Num(t.count) and t.count > 0 and t.count or 1
        local have = math.min(GS.ItemCount(t.item) or 0, need)
        local name = Co.ItemName and Co.ItemName(t.item) or (ns.ItemNames and ns.ItemNames[t.item])
        return { have = have, need = need, obj = 0, text = type(name) == "string" and name ~= "" and name or nil,
            full = have >= need }
    end
    return nil
end
SP.Counter = Counter

-- The last RECENT camps the arrow led to (ids, newest last; kept over a /reload)
local function Recent(camp)
    for _, id in ipairs(SP.recent) do if id == camp.id then return true end end
    return false
end
local function AddRecent(camp)
    for k = #SP.recent, 1, -1 do if SP.recent[k] == camp.id then table.remove(SP.recent, k) end end
    SP.recent[#SP.recent + 1] = camp.id
    while #SP.recent > SP.RECENT do table.remove(SP.recent, 1) end
end

-- The plan from `from`: the nearest open camp, then the nearest open one from there, ... at most CAP, each within
-- HOP yd of the one before. Returns a list of camp indexes. The last camps led to (Recent) only when no other camp is
-- open: never a loop back while there is somewhere new to go.
local function PlanFrom(camps, from, done, cap, noRecent)
    local group, used, at = {}, {}, from
    local spots, k = 0, 0
    -- (the user, 2026-12-11, "About 6 nearby (Recommended)": about 6 on your way, close spots merged, more only when the
    -- mobs are spread thin - camps of one spot each: up to CAP_THIN; 2026-12-12: "Plan <=8")
    while k < (cap or SP.CAP) or (not cap and k < SP.CAP_THIN and spots < SP.CAP * SP.THIN) do
        k = k + 1
        local best, bd
        for i, c in ipairs(camps) do
            if not used[i] and Open(c, done) and not (noRecent and Recent(c)) then
                local d = Yards(at, c)
                if d and (not bd or d < bd) then best, bd = i, d end
            end
        end
        if not best or (#group > 0 and bd > SP.HOP) then break end
        group[#group + 1], used[best] = best, true
        at = camps[best]
        spots = spots + #camps[best].spots
    end
    if noRecent then
        -- (a recent camp is passed over only for one about as near: never sent far away instead - "far back")
        local alt = PlanFrom(camps, from, done, cap, false)
        if not group[1] then return alt end
        if alt[1] and alt[1] ~= group[1] then
            local dg, da = Yards(from, camps[group[1]]), Yards(from, camps[alt[1]])
            if dg and da and dg > SP.FAR_X * da + SP.FAR_YD then return alt end
        end
    end
    return group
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

-- the camp that opens first (all cleared)
local function Soonest(st)
    local best, bl
    for i, c in ipairs(st.spots) do
        if SP.Cleared(c) then
            local l = SP.Left(c)
            if not bl or l < bl then best, bl = i, l end
        end
    end
    return best
end

-- the arrow leaves the camp it led to: one of the recent ones now; left before you got there (you walked off to
-- another camp, a fight took you elsewhere) = out of the plan for SKIP_KEEP s (or its respawn, if longer): the arrow
-- never turns back to it (the user: "keeps me in a little loop")
local function Leave(st)
    local old = st.cur and not st.waiting and st.spots[st.cur]
    if not old then return end
    AddRecent(old)
    -- (tried 2026-12-12: only on a walk-off, a re-plan after a fight keeping it open - repeats 91 -> 155 in wish_spots,
    -- far picks the same; so every camp left unreached stays out)
    if not SP.Cleared(old) and not Skipped(old) then
        SP.skipped[old.id] = Now() + math.max(SP.SKIP_KEEP, old.resp)
        SP.stats.left = (SP.stats.left or 0) + 1
    end
end

-- a new target camp: its clocks start
local function Aimed(st, i)
    if st.cur ~= i or st.waiting then
        if st.cur ~= i then Leave(st) end
        st.cur = i
        st.best, st.walkS, st.sinceBest, st.first, st.goalYd = nil, 0, 0, nil, nil
        st.switchN, st.lastDc, st.lastBest, st.lastBd = 0, nil, nil, nil
        SP.stats.advances = SP.stats.advances + 1
    end
end

-- planned (again) from where you stand
local function Plan(st, player)
    SP.stats.plans = SP.stats.plans + 1
    local done = DoneMobs(st.target)
    st.group = PlanFrom(st.spots, player, done, nil, true)
    -- (B07) still at the building the hunt starts from: its road camp first, the plan goes on from there; or the hunt
    -- starts on the way there (the stand-in led to that camp): the first plan keeps it while it is about as near
    local ei = EntryCamp(st.spots, player, done)
    local t = st.target
    if not ei and st.done == 0 and not st.entryUsed and t and t.entryCamp and Num(t.x) and Num(t.y) then
        local c = st.spots[t.entryCamp]
        local first = st.group[1] and st.spots[st.group[1]]
        local dc, dn = c and Yards(player, c), first and Yards(player, first)
        if c and Open(c, done) and dc and (not dn or dc <= SP.FAR_X * dn + SP.FAR_YD) then
            ei = t.entryCamp
        end
    end
    if ei and not Recent(st.spots[ei]) then
        st.entryUsed = true
        if st.group[1] ~= ei then
            local group = { ei }
            for _, g in ipairs(PlanFrom(st.spots, st.spots[ei], done, nil, true)) do
                if g ~= ei and #group < SP.CAP_THIN then group[#group + 1] = g end
            end
            st.group = group
        end
    end
    if st.group[1] == nil then
        Leave(st)
        st.waiting = true
        st.cur = Soonest(st)
        st.best, st.walkS, st.sinceBest = nil, 0, 0
    else
        Aimed(st, st.group[1])
        st.waiting = false
    end
end

-- the camp leaves the plan (reached, skipped): the next planned one leads
local function Drop(st, i, player)
    for k = #st.group, 1, -1 do if st.group[k] == i then table.remove(st.group, k) end end
    -- (the planned ones left that are no longer open: cleared on the way, a kill objective done)
    local done = DoneMobs(st.target)
    for k = #st.group, 1, -1 do if not Open(st.spots[st.group[k]], done) then table.remove(st.group, k) end end
    -- (2026-12-12) the next planned camp leads only while it is about as near as the nearest open one from where you
    -- stand now (a fight takes you elsewhere): else planned again from here - never sent back past an open camp
    local nxt = st.group[1] and st.spots[st.group[1]]
    if nxt and player then
        local again = PlanFrom(st.spots, player, done, 1, true)
        local near = again[1] and st.spots[again[1]]
        local dn, dk = near and Yards(player, near), Yards(player, nxt)
        if near and near ~= nxt and dn and dk and dk > SP.FAR_X * dn + SP.FAR_YD then nxt = nil end
    end
    if nxt then
        Aimed(st, st.group[1])
        st.waiting = false
    else
        Plan(st, player)
    end
end

local function Skip(st, i, player, why)
    local c = st.spots[i]
    SP.skipped[c.id] = Now() + SP.SKIP_KEEP
    SP.stats.skips = SP.stats.skips + 1
    if why == "unreach" then SP.stats.unreach = SP.stats.unreach + 1 end
    st.lastSkip = why
    Drop(st, i, player)
end

-- the line under the arrow: in a fight nothing new; all cleared: the respawn estimate; else the quest's own counter
-- ("Scavenger Paw: 3 of 6"), never a camp number (the user, 2026-12-12); no counter known: where it leads
local function Hint(st, ctr)
    local L = ns.L
    if SP.inCombat then return L.HUNT_COMBAT end
    if st.waiting then
        local c = st.cur and st.spots[st.cur]
        local min = c and math.max(1, math.ceil(SP.Left(c) / 60)) or 1
        return ns.U.Fill(L.SPOT_RESPAWN, { min = min })
    end
    if ctr then
        if ctr.text then return ns.U.Fill(L.SPOT_COUNT, { what = ctr.text, have = ctr.have, need = ctr.need }) end
        return ns.U.Fill(L.SPOT_COUNT_PLAIN, { have = ctr.have, need = ctr.need })
    end
    return L.SPOT_NEXT
end

-- The way to the target camp: always the smart arrow's live plan from where you stand (a door, a turn round a
-- house: its first point); the camp itself without the smart arrow. info.index = the camp (the arrow pulses when it
-- changes); info.place / n = the quest counter shown (have / need, objective info.obj; nil = no counter known);
-- info.planned = the camps planned now (at most CAP_THIN).
local function Info(st, map, x, y)
    local p = st.spots[st.cur]
    local ctr = Counter(st.target)
    local info = { via = true, hunt = true, spot = true, point = p, hint = Hint(st, ctr), color = "arrowHunt",
        index = st.cur, n = ctr and ctr.need or nil, place = ctr and ctr.have or nil, obj = ctr and ctr.obj or nil,
        counter = ctr ~= nil, planned = #st.group, done = st.done, route = { p } }
    local SR = ns.SmartRoute
    local a = p
    if SR and SR.Aim and SR.On() and Num(map) then
        local ok, a2, v = ns.Errors.Call("smartarrow", SR.Aim, p, map, x, y)
        if ok and a2 and v then
            a = a2
            info.point, info.way, info.goalYards = a2, v, v.goalYards
            if not SP.inCombat and v.hint then info.hint = ns.U.Fill(ns.L.SPOT_VIA, { spot = info.hint, way = v.hint }) end
        end
    end
    -- (for the stuck clocks: where the arrow points, the way's yards left)
    local c, ax, ay = World(a)
    st.ax, st.ay = c and ax or nil, c and ay or nil
    st.goalYd = info.goalYards
    return a, info
end

-- The live walk to the target camp ended short of it (the walking map has no way there: a hut with no door, a
-- ledge): true. Only a search that ran to its end (not one stopped at its cell cap).
local function Unreachable(st)
    local SR = ns.SmartRoute
    local s = SR and SR.state
    local p = st.spots[st.cur]
    if not (s and s.target == p and type(s.route) == "table") then return false end
    local job = s.route.lw
    if not (type(job) == "table" and job.done and job.partial and not job.cap and not job.capped) then return false end
    local D = job.D
    local cs = type(D) == "table" and D.cs or nil
    return Num(job.bestH) and job.bestH > SP.ARRIVE + SP.UNREACH and (cs == nil or job.bestH > cs * 2)
end

function SP.Aim(t, map, x, y)
    local camps = SP.For(t)
    if not camps then
        if SP.state then SP.Reset() end
        return nil
    end
    if not (Num(map) and Num(x) and Num(y)) then return nil end
    -- (examples.md 32) the step's counters are full: no more spawn spots, the arrow goes on to the step / the next one
    local ctr = Counter(t)
    if ctr and ctr.full then
        if SP.state then SP.Reset() end
        return nil
    end
    SP.stats.polls = SP.stats.polls + 1
    local st, key = SP.state, Key(t)
    if not st or st.key ~= key then
        SP.Reset()
        st = { key = key, target = t, spots = camps, active = false, out = 0, done = 0, group = {} }
        -- (a /reload mid-step: the camps still cleared count as reached)
        for _, c in ipairs(camps) do if SP.Cleared(c) then st.done = st.done + 1 end end
        SP.state = st
    end
    st.target = t
    local player = { map = map, x = x, y = y }
    local pc, pwx, pwy = World(player)
    if not pc then return nil end
    local now = Now()
    -- how far you walked since the last poll (the stuck clocks only run while you walk)
    local moved = st.lx and sqrt((pwx - st.lx) ^ 2 + (pwy - st.ly) ^ 2) or 0
    local dt = st.lt and math.max(0, math.min(2, now - st.lt)) or 0
    -- walking the way the arrow pointed last read (within ~45 degrees), or the game's speed read says you run while
    -- you hardly move (pressing a wall): only then the stuck clocks run (pacing about, a detour of your own: not)
    local trying = false
    if moved > 0 and moved >= SP.MOVED * dt * 4 then
        if st.ax and st.lx then
            local ux, uy = st.ax - st.lx, st.ay - st.ly
            local lu = sqrt(ux * ux + uy * uy)
            trying = lu < 1 or ((pwx - st.lx) * ux + (pwy - st.ly) * uy) / (moved * lu) >= 0.7
        end
    elseif type(Co.RunSpeed) == "function" then
        local okS, _, curS = pcall(Co.RunSpeed)
        trying = okS and Num(curS) and curS > 0 or false
    end
    st.lx, st.ly, st.lt = pwx, pwy, now
    -- each camp's distance: to its nearest spot (reached) and to its point (the plan)
    local near = math.huge
    local reach = {}
    for i, c in ipairs(st.spots) do
        local dmin
        for _, s in ipairs(c.spots) do
            local d = Yards(player, s)
            if d and (not dmin or d < dmin) then dmin = d end
        end
        reach[i] = dmin
        if dmin and dmin < near then near = dmin end
    end
    if near == math.huge then
        SetActive(st, false)
        return nil
    end
    -- reached = cleared at once (also in combat: noted quietly, shown after the fight); counted once per camp; every
    -- camp you are at (two camps' spots may both be within reach)
    for at = 1, #st.spots do
        local c = st.spots[at]
        if reach[at] and reach[at] <= SP.ARRIVE and not SP.Cleared(c) then
            Clear(c)
            SP.skipped[c.id] = nil
            local planned = false
            for _, g in ipairs(st.group) do if g == at then planned = true end end
            st.done = st.done + 1
            if not planned then
                AddRecent(c)
            elseif st.active and not SP.inCombat then
                Drop(st, at, player)
            else
                for k = #st.group, 1, -1 do if st.group[k] == at then table.remove(st.group, k) end end
                st.dropped = true
            end
        end
    end
    if not st.active then
        if not st.spot and Num(t.x) and Num(t.y) then st.spot = { map = t.map, x = t.x, y = t.y } end
        local sd = st.spot and Yards(player, st.spot)
        local r = Num(t.r) and t.r or ns.Format.DEFAULT_RADIUS
        if not ((sd and sd <= r) or near <= SP.ACTIVE) then return nil end
        if SP.inCombat then return nil end   -- no new target in combat
        st.out = 0
        SP.stats.picks = SP.stats.picks + 1
        -- (back on the step: the plan kept when its target is still open and near, else planned from here)
        local keep = false
        if st.cur and not st.waiting and st.group[1] == st.cur and Open(st.spots[st.cur], DoneMobs(t)) then
            for _, g in ipairs(st.group) do
                local d = Yards(player, st.spots[g])
                if d and d <= SP.REGROUP then keep = true break end
            end
        end
        if not keep then Plan(st, player) end
        if st.waiting and not st.cur then return nil end
        SetActive(st, true)
        return Info(st, map, x, y)
    end
    -- (2026-12-12, stuck row 165: the step's place more than OUT yd from every spot - Felwood fer-obj-2970 - started the
    -- hunt inside the step's radius and stopped it two polls later, over and over: a new plan and walk search each time)
    -- off only when out of the step's radius too, the same rule that starts it
    local sd0 = st.spot and Yards(player, st.spot)
    local inStep = sd0 and sd0 <= (Num(t.r) and t.r or ns.Format.DEFAULT_RADIUS)
    if near > SP.OUT and not inStep then
        st.out = st.out + 1
        if st.out >= SP.OUT_POLLS then
            SetActive(st, false)
            return nil
        end
    else
        st.out = 0
    end
    if SP.inCombat then
        if st.cur then return Info(st, map, x, y) end
        return nil
    end
    -- (a camp reached in a fight left the plan quietly: on now)
    if st.dropped then
        st.dropped = nil
        -- (2026-12-12: a fight moves you: planned again from where you stand) ... but the camp you were going to stays
        -- the target while it is still open and about as near as the nearest open one (dm-obj-412: a fight that
        -- passed another camp made the arrow leave its target unreached, and later it was the near camp skipped over
        -- for a far one - "it wants me to go far back")
        local cur = st.cur and st.spots[st.cur]
        local keep = false
        if cur and Open(cur, DoneMobs(t)) then
            local again = PlanFrom(st.spots, player, DoneMobs(t), 1, true)
            local nc = again[1] and st.spots[again[1]]
            local dn, dk = nc and Yards(player, nc), Yards(player, cur)
            keep = dk ~= nil and (nc == nil or nc == cur or (dn ~= nil and dk <= SP.FAR_X * dn + SP.FAR_YD))
        end
        if keep then
            if st.group[1] ~= st.cur then
                for k = #st.group, 1, -1 do if st.group[k] == st.cur then table.remove(st.group, k) end end
                table.insert(st.group, 1, st.cur)
                while #st.group > SP.CAP_THIN do table.remove(st.group) end
            end
        else
            Plan(st, player)
        end
    end
    if st.waiting then
        -- all cleared / skipped: wait at the camp that opens first, until one is open again (then planned from here)
        local done = DoneMobs(t)
        local any = false
        for _, c in ipairs(st.spots) do if Open(c, done) then any = true break end end
        if any then Plan(st, player) end
        if not st.cur then SetActive(st, false) return nil end
        return Info(st, map, x, y)
    end
    -- the target left the plan by itself (its kill objective done, cleared by a respawn read): the next one
    if st.cur and not Open(st.spots[st.cur], DoneMobs(t)) then Drop(st, st.cur, player) end
    if st.waiting then
        if not st.cur then SetActive(st, false) return nil end
        return Info(st, map, x, y)
    end
    -- you went for another open camp (much nearer than the target, for SWITCH_POLLS polls): planned from here
    local cur = st.cur
    local dc = Yards(player, st.spots[cur])
    if dc then
        local done = DoneMobs(t)
        local best, bd
        for i, c in ipairs(st.spots) do
            if i ~= cur and reach[i] and Open(c, done) and not Recent(c) and (not bd or reach[i] < bd) then
                best, bd = i, reach[i]
            end
        end
        -- (2026-12-12) only when you walk away from the target and towards that camp: passing near a camp while you
        -- follow the arrow is no switch (the switch left the target out, and the next pick looked "far back")
        local away = st.lastDc and dc > st.lastDc + 0.05 and st.lastBest == best and st.lastBd and bd < st.lastBd - 0.05
        st.lastDc, st.lastBest, st.lastBd = dc, best, bd
        if best and away and bd < dc * SP.SWITCH and dc - bd > SP.SWITCH_YD then
            st.switchN = (st.switchN or 0) + 1
            if st.switchN >= SP.SWITCH_POLLS then
                Plan(st, player)
                return Info(st, map, x, y)
            end
        else
            st.switchN = 0
        end
        -- the stuck clocks: walking the arrow's way without getting closer (the way's yards left, the smart arrow's;
        -- else straight), or walking too long on one camp
        if trying then
            st.walkS = (st.walkS or 0) + dt
            st.sinceBest = (st.sinceBest or 0) + dt
        end
        local prog = Num(st.goalYd) and st.goalYd or dc
        if not st.best or prog < st.best - SP.STUCK_GAIN then
            st.best, st.sinceBest = prog, 0
            st.first = st.first or prog
        end
        local slow = SP.SLOW_S + (st.first or dc) / SP.SLOW_YPS
        if (st.sinceBest or 0) >= SP.STUCK_S or (st.walkS or 0) >= slow then
            Skip(st, cur, player, "stuck")
            if st.waiting and not st.cur then SetActive(st, false) return nil end
            return Info(st, map, x, y)
        end
    end
    local a, info = Info(st, map, x, y)
    -- the live walk can't get there: skipped, the next camp leads (from the next poll's plan)
    if not st.waiting and Unreachable(st) then
        Skip(st, cur, player, "unreach")
        if st.waiting and not st.cur then SetActive(st, false) return nil end
        return Info(st, map, x, y)
    end
    return a, info
end

-- The smart arrow's way to the target camp (its route state), when it leads by points first; else nil.
local function Way(st)
    local SR, p = ns.SmartRoute, st.spots[st.cur]
    local sr = SR and SR.state
    if not (sr and sr.target == p and type(sr.route) == "table" and sr.i and sr.i < #sr.route and SR.On()) then return nil end
    return sr
end

-- For the path line (UI\PathLine.lua): the way to the target camp (its points still ahead, then the camp), then the
-- other planned camps in order (dots; never a baked walk). out.roundFrom = the target camp's index in out. Built
-- once per change (the target, a camp cleared, the way moved on); the same table is the re-lay key (SP.RouteKey).
local function Trail(st)
    local p, sr = st.spots[st.cur], Way(st)
    local key = ("%d:%d:%s:%d:%d"):format(st.cur or 0, SP.clears, tostring(sr and sr.route), sr and sr.i or 0, #st.group)
    if st.trail and st.trailKey == key then return st.trail end
    local out = {}
    if sr then for k = sr.i, #sr.route - 1 do out[#out + 1] = sr.route[k] end end
    out[#out + 1] = p
    out.roundFrom = #out
    for _, g in ipairs(st.group) do
        if g ~= st.cur then out[#out + 1] = st.spots[g] end
    end
    st.trail, st.trailKey = out, key
    return out
end

function SP.Ahead(t)
    local st = SP.state
    if not (st and st.active and st.target == t and st.cur) then return nil end
    return Trail(st)
end

-- For the path line's re-lay key: the trail table (a new one whenever it changes) + the current camp.
function SP.RouteKey()
    local st = SP.state
    if not (st and st.active and st.cur) then return nil, 0 end
    return Trail(st), st.cur
end

-- The camps that would be planned from where you stand now (before the spot arrow starts): at most CAP.
local plannedMemo = { key = nil, list = nil }
function SP.Planned(t)
    local camps = t and SP.For(t)
    if not camps then return nil end
    local map, x, y = ns.Geo.Player()
    if not (Num(map) and Num(x) and Num(y)) then
        local out = {}
        for k = 1, math.min(SP.CAP, #camps) do out[k] = camps[k] end
        return out
    end
    local key = ("%s:%d:%d:%d:%d"):format(tostring(camps), map, floor(x * 400), floor(y * 400), SP.clears)
    if plannedMemo.key == key then return plannedMemo.list end
    local out = {}
    for k, i in ipairs(PlanFrom(camps, { map = map, x = x, y = y }, DoneMobs(t), nil, true)) do out[k] = camps[i] end
    plannedMemo.key, plannedMemo.list = key, out
    return out
end

-- For UI\SpotDots.lua: the camps to draw - the planned ones (the target first) and the ones you cleared, before the
-- spot arrow starts the ones that would be planned from here - and the target's index in that list.
local listMemo = { key = nil }
function SP.List()
    local A = ns.Arrow
    local t = A and A.target
    if not t or (A.source ~= nil and A.source ~= "step") then return nil end
    local H = ns.Hunt
    if not (H and H.On() and H.centreFor ~= t and H.Kind(t) == "spots") then return nil end
    local camps = SP.For(t)
    if not camps then return nil end
    local st = SP.state
    if not (st and st.active and st.target == t and st.cur) then
        local planned = SP.Planned(t)
        return planned and planned[1] and planned or nil, nil, t
    end
    local key = ("%s:%d:%d:%d"):format(tostring(st.group), st.cur, SP.clears, #st.group)
    if listMemo.key == key and listMemo.st == st then return listMemo.list, listMemo.cur, t end
    local out, seen = {}, {}
    out[1], seen[st.cur] = camps[st.cur], true
    for _, g in ipairs(st.group) do
        if not seen[g] then out[#out + 1], seen[g] = camps[g], true end
    end
    for i, c in ipairs(camps) do
        if not seen[i] and SP.Cleared(c) and #out < SP.CAP * 2 then out[#out + 1], seen[i] = c, true end
    end
    listMemo.key, listMemo.st, listMemo.list, listMemo.cur = key, st, out, 1
    return out, 1, t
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
    if st and st.active and st.cur and (st.cur < 1 or st.cur > #st.spots) then h.Problem("spots: target outside the list") end
    if st and st.active and #st.group > SP.CAP_THIN then h.Problem("spots: more camps planned than the cap") end
    if st and st.active and not (ns.Arrow and ns.Arrow.target == st.target) then
        h.Problem("spots: hunting for a target the arrow doesn't have")
    end
    h.Info(("spots: %d targets, %s, %d polls, %d cleared, %d skipped"):format(n, st and st.active and st.cur
        and ("camp " .. st.cur .. ", " .. st.done .. " reached, " .. #st.group .. " planned") or "off", SP.stats.polls,
        SP.stats.cleared, SP.stats.skips))
end }
