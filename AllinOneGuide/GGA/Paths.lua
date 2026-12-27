-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Paths: remembers the ways the player has walked, and leads along them.
-- The game tells addons nothing about walls. A way that was walked before is known
-- to be open, so when one goes to the target, the arrow follows it. Otherwise the
-- arrow points straight.
--
-- GGAPaths holds one web of points per continent: north and west (yards), kind (map and
-- indoors) and links (the points you can walk to from here). It holds places only, no names or times.

local _, addon = ...
local ns = addon.GGA

local SAMPLE_EVERY = 0.25 -- seconds
local SPACING = 6         -- yards between new points
local JOIN = 3.2          -- a known point this close to your step is the same place
local MAX_STEP = 30       -- a longer step is a teleport or a loading screen
local MAX_POINTS = 40000  -- in all continents together
local LONG_FALL = 1       -- seconds; longer than a jump, so nobody can walk back up

local REACH_START = 15    -- yards from you to the first point
local REACH_END = 25      -- yards from the last point to the target
local OFF_TRAIL = 3       -- how much worse ground nobody walked counts
local TOO_FAR = 2.5       -- a way longer than this times the straight line is not used
local NEARLY_STRAIGHT = 1.1
local LOOK_AHEAD = 12     -- yards along the way that the arrow aims at
local LOST = 20           -- yards off the way before a new one is looked for
local PLAN_EVERY = 3      -- seconds

local CELL = 16
local grids = {}          -- continent -> cell -> list of points
local total = 0
local cursor              -- the point the player is at: { continent, id, north, west }
local fallTime, fell = 0, false

local readable = ns.Readable

local function distance(n1, w1, n2, w2)
    return math.sqrt((n1 - n2) ^ 2 + (w1 - w2) ^ 2)
end

-- How far a point is from the line between two others, and how far along it (0 to 1).
local function toSegment(n, w, n1, w1, n2, w2)
    local dn, dw = n2 - n1, w2 - w1
    local length = dn * dn + dw * dw
    local t = length > 0 and ((n - n1) * dn + (w - w1) * dw) / length or 0
    t = math.max(0, math.min(1, t))
    return distance(n, w, n1 + t * dn, w1 + t * dw), t
end

local function cellKey(row, column)
    return row * 100000 + column
end

local function addToGrid(continent, id, north, west)
    local grid = grids[continent] or {}
    grids[continent] = grid
    local key = cellKey(math.floor(north / CELL), math.floor(west / CELL))
    grid[key] = grid[key] or {}
    table.insert(grid[key], id)
end

-- Calls fn(id) for the points in the cells around a place.
local function eachNear(continent, north, west, reach, fn)
    local grid = grids[continent]
    if not grid then return end
    for row = math.floor((north - reach) / CELL), math.floor((north + reach) / CELL) do
        for column = math.floor((west - reach) / CELL), math.floor((west + reach) / CELL) do
            for _, id in ipairs(grid[cellKey(row, column)] or {}) do fn(id) end
        end
    end
end

