-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Sends the guide's current spot to GGA (Gettic's Guide Arrow), the addon that draws the arrow. Engine\Waypoint.lua
-- picks the target (corpse, another addon, a spot you picked, the step). On kill and collect steps
-- Engine\HuntPath.lua picks the mob spot to go to. GGA points straight at the spot.
-- Every POLL seconds, while there is a target, this file checks whether the arrow may show and where it should
-- point. GGA is only called when the spot or its text changes.
--   ns.Arrow.SetTarget(target or nil, source)   .Update()   .HiddenWhy() -> reason | nil   .target, .source
--   .frame is an empty frame that is shown while the arrow points (Data\GatherMore.lua follows it).
local _, ns = ...
local Co = ns.Compat
local A = { POLL = 0.25, OWNER = "AllInOneGuide", HUNT_ARRIVE = 5, TITLE_MAX = 60 }
ns.Arrow = A

A.NEEDS = { 0, 3, 1 }   -- the oldest GGA version with everything used here

-- "0.3.1" is at least A.NEEDS
local function NewEnough(version)
    local have = {}
    for n in tostring(version):gmatch("%d+") do have[#have + 1] = tonumber(n) end
    for i, need in ipairs(A.NEEDS) do
        local n = have[i] or 0
        if n ~= need then return n > need end
    end
    return true
end

-- GGA's commands, or nil and "missing" / "old"
function A.GGA()
    local gga = Co.Resolve("GGA")
    if type(gga) ~= "table" or type(gga.SetTarget) ~= "function" then return nil, "missing" end
    if not NewEnough(gga.version) then return nil, "old", tostring(gga.version) end
    return gga
end

-- Why the arrow is hidden although there may be a target, or nil.
function A.HiddenWhy()
    local allowed = ns.UI.ArrowAllowed()
    -- a ghost always gets the corpse arrow, also with the guide window closed
    if A.source == "corpse" and Co.Ghost() then allowed = true end
    if not allowed or ns.safeMode or not ns.Settings.Get("arrow") then return "off" end
    if not A.GGA() then return "gga" end
    if ns.Hooks and ns.Hooks.mapOpen then return "map" end
    if A.source ~= "corpse" and Co.OnTaxi() then return "taxi" end
    if A.source == "step" and ns.Ride and ns.Ride.OnBoard(A.target) then return "ride" end
    return nil
end

-- Text without icons, links or colour codes, or nil when nothing is left.
local function PlainLine(s)
    if type(s) ~= "string" then return nil end
    s = s:gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|H.-|h(.-)|h", "%1")
    s = ns.U.Plain(s):gsub("%s+", " "):match("^%s*(.-)%s*$")
    return s ~= "" and ns.U.Utf8Cut(s, A.TITLE_MAX) or nil
end

local function Title(hunt)
    local L, t = ns.L, A.target
    if A.source == "corpse" then return L.ARROW_NEXT_CORPSE end
    if A.source ~= "step" then return PlainLine(t.title) or L.ARROW_NEXT_WAYPOINT end
    local row = ns.UI.model and ns.UI.model.rows and ns.UI.model.rows[1]
    return hunt and PlainLine(hunt.hint) or row and PlainLine(row.text) or L.ARROW_NEXT_STEP
end

-- Yards from the target that count as there.
local function ArriveYards(t)
    local r = t.r
    if A.source == "step" and t.type then r = ns.StepTypes.ArriveRadius(t) end
    return math.max(1, r or ns.Format.DEFAULT_RADIUS)
end

local function PlayArrived()
    if ns.Settings.Get("arrivalSound") then Co.PlaySound(Co.SoundKit("MAP_PING")) end
end

local function Hide()
    if A.sent then
        A.sent = nil
        local gga = A.GGA()
        if gga then gga:Clear(A.OWNER) end
    end
    if A.frame then A.frame:Hide() end
end

local function Send(aim, hunt)
    local title = Title(hunt)
    local s = A.sent
    if s and s.target == A.target and s.map == aim.map and s.x == aim.x and s.y == aim.y and s.title == title then return true end
    local ok, why = A.GGA():SetTarget(A.OWNER, {
        map = aim.map, x = aim.x * 100, y = aim.y * 100, title = title,
        arrive = hunt and A.HUNT_ARRIVE or ArriveYards(A.target),
        keep = true,
        -- a round of mob spots plays no sound at each spot
        onArrive = not hunt and PlayArrived or nil,
    })
    if not ok then
        ns.Errors.Debug("arrow: %s", tostring(why))
        return false
    end
    A.sent = { target = A.target, map = aim.map, x = aim.x, y = aim.y, title = title }
    return true
end

local function StopTicker()
    if A.ticker then A.ticker:Cancel() end
    A.ticker = nil
end

function A.Update()
    A.bearing, A.yards, A.via = nil, nil, nil
    local t = A.target
    if not t then
        StopTicker()
        return Hide()
    end
    if not A.ticker then A.ticker = Co.Ticker(A.POLL, function() ns.Errors.Call("ui", A.Update) end) end
    if A.HiddenWhy() then return Hide() end
    local map, x, y = ns.Geo.Player()
    if not map then return Hide() end   -- no position, as in dungeons

    local aim, hunt = t, nil
    local ok, point, info = ns.Errors.Call("huntpath", ns.Hunt.Aim, t, map, x, y, A.source)
    if ok and point and info then aim, hunt = point, info end
    A.via = hunt
    A.bearing, A.yards = ns.Geo.Bearing(map, x, y, aim.map, aim.x, aim.y)
    ns.Errors.Call("ui", ns.Arrival.Sample, t)
    if not Send(aim, hunt) then return Hide() end
    A.frame:SetShown(A.bearing ~= nil)
    if A.source == "step" and ns.UI.rows[1] then
        local dist = ns.UI.DistText(t)
        ns.Rows.SetDistance(ns.UI.rows[1], dist)
        ns.UI.SetDistance(dist)
    end
end

-- source: Engine\Waypoint.lua's source ("step", "show", "external", "corpse"); nil = a step
function A.SetTarget(target, source)
    if target and not (target.map and target.x and target.y) then target = nil end
    A.target, A.source = target, target and (source or "step") or nil
    ns.Arrival.SetTarget(target, A.source)
    ns.Errors.Call("huntpath", ns.Hunt.Check)   -- a round for the old target ends now
    A.Update()
end

A.frame = CreateFrame("Frame")
A.frame:Hide()

for _, event in ipairs({ "FeatureChanged", "WorldMapShown", "WorldMapHidden", "RideChanged" }) do
    ns.Bus.On(event, A, function() A.Update() end, "ui", 75)
end
ns.Bus.On("SettingsChanged", A, function(_, key)
    if key == "arrow" or key == "huntPath" or key == "huntMode" then A.Update() end
end, "ui", 75)
ns.Events.On("PLAYER_CONTROL_LOST", A, function() A.Update() end, "ui")
ns.Events.On("PLAYER_CONTROL_GAINED", A, function() A.Update() end, "ui")

ns.Bus.On("Login", A, function()
    local _, why, version = A.GGA()
    if not why or not ns.Settings.Get("arrow") then return end
    ns.Print(why == "old" and ns.U.Fill(ns.L.GGA_OLD, { v = version, need = table.concat(A.NEEDS, ".") }) or ns.L.GGA_MISSING)
end, "ui", 95)

ns.SelfChecks[#ns.SelfChecks + 1] = { label = "arrow", fn = function(h)
    h.Count()
    local gga, why = A.GGA()
    if not gga then return h.Problem("arrow: GGA is " .. why) end
    h.Info(("arrow: GGA %s, %s"):format(tostring(gga.version), A.HiddenWhy() or (A.target and "on" or "no target")))
end }

-- The distance texts follow the Distance setting (meters "m" / "km", yards "yd").
ns.SelfChecks[#ns.SelfChecks + 1] = { label = "distance", fn = function(h)
    h.Count()
    local unit = ns.Settings.Get("distUnit")
    local want = unit == "yards" and "^%d+ yd" or "^%d+ m"
    local t = ns.Locale.Distance(100)
    if not t:find(want) then h.Problem("distance: 100 yd reads " .. t .. " (" .. unit .. ")") end
    if unit ~= "yards" and not ns.Locale.Distance(2000):find("km", 1, true) then h.Problem("distance: no km from 1000 m") end
    h.Info("distance: " .. unit .. " (" .. t .. ")")
end }
