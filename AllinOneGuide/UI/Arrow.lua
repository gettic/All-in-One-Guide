-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Sends the guide's current spot to GGA (Gettic's Guide Arrow, the GGA folder), which draws the arrow. Engine\Waypoint.lua
-- picks the target (corpse, another addon, a spot you picked, the step). On kill and collect steps
-- Engine\HuntPath.lua picks the mob spot to go to; into and out of buildings Engine\WayIn.lua picks the door, the
-- stairs and the bends; round the houses in between Engine\Round.lua picks the corner.
-- GGA leads along ways you walked before, or points straight at the spot.
-- Every POLL seconds, while there is a target, this file checks whether the arrow may show and where it should
-- point. GGA is only called when the spot or its text changes. The guide uses GGA's public commands only (the global
-- GGA, as another addon would), so the GGA folder can become its own addon again.
--   ns.Arrow.SetTarget(target or nil, source)   .Update()   .HiddenWhy() -> reason | nil   .target, .source
--   .frame is an empty frame that is shown while the arrow points (Data\GatherMore.lua follows it).
local _, ns = ...
local Co = ns.Compat
local A = { POLL = 0.25, WAIT = 4, CLOSE = 25, OWNER = "AllInOneGuide", HUNT_ARRIVE = 5, WAY_ARRIVE = 0.1, OWN_EVERY = 3, OWN_END = 15, FLOOR_NEAR = 40, TITLE_MAX = 60 }
ns.Arrow = A

-- Why the arrow is hidden although there may be a target, or nil.
function A.HiddenWhy()
    local allowed = ns.UI.ArrowAllowed()
    -- a ghost always gets the corpse arrow, also with the guide window closed
    if A.source == "corpse" and Co.Ghost() then allowed = true end
    if not allowed or ns.safeMode or not ns.Settings.Get("arrow") then return "off" end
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

-- Who (or what) an accept / turn-in step leads to, from its route text: "Accept {quest} from Shadow Priest Sarvis in the
-- chapel" -> "Shadow Priest Sarvis". The window already has the whole sentence. nil = another wording.
A.PLACE_WORDS = { ",", " in ", " at ", " on ", " by " }
function A.Who(t)
    if t.type ~= "accept" and t.type ~= "turnin" or type(t.text) ~= "string" then return nil end
    local who = t.text:match("{quest} from (.+)$") or t.text:match("{quest} to (.+)$") or t.text:match("{quest} at (.+)$")
    if not who then return nil end
    for _, w in ipairs(A.PLACE_WORDS) do
        local at = who:find(w, 1, true)
        if at then who = who:sub(1, at - 1) end
    end
    who = PlainLine(who)
    return who and (who:gsub("^%l", string.upper))
end

-- What a kill or collect step still needs: its first open goal with its count ("Scavenger Paw 3/6").
local function Needs(t, row)
    if t.type ~= "objective" then return nil end
    for _, g in ipairs(row.goals or {}) do
        if not g.done and not g.more and g.have and g.need then
            local what = PlainLine(g.text)
            return what and ns.U.Fill(ns.L.SPOT_COUNT, { what = what, have = g.have, need = g.need })
        end
    end
end

local function Title(hunt)
    local L, t = ns.L, A.target
    if A.source == "corpse" then return L.ARROW_NEXT_CORPSE end
    if A.source ~= "step" then return PlainLine(t.title) or L.ARROW_NEXT_WAYPOINT end
    -- near a goal on another floor: the game tells no height, so say it instead of "You're here"
    local floor = not hunt and A.yards and A.yards <= A.FLOOR_NEAR and ns.WayIn.TextFloor(t)
    if floor then return floor > 0 and L.ARROW_GOAL_UPSTAIRS or L.ARROW_GOAL_DOWNSTAIRS end
    -- near a place that is only where to look: say so instead of "You're here"
    if not hunt and A.yards and A.yards <= A.FLOOR_NEAR and ns.QuestPlace.Guess(t) then return L.ARROW_LOOK_AROUND end
    local row = ns.UI.model and ns.UI.model.rows and ns.UI.model.rows[1]
    return hunt and PlainLine(hunt.hint) or A.Who(t) or row and (Needs(t, row) or PlainLine(row.text)) or L.ARROW_NEXT_STEP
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
        GGA:Clear(A.OWNER)
    end
    if A.frame then A.frame:Hide() end
