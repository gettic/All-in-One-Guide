-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The waypoint arrow: points at the current step's spot. Rotation = bearing to the spot - the
-- player's facing (SetRotation; the 8-argument SetTexCoord when it's missing). Colour runs ahead >
-- side > behind; distance in whole yards; the arrived ring inside the step's radius.
-- Hidden when there's no spot, no facing or no position. OnUpdate runs only while it's shown; the
-- position is read every 0.25 s, the facing every frame. While a spot exists but facing / position
-- can't be read (and their features are on), a 1 s retry ticker checks again; nothing runs otherwise.
--   ns.Arrow.SetTarget(target or nil, source), .Update(), .frame   (targets come from Engine\Waypoint.lua)
local _, ns = ...
local Th, K, Co = ns.Theme, ns.UIKit, ns.Compat
local A = { POLL = 0.25, RETRY = 1, elapsed = 0, onUpdates = 0 }
ns.Arrow = A

local PI, TWO_PI = math.pi, 2 * math.pi

-- Hidden: no target, turned off, window closed, "hide until the next step", while the world map is open,
-- on a flight (taxi). Never hidden for being dead: then the corpse is the target.
function A.HiddenWhy()
    if A.hiddenFor and A.target == A.hiddenFor then return "hidden" end
    -- (basics batch P9: the window's own rule - shown, or hidden by the player with "keep the arrow" on)
    local allowed = ns.UI.ArrowAllowed and ns.UI.ArrowAllowed() or (not ns.UI.ArrowAllowed and ns.UI.IsShown())
    -- (2026-12-11, the user: "Always show as a ghost") as a ghost the corpse arrow shows even with the window closed
    -- and keepArrow off; on revival the corpse target goes and the normal rule is back
    if not allowed and A.source == "corpse" and Co.Ghost() then allowed = true end
    if not (ns.Settings.Get("arrow") and not ns.safeMode and allowed) then return "off" end
    if ns.Hooks and ns.Hooks.mapOpen then return "map" end
    if A.source ~= "corpse" and Co.OnTaxi() then return "taxi" end
    -- B2: on board the tram of the step's ride (nothing to steer; display only, tos condition 1). On a boat or a
    -- zeppelin (2026-12-07) the arrow stays with its text only: "Stay aboard - to Auberdine", "Get off now".
    if (A.source == "step" or A.source == nil) and ns.Ride and ns.Ride.OnBoard(A.target)
        and ns.Ride.Kind(A.target) == "tram" then return "ride" end
    return nil
end
local function Wanted() return A.HiddenWhy() == nil end

-- Q3 (basics batch): "Show the arrow again" after "hide until the next step" (window menus, key binding)
function A.ShowAgain()
    if not A.hiddenFor then return false end
    A.hiddenFor = nil
    A.Update()
    return true
end

-- Steps for the menu: scale and opacity rows step through these values.
A.SCALES, A.ALPHAS = { 0.8, 1, 1.25, 1.5 }, { 1, 0.8, 0.6, 0.4 }
local function NextIn(list, cur)
    for i, v in ipairs(list) do if math.abs(v - cur) < 0.01 then return list[i % #list + 1] end end
    return list[1]
end

-- The next step with a spot after the current one (for "point at the next step").
local function NextSpot()
    local m = ns.UI.model
    if not (m and m.rows) then return nil end
    for i = 2, #m.rows do
        local s = m.rows[i].step
        if s and s.map and s.x and s.y then return s, m.rows[i].text end
    end
    return nil
end

-- The arrow's right-click menu (v0.2 M3): skip, hide until the next step, clear, point at the next step,
-- copy /way, lock, size, opacity, click-through, walk time, arrival sound.
function A.MenuItems()
    local L, S = ns.L, ns.Settings
    local items = {}
    if A.source == "step" or A.source == nil then
        items[#items + 1] = { text = L.MENU_STEP_SKIP, fn = function() ns.Engine.Skip() end }
    end
    items[#items + 1] = { text = L.MENU_ARROW_HIDE, fn = function()
        A.hiddenFor = A.target
        A.Update()
    end }
    if ns.Waypoint and (ns.Waypoint.targets.show or ns.Waypoint.targets.external) then
        items[#items + 1] = { text = L.MENU_WAY_CLEAR, fn = function() ns.Waypoint.ClearManual() end }
    end
    local nxt, nxtText = NextSpot()
    if nxt and ns.Waypoint then
        items[#items + 1] = { text = L.MENU_ARROW_NEXT, fn = function()
            ns.Waypoint.Set("show", { map = nxt.map, x = nxt.x, y = nxt.y, r = nxt.r, title = nxtText })
        end }
    end
    if A.target and ns.Waypoint then
        items[#items + 1] = { text = L.MENU_STEP_WAY, fn = function()
            local line = ns.Waypoint.WayLine(A.target)
            if line and ns.Popups.Copy then ns.Popups.Copy(L.COPY_WAY, line) end
        end }
    end
    -- "point straight" for this one target while it leads through a door first (2026-12-19: one arrow, the arrow-kind
    -- row is gone)
    if A.via and not A.via.hunt and A.target and ns.SmartRoute then
        local t = A.target
        items[#items + 1] = { text = L.MENU_ARROW_STRAIGHT, fn = function()
            ns.SmartRoute.Straight(t)
            A.Update()
        end }
    end
    -- v0.3.1 P3: flights, boats, hearth and class teleports for far steps on / off (setting from DB\Settings.lua)
    if ns.TravelPick and S.byKey and S.byKey.smartTravel then
        items[#items + 1] = { text = L.MENU_ARROW_TRAVEL, checked = S.Get("smartTravel") ~= false,
            fn = function() S.Set("smartTravel", S.Get("smartTravel") == false) end }
    end
    -- hunt path (v0.3): on / off, and "point at the area's centre" for this step while it leads round the loop
    if ns.Hunt then
        items[#items + 1] = { text = L.MENU_ARROW_HUNT, checked = S.Get("huntPath"),
            fn = function() S.Set("huntPath", not S.Get("huntPath")) end }
        -- v0.3 spawn spots: which kind (both / nearest spot / loops), one row that steps through them
        if ns.Spots and S.Get("huntPath") then
            local d = S.byKey.huntMode
            local cur = S.Get("huntMode")
            items[#items + 1] = { text = ns.U.Fill(L.MENU_ARROW_MODE, { mode = L[d.choiceLabels[cur]] or cur }),
                fn = function()
                    local mode = d.choices[1]
                    for i, v in ipairs(d.choices) do if v == cur then mode = d.choices[i % #d.choices + 1] end end
                    S.Set("huntMode", mode)
                end }
        end
        if A.via and A.via.hunt and A.target then
            local t = A.target
            items[#items + 1] = { text = L.MENU_ARROW_CENTRE, fn = function()
                ns.Hunt.Centre(t)
                A.Update()
            end }
        end
    end
    items[#items + 1] = { text = L.MENU_LOCK, checked = S.Get("locked"), fn = function() S.Set("locked", not S.Get("locked")) end }
    items[#items + 1] = { text = ns.U.Fill(L.MENU_ARROW_SCALE, { n = math.floor(S.Get("arrowScale") * 100 + 0.5) }),
        fn = function() S.Set("arrowScale", NextIn(A.SCALES, S.Get("arrowScale"))) end }
    items[#items + 1] = { text = ns.U.Fill(L.MENU_ARROW_ALPHA, { n = math.floor(S.Get("arrowAlpha") * 100 + 0.5) }),
        fn = function() S.Set("arrowAlpha", NextIn(A.ALPHAS, S.Get("arrowAlpha"))) end }
    items[#items + 1] = { text = L.MENU_ARROW_CLICK, checked = S.Get("arrowClickThrough"),
        fn = function() S.Set("arrowClickThrough", not S.Get("arrowClickThrough")) end }
    -- (P28: "both" counts as on; switching it off goes back to the distance)
    items[#items + 1] = { text = L.MENU_ARROW_TIME, checked = S.Get("arrowUnit") ~= "yards",
        fn = function() S.Set("arrowUnit", S.Get("arrowUnit") == "yards" and "time" or "yards") end }
    items[#items + 1] = { text = L.MENU_ARROW_SOUND, checked = S.Get("arrivalSound"),
        fn = function() S.Set("arrivalSound", not S.Get("arrivalSound")) end }
    return items
end

-- Distance text: the distance (meters / yards, ns.Locale.Distance), the arrival time, or both.
-- (2026-12-11 arrow extras) `eta` = seconds left at the speed you close in now (A.EtaSeconds), nil while you aren't
-- closing in: "both" (the default) then shows the distance only ("214 yd · 0:31" / "214 yd"); "time" shows the
-- measured time, else the walk time at your last measured speed (A.WalkSpeed; 7 yd/s before any) as "0:31 walk".
A.RUN_SPEED = 7
function A.DistanceText(yards, eta)
    local unit = ns.Settings.Get("arrowUnit")
    local L, Lo = ns.L, ns.Locale
    if unit == "time" then
        if eta then return Lo.Duration(eta) end
        return ns.U.Fill(L.WALK_TIME, { t = Lo.Duration(yards / A.WalkSpeed()) })
    elseif unit == "both" and eta then
        return ns.U.Fill(L.ARROW_BOTH, { dist = Lo.Distance(yards), time = Lo.Duration(eta) })
    end
    return Lo.Distance(yards)
end

-- ------------------------------------------------------------------ arrival time (2026-12-11 arrow extras)
-- The yards left along the way (the big number and the title bar): the route's goal yards while it leads through
-- points first, else the straight yards to the target. nil before a position read.
function A.PathYards()
    if type(A.yards) ~= "number" then return nil end
    local v = A.via
    if v and type(v.goalYards) == "number" then return v.goalYards end
    return A.yards
end

-- Closing speed from the path yards read every poll: smoothed over ETA_SMOOTH s; a jump of more than ETA_JUMP yd
-- beyond what ETA_FAST yd/s explains (a re-plan) or a gap over ETA_GAP s (hidden, loading) starts it over, and so
-- does a new target. The time shows only once you closed in faster than ETA_MIN_SPEED yd/s for ETA_WARM s; its
-- value changes at most every ETA_EVERY s and is rounded to ETA_ROUND s from ETA_ROUND_FROM s up.
A.ETA_SMOOTH, A.ETA_MIN_SPEED, A.ETA_JUMP, A.ETA_FAST, A.ETA_GAP, A.ETA_WARM = 1, 1, 30, 15, 2, 1
A.ETA_EVERY, A.ETA_ROUND, A.ETA_ROUND_FROM = 1, 5, 60
function A.EtaSample(t, yards, now)
    if not t or type(yards) ~= "number" or type(now) ~= "number" then A.eta = nil return end
    local e = A.eta
    if not (e and e.t == t) then
        A.eta = { t = t, y = yards, at = now, resets = 0 }
        return
    end
    local dt = now - e.at
    if dt <= 0 then e.y = yards return end
    local dy = e.y - yards
    if dt > A.ETA_GAP or math.abs(dy) > A.ETA_JUMP + A.ETA_FAST * dt then
        e.speed, e.closeSince, e.shown, e.shownAt = nil, nil, nil, nil
        e.resets = e.resets + 1
    else
        local inst = dy / dt
        e.speed = e.speed and (e.speed + (inst - e.speed) * math.min(1, dt / A.ETA_SMOOTH)) or inst
        if e.speed > A.ETA_MIN_SPEED then
            e.closeSince = e.closeSince or now
            e.lastSpeed = e.speed
        else
            e.closeSince = nil
        end
    end
    e.y, e.at = yards, now
end

-- Seconds to the goal at the speed you close in now, or nil (not closing in, too soon after a start-over).
function A.EtaSeconds(now)
    local e = A.eta
    if not e then return nil end
    if not (e.speed and e.speed > A.ETA_MIN_SPEED and e.closeSince and now - e.closeSince >= A.ETA_WARM) then
        e.shown, e.shownAt = nil, nil
        return nil
    end
    if e.shown and now - e.shownAt < A.ETA_EVERY then return e.shown end
    local s = e.y / e.speed
    if s >= A.ETA_ROUND_FROM then s = math.floor(s / A.ETA_ROUND + 0.5) * A.ETA_ROUND else s = math.floor(s + 0.5) end
    e.shown, e.shownAt = s, now
    return s
end

-- The speed for the "time" choice's estimate while you stand: the last closing speed measured for this target.
function A.WalkSpeed()
    local e = A.eta
    if e and e.t == A.target and type(e.lastSpeed) == "number" and e.lastSpeed > A.ETA_MIN_SPEED then return e.lastSpeed end
    return A.RUN_SPEED
end

-- "+N": the named stops (doors, caves, lifts, trams, portals, gates) after the one the arrow leads to now, each door /
-- lift pair counted once (its "-in" / "-out", "-top" / "-bottom" ends are one stop). 0 without a route.
A.NAMED = { door = true, cave = true, lift = true, tram = true, portal = true, gate = true }
local function StopKey(p)
    if type(p.id) == "string" then
        return (p.id:gsub("%-in$", ""):gsub("%-out$", ""):gsub("%-top$", ""):gsub("%-bottom$", ""))
    end
    return p.hint or p.kind
end
function A.MoreStops(via)
    local route, i = via and via.route, via and via.index
    if via == nil or via.hunt or type(route) ~= "table" or type(i) ~= "number" then return 0 end
    local cur = route[i]
    local last = type(cur) == "table" and A.NAMED[cur.kind] and StopKey(cur) or nil
    local n = 0
    for k = i + 1, #route do
        local p = route[k]
        if type(p) ~= "table" or p.goal then break end
        if A.NAMED[p.kind] then
            local key = StopKey(p)
            if key ~= last then n = n + 1 end
            last = key
        end
    end
    return n
end

-- The continent map a map lies in (climbs C_Map parents; cached), nil when it can't be told.
A.contCache = {}
function A.ContinentOf(map)
    if type(map) ~= "number" then return nil end
    local c = A.contCache[map]
    if c ~= nil then return c or nil end
    local m, climbed = map, 0
    for _ = 1, 8 do
        local p = Co.MapParent(m)
        if not p then break end
        m, climbed = p, climbed + 1
    end
    c = climbed > 0 and m or false
    A.contCache[map] = c
    return c or nil
end

-- Look settings: size, opacity (texture / text colour alpha: the UI never uses SetAlpha), click-through.
function A.ApplyLook()
    local f = A.frame
    if not f then return end
    local S = ns.Settings
    f:SetScale(S.Get("arrowScale"))
    f:EnableMouse(not S.Get("arrowClickThrough"))
    if f.EnableMouseWheel then f:EnableMouseWheel(not S.Get("arrowClickThrough")) end
    A.alpha = S.Get("arrowAlpha")
    A.dirty = true   -- the next frame redraws texts and colours with the new look
    local r, g, b = Th.Color("arrived")
    A.arrived:SetVertexColor(r, g, b, A.alpha)
    if A.dot then
        A.dot:SetSize(Th.Size("arrivedDot"), Th.Size("arrivedDot"))
        A.dot:SetVertexColor(r, g, b, A.alpha)
        A.ripple:SetVertexColor(r, g, b, A.alpha)
        A.breath:SetVertexColor(r, g, b, A.alpha)
    end
end

-- Hover: what it points at.
function A.Tip(self)
    local t = A.target
    if not t then return end
    local lines = {}
    lines[#lines + 1] = ("%.1f, %.1f"):format(t.x * 100, t.y * 100)
    local zone = Co.MapName(t.map)
    if zone then lines[1] = zone .. " " .. lines[1] end
    local title = t.title
    if A.source == "step" then
        local m = ns.UI.model
        local text = m and m.rows and m.rows[1] and m.rows[1].text
        if m and text then title = ns.U.Fill(ns.L.ARROW_STEP, { n = m.index or 1, text = text }) end
    end
    -- (2026-12-11 arrow extras) what it points at right now: the door / lift / stop, else the step / waypoint
    local what = A.via and A.ViaHint(A.via) or ""
    if what == "" then what = A.NextLine() or "" end
    -- (look polish) key / value look: the label stays dim (the tooltip's line colour), the value is white
    if what ~= "" then lines[#lines + 1] = ns.U.Fill(ns.L.ARROW_POINTS_AT, { what = Th.Wrap("white", what) }) end
    -- smart arrow: the way it leads ("Through the abbey door > Goal")
    local way = A.via and not A.via.hunt and ns.SmartRoute and ns.SmartRoute.RouteText()
    if way then lines[#lines + 1] = ns.U.Fill(ns.L.VIA_ROUTE, { route = Th.Wrap("white", way) }) end
    -- (2026-12-12 text review) explains the "+N" after the way line under the arrow
    if (A.more or 0) > 0 then lines[#lines + 1] = ns.U.Fill(ns.L.VIA_MORE, { n = A.more }) end
    -- (Q5, basics batch) what the mouse does on the arrow
    if not title then title = table.remove(lines, 1) end
    lines[#lines + 1] = ns.L.TIP_ARROW_CLICKS
    lines[#lines + 1] = ns.L.TIP_ARROW_DRAG
    K.Tooltip(self, title, lines)
end

-- ------------------------------------------------------------------ position (saved only when moved)
local function SavedPos()
    local m = ns.DB.char and type(ns.DB.char.modules) == "table" and ns.DB.char.modules.arrow
    if type(m) ~= "table" or type(m.x) ~= "number" or type(m.y) ~= "number" then return nil end
    return m
end

local function ApplyPos()
    local f, parent = A.frame, Co.UIParent()
    f:ClearAllPoints()
    local m = SavedPos()
    if m then f:SetPoint("CENTER", parent, "BOTTOMLEFT", m.x, m.y)
    else f:SetPoint("CENTER", parent, "CENTER", 0, 220) end
end
A.ApplyPos = ApplyPos

local function SavePos()
    if ns.safeMode or ns.DB.readOnly.char then return end
    local x, y = A.frame:GetCenter()
    if type(x) ~= "number" or type(y) ~= "number" then return end
    local m = ns.DB.Module("arrow", "char", 1)
    m.x, m.y = math.floor(x + 0.5), math.floor(y + 0.5)
end

function A.ResetPos()
    local m = SavedPos()
    if m and not ns.safeMode and not ns.DB.readOnly.char then m.x, m.y = nil, nil end
    if A.frame then ApplyPos() end
end

-- The hint's text box is this wide (up to 2 lines). A flight hint shows the flight points' short names
-- ("Thelsamar, Loch Modan" -> "Thelsamar"): everything from a comma up to the next " to " or "(" is left out.
A.VIA_WIDTH = 240
-- a place name put inside a sentence ("Go to the Barrens"): SmartRoute.InSentence, the one helper
function A.InSentence(s)
    local SR = ns.SmartRoute
    return (SR and SR.InSentence) and SR.InSentence(s) or s
end
function A.ViaHint(via)
    local h = via and via.hint or ""
    if via and via.travel and via.travel.kind == "fly" then
        h = h:gsub(",[^%(]-( to )", "%1"):gsub(",[^%(]-(%s*%()", " (")
        h = h:gsub(",[^%(]*$", "")
    end
    return h
end

-- (look polish, the user 2026-12-11 "Yes, all of them") The way line with "+N" (VIA_PLUS): the "+N" part in
-- color.viaPlus (a light grey, apart from the blue hint), and never alone on the second line: when hint + "  +N" is wider than A.VIA_WIDTH (bigger text,
-- the Readable font, a long place name) the hint is broken by hand so its last words share the last line with
-- "+N". A first part that can't fit one line itself keeps the plain wrap. `line` is plain text.
local function Width(s)
    local m = A.measure
    if not (m and m.GetStringWidth) then return nil end
    m:SetText(s)
    local w = m:GetStringWidth()
    return type(w) == "number" and w > 0 and w or nil
end
function A.WayLine(line, n)
    local full = ns.U.Fill(ns.L.VIA_PLUS, { text = "\1", n = n })
    local a, b = full:match("^(.-)\1(.*)$")
    if not a then return ns.U.Fill(ns.L.VIA_PLUS, { text = line, n = n }) end
    local function Dim(s) return s:find("%S") and Th.Wrap("viaPlus", s) or s end
    local plain = a .. line .. b
    local w = Width(plain)
    if w and w > A.VIA_WIDTH then
        local words = {}
        for word in line:gmatch("%S+") do words[#words + 1] = word end
        -- the first line as full as the box allows (like the game's own wrap), as long as at least one word and
        -- "+N" still fit on the second
        for k = #words - 1, 1, -1 do
            local fw = Width(a .. table.concat(words, " ", 1, k))
            local lw = Width(table.concat(words, " ", k + 1) .. b)
            if fw and lw and fw <= A.VIA_WIDTH and lw <= A.VIA_WIDTH then
                return Dim(a) .. table.concat(words, " ", 1, k) .. "\n" .. table.concat(words, " ", k + 1) .. Dim(b)
            end
        end
    end
    return Dim(a) .. line .. Dim(b)
end

-- (look polish) How far (frame units) a text box `width` wide, centred under the arrow, must move sideways to stay
-- on the screen: the arrow frame is clamped to the screen, its text isn't. 0 when it fits or can't be measured.
function A.EdgeShift(width)
    local f, p = A.frame, Co.UIParent()
    if not (f and p and f.GetLeft and type(width) == "number" and width > 0) then return 0 end
    local l, r = f:GetLeft(), f:GetRight()
    if not (l and r) then return 0 end
    local k = f:GetEffectiveScale() / p:GetEffectiveScale()
    local sw = (p:GetWidth() or 0) / k
    if sw <= 0 then return 0 end
    local cx, half = (l + r) / 2, width / 2
    if half * 2 >= sw then return sw / 2 - cx end
    if cx - half < 0 then return half - cx end
    if cx + half > sw then return sw - half - cx end
    return 0
end

-- What the arrow leads to when no via point says it (v0.3.1 fix: the arrow never shows a bare distance): a kill
-- step with spawn spots "To spawn spot 1 of 12" (the round starts at the spot you reach first), a step its own
-- text, a map waypoint its title, the corpse "Your corpse". Plain text (no colour / icon codes).
local function PlainLine(s)
    if type(s) ~= "string" then return nil end
    s = s:gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|H.-|h(.-)|h", "%1")
    s = ns.U.Plain(s):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    return s ~= "" and s or nil
end
function A.NextLine()
    local L, t = ns.L, A.target
    if not t then return nil end
    -- (2026-12-11 corpse run) a dungeon death leads back to its entrance: "Back into the dungeon"
    if A.source == "corpse" then return t.dungeon and L.CORPSE_DUNGEON or L.ARROW_NEXT_CORPSE end
    if A.source == nil or A.source == "step" then
        local H, SP = ns.Hunt, ns.Spots
        if H and SP and H.On() and H.centreFor ~= t and H.Kind(t) == "spots" then
            -- (2026-12-11: the camps planned from where you stand; 2026-12-12, the user: "Plan <=8, show quest count" -
            -- no spot count here, the quest's own counter shows once the hunt starts)
            local ok, list = pcall(SP.Planned or SP.For, t)
            if ok and list and list[1] then return L.SPOT_NEAR end
        end
        local m = ns.UI and ns.UI.model
        local text = m and m.rows and m.rows[1] and PlainLine(m.rows[1].text)
        return text or L.ARROW_NEXT_STEP
    end
    return PlainLine(t.title) or L.ARROW_NEXT_WAYPOINT
end

-- ------------------------------------------------------------------ building
A.CORPSE_MARK = 18   -- the gravestone left of the distance, px (about the distance line's height)
local function Build()
    local size = Th.Size("arrow")
    local f = CreateFrame("Frame", nil, Co.UIParent())
    A.frame = f
    f:SetFrameStrata("MEDIUM")
    f:SetSize(size, size)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    -- locked: Alt+drag still moves it (v0.2 M3)
    f:SetScript("OnDragStart", function(self)
        if not ns.Settings.Get("locked") or Co.Modifier("alt") then self:StartMoving() end
    end)
    -- (look polish) dropped somewhere new: redraw, so the text below re-checks the screen edges
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() SavePos() A.dirty = true end)
    -- v0.2 M3: right-click menu, hover, mouse wheel = size
    f:SetScript("OnMouseUp", function(self, button)
        if button == "RightButton" then ns.Errors.Click("ui", function() ns.Menu.Open(self, A.MenuItems()) end) end
    end)
    f:SetScript("OnEnter", function(self) ns.Errors.Call("ui", A.Tip, self) end)
    f:SetScript("OnLeave", K.HideTooltip)
    f:SetScript("OnMouseWheel", function(_, delta)
        if ns.Settings.Get("locked") then return end
        local d = ns.Settings.byKey.arrowScale
        ns.Settings.Set("arrowScale", ns.U.Clamp(math.floor((ns.Settings.Get("arrowScale") + (delta > 0 and 0.1 or -0.1)) * 10 + 0.5) / 10, d.min, d.max))
    end)
    A.tex = f:CreateTexture(nil, "ARTWORK")
    A.tex:SetSize(size, size)
    A.tex:SetPoint("CENTER")
    Th.Glyph(A.tex, "arrow")
    A.arrived = f:CreateTexture(nil, "ARTWORK", nil, 1)
    A.arrived:SetSize(size, size)
    A.arrived:SetPoint("CENTER")
    Th.Glyph(A.arrived, "arrived")
    A.arrived:SetVertexColor(Th.Color("arrived"))
    A.arrived:Hide()
    -- (2026-12-11 arrow extras) the arrived look: a centre dot inside the ring (our own round dot) and one ripple
    -- (the ring's art growing out and fading) on arrival; the ring breathes (A.Ring)
    A.dot = f:CreateTexture(nil, "ARTWORK", nil, 2)
    A.dot:SetSize(Th.Size("arrivedDot"), Th.Size("arrivedDot"))
    A.dot:SetPoint("CENTER")
    Th.Glyph(A.dot, "arrivedDot")
    A.dot:Hide()
    -- (look polish, the user 2026-12-11 "Yes, all of them") the ripple is a plain ring (slot.arrivedRipple), so no
    -- second tick grows out of the badge; a theme without that slot ripples its own ring art
    A.ripple = f:CreateTexture(nil, "ARTWORK", nil, 0)
    A.ripple:SetSize(size, size)
    A.ripple:SetPoint("CENTER")
    Th.Glyph(A.ripple, Th.Has("slot.arrivedRipple") and "arrivedRipple" or "arrived")
    A.ripple:Hide()
    -- ... and when the ring art has its own tick (flag.arrivedHasTick) only this plain ring breathes over it, the
    -- tick stays still (A.Ring)
    A.breath = f:CreateTexture(nil, "ARTWORK", nil, 2)
    A.breath:SetSize(size, size)
    A.breath:SetPoint("CENTER")
    Th.Glyph(A.breath, Th.Has("slot.arrivedBreath") and "arrivedBreath" or "arrived")
    A.breath:Hide()
    A.dist = K.Text(f, "arrow", "white", "CENTER")
    A.dist:SetPoint("TOP", f, "BOTTOM", 0, -2)
    -- corpse marker (v0.2 art); (look polish) left of the distance, so it no longer splits the distance and the way
    -- line apart
    A.corpse = f:CreateTexture(nil, "ARTWORK")
    A.corpse:SetSize(A.CORPSE_MARK, A.CORPSE_MARK)
    A.corpse:SetPoint("RIGHT", A.dist, "LEFT", -4, 0)
    Th.Glyph(A.corpse, "arrow.corpse")
    A.corpse:SetVertexColor(Th.Color("corpse"))
    A.corpse:Hide()
    -- "Go to <zone>" when the spot is in another zone of the same continent
    A.zone = K.Text(f, "goal", "zone", "CENTER")
    A.zone:SetPoint("TOP", A.dist, "BOTTOM", 0, -2)
    -- smart arrow: the way to take ("Through the abbey door"); (2026-12-11) the goal's distance along the route is
    -- the big number itself now (no "Goal:" line)
    A.viaText = K.Text(f, "goal", "viaText", "CENTER")
    A.viaText:SetPoint("TOP", A.dist, "BOTTOM", 0, -2)
    -- fixed width + wrap: a long hint never runs off screen (the frame's scale already follows the arrow size setting)
    A.viaText:SetWidth(A.VIA_WIDTH)
    A.viaText:SetWordWrap(true)
    A.viaText:SetMaxLines(2)
    -- (look polish) the same font with no width, never shown: measures the way line so "+2" is never left alone on
    -- its second line (A.WayLine)
    A.measure = K.Text(f, "goal", "viaText", "CENTER")
    A.measure:SetPoint("TOP", f, "BOTTOM", 0, -2)
    A.measure:Hide()
    ApplyPos()
    A.ApplyLook()
    f:Hide()
end

-- ------------------------------------------------------------------ maths
-- Angle to the range -pi..pi.
local function Norm(a)
    a = a % TWO_PI
    if a > PI then a = a - TWO_PI end
    return a
end
A.Norm = Norm

local function Lerp(k1, k2, t)
    local r1, g1, b1 = Th.Color(k1)
    local r2, g2, b2 = Th.Color(k2)
    return r1 + (r2 - r1) * t, g1 + (g2 - g1) * t, b1 + (b2 - b1) * t
end

-- Colour for an angle off the facing (0 = straight ahead, pi = behind).
function A.ColorFor(rot)
    local t = math.abs(Norm(rot)) / PI
    if t <= 0.5 then return Lerp("arrowAhead", "arrowSide", t * 2) end
    return Lerp("arrowSide", "arrowBehind", (t - 0.5) * 2)
end

-- 8-argument texture coordinates that rotate the texture by `rot` around its centre.
function A.RotCoords(rot)
    local s, c = math.sin(rot), math.cos(rot)
    local function P(x, y) return 0.5 + x * c - y * s, 0.5 + x * s + y * c end
    local ulx, uly = P(-0.5, -0.5)
    local llx, lly = P(-0.5, 0.5)
    local urx, ury = P(0.5, -0.5)
    local lrx, lry = P(0.5, 0.5)
    return ulx, uly, llx, lly, urx, ury, lrx, lry
end

local function Rotate(rot)
    if A.tex.SetRotation then A.tex:SetRotation(rot)
    else A.tex:SetTexCoord(A.RotCoords(rot)) end
end

-- ------------------------------------------------------------------ updating
local function StopRetry()
    if A.retry then
        A.retry:Cancel()
        A.retry = nil
    end
end

local function StartRetry()
    if A.retry then return end
    -- only when there's a chance: the features are on (an API that is missing never comes back)
    if not (ns.Feature.IsOn("position") and ns.Feature.IsOn("worldpos") and ns.Feature.IsOn("facing")) then return end
    A.retry = Co.Ticker(A.RETRY, function() ns.Errors.Call("ui", A.Update) end)
end

local function SetShown(show)
    local f = A.frame
    if show then
        if not f:IsShown() then
            A.elapsed = A.POLL   -- read the position on the first frame
            f:SetScript("OnUpdate", A.OnUpdate)
            f:Show()
        end
    elseif f:IsShown() then
        f:SetScript("OnUpdate", nil)
        f:Hide()
        -- (tos A5: no animation runs while hidden; the next Draw starts the ring again)
        A.StopRing()
    end
end

-- The arrow pulse (smart arrow: a door / gate point passed): the arrow itself dips to alpha.arrowPulseLow and
-- back, once, over motion.arrowPulse (0.3 s). Nothing with reduced motion, with the smart arrow off or while it
-- points straight. A.pulses counts the passes (also when nothing animates).
function A.Pulse()
    A.pulses = (A.pulses or 0) + 1
    local d = Th.Motion("arrowPulse")
    local t, SR = A.tex, ns.SmartRoute
    if d <= 0 or not (t and t.CreateAnimationGroup) then return false end
    local hunt = A.via and A.via.hunt
    if not hunt and (not (SR and SR.On()) or (A.target and SR.straightFor == A.target)) then return false end
    if not A.pulseAnim then
        local ag = t:CreateAnimationGroup()
        local down, up = ag:CreateAnimation("Alpha"), ag:CreateAnimation("Alpha")
        down:SetOrder(1)
        up:SetOrder(2)
        A.pulseAnim, A.pulseDown, A.pulseUp = ag, down, up
    end
    local low = Th.Alpha("arrowPulseLow", 0.35)
    A.pulseDown:SetFromAlpha(1)
    A.pulseDown:SetToAlpha(low)
    A.pulseDown:SetDuration(d / 2)
    A.pulseUp:SetFromAlpha(low)
    A.pulseUp:SetToAlpha(1)
    A.pulseUp:SetDuration(d / 2)
    A.pulseAnim:Stop()
    A.pulseAnim:Play()
    return true
end

-- (2026-12-11 arrow extras) The arrived look, all values theme keys (Theme\Dark.lua):
-- the ring breathes (scale 100 % <-> size.arrivedBreathPct, alpha 1 <-> alpha.arrivedBreathLow, one way in
-- motion.arrivedBreath s, bouncing), the centre dot (size.arrivedDot) stays still, and one ripple (the ring's art from
-- 100 % to size.arrivedRipplePct while alpha.arrivedRippleStart -> 0 over motion.arrivedRipple s) on a fresh arrival.
-- Reduced motion (motion 0): a still ring and dot, no ripple. A.breathing / A.ripples tell the tests what runs.
local function Scaler(ag, order)
    local a = ag:CreateAnimation("Scale")
    a:SetOrder(order or 1)
    if a.SetOrigin then a:SetOrigin("CENTER", 0, 0) end
    return a
end
-- (look polish, the user 2026-12-11 "Looks good, hide dot on tick") a theme whose ring art has its own tick
-- (flag.arrivedHasTick) shows no dot, and its badge breathes with alpha only (no scale, no second ring: the user
-- 2026-12-13 "dubble ring ... glitchy"), so the tick never swims or doubles. Other themes keep the dot and scale+fade.
function A.HasTick() return Th.Raw("flag.arrivedHasTick") == true end
function A.StopRing()
    if A.breathAnim then A.breathAnim:Stop() end
    if A.rippleAnim then A.rippleAnim:Stop() end
    if A.ripple then A.ripple:Hide() end
    if A.breath then A.breath:Hide() end
    if A.arrived then A.arrived:SetAlpha(1) end
    A.breathing = false
end
function A.Ring(on, fresh)
    if not A.arrived then return end
    local tick = A.HasTick()
    A.arrived:SetShown(on and true or false)
    A.dot:SetShown((on and not tick) and true or false)
    if not on then A.StopRing() return end
    local d = Th.Motion("arrivedBreath")
    local tex = A.arrived
    -- the animation changed (theme switch tick <-> no tick): start over with the right kind
    if A.breathAnim and A.breathTick ~= tick then
        A.breathAnim:Stop()
        A.breathAnim, A.breathScale, A.breathing = nil, nil, false
        tex:SetAlpha(1)
    end
    -- (2026-12-13) no second ring any more: a tick badge itself fades, no scale
    A.breath:Hide()
    if d > 0 and tex.CreateAnimationGroup then
        if not A.breathAnim then
            A.breathTick = tick
            local ag = tex:CreateAnimationGroup()
            ag:SetLooping("BOUNCE")
            A.breathAnim, A.breathAlpha = ag, nil
            if not tick then A.breathScale = Scaler(ag, 1) end
            A.breathAlpha = ag:CreateAnimation("Alpha")
            A.breathAlpha:SetOrder(1)
        end
        if not A.breathing then
            if A.breathScale then
                local s = Th.Size("arrivedBreathPct") / 100
                A.breathScale:SetScaleFrom(1, 1)
                A.breathScale:SetScaleTo(s, s)
                A.breathScale:SetDuration(d)
            end
            A.breathAlpha:SetFromAlpha(1)
            A.breathAlpha:SetToAlpha(Th.Alpha("arrivedBreathLow", 0.8))
            A.breathAlpha:SetDuration(d)
            A.breathAnim:Play()
            A.breathing = true
        end
    elseif A.breathing then
        A.breathAnim:Stop()
        A.breathing = false
    end
    local rd = Th.Motion("arrivedRipple")
    if fresh and rd > 0 and A.ripple.CreateAnimationGroup then
        if not A.rippleAnim then
            local ag = A.ripple:CreateAnimationGroup()
            A.rippleAnim, A.rippleScale, A.rippleAlpha = ag, Scaler(ag, 1), ag:CreateAnimation("Alpha")
            A.rippleAlpha:SetOrder(1)
            ag:SetScript("OnFinished", function() A.ripple:Hide() end)
        end
        local s = Th.Size("arrivedRipplePct") / 100
        A.rippleScale:SetScaleFrom(1, 1)
        A.rippleScale:SetScaleTo(s, s)
        A.rippleScale:SetDuration(rd)
        A.rippleAlpha:SetFromAlpha(Th.Alpha("arrivedRippleStart", 0.8))
        A.rippleAlpha:SetToAlpha(0)
        A.rippleAlpha:SetDuration(rd)
        A.ripple:Show()
        A.rippleAnim:Stop()
        A.rippleAnim:Play()
        A.ripples = (A.ripples or 0) + 1
    end
end

-- Reads the position and works out bearing + yards. false when it can't.
-- Smart arrow: Engine\SmartRoute.lua may hand back a door / gate / path point to aim at first (A.via); on any
-- trouble (error, a point that can't be measured) the arrow points straight at the target as before.
local function ReadPosition()
    local t = A.target
    local pm, px, py = ns.Geo.Player()
    if not pm then return false end
    local aim, via = t, nil
    -- hunt path (v0.3): round the loop of a kill / collect step once you are in its area; else the smart arrow
    if ns.Hunt then
        local ok, a, v = ns.Errors.Call("huntpath", ns.Hunt.Aim, t, pm, px, py, A.source)
        if ok and a and v then aim, via = a, v end
    end
    -- v0.3.1 P3: a far step target may be faster by flight / boat / hearth / class teleport (Engine\TravelPick.lua):
    -- the smart arrow then leads to the flight master or dock; hearth / teleport only change the hint line
    local pick
    if not via and ns.TravelPick and A.source == "step" then
        local ok, p = ns.Errors.Call("travelpick", ns.TravelPick.Pick, t, pm, px, py)
        if ok then pick = p end
    end
    if not via and ns.SmartRoute then
        local goal = (pick and pick.aim) or t
        local ok, a, v = ns.Errors.Call("smartarrow", ns.SmartRoute.Aim, goal, pm, px, py)
        if ok and a and v then aim, via = a, v
        elseif goal ~= t then aim = goal end
    end
    if pick then
        local d = ns.Geo.Distance(pm, px, py, t.map, t.x, t.y)
        via = { travel = pick, hint = pick.hint, point = via and via.point or pick.aim or t, index = via and via.index,
            route = via and via.route, kind = via and via.kind, goalYards = d }
    end
    local bearing, yards = ns.Geo.Bearing(pm, px, py, aim.map, aim.x, aim.y)
    if not bearing and via then
        aim, via = t, nil
        bearing, yards = ns.Geo.Bearing(pm, px, py, t.map, t.x, t.y)
    end
    if not bearing then return false end
    -- passed a via point on the way to the same target: the route moved on, or it was planned again because you
    -- walked through into another room (not after going off the route): pulse the arrow
    local old, st = A.via, ns.SmartRoute and ns.SmartRoute.state
    if via and via.hunt then
        -- hunt path: a loop point reached
        if old and old.hunt and A.viaTarget == t and via.index ~= old.index then ns.Errors.Call("ui", A.Pulse) end
    elseif old and not old.hunt and st and A.viaTarget == t and (not via or via.point ~= old.point) and ns.SmartRoute.On()
        and ns.SmartRoute.straightFor ~= t then
        local moved = st.route == old.route and via and (via.index or 0) > (old.index or 0)
        local through = st.route ~= old.route and st.why == "room"
        -- (2026-12-11, the steady arrow's eased turn to the goal: its end is no "moved on")
        local last = st.route == old.route and not via and not old.turnGoal
        if moved or through or last then ns.Errors.Call("ui", A.Pulse) end
    end
    A.viaTarget = via and t or nil
    A.bearing, A.yards, A.playerMap, A.aim, A.via = bearing, yards, pm, aim, via
    A.aboard = A.Aboard(t, pm, px, py, pick)
    -- (2026-12-11 arrival) the stuck-at-the-goal tracker reads with the arrow too (Engine\Arrival.lua)
    if ns.Arrival then ns.Errors.Call("ui", ns.Arrival.Sample, t) end
    -- (2026-12-11 arrow extras) the arrival time's closing speed, and when this target was first read ("Arrived in")
    local now = Co.Now and Co.Now() or 0
    A.EtaSample(t, A.PathYards(), now)
    if A.firstFor ~= t then A.firstFor, A.firstAt = t, now end
    A.dirty = true   -- yards / map can only change here (the 0.25 s poll)
    return true
end

-- (2026-12-07) on a boat / zeppelin: the step's ride (Engine\Ride.lua phase "board") or the travel pick's leg (moving
-- at ride speed in the dock-to-landing corridor). Returns the line to show ("Stay aboard - to Auberdine", or "Get off
-- now" once stopped by the landing), nil when not on board. Display only (Ride.lua tos condition 1).
A.GETOFF_YARDS, A.STOPPED = 120, 2
-- the boat / zeppelin of travel-table leg `leg` carries you right now (read within the last 2 s)
function A.Carried(leg, now) return leg ~= nil and A.boardLeg == leg and now - (A.boardAt or 0) <= 2 end
function A.Aboard(t, pm, px, py, pick)
    local R, Geo = ns.Ride, ns.Geo
    if not (R and t) then return nil end
    local now = Co.Now and Co.Now() or 0
    local c, wx, wy = Geo.World(pm, px, py)
    -- own speed sample (yd/s over the last read or two)
    local s, speed = A.speedAt, nil
    if c and s and s.c == c and now > s.t then speed = math.sqrt((wx - s.x) ^ 2 + (wy - s.y) ^ 2) / (now - s.t) end
    if speed then A.speed = speed end
    if c and (not s or now - s.t >= 0.75 or s.c ~= c) then
        A.speedAt = { c = c, x = wx, y = wy, t = now }
        -- (2026-12-22) ride speed in this many samples in a row, as Ride.lua: one Blink on the pier is no boat
        A.fast = speed and speed >= R.SPEED and speed <= R.SPEED_MAX and (A.fast or 0) + 1 or 0
    end
    local step, onBoard
    if (A.source == "step" or A.source == nil) and R.OnBoard(t) and R.Kind(t) ~= "tram" then
        step, onBoard = t, true
    elseif (pick and (pick.kind == "boat" or pick.kind == "zeppelin") and pick.leg)
        or (not pick and A.source == "step" and A.boardLeg and now - (A.boardAt or 0) <= 120) then
        -- (2026-12-22) no pick any more: the ride is over (TravelPick lets go by the landing), its last yards and "Get off
        -- now" still show, until you walk; or the position was gone for a moment out at sea: on board again
        local leg = pick and pick.leg or A.boardLeg
        step = { type = "ride", leg = leg }
        local dock, to = R.Dock(step), R.To(step)
        -- (once on board, for as long as it carries you, and after a gap in the readings again: a boat's way bends out of
        -- the corridor)
        local same = A.boardLeg == leg and now - (A.boardAt or 0) <= 120
        onBoard = c and (A.speed or 0) >= R.SPEED and A.speed <= R.SPEED_MAX and (A.Carried(leg, now)
            or same and (A.fast or 0) >= 2 or (A.fast or 0) >= R.FAST_READS and (R.InCorridor(c, wx, wy, dock, to)
                or R.OverThere(c, dock, to))) or false
        if not pick and not onBoard and (Co.RunSpeed and select(2, Co.RunSpeed()) or 0) > 0 then
            A.boardLeg = nil
            return nil
        end
        if onBoard then A.boardLeg, A.boardAt = leg, now
        -- (stopped again: still "on board" for a while after riding - the landing's "Get off now")
        elseif A.boardLeg == leg and now - (A.boardAt or 0) <= 120 then onBoard = "after" end
    end
    if not onBoard then return nil end
    local to = R.To(step)
    local d = to and Geo.Distance(pm, px, py, to.map, to.x, to.y)
    if d and d <= A.GETOFF_YARDS and (A.speed or 0) < A.STOPPED then return ns.L.STAGE_GET_OFF end
    if onBoard == "after" then return nil end
    local place = to and Co.MapName(to.map)
    return ns.U.Fill(ns.L.STAGE_STAY_ABOARD, { place = place and A.InSentence(place) or ns.L.VIA_TRAVEL_THERE })
end

-- (2026-12-07, the steady arrow's text) a turn word for the angle off your facing: ahead / left / right / behind,
-- with TURN_HOLD degrees of hysteresis (the word only changes once well inside the next band).
-- (2026-12-07, phase 3: the player-feel judge saw "ahead" / "on your right" / "ahead" within 0.5 s while you turn
-- onto a new point) For the same line (base) the word also changes only once the new word held TURN_WAIT s (reads in
-- a row), and never back to the word it said before until TURN_BACK s after it left it. A new line starts fresh.
A.TURN_AHEAD, A.TURN_BEHIND, A.TURN_HOLD = math.rad(30), math.rad(150), math.rad(20)
A.TURN_WAIT, A.TURN_BACK = 0.45, 2.25
function A.TurnWord(rot, base)
    local a = Norm(rot)
    local abs = math.abs(a)
    local function Band(slack)
        if abs <= A.TURN_AHEAD + slack then return "ahead" end
        if abs >= A.TURN_BEHIND - slack then return "behind" end
        return a > 0 and "left" or "right"
    end
    local now = Co.Now and Co.Now() or 0
    if base ~= A.turnBase or not A.turn then
        A.turnBase, A.turn, A.turnPrev, A.turnAt, A.turnWant, A.turnSince = base, Band(0), nil, now, nil, nil
        return A.turn
    end
    local cur = A.turn
    -- the current word holds while the angle is within its band widened by TURN_HOLD
    local keep
    if cur == "ahead" then keep = abs <= A.TURN_AHEAD + A.TURN_HOLD
    elseif cur == "behind" then keep = abs >= A.TURN_BEHIND - A.TURN_HOLD
    elseif cur == "left" then keep = a > 0 and abs > A.TURN_AHEAD - A.TURN_HOLD and abs < A.TURN_BEHIND + A.TURN_HOLD
    else keep = a < 0 and abs > A.TURN_AHEAD - A.TURN_HOLD and abs < A.TURN_BEHIND + A.TURN_HOLD end
    if keep then A.turnWant, A.turnSince = nil, nil return cur end
    local want = Band(0)
    if want ~= A.turnWant then A.turnWant, A.turnSince = want, now end
    if now - A.turnSince < A.TURN_WAIT then return cur end
    if want == A.turnPrev and now - (A.turnAt or 0) < A.TURN_BACK then return cur end
    A.turnPrev, A.turn, A.turnAt, A.turnWant, A.turnSince = cur, want, now, nil, nil
    return A.turn
end

-- (2026-12-07) the colour changes only once the new colour has held COLOR_HOLD s (a change beyond COLOR_MARGIN);
-- smaller changes follow at once.
A.COLOR_HOLD, A.COLOR_MARGIN = 0.2, math.rad(10)
function A.HeldColorAngle(rot, elapsed)
    local a = math.abs(Norm(rot))
    if not A.colA or not elapsed then A.colA, A.colWait = a, 0 return a end
    if math.abs(a - A.colA) <= A.COLOR_MARGIN then
        A.colA, A.colWait = a, 0
    else
        A.colWait = (A.colWait or 0) + elapsed
        if A.colWait >= A.COLOR_HOLD then A.colA, A.colWait = a, 0 end
    end
    return A.colA
end

-- Draws with the last bearing and the facing now. false when the facing can't be read.
-- Optimizer #2: between position reads (A.dirty false) only the rotation and its colour change; texts, zone
-- line, anchors, shown state and the arrival sound wait for the next read.
-- (round 25, steadier arrow) the arrow's world bearing is eased toward the one read: small changes over
-- EASE s (at most RATE rad/s), a change of SNAP rad or more at once; the player's own turning (facing) is never eased.
A.EASE, A.RATE, A.SNAP = 0.18, math.rad(400), math.rad(60)
-- (round 25) "Arrived" holds until you are LEAVE yd past the radius (no flicker at its edge)
A.LEAVE = 3
-- (2026-12-11 arrow extras) "Arrived in 0:42" shows this long, then "You're there"
A.ARRIVED_IN_SHOW = 5
local function Ease(elapsed)
    local b = A.bearing
    if not A.shown or not elapsed or elapsed <= 0 then A.shown = b return b end
    local d = Norm(b - A.shown)
    if math.abs(d) >= A.SNAP then A.shown = b return b end
    local step = d * math.min(1, elapsed / A.EASE)
    local cap = A.RATE * elapsed
    if step > cap then step = cap elseif step < -cap then step = -cap end
    A.shown = Norm(A.shown + step)
    return A.shown
end
A.Ease = Ease

-- The arrival radius of the target: a step's ST.ArriveRadius (15 yd on foot, 25 mounted, 40 faster; its own small r
-- in our rooms, on via steps and indoors), any other target its r.
function A.ArriveRadius(t)
    local r = t.r or ns.Format.DEFAULT_RADIUS
    local STy = ns.StepTypes
    if (A.source == "step" or A.source == nil) and STy and STy.ArriveRadius and t.type then
        local ok, ar = pcall(STy.ArriveRadius, t)
        if ok and type(ar) == "number" then r = ar end
    end
    return r
end

-- The arrow's colour for an angle off the facing (the colour hold) and the corpse's own.
-- (2026-12-11 arrow extras) within A.EXACT of straight ahead it takes its own colour (color.arrowExact); A.exact says so
-- (look polish) with a hold: on within A.EXACT (4 deg), off only past A.EXACT_OFF (6 deg), so it doesn't flicker at the edge
A.EXACT = math.rad(4)
A.EXACT_OFF = math.rad(6)
local function Paint(rot, elapsed, alpha)
    local a = A.HeldColorAngle(rot, elapsed)
    local cr, cg, cb
    A.exact = a <= (A.exact and A.EXACT_OFF or A.EXACT)
    if A.exact then cr, cg, cb = Th.Color("arrowExact") else cr, cg, cb = A.ColorFor(a) end
    if A.source == "corpse" then cr, cg, cb = Th.Color("corpse") A.exact = false end
    A.tex:SetVertexColor(cr, cg, cb, alpha)
end

-- The arrow holds still (the arrived ring + the action line, no turning) at a flight master, a dock or a lift:
-- inside its HOLD radius, and until you walk HOLD_LEAVE yd out of it. (2026-12-19: moved here from the old arrow)
A.HOLD = { fly = 8, boat = 15, zeppelin = 15, tram = 15, gossip = 8, lift = 15 }   -- held-still radius by kind
A.HOLD_LEAVE = 5                                                                   -- yards past it before it lets go
function A.Held(via, yards)
    if not (via and type(yards) == "number") then A.heldFor = nil return false end
    local kind = via.travel and via.travel.kind or (via.held and "lift") or nil
    local r = kind and A.HOLD[kind]
    if not r then A.heldFor = nil return false end
    local key = via.travel or via.point
    if yards <= r or (A.heldFor == key and yards <= r + A.HOLD_LEAVE) then
        A.heldFor = key
        return true
    end
    A.heldFor = nil
    return false
end
-- the arrow leads the way: the arrow mode "steady" (the default; an old save's "walk" reads as it too)
local function Smart()
    local S = ns.Settings
    if not (S and S.ArrowMode) then return false end
    local ok, m = pcall(S.ArrowMode)
    return ok and m == "steady"
end

local function Draw(elapsed)
    local facing = Co.Facing()
    -- (phase 6, ride_step "no-facing": on a boat / zeppelin only the text shows, which needs no facing)
    if type(facing) ~= "number" and A.aboard ~= nil and A.bearing then facing = 0 end
    if type(facing) ~= "number" or not A.bearing then return false end
    local r = A.ArriveRadius(A.target)
    local via = A.via
    local here = not via and r > 0 and A.yards <= r   -- a via point is never "there": the goal is
    if not here and not via and r > 0 and A.wasHere and A.hereFor == A.target and A.yards <= r + A.LEAVE then here = true end
    -- (2026-12-11 arrival) stuck next to the goal as close as the way gets: the same ring and "Arrived"
    -- (Engine\Arrival.lua; it goes again once you walk away from a target that doesn't tick)
    if not here and A.source ~= "corpse" and ns.Arrival and ns.Arrival.Here(A.target) then here = true end
    -- the map knows the goal's floor and you may be on another one: not "You're there" yet
    if here and A.source ~= "corpse" and ns.Lead and ns.Lead.OtherFloor and ns.Lead.OtherFloor(A.target) then here = false end
    -- (2026-12-11 corpse run) the game says you can revive here (CORPSE_IN_RANGE): the arrived ring + "Close enough to revive"
    local reach = A.source == "corpse" and ns.CorpseRun ~= nil and ns.CorpseRun.inRange == true
    if reach then here = true end
    A.hereFor = here and A.target or nil
    -- held still at a flight master / dock / lift: the arrived ring and the action line, no turning
    local smart = Smart()
    local held = not here and via ~= nil and smart and A.Held(via, A.yards)
    -- on a boat / zeppelin: the text only
    local aboard = A.aboard
    local still = here or held or aboard ~= nil
    local alpha = A.alpha or 1
    local shown = Ease(elapsed)
    if not A.dirty then
        if not still then
            local rot = Norm(shown - facing)
            Rotate(rot)
            -- (one colour rule everywhere, the user 2026-12-03: a door / walk / hunt point too goes red -> green by
            -- direction; only the corpse arrow keeps its own colour)
            Paint(rot, elapsed, alpha)
        end
        A.rotation = shown - facing
        return true
    end
    A.dirty = false
    A.tex:SetShown(not still)
    -- (2026-12-11 arrow extras) the breathing ring + centre dot; one ripple on a fresh arrival (not when held at a
    -- flight master / lift, not for the revive range)
    local fresh = here and not A.wasHere and not reach
    A.Ring((here or held) and true or false, fresh)
    local corpse = A.source == "corpse"
    A.corpse:SetShown(corpse)
    local rot = Norm(shown - facing)
    local now = Co.Now and Co.Now() or 0
    if not (here or held) then A.awayFor = A.target end
    -- "Arrived in 0:42" for ARRIVED_IN_SHOW s when you walked here (not when the target was set where you stand)
    if fresh and A.awayFor == A.target and A.firstFor == A.target and A.firstAt then
        A.arrivedFor, A.arrivedIn, A.arrivedUntil = A.target, now - A.firstAt, now + A.ARRIVED_IN_SHOW
    end
    if here or held then
        local text = ns.L.ARRIVED
        if reach then text = ns.L.CORPSE_IN_RANGE
        elseif here and A.arrivedFor == A.target and A.arrivedUntil and now < A.arrivedUntil then
            text = ns.U.Fill(ns.L.ARRIVED_IN, { t = ns.Locale.Duration(A.arrivedIn) })
        end
        A.dist:SetText(text)
        local tr, tg, tb = Th.Color("arrivedText")
        A.dist:SetTextColor(tr, tg, tb, alpha)
        -- the arrival sound (off by default; once per target)
        if here and not A.wasHere and ns.Settings.Get("arrivalSound") then Co.PlaySound(Co.SoundKit("MAP_PING")) end
    elseif aboard then
        A.dist:SetText(aboard)
        local tr, tg, tb = Th.Color("arrowText")
        A.dist:SetTextColor(tr, tg, tb, alpha)
    else
        Rotate(rot)
        Paint(rot, elapsed, alpha)
        -- (2026-12-11 arrow extras) the yards left along the way, with the arrival time while you close in
        A.dist:SetText(A.DistanceText(A.PathYards() or A.yards, A.EtaSeconds(now)))
        local dr, dg, db = Th.Color("arrowText")
        A.dist:SetTextColor(dr, dg, db, alpha)
    end
    A.wasHere = here
    -- smart arrow: "Through the abbey door" while it leads to a point first (the big number is the way along the route)
    -- v0.3.1 fix (the user: "always have some text of what's to come next"): with no via point the same line says
    -- what the arrow leads to (the spawn spots, the step, the waypoint), never a bare distance
    -- (steady arrow) the line ends with a turn word: "Through the abbey door - on your left"
    -- (2026-12-11 arrow extras) and "+2" when more named stops (doors, lifts, caves ...) follow this one
    -- (look polish) the gravestone sits left of the distance now: the way line follows the distance straight on
    local below = A.dist
    local line = via and A.ViaHint(via) or ""
    -- (2026-12-22, the user: "Yes, say it") the last leg goes up or down a stair: "Upstairs" / "Downstairs"
    if line == "" and not via and not here and A.source ~= "corpse" and ns.Lead and ns.Lead.StairText then
        line = ns.Lead.StairText(A.target) or ""
    end
    if line == "" then line = A.NextLine() or "" end
    if aboard then line = "" end
    if line ~= "" and not (here or held) and smart then
        line = ns.U.Fill(ns.L.STAGE_TURN_LINE, { text = line, turn = ns.L["STAGE_TURN_" .. A.TurnWord(rot, line):upper()] })
    end
    A.more = (line ~= "" and not (here or held)) and A.MoreStops(via) or 0
    -- (look polish) "+2" dim, and kept with the hint's last words on its last line (A.WayLine)
    if A.more > 0 then line = A.WayLine(line, A.more) end
    -- (2026-12-14, the user: "Show both (Recommended)") a spot hunt's hint that takes the quest counter's place ("Pull
    -- from the shore", "To the next camp, outside the circle"): the counter on its own line under it (Spots Info's
    -- info.count); the box takes one line more then, so a wrapped hint never cuts the counter off
    local count = line ~= "" and not aboard and via and via.hunt and type(via.count) == "string" and via.count ~= ""
        and via.count or nil
    if count then line = line .. "\n" .. count end
    local lines = count and 3 or 2
    if A.viaLines ~= lines then
        A.viaLines = lines
        A.viaText:SetMaxLines(lines)
    end
    A.viaText:SetShown(line ~= "")
    -- (look polish) the text keeps on screen when the arrow is parked at a screen edge: shifted sideways (A.EdgeShift)
    local shift = 0
    if line ~= "" then
        A.viaText:SetText(line)
        local vr, vg, vb = Th.Color("viaText")
        A.viaText:SetTextColor(vr, vg, vb, alpha)
        shift = A.EdgeShift(A.VIA_WIDTH)
        A.viaText:ClearAllPoints()
        A.viaText:SetPoint("TOP", below, "BOTTOM", shift, -2)
        below = A.viaText
    end
    A.viaShift = shift
    -- another zone (same continent): "Go to <zone>"; (2026-12-11) another continent: "Your goal is in Kalimdor"
    local zoneText = ""
    if A.playerMap and A.playerMap ~= A.target.map and not here then
        local pc, tc = A.ContinentOf(A.playerMap), A.ContinentOf(A.target.map)
        local cont = pc and tc and pc ~= tc and Co.MapName(tc)
        local name = Co.MapName(A.target.map)
        if cont then zoneText = ns.U.Fill(ns.L.ARROW_OTHER_CONT, { continent = cont })
        elseif name then zoneText = ns.U.Fill(ns.L.WRONG_ZONE, { zone = A.InSentence(name) }) end
    end
    A.zone:SetText(zoneText)
    -- while a travel hint is shown (smart travel pick on a step target) the zone line is dimmer
    local zr, zg, zb = Th.Color((via and via.travel ~= nil) and "text.dim" or "zone")
    A.zone:SetTextColor(zr, zg, zb, alpha)
    A.zone:ClearAllPoints()
    -- under the (already shifted) way line it follows that; under the distance it keeps itself on screen
    local zshift = 0
    if below == A.dist and zoneText ~= "" then zshift = A.EdgeShift(A.zone:GetStringWidth()) end
    A.zone:SetPoint("TOP", below, "BOTTOM", zshift, -2)
    A.rotation = shown - facing
    return true
end

function A.OnUpdate(_, elapsed)
    A.onUpdates = A.onUpdates + 1
    if not A.target then return SetShown(false) end
    A.elapsed = A.elapsed + (elapsed or 0)
    if A.elapsed >= A.POLL then
        A.elapsed = 0
        if not ReadPosition() then
            SetShown(false)
            StartRetry()
            return
        end
        if ns.UI.rows[1] and A.source == "step" then
            local dist = ns.UI.DistText(A.target)
            ns.Rows.SetDistance(ns.UI.rows[1], dist)
            -- (beta.14: the distance sits in the title bar now)
            if ns.UI.SetDistance then ns.UI.SetDistance(dist) end
        end
    end
    if not Draw(elapsed) then
        SetShown(false)
        StartRetry()
    end
end

-- Checks whether the arrow can show now (on a new target, or from the retry ticker).
function A.Update()
    if not A.frame then return end
    if not A.target or not Wanted() then
        StopRetry()
        SetShown(false)
        return
    end
    if ReadPosition() and Draw() then
        StopRetry()
        SetShown(true)
    else
        SetShown(false)
        StartRetry()
    end
end

-- source: the waypoint arbiter's source ("step", "show", "external", "corpse"); nil = a step.
function A.SetTarget(step, source)
    if step and not (step.map and step.x and step.y) then step = nil end
    if step ~= A.target then A.hiddenFor, A.wasHere = nil, nil end   -- "hide until the next step" ends with the target
    A.target, A.source = step, step and (source or "step") or nil
    A.bearing, A.yards, A.aim, A.via, A.viaTarget, A.shown = nil, nil, nil, nil, nil, nil
    if ns.Arrival then ns.Arrival.SetTarget(step, A.source) end
    -- hunt path: a hunt for the old target ends now (a step without a spot gets no polls at all)
    if ns.Hunt then ns.Errors.Call("huntpath", ns.Hunt.Check) end
    if step and not A.frame then Build() end
    A.Update()
    -- v0.3.1 P3: the step button's hearth / teleport offer hangs on the arrow's source and target too
    if ns.TravelPick then ns.Errors.Call("travelpick", ns.TravelPick.CheckButton) end
end

ns.Bus.On("SettingsChanged", A, function(_, key)
    if key == "arrow" then A.Update()
    elseif key == "arrowScale" or key == "arrowAlpha" or key == "arrowClickThrough" then A.ApplyLook() A.Update()
    elseif key == "arrowUnit" or key == "distUnit" then A.dirty = true A.Update()   -- (the texts redraw now)
    -- (2026-12-11) reduced motion on / off: the ring stops / starts breathing at once
    elseif key == "reducedMotion" then A.StopRing() A.dirty = true A.Update()
    elseif key == "smartArrow" or key == "arrowMode" or key == "huntPath" or key == "huntMode" then A.Update() end
end, "ui", 75)
ns.Bus.On("FeatureChanged", A, function() A.Update() end, "ui", 75)
-- v0.2 M4: high contrast / colour-blind / font size (Theme\Overlay.lua)
ns.Bus.On("LookChanged", A, function() A.ApplyLook() A.Update() end, "ui", 75)
-- v0.2 M3: hide while the world map is open and on a flight
ns.Bus.On("WorldMapShown", A, function() A.Update() end, "ui", 75)
ns.Bus.On("WorldMapHidden", A, function() A.Update() end, "ui", 75)
-- B2: the ride step's phase changed (on board hides the arrow, off board shows it again)
ns.Bus.On("RideChanged", A, function() A.Update() end, "ui", 75)
-- (2026-12-11 corpse run) CORPSE_IN_RANGE / OUT_OF_RANGE (Engine\CorpseRun.lua): the ring and its text now
ns.Bus.On("CorpseRange", A, function() A.dirty = true A.Update() end, "ui", 75)
ns.Events.On("PLAYER_CONTROL_LOST", A, function() A.Update() end, "ui")
ns.Events.On("PLAYER_CONTROL_GAINED", A, function() A.Update() end, "ui")

-- Self-test (v0.2.9): the distance texts follow the Distance setting (meters "m" / "km", yards "yd"), and a shown
-- arrow's distance uses that unit.
ns.SelfChecks[#ns.SelfChecks + 1] = { label = "distance", fn = function(h)
    h.Count()
    local unit = ns.Settings.Get("distUnit")
    local want = unit == "yards" and "^%d+ yd" or "^%d+ m"
    local t = ns.Locale.Distance(100)
    if not t:find(want) then h.Problem("distance: 100 yd reads " .. t .. " (" .. unit .. ")") end
    if unit ~= "yards" and not ns.Locale.Distance(2000):find("km", 1, true) then h.Problem("distance: no km from 1000 m") end
    local shown = A.frame and A.frame:IsShown() and A.dist and A.dist:IsShown() and A.dist:GetText()
    if shown and ns.Settings.Get("arrowUnit") ~= "time" and shown:find("^%d") then
        local ok = unit == "yards" and shown:find(" yd", 1, true) or unit ~= "yards" and (shown:find(" m", 1, true) or shown:find(" km", 1, true))
        if not ok then h.Problem("distance: the arrow reads " .. shown .. " (" .. unit .. ")") end
    end
    h.Info("distance: " .. unit .. " (" .. t .. ")")
end }