local function link(web, from, to)
    local links = web.links[from]
    for _, id in ipairs(links) do
        if id == to then return end
    end
    links[#links + 1] = to
end

-- ---------------------------------------------------------------- remembering

function ns.ForgetPlace()
    cursor, fallTime, fell = nil, 0, false
end

-- Your place in the web after one more step.
local function walkTo(continent, kind, north, west)
    local web = GGAPaths[continent]
    if not web then
        web = { north = {}, west = {}, kind = {}, links = {} }
        GGAPaths[continent] = web
    end

    local fromNorth, fromWest = north, west
    if cursor then fromNorth, fromWest = cursor.stepNorth, cursor.stepWest end

    local found, best = nil, JOIN
    eachNear(continent, north, west, JOIN + MAX_STEP, function(id)
        if web.kind[id] ~= kind then return end
        local d = toSegment(web.north[id], web.west[id], fromNorth, fromWest, north, west)
        if d < best then found, best = id, d end
    end)

    if not found then
        if cursor and distance(north, west, web.north[cursor.id], web.west[cursor.id]) < SPACING then
            cursor.stepNorth, cursor.stepWest = north, west
            return
        end
        if total >= MAX_POINTS then return ns.ForgetPlace() end
        found = #web.north + 1
        web.north[found] = math.floor(north * 10 + 0.5) / 10
        web.west[found] = math.floor(west * 10 + 0.5) / 10
        web.kind[found] = kind
        web.links[found] = {}
        addToGrid(continent, found, north, west)
        total = total + 1
    end

    if cursor and cursor.id ~= found then
        link(web, cursor.id, found)
        if not fell then link(web, found, cursor.id) end
        fell = false
    end
    cursor = { continent = continent, id = found, stepNorth = north, stepWest = west }
end

local function isTrue(fn, ...)
    if not fn then return false end
    local value = fn(...)
    return readable(value) and value == true
end

local function sample(elapsed)
    if not ns.db.paths or UnitOnTaxi("player") or isTrue(UnitIsDeadOrGhost, "player")
        or isTrue(IsFlying) then
        return ns.ForgetPlace()
    end
    local map, x, y = ns.PlayerMapPosition()
    if not map then return ns.ForgetPlace() end
    local continent, north, west = ns.MapToWorld(map, x, y)

    if isTrue(IsFalling) then
        fallTime = fallTime + elapsed
        if fallTime > LONG_FALL then fell = true end
        return -- wait for the landing
    end
    fallTime = 0

    if cursor then
        local moved = distance(north, west, cursor.stepNorth, cursor.stepWest)
        if cursor.continent ~= continent or moved > MAX_STEP then
            ns.ForgetPlace()
        elseif moved > 1 then
            -- Moving without walking is a boat, a zeppelin or a tram.
            local speed = GetUnitSpeed("player")
            if readable(speed) and speed == 0 then return ns.ForgetPlace() end
        else
            return
        end
    end
    walkTo(continent, map * 2 + (isTrue(IsIndoors) and 1 or 0), north, west)
end

-- ---------------------------------------------------------------- finding a way

-- A list kept so that the lowest cost is always first.
local function push(heap, cost, id)
    local i = #heap + 1
    heap[i] = { cost, id }
    while i > 1 do
        local parent = math.floor(i / 2)
        if heap[parent][1] <= heap[i][1] then break end
        heap[parent], heap[i] = heap[i], heap[parent]
        i = parent
    end
end

local function pop(heap)
    local top, last = heap[1], table.remove(heap)
    if #heap == 0 then return top end
    heap[1] = last
    local i = 1
    while true do
        local child = i * 2
        if not heap[child] then break end
        if heap[child + 1] and heap[child + 1][1] < heap[child][1] then child = child + 1 end
        if heap[i][1] <= heap[child][1] then break end
        heap[i], heap[child] = heap[child], heap[i]
        i = child
    end
    return top
end

-- The shortest known way (A*), as { north = {...}, west = {...} } from the player to
-- the target, or nil.
local function plan(entry, north, west)
    local web = GGAPaths[entry.continent]
    if not web then return end
    local straight = distance(north, west, entry.north, entry.west)
    local limit = straight * TOO_FAR + 40

    local function left(id)
        return distance(web.north[id], web.west[id], entry.north, entry.west)
    end

    local ends = {}
    eachNear(entry.continent, entry.north, entry.west, REACH_END, function(id)
        local d = left(id)
        if d <= REACH_END then ends[id] = d * OFF_TRAIL end
    end)
    if not next(ends) then return end

    local cost, from, heap, closed = {}, {}, {}, {}
    local function open(id, c, previous)
        if cost[id] and cost[id] <= c then return end
        cost[id], from[id] = c, previous
        if c + left(id) <= limit then push(heap, c + left(id), id) end
    end

    -- Start where you stand in the web. Other points nearby may be behind a wall, so
    -- they are used only when you are not in the web.
    if cursor and cursor.continent == entry.continent then
        open(cursor.id, distance(north, west, web.north[cursor.id], web.west[cursor.id]))
    else
        eachNear(entry.continent, north, west, REACH_START, function(id)
            local d = distance(north, west, web.north[id], web.west[id])
            if d <= REACH_START then open(id, d * OFF_TRAIL) end
        end)
    end

    local goal, goalCost
    while #heap > 0 do
        local top = pop(heap)
        local id = top[2]
        if goalCost and top[1] >= goalCost then break end
        if not closed[id] then
            closed[id] = true
            if ends[id] and (not goalCost or cost[id] + ends[id] < goalCost) then
                goal, goalCost = id, cost[id] + ends[id]
            end
            for _, nextID in ipairs(web.links[id]) do
                if not closed[nextID] then
                    open(nextID, cost[id] + distance(web.north[id], web.west[id],
                        web.north[nextID], web.west[nextID]), id)
                end
            end
        end
    end
    if not goal then return end

    local ids = {}
    while goal do
        table.insert(ids, 1, goal)
        goal = from[goal]
    end
    local way = { north = { north }, west = { west }, at = 1 }
    local length = 0
    local function add(n, w)
        local i = #way.north
        length = length + distance(way.north[i], way.west[i], n, w)
        way.north[i + 1], way.west[i + 1] = n, w
    end
    for _, id in ipairs(ids) do add(web.north[id], web.west[id]) end
    add(entry.north, entry.west)
    if length > limit or length < straight * NEARLY_STRAIGHT then return end
    return way
end

-- Follows entry.way. Returns the place to aim at and the yards left, or nil when lost.
local function follow(entry, north, west)
    local way = entry.way
    local last = #way.north
    local best, at, part = math.huge, nil, nil
    for i = way.at, math.min(way.at + 10, last - 1) do
        local d, t = toSegment(north, west, way.north[i], way.west[i], way.north[i + 1], way.west[i + 1])
        if d < best then best, at, part = d, i, t end
    end
    if best > LOST then return end
    way.at = at

    local n = way.north[at] + part * (way.north[at + 1] - way.north[at])
    local w = way.west[at] + part * (way.west[at + 1] - way.west[at])
    local ahead, yards = LOOK_AHEAD, best
    local aimNorth, aimWest
    for i = at + 1, last do
        local length = distance(n, w, way.north[i], way.west[i])
        if not aimNorth and length >= ahead and length > 0 then
            aimNorth = n + ahead / length * (way.north[i] - n)
            aimWest = w + ahead / length * (way.west[i] - w)
        end
        ahead, yards = ahead - length, yards + length
        n, w = way.north[i], way.west[i]
    end
    return aimNorth or entry.north, aimWest or entry.west, yards
end

-- Where the arrow should aim to follow a known way, and the yards along it. Returns nil
-- when the arrow should point straight.
function ns.KnownWay(entry, north, west)
    if not ns.db or not ns.db.paths then return end
    if entry.way then
        local aimNorth, aimWest, yards = follow(entry, north, west)
        if aimNorth then return aimNorth, aimWest, yards end
        entry.way = nil
    end
    local now = GetTime()
    if entry.nextPlan and now < entry.nextPlan then return end
    entry.nextPlan = now + PLAN_EVERY
    entry.way = plan(entry, north, west)
    if entry.way then return follow(entry, north, west) end
end

-- ---------------------------------------------------------------- saved data and start

function ns.PathPoints()
    return total
end

function ns.ClearPaths()
    GGAPaths = {}
    grids, total = {}, 0
    ns.ForgetPlace()
end

-- Drops anything that is not a whole web, so damaged saved data cannot cause errors.
local function goodWeb(web)
    if type(web) ~= "table" then return false end
    for _, key in ipairs({ "north", "west", "kind", "links" }) do
        if type(web[key]) ~= "table" or #web[key] ~= #(web.north or {}) then return false end
    end
    for id, north in ipairs(web.north) do
        if type(north) ~= "number" or type(web.west[id]) ~= "number" or type(web.links[id]) ~= "table" then
            return false
        end
        for _, to in ipairs(web.links[id]) do
            if not web.north[to] then return false end
        end
    end
    return true
end

function ns.StartPaths()
    if type(GGAPaths) ~= "table" then GGAPaths = {} end
    grids, total = {}, 0
    for continent, web in pairs(GGAPaths) do
        if goodWeb(web) then
            for id, north in ipairs(web.north) do addToGrid(continent, id, north, web.west[id]) end
            total = total + #web.north
        else
            GGAPaths[continent] = nil
        end
    end

    local waited = 0
    CreateFrame("Frame"):SetScript("OnUpdate", function(_, elapsed)
        waited = waited + elapsed
        if waited < SAMPLE_EVERY then return end
        ns.Guarded(sample, waited)
        waited = 0
    end)
end