end

local function Send(aim, hunt)
    local title = Title(hunt)
    -- GGA follows only ways you walked all the way to the place, not one that ends at the other side of its wall
    local direct = hunt ~= nil and hunt.round ~= nil or A.source == "step" and (ns.WayIn.Direct(A.target) or A.walked == false)
    local left = hunt and hunt.yards and math.floor(hunt.yards + 0.5) or nil
    local s = A.sent
    if s and s.target == A.target and s.map == aim.map and s.x == aim.x and s.y == aim.y and s.title == title
        and s.direct == direct and s.left == left and s.over == (hunt ~= nil) then return true end
    local wayIn = hunt and (hunt.wayIn or hunt.round)
    local ok, why = GGA:SetTarget(A.OWNER, {
        map = aim.map, x = aim.x * 100, y = aim.y * 100, title = title,
        arrive = (wayIn or not hunt and A.source == "step" and (ns.WayIn.TextFloor(A.target) or ns.QuestPlace.Guess(A.target))) and A.WAY_ARRIVE or hunt and A.HUNT_ARRIVE or ArriveYards(A.target),
        keep = true,
        open = hunt ~= nil and not wayIn,
        direct = direct,
        left = left,   -- yards along the way, not to the place the arrow points at just now
        -- a round of mob spots plays no sound at each spot
        onArrive = not hunt and PlayArrived or nil,
    })
    if not ok then
        ns.Errors.Debug("arrow: %s", tostring(why))
        return false
    end
    A.sent = { target = A.target, map = aim.map, x = aim.x, y = aim.y, title = title, direct = direct, left = left,
        over = hunt ~= nil }
    return true
end

local function StopTicker()
    if A.ticker then A.ticker:Cancel() end
    A.ticker = nil
end

-- True when GGA knows a way you walked there yourself: it leads along that one.
local walked = {}
local function WalkedTo(p, open)
    local now = Co.Now()
    if walked.map ~= p.map or walked.x ~= p.x * 100 or walked.y ~= p.y * 100 or now - walked.at >= A.OWN_EVERY then
        walked.map, walked.x, walked.y, walked.at = p.map, p.x * 100, p.y * 100, now
        walked.yes = ns.WayIn.Walked(p, A.OWN_END, open)
    end
    return walked.yes
end

-- In a cave the way in leads to the step's own spot. From there on to each place of the step, one by one: the arrow
-- stayed at that spot, with the webbed people in the caves behind it. A.round = the step this is on for.
local function Rounds(t, map, x, y, source)
    if A.round ~= t.id or not ns.Spots.Near(t, map, x, y) then
        A.round = nil
        return nil
    end
    local point, info = ns.Hunt.Aim(t, map, x, y, source)
    if not point then return nil end
    local corner, yards = ns.Round.Aim(map, x, y, point, info and info.piece)
    if not corner then return point, info, yards == "search" end
    return corner, { via = true, round = true, hint = info and info.hint, yards = yards, point = corner }
end

