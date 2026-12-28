-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Way in: a goal inside a house, on another floor or in a cave is led to through its door and stairs, one point after
-- the other, then to the goal itself. Being over or under the goal is not being there: the goal counts only after its
-- stairs. Coming from a goal inside, it leads back the same way: down or up the stairs, then on or out of the door.
-- The game tells addons no height, so the floor you are on is known from the points you passed. The ways are in
-- Data\WaysIn.lua. A way you walked to the goal yourself (GGA\Paths.lua) goes first. Where no way is known, a step
-- whose text names a floor only says so on the arrow (TextFloor). Display only: the player's own position and "am I
-- indoors"; nothing moves for you.
--   ns.WayIn.Add(map, "places", "ways")   places = "@x,y @x,y", or "id@x,y" for one step only (x, y in 1/10000 of the map)
--       ways = "x,y,h x,y,h ... H|...": the door first, h = yards above (+) or below (-) the ground outside, H = the
--       same for the step's place, "|" between ways through other doors. "x,y,hL" = a lift takes you to this point,
--       "O" before the first point = a wide way in the open (streets, a road): near its line is on it,
--       "F" too = only from here: for who already stands near its first point (landed on a tower)
--   ns.WayIn.Aim(t, map, x, y, source) -> point, info | nil   (nil = no way known, or all of it passed)
--   ns.WayIn.Ahead(t) -> the points still ahead, without the goal | nil      .RouteKey(t) -> key, index | nil
--   ns.WayIn.Direct(t) -> true from the door on: the arrow then keeps to these points, not to ways walked before
--   ns.WayIn.OtherFloor(t) -> true while stairs are still ahead: standing over or under the goal is not being there
local _, ns = ...
local W = {
    DOOR = 5,       -- yards: at the door ...
    DOOR_IN = 15,   -- ... and when you are already inside
    REACH = 3.5,    -- yards: at a point inside; from PAST yards on it also counts once you walk away from it again
    PAST = 5.7,     -- (the points lie up to 4 yards off)
    STAIR = 0.9,    -- a stair counts as walked after this part of its height or length
    FLOOR = 3,      -- yards up or down that make another floor
    OPEN = 15,      -- yards beside a way in the open that are still on it, and OPEN_REACH = at one of its points
    OPEN_REACH = 8,
    BESIDE = 6,     -- yards beside the line to the next point on the same floor: past this point
    INSIDE = 5,     -- yards from the way inside: you came in by another door
    LOST = 20,      -- yards from the way: led anew
    SWITCH = 8,     -- yards another door must be nearer
    HOUSE = 25,     -- yards between two goals that may be in one room
    SAME = 0.0004,  -- of the map: the same place
    CITY = 40,      -- yards from the door, already inside a place with a lift: led on from there ("F": no farther than this)
    OWN_EVERY = 3,  -- seconds between two looks for a way you walked yourself
    ids = {}, places = {}, state = nil, last = nil,
}
ns.WayIn = W

local sqrt, abs, max, min = math.sqrt, math.abs, math.max, math.min

local function Dist(ax, ay, bx, by) return sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) end
-- yards from a point to the line a - b, and how far along it (0 to 1)
local function Beside(x, y, a, b)
    local dx, dy = b.wx - a.wx, b.wy - a.wy
    local len = dx * dx + dy * dy
    local u = len > 0 and max(0, min(1, ((x - a.wx) * dx + (y - a.wy) * dy) / len)) or 0
    return Dist(x, y, a.wx + u * dx, a.wy + u * dy), u
end

