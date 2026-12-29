-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Way in: a goal inside a house, on another floor or in a cave is led to through its door and stairs, along one line
-- from outside the door to the goal. The guide keeps your place on that line and the arrow points a few yards ahead of
-- it, so it turns with the way instead of jumping from point to point. Being over or under the goal is not being there:
-- the game tells addons no height, so another floor counts only after you walked as far as its stairs are long. When you
-- leave the house, the arrow leads to the door again. From a goal inside to the next one it leads back along the line.
-- The ways are in Data\WaysIn.lua. A way you walked to the goal yourself (GGA\Paths.lua) goes first. Where no way is
-- known, a step whose text names a floor only says so on the arrow (TextFloor). Display only: the player's own position
-- and "am I indoors"; nothing moves for you.
--   ns.WayIn.Add(map, "places", "ways")   places = "@x,y @x,y", or "id@x,y" for one step only (x, y in 1/10000 of the map)
--       ways = "x,y,h x,y,h ... H|...": from outside the door on, h = yards above (+) or below (-) the first point, H =
--       the same for the step's place, "|" between ways through other doors. "x,y,hL" = a lift takes you to this point,
--       "x,y,hP" = a portal does,
--       "x,y,ho" = open to the sky there, but still on the way in,
--       "O" before the first point = a wide way in the open (streets, a road): near its line is on it,
--       "F" too = only from here: for who already stands near its first point (landed on a tower),
--       "?" = the stairs are not known well enough to point at: the arrow leads to the door, words say the rest
--       "!" = this door is known exactly: the first two points lead straight through it. Without it the points are
--       squares of 8 yards next to the door, and the arrow says "look for the way in", until you walked through it once
--       (Engine\Doors.lua). "^" = the same for its stairs
--   ns.WayIn.Learned() after a new door is known
--   ns.WayIn.Aim(t, map, x, y, source) -> point, info | nil   (nil = no way known, or straight to the goal from here)
--       info.straight = before the front of a door known exactly: nothing to go round any more
--   ns.WayIn.Ahead(t) -> the points still ahead, without the goal | nil      .RouteKey(t) -> key, index | nil
--   ns.WayIn.Direct(t) -> true from the door on: the arrow then keeps to this line, not to ways walked before
--   ns.WayIn.Walked(place, yards, open) -> true when a way you walked yourself ends that near to the place
--   ns.WayIn.OtherFloor(t) -> true while stairs are still ahead: standing over or under the goal is not being there
local _, ns = ...
local W = {
    DOOR = 4,       -- yards from the first point: on the way
    BESIDE = 2.5,   -- yards beside the line through the door: went through it a little to the side
    INSIDE = 9,     -- yards from the way inside: you came in by another door
    OPEN = 15,      -- yards beside a way in the open that are still on it
    MIND = 8,       -- yards further from the way before the arrow goes back to the door
    LEFT = 2,       -- readings in a row outdoors, after being indoors on this way: you left the house
    CORNER = 8,     -- seconds the arrow leads back to the corner before, after you ran against something
    BACK = -0.3,    -- the way turns back by more than about 110 degrees
    TIP = 3.5,      -- yards from such a turn: you are there
    TIP_NEAR = 6, TIP_WAIT = 4,   -- (or that near for so many seconds: the points lie up to 4 yards off)
    SLOPE = 0.25,   -- yards up or down per yard: stairs
    FLOOR = 3,      -- yards up or down that make another floor
    STAIRS_SIDE = 3,    -- yards beside stairs known exactly: no closer means not on them, but over or under them
    EARLY = 4,      -- yards of stairs you may be further than you walked (the points lie up to 4 yards off)
    LEAP = 3,       -- yards a far piece of the way must be nearer than the piece where you were
    THERE = 5,      -- yards of way left: at the goal
    AWAY = 150,     -- yards from the way inside, while another one leads on
    LOST = 20,      -- yards from the way: led anew
    AHEAD = 14, AHEAD_MIN = 5,  -- yards along the way the arrow points ahead
    AHEAD_STAIRS = 3, AHEAD_BESIDE = 2,   -- (close on stairs, and when you are beside the way)
    BULGE = 1.5,    -- yards the way may bend beside the straight line to there
    BULGE_EXACT = 0.8,  -- (the same on a way known exactly)
    STRAIGHT = 14,  -- yards from a door known exactly, before its front: straight to it
    CUT = 2.5,      -- yards a corner of the line is rounded
    CUT_EXACT = 0.8,    -- (the same on a way known exactly: its corners are door posts)
    SWITCH = 8,     -- yards another door must be nearer
    INNER = 6,      -- yards from a real door: a square there is the door's own
    POSTS = 3,      -- yards into the house from there
    BEHIND = 8,     -- yards of the way into the house that an arrow beside the door points at
    BEFORE = 6,     -- yards of open ground before a door, to come to it from the front
    LOOK = 12,      -- yards from a door not known exactly: from here on the arrow points into the house
    HOUSE = 25,     -- yards between two goals that may be in one room
    SAME = 0.0004,  -- of the map: the same place
    FROM = 3,       -- a yard to the first point of an "F" way counts as so many
    FAR = 130,      -- yards to the first point of an "F" way: farther ones are left out for now
    OTHER = 8,      -- yards beside a way in the open: when another one starts where you are, it goes on along that one
    CITY = 40,      -- yards from the door, already inside a place with a lift: led on from there ("F": no farther than this)
    OWN_EVERY = 3,  -- seconds between two looks for a way you walked yourself
    REACHED = 12,   -- yards from someone you talk to
    OWN_LONGER = 1.3,   -- such a way is at most so many times as long as ours (and a little)
    OWN_END = 5,    -- yards from the goal: such a way ends there, not at the other side of its wall
    ids = {}, places = {}, state = nil, last = nil,
}
ns.WayIn = W

local sqrt, abs, max, min, floor, huge = math.sqrt, math.abs, math.max, math.min, math.floor, math.huge

