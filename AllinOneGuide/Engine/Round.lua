-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Round walls: when a house, a city wall, a cliff or deep water stands between you and the place the arrow points at, the
-- arrow leads round it, the whole way. It knows the ground you can walk on (Data\Ground*.lua) as pieces without a wall
-- inside: where two pieces have a common edge you can walk from one to the other, every other edge is a wall, a drop or
-- deep water. Where there is no such map the arrow points straight. A place on another floor is led to by
-- Engine\WayIn.lua, whose way starts outside the door. Display only: nothing moves for you.
--   ns.Round.Add(continent, a, b, "pieces joins", low)   the ground of one tile (533 yards wide); its first `low` pieces lie
--       under other ground (a town below, a cave, a ground floor). Each number is one letter
--       (Number), a large one two. A piece = its corners * 2 (+ 1 = water), then for each corner how many new corners ago it
--       was new (89 = 89 and the number after it more); 0 = a new one, then its place, x and y, in half yards from the
--       tile's edge: + 44 from the last new one, or 89 and the place itself.
--       A join (over the edge of a tile, or by a ladder or a jump the map knows) = piece, tile next to this one, piece
--       there, and the two ends of the open part, all large.
--   ns.Round.Floor(continent, x, y, a, b, number)   a place of the routes with several floors: the piece it is on
--   ns.Round.Aim(map, x, y, to, goal) -> point, yards | nil, state   to = { map, x, y }; goal = the piece it is on, where
--       that is known (Trace); nil = nothing known is in between ("free"), "none" = no way known, "no map"
--   ns.Round.Trace(continent, points) -> the piece at the end of a way, and the one at its start
--   ns.Round.Free(continent, ax, ay, bx, by[, exact]) -> false when something we know of stands between you at a and the
--       place b
--   ns.Round.Joins(continent, ax, ay, bx, by)   the same between any two places
--   ns.Round.Knows(continent, ax, ay, bx, by) -> true when we know the ground at both places
local _, ns = ...
local R = {
    FAR = 60,       -- yards the arrow points ahead at most while it leads round something
    MOVED = 0.7,    -- yards walked before the next look
    STILL = 1,      -- seconds until the next look when you hardly move
    OFF = 25,       -- yards from the way: worked out again
    REJOIN = 100,   -- up to so many yards from it: first back to it, where that is short
    LONG = 400,     -- and where so many yards of it are still to go
    AGAIN = 3,      -- seconds until the next search after one that found no way
    ISLAND = 1.5,   -- a place without a way to it: at most so many pieces of ground there for each one looked at here
    LOCAL = 200,    -- pieces looked at before that is asked (and again at 5 and 25 times as many)
    OTHER = 150,    -- yards a way from another floor than the likely one must be shorter
    MOST = 40000,   -- pieces looked at in one search
    STUCK = 2, STUCK_YARDS = 3,   -- seconds of running on the same few yards: against a wall
    TURNS = 8, TURNS_YARDS = 8,   -- the same for running to and fro, on a small stair
    TIGHT = 12,     -- seconds the arrow leads from corner to corner, after you ran against something
    NEXT = 6,       -- yards it then points ahead
    SHUT = 40,      -- seconds a way is not tried again after that
    SLIDE = 4,      -- yards the arrow's aim moves along the way for each yard you walk
    SKIP = 0.1,     -- yards of the way skipped at once count so much of a yard away from it
    CLOSE = 5,      -- yards the aim is away from you at least
    GAP = 1.5, SQUEEZE = 10,   -- a gap narrower than so many yards costs so many yards more for each yard
    FEET = 1.5,     -- the same where a wall is near
    SWIM = 2.5,     -- a yard through water counts as so many on land
    ROOM = 1,       -- yards the way keeps from a corner, where there is room
    WIDE = 0.8,     -- yards free on both sides of the line to the spot pointed at, where there is one
    BESIDE = 0.7,   -- a line is free when one so many yards beside it is
    AT = 4,         -- yards from the ground we know: still there
    GOAL = 8,       -- the same for the place you go to
    NEAR = { 15, 30, 50 },   -- yards from a place no way leads to: as near to it as there is one
    TILES = 30,     -- parts of the map (533 yards wide) kept ready at most, about 0.4 MB each
    BUDGET = 250,   -- work in one look (a piece of a search = 1): a long search goes on at the next one
    FIRST = 2,      -- so many times that while there is nothing to point at yet
    STEP = 0.03,    -- seconds between two looks of a long search
    LOW = { [1455] = true, [1458] = true },   -- towns under other ground: Ironforge, Undercity
    TOWN = 1455,    -- Ironforge: nobody walks on the mountain over it
    work = 0,
    nets = {}, last = nil,
}
ns.Round = R

local floor, sqrt, max, min, huge = math.floor, math.sqrt, math.max, math.min, math.huge
local TILE, EDGE, CELL, SIDE = 1600 / 3, 17066.67, 20, 27   -- yards of a tile, to the edge of the world, of a cell; cells
local KEY = 100
local function Dist(ax, ay, bx, by) return sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) end

-- ------------------------------------------------------------------ the ground
-- Corners and pieces of all tiles are numbered through. Piece id has the corners first[id] to first[id + 1] - 1 (X, Y in
-- yards, in turn round it); next[k] = the piece on the other side of the edge from corner k to the one after it.
local function Empty(net)
    net.tiles, net.X, net.Y, net.first, net.tile, net.next, net.joins = {}, {}, {}, { 1 }, {}, {}, {}
    net.wet, net.shut, net.read, net.age = {}, {}, 0, net.age + 1
end

function R.Add(c, a, b, text, low)
    local net = R.nets[c]
    if not net then
        net = { text = {}, low = {}, floors = {}, age = 0 }
        Empty(net)
        R.nets[c] = net
    end
    net.text[a * KEY + b], net.low[a * KEY + b] = text, low
end

-- A place of the routes with ground over or under it: it is on this piece (yards, tile, number there).
function R.Floor(c, x, y, a, b, number)
    R.nets[c].floors[x * 40000 + y] = { a = a, b = b, number = number }
end

