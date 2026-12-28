-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Round walls: when a wall, a house, a fence or a cliff we know of stands between you and the place the arrow points at,
-- the arrow points past its corner instead of into it. What stands where is known only round the places of our route, on
-- squares 8 yards wide (Data\Squares.lua); everywhere else the arrow points straight. The way never goes through a house
-- unless you are in one or the place is. A place on another floor is led to by Engine\WayIn.lua, whose way starts outside
-- the door. Display only: nothing moves for you.
--   ns.Round.Grid(continent, x0, y0, size)   where square 0, 0 lies in the world, and how many yards wide a square is
--   ns.Round.Add(continent, "tile;tile;...")   tile = "a,b,letters" for the 16 x 16 squares from a * 16, b * 16 on: a digit
--       0 to f a square = which ways lead on from it, both there and back (1 north, 2 west, 4 north-west, 8 north-east),
--       the capitals A to P = the same under a roof, u = not known, a letter before a digit repeats it (g = 3 times, h = 4 times ... z = 22 times)
--   ns.Round.Aim(map, x, y, to) -> point, yards | nil   to = { map, x, y }; nil = nothing known is in between
--   ns.Round.Free(continent, ax, ay, bx, by) -> false when something we know of stands between you at a and the place b
local _, ns = ...
local R = {
    FAR = 60,       -- yards the arrow points ahead at most while it leads round something
    BESIDE = 3.2,   -- yards beside the line between two joined squares that are still on it
    NEW = 2,        -- the same for a corner that comes in sight: surer, so that it stays there
    MOVED = 0.7,    -- yards walked before the next look
    STILL = 1,      -- seconds until the next look when you hardly move
    OFF = 9,        -- yards from the way: worked out again
    LOST = 3,       -- looks a corner may be out of sight before the way is worked out again
    AGAIN = 2,      -- seconds until the next search after one that found no way
    MOST = 4000,    -- squares looked at in one search
    STUCK = 2, STUCK_YARDS = 3,   -- seconds of running on the same few yards: against a wall
    SHUT = 40,      -- seconds a way is not tried again after that
    SLIDE = 4,      -- yards the arrow's aim moves along the way for each yard you walk
    HERE = 1.5,     -- yards from a corner: you are there
    CLOSE = 5,      -- yards the aim is away from you at least
    UNKNOWN = 1.2,  -- a yard where nothing is known counts as so many
    HURRY = 1.1,    -- how much the search prefers squares nearer to the place
    UNDER = { [1458] = true },   -- maps under the ground, where the squares are those above
    grids = {}, tiles = {}, last = nil,
}
ns.Round = R

