-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Checks: watches what the game lets GGA read while you play, and saves it.
-- It runs by itself. The game writes the results to disk on /reload or logout:
--   _forever_\WTF\Account\<account>\SavedVariables\AllinOneGuide.lua
-- It stores places, counts and boss IDs. It stores no character or player names.

local ADDON_NAME, addon = ...
local ns = addon.GGA

local SAMPLE_EVERY = 0.5 -- seconds
local MAX_LIST = 200     -- longest list kept
local STRAIGHT = 0.05    -- radians the player may turn and still count as going straight

local log

local function describe(v)
    if v == nil then return "nil" end
    if issecretvalue and issecretvalue(v) then return "secret" end
    return "ok"
end

local function count(group, key)
    group[key] = (group[key] or 0) + 1
end

local function addOnce(list, value)
    for _, v in ipairs(list) do
        if v == value then return end
    end
    if #list < MAX_LIST then list[#list + 1] = value end
end

-- "world", "world-combat", "party", "party-combat" and so on.
local function placeName()
    local inside, kind = IsInInstance()
    local place = inside and kind or "world"
    return InCombatLockdown() and place .. "-combat" or place
end

local last -- the previous sample, used to compare movement with facing

-- Walking forward should move the player the way they face, at the game's own
-- speed. This tests GGA's directions and yards without the player doing anything.
local function checkMovement(now, continent, north, west, facing)
    local previous = last
    last = { time = now, continent = continent, north = north, west = west, facing = facing }
    if not previous or previous.continent ~= continent or UnitOnTaxi("player") then return end
    if math.abs(previous.facing - facing) > STRAIGHT then return end

    local dNorth, dWest = north - previous.north, west - previous.west
    local yards = math.sqrt(dNorth * dNorth + dWest * dWest)
    local seconds = now - previous.time
    if yards < 1 or seconds <= 0 or yards > 50 then return end

    local off = math.deg(math.atan2(dWest, dNorth) - facing) % 360
    if off > 180 then off = 360 - off end
    -- Strafing and walking backwards land in the higher groups.
    count(log.movement, off <= 15 and "ahead" or off <= 60 and "diagonal"
        or off <= 120 and "sideways" or "behind")

    local speed = GetUnitSpeed("player")
    if describe(speed) == "ok" and speed > 0 then
        local ratio = yards / seconds / speed
        count(log.speed, ratio > 0.8 and ratio < 1.2 and "matches" or "differs")
    end
end

local function sample()
    local place = placeName()
    log.places[place] = log.places[place] or { samples = 0, position = {}, facing = {} }
    local entry = log.places[place]
    entry.samples = entry.samples + 1

    local map = C_Map.GetBestMapForUnit("player")
    local pos
    if describe(map) == "ok" then pos = C_Map.GetPlayerMapPosition(map, "player") end
    local x
    if ns.Readable(pos) then x = pos:GetXY() end
    count(entry.position, describe(x))

    local facing = GetPlayerFacing()
    count(entry.facing, describe(facing))

    if IsInInstance() then
        last = nil
        return
    end

    local bestMap, bestX, bestY = ns.PlayerMapPosition()
    if bestMap and describe(facing) == "ok" then
        local continent, north, west = ns.MapToWorld(bestMap, bestX, bestY)
        checkMovement(GetTime(), continent, north, west, facing)
    else
        last = nil
    end
end

local function dungeonLog()
    if not IsInInstance() then return end
    local name, _, _, _, _, _, _, instance = GetInstanceInfo()
    if describe(instance) ~= "ok" then return end
    log.dungeons[instance] = log.dungeons[instance] or { rooms = {}, bosses = {} }
    if describe(name) == "ok" then log.dungeons[instance].name = name end
    return log.dungeons[instance]
end

local function recordRoom()
    local dungeon = dungeonLog()
    if not dungeon then return end
    local room, minimap = GetSubZoneText(), GetMinimapZoneText()
    if describe(room) == "ok" and describe(minimap) == "ok" then
        addOnce(dungeon.rooms, room .. " | " .. minimap)
    else
        addOnce(dungeon.rooms, describe(room) .. " | " .. describe(minimap))
    end
end

local function recordBoss(id, name, _, _, success)
    local dungeon = dungeonLog()
    if not dungeon then return end
    if describe(id) ~= "ok" or describe(name) ~= "ok" or describe(success) ~= "ok" then
        addOnce(dungeon.bosses, "boss details not readable")
        return
    end
    addOnce(dungeon.bosses, string.format("%d | %s | %s", id, name,
        success == 1 and "killed" or "wiped"))
end

-- An error is saved as a result instead of being shown to the player many times a second.
function ns.Guarded(fn, ...)
    local ok, message = pcall(fn, ...)
    if not ok and log then
        addOnce(log.errors, describe(message) == "ok" and tostring(message) or "unreadable error")
    end
    return ok
end
local guarded = ns.Guarded

function ns.CheckArrived()
    if log then log.arrivals = log.arrivals + 1 end
end

-- The first few problems, for /gga status.
function ns.CheckErrors()
    local lines = {}
    for i = 1, math.min(3, log and #log.errors or 0) do lines[i] = log.errors[i] end
    return lines
end

function ns.CheckSummary()
    local dungeons, rooms = 0, 0
    for _, dungeon in pairs(log.dungeons) do
        dungeons = dungeons + 1
        rooms = rooms + #dungeon.rooms
    end
    local samples = 0
    for _, place in pairs(log.places) do samples = samples + place.samples end
    return string.format(
        "Checks: %d samples, %d ahead, %d arrivals, %d dungeons, %d rooms, %d errors. Type /reload to save.",
        samples, log.movement.ahead or 0, log.arrivals, dungeons, rooms, #log.errors)
end

local watcher = CreateFrame("Frame")
watcher:RegisterEvent("ADDON_LOADED")

local function start()
    local _, build = GetBuildInfo()
    if type(GGAChecks) ~= "table" or GGAChecks.gga ~= GGA.version or GGAChecks.build ~= build then
        GGAChecks = {
            gga = GGA.version, build = build, arrivals = 0,
            places = {}, movement = {}, speed = {}, dungeons = {}, errors = {},
        }
    end
    log = GGAChecks

    watcher:UnregisterEvent("ADDON_LOADED")
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED",
        "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "ENCOUNTER_END" }) do
        watcher:RegisterEvent(event)
    end

    local waited = 0
    watcher:SetScript("OnUpdate", function(_, elapsed)
        waited = waited + elapsed
        if waited < SAMPLE_EVERY then return end
        waited = 0
        guarded(sample)
    end)
end

watcher:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        if ... == ADDON_NAME then start() end
    elseif event == "ENCOUNTER_END" then
        guarded(recordBoss, ...)
    else
        guarded(recordRoom)
    end
end)