function W.Add(map, ids, text)
    local entry = { map = map, text = text }
    for id, x, y in ids:gmatch("(%S*)@(%d+),(%d+)") do
        local place = { way = entry, x = tonumber(x) / 10000, y = tonumber(y) / 10000 }
        if id ~= "" then
            W.ids[id] = place
        else
            local list = W.places[map] or {}
            W.places[map] = list
            list[#list + 1] = place
        end
    end
end

-- What is known for a step: its own entry, else the one for its place.
local function Known(t)
    if not t then return nil end
    if t.id and W.ids[t.id] then return W.ids[t.id] end
    if not (t.x and t.y) then return nil end
    for _, p in ipairs(W.places[t.map] or {}) do
        if abs(p.x - t.x) <= W.SAME and abs(p.y - t.y) <= W.SAME then return p end
    end
    return nil
end

local function Point(map, x, y, h)
    local c, wx, wy = ns.Geo.World(map, x, y)
    if not c then return nil end
    return { map = map, x = x, y = y, h = h, wc = c, wx = wx, wy = wy }
end

-- The ways to a step: { { door, point, ..., the goal; len = yards } ... }, or nil. The game may have no world position
-- ready right after login; then it is asked again.
local function Ways(t)
    local place = Known(t)
    local entry = place and place.way
    -- (a step can be led to another place than its own, such as a nearer trainer: no way in is known there)
    if not entry or t.map ~= entry.map or abs(t.x - place.x) > 0.001 or abs(t.y - place.y) > 0.001 then return nil end
    local goal = Point(t.map, t.x, t.y, 0)
    if not goal then return nil end
    local list = {}
    for text in entry.text:gmatch("[^|]+") do
        local way = { len = 0, open = text:find("^%s*O") ~= nil, from = text:find("^%s*O?F") ~= nil }
        for x, y, h, lift in text:gmatch("(%d+),(%d+),(%-?%d+)(L?)") do
            local p = Point(entry.map, x / 10000, y / 10000, tonumber(h))
            if not p then return nil end
            if lift == "L" then p.lift, way.lift = true, true end
            way[#way + 1] = p
        end
        local last = Point(t.map, t.x, t.y, tonumber(text:match("(%-?%d+)$")))
        last.goal = true
        way[#way + 1] = last
        way[1].door = true
        way[1].floor = 0
        for k = 2, #way do
            way[k].floor = way[k - 1].floor + (abs(way[k].h - way[k - 1].h) >= W.FLOOR and 1 or 0)
        end
        for k = 2, #way do way.len = way.len + Dist(way[k - 1].wx, way[k - 1].wy, way[k].wx, way[k].wy) end
        list[#list + 1] = way
    end
    return list
end

local function SameFloor(a, b) return abs(a.h - b.h) < W.FLOOR end

-- The way with the shortest walk from here: to its door, then inside.
local function Pick(st, wx, wy)
    local best, yards
    for _, way in ipairs(st.ways) do
        local door = Dist(wx, wy, way[1].wx, way[1].wy)
        local d = door + way.len
        if way == st.way then d = d - W.SWITCH end
        if (not way.from or door <= W.CITY) and (not yards or d < yards) then best, yards = way, d end
    end
    if best ~= st.way then st.way, st.i, st.near = best, 1, nil end
end

-- The nearest piece of the way to here: yards, the point it leads to. ground = only pieces on the floor of the door,
-- i = only pieces on the same side of the lift as this one: the city lies right under the ruins.
local function Nearest(way, wx, wy, ground, i)
    local best, at
    local first, last = 2, #way
    if i and way.lift then
        for k = 2, #way do
            if way[k].lift and k < i then first = k + 1 elseif way[k].lift and k > i then last = min(last, k - 1) end
        end
    end
    for k = first, last do
        if not ground or SameFloor(way[k - 1], way[1]) and SameFloor(way[k], way[1]) then
            local d = Beside(wx, wy, way[k - 1], way[k])
            if not best or d < best then best, at = d, k end
        end
    end
    return best, at
end

-- In a city under the ground (a way with a lift) without having come down its way: you flew in, or logged in there. Then
-- it goes on from the nearest piece of the way below, never back up to the door.
local function InCity(st, map, wx, wy, indoors)
    local way = st.way
    if not (way and way.lift and not way.back and st.i == 1 and indoors == true and map == st.map) then return end
    if Dist(wx, wy, way[1].wx, way[1].wy) <= W.CITY then return end
    local _, at = Nearest(way, wx, wy, nil, #way)
    st.i, st.near = at or 1, nil
end

-- ------------------------------------------------------------------ out of the last goal's house
-- The way back from the point last passed, up to where it meets the new way (then the new way goes on from there), or
-- out of the door. nil = nothing to lead out of.
local function Back(st, t, indoors)
    local last = W.last
    if not last then return nil end
    local way, i = last.way, last.i - 1
    if i < 1 or indoors == false and SameFloor(way[i], way[1]) then return nil end
    if Nearest(way, st.wx, st.wy) > W.LOST then return nil end
    local here, goal = way[#way], Point(t.map, t.x, t.y, 0)
    if not goal or goal.wc ~= here.wc then return nil end
    -- (no way is known to a goal in the same city: straight there, not up and out of the city)
    if not st.ways and way.lift and t.map == way[1].map then return nil end
    if not st.ways and Dist(goal.wx, goal.wy, here.wx, here.wy) < W.HOUSE then return nil end
    local back = { back = true, len = 0, old = way, from = i, lift = way.lift, open = way.open }
    for k = i, 1, -1 do
        local p = way[k]
        for _, new in ipairs(st.ways or {}) do
            for j = #new, 1, -1 do
                if SameFloor(p, new[j]) and Dist(p.wx, p.wy, new[j].wx, new[j].wy) < 3 then
                    -- (heights are counted from a way's own door, and two doors can differ a little)
                    for m = 1, #back do back[m].h = back[m].h + new[j].h - p.h end
                    back.joined, back.new, back.at = #back, new, j
                    for m = j, #new do back[#back + 1] = new[m] end
                    return back
                end
            end
        end
        back[#back + 1] = { map = p.map, x = p.x, y = p.y, h = p.h, wc = p.wc, wx = p.wx, wy = p.wy, floor = p.floor,
            out = p.door, lift = k < i and way[k + 1].lift or nil }
    end
    return back
end

local function State(t, map, wx, wy, indoors)
    local st = W.state
    if st and st.id == t.id and st.x == t.x and st.y == t.y and st.map == t.map then return st end
    st = { id = t.id, map = t.map, x = t.x, y = t.y, ways = Ways(t), i = 1, wx = wx, wy = wy }
    W.state = st
    local back = Back(st, t, indoors)
    if back then
        st.way = back
    elseif st.ways then
        Pick(st, wx, wy)
        InCity(st, map, wx, wy, indoors)
    end
    return st
end

-- ------------------------------------------------------------------ along the way
local function Passed(st, wx, wy, indoors)
    local way, i = st.way, st.i
    local p, on = way[i], way[i + 1]
    local d = Dist(wx, wy, p.wx, p.wy)
    if p.door and not way.back then
        if d <= W.DOOR then return i + 1 end
        if way.open then
            local beside, at = Nearest(way, wx, wy, true)
            if beside and beside <= W.OPEN then return at end
        end
        if indoors == true then
            if d <= W.DOOR_IN then return i + 1 end
            local beside, at = Nearest(way, wx, wy, true)
            if beside and beside <= W.INSIDE then return at end
        end
        return nil
    end
    if p.out and (indoors == false or d <= W.REACH) then return i + 1 end
    -- up or down stairs: near the point on the map can still be over or under it, until you walked as far as they are high
    local from = way[i - 1]
    local stair = from ~= nil and not SameFloor(p, from)
    local walked, leg = st.walked or 0, from and Dist(p.wx, p.wy, from.wx, from.wy) or 0
    if stair and p.lift then
        -- a lift: its other landing lies behind the shaft, so being there (or past it) means you rode it
        if d <= W.REACH then return i + 1 end
        st.near = min(st.near or d, d)
        if st.near <= W.PAST and d > st.near + 1 and Dist(wx, wy, from.wx, from.wy) > leg + 1 then return i + 1 end
        return nil
    end
    if stair then
        -- (the point before counted as passed a little early: what was left to walk from there)
        st.leg = st.leg or d
        local up = abs(p.h - from.h)
        if walked < W.STAIR * (leg < W.DOOR and up or max(min(up, st.leg), up / 2)) then return nil end
    end
    if d <= (way.open and not stair and W.OPEN_REACH or W.REACH) then return i + 1 end
    if p.goal then return nil end
    st.near = min(st.near or d, d)
    if st.near <= W.PAST and d > st.near + 1 and (not stair or walked > abs(p.h - from.h) + leg + W.REACH) then
        return i + 1
    end
    -- on the same floor the bends needn't be walked out: beside the line behind this point, or at a later point
    if on and SameFloor(p, on) then
        local beside, u = Beside(wx, wy, p, on)
        if beside <= (way.open and W.OPEN or W.BESIDE) and u > 0.1 and (way.open or d <= 12) then return i + 1 end
    end
    return nil
end

local function Walk(st, map, wx, wy, indoors)
    if not st.way then return end
    if not st.way.back and st.i == 1 then Pick(st, wx, wy) end
    st.walked = (st.walked or 0) + min(Dist(wx, wy, st.wx, st.wy), 10)
    st.wx, st.wy = wx, wy
    for _ = 1, #st.way do
        if not st.way[st.i] then break end
        local to = Passed(st, wx, wy, indoors)
        if not to then break end
        st.i, st.near, st.walked, st.leg = to, nil, 0, nil
    end
    local way = st.way
    if way.joined and st.i > way.joined + 1 then   -- on the new goal's own way now
        st.i = way.at + st.i - way.joined - 1
        way = way.new
        st.way = way
    elseif way.back then
        W.last = { id = st.id, way = way.old, i = max(min(way.from - st.i + 3, way.from + 1), 1) }
        -- out in the open, or all of the way back walked: from here on it is the new goal's own way
        local at = way[min(st.i, #way)]
        if not way[st.i] and not way.joined or indoors == false and SameFloor(at, { h = 0 }) and not way.joined then
            W.last, st.way, st.i, st.near = nil, nil, 1, nil
            if st.ways then
                Pick(st, wx, wy)
                return Walk(st, map, wx, wy, indoors)
            end
            return
        end
    end
    if st.i > 1 then
        -- far off the way: from the nearest piece on when inside, from the door on when outside
        local best, at = Nearest(way, wx, wy, nil, st.i)
        if best and best > W.LOST * (way.open and 2 or 1) then
            local above = false
            for k = st.i, #way do above = above or way[k].lift and not way.back end
            st.way, st.i, st.near = nil, 1, nil
            if st.ways then
                Pick(st, wx, wy)
                if not above then InCity(st, map, wx, wy, indoors) end
            end
            W.last = nil
            return
        elseif best and way[st.i] and indoors == true then
            local here = Beside(wx, wy, way[st.i - 1], way[st.i])
            if here > W.LOST then st.i, st.near = at, nil end
        end
        if not way.back then W.last = { id = st.id, way = way, i = min(st.i, #way + 1) } end
    end
end

local function Hint(way, i)
    local L, p, from = ns.L, way[i], way[i - 1]
    local up = from and p.h - from.h or 0
    if from and p.lift then return up > 0 and L.VIA_LIFT_UP_HERE or L.VIA_LIFT_DOWN_HERE end
    if up >= W.FLOOR then return L.VIA_WALK_UPSTAIRS elseif up <= -W.FLOOR then return L.VIA_WALK_DOWNSTAIRS end
    if p.door and way.open then return nil elseif p.door then return L.VIA_KIND_DOOR elseif p.out then return L.VIA_OUT_DOOR end
    -- the next stairs on this floor, when they are near
    for k = i + 1, #way do
        local rise = way[k].h - way[k - 1].h
        if abs(rise) >= W.FLOOR then return way[k].lift and L.VIA_KIND_LIFT or L.VIA_KIND_STAIRS end
    end
    return nil
end

-- True when you walked a way from here to the goal yourself: then the arrow follows that one, not ours. Only decided
-- outside; once on the way in or back out, that way is finished first.
local own = {}
local function Own(st, t)
    if st.way.back or st.i > 1 then return false end
    local now = ns.Compat.Now()
    if not st.ownAt or now - st.ownAt >= W.OWN_EVERY then
        own.map, own.x, own.y = t.map, t.x * 100, t.y * 100
        st.ownAt, st.own = now, GGA.WayTo ~= nil and GGA:WayTo(own) ~= nil
    end
    return st.own
end

function W.Aim(t, map, x, y, source)
    if source ~= nil and source ~= "step" then return nil end
    local c, wx, wy = ns.Geo.World(map, x, y)
    if not (t and t.id and c) then return nil end
    if not Known(t) and not W.last and not (W.state and W.state.id == t.id) then
        W.state = nil
        return nil
    end
    local indoors = ns.Compat.Indoors and ns.Compat.Indoors()
    local st = State(t, map, wx, wy, indoors)
    if not st.way or st.way[1].wc ~= c then return nil end
    if Own(st, t) then return nil end
    Walk(st, map, wx, wy, indoors)
    local way = st.way
    local p = way and way[st.i]
    if not p then return nil end
    -- the goal on the same floor as the point before it needs no leading; over or under it does, until you are there
    if p.goal and (st.i == 1 or SameFloor(p, way[st.i - 1])) then return nil end
    return p, { via = true, wayIn = true, point = p, hint = Hint(way, st.i), index = st.i, n = #way }
end

function W.Ahead(t)
    local st = W.state
    local way = st and t and st.id == t.id and not st.own and st.way
    if not way then return nil end
    local out = {}
    for k = st.i, #way do
        if not way[k].goal then out[#out + 1] = way[k] end
    end
    return #out > 0 and out or nil
end

function W.Direct(t)
    local st = W.state
    return st ~= nil and t ~= nil and st.id == t.id and st.way ~= nil and (st.i > 1 or st.way.back == true)
end

function W.OtherFloor(t)
    local st = W.state
    local way = st and t and st.id == t.id and not st.own and st.way
    if not way or not way[#way].goal then return false end
    for k = max(st.i, 2), #way do
        if not SameFloor(way[k], way[k - 1]) then return true end
    end
    return false
end

-- What the step's own text says about its floor: 1 = upstairs, -1 = downstairs, nil = nothing, or its way is known.
function W.TextFloor(t)
    if not t or type(t.text) ~= "string" or Known(t) then return nil end
    local text = t.text:lower()
    if text:find("cellar", 1, true) or text:find("basement", 1, true) or text:find("downstairs", 1, true) then
        return -1
    end
    if text:find("upstairs", 1, true) or text:find("top floor", 1, true) then return 1 end
    return nil
end

function W.RouteKey(t)
    local st = W.state
    if st and t and st.id == t.id and st.way and not st.own then return st.way, st.i end
    return nil
end