local function Dist(ax, ay, bx, by) return sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) end
-- yards from a point to the line a - b, and how far along it (0 to 1, from u0 to u1 only)
local function Beside(x, y, a, b, u0, u1)
    local dx, dy = b.wx - a.wx, b.wy - a.wy
    local len = dx * dx + dy * dy
    local u = len > 0 and ((x - a.wx) * dx + (y - a.wy) * dy) / len or 0
    u = max(u0 or 0, min(u1 or 1, u))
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
    -- (the nearest one: two people can stand over each other, one of them upstairs)
    local best, off
    for _, p in ipairs(W.places[t.map] or {}) do
        local dx, dy = abs(p.x - t.x), abs(p.y - t.y)
        if dx <= W.SAME and dy <= W.SAME and (not off or dx + dy < off) then best, off = p, dx + dy end
    end
    return best
end

local function Point(map, x, y, h)
    local c, wx, wy = ns.Geo.World(map, x, y)
    if not c then return nil end
    return { map = map, x = x, y = y, h = h, wc = c, wx = wx, wy = wy }
end

-- ------------------------------------------------------------------ the line
local function Between(a, b, u)
    return { map = a.map, x = a.x + (b.x - a.x) * u, y = a.y + (b.y - a.y) * u, h = a.h + (b.h - a.h) * u, wc = a.wc,
        wx = a.wx + (b.wx - a.wx) * u, wy = a.wy + (b.wy - a.wy) * u }
end

-- Where stairs turn back on themselves: the arrow and your place on the way go on only from there.
local function Tips(list)
    for k, p in ipairs(list) do
        local a, b = list[k - 1], list[k + 1]
        p.tip = nil
        if a and b and not p.lift and not b.lift then
            local la, lb = Dist(a.wx, a.wy, p.wx, p.wy), Dist(p.wx, p.wy, b.wx, b.wy)
            local turn = (p.wx - a.wx) * (b.wx - p.wx) + (p.wy - a.wy) * (b.wy - p.wy)
            local steep = abs(p.h - a.h) > W.SLOPE * la or abs(b.h - p.h) > W.SLOPE * lb
            if steep and turn < W.BACK * la * lb then p.tip = true end
        end
    end
end

-- (every line has its own points: two lines can lead through the same ones)
local function Copy(p)
    local q = Between(p, p, 0)
    q.lift, q.tip, q.sky = p.lift, p.tip, p.sky
    return q
end

