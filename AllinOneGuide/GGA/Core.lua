-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Gettic's Guide Arrow (GGA)
-- Core: the commands other addons call, who owns which target, and slash commands.

local ADDON_NAME, addon = ...

-- Everything GGA shares between its files is in this one table, so it can live inside another addon.
local ns = {}
addon.GGA = ns
ns.FOLDER = "Interface\\AddOns\\" .. ADDON_NAME .. "\\GGA\\" -- where Arrow.tga is

GGA = { version = "0.5.6" }

local DEFAULT_ARRIVE = 10 -- yards

-- One entry per owner, in the order the owners first asked. The last one is shown.
local entries = {}

local function isNumber(v)
    return type(v) == "number" and v == v
end

local function indexOf(owner)
    for i, entry in ipairs(entries) do
        if entry.owner == owner then return i end
    end
end

function ns.Current()
    return entries[#entries]
end

-- Calls another addon's function. If it fails, the game reports the error and GGA keeps running.
function ns.CallSafely(fn, ...)
    local args, n = { ... }, select("#", ...)
    xpcall(function() fn(unpack(args, 1, n)) end, geterrorhandler())
end

local function isOwner(owner)
    return type(owner) == "string" and owner ~= ""
end

-- An owner's new target or route takes the place of its old one, so an owner that
-- updates often does not push another owner's target aside.
local function show(entry)
    local old = indexOf(entry.owner)
    entries[old or #entries + 1] = entry
    ns.Refresh()
end

function ns.IsActive(entry)
    local i = indexOf(entry.owner)
    return i ~= nil and entries[i] == entry
end

-- A copy, because moving along a route can change the list.
function ns.Routes()
    local routes = {}
    for _, entry in ipairs(entries) do
        if entry.checkpoints then routes[#routes + 1] = entry end
    end
    return routes
end

-- Points the arrow at one place outdoors.
-- target = { map, x, y (0 to 100), title, arrive (yards), onArrive, keep, open, direct }
-- The target goes away on arrival. With keep = true it remains, showing "You're here",
-- until the owner sets another or clears it. onArrive runs once either way.
-- open = true is for a place on open ground, such as a mob spot: outdoors the arrow then
-- follows ways walked before only when they are not much longer than the straight line.
-- direct = true never follows ways walked before, such as inside a house whose doors and
-- stairs the owner knows.
-- left = yards still to walk, shown in place of the straight distance, for an owner that leads
-- along a way of its own and moves the target ahead of the player.
-- Returns true, or nil and a reason.
function GGA:SetTarget(owner, target)
    if not isOwner(owner) then
        return nil, "owner must be the name of your addon"
    end
    if type(target) ~= "table" then
        return nil, "target must be a table"
    end
    if not isNumber(target.map) or not C_Map.GetMapInfo(target.map) then
        return nil, "target.map is not a known map ID"
    end
    if not isNumber(target.x) or not isNumber(target.y)
        or target.x < 0 or target.x > 100 or target.y < 0 or target.y > 100 then
        return nil, "target.x and target.y must be from 0 to 100"
    end
    local arrive = target.arrive
    if arrive == nil then arrive = DEFAULT_ARRIVE end
    if not isNumber(arrive) or arrive <= 0 then
        return nil, "target.arrive must be a number above 0"
    end
    if target.onArrive ~= nil and type(target.onArrive) ~= "function" then
        return nil, "target.onArrive must be a function"
    end

    local entry = {
        owner = owner,
        title = target.title and tostring(target.title) or "",
        arrive = arrive,
        onArrive = target.onArrive,
        keep = target.keep and true or false,
        open = target.open and true or false,
        direct = target.direct and true or false,
        left = isNumber(target.left) and target.left or nil,
        -- The world position is worked out when the arrow first needs it, because the
        -- game may not have it ready right after login.
        map = target.map,
        x = target.x / 100,
        y = target.y / 100,
    }
    -- The same place again, such as with a new title, is not a new target: the way, the
    -- arrival and the last reading carry on.
    local old = entries[indexOf(owner)]
    if old and old.map == entry.map and old.x == entry.x and old.y == entry.y and old.arrive == arrive then
        for _, key in ipairs({ "continent", "north", "west", "reached", "way", "nextPlan", "good", "goodAt" }) do
            entry[key] = old[key]
        end
    end
    show(entry)
    return true
end

-- Starts a dungeon route.
-- route = { instance, checkpoints, start, onCheckpoint, onFinish }
-- checkpoint = { text, direction ("N", "NE" ...), room (a name or a list), boss (encounter ID) }
-- onCheckpoint gets the new checkpoint's number. Save it and pass it back as start
-- to continue after a /reload.
-- Returns true, or nil and a reason.
function GGA:SetRoute(owner, route)
    if not isOwner(owner) then
        return nil, "owner must be the name of your addon"
    end
    local entry, reason = ns.ReadRoute(owner, route)
    if not entry then return nil, reason end
    show(entry)
    ns.Advance(entry)
    return true
end

local function routeOf(owner)
    local entry = entries[indexOf(owner)]
    return entry and entry.checkpoints and entry
end

-- Moves this owner's route by hand. Next on the last checkpoint finishes the route.
function GGA:Next(owner)
    local entry = routeOf(owner)
    if not entry then return false end
    ns.RouteNext(entry)
    return true
end

function GGA:Back(owner)
    local entry = routeOf(owner)
    return entry and ns.RouteBack(entry) or false
end

-- Shows distances in "yards" or "meters". Returns true, or nil and a reason.
function GGA:SetUnits(units)
    if units ~= "yards" and units ~= "meters" then
        return nil, 'units must be "yards" or "meters"'
    end
    ns.wantMeters = units == "meters" -- used when the settings are not loaded yet
    if ns.db then ns.db.meters = ns.wantMeters end
    return true
end

-- The arrow's look: "scale" (0.5 to 2), "alpha" (0.2 to 1), "locked" or "time" (true / false; time = how long the
-- way takes, beside the distance). nil while the settings are not
-- loaded yet.
function GGA:GetLook(key)
    if ns.db and (key == "scale" or key == "alpha" or key == "locked" or key == "time") then return ns.db[key] end
end

local function limits(key) return key == "scale" and 0.5 or 0.2, key == "scale" and 2 or 1 end

-- Changes it. Returns true, or nil and a reason.
function GGA:SetLook(key, value)
    if not ns.db then return nil, "the settings are not loaded yet" end
    if key == "locked" or key == "time" then
        ns.db[key] = value == true
    elseif key == "scale" or key == "alpha" then
        local low, high = limits(key)
        if type(value) ~= "number" or not (value >= low and value <= high) then
            return nil, string.format("%s must be from %s to %s", key, low, high)
        end
        if key == "scale" then
            -- the place is saved in the arrow's own size: keep the arrow where it is
            local keep = ns.db.scale / value
            ns.db.x, ns.db.y = ns.db.x * keep, ns.db.y * keep
        end
        ns.db[key] = value
    else
        return nil, 'the look is "scale", "alpha", "locked" or "time"'
    end
    ns.ApplySettings()
    return true
end

-- The points of the known way from the player to a place, for drawing it on a map. It is
-- the way the arrow follows, and also works while the arrow is hidden.
-- target = { map, x, y (0 to 100), open, direct }
-- Returns a list of { continent, north, west } without the player and the place, and a key
-- that changes with the way. Returns nil when the arrow points straight.
function GGA:WayTo(target)
    if type(target) ~= "table" or not isNumber(target.map) or not isNumber(target.x) or not isNumber(target.y) then
        return
    end
    return ns.WayPoints(target.map, target.x / 100, target.y / 100, target.open and true or false,
        target.direct and true or false)
end

-- Removes this owner's target or route. Another owner's shows again if there is one.
function GGA:Clear(owner)
    local i = indexOf(owner)
    if not i then return false end
    table.remove(entries, i)
    ns.Refresh()
    return true
end

-- Returns a small table saying what is showing, or why the arrow is hidden.
-- state is "none", "pointing", "arrived", "continent", "instance", "noposition", "route" or "outside".
function GGA:GetStatus()
    local entry = ns.Current()
    if not entry then return { state = "none" } end
    local result = ns.Measure(entry)
    return {
        state = result.state,
        message = result.message,
        distance = result.distance,
        walk = result.walk,
        owner = entry.owner,
        title = ns.Title(entry),
        checkpoint = entry.index,
    }
end

function ns.Title(entry)
    return entry.checkpoints and entry.checkpoints[entry.index].text or entry.title
end

-- The entry is removed first, because the callback will often set the next one.
function ns.Finish(entry, callback)
    if not ns.IsActive(entry) then return end
    table.remove(entries, indexOf(entry.owner))
    ns.Refresh()
    if callback then ns.CallSafely(callback) end
end

local function say(text)
    print("|cffffd100GGA:|r " .. text)
end

local function setTestTarget(map, x, y, title)
    local ok, reason = GGA:SetTarget("GGA", {
        map = map, x = x, y = y, title = title,
        onArrive = function() say("You arrived.") end,
    })
    if ok then
        say(string.format("Pointing at %.1f, %.1f.", x, y))
    else
        say("Could not set the target: " .. reason)
    end
end

-- Distances are yards everywhere in GGA. Only the text on screen can be meters.
function ns.DistanceText(yards)
    if ns.db.meters then return string.format("%d m", yards * 0.9144) end
    return string.format("%d yd", yards)
end

-- About how long the way takes at the player's run speed ("~25 s", "~3 min"), or nil.
function ns.TimeText(yards)
    if not GetUnitSpeed then return end
    local _, run = GetUnitSpeed("player")
    if not ns.Readable(run) or type(run) ~= "number" or run <= 0 then return end
    local seconds = math.ceil(yards / run / 5) * 5
    if seconds < 60 then return string.format("~%d s", seconds) end
    return string.format("~%d min", math.floor(seconds / 60 + 0.5))
end

local function spot(map, x, y)
    if not map then return "unknown" end
    return string.format("map %d, %.2f, %.2f", map, x * 100, y * 100)
end

-- What the arrow works with, in one line, for a report when it points wrong.
function ns.Details()
    local entry, map, x, y = ns.Current(), ns.PlayerMapPosition()
    local facing = GetPlayerFacing()
    local parts = {
        "GGA " .. GGA.version .. (GGA.host and ", " .. GGA.host or ""),
        "you: " .. spot(map, x, y),
        "facing: " .. (ns.Readable(facing) and string.format("%d", math.deg(facing)) or "unknown"),
    }
    if entry and not entry.checkpoints then
        parts[#parts + 1] = "target: " .. spot(entry.map, entry.x, entry.y)
        parts[#parts + 1] = entry.way and "on a known way" or "straight"
    end
    return table.concat(parts, "; ")
end

local commands = {}

function commands.units()
    ns.db.meters = not ns.db.meters
    say(ns.db.meters and "Distances are in meters." or "Distances are in yards.")
end

function commands.test()
    local map, x, y = ns.PlayerMapPosition()
    local width, height
    if map then width, height = C_Map.GetMapWorldSize(map) end
    if not height or height <= 0 then
        say("Your position is not available here. Try outdoors.")
        return
    end
    -- 40 yards north, or south when north is off the map.
    local step = 40 / height
    local testY = y - step
    if testY < 0 then testY = y + step end
    setTestTarget(map, x * 100, testY * 100, "Test spot")
end

function commands.go(rest)
    local x, y = rest:match("^([%d%.]+)[%s,]+([%d%.]+)$")
    x, y = tonumber(x), tonumber(y)
    local map = C_Map.GetBestMapForUnit("player")
    if not x or not y or not map then
        say("Use it like this: /gga go 42.5 65.9")
        return
    end
    setTestTarget(map, x, y, string.format("%.1f, %.1f", x, y))
end

function commands.clear()
    wipe(entries)
    ns.Refresh()
    say("Cleared.")
end

function commands.status()
    local status = GGA:GetStatus()
    local text = status.message or status.state
    if status.distance then
        text = string.format("%s, %s to %s", status.state, ns.DistanceText(status.distance), status.title)
    end
    say(text)
    say(ns.Details())
    for _, line in ipairs(ns.CheckErrors()) do say("problem: " .. line) end
end

function commands.lock()
    GGA:SetLook("locked", not ns.db.locked)
    say(ns.db.locked and "Locked." or "Unlocked. Drag the arrow to move it.")
end

function commands.size(rest)
    local value = tonumber(rest)
    if not value or value < 50 or value > 200 then
        say("Use a size from 50 to 200, like /gga size 120")
        return
    end
    GGA:SetLook("scale", value / 100)
end

function commands.fade(rest)
    local value = tonumber(rest)
    if not value or value < 20 or value > 100 then
        say("Use a visibility from 20 to 100, like /gga fade 80")
        return
    end
    GGA:SetLook("alpha", value / 100)
end

local clearAsked

-- on, off, clear, or nothing to see how much is remembered.
function commands.paths(rest)
    rest = rest:lower()
    if rest == "on" or rest == "off" then
        ns.db.paths = rest == "on"
        ns.ForgetLogin()
        ns.ForgetPlace()
        for _, entry in ipairs(entries) do entry.way = nil end
    elseif rest == "clear" then
        if not clearAsked or GetTime() - clearAsked > 10 then
            clearAsked = GetTime()
            say("Type /gga paths clear again within 10 seconds to forget every path.")
            return
        end
        clearAsked = nil
        ns.ClearPaths()
        for _, entry in ipairs(entries) do entry.way = nil end
    end
    say(string.format("Paths are %s. %d points remembered.", ns.db.paths and "on" or "off", ns.PathPoints()))
end

function commands.checks()
    say(ns.CheckSummary())
end

function commands.reset()
    wipe(ns.db)
    ns.FillDefaults()
    ns.ApplySettings()
    say("Position, size and visibility are back to normal.")
end

SLASH_GGA1 = "/gga"
SlashCmdList.GGA = function(input)
    local name, rest = strtrim(input or ""):match("^(%S*)%s*(.-)$")
    local command = commands[name:lower()]
    if command then
        command(rest)
    else
        say("/gga test, go X Y, clear, status, lock, size 50-200, fade 20-100, units, paths on/off/clear, checks, reset")
    end
end

local defaults = { point = "CENTER", x = 0, y = 200, scale = 1, alpha = 1, locked = false, time = false, meters = false, paths = true }

function ns.FillDefaults()
    for key, value in pairs(defaults) do
        if ns.db[key] == nil then ns.db[key] = value end
    end
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, _, name)
    if name ~= ADDON_NAME then return end
    self:UnregisterEvent("ADDON_LOADED")
    GGADB = type(GGADB) == "table" and GGADB or {}
    ns.db = GGADB
    ns.FillDefaults()
    if ns.wantMeters ~= nil then ns.db.meters = ns.wantMeters end
    ns.ApplySettings()
    ns.StartPaths()
    ns.Refresh()
end)