local floor, sqrt, abs, max, min, huge = math.floor, math.sqrt, math.abs, math.max, math.min, math.huge
local ROOF = 16       -- (added to a square's ways when it is under a roof)
local function Dist(ax, ay, bx, by) return sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) end
local WIDE = 100000   -- (a square's number is a * WIDE + b)

function R.Grid(c, x0, y0, size) R.grids[c] = { x0 = x0, y0 = y0, size = size } end

function R.Add(c, text)
    local all = R.tiles[c] or {}
    R.tiles[c] = all
    for a, b, letters in text:gmatch("(%d+),(%d+),(%w+)") do all[tonumber(a) * WIDE + tonumber(b)] = letters end
end

-- the letters of a tile as numbers: -1 = not known, else the ways that lead on from the square
local function Tile(list, key)
    local t = list[key]
    if type(t) ~= "string" then return t end
    local out, times = {}, 1
    for k = 1, #t do
        local ch = t:byte(k)
        if ch >= 103 and ch ~= 117 then   -- g to z, without u
            times = ch - 100
        else
            local v = ch == 117 and -1 or ch >= 97 and ch - 87 or ch >= 65 and ch - 65 + ROOF or ch - 48
            for _ = 1, times do out[#out + 1] = v end
            times = 1
        end
    end
    list[key] = out
    return out
end

local function Ways(list, a, b)
    local ta, tb = floor(a / 16), floor(b / 16)
    local t = Tile(list, ta * WIDE + tb)
    return t and t[(a - ta * 16) * 16 + b - tb * 16 + 1] or -1
end

local BIT = { [1 * 3 + 0] = 1, [0 * 3 + 1] = 2, [1 * 3 + 1] = 4, [1 * 3 - 1] = 8 }
-- Can you walk from square a, b to the one beside it? Where nothing is known: yes, unless you ran against it.
local shut = {}
local function Edge(a, b, da, db)
    if da * 3 + db < 0 then a, b, da, db = a + da, b + db, -da, -db end
    return (a * WIDE + b) * 8 + da * 3 + db
end
local function Joined(list, a, b, da, db)
    local at = shut[list] and shut[list][Edge(a, b, da, db)]
    if at and ns.Compat.Now() - at < R.SHUT then return false end
    local bit = BIT[da * 3 + db]
    if not bit then
        a, b, da, db = a + da, b + db, -da, -db
        bit = BIT[da * 3 + db]
    end
    local v = Ways(list, a, b)
    if v < 0 or Ways(list, a + da, b + db) < 0 then return true end
    return floor(v / bit) % 2 == 1
end
-- From under the sky to under a roof: only when the place is in there (inn).
local function Entered(list, a, b, da, db, inn)
    return not inn and Ways(list, a + da, b + db) >= ROOF and Ways(list, a, b) < ROOF
end

local function Mid(g, a, b) return g.x0 + (a + 0.5) * g.size, g.y0 + (b + 0.5) * g.size end

-- One small step from square a, b to the place x, y: the square you are on then, or nil = something is in the way.
local function Step(g, list, a, b, x, y, inn, beside)
    local da, db = floor((x - g.x0) / g.size) - a, floor((y - g.y0) / g.size) - b
    if da == 0 and db == 0 then return a, b end
    if abs(da) > 1 or abs(db) > 1 then return nil end
    if Joined(list, a, b, da, db) and not Entered(list, a, b, da, db, inn) then return a + da, b + db end
    if da == 0 or db == 0 then
        -- cutting the corner of this square on the way to the one across it
        local mx, my = Mid(g, a, b)
        for side = -1, 1, 2 do
            local ea, eb = da == 0 and side or da, db == 0 and side or db
            if Joined(list, a, b, ea, eb) then
                local vx, vy = ea * g.size, eb * g.size
                local u = max(0, min(1, ((x - mx) * vx + (y - my) * vy) / (vx * vx + vy * vy)))
                if sqrt((mx + u * vx - x) ^ 2 + (my + u * vy - y) ^ 2) <= (beside or R.BESIDE) then return a, b end
            end
        end
    end
    return nil
end

local function Free(g, list, a, b, ax, ay, bx, by, inn, beside)
    local d = sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
    local n = math.ceil(d / 1.5)
    for k = 1, n do
        a, b = Step(g, list, a, b, ax + (bx - ax) * k / n, ay + (by - ay) * k / n, inn, beside)
        if not a then return false end
    end
    return true
end

local function Leads(v) return v < 0 or v % ROOF ~= 0 end
-- The square a place counts as: its own one, or the nearest beside it that leads anywhere.
-- roof: true or false when the game says whether you are under one, so beside a wall it is the right side of it.
local function Fits(v, roof) return Leads(v) and (roof == nil or v < 0 or (v >= ROOF) == roof) end
local function Square(g, list, x, y, roof)
    local a, b = floor((x - g.x0) / g.size), floor((y - g.y0) / g.size)
    if Fits(Ways(list, a, b), roof) then return a, b end
    local ba, bb, best = a, b, huge
    for da = -1, 1 do
        for db = -1, 1 do
            if Fits(Ways(list, a + da, b + db), roof) then
                local mx, my = Mid(g, a + da, b + db)
                local d = (mx - x) ^ 2 + (my - y) ^ 2
                if d < best then ba, bb, best = a + da, b + db, d end
            end
        end
    end
    return ba, bb
end

-- The square you are on: walked on to from the last one, so that a yard over its edge at a wall is not the other side.
local here = {}
local function Here(c, g, list, x, y)
    local roof = ns.Compat.Indoors()
    if here.c == c and sqrt((x - here.x) ^ 2 + (y - here.y) ^ 2) < g.size then
        if x == here.x and y == here.y then return here.a, here.b end
        local a, b = Step(g, list, here.a, here.b, x, y, true)
        if a and Fits(Ways(list, a, b), roof) then
            here.x, here.y, here.a, here.b = x, y, a, b
            return a, b
        end
        -- over the edge at a wall, but hardly: still the side you came from
        local mx, my = Mid(g, here.a, here.b)
        if Fits(Ways(list, here.a, here.b), roof) and Dist(mx, my, x, y) <= g.size * 0.8 then return here.a, here.b end
    end
    here.c, here.x, here.y = c, x, y
    here.a, here.b = Square(g, list, x, y, roof)
    return here.a, here.b
end

-- The same between any two places, from the squares they are in.
function R.Joins(c, ax, ay, bx, by)
    local g, list = R.grids[c], R.tiles[c]
    if not g or not list then return true end
    local a, b = Square(g, list, ax, ay)
    return Free(g, list, a, b, ax, ay, bx, by, true)
end

-- True when we know the ground at both places: then no walked way is needed to get round something.
function R.Knows(c, ax, ay, bx, by)
    local g, list = R.grids[c], R.tiles[c]
    if not g or not list then return false end
    return Ways(list, floor((ax - g.x0) / g.size), floor((ay - g.y0) / g.size)) >= 0
        and Ways(list, floor((bx - g.x0) / g.size), floor((by - g.y0) / g.size)) >= 0
end

-- (a new start: tests)
function R.Forget() R.last, shut, here.c = nil, {}, nil end

function R.Free(c, ax, ay, bx, by)
    local g, list = R.grids[c], R.tiles[c]
    if not g or not list then return true end
    local a, b = Here(c, g, list, ax, ay)
    return Free(g, list, a, b, ax, ay, bx, by, true)
end

-- The nearest open squares first, by a heap of { cost, number }.
local function Push(heap, cost, key)
    local k = #heap + 1
    while k > 1 do
        local up = floor(k / 2)
        if heap[up][1] <= cost then break end
        heap[k], k = heap[up], up
    end
    heap[k] = { cost, key }
end
local function Pop(heap)
    local top, last = heap[1], table.remove(heap)
    local n = #heap
    if n > 0 then
        local k = 1
        while true do
            local c = 2 * k
            if c > n then break end
            if c < n and heap[c + 1][1] < heap[c][1] then c = c + 1 end
            if heap[c][1] >= last[1] then break end
            heap[k], k = heap[c], c
        end
        heap[k] = last
    end
    return top[2]
end

-- You ran against something on the way to the place x, y: what we know is wrong there, so not that way for a while.
function R.Shut(c, wx, wy, x, y)
    local g, list = R.grids[c], R.tiles[c]
    local d = sqrt((x - wx) ^ 2 + (y - wy) ^ 2)
    if not g or not list or d < 0.1 then return end
    local a, b = Here(c, g, list, wx, wy)
    local da, db = floor((x - wx) / d + 0.5), floor((y - wy) / d + 0.5)
    shut[list] = shut[list] or {}
    shut[list][Edge(a, b, da, db)] = ns.Compat.Now()
    if R.last then R.last.way, R.last.none = nil, nil end
end

-- True once when you have been running for STUCK seconds without getting anywhere.
local run = {}
function R.Stuck(wx, wy)
    local now = ns.Compat.Now()
    local _, speed = ns.Compat.RunSpeed()
    if (speed or 0) <= 0 or not run.x or Dist(run.x, run.y, wx, wy) > R.STUCK_YARDS then
        run.x, run.y, run.at = wx, wy, now
    elseif now - run.at >= R.STUCK then
        run.at = now
        return true
    end
    return false
end

-- The way over the squares: { { x, y } ... } ending at the goal, or nil when none is known.
local function Search(g, list, a0, b0, tx, ty)
    local a1, b1 = Square(g, list, tx, ty)
    local start, goal = a0 * WIDE + b0, a1 * WIDE + b1
    local inn = Ways(list, a1, b1) >= ROOF
    local cost, from, done, heap = { [start] = 0 }, {}, {}, {}
    local function Rest(a, b) return R.HURRY * g.size * sqrt((a - a1) ^ 2 + (b - b1) ^ 2) end
    Push(heap, Rest(a0, b0), start)
    local last, out, least
    for _ = 1, R.MOST do
        if not heap[1] then break end
        local key = Pop(heap)
        if not done[key] then
            done[key] = true
            local a, b = floor(key / WIDE), key % WIDE
            if key == goal then last = key break end
            local unknown = Ways(list, a, b) < 0
            if unknown and (not least or cost[key] + Rest(a, b) < least) then out, least = key, cost[key] + Rest(a, b) end
            for da = -1, 1 do
                for db = -1, 1 do
                    if (da ~= 0 or db ~= 0) and Joined(list, a, b, da, db) and not Entered(list, a, b, da, db, inn) then
                        local to = (a + da) * WIDE + b + db
                        local c = cost[key] + g.size * (da ~= 0 and db ~= 0 and 1.4143 or 1) * (unknown and R.UNKNOWN or 1)
                        if not done[to] and (not cost[to] or c < cost[to]) then
                            cost[to], from[to] = c, key
                            Push(heap, c + Rest(a + da, b + db), to)
                        end
                    end
                end
            end
        end
    end
    -- (too far to search it all: out of the squares we know where that is nearest, and on from there)
    last = last or heap[1] and out
    if not last then return nil end
    local way, key = { { tx, ty } }, last
    while key do   -- (the middle of your own square first)
        if key ~= goal or key == start then
            local x, y = Mid(g, floor(key / WIDE), key % WIDE)
            table.insert(way, 1, { x, y })
        end
        key = from[key]
    end
    return way, inn
end

-- yards along the way at each of its places; the place so many yards along
local function Sums(way)
    local sum = { 0 }
    for k = 2, #way do sum[k] = sum[k - 1] + Dist(way[k - 1][1], way[k - 1][2], way[k][1], way[k][2]) end
    return sum
end
local function Along(way, sum, s)
    for k = 2, #way do
        if s <= sum[k] and sum[k] > sum[k - 1] then
            local u = max(0, s - sum[k - 1]) / (sum[k] - sum[k - 1])
            return { way[k - 1][1] + (way[k][1] - way[k - 1][1]) * u, way[k - 1][2] + (way[k][2] - way[k - 1][2]) * u }
        end
    end
    return way[#way]
end

-- The furthest place of the way that is in sight from here, and the yards to walk.
local function Sight(g, list, l, a, b, wx, wy, moved, fresh)
    local way = l.way
    -- where you are on it: never back
    local best, near = nil, huge
    for k = l.at, min(#way, l.at + 6) do
        local d = Dist(wx, wy, way[k][1], way[k][2])
        if d < near then best, near = k, d end
    end
    if near > R.OFF + g.size then return nil end
    local seen
    for k = #way, best, -1 do
        local p = way[k]
        if (k == #way or Dist(wx, wy, p[1], p[2]) <= R.FAR) and Free(g, list, a, b, wx, wy, p[1], p[2], l.inn, l.seen and k > l.seen and R.NEW or nil) then seen = k break end
    end
    if not seen then
        -- none: the way anew, from the square you are on
        if not fresh then return nil end
        seen = 1
    end
    -- a corner that was in sight a moment ago still is, but for a yard: no swinging to and fro
    if l.seen and seen < l.seen then
        l.lost = l.lost + 1
        if l.lost > R.LOST then return nil end
        seen = l.seen
    else
        l.lost = 0
    end
    -- (you are at it, and the next one isn't in sight: on to that one all the same, never to the spot where you stand)
    if seen < #way and Dist(wx, wy, way[seen][1], way[seen][2]) < R.HERE then
        seen = seen + 1
        l.to = nil
    end
    l.at, l.seen = best, seen
    -- the place pointed at slides along the way, a few yards for each yard you walk, and never jumps to a new corner
    local sum, p = l.sum, way[seen]
    local to = sum[seen]
    if l.to and to ~= l.to then
        to = max(l.to - R.SLIDE * moved, min(l.to + R.SLIDE * moved, to))
        to = max(to, sum[best])
        local q = Along(way, sum, to)
        while to < sum[seen] and Dist(wx, wy, q[1], q[2]) < R.CLOSE do
            to = to + 1
            q = Along(way, sum, min(to, sum[seen]))
        end
        if Free(g, list, a, b, wx, wy, q[1], q[2], l.inn) then p = q else to = sum[seen] end
    end
    l.to = min(to, sum[seen])
    return p, Dist(wx, wy, p[1], p[2]) + sum[#way] - l.to, l.to >= sum[#way]
end

-- A place in the world as numbers on a map: world x runs with the map's y, world y with its x.
local function OnMap(map, wx, wy)
    local _, x0, y0 = ns.Geo.World(map, 0, 0)
    local _, x1, y1 = ns.Geo.World(map, 1, 1)
    if not x0 or not x1 or x0 == x1 or y0 == y1 then return nil end
    return (wy - y0) / (y1 - y0), (wx - x0) / (x1 - x0)
end

function R.Aim(map, x, y, to)
    if not (to and to.map and to.x and to.y) or R.UNDER[map] or R.UNDER[to.map] then return nil end
    local c, wx, wy = ns.Geo.World(map, x, y)
    local ct, tx, ty = ns.Geo.World(to.map, to.x, to.y)
    local g, list = R.grids[c], R.tiles[c]
    if not c or c ~= ct or not g or not list then return nil end
    local l = R.last
    if not l or l.c ~= c or l.map ~= map or Dist(l.tx, l.ty, tx, ty) > 0.5 then
        l = { c = c, map = map, tx = tx, ty = ty }
        R.last = l
    elseif Dist(l.wx, l.wy, wx, wy) < R.MOVED and ns.Compat.Now() - l.looked < R.STILL then
        return l.point, l.yards
    end
    local moved = l.wx and Dist(l.wx, l.wy, wx, wy) or 0
    l.looked = ns.Compat.Now()
    l.wx, l.wy, l.point, l.yards = wx, wy, nil, nil
    local a, b = Here(c, g, list, wx, wy)
    local p, yards, all
    if l.way then p, yards, all = Sight(g, list, l, a, b, wx, wy, moved) end
    if not p then
        l.way = nil
        local ga, gb = Square(g, list, tx, ty)
        if Free(g, list, a, b, wx, wy, tx, ty, Ways(list, ga, gb) >= ROOF, R.NEW) then return nil end
        local now = ns.Compat.Now()
        if l.none and now - l.none < R.AGAIN then return nil end
        l.way, l.inn = Search(g, list, a, b, tx, ty)
        l.at, l.seen, l.lost, l.to, l.sum = 1, nil, 0, nil, l.way and Sums(l.way)
        l.none = not l.way and now or nil
        if not l.way then return nil end
        p, yards, all = Sight(g, list, l, a, b, wx, wy, moved, true)
    end
    if not p or all then return nil end
    -- back to numbers on the map, yours or (past its edge) the one of the place
    for _, m in ipairs({ map, to.map }) do
        local mx, my = OnMap(m, p[1], p[2])
        if mx and mx >= 0 and mx <= 1 and my >= 0 and my <= 1 then
            l.point = { map = m, x = mx, y = my, wc = c, wx = p[1], wy = p[2] }
            break
        end
    end
    if not l.point then return nil end
    l.yards = yards
    return l.point, yards
end
