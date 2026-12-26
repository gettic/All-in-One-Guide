-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Dungeon: follows a route we wrote, one checkpoint at a time.
-- The game hides the player's position and facing inside dungeons, so the arrow
-- shows the checkpoint's own compass direction, with up as north.

local _, addon = ...
local ns = addon.GGA

local COMPASS = { N = 0, NW = 1, W = 2, SW = 3, S = 4, SE = 5, E = 6, NE = 7 }

local readable = ns.Readable

local function isID(v)
    return type(v) == "number" and v > 0 and v % 1 == 0
end

-- "Main Hall" or { "Main Hall", "Haupthalle" } becomes a lookup table.
local function roomLookup(room)
    if room == nil then return nil end
    if type(room) == "string" then room = { room } end
    if type(room) ~= "table" or #room == 0 then return nil, true end
    local names = {}
    for _, name in ipairs(room) do
        if type(name) ~= "string" or name == "" then return nil, true end
        names[name] = true
    end
    return names
end

-- Checks and copies a route, so later changes to the caller's table do nothing here.
-- Returns the entry, or nil and a reason.
function ns.ReadRoute(owner, route)
    if type(route) ~= "table" then return nil, "route must be a table" end
    if not isID(route.instance) then return nil, "route.instance must be an instance ID" end
    if type(route.checkpoints) ~= "table" or #route.checkpoints == 0 then
        return nil, "route.checkpoints must be a list with at least one checkpoint"
    end
    for _, key in ipairs({ "onCheckpoint", "onFinish" }) do
        if route[key] ~= nil and type(route[key]) ~= "function" then
            return nil, "route." .. key .. " must be a function"
        end
    end

    local checkpoints = {}
    for i, source in ipairs(route.checkpoints) do
        local where = "checkpoint " .. i
        if type(source) ~= "table" or type(source.text) ~= "string" then
            return nil, where .. " needs a text"
        end
        if source.direction ~= nil and not COMPASS[source.direction] then
            return nil, where .. " has a direction that is not N, NE, E, SE, S, SW, W or NW"
        end
        if source.boss ~= nil and not isID(source.boss) then
            return nil, where .. " has a boss that is not an encounter ID"
        end
        local rooms, badRoom = roomLookup(source.room)
        if badRoom then return nil, where .. " has a bad room name" end
        checkpoints[i] = {
            text = source.text,
            rotation = source.direction and COMPASS[source.direction] * math.pi / 4,
            rooms = rooms,
            boss = source.boss,
        }
    end

    local start = route.start or 1
    if not isID(start) or start > #checkpoints then
        return nil, "route.start must be the number of a checkpoint"
    end
    return {
        owner = owner, instance = route.instance, checkpoints = checkpoints, index = start,
        killed = {}, onCheckpoint = route.onCheckpoint, onFinish = route.onFinish,
    }
end

local function inside(entry)
    if not IsInInstance() then return false end
    local instance = select(8, GetInstanceInfo())
    return readable(instance) and instance == entry.instance
end

local function isDone(entry)
    local checkpoint = entry.checkpoints[entry.index]
    if checkpoint.boss and entry.killed[checkpoint.boss] then return true end
    if not checkpoint.rooms then return false end
    local room, minimap = GetSubZoneText(), GetMinimapZoneText()
    return readable(room) and checkpoint.rooms[room]
        or readable(minimap) and checkpoint.rooms[minimap] or false
end

local function step(entry)
    if entry.index == #entry.checkpoints then
        ns.Finish(entry, entry.onFinish)
        return false
    end
    entry.index = entry.index + 1
    ns.Refresh()
    if entry.onCheckpoint then ns.CallSafely(entry.onCheckpoint, entry.index) end
    return true
end

-- Moves past every checkpoint that is already done. The player may be standing in
-- the next room, or may have killed the next boss early.
function ns.Advance(entry)
    while ns.IsActive(entry) and inside(entry) and isDone(entry) do
        if not step(entry) then return end
    end
end

function ns.RouteNext(entry)
    if step(entry) then ns.Advance(entry) end
end

-- Going back stays put, even when that checkpoint is already done, so the player can
-- read it again. It moves on at the next room change, boss kill or Next.
function ns.RouteBack(entry)
    if entry.index == 1 then return false end
    entry.index = entry.index - 1
    ns.Refresh()
    if entry.onCheckpoint then ns.CallSafely(entry.onCheckpoint, entry.index) end
    return true
end

function ns.MeasureRoute(entry)
    if not inside(entry) then
        return { state = "outside", message = "Go into the dungeon to start" }
    end
    return {
        state = "route",
        message = string.format("%d of %d, approximate. Up is north.", entry.index, #entry.checkpoints),
        rotation = entry.checkpoints[entry.index].rotation,
    }
end

local watcher = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED",
    "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "ENCOUNTER_END" }) do
    watcher:RegisterEvent(event)
end
watcher:SetScript("OnEvent", function(_, event, id, _, _, _, success)
    local killed
    if event == "ENCOUNTER_END" then
        if not readable(id) or not readable(success) or success ~= 1 then return end
        killed = id
    end
    for _, entry in ipairs(ns.Routes()) do
        if killed and inside(entry) then entry.killed[killed] = true end
        ns.Advance(entry)
    end
end)
