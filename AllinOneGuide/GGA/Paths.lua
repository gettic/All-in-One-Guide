-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Paths: remembers the ways the player has walked, and leads along them.
-- The game tells addons nothing about walls. A way that was walked before is known
-- to be open, so when one goes to the target, the arrow follows it. Otherwise the
-- arrow points straight.
--
-- The game tells addons nothing about height either. Two walks that cross on the map may be
-- a bridge and the road under it, so a crossing alone never joins them. A walk joins a known
-- way only when the floor is clear:
--   * you keep to points you can walk to from where you just were
--   * outdoors, you walk along a known way for a while
--   * you go through a door you went through before, in the same direction
--   * you arrive or log in on the very same spot
-- Otherwise the walks stay apart, and the arrow never turns from one to the other.
--
-- GGAPaths holds one web of points per continent: north and west (yards), kind (a number for
-- the area and indoors), links (the points you can walk to from here) and arrivals (points
-- where a walk began). It holds places only, no names or times. GGAPlace is where this
-- character logged out.

local _, addon = ...
local ns = addon.GGA

local VERSION = 2         -- of a saved web; a web of another version is dropped
local SAMPLE_EVERY = 0.25 -- seconds
local SPACING = 6         -- yards between new points
local JOIN = 3.2          -- a linked point this close to your step is where you are
local JOIN_INSIDE = 1.5   -- the same indoors, where stairs run back beside themselves
local MAX_STEP = 30       -- a longer step is a teleport or a loading screen
local MAX_POINTS = 40000  -- in all continents together
local KEEP_POINTS = 30000 -- when nearly full at login, the oldest are dropped down to this
local LONG_FALL = 0.95    -- seconds; longer than a jump, so nobody can walk back up
local DROP = 0.5          -- the same when you fell without jumping

local BESIDE = 2          -- yards; this close to a known way counts as walking along it
local ALONG = 24          -- yards along a known way before it is the same way
local ALONG_UNSURE = 40   -- the same when you may still be on a balcony or a wall
local OFF_BALCONY = 40    -- yards outdoors after which you can come in by any known door
local OFF_WALL = 100      -- yards outdoors after which you are taken to be on the ground
local STRAIGHT = 0.95     -- a walk that bends more may be a ramp winding above itself
local DOOR = 4            -- yards between two passes through the same door
local SAME_SPOT = 1

local REACH_END = 25      -- yards from the last point to the target
local SAME_PLACE = 4      -- points this much further from the target than the nearest also count
local SAME_FLOOR = 9      -- those points are on one floor when the walk between them is this short
local TOGETHER = 10       -- outdoors, two ways this close to each other lead the same way
local OFF_TRAIL = 3       -- how much worse ground nobody walked counts
local TOO_FAR = 2.5       -- a way longer than this times the straight line is not used
local OPEN_FAR = 1.4      -- the same for a target on open ground, such as the next mob spot
local TURN_BACK = 25      -- yards along such a way after which it must not have led away from the target
local NEARLY_STRAIGHT = 1.1
local LOOK_AHEAD = 12     -- yards along the way that the arrow aims at ...
local LOOK_NEAR = 5       -- ... at least this far; further only while the way stays ...
local LOOK_BESIDE = 2     -- ... but only this far when you are more than ...
local BESIDE = 1.5        -- ... so many yards beside it
local BULGE = 1.5         -- ... this close to the straight line, so the arrow does not cut a corner
local NEXT = 6            -- a piece of the way more than so many yards further on ...
local FURTHER = 4         -- ... has to be up to this many yards nearer to be where you are
local LOST = 20           -- yards off the way before a new one is looked for
local PLAN_EVERY = 3      -- seconds
local LINE_OFF = 1.5      -- yards a drawn line may be beside the way

local CELL = 16
local grids = {}          -- continent -> cell -> list of points
local total = 0
local fallTime, fell, jumpedAt = 0, false, nil
local savedPlace          -- GGAPlace from the last session, until it is used

