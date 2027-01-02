-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Spawn spot arrow: on a kill / collect step whose mob has spawn spots (SP.Later; none ship
-- until we have our own), the arrow leads to a small group of camps near you, planned live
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
    SEE_ALL = 45,        -- yards: ... from there every spot of the camp is in sight; else its middle first
    ACTIVE = 60,         -- within this of a spot (or inside the step's radius) = the spot arrow starts
    OUT = 120,           -- farther than this from every spot ...
    OUT_POLLS = 2,       -- ... for this many polls = back to the smart arrow (and more than OUT past the step's radius,
                         -- and not walking the hunt's way: the on and off rules overlap, no flip at an edge)
    FOLLOW_YD = 0.5,     -- yards: the way to the target camp this much shorter than last read = you follow the hunt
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
    HELD_YD = 15, HELD_N = 3,   -- so many new ways begun within so many yards: held there, no progress
    SLOW_S = 30,         -- s of walking (+ the camp's distance / SLOW_YPS) on one camp at most = skipped
    SLOW_YPS = 4,
    MOVED = 0.5,         -- yards a poll: walking (the stuck clocks only run while you walk)
    EXACT_R = 15,        -- yards: a step with a circle this small and no mob of its own names one exact thing ...
    EXACT_FAR = 120,     -- ... the places known for its quest that all lie farther than this from it are others' ...
    EXACT_WAIT = 20,     -- s ... so you get this long there before the hunt starts ...
    THING_YD = 8,        -- yards: a thing to pick up counts as reached this close (you have to walk right up to it)
    SKIP_KEEP = 300,     -- s a skipped camp (or one the arrow left without you reaching it) stays out of the plan
    RECENT = 5,          -- the last camps led to: none of them leads again while another camp is open ...
    FAR_X = 1.5,         -- ... about as near: within FAR_X x + FAR_YD yd of the nearest open one
    FAR_YD = 30,
    RESP_SLACK = 30,     -- s added to a camp's respawn (the data's estimate; a camp reached in a fight is left later)
    cache = {}, cleared = {}, skipped = {}, left = {}, recent = {}, state = nil, inCombat = false, clears = 0,
    stats = { polls = 0, picks = 0, advances = 0, cleared = 0, skips = 0, unreach = 0, plans = 0 },
}
SP.CLEAR_R = SP.ARRIVE   -- (old name, kept for the stand-in radius and older tests)
ns.Spots = SP

local sqrt, floor = math.sqrt, math.floor
local function Num(v) return type(v) == "number" and v == v end

-- ------------------------------------------------------------------ data
-- (login speed fix 2026-12-05) a spots file hands its data over as one packed text (SP.Later): unpacked into the
-- same Register / RegisterTours calls on the first spot lookup (For / Stand / Check) or the next Register, not at
-- login. Same calls, same order. Format: the build's SP.Compile (tab-separated lines P / target / T / W).
SP.later, SP.unpackBad = {}, 0
function SP.Unpack(text)
    local packs, tours, bad = {}, {}, 0
    local targets, tour
    for line in text:gmatch("[^\r\n]+") do
        local k = line:sub(1, 1)
        if k:match("[%d%-]") then
            local key, v = line:match("^(%-?%d+@%d+)\t(.*)$")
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
        if type(k) == "string" and type(v) == "string" and k:match("^%-?%d+@%d+$") then
            SP.data[k] = v
            local id, m = k:match("^(%-?%d+)@(%d+)$")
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
-- Data\Own.lua (a kill step that names no mob, like the Tirisfal zombies dk-obj-364), or nil.
local function Mobs(t)
    if not t or t.type ~= "objective" then return nil end
    local ids, seen = {}, {}
    local function Add(id)
        if Num(id) and id ~= 0 and not seen[id] then seen[id] = true ids[#ids + 1] = id end
    end
    Add(t.targetNpc)
    Add(t.npc)
    if #ids == 0 and Num(t.quest) and type(ns.QuestMobs) == "table" then
        local mobs = ns.QuestMobs[t.quest]
        -- a step for one goal of the quest: only the mobs of that goal
        local goal = t.obj and type(ns.QuestMobGoal) == "table" and ns.QuestMobGoal[t.quest]
        local function Fits(id)
            local n = goal and goal[id]
            if not n or n == 0 then return true end
            for _, i in ns.Packs.Each(t.obj) do if i == n then return true end end
            return false
        end
        if type(mobs) == "table" then for _, id in ipairs(mobs) do if Fits(id) then Add(id) end end end
        -- (2026-12-21, the computer player: "leaves me standing with 0 found") things to pick up lie at places too:
        -- game objects, as -entry (their places: a spots file "-<entry>@<map>")
        local things = #ids == 0 and type(ns.QuestObjects) == "table" and ns.QuestObjects[t.quest]
        if type(things) == "table" then for _, id in ipairs(things) do if Num(id) then Add(-id) end end end
        -- people the goal needs (Data\PickPlaces.lua)
        local people = #ids == 0 and type(ns.QuestPeople) == "table" and ns.QuestPeople[t.quest]
        if type(people) == "table" then for _, id in ipairs(people) do Add(id) end end
    end
    return #ids > 0 and ids or nil
end
-- (2026-12-22, Nightlash) a mob without a spawn of its own (Data\Own.lua): it comes when
-- others die, or by a thing you use, a spell, an event. Brought by kills with those mobs' places on this map known -> its
-- entry and its id: the round goes over THEIR camps, and to its own place once those are all empty. Whether it is there
-- can't be read for sure (a nameplate shows only close by, and may be off or kept back), so nothing here says it is.
local function Brought(t, ids)
    local MB = ns.MobsBrought
    for _, id in ipairs(MB and ids or {}) do
        local b = MB[id]
        if b and b.by then
            for _, by in ipairs(b.by) do if b.spots[by .. "@" .. t.map] then return b, id end end
        end
    end
    return nil
end
function SP.Ids(t)
    if not t or not Num(t.map) then return nil end
    local ids = Mobs(t)
    local b, id = Brought(t, ids)
    if not b then return ids end
    local out = {}
    for _, by in ipairs(b.by) do out[#out + 1] = by end
    out[#out + 1] = id
    return out
end
-- a camp with a mob that has no spawn of its own: there is no time after which it is back
local function NoTime(camp)
    local MB = ns.MobsBrought
    if MB then for m in pairs(camp.mobs or {}) do if MB[m] then return true end end end
    return false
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
local function Camps(list, map, key, merge)
    local camps = {}
    for _, s in ipairs(list) do
        local home
        for _, c in ipairs(camps) do
            local d = Yards(c.seed, s)
            if d and d <= (merge or SP.MERGE) then home = c break end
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
        c.spotPin = best.pin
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
    -- (those that bring it: every spot by itself. You kill them again and again, and they come back one by one)
    local b, bid = Brought(t, Mobs(t))
    for _, id in ipairs(ids) do
        local s = (b and b.spots or SP.data)[id .. "@" .. t.map]
        if s then
            local i = 0
            for x, y, r in s:gmatch("(%d+),(%d+),(%d+)") do
                i = i + 1
                local resp = math.max(SP.MIN_RESP, math.min(SP.MAX_RESP, tonumber(r) * 10))
                list[#list + 1] = { map = t.map, x = tonumber(x) / 1000, y = tonumber(y) / 1000, resp = resp,
                    short = id .. "#" .. i, mob = id, pin = "u:" .. id .. "@" .. t.map .. ":" .. x .. "," .. y }
            end
        end
    end
    local camps
    -- (things to pick: the arrow leads to each by itself. A flower 30 yards off is easy to miss)
    local each = ns.SpotEach and ns.SpotEach[ids[1]]
    if #list > 0 then camps = Camps(Kept(list, SP.tours[key]), t.map, key, (b or each) and 0 or nil) end
    if camps and camps[1] then camps.tourKey = key end
    for _, c in ipairs(camps or {}) do c.each, c.thing = each, each or c.spots[1].mob < 0 end
    if b and camps and camps[1] then
        camps.brought, camps.broughtId = b, bid
        for _, c in ipairs(camps) do c.brings = true end
        if b.at and b.at[1] == t.map then
            -- its own place, the last one: never planned, only where you wait (Open, Soonest)
            local x, y = b.at[2] / 100, b.at[3] / 100
            local short = bid .. "#at"
            camps[#camps + 1] = { map = t.map, x = x, y = y, r = SP.ARRIVE, resp = SP.MIN_RESP, camp = #camps + 1,
                mob = bid, mobs = { [bid] = true }, id = key .. "#at", short = short, place = true,
                spots = { { map = t.map, x = x, y = y, resp = SP.MIN_RESP, short = short, mob = bid } } }
        end
    end
    SP.cache[key] = camps and camps[1] and camps or false
    return camps and camps[1] and camps or nil
end

function SP.Has(t) return SP.For(t) ~= nil end

-- The step's places are led to one by one (ns.SpotEach), and you are in its circle or at one of them.
function SP.Near(t, map, x, y)
    local spots = Num(t.r) and Num(t.x) and SP.For(t)
    if not (spots and spots[1].each) then return false end
    local me = { map = map, x = x, y = y }
    local d = Yards(me, { map = t.map, x = t.x, y = t.y })
    if d and d <= t.r then return true end
    for _, c in ipairs(spots) do
        d = Yards(me, c)
        if d and d <= SP.ACTIVE then return true end
    end
    return false
end

-- 2026-12-06 (target button, a kill step with several mobs): the mob id of the step's camp nearest the player
-- (static spot data + the player's position, same continent), or nil. Only the step's own mobs are looked at.
function SP.NearestMob(t)
    local spots = t and Num(t.map) and SP.For(t)
    if not spots then return nil end
    if spots.broughtId then return spots.broughtId end   -- (not one of those that bring it)
    local map, x, y = ns.Geo.Player()
    if not map then return nil end
    local me, best, bestD = { map = map, x = x, y = y }, nil, nil
    for _, c in ipairs(spots) do
        for _, s in ipairs(c.spots) do
            local d = Yards(me, s)
            if d and (not bestD or d < bestD) then best, bestD = s, d end
        end
    end
    return best and best.mob > 0 and best.mob or nil   -- (a thing to pick up is no mob to target)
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
    -- (2026-12-22, Nightlash: every gnoll dead, the first ones back, and the arrow still stood at her place) those that
    -- bring a mob: open again as soon as they are back
    SP.cleared[camp.id] = Now() + camp.resp + (camp.brings and 0 or SP.RESP_SLACK)
    SP.clears = SP.clears + 1   -- (the path line's trail is built again)
    SP.stats.cleared = SP.stats.cleared + 1
    SP.dirty = true
end

local function Skipped(camp)
    local u = SP.skipped[camp.id]
    return u ~= nil and u > Now()
end
SP.Skipped = Skipped

-- (2026-12-14, beta.11 player review MUST FIX 1, Westfall wf2-obj-152: a camp left before you got there was skipped
-- like a stuck one, and the arrow led 654 yd back north past it, 104 yd away) a camp the arrow left unreached: kept
-- in its own list SP.left (until then), out of the plan's first pick like a recent one, back only when the first pick
-- would be much farther (PlanFrom); stuck / unreachable skips stay in SP.skipped
-- OFF (the user 2026-12-14: "Old rule, keep far pick (Recommended)"): on, it added ~20 walk-backs (loop 220 -> 240)
-- for 2 fewer far picks; false = the old rule (a left camp goes in SP.skipped)
SP.LEFT_OWN = false
local function WasLeft(camp)
    local u = SP.left[camp.id]
    return u ~= nil and u > Now()
end
SP.WasLeft = WasLeft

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
    local list, skips, lefts = Running(SP.cleared), Running(SP.skipped), Running(SP.left)
    -- (2026-12-13, "Keep leading to the camp") the camp the hunt leads to now (or kept from before a corpse run)
    local lead = SP.Lead and SP.Lead() or nil
    -- (2026-12-13, "Only remember across /reload") a loop hunt's next point (Engine\HuntPath.lua H.Lead)
    local H = ns.Hunt
    local loop = H and H.Lead and H.Lead() or nil
    local m = Saved(#list > 0 or #skips > 0 or #lefts > 0 or SP.recent[1] ~= nil or lead ~= nil or loop ~= nil)
    if not m then return end
    m.cleared, m.skipped, m.left, m.recent, m.lead, m.loop = nil, nil, nil, nil, lead, loop
    if not st then return end
    if #list > 0 then
        m.cleared = {}
        for k = 1, math.min(#list, SP.MAX_SAVE) do m.cleared[list[k].id] = floor(st + list[k].left + 0.5) end
    end
    if #skips > 0 then
        m.skipped = {}
        for k = 1, math.min(#skips, SP.MAX_SAVE) do m.skipped[skips[k].id] = floor(st + skips[k].left + 0.5) end
    end
    if #lefts > 0 then
        m.left = {}
        for k = 1, math.min(#lefts, SP.MAX_SAVE) do m.left[lefts[k].id] = floor(st + lefts[k].left + 0.5) end
    end
    if SP.recent[1] then
        m.recent = {}
        for k = 1, math.min(#SP.recent, SP.RECENT) do m.recent[k] = SP.recent[k] end
    end
end

function SP.Load()
    local m = Saved(false)
    local st = Co.ServerTime()
    local l = m and m.lead
    if type(l) == "table" and type(l.key) == "string" and type(l.camp) == "string" then
        SP.lead = { key = l.key, camp = l.camp, cd = Num(l.cd) and l.cd or nil, away = Num(l.away) and l.away or 0 }
    end
    local H = ns.Hunt
    if H and H.SetLead then H.SetLead(m and m.loop) end
    if not m or not st then return end
    local now = Now()
    local keep = SP.MAX_RESP + SP.RESP_SLACK
    for _, pair in ipairs({ { m.cleared, SP.cleared }, { m.skipped, SP.skipped }, { m.left, SP.left } }) do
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
-- the kinds whose item counter is full (goals: Data\Own.lua), while another one is still open; else nil
local function Full(quest, mobs, goals, sign, obj)
    local GS = ns.GameState
    local qs = GS and type(GS.Quest) == "function" and GS.Quest(quest)
    local goal = type(goals) == "table" and goals[quest]
    if not goal or type(qs) ~= "table" or type(qs.need) ~= "table" or type(qs.have) ~= "table" or #qs.need ~= goal.n then return nil end
    local full, open = {}, false
    if sign > 0 then
        -- (2026-12-21, sg-obj-3521a: the mushrooms full, the lilies not: no mob drops those, and the arrow went round the
        -- spiders of the next step) something this step still needs comes from no mob: every place stays in
        local P, fills, idx = ns.Packs, {}, {}
        for _, id in ipairs(mobs) do if goal[id] then fills[goal[id]] = true end end
        if obj and P and P.Len and P.Len(obj) > 0 then for _, i in P.Each(obj) do idx[#idx + 1] = i end
        else for i = 1, goal.n do idx[i] = i end end
        for _, i in ipairs(idx) do
            local need, have = qs.need[i], qs.have[i]
            if Num(need) and need > 0 and not (Num(have) and have >= need) and not fills[i] then return nil end
        end
    end
    for _, id in ipairs(mobs) do
        local k = goal[sign * id] or 0
        local need, have = qs.need[k], qs.have[k]
        if Num(need) and need > 0 and Num(have) and have >= need then full[id] = true else open = true end
    end
    return open and next(full) and full or nil
end

-- The quest's mob kinds whose kill objective is done (UI\TargetButton.lua's reader; at least one kind stays open).
local function DoneMobs(t)
    if not Num(t.quest) then return nil end
    local mobs = Mobs(t)
    if not mobs or #mobs < 2 then return nil end
    -- (2026-12-21, mul-obj-771: both well stones picked up, and the arrow went on from well to well) things to pick up:
    -- their places leave the round too once their counter is full (Data\Own.lua QuestObjectGoal says which one it
    -- is: the list's own order isn't the quest's), while another is still open
    if mobs[1] < 0 then return Full(t.quest, mobs, ns.QuestObjectGoal, -1) end
    local TB = ns.TargetButton
    if not (TB and type(TB.DoneKinds) == "function") then return nil end
    local ok, done = pcall(TB.DoneKinds, t.quest, mobs)
    if ok and type(done) == "table" and next(done) then return done end
    -- (2026-12-21, br-obj-354: each Agamand drops his own remains, there are no kill counters to read)
    return Full(t.quest, mobs, ns.QuestMobGoal, 1, t.obj)
end

-- (2026-12-12, B03 "it still wants me to go inside a wall"; routing_spot_hunt dm-obj-168: a camp deep in a mine) a
-- camp none of whose spots has walkable ground on the walking map within a cell (the map keeps no surface there: inside
-- rock, a mine or a building the map has no way into) can't be walked to: never planned. Known only when the walking
-- map is loaded for that continent (else every camp counts as walkable); worked out once per camp.
local function Walkable(camp)
    if camp.ground ~= nil then return camp.ground end
    local G = ns.Ground
    local c = World(camp)
    local M = c and G and G.Open(c)
    if not M then return true end
    local ok, any = pcall(function()
        for _, s in ipairs(camp.spots) do
            local sc, wx, wy = World(s)
            if sc == c then
                local gx, gy = G.Cell(M, wx, wy)
                for dx = -1, 1 do
                    for dy = -1, 1 do
                        if G.Count(M, gx + dx, gy + dy) > 0 then return true end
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

-- (B13, 2026-12-13; the user, decisions-log line 28: "A: skip it for now (Recommended)") a camp the walking map has no
-- walk to from where you stand is left out of the plan: camp data untouched, the camp comes back once a walk exists
-- (worked out again after REACH_MOVE yd), and a step whose camps are ALL out that way keeps today's lead (the filter
-- is off for it). One bounded search over the walking map from your cell (every surface of it: the game gives no
-- height), at most REACH_NODES surfaces; a camp counts as reached when a spot's cell or one next to it is reached
-- within REACH_X x its straight distance + REACH_YD (the test's own "a walk exists" bound). A camp the search didn't
-- get to before its cap is not known: kept.
SP.REACH = true
SP.REACH_X, SP.REACH_YD = 4, 300
SP.REACH_MAX = 1600      -- yards: the search goes no farther
SP.REACH_NODES = 30000   -- surfaces at most per search
SP.REACH_MOVE = 80       -- yards walked from where it was worked out: worked out again
-- (2026-12-14, beta.11 player review MUST FIX 2: one search took 106 ms (median) to 279 ms in ONE frame, JIT off - a
-- hitch on every step start and every 80 yd) the search runs a slice a frame, like the walk search: at most REACH_MS
-- ms (the clock read every REACH_CHECK surfaces) or REACH_SLICE surfaces a frame. While it runs the last result on this continent stays (else every camp is "not known: kept", the old rule); the result
-- (and its stand-ins) is put in once, at its end. No search at all while every camp spot is farther than
-- (REACH_MAX - REACH_YD) / REACH_X yd: it could decide nothing there (every camp's bound past its limit).
SP.REACH_MS = 2
SP.REACH_SLICE = 1000
SP.REACH_CHECK = 32
SP.REACH_LOST = 1        -- s with no slice while the search waits: its frame call was lost, kicked again
local ReachOk
-- the heap's two arrays, kept from search to search (one search runs at a time: a new one drops the one before)
local heapId, heapF, reachOut = {}, {}, {}
local reachJob
-- a new search from world (wx, wy) on continent cont up to `limit` yd: its job, or nil (no walking map there, no
-- ground round you)
local function ReachStart(cont, wx, wy, limit)
    local G = ns.Ground
    local M = G and G.Open(cont)
    if not M then return nil end
    if reachJob then reachJob.dead = true reachJob = nil end
    local job = { cont = cont, wx = wx, wy = wy, limit = limit, M = M, cs = M.cs, g = {}, cell = {},
        hs = 0, n = 0, capped = false, slices = 0 }
    local gx, gy = G.Cell(M, wx, wy)
    local g, hid, hf = job.g, heapId, heapF
    -- (the start: every surface of your cell, or of the nearest cell round it with ground; all at 0, so the heap is
    -- just a list of them)
    local hs = 0
    for r = 0, 2 do
        for dx = -r, r do
            for dy = -r, r do
                if math.max(math.abs(dx), math.abs(dy)) == r then
                    for l = 0, G.Count(M, gx + dx, gy + dy) - 1 do
                        local id = G.Spot(M, gx + dx, gy + dy, l)
                        g[id] = 0
                        hs = hs + 1
                        hid[hs], hf[hs] = id, 0
                    end
                end
            end
        end
        if hs > 0 then break end
    end
    if hs == 0 then return nil end
    job.hs = hs
    reachJob = job
    return job
end
-- runs the search for up to `ms` ms (Compat.Ms; nil = no clock) or maxN surfaces: true when it is done (or dropped)
local function ReachStep(job, ms, maxN)
    if job.dead then return true end
    if job.done then return true end
    local G = ns.Ground
    local Ms = ms and Co and Co.Ms or nil
    local t0 = Ms and Ms() or nil
    local M, cs, limit, g, cell = job.M, job.cs, job.limit, job.g, job.cell
    local hid, hf, hs, n = heapId, heapF, job.hs, job.n
    local nodes, check = SP.REACH_NODES, SP.REACH_CHECK
    local dec = M.read
    local DX, DY, out = G.DX, G.DY, reachOut
    local curG
    local function Visit(id, way)
        if way > 8 then way = way - 8 end   -- (a drop down: one way only, priced as a step)
        local d = curG + (DX[way] ~= 0 and DY[way] ~= 0 and 1.41421356 or 1) * cs
        local old = g[id]
        if d <= limit and (not old or d < old) then
            g[id] = d
            hs = hs + 1
            local i = hs
            while i > 1 do
                local p = floor(i / 2)
                if hf[p] <= d then break end
                hid[i], hf[i] = hid[p], hf[p]
                i = p
            end
            hid[i], hf[i] = id, d
        end
    end
    local k = 0
    while hs > 0 do
        -- (the heap's least: out; the last one sifted down from the top. Entries past hs are left as they are: the
        -- arrays are kept for the next search)
        local id, f = hid[1], hf[1]
        local lid, lf = hid[hs], hf[hs]
        hs = hs - 1
        if hs > 0 then
            local i = 1
            while true do
                local c = i * 2
                if c > hs then break end
                if c < hs and hf[c + 1] < hf[c] then c = c + 1 end
                if lf <= hf[c] then break end
                hid[i], hf[i] = hid[c], hf[c]
                i = c
            end
            hid[i], hf[i] = lid, lf
        end
        if f <= g[id] then
            n = n + 1
            if n > nodes then job.capped = true break end
            local ck = floor(id / 4)
            if not cell[ck] or f < cell[ck] then cell[ck] = f end
            curG = f
            for i = 1, G.Ways(M, id, out) do Visit(out[i], out[-i]) end
            k = k + 1
            if maxN and k >= maxN then break end
            -- (the clock also right after a walking-map tile was unpacked: that alone can take a frame's budget)
            if t0 and (k % check == 0 or M.read ~= dec) then
                if Ms() - t0 >= ms then break end
                dec = M.read
            end
        end
    end
    job.hs, job.n, job.slices = hs, n, job.slices + 1
    if job.capped or hs == 0 then
        job.done = true
        job.g = nil   -- (only the reached cells are kept)
        if reachJob == job then reachJob = nil end
    end
    return job.done
end
local function ReachResult(job)
    return { cont = job.cont, M = job.M, cell = job.cell, capped = job.capped, limit = job.limit,
        wx = job.wx, wy = job.wy, on = true }
end
-- the whole search at once (no frame driver: tools, tests, a namespace without Compat.After)
local function ReachFlood(cont, wx, wy, limit)
    local job = ReachStart(cont, wx, wy, limit)
    if not job then return nil end
    while not ReachStep(job, nil, nil) do end
    if job.dead then return nil end
    return ReachResult(job)
end
SP.ReachStart, SP.ReachStep, SP.ReachFlood = ReachStart, ReachStep, ReachFlood
-- (B13 option A, 2026-12-14: walls-needed-camps - 11 camps whose mobs are at no other camp of the step, 3 steps with
-- no camp the walk reaches; Riverglades' murloc shore: camp points in the water) a camp the search doesn't reach, or
-- whose point is in the water, is led to a stand-in point instead of being left out: the reached dry cell nearest one
-- of its spots, at most STAND_R yd from it (you arrive at the camp there: SP.ARRIVE; you pull from it), a cell with one
-- surface first (no hill top over a cave floor, no roof over a street), within the same walk bound as the camp. Camp
-- data untouched: only the camp's point moves, kept while later searches reach it, else put back. None found: as
-- before (left out; all of a step's camps out = today's lead).
SP.STAND = true
SP.STAND_R = SP.ARRIVE
-- (the user, 2026-12-14: "Shore, up to 40 yd") a camp point in the water (its cell's ground is water: Riverglades'
-- murlocs, any lake / coast / river camp) is led to the nearest reached dry cell up to STAND_WET_R yd from one of its
-- spots, and the line under the arrow says "Pull from the shore"; none found: its own point, as before
SP.STAND_WET = true
SP.STAND_WET_R = 40
-- (the camp's spawn-floor pin, CampPin below; false: none) off from 2026-12-14 (measured with the old arrow, ticket
-- 20261214-113705-5c08). (2026-12-21) on again, only for spawns UNDER the land (pins "u:", sorted by their real height,
-- tests: scenarios\under_make.lua): "You're there" came on the hill over the cave. With every floor (the old "s:" pins:
-- huts, ledges) walls went 360 -> 417
SP.CAMP_PIN = true
-- map x, y (0-1) of world (wx, wy) on map `map` (the map's own linear transform, from three of its points)
local function MapPoint(map, wx, wy)
    local G = ns.Geo
    local c0, x0, y0 = G.World(map, 0, 0)
    local c1, x1, y1 = G.World(map, 1, 0)
    local c2, x2, y2 = G.World(map, 0, 1)
    if not (c0 and c1 and c2) then return nil end
    local ax, ay, bx, by = x1 - x0, y1 - y0, x2 - x0, y2 - y0
    local det = ax * by - ay * bx
    if det == 0 then return nil end
    local dx, dy = wx - x0, wy - y0
    return (dx * by - dy * bx) / det, (ax * dy - ay * dx) / det
end
local function StandIn(R, camp, radius)
    local G, M = ns.Ground, R.M
    if not M then return nil end
    local cs = M.cs
    local rc = math.ceil(radius / cs) + 1
    local best, bs, bwx, bwy
    for _, s in ipairs(camp.spots) do
        local sc, wx, wy = World(s)
        if sc == R.cont then
            local bound = SP.REACH_X * sqrt((wx - R.wx) ^ 2 + (wy - R.wy) ^ 2) + SP.REACH_YD
            local gx, gy = G.Cell(M, wx, wy)
            for dx = -rc, rc do
                for dy = -rc, rc do
                    local v = R.cell[(gx + dx) * M.GY + gy + dy]
                    local spot = G.Spot(M, gx + dx, gy + dy, 0)
                    -- (dry land only: a camp in the water is pulled from the shore)
                    if v and v <= bound and G.Kind(M, spot) ~= G.WATER then
                        local mx, my = G.Mid(M, spot)
                        local d = sqrt((mx - wx) ^ 2 + (my - wy) ^ 2)
                        if d <= radius then
                            local score = d + (G.Count(M, gx + dx, gy + dy) == 1 and 0 or 1000)
                            if not bs or score < bs then best, bs, bwx, bwy = s, score, mx, my end
                        end
                    end
                end
            end
        end
    end
    if not best then return nil end
    return MapPoint(best.map, bwx, bwy)
end
-- a search's result put in for the step: off for the step when none of its camps is reached
local function ReachSet(st, R2)
    st.reach = R2
    if R2.on then
        local anyOk = false
        for _, c in ipairs(st.spots) do
            if Walkable(c) and ReachOk(st, c) then anyOk = true break end
        end
        -- (the user's rule: a step whose camps are ALL unreachable keeps today's lead)
        if not anyOk then R2.on = false SP.stats.reachAllOut = (SP.stats.reachAllOut or 0) + 1 end
    end
    SP.stats.reachRuns = (SP.stats.reachRuns or 0) + 1
end
local function ReachDrop(st, job)
    job.dead = true
    if st.reachJob == job then st.reachJob = nil end
    if reachJob == job then reachJob = nil end
end
SP.REACH_WAIT = 30   -- frames a reach search gives way to the arrow's walk search at most
local function LeadBusy()
    local Ld = ns.Lead
    local s = Ld and Ld.state and Ld.state()
    return s ~= nil and type(s.job) == "table" and not s.job.done
end
-- the frame driver: one slice a frame (Compat.After(0)) while the step's state still owns the job; a new kick makes
-- any older queued call a no-op (job.token)
local function ReachKick(st, job)
    job.token = (job.token or 0) + 1
    job.kickAt = Now()
    local token = job.token
    Co.After(0, function()
        if job.token ~= token or job.dead or job.done or st.reachJob ~= job or SP.state ~= st then return end
        -- (2026-12-19, Lead first) while the arrow's own walk search runs this frame is its: this one waits (a few
        -- frames at most)
        if LeadBusy() and (job.waits or 0) < SP.REACH_WAIT then
            job.waits = (job.waits or 0) + 1
            return ReachKick(st, job)
        end
        local ok, done = pcall(ReachStep, job, SP.REACH_MS, SP.REACH_SLICE)
        if not ok then
            -- (an error: every camp "not known: kept", the old rule; searched again REACH_MOVE yd on)
            ReachDrop(st, job)
            SP.stats.reachErr = (SP.stats.reachErr or 0) + 1
            st.reach = { cont = job.cont, wx = job.wx, wy = job.wy, on = false }
            return
        end
        if not done then return ReachKick(st, job) end
        st.reachJob = nil
        if job.dead then return end
        ReachSet(st, ReachResult(job))
    end)
end
-- st.reach worked out (again) from where you stand (world wx, wy on continent cont): on a new step, another continent,
-- or REACH_MOVE yd from where it was (sliced over frames: st.reachJob)
local function Reach(st, cont, wx, wy)
    local job = st.reachJob
    if job then
        if not job.dead and job.cont == cont and sqrt((wx - job.wx) ^ 2 + (wy - job.wy) ^ 2) < SP.REACH_MOVE then
            -- (no slice ran since the last read and none for REACH_LOST s: its frame call was lost - a cleared queue,
            -- an error in the frame driver - kicked again; a new kick makes the old call a no-op)
            if job.slices == job.seen and Now() - (job.kickAt or 0) >= SP.REACH_LOST then ReachKick(st, job) end
            job.seen = job.slices
            return
        end
        ReachDrop(st, job)
    end
    local R = st.reach
    if R and R.cont == cont and not R.far and sqrt((wx - R.wx) ^ 2 + (wy - R.wy) ^ 2) < SP.REACH_MOVE then return end
    local far, near = 0, nil
    for _, c in ipairs(st.spots) do
        for _, s in ipairs(c.spots) do
            local sc, sx, sy = World(s)
            if sc == cont then
                local d = sqrt((sx - wx) ^ 2 + (sy - wy) ^ 2)
                far = math.max(far, SP.REACH_X * d + SP.REACH_YD)
                if not near or d < near then near = d end
            end
        end
    end
    -- (every camp spot too far for the search to decide anything, or none on this continent: no search; looked at again
    -- next read)
    if not near or near > (SP.REACH_MAX - SP.REACH_YD) / SP.REACH_X then
        if not (R and R.far and R.cont == cont) then
            st.reach = { cont = cont, wx = wx, wy = wy, on = false, far = true }
            SP.stats.reachFar = (SP.stats.reachFar or 0) + 1
        end
        return
    end
    local limit = math.min(SP.REACH_MAX, far)
    if not (Co and Co.After) then
        -- (no frame driver: the whole search now)
        local ok, R2 = pcall(ReachFlood, cont, wx, wy, limit)
        return ReachSet(st, ok and R2 or { cont = cont, wx = wx, wy = wy, on = false })
    end
    local ok, job2 = pcall(ReachStart, cont, wx, wy, limit)
    if not (ok and job2) then return ReachSet(st, { cont = cont, wx = wx, wy = wy, on = false }) end
    -- (while it runs: the last result on this continent stays, else every camp is "not known: kept")
    if not (R and R.cont == cont) then st.reach = { cont = cont, wx = wx, wy = wy, on = false } end
    st.reachJob = job2
    job2.seen = job2.slices
    ReachKick(st, job2)
end
-- the camp against st.reach: true = a walk exists (or not known), false = none within the bound
function ReachOk(st, camp)
    local R = st and st.reach
    local G = ns.Ground
    if camp.reachAt ~= R and camp.ox then
        -- (a stand-in is kept while a new search still reaches it - the arrow's place doesn't flip to and fro - else
        -- the camp's own point is back first)
        local cc, cwx, cwy = World(camp)
        local v
        if R and R.on and R.M and cc == R.cont then
            local gx, gy = G.Cell(R.M, cwx, cwy)
            v = R.cell[gx * R.M.GY + gy]
        end
        if v and v <= SP.REACH_X * sqrt((cwx - R.wx) ^ 2 + (cwy - R.wy) ^ 2) + SP.REACH_YD then
            camp.reachOk, camp.reachAt = true, R
            return true
        end
        camp.x, camp.y, camp.ox, camp.oy, camp.stand, camp.shore = camp.ox, camp.oy, nil, nil, nil, nil
        camp.c, camp.wx, camp.wy = nil, nil, nil
    end
    if not (R and R.on) then return true end
    if camp.reachOk ~= nil and camp.reachAt == R then return camp.reachOk end
    local ok, any = false, false
    for _, s in ipairs(camp.spots) do
        local sc, wx, wy = World(s)
        if sc == R.cont then
            any = true
            local d = sqrt((wx - R.wx) ^ 2 + (wy - R.wy) ^ 2)
            local bound = SP.REACH_X * d + SP.REACH_YD
            -- (past the search's reach, or the search stopped at its cap: not known - kept)
            if R.capped or bound > R.limit then ok = true break end
            local gx, gy = G.Cell(R.M, wx, wy)
            for dx = -1, 1 do
                for dy = -1, 1 do
                    local v = R.cell[(gx + dx) * R.M.GY + gy + dy]
                    if v and v <= bound then ok = true end
                end
            end
            if ok then break end
        end
    end
    -- (no spot on your continent: not this search's)
    if not any then ok = true end
    -- (Riverglades' murloc shore: a camp point in the water - the arrow led you swimming to it) its stand-in on the shore
    local wet = false
    if any and SP.STAND and SP.STAND_WET and R.M then
        local cc, cwx, cwy = World(camp)
        if cc == R.cont then
            local M = R.M
            local gx, gy = G.Cell(M, cwx, cwy)
            wet = G.Count(M, gx, gy) > 0 and G.Kind(M, G.Spot(M, gx, gy, G.Main(M, gx, gy))) == G.WATER
        end
    end
    if (not ok or wet) and SP.STAND then
        local sx, sy = StandIn(R, camp, wet and SP.STAND_WET_R or SP.STAND_R)
        if sx then
            camp.ox, camp.oy, camp.x, camp.y, camp.stand = camp.x, camp.y, sx, sy, true
            camp.shore = wet or nil
            camp.c, camp.wx, camp.wy = nil, nil, nil
            ok = true
            SP.stats.stand = (SP.stats.stand or 0) + 1
        end
    end
    camp.reachOk, camp.reachAt = ok, R
    return ok
end

local function Open(camp, done)
    if camp.place then return false end   -- (where a brought mob comes: led to only while every camp is empty)
    if SP.Cleared(camp) or Skipped(camp) or not Walkable(camp) then return false end
    if SP.REACH and not ReachOk(SP.state, camp) then return false end
    if done then
        for m in pairs(camp.mobs) do if not done[m] then return true end end
        return false
    end
    return true
end
SP.Open = Open

-- (2026-12-12, B07: the user on Deathknell step 9, "it would make sense that I went down the road close to the spawn
-- area") Where a hunt starts in a building (the step before it), the tour data names the camp whose way out goes best
-- by the road (the build's ST.Entry: walk length less half its road yards, of the nearest few). Only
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

-- (2026-12-21, B18: pick-up places among enemies led to first, tir-obj-5481) a place with only things to pick up, no
-- mob to kill, that FOES or more creatures hostile to you reach counts as FOE_YD farther for each of them (at most 4):
-- a quiet one about as near comes first. Camps to kill in: only FOE_KILL yd each (40 sent you past near ones), and the
-- step's own mobs don't count.
SP.FOES, SP.FOE_YD, SP.FOE_KILL, SP.FOE_S = 2, 40, 10, 30
local function Foes(c, own)
    local WK = ns.Walk
    if not (WK and WK.HostilesAt) then return 0 end
    local now = Now()
    if not c.foeAt or now - c.foeAt > SP.FOE_S or now < c.foeAt then
        local cont, wx, wy = World(c)
        local n = cont and WK.HostilesAt(cont, wx, wy, 0, own) or 0
        local kill = (c.mob or 0) > 0
        c.foe, c.foeAt = n >= SP.FOES and math.min(n, 4) * (kill and SP.FOE_KILL or SP.FOE_YD) or 0, now
    end
    return c.foe
end

-- (2026-12-21, sg-obj-7723: 98 yd off in a straight line, 402 yd to walk, picked before places 66 and 96 yd to walk)
-- yards from a to b for the order: the straight line, or more when the search for what can be reached (st.reach: the
-- walk from one place to every cell) says so: from a to b is never less than the two walks' difference
SP.WALK_ORDER = true
local function Walked(R, p)
    if p.walkAt == R then return p.walkYd or nil end
    local G, M, best = ns.Ground, R.M, nil
    for _, q in ipairs(p.spots or { p }) do
        local c, wx, wy = World(q)
        if c == R.cont then
            local gx, gy = G.Cell(M, wx, wy)
            for dx = -1, 1 do
                for dy = -1, 1 do
                    local v = R.cell[(gx + dx) * M.GY + gy + dy]
                    if v and (not best or v < best) then best = v end
                end
            end
        end
    end
    if p.spots then p.walkAt, p.walkYd = R, best or false end   -- (a camp; you move)
    return best
end
local function WalkYards(a, b)
    local d = Yards(a, b)
    local R = SP.WALK_ORDER and SP.state and SP.state.reach
    if not (d and R and R.on and R.M and R.cell) then return d end
    local wa, wb = Walked(R, a), Walked(R, b)
    return wa and wb and math.max(d, math.abs(wa - wb)) or d
end

-- (2026-12-21, the order of places) always the nearest next left single camps behind, and the arrow went all the way back
-- for them over the same ground (277 of 552 turns back). The order over the LOOK nearest open camps is made shorter as
-- a whole; no leg may pass a much nearer camp for it (LOOK_X, LOOK_YD: inside the far pick rule).
SP.LOOK, SP.LOOK_X, SP.LOOK_YD, SP.LOOK_GAIN = 8, 1.3, 20, 25
local function Shorter(camps, from, free, own)
    local near = {}
    for _, i in ipairs(free) do
        local d = WalkYards(from, camps[i])
        if d then near[#near + 1] = { i, d } end
    end
    table.sort(near, function(a, b) if a[2] ~= b[2] then return a[2] < b[2] end return a[1] < b[1] end)
    local n = math.min(#near, SP.LOOK)
    if n < 3 then return nil end
    -- (yards between them; row 0 = you)
    local D, foe = { [0] = {} }, {}
    for a = 1, n do
        D[a], D[0][a], foe[a] = {}, near[a][2], Foes(camps[near[a][1]], own)
    end
    for a = 1, n do
        for b = 1, n do D[a][b] = a == b and 0 or WalkYards(camps[near[a][1]], camps[near[b][1]]) or 1e6 end
    end
    local function Cost(o)
        local sum, at = 0, 0
        for k = 1, n do
            local d, least = D[at][o[k]], nil
            for j = k, n do
                local w = D[at][o[j]] + foe[o[j]]
                if not least or w < least then least = w end
            end
            sum = sum + d
            if d + foe[o[k]] > SP.LOOK_X * least + SP.LOOK_YD then sum = sum + 1e5 end
            at = o[k]
        end
        return sum
    end
    -- (begun with the nearest one each time, then parts turned round and single ones moved while that makes it shorter)
    local o, used, at = {}, {}, 0
    for k = 1, n do
        local b, bw
        for j = 1, n do
            local w = not used[j] and D[at][j] + foe[j]
            if w and (not bw or w < bw) then b, bw = j, w end
        end
        o[k], used[b], at = b, true, b
    end
    local first = Cost(o)
    local best = first
    for _ = 1, 3 do
        local was = best
        for a = 1, n - 1 do
            for b = a + 1, n do
                local t = {}
                for k = 1, n do t[k] = (k >= a and k <= b) and o[a + b - k] or o[k] end
                local v = Cost(t)
                if v < best - 0.01 then o, best = t, v end
            end
        end
        for a = 1, n do
            for b = 1, n do
                if a ~= b then
                    local t = {}
                    for k = 1, n do t[k] = o[k] end
                    table.insert(t, b, table.remove(t, a))
                    local v = Cost(t)
                    if v < best - 0.01 then o, best = t, v end
                end
            end
        end
        if best >= was then break end
    end
    if first - best < SP.LOOK_GAIN then return nil end
    for k = 1, n do o[k] = near[o[k]][1] end
    return o
end

-- The plan from `from`: the nearest open camp, then the nearest open one from there, ... at most CAP, each within
-- HOP yd of the one before. Returns a list of camp indexes. The last camps led to (Recent) only when no other camp is
-- open: never a loop back while there is somewhere new to go.
local function PlanFrom(camps, from, done, cap, noRecent)
    local group, used, at = {}, {}, from
    local spots, k = 0, 0
    local own = camps[1] and camps[1].own
    if not own then
        own = {}
        for _, c in ipairs(camps) do for mob in pairs(c.mobs or {}) do own[mob] = true end end
        for _, c in ipairs(camps) do c.own = own end   -- (the walk search leaves them out too: Walk.lua Own)
    end
    -- (the user, 2026-12-11, "About 6 nearby (Recommended)": about 6 on your way, close spots merged, more only when the
    -- mobs are spread thin - camps of one spot each: up to CAP_THIN; 2026-12-12: "Plan <=8")
    while k < (cap or SP.CAP) or (not cap and k < SP.CAP_THIN and spots < SP.CAP * SP.THIN) do
        k = k + 1
        local best, bd, bw
        for i, c in ipairs(camps) do
            -- (2026-12-14, MUST FIX 1) a camp left unreached (WasLeft) is passed over like a recent one
            if not used[i] and Open(c, done) and not (noRecent and (Recent(c) or WasLeft(c))) then
                local d = WalkYards(at, c)
                local w = d and d + Foes(c, own)
                if w and (not bw or w < bw) then best, bd, bw = i, d, w end
            end
        end
        if not best or (#group > 0 and bd > SP.HOP) then break end
        group[#group + 1], used[best] = best, true
        at = camps[best]
        spots = spots + #camps[best].spots
    end
    if not cap and SP.LOOK > 0 and #group > 1 then
        local free = {}
        for i, c in ipairs(camps) do
            if Open(c, done) and not (noRecent and (Recent(c) or WasLeft(c))) then free[#free + 1] = i end
        end
        local o = Shorter(camps, from, free, own)
        if o then
            local size, prev = #group, from
            group = {}
            for k = 1, math.min(size, #o) do
                local d = Yards(prev, camps[o[k]])
                if k > 1 and not (d and d <= SP.HOP) then break end
                group[k], prev = o[k], camps[o[k]]
            end
        end
    end
    if noRecent then
        -- (a recent / left camp is passed over only for one about as near: never sent far away instead - "far back")
        local alt = PlanFrom(camps, from, done, cap, false)
        if not group[1] then return alt end
        if alt[1] and alt[1] ~= group[1] then
            local dg, da = WalkYards(from, camps[group[1]]), WalkYards(from, camps[alt[1]])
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

-- (2026-12-13, round b13-198 MUST FIX 3; the user: "Keep leading to the camp (Recommended, player's pick)") the hunt that
-- leads you to a camp, as it stops by itself (a /reload, the corpse arrow, another target for a while): kept in
-- SP.lead { key, camp, cd = yards to it then, away = Hunt.Away's yards } so it leads there again on the way back, even
-- outside the step's circle, while you are less than Hunt.LETGO_YD farther than that (never after a let-go)
local function Lead(st)
    if not (st and st.active and st.cur and not st.waiting) then return nil end
    local c = st.spots[st.cur]
    if not (c and type(c.id) == "string") then return nil end
    return { key = st.key, camp = c.id, cd = Num(st.awayD) and st.awayD or nil, away = Num(st.away) and st.away or 0 }
end

function SP.Lead() return Lead(SP.state) or SP.lead end

-- pause = the arrow only looks elsewhere for a while (the corpse arrow, a waypoint, another target): the lead is kept;
-- any other reset (a new step, a fresh start) forgets it
function SP.Reset(pause)
    local st = SP.state
    SP.state = nil
    if st then
        -- (a search still running for this state: dropped)
        if st.reachJob then ReachDrop(st, st.reachJob) end
        if pause then SP.lead = Lead(st) or SP.lead else SP.lead = nil end
        SetActive(st, false)
    end
end

-- SP.lead for this step and you are still about where it was: the camp's index and Hunt.Away's yards; else nil
local function Resume(st, player)
    local l = SP.lead
    if not (l and l.key == st.key) then return nil end
    local H = ns.Hunt
    local cap = (H and H.LETGO_YD) or 150
    for i, c in ipairs(st.spots) do
        if c.id == l.camp then
            local d = Yards(player, c)
            local away = (Num(l.away) and l.away or 0) + ((d and Num(l.cd)) and d - l.cd or 0)
            if d and away < cap then return i, math.max(0, away) end
            break
        end
    end
    SP.lead = nil
    return nil
end

function SP.Active(t)
    local st = SP.state
    return st ~= nil and st.active and (t == nil or st.target == t)
end

-- the camp that opens first (all cleared)
-- (2026-12-21, dm3-obj-303: all 8 reached, then 678 yd back to the first one, over the ground just walked, for a bit
-- less waiting) the walk counts too: when you could fight there, and the walking itself once more
SP.WAIT_WALK, SP.WALK_YPS = true, 7
-- (2026-12-21, br-obj-354, the three Agamands: two killed, the third walked past; then back to one already killed, "All
-- cleared: they respawn") never a camp whose mobs you no longer need, while another one has some you do
local function Soonest(st, player)
    local best, bl
    local done = DoneMobs(st.target)
    local function Needed(c)
        if not done then return true end
        for m in pairs(c.mobs) do if not done[m] then return true end end
        return false
    end
    -- (2026-12-22) all who bring it are dead: to the place where it comes, in case it is there
    for i, c in ipairs(st.spots) do if c.place then return i end end
    for i, c in ipairs(st.spots) do
        if SP.Cleared(c) and Needed(c) then
            local l = SP.Left(c)
            local d = SP.WAIT_WALK and player and Yards(player, c)
            if d then l = math.max(l, d / SP.WALK_YPS) + d / SP.WALK_YPS end
            if not bl or l < bl then best, bl = i, l end
        end
    end
    return best
end

-- the arrow leaves the camp it led to: one of the recent ones now; left before you got there (you walked off to
-- another camp, a fight took you elsewhere) = out of the plan's first pick for SKIP_KEEP s (or its respawn, if
-- longer): the arrow doesn't turn back to it (the user: "keeps me in a little loop") while another camp about as near
-- is open (2026-12-14, MUST FIX 1: SP.left, no longer a skip - it comes back instead of a far pick, PlanFrom)
local function Leave(st)
    local old = st.cur and not st.waiting and st.spots[st.cur]
    if not old then return end
    AddRecent(old)
    -- (tried 2026-12-12: only on a walk-off, a re-plan after a fight keeping it open - repeats 91 -> 155 in wish_spots,
    -- far picks the same; so every camp left unreached stays out of the first pick)
    if not SP.Cleared(old) and not Skipped(old) then
        -- (SP.LEFT_OWN false: a left camp is skipped like a stuck one, the beta.11 rule - fewer walk-backs, more far
        -- picks; ticket 20261214-184148-b24f vs 20261214-181036-f0d5: the user's pick, asked)
        local marks = SP.LEFT_OWN and SP.left or SP.skipped
        marks[old.id] = Now() + math.max(SP.SKIP_KEEP, old.resp)
        SP.stats.left = (SP.stats.left or 0) + 1
    end
end

-- a new target camp: its clocks start
local function Aimed(st, i)
    if st.cur ~= i or st.waiting then
        if st.cur ~= i then Leave(st) end
        st.cur = i
        st.best, st.walkS, st.sinceBest, st.first, st.goalYd = nil, 0, 0, nil, nil
        st.bestWay, st.wayNow, st.finding, st.wayAt = nil, nil, nil, nil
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
    if ei and not Recent(st.spots[ei]) and not WasLeft(st.spots[ei]) then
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
        st.cur = Soonest(st, player)
        st.best, st.walkS, st.sinceBest = nil, 0, 0
    else
        Aimed(st, st.group[1])
        st.waiting = false
    end
end

-- the camp leaves the plan (reached, skipped): the next planned one leads
local function Drop(st, i, player)
    for k = #st.group, 1, -1 do if st.group[k] == i then table.remove(st.group, k) end end
    -- (the planned ones left that are no longer open: cleared on the way, a kill objective done; 2026-12-14: or left
    -- unreached since the plan was made - planned again from here, where PlanFrom weighs them)
    local done = DoneMobs(st.target)
    for k = #st.group, 1, -1 do
        local c = st.spots[st.group[k]]
        if not Open(c, done) or WasLeft(c) then table.remove(st.group, k) end
    end
    -- (2026-12-12) the next planned camp leads only while it is about as near as the nearest open one from where you
    -- stand now (a fight takes you elsewhere): else planned again from here - never sent back past an open camp
    local nxt = st.group[1] and st.spots[st.group[1]]
    if nxt and player then
        local again = PlanFrom(st.spots, player, done, 1, true)
        local near = again[1] and st.spots[again[1]]
        local dn, dk = near and WalkYards(player, near), WalkYards(player, nxt)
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

-- the quest's own counter line ("Scavenger Paw: 3 of 6"), or nil (no counter known)
local function CountLine(ctr)
    if not ctr then return nil end
    local L = ns.L
    if ctr.text then return ns.U.Fill(L.SPOT_COUNT, { what = ctr.text, have = ctr.have, need = ctr.need }) end
    return ns.U.Fill(L.SPOT_COUNT_PLAIN, { have = ctr.have, need = ctr.need })
end

-- the line under the arrow: in a fight nothing new; all cleared: the respawn estimate; else the quest's own counter
-- ("Scavenger Paw: 3 of 6"), never a camp number (the user, 2026-12-12); no counter known: where it leads.
-- Second return: the counter line shown under a hint that takes the counter's place (the shore;
-- the user, 2026-12-14: "Show both (Recommended)"), else nil
local function Hint(st, ctr)
    local L = ns.L
    if SP.inCombat then return L.HUNT_COMBAT end
    -- (2026-12-22) "Kill the gnolls until Nightlash comes", and under it where that is (else the counter)
    local b = st.spots.brought
    if b then
        return ns.U.Fill(L.SPOT_BROUGHT, { who = b.who, name = b.name }), b.at and ns.U.Fill(L.SPOT_BROUGHT_AT,
            { x = ("%.1f"):format(b.at[2]), y = ("%.1f"):format(b.at[3]) }) or CountLine(ctr)
    end
    if st.waiting then
        local c = st.cur and st.spots[st.cur]
        if c and NoTime(c) then return CountLine(ctr) end   -- (no counter: the step's own text shows, UI\Arrow.lua NextLine)
        local min = c and math.max(1, math.ceil(SP.Left(c) / 60)) or 1
        return ns.U.Fill(L.SPOT_RESPAWN, { min = min })
    end
    -- (B13, the user: "Shore, up to 40 yd") the camp is in the water: the arrow leads to the shore beside it
    local sc = st.cur and st.spots[st.cur]
    if sc and sc.shore then return L.SPOT_SHORE, CountLine(ctr) end
    return CountLine(ctr) or L.SPOT_NEXT
end

-- (B13 option A, 2026-12-14: hunt camps in a cave under a hill, under a cliff top - Loch Modan 37.4,89.8, Feralas
-- 55.0,32.3: the walk went for the hill / cliff top over the mobs) the walk map's pin of the camp point's spawn
-- surface ("s:<mob>@<map>:<x>,<y>", the build's WM.SpotPins: only where it is not the cell's ground
-- layer), or nil (no pin, the map not loaded, or a stand-in point is led to instead)
local function CampPin(c)
    if not SP.CAMP_PIN or c.stand or not c.spotPin then return nil end
    local G = ns.Ground
    local cont = World(c)
    local M = cont and G and G.raw[cont] and G.Open(cont)
    if not (M and G.Pin(M, c.spotPin)) then return nil end
    return c.spotPin
end

-- The way to the target camp: always the smart arrow's live plan from where you stand (a door, a turn round a
-- house: its first point); the camp itself without the smart arrow. info.index = the camp (the arrow pulses when it
-- changes); info.place / n = the quest counter shown (have / need, objective info.obj; nil = no counter known);
-- info.planned = the camps planned now (at most CAP_THIN).
local function Info(st, map, x, y)
    local p = st.spots[st.cur]
    local ctr = Counter(st.target)
    -- (info.count: the counter's own line under a hint that took its place, UI\Arrow.lua draws it below)
    local hint, count = Hint(st, ctr)
    local info = { via = true, hunt = true, spot = true, point = p, hint = hint, count = count, color = "arrowHunt",
        index = st.cur, n = ctr and ctr.need or nil, place = ctr and ctr.have or nil, obj = ctr and ctr.obj or nil,
        counter = ctr ~= nil, planned = #st.group, done = st.done, route = { p } }
    local SR = ns.SmartRoute
    local a = p
    -- (B13 option A) the camp's own spawn surface where its cell has several (a cave under a hill): the walk ends on it
    p.pin = CampPin(p)
    if SR and SR.Aim and SR.On() and Num(map) then
        local ok, a2, v = ns.Errors.Call("smartarrow", SR.Aim, p, map, x, y)
        if ok and a2 and v then
            a = a2
            info.point, info.way, info.goalYards = a2, v, v.goalYards
            if not info.hint then info.hint = v.hint
            elseif not SP.inCombat and v.hint then info.hint = ns.U.Fill(ns.L.SPOT_VIA, { spot = info.hint, way = v.hint }) end
        end
    end
    -- (for the stuck clocks: where the arrow points, the way's yards left)
    local c, ax, ay = World(a)
    st.ax, st.ay = c and ax or nil, c and ay or nil
    st.goalYd = info.goalYards
    -- (2026-12-21, the order of places) the way those yards are of, and whether one is still being looked for
    local sr = info.point and SR and SR.state
    if not (type(sr) == "table" and sr.target == p) then sr = nil end
    st.wayNow, st.finding = sr and sr.route or nil, sr ~= nil and sr.finding or false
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

-- (2026-12-21, tel-obj-918: reached on the hill 41 yd over the cave) a camp whose floor the map knows is reached only on
-- that floor: from one of the surfaces you may well be on it is a few straight steps
-- (2026-12-21, the order of places: 20 yd off in a straight line, but over a cliff or behind a rock, 40-200 yd to walk:
-- ticked off, and the arrow led far away with the mobs still there) a few steps on the map from a floor you may be on
-- (F.list) to a cell at one of the camp's spots
SP.NEAR_STEPS, SP.NEAR_S = 6, 25
-- (2026-12-21, br-obj-354: 19 yd from the third Agamand his place was ticked off, he was still standing there, and the
-- arrow led on to the next; 6 of 10 players came back and waited for him) one spot, and a mob you still need stands
-- nowhere else: reached only right at it (killed on the way there, his counter is full and the place is done anyway)
SP.ONLY_YD = 8
local function OnlyThere(st, at)
    local c = st.spots[at]
    if c.spots[2] or c.stand or not c.mobs then return false end
    local done = DoneMobs(st.target)
    for m in pairs(c.mobs) do
        if Num(m) and m > 0 and not (done and done[m]) then
            local other = false
            for i, o in ipairs(st.spots) do if i ~= at and o.mobs and o.mobs[m] then other = true break end end
            if not other then return true end
        end
    end
    return false
end
local STEP = { { 1, 0 }, { 1, 1 }, { 0, 1 }, { -1, 1 }, { -1, 0 }, { -1, -1 }, { 0, -1 }, { 1, -1 } }
local function FewSteps(c, M, pwx, pwy)
    local G, F = ns.Ground, ns.Footing
    if c.nearFrom == F.list[1] and c.nearOk ~= nil then return c.nearOk end
    local goal, any = {}, false
    for _, s in ipairs(c.spots) do
        local sc, wx, wy = World(s)
        if sc == M.cont and (wx - pwx) ^ 2 + (wy - pwy) ^ 2 <= (SP.ARRIVE + 5) ^ 2 then
            local gx, gy = G.Cell(M, wx, wy)
            for dx = -1, 1 do
                for dy = -1, 1 do
                    if G.Count(M, gx + dx, gy + dy) > 0 then goal[(gx + dx) * M.GY + gy + dy], any = true, true end
                end
            end
        end
    end
    local ok = not any
    local list, seen = {}, {}
    for _, spot in ipairs(F.list) do
        if F.doubt[spot] - F.doubt[F.list[1]] >= F.SETTLE then break end
        list[#list + 1], seen[spot] = spot, true
    end
    for step = 0, SP.NEAR_STEPS do
        if ok then break end
        local nxt = {}
        for _, spot in ipairs(list) do
            if goal[math.floor(spot / 4)] then ok = true break end
            if step < SP.NEAR_STEPS then
                for _, d in ipairs(STEP) do
                    local to = G.Toward(M, spot, d[1], d[2])
                    if to and not seen[to] then nxt[#nxt + 1], seen[to] = to, true end
                end
            end
        end
        list = nxt
    end
    c.nearFrom, c.nearOk = F.list[1], ok
    return ok
end
local function OnFloor(c, pwx, pwy)
    local id = CampPin(c)
    local G, F = ns.Ground, ns.Footing
    local M = F and F.M
    if not id then
        if SP.NEAR_STEPS <= 0 or c.stand or not (M and F.list[1]) or M.cont ~= World(c) or not F.wx
            or (F.wx - pwx) ^ 2 + (F.wy - pwy) ^ 2 > 100 or FewSteps(c, M, pwx, pwy) then
            c.offAt = nil
            return true
        end
        -- (the map has no way to it, or you have been beside it for a while: reached as before)
        local st, now = ns.Lead and ns.Lead.state(), Now()
        local lw = st and st.target == c and st.route and st.route.lw
        if lw and lw.partial then return true end
        if not c.offAt or now - (c.offSeen or now) > 5 or now < c.offAt then c.offAt = now end
        c.offSeen = now
        return now - c.offAt >= SP.NEAR_S
    end
    if not (M and F.list[1]) or M.cont ~= World(c) or not F.wx or (F.wx - pwx) ^ 2 + (F.wy - pwy) ^ 2 > 100 then return true end
    local pin = G.Pin(M, id)
    if not pin then return true end
    -- (the map has no way down there: led as without the floor, so reached as without it, dur-obj-794)
    local st = ns.Lead and ns.Lead.state()
    if st and st.target == c and (not st.goal or st.goal.how ~= "pin") then return true end
    for _, spot in ipairs(F.list) do
        if F.doubt[spot] - F.doubt[F.list[1]] >= F.SETTLE then break end
        if F.Beside(M, spot, pin) then return true end
    end
    return false
end

-- A step at one exact place (a small circle, its mobs only looked up by quest). True while the step's own place leads:
--   * for one objective of the quest (one stone to touch, one tablet to read): always, the others have their own steps;
--   * every place known for the quest is far from it: until you stood there for EXACT_WAIT.
local function OwnPlaceOnly(t)
    return not (Num(t.npc) or Num(t.targetNpc) or t.standIn) and Num(t.r) and t.r <= SP.EXACT_R
end

local function OwnPlaceFirst(st, t, sd, now)
    if not st.spot or not OwnPlaceOnly(t) then return false end
    if t.obj then return true end
    if st.ownFar == nil then
        local near = math.huge
        for _, c in ipairs(st.spots) do
            for _, s in ipairs(c.spots) do near = math.min(near, Yards(st.spot, s) or math.huge) end
        end
        st.ownFar = near
    end
    if st.ownFar <= SP.EXACT_FAR then return false end
    if SP.lead and SP.lead.key == st.key then return false end   -- (the hunt had started before a /reload)
    if sd and sd <= SP.ARRIVE then st.ownAt = st.ownAt or now end
    return st.ownAt == nil or now - st.ownAt < SP.EXACT_WAIT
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
    -- (B13 option A) which camps the walking map reaches from where you stand
    if SP.REACH then Reach(st, pc, pwx, pwy) end
    -- each camp's distance: to its nearest spot (reached) and to its point (the plan)
    local near = math.huge
    local reach = {}
    for i, c in ipairs(st.spots) do
        local dmin
        for _, s in ipairs(c.spots) do
            local d = Yards(player, s)
            if d and (not dmin or d < dmin) then dmin = d end
        end
        -- (B13 round 2: the arrow held on a shore point 20-40 yd from the murlocs and never moved on) a camp led to a
        -- stand-in point is reached there too: that is where you pull from
        if c.stand then
            local d = Yards(player, c)
            if d and (not dmin or d < dmin) then dmin = d end
        end
        local edge
        -- (2026-12-21, the computer player: "All cleared: they respawn" with others of the camp still standing 60 yd
        -- on) at a camp's edge only: not reached before its middle is near or all its spots are in sight
        if dmin and dmin <= SP.ARRIVE and c.spots[2] and not c.stand and not SP.Cleared(c) then
            local dc, far = Yards(player, c), 0
            for _, s in ipairs(c.spots) do far = math.max(far, Yards(player, s) or 0) end
            if dc and dc > SP.ARRIVE and far > SP.SEE_ALL then
                reach[i], edge = dc, true
                if dmin < near then near = dmin end
            end
        end
        if not edge then reach[i] = dmin end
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
        if not c.place and reach[at] and reach[at] <= (c.thing and SP.THING_YD or SP.ARRIVE) and not SP.Cleared(c) and (reach[at] <= SP.ONLY_YD or not OnlyThere(st, at))
            and OnFloor(c, pwx, pwy) then
            Clear(c)
            SP.skipped[c.id], SP.left[c.id] = nil, nil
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
        -- (never smaller than ARRIVE: the arrow says you are there up to 15 yd off, and stood still at a 10 yd circle)
        local r = math.max(Num(t.r) and t.r or ns.Format.DEFAULT_RADIUS, SP.ARRIVE)
        if OwnPlaceFirst(st, t, sd, now) then return nil end
        local li, la = Resume(st, player)
        if not ((sd and sd <= r) or near <= SP.ACTIVE or li) then return nil end
        if SP.inCombat then return nil end   -- no new target in combat
        st.out, st.offGy, st.away, st.awayD, st.awayI = 0, nil, 0, nil, nil
        SP.lead = nil
        SP.stats.picks = SP.stats.picks + 1
        if li then
            -- (the user, 2026-12-13: "Keep leading to the camp") led out before a /reload, a login or a corpse run: the
            -- same camp leads again while it is open, the plan goes on from it
            SP.stats.resumed = (SP.stats.resumed or 0) + 1
            Plan(st, player)
            if Open(st.spots[li], DoneMobs(t)) and st.group[1] ~= li then
                for k = #st.group, 1, -1 do if st.group[k] == li then table.remove(st.group, k) end end
                table.insert(st.group, 1, li)
                while #st.group > SP.CAP_THIN do table.remove(st.group) end
                st.cur = nil   -- (the plan's own pick is not "left": it was never led to)
                Aimed(st, li)
                st.waiting = false
            end
            if st.waiting and not st.cur then return nil end
            st.awayI, st.away = st.cur, st.cur == li and la or 0
            SetActive(st, true)
            return Info(st, map, x, y)
        end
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
    -- (2026-12-13, stuck rows 198 / 211-215: Feralas fer-obj-2970, every camp more than OUT from the step's circle -
    -- the hunt led out of the circle, stopped 2 reads later, the plain arrow pointed back in, the hunt started again:
    -- the arrow flipped twice a second and the player stood on the circle's edge for ever) the off rule overlaps the on
    -- rule now: off only when far from every spot AND more than OUT past the step's radius AND not walking the hunt's
    -- way (the way to the target camp got shorter since the last read). The same holds for a leg between two camps more
    -- than 2 x OUT apart.
    -- (2026-12-13, round b13-198 MUST FIX 1: a 0.5 s stop half way to a far camp - loot, a herb, mounting, a fight, the
    -- rez spot - counted as "not following" and turned the hunt off: the arrow pointed back at the circle) the user:
    -- "150 yd farther (Recommended, player's pick)": off only once you are Hunt.LETGO_YD farther from the target camp
    -- than the closest you got, counting only reads where you moved (never standing, a fight, Hunt.CALM_S after it,
    -- dead / a ghost) and not walking the arrow's own way (its yards got shorter)
    local sd0 = st.spot and Yards(player, st.spot)
    local nearStep = sd0 and sd0 <= (Num(t.r) and t.r or ns.Format.DEFAULT_RADIUS) + SP.OUT
    local cd = st.cur and Yards(player, st.spots[st.cur]) or nil
    local gy = Num(st.goalYd) and st.goalYd or nil
    local following = (gy and st.offGy and gy < st.offGy - SP.FOLLOW_YD) or false
    st.offGy = gy
    if st.awayI ~= st.cur then st.awayI, st.away, st.awayD = st.cur, 0, nil end   -- a new target camp: counted from here
    local H = ns.Hunt
    local awayYd = 0
    if H and H.Away then awayYd = H.Away(st, cd, H.Counts(st, moved, dt, SP.inCombat, now), following) end
    if near > SP.OUT and not nearStep and awayYd >= ((H and H.LETGO_YD) or 150) then
        st.out = st.out + 1
        if st.out >= SP.OUT_POLLS then
            SetActive(st, false)
            SP.lead = nil   -- (you left on purpose: nothing to keep leading to)
            SP.stats.letGo = (SP.stats.letGo or 0) + 1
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
            local dn, dk = nc and WalkYards(player, nc), WalkYards(player, cur)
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
            if i ~= cur and reach[i] and Open(c, done) and not Recent(c) and not WasLeft(c) and (not bd or reach[i] < bd) then
                best, bd = i, reach[i]
            end
        end
        -- (2026-12-12) only when you walk away from the target and towards that camp: passing near a camp while you
        -- follow the arrow is no switch (the switch left the target out, and the next pick looked "far back")
        -- (2026-12-21: walking where the arrow points is never a switch, also while its way starts off away from the
        -- camp - round a house, out of a cave: 70 camps left half way in 364 walks)
        local away = not trying and st.lastDc and dc > st.lastDc + 0.05 and st.lastBest == best and st.lastBd and bd < st.lastBd - 0.05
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
        -- (2026-12-21) measured along one way only: a longer way than the one before (round enemies, out of a cave), or
        -- the straight yards while the way was still being looked for, could not be beaten in STUCK_S: 240 camps given
        -- up in 364 walks, most over 45 yd off and well on the way. A new way = its own yards; the clocks go on
        if st.finding then trying = false end
        if st.wayNow ~= st.bestWay then
            -- (a new way begun again and again in one place: something there holds you, its yards are no progress)
            local w = st.wayAt
            local same = w and sqrt((pwx - w.wx) ^ 2 + (pwy - w.wy) ^ 2) <= SP.HELD_YD
            st.wayAt = same and w or { wx = pwx, wy = pwy, n = 0 }
            st.wayAt.n = st.wayAt.n + 1
            st.bestWay, st.best = st.wayNow, nil
            if Num(st.goalYd) then st.first = math.max(st.first or 0, st.goalYd) end
        end
        if trying then
            st.walkS = (st.walkS or 0) + dt
            st.sinceBest = (st.sinceBest or 0) + dt
        end
        local prog = Num(st.goalYd) and st.goalYd or dc
        if not st.best then
            st.best = prog
            st.first = st.first or prog
        elseif prog < st.best - SP.STUCK_GAIN then
            st.best = prog
            local w = st.wayAt
            if not w or w.n < SP.HELD_N or sqrt((pwx - w.wx) ^ 2 + (pwy - w.wy) ^ 2) > SP.HELD_YD then st.sinceBest = 0 end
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

-- Yards to the nearest of the step's places and that place's own key, or nil (no places known, or not read now).
function SP.Nearest(t)
    local camps = t and SP.For(t)
    local map, x, y = ns.Geo.Player()
    if not (camps and map) then return nil end
    local player = { map = map, x = x, y = y }
    local best, key
    for _, c in ipairs(camps) do
        for _, s in ipairs(c.spots) do
            local d = Yards(player, s)
            if d and (not best or d < best) then best, key = d, s.map .. ":" .. s.x .. ":" .. s.y end
        end
    end
    return best, key
end

-- "Next spot" (Engine\Stuck.lua, the player's click): is there another place to go to now?
function SP.CanNext(t)
    local st = SP.state
    if not (SP.Active(t) and st.cur and not st.waiting and not SP.inCombat) then return false end
    local done = DoneMobs(st.target)
    for i, c in ipairs(st.spots) do if i ~= st.cur and Open(c, done) then return true end end
    return false
end

-- ... on to it: the one led to now stays out for SKIP_KEEP s.
function SP.Next(t)
    if not SP.CanNext(t) then return false end
    local map, x, y = ns.Geo.Player()
    if not map then return false end
    Skip(SP.state, SP.state.cur, { map = map, x = x, y = y }, "player")
    ns.Arrow.Update()
    return true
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
    if not (same and (A.source == nil or A.source == "step")) then SP.Reset(true) return end
    -- (2026-12-19) the same step read again (a new frozen copy): the hunt follows the arrow's copy at once, not at the
    -- next poll (the old arrow's re-plan used to poll again right away)
    st.target = A.target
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