local function Tile(net, a, b)
    local key = a * KEY + b
    local tile = net.tiles[key]
    if tile then return tile end
    local text = net.text[key]
    if not text then return nil end
    local byte = string.byte
    local first, X, Y, next, of = net.first, net.X, net.Y, net.next, net.tile
    local x0, y0 = EDGE - b * TILE, EDGE - a * TILE
    tile = { base = #first - 1, low = net.low[key] or 0, cells = {}, joins = {}, a = a, b = b }
    net.tiles[key], net.read = tile, net.read + 1
    local cells = tile.cells
    local CX, CY, num, la, lb = {}, {}, 0, 0, 0
    local open = {}   -- edge -> where it was seen first
    local k, len, at, id = 1, #text, #X, tile.base
    local function Number()
        local v = byte(text, k)
        k = k + 1
        return v > 92 and v - 36 or v - 35
    end
    local function Large()
        local v = Number()
        return v + 90 * Number()
    end
    while k <= len and byte(text, k) ~= 32 do
        local n = Number()
        id = id + 1
        if n % 2 == 1 then net.wet[id] = true end
        n = floor(n / 2)
        of[id] = tile
        local start, one, last = at + 1, nil, nil
        local lx, hx, ly, hy = huge, -huge, huge, -huge
        for j = 1, n do
            local v = Number()
            local corner
            if v == 0 then
                v = Number()
                la = v == 89 and Large() or la + v - 44
                v = Number()
                lb = v == 89 and Large() or lb + v - 44
                num = num + 1
                CX[num], CY[num], corner = la, lb, num
            else
                if v == 89 then v = 89 + Large() end
                corner = num + 1 - v
            end
            local cx, cy = CX[corner], CY[corner]
            at = at + 1
            X[at], Y[at], next[at] = x0 - cx / 2, y0 - cy / 2, false
            lx, hx, ly, hy = min(lx, cx), max(hx, cx), min(ly, cy), max(hy, cy)
            -- (the edge from the corner before to this one, and at the end the one back to the first)
            for turn = 1, j == n and 2 or 1 do
                local from, to, pos = last, corner, at - 1
                if turn == 2 then from, to, pos = corner, one, at end
                if from then
                    local e = from < to and from * 20000 + to or to * 20000 + from
                    local other = open[e]
                    if other then
                        next[pos], next[other[1]] = other[2], id
                    else
                        open[e] = { pos, id }
                    end
                end
            end
            one, last = one or corner, corner
        end
        first[id] = start
        first[id + 1] = at + 1
        for i = floor(lx / 2 / CELL), floor(hx / 2 / CELL) do
            for j = floor(ly / 2 / CELL), floor(hy / 2 / CELL) do
                local cell = i * SIDE + j
                local list = cells[cell]
                if list then list[#list + 1] = id else cells[cell] = { id } end
            end
        end
    end
    k = k + 1
    while k <= len do
        local p, side, q = Large() + 1 + tile.base, Number(), Large() + 1
        local ux, uy, vx, vy = Large() - 10, Large() - 10, Large() - 10, Large() - 10
        local list = net.joins[p] or {}
        net.joins[p] = list
        list[#list + 1] = { a = a + floor(side / 3) - 1, b = b + side % 3 - 1, number = q,
            ux = x0 - ux / 2, uy = y0 - uy / 2, vx = x0 - vx / 2, vy = y0 - vy / 2 }
    end
    R.work = R.work + (id - tile.base) / 10
    return tile
end

-- The piece a join leads to.
local function Other(net, join)
    if not join.id then
        local tile = Tile(net, join.a, join.b)
        join.id = tile and tile.base + join.number or 0
    end
    return join.id > 0 and join.id or nil
end

-- The piece a place of the routes is on, where that is known.
local function Known(net, x, y)
    x, y = floor(x + 0.5), floor(y + 0.5)
    for i = -1, 1 do
        for j = -1, 1 do
            local spot = net.floors[(x + i) * 40000 + y + j]
            local tile = spot and Tile(net, spot.a, spot.b)
            if tile then return tile.base + spot.number end
        end
    end
end

-- yards from x, y to a piece (0 = on it), and the nearest spot of it
local function Off(net, id, x, y)
    local X, Y = net.X, net.Y
    local a, b = net.first[id], net.first[id + 1] - 1
    local inside, best, bx, by = true, huge, x, y
    local px, py = X[b], Y[b]
    for k = a, b do
        local qx, qy = X[k], Y[k]
        local dx, dy = qx - px, qy - py
        if dx * (y - py) - dy * (x - px) < 0 then
            inside = false
            local u = max(0, min(1, ((x - px) * dx + (y - py) * dy) / (dx * dx + dy * dy)))
            local ex, ey = px + dx * u, py + dy * u
            local e = (x - ex) ^ 2 + (y - ey) ^ 2
            if e < best then best, bx, by = e, ex, ey end
        end
        px, py = qx, qy
    end
    if inside then return 0, x, y end
    return sqrt(best), bx, by
end

-- The pieces at x, y: all it lies on (floors over each other), or the nearest ones up to so many yards off.
local function Find(net, x, y, reach)
    local list, best = {}, reach
    local seen = {}
    for i = -1, 1 do
        for j = -1, 1 do
            local ex, ey = x + i * reach, y + j * reach
            local b, a = floor((EDGE - ex) / TILE), floor((EDGE - ey) / TILE)
            local tile = Tile(net, a, b)
            local cell = tile and floor((EDGE - b * TILE - ex) / CELL) * SIDE + floor((EDGE - a * TILE - ey) / CELL)
            for _, id in ipairs(tile and tile.cells[cell] or {}) do
                if not seen[id] then
                    seen[id] = true
                    local d = Off(net, id, x, y)
                    if d <= best then
                        best = min(best, max(d, 0.05) + 0.5)
                        list[#list + 1] = { d, id }
                    end
                end
            end
        end
    end
    table.sort(list, function(l, m) return l[1] < m[1] or l[1] == m[1] and l[2] < m[2] end)
    local out = {}
    for _, l in ipairs(list) do
        if l[1] <= max(list[1][1], 0.05) + 0.5 then out[#out + 1] = l[2] end
    end
    return out
end

-- All pieces up to so many yards from x, y, as a set.
local function Under(net, id)
    local tile = net.tile[id]
    return id - tile.base <= tile.low
end

-- Those under other ground first (or last); only them when asked for and there is one.
local function Sort(net, all, low, only)
    local one, two = {}, {}
    for _, id in ipairs(all) do
        local list = Under(net, id) == low and one or two
        list[#list + 1] = id
    end
    if not (only and one[1]) then
        for _, id in ipairs(two) do one[#one + 1] = id end
    end
    return one
end

local function Within(net, x, y, reach)
    local set, had, any = {}, {}, false
    for i = -math.ceil(reach / CELL), math.ceil(reach / CELL) do
        for j = -math.ceil(reach / CELL), math.ceil(reach / CELL) do
            local ex, ey = x + i * CELL, y + j * CELL
            local b, a = floor((EDGE - ex) / TILE), floor((EDGE - ey) / TILE)
            local tile = Tile(net, a, b)
            local cell = tile and floor((EDGE - b * TILE - ex) / CELL) * SIDE + floor((EDGE - a * TILE - ey) / CELL)
            for _, id in ipairs(tile and tile.cells[cell] or {}) do
                if not had[id] then
                    had[id] = true
                    if Off(net, id, x, y) <= reach then set[id], any = true, true end
                end
            end
        end
    end
    return any and set or nil
end

-- The pieces a place lies on. In a town under other ground: those of the town, also where a little of its floor is missing.
local function Places(net, x, y, low)
    local all = Find(net, x, y, R.GOAL)
    if not low then return all end
    local town = Sort(net, all, true, true)
    if town[1] and Under(net, town[1]) then return town end
    local best, near = huge, nil
    for id in pairs(Within(net, x, y, R.GOAL) or {}) do
        local d = Under(net, id) and Off(net, id, x, y) or huge
        if d < best then best, near = d, id end
    end
    return near and { near } or all
end

local function Shut(net, m, n)
    local at = net.shut[m < n and m * 1e7 + n or n * 1e7 + m]
    return at and ns.Compat.Now() - at < R.SHUT
end

-- Straight on from a, on piece id, to b: the piece there, or nil and the yards to what is in the way.
local function Ray(net, id, ax, ay, bx, by)
    local X, Y, first, next = net.X, net.Y, net.first, net.next
    local off, sx, sy = Off(net, id, ax, ay)
    if off > 0 then ax, ay = sx, sy end
    local dx, dy = bx - ax, by - ay
    local len = sqrt(dx * dx + dy * dy)
    if len < 0.01 then return id end
    local tiny = 0.05 / len
    for _ = 1, 500 do
        -- where the line leaves this piece
        local a, b = first[id], first[id + 1] - 1
        local out, way, way2 = huge, nil, nil
        for k = a, b do
            local n = k < b and k + 1 or a
            local ex, ey = X[n] - X[k], Y[n] - Y[k]
            local d = dx * ey - dy * ex
            if d > 1e-9 then
                local t = ((X[k] - ax) * ey - (Y[k] - ay) * ex) / d
                if t < out - tiny then
                    out, way, way2 = t, next[k], nil
                elseif t <= out + tiny then
                    -- (out at a corner: by either edge)
                    if t < out then out = t end
                    if not way then way = next[k] else way2 = next[k] end
                end
            end
        end
        if out >= 1 then return id end
        if way and Shut(net, id, way) then way = way2 end
        if not way then
            for _, join in ipairs(net.joins[id] or {}) do
                local other = Other(net, join)
                if other and not Shut(net, id, other) then
                    for _, more in ipairs({ 0.05, 0.4, 0.9 }) do
                        local t = min(1, out + more / len)
                        if Off(net, other, ax + dx * t, ay + dy * t) < 0.06 then way = other break end
                    end
                end
                if way then break end
            end
        end
        if not way then return nil, max(0, out) * len end
        id = way
    end
    return nil, 0
end

-- ------------------------------------------------------------------ where you are
-- The piece you are on: walked on to from the last one, so that you stay on your floor and on your side of a wall. The
-- game doesn't tell how high you are, so where floors lie over each other every one counts at first ("all"), until your
-- steps go where one of them has a wall.
local here = { all = {}, wrong = {} }

-- The piece nearest to x, y among those you can get to from piece id within a few yards.
local function Round(net, id, x, y, reach)
    local best, at = Off(net, id, x, y), id
    local list, had, k = { id }, { [id] = true }, 1
    while list[k] and k < 60 do
        local p = list[k]
        local function Look(q)
            if not q or had[q] then return end
            had[q] = true
            local d = Off(net, q, x, y)
            if d < best then best, at = d, q end
            if d <= reach then list[#list + 1] = q end
        end
        for e = net.first[p], net.first[p + 1] - 1 do Look(net.next[e]) end
        for _, join in ipairs(net.joins[p] or {}) do Look(Other(net, join)) end
        if best == 0 then break end
        k = k + 1
    end
    return at, best
end

-- The pieces you may be on at x, y, the likely one first.
local function Floors(net, x, y, reach)
    local low = here.low or ns.Compat.Indoors and ns.Compat.Indoors() == true or false
    return Sort(net, Find(net, x, y, reach), low)
end

local function Here(c, net, x, y)
    local all = here.all
    if here.c == c and here.net == net and all[1] and Dist(here.x, here.y, x, y) < 20 then
        if x == here.x and y == here.y then return all[1] end
        local on, had, best = {}, {}, huge
        local step = Dist(here.x, here.y, x, y)
        for _, id in ipairs(all) do
            local to = Ray(net, id, here.x, here.y, x, y)
            if not to or Off(net, to, x, y) > 0.5 then
                -- (round a corner, or beside what we know)
                local near, off = Round(net, id, x, y, step + 3)
                to = off <= 1.5 and near or nil
            end
            if to and not had[to] then
                had[to] = Off(net, to, x, y)
                best = min(best, had[to])
                on[#on + 1] = to
            end
        end
        -- (not one behind the wall you walk along)
        for k = #on, 1, -1 do
            if had[on[k]] > best + 0.4 then table.remove(on, k) end
        end
        here.x, here.y = x, y
        if on[1] then
            here.all = on
            return on[1]
        end
    end
    here.c, here.net, here.x, here.y = c, net, x, y
    here.all = Floors(net, x, y, R.AT)
    return here.all[1]
end

-- Free from one of these pieces, on the line itself or (unless it has to be exact) a little beside it?
local function Clear(net, all, ax, ay, bx, by, exact)
    local len = Dist(ax, ay, bx, by)
    if len < 0.5 then return true end
    local sx, sy = -(by - ay) / len * R.BESIDE, (bx - ax) / len * R.BESIDE
    for side = 0, exact and 0 or 2 do
        local f = side == 2 and -1 or side
        for _, id in ipairs(all) do
            local to, yards = Ray(net, id, ax + sx * f, ay + sy * f, bx + sx * f, by + sy * f)
            if to or not exact and yards >= len - R.BESIDE then return true end
        end
    end
    return false
end

local function Area(net, id)
    local X, Y, a, b, sum = net.X, net.Y, net.first[id], net.first[id + 1] - 1, 0
    local px, py = X[b], Y[b]
    for k = a, b do
        sum = sum + px * Y[k] - X[k] * py
        px, py = X[k], Y[k]
    end
    return sum / 2
end

-- The piece at the end of a way known point by point ({ wx, wy } each), and the one at its start: that tells the
-- floor. nil = it can't be walked.
function R.Trace(c, points)
    local net = R.nets[c]
    if not net or not points[2] then return nil end
    local last, first, least, area = nil, nil, huge, huge
    local only = points[1].map == R.TOWN
    for _, start in ipairs(Sort(net, Find(net, points[1].wx, points[1].wy, 2), true, only)) do
        local id, px, py, bad = start, points[1].wx, points[1].wy, 0
        for k = 2, #points do
            local p = points[k]
            local n = math.ceil(Dist(points[k - 1].wx, points[k - 1].wy, p.wx, p.wy) / 1.5)
            for i = 1, n do
                local x = points[k - 1].wx + (p.wx - points[k - 1].wx) * i / n
                local y = points[k - 1].wy + (p.wy - points[k - 1].wy) * i / n
                local to = Ray(net, id, px, py, x, y)
                if not to then
                    local near, off = Round(net, id, x, y, 5)
                    to, bad = off <= 2 and near or nil, bad + 1
                end
                id, px, py = to, x, y
                if not id then break end
            end
            if not id then break end
        end
        -- (over or under it may lie other ground: the floor the way fits best, else the one in smaller pieces. The ground
        -- of a hill over a town comes in large ones)
        if id and bad <= least then
            local size = Area(net, start)
            if R.LOW[points[1].map] and Under(net, start) then size = size - 1e6 end
            if bad < least or size < area then last, first, least, area = id, start, bad, size end
        end
    end
    return last, first
end

function R.Joins(c, ax, ay, bx, by)
    local net = R.nets[c]
    local all = net and Find(net, ax, ay, R.AT)
    return not all or not all[1] or Clear(net, all, ax, ay, bx, by)
end

-- The numbers of pieces hold as long as this stays the same.
function R.Age(c)
    return R.nets[c] and R.nets[c].age
end

-- True when we know the ground at a place and which floor it is on.
function R.Sure(map, x, y)
    local c, wx, wy = ns.Geo.World(map, x, y)
    local net = R.nets[c]
    if not net then return false end
    if Known(net, wx, wy) then return true end
    -- (all of them parts of one floor, next to each other?)
    local all, one, k = Find(net, wx, wy, 1.5), {}, 1
    local list = { all[1] }
    for _, id in ipairs(all) do one[id] = false end
    while list[k] do
        for i = net.first[list[k]], net.first[list[k] + 1] - 1 do
            local to = net.next[i]
            if to and one[to] == false and to ~= all[1] then one[to], list[#list + 1] = true, to end
        end
        k = k + 1
    end
    if #list < #all then return false end
    return all[1] ~= nil
end

-- True when one of these maps is a town whose lifts are joined with the ground.
function R.Lift(...)
    for i = 1, select("#", ...) do
        if select(i, ...) == 1458 then return true end
    end
    return false
end

-- True while a way over the ground to this piece is known, or it is straight there.
function R.Leads(goal)
    return goal ~= nil and R.last ~= nil and R.last.goal == goal and (R.last.way ~= nil or R.last.why == "free")
end

-- How many pieces lie at this place, one over the other?
function R.Floors(c, x, y)
    local net = R.nets[c]
    return net and #Find(net, x, y, 0) or 0
end

function R.Knows(c, ax, ay, bx, by)
    local net = R.nets[c]
    return net ~= nil and Find(net, ax, ay, R.GOAL)[1] ~= nil and Find(net, bx, by, R.GOAL)[1] ~= nil
end

-- (a new start: tests)
function R.Forget()
    R.last, here.c = nil, nil
    for _, net in pairs(R.nets) do net.shut = {} end
end

function R.Free(c, ax, ay, bx, by, exact)
    local net = R.nets[c]
    return not net or not Here(c, net, ax, ay) or Clear(net, here.all, ax, ay, bx, by, exact)
end

-- ------------------------------------------------------------------ against a wall all the same
function R.Tight()
    local l = R.last
    return l and l.tight and ns.Compat.Now() - l.tight < R.TIGHT or false
end

-- You ran against something on the way to the place x, y: what we know is wrong there, so not that way for a while.
function R.Shut(c, wx, wy, x, y)
    local net = R.nets[c]
    local n = net and Here(c, net, wx, wy)
    local l = R.last
    if not n or not l then return end
    if not R.Tight() then
        -- (first without looking ahead: from corner to corner)
        l.tight, l.way, l.none = ns.Compat.Now(), nil, nil
        return
    end
    -- (perhaps you are on another floor: one you didn't run into a wall on yet)
    local now, other = ns.Compat.Now(), {}
    here.wrong[n] = now
    for _, list in ipairs({ here.all, Floors(net, wx, wy, 1) }) do
        for _, id in ipairs(list) do
            if not here.wrong[id] or now - here.wrong[id] >= R.SHUT then other[#other + 1] = id end
        end
        if other[1] then break end
    end
    if other[1] then
        here.all = other
    else
        here.wrong = {}
        local at = l.on and l.on[n]
        local next = at and l.pieces[at + 1]
        if next then net.shut[min(next, n) * 1e7 + max(next, n)] = now end
    end
    l.way, l.none = nil, nil
end

-- True once when you have been running for STUCK seconds (or, to and fro, for TURNS) without getting anywhere.
local run, turns = {}, {}
function R.Stuck(wx, wy)
    local now = ns.Compat.Now()
    local _, speed = ns.Compat.RunSpeed()
    if (speed or 0) <= 0 or not run.x or Dist(run.x, run.y, wx, wy) > R.STUCK_YARDS then
        run.x, run.y, run.at = wx, wy, now
    elseif now - run.at >= R.STUCK then
        run.at, turns.at = now, now
        return true
    end
    if (speed or 0) <= 0 or not turns.x or Dist(turns.x, turns.y, wx, wy) > R.TURNS_YARDS then
        turns.x, turns.y, turns.at = wx, wy, now
    elseif now - turns.at >= R.TURNS then
        turns.at = now
        return true
    end
    return false
end

-- ------------------------------------------------------------------ the way over the ground
-- The nearest open pieces first, by a heap of { cost, piece }.
local function Push(heap, cost, id)
    local k = #heap + 1
    while k > 1 do
        local up = floor(k / 2)
        if heap[up][1] <= cost then break end
        heap[k], k = heap[up], up
    end
    heap[k] = { cost, id }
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

local function Work(n)
    R.work = R.work + n
    if R.work >= (R.last and R.last.point and 1 or R.FIRST) * R.BUDGET then coroutine.yield() end
end

-- fn(other piece, the open edge from ux, uy to vx, vy) for every way out of a piece
local function Ways(net, id, fn)
    local X, Y, next = net.X, net.Y, net.next
    local a, b = net.first[id], net.first[id + 1] - 1
    for k = a, b do
        local to = next[k]
        if to and not Shut(net, id, to) then
            local n = k < b and k + 1 or a
            fn(to, X[k], Y[k], X[n], Y[n])
        end
    end
    for _, join in ipairs(net.joins[id] or {}) do
        local to = Other(net, join)
        if to and not Shut(net, id, to) then fn(to, join.ux, join.uy, join.vx, join.vy) end
    end
end

-- The corners a thread has that is pulled tight through the open edges, from x, y to tx, ty: { { x, y, piece } ... }, the
-- piece = the number in the row of pieces.
local function Pulled(x, y, tx, ty, gates)
    local way = { { x, y, 1 } }
    local n = #gates + 1
    gates[n] = { tx, ty, tx, ty }
    local function Cross(ax, ay, bx, by, cx, cy) return (bx - ax) * (cy - ay) - (by - ay) * (cx - ax) end
    local px, py = x, y
    local lx, ly, rx, ry, li, ri = x, y, x, y, 0, 0
    local k, turns = 1, 0
    while k <= n and turns < 20 * n + 100 do
        turns = turns + 1
        local g = gates[k]
        local gx, gy, hx, hy = g[1], g[2], g[3], g[4]   -- left, right
        local again
        if Cross(px, py, rx, ry, hx, hy) >= 0 then
            if (px == rx and py == ry) or Cross(px, py, lx, ly, hx, hy) < 0 then
                rx, ry, ri = hx, hy, k
            else
                px, py, again = lx, ly, li
            end
        end
        if not again and Cross(px, py, lx, ly, gx, gy) <= 0 then
            if (px == lx and py == ly) or Cross(px, py, rx, ry, gx, gy) > 0 then
                lx, ly, li = gx, gy, k
            else
                px, py, again = rx, ry, ri
            end
        end
        if again then
            local w = way[#way]
            if Dist(w[1], w[2], px, py) > 0.05 then way[#way + 1] = { px, py, again + 1 } end
            lx, ly, rx, ry, li, ri = px, py, px, py, again, again
            k = again
        end
        k = k + 1
    end
    way[#way + 1] = { tx, ty, n }
    return way
end

-- Is the place cut off, with only a little ground of its own? Then there is no need to look everywhere.
local function Island(net, goals, starts, most)
    local own, had, k, island = {}, {}, 1, true
    for id in pairs(goals) do own[#own + 1], had[id] = id, true end
    while own[k] and island do
        Ways(net, own[k], function(to)
            if starts[to] or #own > most then island = false end
            if not had[to] then own[#own + 1], had[to] = to, true end
        end)
        k = k + 1
        Work(1)
    end
    return island
end

-- The way from x, y to tx, ty: its corners and its pieces, or nil when there is none. all = the pieces you may be on (floors
-- over each other), the likely one first: another one only when the way from there is much shorter, or the only one.
local function Search(net, all, x, y, tx, ty, low, goal, near, most)
    local goals = near
    if not goals then
        local to = goal and { goal } or Places(net, tx, ty, low)
        if not to[1] then return nil end
        goals = {}
        for _, id in ipairs(to) do goals[id] = true end
    end
    local cost, from, done, heap = {}, {}, {}, {}
    local PX, PY, gate = {}, {}, {}
    local starts, at = {}, false
    for k, n in ipairs(all) do
        if not cost[n] then
            cost[n], PX[n], PY[n], starts[n] = (k - 1) * R.OTHER, x, y, true
            at = at or goals[n]
            Push(heap, cost[n] + Dist(x, y, tx, ty), n)
        end
    end
    local last
    for k = 1, most or R.MOST do
        if not heap[1] or (k == R.LOCAL or k == 5 * R.LOCAL or k == 25 * R.LOCAL)
            and not at and Island(net, goals, starts, k * R.ISLAND) then break end
        local id = Pop(heap)
        if not done[id] then
            done[id] = true
            if goals[id] then
                last = id
                if near then _, tx, ty = Off(net, id, tx, ty) end
                break
            end
            local px, py, base = PX[id], PY[id], cost[id]
            local slow = net.wet[id] and R.SWIM or 1
            Work(1)
            Ways(net, id, function(to, ux, uy, vx, vy)
                if done[to] then return end
                -- through the edge where the straight line to the goal goes, or as near to that as it is open
                local ex, ey, dx, dy = vx - ux, vy - uy, tx - px, ty - py
                local d = dx * ey - dy * ex
                local len = sqrt(ex * ex + ey * ey)
                local u
                if d > 1e-6 or d < -1e-6 then
                    u = ((px - ux) * dy - (py - uy) * dx) / (ex * dy - ey * dx)
                    if ((ux - px) * ey - (uy - py) * ex) / d < 0 then u = nil end
                end
                u = u or ((px - ux) * ex + (py - uy) * ey) / max(0.01, len * len)
                local room = min(0.5, R.ROOM / max(0.01, len))
                u = max(room, min(1 - room, u))
                local gx, gy = ux + ex * u, uy + ey * u
                -- (a gap you hardly fit through counts as a way round: a door is better)
                local g = base + slow * sqrt((gx - px) ^ 2 + (gy - py) ^ 2) + max(0, R.GAP - len) * R.SQUEEZE
                if not cost[to] or g < cost[to] then
                    cost[to], from[to], PX[to], PY[to] = g, id, gx, gy
                    gate[to] = { ux, uy, vx, vy }
                    Push(heap, g + sqrt((gx - tx) ^ 2 + (gy - ty) ^ 2), to)
                end
            end)
        end
    end
    if not last then return nil, not heap[1] and done or nil end
    local pieces, gates = {}, {}
    local k = last
    while k do
        table.insert(pieces, k)
        k = from[k]
    end
    for i = 1, floor(#pieces / 2) do pieces[i], pieces[#pieces + 1 - i] = pieces[#pieces + 1 - i], pieces[i] end
    for i = 2, #pieces do
        local g = gate[pieces[i]]
        local ux, uy, vx, vy = g[1], g[2], g[3], g[4]
        local len = Dist(ux, uy, vx, vy)
        local room = min(0.5, R.ROOM / max(0.01, len))
        local ex, ey = (vx - ux) * room, (vy - uy) * room
        -- (the corners of a piece go round it one way, so out of it the second end of an edge is always on the same side)
        gates[i - 1] = { vx - ex, vy - ey, ux + ex, uy + ey }
    end
    return Pulled(x, y, tx, ty, gates), pieces
end

-- yards along the way at each of its corners; the place so many yards along
local function Sums(way)
    local sum = { 0 }
    for k = 2, #way do sum[k] = sum[k - 1] + Dist(way[k - 1][1], way[k - 1][2], way[k][1], way[k][2]) end
    return sum
end
local function Along(way, sum, s)
    for k = 2, #way do
        if s <= sum[k] and sum[k] > sum[k - 1] then
            local u = max(0, s - sum[k - 1]) / (sum[k] - sum[k - 1])
            return way[k - 1][1] + (way[k][1] - way[k - 1][1]) * u, way[k - 1][2] + (way[k][2] - way[k - 1][2]) * u
        end
    end
    return way[#way][1], way[#way][2]
end

-- Back to a way you left a little, or that was looked for while you walked on: from x, y to a corner of it further on, and
-- then as it goes on. nil when that isn't close by.
local function Joined(net, way, pieces, x, y, low)
    local sum = Sums(way)
    local near, s = huge, 0
    for k = 2, #way do
        local ax, ay, bx, by = way[k - 1][1], way[k - 1][2], way[k][1], way[k][2]
        local d2 = (bx - ax) ^ 2 + (by - ay) ^ 2
        local u = d2 > 0 and max(0, min(1, ((x - ax) * (bx - ax) + (y - ay) * (by - ay)) / d2)) or 0
        local d = Dist(x, y, ax + (bx - ax) * u, ay + (by - ay) * u)
        if d < near then near, s = d, sum[k - 1] + sqrt(d2) * u end
    end
    -- (a short way is soon found anew)
    if near > R.REJOIN or sum[#way] - s < R.LONG then return nil end
    local to
    for k = 2, #way - 1 do
        if sum[k] >= s + R.OFF then to = k break end
    end
    if not to then return nil end
    local at = way[to][3]
    local first, row = Search(net, here.all, x, y, way[to][1], way[to][2], low, pieces[at], nil, R.LOCAL * 5)
    if not first or Sums(first)[#first] > sum[to] - s + 2 * near + R.OFF then return nil end
    first[#first] = nil
    for k = to, #way do first[#first + 1] = { way[k][1], way[k][2], way[k][3] - at + #row } end
    for k = at + 1, #pieces do row[#row + 1] = pieces[k] end
    return first, row
end

-- Free beside the line as well, so many yards on both sides?
local function Wide(net, n, wx, wy, x, y, wide)
    local len = max(0.1, Dist(wx, wy, x, y))
    local dx, dy = (x - wx) / len, (y - wy) / len
    for side = -wide, wide, 2 * wide do
        local px, py = wx - dy * side, wy + dx * side
        local from = Ray(net, n, wx, wy, px, py)
        -- (beside you is a wall already: then along it)
        if from and not Ray(net, from, px, py, x + (-dy * side - dx) * 0.9, y + (dx * side - dy) * 0.9) then return false end
    end
    return true
end

-- Can you see the spot so many yards along the way from here?
local function Sees(net, l, n, wx, wy, to, wide)
    local x, y = Along(l.way, l.sum, to)
    if Dist(wx, wy, x, y) > R.FAR then return false end
    local m = Ray(net, n, wx, wy, x, y)
    -- (on the floor the way has there, not over or under it)
    local at = m and l.on[m]
    if not at then return false end
    if wide > 0 and not Wide(net, n, wx, wy, x, y, wide) then return false end
    for k = 2, #l.way do
        if to <= l.sum[k] or k == #l.way then return at >= l.way[k - 1][3] - 1 and at <= l.way[k][3] + 1 end
    end
    return false
end

-- The furthest spot of the way that is in sight from here: x, y, the yards to walk, and true when that is its end.
local function Sight(net, l, n, wx, wy, moved, fresh)
    local way, sum = l.way, l.sum
    local len = sum[#way]
    -- where you are on it: never back
    local ahead = 40 + moved
    local near, least, s = huge, huge, l.s
    local on = l.on[n]
    for k = 2, #way do
        if sum[k] >= l.s and sum[k - 1] <= l.s + ahead and (not on or way[k - 1][3] <= on + 3 and way[k][3] >= on - 3) then
            local ax, ay, bx, by = way[k - 1][1], way[k - 1][2], way[k][1], way[k][2]
            local d2 = (bx - ax) ^ 2 + (by - ay) ^ 2
            local u = d2 > 0 and max(0, min(1, ((wx - ax) * (bx - ax) + (wy - ay) * (by - ay)) / d2)) or 0
            local at = min(sum[k - 1] + sqrt(d2) * u, max(sum[k - 1], l.s + ahead))
            u = d2 > 0 and (at - sum[k - 1]) / sqrt(d2) or 0
            local d = Dist(wx, wy, ax + (bx - ax) * u, ay + (by - ay) * u)
            -- (a way that goes to the foot of a ramp and comes back over it: you are not up there yet)
            local cost = d + max(0, at - l.s - 1.5 * moved - 1) * R.SKIP
            if cost < least and at >= l.s then least, near, s = cost, d, at end
        end
    end
    if near > R.OFF and not fresh then return nil end
    -- the furthest spot in sight, from far to near
    local tight = R.Tight()
    local most = min(len, s + (tight and R.NEXT or R.FAR * 1.5))
    if not tight and Dist(wx, wy, way[#way][1], way[#way][2]) <= R.FAR then most = len end
    local to, seen = nil, nil
    for turn = 1, 3 do
        local wide = turn == 1 and R.WIDE or turn == 2 and R.WIDE / 3 or 0
        to = most
        while not seen and to > s + (turn == 1 and R.CLOSE or turn == 2 and 1 or 0) do
            if Sees(net, l, n, wx, wy, to, wide) then seen = to end
            to = to - (to - s > 12 and 5 or 1)
        end
    end
    if not seen or seen < len and seen - s < 1 then
        -- (you are beside it, behind something: a new way from here, whose first corner is in sight. At a corner: on to
        -- the next one)
        if not fresh then return nil end
        seen = sum[2]
        for k = 2, #way do
            seen = sum[k]
            if Dist(wx, wy, way[k][1], way[k][2]) >= 1 then break end
        end
    end
    l.s = s
    -- the spot pointed at slides along the way, a few yards for each yard you walk, and never jumps to a new corner
    to = seen
    if l.to and l.to ~= seen then
        to = max(l.to - R.SLIDE * moved, min(l.to + R.SLIDE * moved, seen))
        to = max(to, s)
        local x, y = Along(way, sum, to)
        while to < seen and Dist(wx, wy, x, y) < R.CLOSE do
            to = min(to + 1, seen)
            x, y = Along(way, sum, to)
        end
        if to ~= seen and not Sees(net, l, n, wx, wy, to, 0) then to = seen end
    end
    local x, y = Along(way, sum, to)
    -- (never the spot you stand on)
    while to < len and Dist(wx, wy, x, y) < R.FEET do
        to = min(to + 0.5, len)
        x, y = Along(way, sum, to)
    end
    l.to = to
    return x, y, Dist(wx, wy, x, y) + len - to, to >= len
end

-- A place in the world as numbers on a map: world x runs with the map's y, world y with its x.
local function OnMap(map, wx, wy)
    local _, x0, y0 = ns.Geo.World(map, 0, 0)
    local _, x1, y1 = ns.Geo.World(map, 1, 1)
    if not x0 or not x1 or x0 == x1 or y0 == y1 then return nil end
    return (wy - y0) / (y1 - y0), (wx - x0) / (x1 - x0)
end

-- One look further in a search. at.done = it is over, at.way = what it found (false = no way).
local function Go(at)
    R.work = 0
    local ok, way, pieces = coroutine.resume(at.go)
    if not ok then at.done, at.wrong = true, way
    elseif way ~= nil then at.done, at.way, at.pieces = true, way, pieces end
end

-- A long search goes on by itself between the arrow's looks: the way is there in a moment, not after ten seconds.
local function GoOn()
    if R.ticker then return end
    R.ticker = ns.Compat.Ticker(R.STEP, function()
        local at = R.last and R.last.search
        if at and not at.done and ns.Compat.Now() - at.now < 1 then return Go(at) end
        R.ticker:Cancel()
        R.ticker = nil
    end)
end

function R.Aim(map, x, y, to, goal)
    if not (to and to.map and to.x and to.y) then return nil end
    local c, wx, wy = ns.Geo.World(map, x, y)
    local ct, tx, ty = ns.Geo.World(to.map, to.x, to.y)
    local net = R.nets[c]
    if not c or c ~= ct or not net then return nil, "no map" end
    -- (over the Undercity you are under the sky)
    local indoors = ns.Compat.Indoors and ns.Compat.Indoors()
    local given = goal
    local under = R.LOW[map] and not (map == 1458 and indoors == false) or false
    if map == R.TOWN and not here.town then here.c = nil end
    here.low, here.town = under, map == R.TOWN
    local low = R.LOW[to.map]
    goal = goal or Known(net, tx, ty)
    local l = R.last
    if not l or l.c ~= c or l.map ~= map or l.goal ~= goal or Dist(l.tx, l.ty, tx, ty) > 0.5 then
        -- (until the way to the new place is found the arrow stays as it is)
        if net.read > R.TILES and not given then
            -- (after a long journey: what lies far behind you is read again when you come back)
            Empty(net)
            here.c = nil
            l = nil
            goal = Known(net, tx, ty)
        end
        local now = ns.Compat.Now()
        local old = l and l.c == c and l.looked and now - l.looked < 1 and l
        l = { c = c, map = map, tx = tx, ty = ty, goal = goal, point = old and (old.point or old.free), yards = old and old.yards, tight = old and old.tight }
        R.last = l
    elseif not l.search and l.wx and Dist(l.wx, l.wy, wx, wy) < R.MOVED and ns.Compat.Now() - l.looked < R.STILL then
        return l.point, l.point and l.yards or l.why
    end
    local moved = l.wx and Dist(l.wx, l.wy, wx, wy) or 0
    local now = ns.Compat.Now()
    l.looked, l.free = now, nil
    R.work = 0
    local n = Here(c, net, wx, wy)
    if not n then
        l.wx, l.wy, l.point, l.why = wx, wy, nil, "no map"
        return nil, l.why
    end
    local px, py, yards, all
    if l.way and not l.search then px, py, yards, all = Sight(net, l, n, wx, wy, moved) end
    if not px then
        local at = Ray(net, n, wx, wy, tx, ty)
        if at and (not goal or at == goal) and (goal or not low or Places(net, tx, ty, low)[1] == at) and Wide(net, n, wx, wy, tx, ty, R.WIDE / 3) then
            l.none, l.way, l.search, l.point, l.why = nil, nil, nil, nil, "free"
            l.free, l.yards = { map = to.map, x = to.x, y = to.y }, Dist(wx, wy, tx, ty)
            l.wx, l.wy = wx, wy
            return nil, l.why
        end
        if l.none and now - l.none < R.AGAIN and not l.search then
            l.wx, l.wy, l.point, l.why = wx, wy, nil, "none"
            return nil, l.why
        end
        local at = l.search
        if not at or now - at.now > R.AGAIN or Dist(at.x, at.y, wx, wy) > R.REJOIN then
            at = { now = now, x = wx, y = wy, go = coroutine.create(function()
                local way, pieces
                -- (not again and again: something may be in the way there)
                if l.way and not R.Tight() and not (l.joined and now - l.joined < R.TIGHT) then
                    way, pieces = Joined(net, l.way, l.pieces, wx, wy, low)
                    l.joined = now
                end
                if way then return way, pieces end
                pieces = nil
                -- (first to the floor the place is on, then from any floor here, then to any there)
                for turn = goal and (here.town and 1 or 2) or 2, goal and 3 or 2 do
                    if turn == 2 and here.town then
                        local had = {}
                        for _, id in ipairs(here.all) do had[id] = true end
                        for _, id in ipairs(Floors(net, wx, wy, 1)) do
                            if not had[id] then here.all[#here.all + 1] = id end
                        end
                    end
                    way, pieces = Search(net, here.all, wx, wy, tx, ty, low, turn < 3 and goal or nil)
                    if way then
                        -- (no good way from the floors before: you are on this one, then)
                        while here.all[2] and here.all[1] ~= pieces[1] do table.remove(here.all, 1) end
                        break
                    end
                end
                if not way and pieces then
                    -- (you are on something small that nothing leads to or from: from the ground beside it)
                    local best, from, fx, fy = huge, nil, nil, nil
                    for id in pairs(Within(net, wx, wy, R.GOAL) or {}) do
                        local d, ex, ey = Off(net, id, wx, wy)
                        if not pieces[id] and d < best then best, from, fx, fy = d, id, ex, ey end
                    end
                    pieces = nil
                    if from then way, pieces = Search(net, { from }, fx, fy, tx, ty, low, goal) end
                end
                if not way then
                    -- (no way to the place itself: to the ground nearest to it)
                    for _, reach in ipairs(R.NEAR) do
                        local near = Within(net, tx, ty, reach)
                        if near and not near[here.all[1]] and Dist(wx, wy, tx, ty) > reach then
                            way, pieces = Search(net, here.all, wx, wy, tx, ty, low, goal, near)
                        end
                        if way then break end
                    end
                end
                -- (no way at all: perhaps you are not where we think, so the floors here are looked up anew)
                if not way then here.c = nil end
                -- (you walked on in the meantime)
                if way and here.c and Dist(here.x, here.y, wx, wy) > 2 then
                    local more, row = Joined(net, way, pieces, here.x, here.y, low)
                    if more then return more, row end
                end
                return way or false, pieces
            end) }
            l.search = at
        end
        if not at.done then Go(at) end
        local way, pieces = at.way, at.pieces
        if at.wrong then
            l.search = nil
            error(at.wrong, 0)
        end
        if not at.done then
            GoOn()
            -- (not done yet: on as before for this moment)
            at.now = now
            l.wx, l.wy = wx, wy
            return l.point, l.point and l.yards or "search"
        end
        l.search, l.way, l.none = nil, way or nil, not way and now or nil
        if not way then
            l.wx, l.wy, l.point, l.why = wx, wy, nil, "none"
            return nil, l.why
        end
        l.s, l.to, l.sum, l.pieces, l.on = 0, nil, Sums(way), pieces, {}
        for k, id in ipairs(pieces) do l.on[id] = k end
        px, py, yards, all = Sight(net, l, Here(c, net, wx, wy) or n, wx, wy, moved, true)
    end
    l.wx, l.wy, l.point, l.yards, l.why = wx, wy, nil, nil, "free"
    if not px or all then
        l.free = all and { map = to.map, x = to.x, y = to.y } or nil
        l.yards = all and Dist(wx, wy, tx, ty) or nil
        return nil, l.why
    end
    -- back to numbers on the map, yours or (past its edge) the one of the place, the one you came from or the one around it
    if R.map ~= map then R.map, R.before = map, R.map end
    for _, m in ipairs({ map, to.map, R.before or map, ns.Compat.MapParent and ns.Compat.MapParent(map) or map }) do
        local cm = ns.Geo.World(m, 0, 0)
        local mx, my
        if cm == c then mx, my = OnMap(m, px, py) end
        if mx and mx >= 0 and mx <= 1 and my >= 0 and my <= 1 then
            l.point = { map = m, x = mx, y = my, wc = c, wx = px, wy = py }
            break
        end
    end
    if not l.point then
        -- (on none of them: as far as your map goes)
        local mx, my = OnMap(map, px, py)
        for u = 0.9, 0.1, -0.1 do
            local ex, ey = x + ((mx or x) - x) * u, y + ((my or y) - y) * u
            if mx and ex >= 0 and ex <= 1 and ey >= 0 and ey <= 1 then
                l.point = { map = map, x = ex, y = ey, wc = c, wx = wx + (px - wx) * u, wy = wy + (py - wy) * u }
                break
            end
        end
    end
    if not l.point then
        l.why = "no map"
        return nil, l.why
    end
    l.yards = yards
    return l.point, yards
end