-- Where the player is in the web:
--   continent, id        the point
--   stepNorth, stepWest  the player's last position
--   walked               yards since the last point; on winding stairs that is more than
--                        the distance to it
--   first                the first point of the new way being walked, nil on a known way
--   outside              yards outdoors since you were last indoors or fell
--   along                known points beside the new way -> yards walked beside them
--   recent               the last few new points
local cursor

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

local function isInside(kind)
    return kind % 2 == 1
end

local function between(web, a, b)
    return distance(web.north[a], web.west[a], web.north[b], web.west[b])
end

-- The points you can walk to from one point in at most this many yards: id -> yards.
local function walkable(web, start, yards)
    local reached, queue, at = { [start] = 0 }, { start }, 1
    while queue[at] do
        local id = queue[at]
        at = at + 1
        for _, to in ipairs(web.links[id]) do
            local d = reached[id] + between(web, id, to)
            if d <= yards and (not reached[to] or d < reached[to]) then
                reached[to] = d
                queue[#queue + 1] = to
            end
        end
    end
    return reached
end

local function addPoint(web, continent, kind, north, west)
    local id = #web.north + 1
    web.north[id] = math.floor(north * 10 + 0.5) / 10
    web.west[id] = math.floor(west * 10 + 0.5) / 10
    web.kind[id] = kind
    web.links[id] = {}
    addToGrid(continent, id, north, west)
    total = total + 1
    return id
end

-- Puts you on a point that was there before this walk.
local function settle(web, id)
    cursor.id, cursor.first, cursor.walked = id, nil, 0
    cursor.along, cursor.recent = {}, {}
end

-- The point where this character logged out, if you still stand there.
local function loginPoint(web, continent, north, west)
    local place = savedPlace
    savedPlace = nil
    if type(place) ~= "table" or place.continent ~= continent or not place.id then return end
    for _, key in ipairs({ "north", "west", "pointNorth", "pointWest" }) do
        if type(place[key]) ~= "number" then return end
    end
    -- The last position is up to 1 yard old, because shorter moves are not followed.
    if distance(north, west, place.north, place.west) <= SAME_SPOT + 1
        and web.north[place.id] == place.pointNorth and web.west[place.id] == place.pointWest then
        return place.id
    end
end

-- A walk begins: after a login, a flight, a teleport or a boat.
local function arrive(web, continent, kind, north, west)
    cursor = { continent = continent, stepNorth = north, stepWest = west, outside = math.huge }
    local known = loginPoint(web, continent, north, west)
    for _, id in ipairs(web.arrivals) do
        if not known and web.kind[id] == kind
            and distance(north, west, web.north[id], web.west[id]) <= SAME_SPOT then
            known = id
        end
    end
    if known then return settle(web, known) end
    local id = addPoint(web, continent, kind, north, west)
    table.insert(web.arrivals, id)
    settle(web, id)
    cursor.first = id
end

-- The point nearest to your step, of those at most two links from where you were, or nil.
local function nextPoint(web, kind, north, west)
    local inside, from = isInside(kind), cursor.id
    local join = inside and JOIN_INSIDE or JOIN
    local found, best = nil, join
    local function try(id, yards)
        -- You cannot be at a point that is further than you walked. It is on the next floor.
        if yards > cursor.walked + join then return end
        -- Floors of a building may have names of their own, so indoors the area must match too.
        if inside and web.kind[id] ~= kind or isInside(web.kind[id]) ~= inside then return end
        local d = toSegment(web.north[id], web.west[id], cursor.stepNorth, cursor.stepWest, north, west)
        if d < best then found, best = id, d end
    end
    try(from, 0)
    for _, id in ipairs(web.links[from]) do
        local yards = between(web, from, id)
        try(id, yards)
        for _, further in ipairs(web.links[id]) do try(further, yards + between(web, id, further)) end
    end
    return found
end

-- The point behind a known door that you just went through, or nil.
local function sameDoor(web, kind, north, west)
    local from = cursor.id
    local goNorth, goWest = north - cursor.stepNorth, west - cursor.stepWest
    local found, best = nil, DOOR
    local all = {}
    local function try(near)
        if isInside(web.kind[near]) == isInside(kind) then return end
        for _, behind in ipairs(web.links[near]) do
            local dNorth, dWest = web.north[behind] - web.north[near], web.west[behind] - web.west[near]
            if web.kind[behind] == kind and dNorth * goNorth + dWest * goWest > 0 then
                local d = toSegment(north, west, web.north[near], web.west[near], web.north[behind], web.west[behind])
                if d <= DOOR then all[#all + 1] = behind end
                if d < best then found, best = behind, d end
            end
        end
    end
    -- A door close to where you were is on your floor. So is one you come to from outdoors,
    -- unless you were on a balcony or a wall just before.
    for near in pairs(walkable(web, from, SPACING * 1.5)) do try(near) end
    if not found and isInside(kind) and cursor.outside >= OFF_BALCONY then
        eachNear(cursor.continent, north, west, SPACING + DOOR, try)
        -- Doors above each other, such as one on a balcony: it could be either.
        local floor = found and walkable(web, found, SAME_FLOOR)
        for _, behind in ipairs(all) do
            if not floor[behind] then return end
        end
    end
    return found
end

-- The point of a known way outdoors that you have walked along for long enough, or nil.
local function sameWay(web, id, moved)
    local kind, north, west = web.kind[id], web.north[id], web.west[id]
    local along = {}
    if not isInside(kind) then
        local own = walkable(web, id, ALONG)
        eachNear(cursor.continent, north, west, SPACING, function(other)
            if own[other] or web.kind[other] ~= kind or between(web, id, other) > SPACING then return end
            for _, to in ipairs(web.links[other]) do
                if toSegment(north, west, web.north[other], web.west[other], web.north[to], web.west[to]) <= BESIDE then
                    along[other] = 0
                end
            end
        end)
    end
    local found, best = nil, cursor.outside < OFF_WALL and ALONG_UNSURE or ALONG
    for other in pairs(along) do
        -- It has to be the way that was beside your last point too.
        for before in pairs(walkable(web, other, SPACING * 3)) do
            local yards = cursor.along[before]
            if yards then along[other] = math.max(along[other], yards + moved) end
        end
        if along[other] >= best then found, best = other, along[other] end
    end
    cursor.along = along

    local recent = cursor.recent
    recent[#recent + 1] = id
    if #recent > ALONG / SPACING + 1 then table.remove(recent, 1) end
    local walked = 0
    for i = 2, #recent do walked = walked + between(web, recent[i - 1], recent[i]) end
    if found and between(web, recent[1], id) >= walked * STRAIGHT then return found end
end

-- Your place in the web after one more step.
local function walkTo(continent, kind, north, west)
    local web = GGAPaths[continent]
    if not web then
        web = { v = VERSION, north = {}, west = {}, kind = {}, links = {}, arrivals = {} }
        GGAPaths[continent] = web
    end
    if total >= MAX_POINTS then return ns.ForgetPlace() end
    if not cursor then return arrive(web, continent, kind, north, west) end

    local moved = distance(north, west, cursor.stepNorth, cursor.stepWest)
    cursor.walked = cursor.walked + moved

    local from = cursor.id
    local id = not fell and nextPoint(web, kind, north, west)
    local doorway = isInside(kind) ~= isInside(web.kind[from])
    local door = not id and not fell and doorway and sameDoor(web, kind, north, west)
    cursor.outside = (isInside(kind) or fell) and 0 or cursor.outside + moved
    if id then
        if not cursor.first or id < cursor.first then
            settle(web, id)
        elseif id ~= from then -- back along the new way
            cursor.id, cursor.along, cursor.recent = id, {}, {}
        end
        cursor.walked = distance(north, west, web.north[id], web.west[id])
    elseif door then
        link(web, from, door)
        link(web, door, from)
        settle(web, door)
    elseif fell or doorway or cursor.walked >= SPACING then
        id = addPoint(web, continent, kind, north, west)
        link(web, from, id)
        if not fell then link(web, id, from) end
        fell = false
        cursor.id, cursor.first, cursor.walked = id, cursor.first or id, 0
        local known = sameWay(web, id, between(web, from, id))
        if known then
            link(web, id, known)
            link(web, known, id)
            settle(web, known)
        end
    end
    cursor.stepNorth, cursor.stepWest = north, west
end

local function isTrue(fn, ...)
    if not fn then return false end
    local value = fn(...)
    return readable(value) and value == true
end

-- One number for the area you are in and whether you are indoors.
local function kindOf(map)
    local area = GetMinimapZoneText()
    local number = map
    if readable(area) then
        for i = 1, #area do number = (number * 31 + area:byte(i)) % 1000000007 end
    end
    return number * 2 + (isTrue(IsIndoors) and 1 or 0)
end

-- Runs every frame, because a jump and a drop differ by a fraction of a second.
local function watchFall(elapsed)
    if not isTrue(IsFalling) then
        fallTime = 0
        return
    end
    if fallTime == 0 and jumpedAt and GetTime() - jumpedAt > 0.3 then jumpedAt = -math.huge end
    fallTime = fallTime + elapsed
    -- jumpedAt is nil when the game does not tell about jumps; then every fall may be one.
    if fallTime > (jumpedAt == -math.huge and DROP or LONG_FALL) then fell = true end
end

local function sample()
    if not ns.db.paths or UnitOnTaxi("player") or isTrue(UnitIsDeadOrGhost, "player")
        or isTrue(IsFlying) then
        return ns.ForgetPlace()
    end
    local map, x, y = ns.PlayerMapPosition()
    if not map then return ns.ForgetPlace() end
    local continent, north, west = ns.MapToWorld(map, x, y)

    if fallTime > 0 then return end -- wait for the landing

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
    walkTo(continent, kindOf(map), north, west)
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

-- The known points at the target, one group for each floor they may be on. A group is a
-- list of ends: id -> yards to the target.
local function endsAt(web, entry)
    local near, nearest = {}, REACH_END
    eachNear(entry.continent, entry.north, entry.west, REACH_END, function(id)
        local d = distance(web.north[id], web.west[id], entry.north, entry.west)
        near[#near + 1] = { id, d }
        nearest = math.min(nearest, d)
    end)
    table.sort(near, function(a, b) return a[2] < b[2] end)
    local groups, grouped = {}, {}
    for _, point in ipairs(near) do
        local id, d = point[1], point[2]
        if d <= REACH_END and d <= nearest + SAME_PLACE and not grouped[id] then
            for other in pairs(walkable(web, id, SAME_FLOOR)) do grouped[other] = true end
            local group = {}
            for other in pairs(walkable(web, id, REACH_END)) do
                local left = distance(web.north[other], web.west[other], entry.north, entry.west)
                if left <= REACH_END then group[other] = left end
            end
            groups[#groups + 1] = group
        end
    end
    return groups
end

-- How many points of a way also lead the way of another one. Outdoors, side by side is
-- enough. Indoors it has to be the same points.
local function sharedStart(web, ids, others)
    local at = 1
    for i, id in ipairs(ids) do
        local match
        for j = at, math.min(at + 10, #others) do
            local other = others[j]
            if other == id or not match and not isInside(web.kind[id]) and not isInside(web.kind[other])
                and between(web, id, other) <= TOGETHER then
                match = j
            end
        end
        if not match then return i - 1 end
        at = match
    end
    return #ids
end

-- Whether you and every known end of the way are outdoors.
local function allOutdoors(web, groups)
    if isInside(web.kind[cursor.id]) then return false end
    for _, group in ipairs(groups) do
        for id in pairs(group) do
            if isInside(web.kind[id]) then return false end
        end
    end
    return true
end

-- Whether a way starts by going away from the target.
local function leadsAway(way, entry)
    local yards = 0
    for i = 2, #way.north do
        yards = yards + distance(way.north[i - 1], way.west[i - 1], way.north[i], way.west[i])
        if yards >= TURN_BACK then
            return distance(way.north[i], way.west[i], entry.north, entry.west)
                > distance(way.north[1], way.west[1], entry.north, entry.west)
        end
    end
    return false
end

-- The shortest known way (A*), as { north = {...}, west = {...} } from the player to
-- the target, or nil. When the target may be on more than one floor, the way ends where
-- the ways to those floors part, and the arrow points straight from there.
local function plan(entry, north, west)
    local web = GGAPaths[entry.continent]
    -- Start where you stand in the web. Other points nearby may be behind a wall or on
    -- another floor.
    if not web or not cursor or cursor.continent ~= entry.continent then return end
    local groups = endsAt(web, entry)
    if #groups == 0 then return end
    local straight = distance(north, west, entry.north, entry.west)
    local limit = straight * TOO_FAR + 40
    local onOpenGround = entry.open and allOutdoors(web, groups)
    if onOpenGround then limit = straight * OPEN_FAR + 10 end

    local cost, from, heap, closed = {}, {}, {}, {}
    local function open(id, c, previous)
        if cost[id] and cost[id] <= c then return end
        cost[id], from[id] = c, previous
        local least = c + distance(web.north[id], web.west[id], entry.north, entry.west)
        if least <= limit then push(heap, least, id) end
    end
    open(cursor.id, distance(north, west, web.north[cursor.id], web.west[cursor.id]))

    local goals, costs = {}, {}
    local function worst()
        local most = 0
        for i = 1, #groups do most = math.max(most, costs[i] or math.huge) end
        return most
    end
    while #heap > 0 do
        local top = pop(heap)
        local id = top[2]
        if top[1] >= worst() then break end
        if not closed[id] then
            closed[id] = true
            for i, group in ipairs(groups) do
                local c = group[id] and cost[id] + group[id] * OFF_TRAIL
                if c and c < (costs[i] or math.huge) then goals[i], costs[i] = id, c end
            end
            for _, nextID in ipairs(web.links[id]) do
                if not closed[nextID] then open(nextID, cost[id] + between(web, id, nextID), id) end
            end
        end
    end

    local ways, shortest = {}, 1
    for i = 1, #groups do
        -- No known way to one of the floors: the target may be there.
        if not goals[i] then return end
        if costs[i] < costs[shortest] then shortest = i end
        local ids, id = {}, goals[i]
        while id do
            ids[#ids + 1] = id
            id = from[id]
        end
        for a = 1, math.floor(#ids / 2) do
            ids[a], ids[#ids + 1 - a] = ids[#ids + 1 - a], ids[a]
        end
        ways[i] = ids
    end
    local ids = ways[shortest]
    local shared = #ids
    for i, others in ipairs(ways) do
        if i ~= shortest then shared = math.min(shared, sharedStart(web, ids, others)) end
    end

    local way = { north = { north }, west = { west }, at = 1 }
    local length = 0
    local function add(n, w)
        local i = #way.north
        length = length + distance(way.north[i], way.west[i], n, w)
        way.north[i + 1], way.west[i + 1] = n, w
    end
    for i = 1, shared do add(web.north[ids[i]], web.west[ids[i]]) end
    add(entry.north, entry.west)
    if length > limit or length < straight * NEARLY_STRAIGHT then return end
    -- On open ground your own trail must not turn you round to a place in front of you.
    if onOpenGround and leadsAway(way, entry) then return end
    return way
end

-- Follows entry.way. Returns the place to aim at and the yards left, or nil when lost.
local function follow(entry, north, west)
    local way = entry.way
    local last = #way.north
    local best, at, part, least = math.huge, nil, nil, math.huge
    -- (a piece further on may be the other side of a wall: only when it is clearly nearer)
    local along = 0
    for i = way.at, math.min(way.at + 10, last - 1) do
        local d, t = toSegment(north, west, way.north[i], way.west[i], way.north[i + 1], way.west[i + 1])
        local c = d + math.max(0, math.min(FURTHER, 0.3 * (along - NEXT)))
        if c < least then best, at, part, least = d, i, t, c end
        along = along + distance(way.north[i], way.west[i], way.north[i + 1], way.west[i + 1])
    end
    if best > LOST then return end
    way.at = at

    local n = way.north[at] + part * (way.north[at + 1] - way.north[at])
    local w = way.west[at] + part * (way.west[at + 1] - way.west[at])
    local ahead, yards = LOOK_NEAR, best
    local aimNorth, aimWest
    -- the bends on the way to each place further ahead have to stay beside the straight line there
    -- (well beside the way: first back to it, there may be a door post in between)
    local far, pastN, pastW, passed = math.max(LOOK_BESIDE, LOOK_NEAR - math.max(0, best - BESIDE) * 1.5), { n }, { w }, 0
    do
        local fromN, fromW, i = n, w, at + 1
        while far < LOOK_AHEAD and i <= last do
            local length = distance(fromN, fromW, way.north[i], way.west[i])
            local step = math.max(length, 0.01)
            local try = math.min(LOOK_AHEAD, passed + step)
            if try > far then
                local toN = fromN + (try - passed) / step * (way.north[i] - fromN)
                local toW = fromW + (try - passed) / step * (way.west[i] - fromW)
                for k = 1, #pastN do
                    if toSegment(pastN[k], pastW[k], north, west, toN, toW) > BULGE then toN = nil break end
                end
                if not toN then break end
                far = try
            end
            passed = passed + length
            fromN, fromW = way.north[i], way.west[i]
            pastN[#pastN + 1], pastW[#pastW + 1] = fromN, fromW
            i = i + 1
        end
    end
    ahead = far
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
    if not ns.db or not ns.db.paths or entry.direct then return end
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

-- Marks the points of a way that a drawn line needs to stay within a yard or so of it.
local function simplify(way)
    local keep, stack = {}, { { 1, #way.north } }
    while #stack > 0 do
        local first, last = unpack(table.remove(stack))
        local most, at = LINE_OFF, nil
        for i = first + 1, last - 1 do
            local d = toSegment(way.north[i], way.west[i], way.north[first], way.west[first],
                way.north[last], way.west[last])
            if d > most then most, at = d, i end
        end
        if at then
            keep[at] = true
            stack[#stack + 1] = { first, at }
            stack[#stack + 1] = { at, last }
        end
    end
    return keep
end

local drawn -- an entry like the arrow's, for a place the arrow is not showing

-- See GGA:WayTo.
function ns.WayPoints(map, x, y, open, direct)
    local here, px, py = ns.PlayerMapPosition()
    if not here then return end
    local continent, north, west = ns.MapToWorld(here, px, py)
    local entry = ns.Current()
    if not entry or entry.checkpoints or not entry.continent or entry.map ~= map or entry.x ~= x or entry.y ~= y
        or entry.open ~= open or entry.direct ~= direct then
        entry = drawn
        if not entry or entry.map ~= map or entry.x ~= x or entry.y ~= y or entry.open ~= open
            or entry.direct ~= direct then
            entry = { map = map, x = x, y = y, open = open, direct = direct }
            entry.continent, entry.north, entry.west = ns.MapToWorld(map, x, y)
            drawn = entry
        end
    end
    if not entry.continent or entry.continent ~= continent or not ns.KnownWay(entry, north, west) then return end
    local way = entry.way
    way.keep = way.keep or simplify(way)
    local points = {}
    for i = way.at + 1, #way.north - 1 do
        if way.keep[i] then points[#points + 1] = { continent, way.north[i], way.west[i] } end
    end
    return points, way
end

-- ---------------------------------------------------------------- saved data and start

function ns.PathPoints()
    return total
end

function ns.ClearPaths()
    GGAPaths = {}
    drawn = nil
    grids, total = {}, 0
    ns.ForgetLogin()
    ns.ForgetPlace()
end

function ns.ForgetLogin()
    GGAPlace, savedPlace = nil, nil
end

-- Drops the oldest points of the largest web.
local function trim(drop)
    local continent, web
    for key, other in pairs(GGAPaths) do
        if not web or #other.north > #web.north then continent, web = key, other end
    end
    drop = math.min(drop, #web.north)
    local new = { v = VERSION, north = {}, west = {}, kind = {}, links = {}, arrivals = {} }
    for id = drop + 1, #web.north do
        local i = id - drop
        new.north[i], new.west[i], new.kind[i], new.links[i] = web.north[id], web.west[id], web.kind[id], {}
        for _, to in ipairs(web.links[id]) do
            if to > drop then table.insert(new.links[i], to - drop) end
        end
    end
    for _, id in ipairs(web.arrivals) do
        if id > drop then table.insert(new.arrivals, id - drop) end
    end
    GGAPaths[continent] = new
    if type(savedPlace) == "table" and savedPlace.continent == continent and type(savedPlace.id) == "number" then
        savedPlace.id = savedPlace.id - drop
    end
end

-- Drops anything that is not a whole web, so damaged saved data cannot cause errors.
local function goodWeb(web)
    if type(web) ~= "table" or web.v ~= VERSION or type(web.arrivals) ~= "table" then return false end
    for _, key in ipairs({ "north", "west", "kind", "links" }) do
        if type(web[key]) ~= "table" or #web[key] ~= #(web.north or {}) then return false end
    end
    for id, north in ipairs(web.north) do
        if type(north) ~= "number" or type(web.west[id]) ~= "number" or type(web.kind[id]) ~= "number"
            or type(web.links[id]) ~= "table" then
            return false
        end
        for _, to in ipairs(web.links[id]) do
            if not web.north[to] then return false end
        end
    end
    for _, id in ipairs(web.arrivals) do
        if not web.north[id] then return false end
    end
    return true
end

function ns.StartPaths()
    if type(GGAPaths) ~= "table" then GGAPaths = {} end
    savedPlace = GGAPlace
    local points = 0
    for continent, web in pairs(GGAPaths) do
        if goodWeb(web) then points = points + #web.north else GGAPaths[continent] = nil end
    end
    if points > MAX_POINTS * 0.9 then trim(points - KEEP_POINTS) end
    grids, total = {}, 0
    for continent, web in pairs(GGAPaths) do
        for id, north in ipairs(web.north) do addToGrid(continent, id, north, web.west[id]) end
        total = total + #web.north
    end

    if hooksecurefunc and JumpOrAscendStart then
        jumpedAt = -math.huge
        hooksecurefunc("JumpOrAscendStart", function() jumpedAt = GetTime() end)
    end

    local logout = CreateFrame("Frame")
    logout:RegisterEvent("PLAYER_LOGOUT")
    logout:SetScript("OnEvent", function()
        local web = cursor and GGAPaths[cursor.continent]
        GGAPlace = web and {
            continent = cursor.continent, id = cursor.id, north = cursor.stepNorth, west = cursor.stepWest,
            pointNorth = web.north[cursor.id], pointWest = web.west[cursor.id],
        } or nil
    end)

    local waited = 0
    CreateFrame("Frame"):SetScript("OnUpdate", function(_, elapsed)
        ns.Guarded(watchFall, elapsed)
        waited = waited + elapsed
        if waited < SAMPLE_EVERY then return end
        ns.Guarded(sample)
        waited = 0
    end)
end