-- Where to go for target t from here: a door, stairs, a mob spot, or nil for the target itself.
function A.Find(t, map, x, y, source)
    -- running, but not getting anywhere: something is in the way there that we don't know of
    local c, wx, wy = ns.Geo.World(map, x, y)
    if c and ns.Round.Stuck(wx, wy) and (A.onFoot or not ns.WayIn.Stuck()) and A.sent then
        local _, sx, sy = ns.Geo.World(A.sent.map, A.sent.x, A.sent.y)
        if sx then ns.Round.Shut(c, wx, wy, sx, sy) end
    end
    if A.round then
        local to, about, search = Rounds(t, map, x, y, source)
        if to then return to, about, search end
    end
    local point, info = ns.WayIn.Aim(t, map, x, y, source)
    local foot, piece = ns.WayIn.OnFoot(t)
    A.onFoot = foot ~= nil
    if foot then
        -- in a house with a way known exactly: over the ground there, round every wall
        A.walked = false
        local on, yards = ns.Round.Aim(map, x, y, foot, piece)
        if on then
            return on, { via = true, round = true, wayIn = true, outside = info and info.outside, hint = info and info.hint,
                yards = info and info.hint and info.yards or yards, point = on }
        elseif yards == "free" and foot == t then
            ns.WayIn.InSight(t)
            A.round = t.id
            return Rounds(t, map, x, y, source)
        elseif yards == "free" then
            return foot, { via = true, wayIn = true, hint = info and info.hint, yards = info and info.yards, point = foot }
        elseif yards == "search" then
            return point, info, not point
        end
    end
    if point and not info.outside then return point, info end
    A.walked = not (info and info.straight)
    if not A.walked then return point, info end
    if not point and ns.WayIn.OwnWay(t) then return nil end
    if not point then point, info = ns.Hunt.Aim(t, map, x, y, source) end
    local to = point or t
    local ct, tx, ty = ns.Geo.World(to.map, to.x, to.y)
    A.walked = not (c and c == ct and ns.Round.Knows(c, wx, wy, tx, ty)) and WalkedTo(to, info ~= nil and not info.wayIn)
    if A.walked then return point, info end
    -- a house in between: past its corner
    local corner, yards = ns.Round.Aim(map, x, y, point or t, info and info.piece)
    -- (no way known: the arrow can only show the direction, maybe through a wall, and says so until there is one)
    if corner or yards ~= "search" then A.noWay = yards == "none" and to or nil end
    -- (close by you see it yourself)
    if not corner and A.noWay and A.noWay.x == to.x and A.noWay.y == to.y and not (info and info.wayIn)
        and tx and wx and math.sqrt((wx - tx) ^ 2 + (wy - ty) ^ 2) > A.CLOSE then
        local more = {}
        for key, value in pairs(info or {}) do more[key] = value end
        more.hint, more.point, more.noWay = ns.L.VIA_NO_WAY, more.point or to, true
        return to, more
    end
    if not corner then return point, info, yards == "search" end
    return corner, { via = info ~= nil or nil, round = true, wayIn = info and info.wayIn, outside = info and info.outside,
        hint = info and info.hint, yards = yards, point = corner }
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
    if not map then
        if Co.InInstance() then return Hide() end
        -- One missing reading must not take the arrow away, and in a cave GGA may still find the position on the
        -- larger map. GGA says so itself when there is none.
        if not (A.sent and A.sent.target == t) then Send(t) end
        A.frame:Hide()
        return
    end

    local aim, hunt = t, nil
    local ok, point, info, wait = ns.Errors.Call("huntpath", A.Find, t, map, x, y, A.source)
    -- the way to a new place is still being looked for: the arrow stays as it is for that moment, and doesn't point at
    -- the wall in between
    if not (ok and wait and A.sent and A.sent.target ~= t) then
        A.waited = nil
    elseif not A.waited or ns.Compat.Now() - A.waited < A.WAIT then
        A.waited = A.waited or ns.Compat.Now()
        return
    end
    if ok and point and info then aim, hunt = point, info end
    A.via = hunt and hunt.via and hunt or nil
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
    if key == "arrow" or key == "huntPath" or key == "huntMode" then A.Update()
    elseif key == "distUnit" then GGA:SetUnits(ns.Settings.Get("distUnit")) end
end, "ui", 75)
ns.Events.On("PLAYER_CONTROL_LOST", A, function() A.Update() end, "ui")
ns.Events.On("PLAYER_CONTROL_GAINED", A, function() A.Update() end, "ui")

ns.Bus.On("Login", A, function()
    GGA.host = "guide " .. tostring(ns.version)   -- (for /gga status)
    GGA:SetUnits(ns.Settings.Get("distUnit"))
    if Co.IsAddOnLoaded("GGA") then ns.Print(ns.L.GGA_TWICE) end
end, "ui", 95)

ns.SelfChecks[#ns.SelfChecks + 1] = { label = "arrow", fn = function(h)
    h.Count()
    h.Info(("arrow: GGA %s, %s"):format(GGA.version, A.HiddenWhy() or (A.target and "on" or "no target")))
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