-- Corners rounded, never by more than CUT yards. The ends, the landings of a lift and the turns of stairs stay.
local function Rounded(list, cut)
    local out = {}
    for k, p in ipairs(list) do
        local a, b = list[k - 1], list[k + 1]
        if not a or not b or p.lift or p.tip or b.lift or a.map ~= p.map or b.map ~= p.map then
            out[#out + 1] = Copy(p)
        else
            local la, lb = Dist(a.wx, a.wy, p.wx, p.wy), Dist(p.wx, p.wy, b.wx, b.wy)
            if la > 0.5 and lb > 0.5 then
                out[#out + 1] = Between(p, a, min(0.25, cut / la))
                out[#out + 1] = Between(p, b, min(0.25, cut / lb))
                out[#out].sky, out[#out - 1].sky = p.sky, p.sky
            else
                out[#out + 1] = Copy(p)
            end
        end
    end
    return out
end

-- s = yards from the start for each point; steep = the piece up to this point is stairs (or a lift)
local function Measured(line)
    line[1].s, line[1].steep = 0, false
    for k = 2, #line do
        local a, p = line[k - 1], line[k]
        local len = Dist(a.wx, a.wy, p.wx, p.wy)
        p.s = a.s + len
        p.steep = p.lift or abs(p.h - a.h) > W.SLOPE * len + 0.01
    end
    line.len = line[#line].s
    return line
end

-- A way back that goes on along another one can run on past the turn-off and return: that piece is left out.
local function Pruned(list)
    local k = 2
    while list[k + 1] do
        local a, p, b = list[k - 1], list[k], list[k + 1]
        local la, lb = Dist(a.wx, a.wy, p.wx, p.wy), Dist(p.wx, p.wy, b.wx, b.wy)
        local turn = (p.wx - a.wx) * (b.wx - p.wx) + (p.wy - a.wy) * (b.wy - p.wy)
        local flat = abs(p.h - a.h) <= W.SLOPE * la + 0.5 and abs(b.h - p.h) <= W.SLOPE * lb + 0.5
        if flat and not p.lift and not b.lift and (la < 0.1 or lb < 0.1 or turn < -0.8 * la * lb) then
            table.remove(list, k)
            k = max(2, k - 1)
        else
            k = k + 1
        end
    end
    return list
end

-- A door you walked through yourself goes in place of the squares next to it. True when there is one.
local function RealDoor(points, sure)
    local a, b = points[1], points[2]
    local door = b and ns.Doors.Near(a.wc, a.wx, a.wy, b.wx, b.wy)
    local p0, p1 = door and Point(a.map, 0, 0, 0), door and Point(a.map, 1, 1, 0)
    if not (p0 and p1) then return false end
    -- (a door known exactly stays, unless yours is clearly another place)
    if sure then
        local off = Beside((door[3] + door[5]) / 2, (door[4] + door[6]) / 2, a, b)
        if off <= W.BESIDE then return false end
    end
    local function At2(wx, wy, h)
        return { map = a.map, x = (wy - p0.wy) / (p1.wy - p0.wy), y = (wx - p0.wx) / (p1.wx - p0.wx), h = h, wc = a.wc, wx = wx, wy = wy }
    end
    -- on from the first bend that isn't at the door itself (the last point is the goal: it stays)
    table.remove(points, 1)
    while points[2] and abs(points[1].h - a.h) < W.FLOOR and Dist(points[1].wx, points[1].wy, door[5], door[6]) < W.INNER do
        table.remove(points, 1)
    end
    table.insert(points, 1, At2(door[5], door[6], a.h))
    table.insert(points, 1, At2(door[3], door[4], a.h))
    return true
end

local function Line(points, exact)
    Tips(points)
    local cut = exact and W.CUT_EXACT or W.CUT
    local line = Rounded(Rounded(points, cut), cut)
    line.points = points
    return Measured(line)
end

-- the place s yards along the line, and the number of the point behind it
local function At(line, s)
    if s <= 0 then return line[1], 2 end
    for k = 2, #line do
        local a, p = line[k - 1], line[k]
        if s < p.s then return Between(a, p, (s - a.s) / (p.s - a.s)), k end
    end
    return line[#line], #line
end

local Nearest

-- One way to a step, from its text. nil = the game has no world position ready.
local function OneWay(t, map, text)
    local flags = text:match("^%s*([OF%?!%^]*)")
    local points, lift = {}, false
    for x, y, h, l in text:gmatch("(%d+),(%d+),(%-?%d+)([LPo]?)") do
        local p = Point(map, x / 10000, y / 10000, tonumber(h))
        if not p then return nil end
        if l == "L" or l == "P" then p.lift = l == "P" and "portal" or true lift = p.lift end
        p.sky = l == "o" or nil
        points[#points + 1] = p
    end
    local goal = Point(t.map, t.x, t.y, tonumber(text:match("(%-?%d+)$")))
    if not goal or not points[1] then return nil end
    points[#points + 1] = goal
    local open = flags:find("O") ~= nil
    local real = not open and not flags:find("F") and RealDoor(points, flags:find("!", 1, true))
    local exact = flags:find("!", 1, true) ~= nil
    local line = Line(points, exact)
    line.look = not (open or real or lift or flags:find("!", 1, true) or flags:find("F"))
    if not line.look and not open and not lift and points[2] then
        local _, at = Nearest(line, points[2].wx, points[2].wy, 0, line.len, 0)
        line.door = at
    end
    -- (the squares are too coarse to check such a way: it counts as right)
    if exact then line.exact, line.sure = true, false end
    line.stairs = flags:find("^", 1, true) ~= nil or open or lift
    line.lift, line.goal = lift, true
    line.open, line.from, line.unsure = flags:find("O") ~= nil, flags:find("F") ~= nil, flags:find("?", 1, true) ~= nil
    return line
end

-- The ways to a step, or nil. The game may have no world position ready right after login; then it is asked again.
-- wx, wy = you: "F" ways that start far from there are left out (Thunder Bluff has a hundred), second result = true.
local function Ways(t, wx, wy)
    local place = Known(t)
    local entry = place and place.way
    -- (a step can be led to another place than its own, such as a nearer trainer: no way in is known there)
    if not entry or t.map ~= entry.map or abs(t.x - place.x) > 0.001 or abs(t.y - place.y) > 0.001 then return nil end
    local list, more = {}, false
    for text in entry.text:gmatch("[^|]+") do
        local x, y = text:match("^%s*O?F%D*(%d+),(%d+)")
        local first = x and Point(entry.map, x / 10000, y / 10000, 0)
        if first and Dist(wx, wy, first.wx, first.wy) > W.FAR then
            more = true
        else
            local line = OneWay(t, entry.map, text)
            if not line then return nil end
            list[#list + 1] = line
        end
    end
    return list, more
end

-- ------------------------------------------------------------------ your place on the line
-- The nearest place on the line from s1 to s2: yards, s. near = a place there counts a little more the closer it is to it.
function Nearest(line, wx, wy, s1, s2, near)
    local best, at, cost
    for k = 2, #line do
        local a, p = line[k - 1], line[k]
        if p.s >= s1 and a.s <= s2 and p.s > a.s then
            local len = p.s - a.s
            local d, u = Beside(wx, wy, a, p, max(0, (s1 - a.s) / len), min(1, (s2 - a.s) / len))
            local s = a.s + u * len
            local c = d + (near and 0.05 * abs(s - near) or 0)
            if not cost or c < cost then best, at, cost = d, s, c end
        end
    end
    return best, at
end

-- The part of the line on the floor at s: from, to. On stairs only s itself.
local function Floor(line, s)
    local _, k = At(line, s)
    if line[k].steep then return s, s, true end
    local first, last = k - 1, k
    while first > 1 and not line[first].steep do first = first - 1 end
    while last < #line and not line[last + 1].steep do last = last + 1 end
    return line[first].s, line[last].s, false
end

local function Start(st, s)
    st.s, st.from, st.walked, st.out, st.outs, st.ahead, st.passed = s, s, 0, false, 0, nil, s
end

local function Outside(st)
    st.s, st.out, st.outs, st.indoors, st.ahead, st.missed = 0, true, 0, false, nil, nil
end

-- the next turn of the stairs you have not been at yet: yards along the line, or nil
local function Turn(st, wx, wy)
    for _, p in ipairs(st.line) do
        if p.tip and p.s > st.passed then
            local d = wx and p.s - st.s < 2 * W.AHEAD_MIN and Dist(wx, wy, p.wx, p.wy) or huge
            local now = ns.Compat.Now()
            if wx and d > W.TIP_NEAR then st.tipAt = nil elseif wx and not st.tipAt then st.tipAt = now end
            if d <= W.TIP or st.tipAt and wx and now - st.tipAt >= W.TIP_WAIT then
                -- (not close to it: maybe never up or down there, see TextFloor)
                if d > W.TIP then st.missed = true end
                st.passed, st.tipAt = p.s, nil
            else
                return p.s
            end
        end
    end
    return nil
end

-- where the next stairs begin (s itself when you are on them), or the end of the line
local function StairsAt(line, s)
    for k = 2, #line do
        if line[k].steep and not line[k].lift and line[k].s > s then return max(s, line[k - 1].s) end
    end
    return huge
end

-- One reading further: finds s again after you walked. Returns the yards beside the line.
local function Follow(st, wx, wy)
    local line = st.line
    local reach = st.walked * 1.3 + W.EARLY
    local first, last = Floor(line, st.from)
    first, last = max(0, min(first, st.from) - reach), min(line.len, max(last, st.from) + reach)
    last = min(last, Turn(st, wx, wy) or last)
    -- from where you were first; another piece only when it is clearly nearer
    local step = st.moved * 1.5 + 2
    local d, s = Nearest(line, wx, wy, max(first, st.s - step), min(last, st.s + step), st.s)
    local far, at = Nearest(line, wx, wy, first, last, st.s)
    if not d or far and far < d - W.LEAP then d, s = far, at end
    if not d then return huge end
    if line.exact and d > W.STAIRS_SIDE and s > st.s then s = max(st.s, min(s, StairsAt(line, st.s))) end
    st.s = s
    local _, _, steep = Floor(line, s)
    if not steep then st.from, st.walked = s, 0 end
    return d
end

-- ------------------------------------------------------------------ outside: which door, and are you through it
local function Pick(st, wx, wy)
    local best, yards
    for _, line in ipairs(st.ways or {}) do
        local door = Dist(wx, wy, line[1].wx, line[1].wy)
        -- (in the open there may be a cliff in between: rather one that starts close by, and the one you stand on first of all)
        local d = door * (line.from and W.FROM or 1) + line.len
        if line.from and door <= W.DOOR then d = door - 1e6 end
        if line == st.line then d = d - W.SWITCH end
        if (not line.from or door <= W.CITY) and (not yards or d < yards) then best, yards = line, d end
    end
    if best ~= st.line then st.line, st.ahead = best, nil end
end

-- nothing we know of between you and the line there (round the corner of the house is not at its door)
-- (a line that goes where the squares know no way, such as over steps, counts as right)
local function Sure(line)
    if line.sure == nil then
        line.sure = true
        for k = 2, #line.points do
            local a, p = line.points[k - 1], line.points[k]
            if abs(p.h) >= W.FLOOR or a.wc ~= p.wc then break end
            if not ns.Round.Joins(a.wc, a.wx, a.wy, p.wx, p.wy) then line.sure = false break end
        end
    end
    return line.sure
end
local function Clear(line, s, wx, wy)
    if not Sure(line) then return true end
    for yards = 2, W.AHEAD_MIN, W.AHEAD_MIN - 2 do
        local p = At(line, min(line.len, s + yards))
        if abs(p.h) < 1 and not ns.Round.Free(p.wc, wx, wy, p.wx, p.wy) then return false end
    end
    return true
end

-- With a door known exactly: yards before it (less than 0 = behind its wall) and yards beside its middle, from the point
-- outside. nil = not known exactly.
local function Front(line, wx, wy)
    if not line.door then return nil end
    local a, b = line.points[1], line.points[2]
    local len = Dist(a.wx, a.wy, b.wx, b.wy)
    if len < 1 then return nil end
    local dx, dy = (a.wx - b.wx) / len, (a.wy - b.wy) / len
    return (wx - a.wx) * dx + (wy - a.wy) * dy, abs((wx - a.wx) * dy - (wy - a.wy) * dx)
end

local function Enter(st, wx, wy, indoors)
    local line = st.line
    if not line then return end
    if line.look and indoors ~= true then
        -- (only once you are in: the squares outside may lie beside the door)
        local p = line.points[2]
        if Dist(wx, wy, p.wx, p.wy) <= W.TIP then
            local _, s = Nearest(line, p.wx, p.wy, 0, line.len, 0)
            Start(st, s)
        end
        return
    end
    local front, aside = Front(line, wx, wy)
    if front and front < 1 and aside > 2 and indoors ~= true then return end
    if Dist(wx, wy, line[1].wx, line[1].wy) <= W.DOOR and Clear(line, 0, wx, wy) then return Start(st, 0) end
    local _, last = Floor(line, 0)
    if line.open then
        local d, s = Nearest(line, wx, wy, 0, last)
        if d and d <= (line.from and W.OTHER or W.OPEN) then Start(st, s) end
        return
    end
    if indoors == true then
        for _, other in ipairs(st.ways) do
            local _, to = Floor(other, 0)
            local d, s = Nearest(other, wx, wy, 0, to)
            if d and d <= W.INSIDE then
                st.line = other
                return Start(st, s)
            end
        end
        return
    end
    -- the first piece goes through the door
    local d, s = Nearest(line, wx, wy, 0, min(last, line.points[2] and Dist(line.points[1].wx, line.points[1].wy,
        line.points[2].wx, line.points[2].wy) or 0))
    if d and d <= W.BESIDE and Clear(line, s, wx, wy) then Start(st, s) end
end

-- In a city under the ground (a way with a lift) without having come down its way: you flew in, or logged in there. Then
-- it goes on from the nearest piece of the way below, never back up to the door.
local function InCity(st, map, wx, wy, indoors)
    local line = st.line
    if not (line and line.lift and line.lift ~= "portal" and st.out and indoors == true and map == st.map) then return end
    if Dist(wx, wy, line[1].wx, line[1].wy) <= W.CITY then return end
    local below = 0
    for _, p in ipairs(line) do if p.lift then below = p.s end end
    local _, s = Nearest(line, wx, wy, below, line.len)
    Start(st, s or below)
end

-- ------------------------------------------------------------------ out of the last goal's house
-- The line back from your place on the last way: up to where it meets a new way, then on along that one, or out of the
-- door. nil = nothing to lead out of.
local function Back(st, t, indoors)
    local last = W.last
    if not last then return nil end
    local old, s = last.line, last.s
    if s < 1 or indoors == false and not old.open and abs(At(old, s).h) < W.FLOOR then return nil end
    if Nearest(old, st.wx, st.wy, 0, old.len) > W.LOST then return nil end
    local here, goal = old[#old], Point(t.map, t.x, t.y, 0)
    if not goal or goal.wc ~= here.wc then return nil end
    -- (no way is known to a goal in the same city: straight there, not up and out of the city)
    if not st.ways and old.lift and old.lift ~= "portal" and t.map == old[1].map then return nil end
    if not st.ways and Dist(goal.wx, goal.wy, here.wx, here.wy) < W.HOUSE then return nil end
    local place = At(old, s)
    local back = { Between(place, place, 0) }
    local list = old.points
    -- the old way's own points behind you, the last one first
    local passed = {}
    local yards = 0
    for i, p in ipairs(list) do
        if i > 1 then yards = yards + Dist(list[i - 1].wx, list[i - 1].wy, p.wx, p.wy) end
        passed[i] = yards
    end
    local scale = passed[#list] > 0 and old.len / passed[#list] or 1
    for i = #list, 1, -1 do
        local p = list[i]
        if passed[i] * scale < s - 1 then
            for _, new in ipairs(st.ways or {}) do
                for j = #new.points, 1, -1 do
                    local q = new.points[j]
                    if q.map == p.map and abs(q.h - p.h) < W.FLOOR and Dist(p.wx, p.wy, q.wx, q.wy) < 3 then
                        -- (heights are counted from a way's own door, and two doors can differ a little)
                        for m = 1, #back do back[m].h = back[m].h + q.h - p.h end
                        for m = j, #new.points do back[#back + 1] = new.points[m] end
                        -- (up to the shared point over a lift, or on from it by one: that landing's mark stays its own)
                        if list[i + 1] and list[i + 1].lift and passed[i + 1] * scale < s - 1 then
                            local on = Between(q, q, 0)
                            on.lift = list[i + 1].lift
                            back[#back - (#new.points - j)] = on
                        end
                        local line = Line(Pruned(back), old.exact)
                        line.lift, line.open, line.goal, line.back = old.lift or new.lift, old.open or new.open, true, true
                        line.stairs = old.stairs and new.stairs
                        if old.exact and new.exact then line.exact, line.sure = true, false end
                        return line
                    end
                end
            end
            local q = Between(p, p, 0)
            q.lift = list[i + 1] and passed[i + 1] * scale < s - 1 and list[i + 1].lift or nil
            q.sky = p.sky
            back[#back + 1] = q
        end
    end
    -- (out of a street there is no door to lead back to)
    if not back[2] or old.open and not old.lift then return nil end
    local line = Line(Pruned(back), old.exact)
    line.lift, line.open, line.back, line.exit = old.lift, old.open, true, true
    line.stairs = old.stairs
    if old.exact then line.exact, line.sure = true, false end
    line.real = old.door ~= nil
    return line
end

local function State(t, map, wx, wy, indoors)
    local st = W.state
    if st and st.id == t.id and st.x == t.x and st.y == t.y and st.map == t.map then return st end
    st = { id = t.id, text = t.text, map = t.map, x = t.x, y = t.y, type = t.type, wx = wx, wy = wy, atX = wx, atY = wy }
    st.ways, st.more = Ways(t, wx, wy)
    W.state = st
    Outside(st)
    local back = Back(st, t, indoors)
    if back then
        st.line = back
        Start(st, 0)
        st.indoors = indoors == true
    elseif st.ways then
        Pick(st, wx, wy)
        InCity(st, map, wx, wy, indoors)
    end
    W.last = nil
    return st
end

-- Out of the house (or the city, the cave): from here on it is the new goal's own way, from outside.
local function Leave(st, map, wx, wy, indoors)
    st.line = nil
    Outside(st)
    W.last = nil
    if st.ways then
        Pick(st, wx, wy)
        InCity(st, map, wx, wy, indoors)
        if st.out and indoors ~= false then Enter(st, wx, wy, indoors) end
    end
end

-- You run against something: the stairs of the last turn once more, or back to the corner before this one.
function W.Stuck()
    local st = W.state
    if not st or not st.line or st.out then return false end
    local line = st.line
    if st.s <= W.DOOR and not line.back and not line.open and ns.Compat.Indoors() ~= true then
        Outside(st)
        return false
    end
    for k = #line, 1, -1 do
        local p = line[k]
        if p.tip and p.s <= st.passed + 0.01 and st.s - p.s < W.LOST and p.s >= st.s - W.LOST and not (st.again == p) then
            st.again = p   -- (once for each turn)
            Start(st, max(0, p.s - 1))
            st.missed = true
            return true
        end
    end
    local back
    for _, p in ipairs(line.points) do
        local _, s = Nearest(line, p.wx, p.wy, 0, max(0, st.s - 2))
        if s and s < st.s - 2 then back = s end
    end
    if st.corner then st.corner = nil elseif back then st.corner, st.cornerAt = At(line, back), ns.Compat.Now() end
    return true
end

-- Is the way open to the sky near here, further in?
local function Sky(line, s)
    for _, p in ipairs(line) do
        if p.sky and abs(p.s - s) <= W.INSIDE then return true end
    end
    return false
end

-- One reading: your place on the way now.
local function Walk(st, map, wx, wy, indoors)
    st.moved = min(Dist(wx, wy, st.wx, st.wy), 30)
    st.wx, st.wy = wx, wy
    if st.more and Dist(wx, wy, st.atX, st.atY) > W.FAR - W.CITY then
        -- (other ways start near here)
        st.atX, st.atY = wx, wy
        st.ways, st.more = Ways(st, wx, wy)
    end
    if st.out then
        Pick(st, wx, wy)
        InCity(st, map, wx, wy, indoors)
        if st.out then Enter(st, wx, wy, indoors) end
        if st.out then return end
    end
    local line = st.line
    st.walked = st.walked + st.moved
    local d = Follow(st, wx, wy)
    -- through a door and out again, by this door or another one
    if indoors == true or Sky(line, st.s) then
        st.indoors, st.outs = st.indoors or indoors, 0
    elseif indoors == false and st.indoors then st.outs = st.outs + 1 end
    if not line.open and st.outs >= W.LEFT then
        -- (a door known exactly: a porch or an open roof before it is not outside yet)
        local left = line.exit and (not line.real or line.len - st.s <= W.DOOR or d > W.DOOR)
            or not line.exit and (st.s > W.INSIDE or d > W.DOOR)
        if left then return Leave(st, map, wx, wy, indoors) end
        st.indoors, st.outs = false, 0
    end
    -- back out by this door
    if st.s < 1 and d > W.DOOR and indoors ~= true and not line.back and not line.open then return Outside(st) end
    if line.look and st.s < W.LOOK and d > W.DOOR and indoors == false and not st.indoors then return Outside(st) end
    -- (a door known exactly: only once you are through it)
    if line.exit and st.s >= line.len - (line.real and indoors ~= false and 1 or W.DOOR) then return Leave(st, map, wx, wy, indoors) end
    if line.open and d > W.OTHER and st.ways then
        -- (you took the other lift, or another street)
        for _, other in ipairs(st.ways) do
            if other ~= line and other.from and Dist(wx, wy, other[1].wx, other[1].wy) <= W.DOOR then
                st.line = other
                Start(st, 0)
                line, d = other, 0
                break
            end
        end
    end
    if d > W.LOST * (line.open and 2 or 1) then
        -- far off: from the nearest piece on this floor, else from the door
        return Leave(st, map, wx, wy, indoors)
    end
    if line.back and st.ways and not line.exit then
        -- once it is all on the new way, the old one is forgotten
        for _, new in ipairs(st.ways) do
            local rest = line.len - st.s
            if rest < new.len - W.DOOR then
                local from = new.len - rest
                local off, s = Nearest(new, wx, wy, max(0, from - 3), min(new.len, from + 3))
                if off and off < d + 0.5 and abs(At(new, s).h - At(line, st.s).h) < 1 then
                    local seen = st.indoors
                    st.line = new
                    Start(st, s)
                    st.indoors = seen
                    line = new
                    break
                end
            end
        end
    end
    if not line.back then W.last = { line = line, s = st.s } end
end

-- ------------------------------------------------------------------ where the arrow points
-- As far ahead as the way keeps close to the straight line there.
local function AheadOf(st, wx, wy, indoors)
    local line, s = st.line, st.s
    local _, k = At(line, s)
    -- (close on stairs)
    local least = (line[k].steep or line[k + 1] and line[k + 1].steep) and W.AHEAD_STAIRS or W.AHEAD_MIN
    -- (well beside the way: first back to it, there may be a door post in between)
    local on = At(line, s)
    least = max(min(least, W.AHEAD_BESIDE), least - max(0, Dist(wx, wy, on.wx, on.wy) - W.BULGE) * 1.5)
    local best = least
    -- (the walls we know of are those on the ground floor)
    local level = At(line, s).h
    -- (nor on a way known exactly, while you are on it)
    if abs(level) >= W.FLOOR or line.exact and Dist(wx, wy, on.wx, on.wy) <= W.BULGE or not Sure(line) then level = nil end
    for yards = floor(least) + 1, W.AHEAD do
        if s + yards > line.len + 1 then break end
        local to = At(line, min(line.len, s + yards))
        local here, bulge = { wx = wx, wy = wy }, 0
        for between = 0, yards - 1 do
            local p = At(line, s + between)
            bulge = max(bulge, (Beside(p.wx, p.wy, here, to)))
        end
        if bulge > (line.exact and W.BULGE_EXACT or W.BULGE) or level and abs(to.h - level) < 1 and not ns.Round.Free(to.wc, wx, wy, to.wx, to.wy) then break end
        best = yards
    end
    -- (no jumps: at most two yards more or less at a time)
    if st.ahead then best = max(st.ahead - 2, min(st.ahead + 2, best)) end
    -- not past a turn of the stairs, and not through a wall when something nearer on the way is in sight
    local turn = Turn(st)
    if turn then best = max(0, min(best, turn - s)) end
    if level then
        local seen = false
        for yards = floor(best), 0, -1 do
            local to = At(line, min(line.len, s + yards))
            if abs(to.h - level) >= 1 or ns.Round.Free(to.wc, wx, wy, to.wx, to.wy) then
                best, seen = min(best, yards + 0.99), true
                break
            end
        end
        -- (still outside, round the corner of the house: not through its door yet)
        if not seen and indoors ~= true and s <= W.DOOR and not line.back and not line.open then return nil end
    end
    st.ahead = best
    return best
end

local function Hint(st)
    local L, line, s = ns.L, st.line, st.s
    if line.door and s < line.door - 1 then return L.VIA_KIND_DOOR, line.door - s end
    local _, k = At(line, s)
    -- the stairs or the lift you are on, or the next ones on the way: up or down
    for i = k, #line do
        local p = line[i]
        if p.steep then
            local last = i
            while line[last + 1] and line[last + 1].steep and (line[last + 1].h - line[last].h) * (p.h - line[i - 1].h) > 0 do
                last = last + 1
            end
            local rise = line[last].h - line[i - 1].h
            if p.lift then
                local to = line[i - 1].s - s
                if p.lift == "portal" then return L.VIA_KIND_PORTAL, max(0, to) end
                if to > 8 then return L.VIA_KIND_LIFT, max(0, to) end
                return rise > 0 and L.VIA_LIFT_UP_HERE or L.VIA_LIFT_DOWN_HERE, max(0, p.s - s)
            end
            if abs(rise) >= W.FLOOR then
                if line[i - 1].s <= s + (line.stairs and 3 or -2) and line[last].s > s + 1 then
                    return rise > 0 and L.VIA_WALK_UPSTAIRS or L.VIA_WALK_DOWNSTAIRS, line[last].s - s
                elseif not line.stairs and line[last].s > s + 1 then
                    return rise > 0 and L.VIA_LOOK_STAIRS_UP or L.VIA_LOOK_STAIRS_DOWN, max(0, line[i - 1].s - s)
                elseif line[i - 1].s > s then
                    return rise > 0 and L.VIA_STAIRS_UP_NEAR or L.VIA_STAIRS_DOWN_NEAR, line[i - 1].s - s
                end
            end
        end
    end
    if line.exit then return L.VIA_OUT_DOOR, line.len - s end
    return nil, line.len - s
end

-- True when GGA knows a way from here that you walked yourself, that ends within `yards` of the place p and isn't
-- longer than `most`.
local place = {}
function W.Walked(p, yards, open, most)
    if not GGA.WayTo or not (p.map and p.x and p.y) then return false end
    place.map, place.x, place.y, place.open = p.map, p.x * 100, p.y * 100, open or nil
    local _, way = GGA:WayTo(place)
    local n = way and #way.north or 0   -- (the last one is the place itself)
    if n <= 2 or Dist(way.north[n - 1], way.west[n - 1], way.north[n], way.west[n]) > yards then return false end
    if most then
        for k = (way.at or 1) + 1, n do most = most - Dist(way.north[k - 1], way.west[k - 1], way.north[k], way.west[k]) end
    end
    return not most or most >= 0
end

-- Your own ways have no height either: one that ends over or under the goal looks just the same. So with stairs on the way
-- they count only for a place you have been at for sure, because you took or handed in its quest there.
local function Place(map, x, y) return ("%d:%d,%d"):format(map, x * 10000 + 0.5, y * 10000 + 0.5) end
local function Been(st)
    local floor = false
    for _, p in ipairs(st.line) do floor = floor or abs(p.h) >= W.FLOOR end
    if not floor then return true end
    local all = ns.DB.account and ns.DB.account.modules
    return all ~= nil and type(all.ways) == "table" and all.ways[Place(st.map, st.x, st.y)] == true
end
local function Reached()
    local st = W.state
    if not st or st.type ~= "accept" and st.type ~= "turnin" or not st.ways or not ns.DB.account or ns.DB.readOnly.account then return end
    local map, x, y = ns.Geo.Player()
    local c, wx, wy = ns.Geo.World(map, x, y)
    local goal = c and Point(st.map, st.x, st.y, 0)
    if not goal or goal.wc ~= c or Dist(wx, wy, goal.wx, goal.wy) > W.REACHED then return end
    local m, copy = ns.DB.Module("ways", "account", 1)
    if not copy then m[Place(st.map, st.x, st.y)] = true end
end
for _, event in ipairs({ "QUEST_ACCEPTED", "QUEST_TURNED_IN" }) do ns.Events.On(event, W, Reached, "ui") end

-- True when you walked a way from here to the goal yourself: then the arrow follows that one, not ours. Only decided
-- outside; once on the way in or back out, that way is finished first.
local function Own(st, t)
    if not st.out then return false end
    local now = ns.Compat.Now()
    if not st.ownAt or now - st.ownAt >= W.OWN_EVERY then
        -- (not one that first leads you all the way back)
        local door = st.line[1]
        st.ownAt, st.own = now, Been(st) and W.Walked(t, W.OWN_END, nil, W.OWN_LONGER * (Dist(st.wx, st.wy, door.wx, door.wy) + st.line.len) + W.LOST)
    end
    return st.own
end

-- The pieces of the ground (Engine\Round.lua) at the end of the way and at its start, or nil when it can't be walked there.
local function Pieces(line)
    local c = line[1].wc
    if line.piece == nil or line.age ~= ns.Round.Age(c) then
        local piece, start = ns.Round.Trace(c, line.points)
        line.piece, line.start, line.age = piece or false, start, ns.Round.Age(c)
    end
    if line.piece then return line.piece, line.start end
end

-- For Engine\Round.lua, which knows the ground inside too: once you are in the house it leads you to this place on this
-- piece of the ground (to the goal, or out of the door when the goal is somewhere else). nil = not here: you are still
-- outside, and the way goes to the door first; or by a lift; or a way in that isn't known for sure.
function W.OnFoot(t)
    local st = W.state
    local line = st and t and st.id == t.id and not st.own and st.line
    -- (the lifts of the Undercity are part of the ground: the whole way over it)
    if line and line.lift == true and ns.Round.Lift(t.map, line[1].map, line[#line].map) then return t end
    -- (in the open, or where no way in is known exactly: when the floor of the goal is known, over the ground as well.
    -- The words "look for the door" stay)
    if line and line.goal and not line.lift and not line.exit and (line.open or line.unsure or not line.exact) then
        if line.sureOf == nil then line.sureOf = ns.Round.Sure(t.map, t.x, t.y) end
        if line.sureOf then
            st.foot = line
            return t
        end
    end
    -- (out of a house whose way isn't known exactly: over the ground, which you came in by)
    if line and not st.out and (line.exit or line.back) and not line.exact and not line.lift and not line.open then
        st.foot = line
        return t
    end
    if not line or not line.exact or line.lift or line.look or line.unsure or line.open then return nil end
    if not Pieces(line) then
        -- (a known way the ground doesn't have like that: over the ground, when there is only one floor to go to)
        if line.goal and not line.exit and line.sureOf == nil then line.sureOf = ns.Round.Sure(t.map, t.x, t.y) end
        if not line.goal or line.exit or not line.sureOf then return nil end
        st.foot = line
        return t
    end
    local sure = ns.Compat.Indoors and ns.Compat.Indoors() == true
    st.roof = st.roof or sure
    if st.out then
        -- Inside all the same: a piece of the way behind the door is in sight (clearly so, where the game doesn't say that
        -- you are inside: a tree house has no walls). Once it leads you there it goes on, until you are away from the way
        -- (well away in a place without a roof: there may be a shorter one. While the way
        -- over the ground goes on to it much further: a mine has more than one way through).
        local on = st.foot == line
        local d, s = Nearest(line, st.wx, st.wy, 2, line.len)
        local most = on and not st.roof and (ns.Round.Leads(line.piece) and W.AWAY or 2 * W.LOST) or (on or sure) and W.INSIDE or W.INNER
        -- (once it leads you there a little further, so that it doesn't change its mind with every step)
        if not d or d > most + (st.led and W.MIND or 0) then
            st.led = false
            return nil
        end
        st.led = on
        local p = At(line, s)
        if not on and not ns.Round.Free(p.wc, st.wx, st.wy, p.wx, p.wy, not sure) then return nil end
        -- (right beside the door: to the middle of the way behind it, or first before the door when a post is in between)
        if not on and Dist(st.wx, st.wy, line[1].wx, line[1].wy) <= W.POSTS then
            p = At(line, W.BEHIND)
            return ns.Round.Free(p.wc, st.wx, st.wy, p.wx, p.wy, true) and p or nil
        end
    end
    -- (through the door itself by its middle, as it is known: the ground tells only where its posts are)
    if not st.out and st.foot ~= line and st.s < W.POSTS and not line.exit and not line.back and st.point and ns.Round.Free(st.point.wc, st.wx, st.wy, st.point.wx, st.point.wy, true) then return nil end
    st.foot = line
    return line.exit and line.points[#line.points] or t, line.piece
end

-- The goal is in sight from here, on its own floor: all the way in, whichever way you came.
function W.InSight(t)
    local st = W.state
    local line = st and t and st.id == t.id and st.line
    if not line or not line.goal then return end
    local goal = line[#line]
    if Dist(st.wx, st.wy, goal.wx, goal.wy) <= W.THERE and (st.out or st.s < line.len - W.THERE) then
        local seen = st.indoors
        Start(st, line.len)
        st.indoors = seen
    end
end

local function StairsLeft(line, s)
    local from
    for k = 2, #line do
        local p = line[k]
        if p.steep and p.s > s + 1 then
            from = from or At(line, max(s, line[k - 1].s)).h
            if abs(p.h - from) >= W.FLOOR - 1 then return true end
        elseif not p.steep then
            from = nil
        end
    end
    return false
end

function W.Aim(t, map, x, y, source)
    if source ~= nil and source ~= "step" then return nil end
    local c, wx, wy = ns.Geo.World(map, x, y)
    if not (t and t.id and c) then return nil end
    local indoors = ns.Compat.Indoors and ns.Compat.Indoors()
    if not Known(t) and not W.last and not (W.state and W.state.id == t.id) then
        W.state = nil
        return nil
    end
    local st = State(t, map, wx, wy, indoors)
    if st.line and st.line[1].wc ~= c or not st.line and not st.ways then return nil end
    if st.line and Own(st, t) then
        -- (your own way is followed by GGA; where you are in the house is kept for the way out)
        local d, s = Nearest(st.line, wx, wy, 0, st.line.len, st.line.len)
        W.last = indoors == true and d <= W.INSIDE and { line = st.line, s = s } or nil
        return nil
    end
    Walk(st, map, wx, wy, indoors)
    local line = st.line
    st.point = nil
    if not line then return nil end
    local ahead = not st.out and AheadOf(st, wx, wy, indoors)
    if not ahead then
        if not st.out then Outside(st) end
        local door = line[1]
        local d = Dist(wx, wy, door.wx, door.wy)
        if line.look then
            -- the door is somewhere near here: into the house, and words instead of a door that may be a wall
            local inside = line.points[2]
            local to = Dist(wx, wy, inside.wx, inside.wy)
            if min(d, to) <= W.LOOK then door, d = inside, to end
            return door, { via = true, wayIn = true, outside = true, point = door, hint = ns.L.VIA_LOOK_FOR_DOOR, yards = d }
        end
        local front, aside = Front(line, wx, wy)
        if front and front < 1 and aside > 2 and not (line.exact and ns.Round.Knows(c, wx, wy, door.wx, door.wy)) then
            -- beside the house or behind it: first to the open ground before the door, not along its wall (where we know
            -- the ground, Engine\Round.lua finds the way round)
            local before = Between(door, line.points[2], -W.BEFORE / max(1, Dist(door.wx, door.wy, line.points[2].wx, line.points[2].wy)))
            return before, { via = true, wayIn = true, outside = true, point = before, hint = ns.L.VIA_KIND_DOOR, yards = d,
                straight = front >= -2 and d <= W.STRAIGHT and ns.Round.Free(c, wx, wy, before.wx, before.wy, true) or nil }
        end
        -- (a door over or under other ground, up in a tree: to the one on its floor)
        local _, floor
        if line.exact and not line.lift then _, floor = Pieces(line) end
        if floor and ns.Round.Floors(c, door.wx, door.wy) > 1 then
            return door, { via = true, wayIn = true, outside = true, point = door, hint = not line.open and ns.L.VIA_KIND_DOOR or nil, yards = d, piece = floor }
        end
        -- close to the door and before it: already a little into it, so the arrow doesn't swing at the last step
        local to, p = At(line, 4), door
        if d < 10 and d > 0 and ((door.wx - wx) * (to.wx - door.wx) + (door.wy - wy) * (to.wy - door.wy)) > 0.5 * d * 4 then
            p = At(line, max(0, 10 - d))
        end
        return p, { via = true, wayIn = true, outside = true, point = p, hint = not line.open and ns.L.VIA_KIND_DOOR or nil, yards = d,
            straight = front and front >= 1 and d <= W.STRAIGHT and ns.Round.Free(c, wx, wy, p.wx, p.wy, true) or nil }
    end
    if line.unsure and st.s > W.DOOR and indoors ~= false then
        -- (words instead of a guess)
        local p = line[#line]
        return p, { via = true, wayIn = true, unsure = true, point = p, hint = ns.L.VIA_LOOK_FOR_STAIRS }
    end
    local hint, yards = Hint(st)
    local corner = st.corner
    if corner then
        if Dist(wx, wy, corner.wx, corner.wy) > W.TIP and ns.Compat.Now() - st.cornerAt < W.CORNER then
            return corner, { via = true, wayIn = true, point = corner, hint = hint, yards = yards }
        end
        st.corner = nil
    end
    local s = min(line.len, st.s + ahead)
    -- nothing left to lead round: the goal itself, once you can't be before its wall any more
    if line.goal and s >= line.len - 0.5 and line.len - st.s <= W.THERE and not StairsLeft(line, st.s) then return nil end
    local p = At(line, s)
    st.point = p
    return p, { via = true, wayIn = true, point = p, hint = hint, yards = yards }
end

-- ------------------------------------------------------------------ for the others
-- You just walked through a door: the way goes through it from now on.
function W.Learned()
    local st = W.state
    if not (st and st.ways) then return end
    local at
    for i, line in ipairs(st.ways) do if line == st.line then at = i end end
    local ways = Ways(st, st.wx, st.wy)
    if not ways then return end
    st.ways, st.ownAt = ways, nil
    if at and not st.out then
        local line = ways[at]
        local _, last = Floor(line, 0)
        local old = At(st.line, st.s)
        local d, s = Nearest(line, st.wx, st.wy, 0, last)
        if abs(old.h) < W.FLOOR and d and d <= W.LOST then
            local seen = st.indoors
            st.line = line
            Start(st, s)
            st.indoors = seen
        end
    elseif st.out then
        st.line = nil
        Pick(st, st.wx, st.wy)
    end
end

function W.Ahead(t)
    local st = W.state
    local line = st and t and st.id == t.id and not st.own and st.line
    if not line then return nil end
    local out = {}
    for k = 1, #line - (line.goal and 1 or 0) do
        local p = line[k]
        if st.out or p.s > st.s + 0.5 then out[#out + 1] = p end
    end
    return #out > 0 and out or nil
end

-- True while you are led along a way you walked yourself.
function W.OwnWay(t)
    local st = W.state
    return st ~= nil and t ~= nil and st.id == t.id and st.line ~= nil and st.own == true
end

function W.Direct(t)
    local st = W.state
    return st ~= nil and t ~= nil and st.id == t.id and st.line ~= nil and not st.out
end

function W.OtherFloor(t)
    local st = W.state
    local line = st and t and st.id == t.id and not st.own and st.line
    if not line or not line.goal then return false end
    return StairsLeft(line, st.out and 0 or st.s)
end

-- The floor of a place, from its way, or else from the step's own text: 1 = upstairs, -1 = downstairs, nil = neither.
function W.TextFloor(t)
    if not t then return nil end
    if Known(t) then
        -- the way has led you there; should you have missed its stairs, the words still tell you
        local st = W.state
        local line = st and st.id == t.id and (st.out or st.missed) and st.line
        local h = line and line.goal and not line.lift and not line.open and line[#line].h or 0
        return h >= W.FLOOR and 1 or h <= -W.FLOOR and -1 or nil
    end
    if type(t.text) ~= "string" then return nil end
    local text = t.text:lower()
    if text:find("cellar", 1, true) or text:find("basement", 1, true) or text:find("downstairs", 1, true) then
        return -1
    end
    if text:find("upstairs", 1, true) or text:find("top floor", 1, true) then return 1 end
    return nil
end

function W.RouteKey(t)
    local st = W.state
    if st and t and st.id == t.id and st.line and not st.own then
        local _, k = At(st.line, st.out and 0 or st.s)
        return st.line, k
    end
    return nil
end
