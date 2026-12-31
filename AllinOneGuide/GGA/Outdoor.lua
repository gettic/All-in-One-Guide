-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Outdoor: where the player is, how far the target is, and which way it lies.

local _, addon = ...
local ns = addon.GGA

local HOLD = 1.5 -- seconds the last good reading is kept when the game gives none

-- The game can hide a value from addons. Doing maths on a hidden value is an error.
function ns.Readable(v)
    if issecretvalue and issecretvalue(v) then return false end
    return v ~= nil
end
local readable = ns.Readable

-- Map position (0 to 1) to world position in yards.
-- World x grows to the north and world y grows to the west.
-- A map that has no world position of its own is measured on the larger map around it.
function ns.MapToWorld(map, x, y)
    while readable(map) and map > 0 do
        local continent, world = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(x, y))
        if readable(continent) and readable(world) then
            local north, west = world:GetXY()
            if readable(north) and readable(west) then return continent, north, west end
        end
        local info = C_Map.GetMapInfo(map)
        local parent = info and info.parentMapID
        if not parent or parent <= 0 or not C_Map.GetMapRectOnMap then return end
        local left, right, top, bottom = C_Map.GetMapRectOnMap(map, parent)
        if not readable(left) or not readable(bottom) or left == right or top == bottom then return end
        x, y = left + x * (right - left), top + y * (bottom - top)
        map = parent
    end
end

-- The player's map and position on it. Small maps such as caves may have no
-- position, so this tries each larger map in turn.
function ns.PlayerMapPosition()
    local map = C_Map.GetBestMapForUnit("player")
    while readable(map) and map > 0 do
        local pos = C_Map.GetPlayerMapPosition(map, "player")
        if readable(pos) then
            local x, y = pos:GetXY()
            -- The game may answer 0, 0 when it has no position.
            if readable(x) and readable(y) and (x ~= 0 or y ~= 0) and ns.MapToWorld(map, x, y) then
                return map, x, y
            end
        end
        local info = C_Map.GetMapInfo(map)
        map = info and info.parentMapID
    end
end

local LEAVE = 3 -- yards past the arrival distance before "You're here" goes away

local TURN = 0.35 -- seconds in which the arrow makes about two thirds of a small turn, so it stays calm on the way
local QUICK = 0.1 -- the same for a big turn: a corner, a door, a new place
local SMALL, BIG = math.rad(12), math.rad(40)
local FASTEST = math.rad(330) -- a second: you still see it turn, it never jumps
local NEAR = 1    -- yards: this close, the direction means nothing, so the arrow keeps the last one

-- The arrow turns to a new direction smoothly. Your own turning is never delayed.
local shown, shownAt
local function calm(angle, distance)
    local now = GetTime()
    local passed = shownAt and now - shownAt
    shownAt = now
    if not shown or passed > 0.5 then
        shown = angle
    elseif distance > NEAR then
        local turn = (angle - shown + math.pi) % (2 * math.pi) - math.pi
        local size = math.abs(turn)
        local quick = math.max(0, math.min(1, (size - SMALL) / (BIG - SMALL)))
        local step = math.min(size * (1 - math.exp(-passed / (TURN + (QUICK - TURN) * quick))), FASTEST * passed)
        shown = shown + (turn < 0 and -step or step)
    end
    return shown
end

local messages = {
    arrived = "You're here",
    continent = "Target is on another continent",
    instance = "No route for this dungeon",
    noposition = "Position not available here",
}

local function hidden(state)
    return { state = state, message = messages[state] }
end

function ns.Measure(entry)
    if entry.checkpoints then return ns.MeasureRoute(entry) end

    local map, x, y = ns.PlayerMapPosition()
    local facing = GetPlayerFacing()
    if not map or not readable(facing) then
        if IsInInstance() then return hidden("instance") end
        -- One missing reading must not make the arrow blink.
        if entry.good and GetTime() - entry.goodAt < HOLD then return entry.good end
        return hidden("noposition")
    end
    if not entry.continent then
        entry.continent, entry.north, entry.west = ns.MapToWorld(entry.map, entry.x, entry.y)
        if not entry.continent then return hidden("noposition") end
    end

    local continent, north, west = ns.MapToWorld(map, x, y)
    if continent ~= entry.continent then
        entry.good = nil
        return hidden("continent")
    end

    local dNorth, dWest = entry.north - north, entry.west - west
    local distance = math.sqrt(dNorth * dNorth + dWest * dWest)
    if entry.reached and distance <= entry.arrive + LEAVE then
        local result = hidden("arrived")
        result.distance = distance
        return result
    end

    local aimNorth, aimWest, walk = ns.KnownWay(entry, north, west)
    if aimNorth then dNorth, dWest = aimNorth - north, aimWest - west end
    entry.goodAt = GetTime()
    entry.good = {
        state = "pointing",
        distance = distance,
        walk = walk,
        -- Facing is 0 at north and grows counterclockwise, and so does this
        -- angle and the texture's rotation.
        rotation = calm(math.atan2(dWest, dNorth), math.sqrt(dNorth * dNorth + dWest * dWest)) - facing,
    }
    return entry.good
end
