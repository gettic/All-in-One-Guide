-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Path line (2026-11-25): the arrow's way as a dotted trail on the world map and the
-- minimap: the same way the arrow leads. Player -> along ways walked before (GGA) -> through the door and
-- over the stairs (Engine\WayIn.lua) -> the goal; straight where no way is known. While Engine\HuntPath.lua leads round a
-- step's loop, the loop from its current point round to it again. Display only: no mouse on any dot, nothing clicks or moves for you.
-- World map: our own data provider (AddDataProvider only, like UI\Pins.lua) with one holder frame on the canvas
-- and pooled dot textures, counter-scaled so dots and gaps keep their screen size at any map zoom. Minimap: one
-- holder frame on the Minimap (the Minimap itself is never moved, re-parented or rescaled), dots placed by yards
-- from the player (C_Minimap.GetViewRadius covers zoom and the indoor zoom), turned when the minimap rotates,
-- cut at the map's edge for its shape (GetMinimapShape from minimap addons, read through UI\Minimap.lua).
-- Dots keep their place in the world while you walk (laid out from each leg's far end). Caps: WORLD_MAX /
-- MINI_MAX dots, pooled (no new textures after the first draw). Updates: like the minimap pins, every frame
-- only while moving / zooming / a rotating minimap ("follow"), a 0.25 s check when still ("watch"), nothing at
-- all when there is nothing to show. Secret or missing position / facing = no trail (never a guessed one).
-- Minimap (v0.3): the way to a goal is a solid line (pooled Line regions, MINI_LINES, cut at the
-- shape's rim per quarter), the hunt loop stays dotted, so the two are easy to tell apart. Dots and lines are
-- updated in place (never hidden and shown again while the trail stays the same); dots have a fixed draw order
-- per leg (sublevel) and exact duplicates (a closed loop's last dot on its first) are drawn once: two dots on one
-- spot in the same layer swapped order as they were re-anchored each frame (the beta.6 flicker report).
-- Settings: pathMap, pathMinimap (both default on). Theme: color.pathNow / pathLater / pathCorpse,
-- size.pathDot / pathGap / pathMiniDot / pathMiniGap / pathMiniLine.
--   ns.PathLine.Points() -> list of map points (the player first) | nil   .Refresh()   .DrawWorld(map)   .DrawMini()
--   .Check() / .Follow(elapsed) / .Watch() / .mode   .world / .mini = { used = n, dots = {...} }   .provider
local _, ns = ...
local Th, Co = ns.Theme, ns.Compat
local PL = { WORLD_MAX = 120, MINI_MAX = 60, MINI_LINES = 30, WATCH = 0.25, CALM = 0.3, POLL = 0.25, placed = 0, worldDraws = 0,
    checks = 0, polls = 0 }
ns.PathLine = PL

local sqrt, abs = math.sqrt, math.abs

local function WorldOn() return ns.Settings.Get("pathMap") and ns.Feature.IsOn("mappins") and not ns.safeMode end
local function MiniOn() return ns.Settings.Get("pathMinimap") and ns.Feature.IsOn("minimappins") and not ns.safeMode end
PL.WorldOn, PL.MiniOn = WorldOn, MiniOn

-- ------------------------------------------------------------------ the way
-- The arrow's target, when a trail may show for it: hidden "until the next step" = no trail; only while the
-- guide window is open, like the arrow itself (closing the window clears the arrow's target, corpse and
-- waypoint included: UI.Hide); the arrow setting being off doesn't hide the trail.
local function Target()
    local A = ns.Arrow
    local t = A and A.target
    if not t then return nil end
    if not (ns.UI and ns.UI.IsShown and ns.UI.IsShown()) then return nil end
    return t, A.source
end
PL.Target = Target

-- The points after the player: the round of mob spots still ahead, or the goal alone.
local ahead = {}
-- The points of the way walked before to a place, and its key; nil = straight there.
local place = {}
local function Known(t, p, open)
    if not (p.map and p.x and p.y) or not GGA.WayTo then return nil end
    place.map, place.x, place.y, place.open = p.map, p.x * 100, p.y * 100, open
    place.direct = ns.WayIn ~= nil and ns.WayIn.Direct(t)
    return GGA:WayTo(place)
end
local function Ahead(t)
    for k = #ahead, 1, -1 do ahead[k] = nil end
    ahead.roundFrom = nil
    -- hunt path (v0.3): while the arrow leads round a step's loop, the trail is that loop from the current point;
    -- spawn spots (v0.3.1 fix): the way to the current spot, then the rest of the round (roundFrom = that spot)
    local wayIn = ns.WayIn and ns.WayIn.Ahead(t)
    local loop = not wayIn and ns.Hunt and ns.Hunt.Ahead(t)
    local first = wayIn and wayIn[1] or loop and loop[1] or t
    local way = first and Known(t, first, loop ~= nil and loop ~= false)
    for _, p in ipairs(way or {}) do ahead[#ahead + 1] = { wc = p[1], wx = p[2], wy = p[3] } end
    ahead.go = #ahead + 1   -- the legs up to the next spot: the way you walk now
    if loop then
        for k = 1, #loop do ahead[#ahead + 1] = loop[k] end
        ahead.roundFrom = loop.roundFrom and loop.roundFrom + ahead.go - 1
        return ahead
    end
    for _, p in ipairs(wayIn or {}) do ahead[#ahead + 1] = p end
    ahead[#ahead + 1] = t
    ahead.go = #ahead
    return ahead
end

-- What the trail is made of, as one key: a change re-lays the dots; the same key only moves them.
local NONE = {}   -- the key for "no target" (one fixed table: a new {} each time looked like a change every frame)
local function BaseKey(t)
    if t == nil then return NONE, 0 end
    local W, H = ns.WayIn, ns.Hunt
    local way, i = nil, nil
    if W then way, i = W.RouteKey(t) end
    if way then return way, i end
    if H and H.Active(t) then return H.RouteKey() end   -- a loop or (v0.3) the spawn spot list
    return t, 0
end
-- With the way walked before in it: its key and how many of its points are left.
local keyA, keyB, keyC, keyD, serial = nil, nil, nil, nil, 0
local function RouteKey(t)
    local a, b = BaseKey(t)
    local c, d = nil, 0
    if t then
        local wayIn = ns.WayIn and ns.WayIn.Ahead(t)
        local loop = not wayIn and ns.Hunt and ns.Hunt.Ahead(t)
        local first = wayIn and wayIn[1] or loop and loop[1] or t
        local points, way = Known(t, first, loop ~= nil and loop ~= false)
        if points then c, d = way, #points end
    end
    if a ~= keyA or b ~= keyB or c ~= keyC or d ~= keyD then
        keyA, keyB, keyC, keyD, serial = a, b, c, d, serial + 1
    end
    return a, serial
end

-- UI\Arrow.lua reads the round of mob spots while the arrow shows; while it doesn't (world map open, arrow off) this
-- does, so the round still moves on.
local function Poll(t, pm, px, py)
    local A = ns.Arrow
    if A.frame:IsShown() or Co.OnTaxi() then return end
    PL.polls = PL.polls + 1
    ns.Errors.Call("huntpath", A.Find, t, pm, px, py, A.source)
end

-- Player + the points ahead (map points), or nil when there is no trail to show.
function PL.Points()
    local t = Target()
    if not t then return nil end
    local pm, px, py = ns.Geo.Player()
    if not pm then return nil end
    local out = { { map = pm, x = px, y = py } }   -- (point k + 1 = point k ahead)
    for _, p in ipairs(Ahead(t)) do out[#out + 1] = p end
    return out
end

-- World position of a point (exact per-map rectangle from UI\Pins.lua; nil when unknown).
local function WorldOf(map, x, y, p)
    if p and p.wc then return p.wc, p.wx, p.wy end
    local P = ns.Pins
    if not (P and P.WorldOf) then return nil end
    return P.WorldOf(map, x, y)
end

-- ------------------------------------------------------------------ dots (pooled textures on one holder)
local function NewSet() return { used = 0, dots = {}, made = 0, sub = {} } end
PL.world, PL.mini = NewSet(), NewSet()

local function Dot(set, holder, i)
    local d = set.dots[i]
    if not d then
        d = holder:CreateTexture(nil, "OVERLAY")
        Th.Glyph(d, "pin.mini")   -- our own round dot (the minimap pin's art), recoloured per leg
        if d.SetSnapToPixelGrid then d:SetSnapToPixelGrid(false) end
        if d.SetTexelSnappingBias then d:SetTexelSnappingBias(0) end
        set.dots[i] = d
        set.made = set.made + 1
    end
    return d
end

local function HideFrom(set, n)
    for i = n + 1, set.used do
        local d = set.dots[i]
        if d then d:Hide() end
    end
    set.used = n
end

local function Clear(set) HideFrom(set, 0) end

-- minimap lines (go-to legs): pooled Line regions; .ends[i] = { x1, y1, x2, y2 } (pixels from the centre)
PL.miniLines = { used = 0, segs = {}, ends = {}, made = 0, color = {} }
local function ClearLines()
    local L = PL.miniLines
    for i = 1, L.used do
        local g = L.segs[i]
        if g then g:Hide() end
    end
    L.used = 0
end
local function ClearMini()
    Clear(PL.mini)
    ClearLines()
end

-- Liang-Barsky: the part [t0, t1] of a -> b inside the box, nil when none.
local function ClipBox(ax, ay, bx, by, x0, y0, x1, y1)
    local t0, t1 = 0, 1
    local dx, dy = bx - ax, by - ay
    local p = { -dx, dx, -dy, dy }
    local q = { ax - x0, x1 - ax, ay - y0, y1 - ay }
    for k = 1, 4 do
        if p[k] == 0 then
            if q[k] < 0 then return nil end
        else
            local r = q[k] / p[k]
            if p[k] < 0 then
                if r > t1 then return nil end
                if r > t0 then t0 = r end
            else
                if r < t0 then return nil end
                if r < t1 then t1 = r end
            end
        end
    end
    return t0, t1
end
PL.ClipBox = ClipBox

-- Dot distances along a leg of length len (from a), every gap, counted back from b so the dots stay put
-- in the world while a moves; only those in [t0, t1] of the leg. Calls put(x along 0..1) for each.
local function Lay(len, gap, t0, t1, put)
    if len <= 0 or gap <= 0 then return end
    local s = len - math.ceil((len - t1 * len) / gap - 1e-9) * gap   -- the first dot at or before t1, from b
    while s >= t0 * len - 1e-9 do
        if s <= t1 * len + 1e-9 and s > 1e-9 then
            if put(s / len) == false then return end
        end
        s = s - gap
    end
end

local function LegColor(k, corpse)
    if corpse then return "pathCorpse" end
    return k <= (ahead.go or 1) and "pathNow" or "pathLater"
end

-- ------------------------------------------------------------------ world map
-- Map 0-1 of a world point on one map (the inverse of its rectangle), nil when another continent.
local function ToMap(r, c, wx, wy)
    if c ~= r[1] then return nil end
    local det = r[4] * r[7] - r[5] * r[6]
    if det == 0 then return nil end
    local dx, dy = wx - r[2], wy - r[3]
    return (dx * r[7] - dy * r[6]) / det, (dy * r[4] - dx * r[5]) / det
end
PL.ToMap = ToMap

local function WorldHolder(canvas)
    local h = PL.worldHolder
    if not h then
        h = CreateFrame("Frame", nil, canvas)
        h:EnableMouse(false)
        PL.worldHolder = h
    elseif h:GetParent() ~= canvas then
        h:SetParent(canvas)
    end
    h:ClearAllPoints()
    h:SetAllPoints(canvas)
    h:SetFrameLevel((canvas:GetFrameLevel() or 0) + 190)   -- under our pins (+200)
    h:Show()
    return h
end

function PL.DrawWorld(map)
    PL.worldDraws = PL.worldDraws + 1
    local set = PL.world
    -- tos (hunt path note): no world map redraws in combat; the dots stay as they are and are drawn again once
    -- the fight ends (bus CombatEnded)
    if Co.InCombat() then
        PL.worldWait = true
        return set.used
    end
    PL.worldWait = nil
    if not map or not WorldOn() then Clear(set) return 0 end
    local mapID = map.GetMapID and map:GetMapID()
    local canvas = map.GetCanvas and map:GetCanvas()
    local r = mapID and ns.Pins and ns.Pins.MapRect and ns.Pins.MapRect(mapID)
    if not (canvas and r) then Clear(set) return 0 end
    local w, h = canvas:GetWidth() or 0, canvas:GetHeight() or 0
    if w <= 0 or h <= 0 then Clear(set) return 0 end
    local cs = (map.GetCanvasScale and map:GetCanvasScale()) or 1
    if type(cs) ~= "number" or cs <= 0 then cs = 1 end
    local pts = PL.Points()
    if not pts then Clear(set) return 0 end
    -- canvas units of every point on this map (nil = another continent / unknown)
    local cx, cy = {}, {}
    for k, p in ipairs(pts) do
        local c, wx, wy = WorldOf(p.map, p.x, p.y, p)
        if c then
            local mx, my = ToMap(r, c, wx, wy)
            if mx then cx[k], cy[k] = mx * w, my * h end
        end
    end
    -- the legs inside the map, and their length on screen
    local legs, total = {}, 0
    for k = 1, #pts - 1 do
        -- v0.3.1 P4: a ride (tram, portal, lift) is no walk: no dots over the land between its ends
        if cx[k] and cx[k + 1] and not pts[k + 1].ride then
            local t0, t1 = ClipBox(cx[k], cy[k], cx[k + 1], cy[k + 1], 0, 0, w, h)
            if t0 and t1 > t0 then
                local len = sqrt((cx[k + 1] - cx[k]) ^ 2 + (cy[k + 1] - cy[k]) ^ 2)
                legs[#legs + 1] = { k = k, t0 = t0, t1 = t1, len = len }
                total = total + len * (t1 - t0) * cs
            end
        end
    end
    -- screen sizes -> canvas units; a longer way gets wider gaps so it stays within the cap
    local gapPx = math.max(1, Th.Size("pathGap"))
    if total / gapPx > PL.WORLD_MAX then gapPx = total / PL.WORLD_MAX end
    local gap, size = gapPx / cs, Th.Size("pathDot") / cs
    local holder = WorldHolder(canvas)
    local corpse = ns.Arrow and ns.Arrow.source == "corpse"
    local n = 0
    for _, leg in ipairs(legs) do
        local k = leg.k
        local cr, cg, cb, ca = Th.Color(LegColor(k, corpse))
        local ax, ay, bx, by = cx[k], cy[k], cx[k + 1], cy[k + 1]
        Lay(leg.len, gap, leg.t0, leg.t1, function(u)
            if n >= PL.WORLD_MAX then return false end
            n = n + 1
            local d = Dot(set, holder, n)
            d:SetSize(size, size)
            d:SetVertexColor(cr, cg, cb, ca)
            d:ClearAllPoints()
            d:SetPoint("CENTER", holder, "TOPLEFT", ax + (bx - ax) * u, -(ay + (by - ay) * u))
            d:Show()
        end)
    end
    HideFrom(set, n)
    return n
end

local function Provider()
    if PL.provider then return PL.provider end
    local mixin, create = Co.fn.MapProviderMixin, Co.fn.CreateFromMixins
    if not (mixin and create) then return nil end
    local p = create(mixin)
    p.RemoveAllData = function() Clear(PL.world) end
    p.RefreshAllData = function(self) ns.Errors.Call("pathline", PL.DrawWorld, self:GetMap()) end
    p.OnMapChanged = function(self) self:RefreshAllData() end
    p.OnCanvasScaleChanged = function(self) self:RefreshAllData() end
    PL.provider = p
    return p
end

function PL.AttachWorld()
    local wm = Co.fn.WorldMapFrame or Co.Resolve("WorldMapFrame")
    if PL.attached or type(wm) ~= "table" or type(wm.AddDataProvider) ~= "function" then return false end
    local p = Provider()
    if not p then return false end
    wm:AddDataProvider(p)
    PL.attached = wm
    return true
end

local function MapOpen()
    local wm = PL.attached
    return wm ~= nil and wm.IsShown ~= nil and wm:IsShown() == true
end

local function RedrawWorld()
    if MapOpen() and PL.provider then PL.provider:RefreshAllData() else Clear(PL.world) end
end

-- ------------------------------------------------------------------ minimap
-- The map's shape per quarter (1 = bottom-right, 2 = bottom-left, 3 = top-right, 4 = top-left: true = round),
-- from UI\Minimap.lua's reading of GetMinimapShape (read only; round when unknown).
local ROUND = { true, true, true, true }
local function Quarters()
    local MM = ns.MinimapButton
    if not (MM and type(MM.Shape) == "function" and type(MM.SHAPES) == "table") then return ROUND end
    local ok, shape = pcall(MM.Shape)
    local q = ok and type(shape) == "string" and MM.SHAPES[shape]
    return type(q) == "table" and q or ROUND
end
PL.Quarters = Quarters

local function Inside(x, y, hw, hh, quarters)
    local q = (x >= 0 and y < 0 and 1) or (x < 0 and y < 0 and 2) or (x >= 0 and 3) or 4
    if quarters[q] then return (x / hw) ^ 2 + (y / hh) ^ 2 <= 1 end
    return abs(x) <= hw and abs(y) <= hh
end
PL.Inside = Inside

local function MiniHolder(mm)
    local h = PL.miniHolder
    if not h then
        h = CreateFrame("Frame", nil, mm)
        h:EnableMouse(false)
        h:SetAllPoints(mm)
        PL.miniHolder = h
    end
    h:SetFrameLevel((mm:GetFrameLevel() or 0) + 4)   -- under the minimap pins (+5)
    h:Show()
    return h
end

-- Readings for one placement (all in one go, so position, facing and zoom belong to the same frame).
local function Read(mm)
    local pm, px, py = ns.Geo.Player()
    local rotate = Co.CVarBool("rotateMinimap") == true
    local facing = nil
    if rotate then facing = Co.Facing() end
    return pm, px, py, Co.MinimapRadius(), mm:GetWidth() or 0, mm:GetHeight() or 0, facing, rotate
end

local last = {}
PL.last = last
local PlaceLines   -- below (the go-to legs as lines)

-- The hunt loop (dots) or a way to a goal (a solid line on the minimap).
local function LoopShown(t)
    local H = ns.Hunt
    local st = H and H.state
    return st ~= nil and st.active and st.target == t
end
PL.LoopShown = LoopShown

local placedX, placedY = {}, {}   -- this placement's dot spots (exact duplicates are drawn once)

-- v0.3.1 P4: how many of the points ahead the minimap draws to. It stops at a floor change (a walk over or under
-- itself: the stairs up are drawn, the floor above / below is not, so the two don't tangle; the user's pick
-- 2026-12-03) and before a ride (tram, portal, lift: the rest is somewhere else).
local function MiniCount(pts)
    local f0
    for k = 1, #pts do
        local p = pts[k]
        if p.ride then return k - 1 end
        if p.floor then
            if f0 == nil then f0 = p.floor elseif p.floor ~= f0 then return k end
        end
    end
    return #pts
end
PL.MiniCount = MiniCount

-- Places the minimap trail (dots or lines) from one set of readings.
function PL.PlaceMini(mm, pm, px, py, radius, w, h, facing, rotate)
    PL.placed = PL.placed + 1
    local set = PL.mini
    local t = Target()
    -- a rotating minimap without a facing we can read: no trail (never a guessed turn)
    if not t or not pm or type(radius) ~= "number" or radius <= 0 or w <= 0 or h <= 0
        or (rotate and type(facing) ~= "number") then
        ClearMini()
        return 0
    end
    local c0, ox, oy = WorldOf(pm, px, py)
    if not c0 then ClearMini() return 0 end
    local pts = Ahead(t)
    local size = Th.Size("pathMiniDot")
    local hw, hh = w / 2 - size / 2, h / 2 - size / 2
    local cosf, sinf = 1, 0
    if rotate then cosf, sinf = math.cos(facing), math.sin(facing) end
    -- pixel offsets (right, up) from the minimap's centre; the player is 0, 0
    local xs, ys = { 0 }, { 0 }
    for k, p in ipairs(pts) do
        local c, wx, wy = WorldOf(p.map, p.x, p.y, p)
        if c and c == c0 then
            local east, north = -(wy - oy), wx - ox   -- world y points west
            if rotate then east, north = east * cosf + north * sinf, -east * sinf + north * cosf end
            xs[k + 1], ys[k + 1] = east / radius * (w / 2), north / radius * (h / 2)
        end
    end
    local holder = MiniHolder(mm)
    local corpse = ns.Arrow and ns.Arrow.source == "corpse"
    -- spawn spots: the way to the spot is a line, the round after it dots (like a hunt loop)
    local round = pts.roundFrom ~= nil and pts.roundFrom < #pts
    local loop = LoopShown(t) or round
    local npts = loop and #pts or MiniCount(pts)
    if not loop then
        local lines = PlaceLines(mm, holder, xs, ys, npts, w, h, corpse)
        if lines then
            Clear(set)
            return lines
        end
    end
    -- hunting: the way from you to the loop's current point is a go-to too, so a solid line; only the loop itself is
    -- dots (beta.9 report: "no line for the first go to, and the dots are flickering"). The player's leg as dots
    -- changed its dot count with every step, which moved every loop dot to another slot (colour / sublevel swaps).
    local first = 1
    local goLegs = round and pts.roundFrom or pts.go or 1
    if loop and PlaceLines(mm, holder, xs, ys, goLegs, w, h, corpse) then
        first = goLegs + 1
    else
        ClearLines()
    end
    local quarters = Quarters()
    local gap = math.max(1, Th.Size("pathMiniGap"))
    local n, nEnds = 0, 0
    for k = first, npts do
        local ax, ay, bx, by = xs[k], ys[k], xs[k + 1], ys[k + 1]
        if not (ax and bx) then break end   -- another continent from here on: nothing more to draw
        local t0, t1 = ClipBox(ax, ay, bx, by, -hw, -hh, hw, hh)
        if t0 and t1 > t0 then
            local len = sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
            local cr, cg, cb, ca = Th.Color(LegColor(k, corpse))
            Lay(len, gap, t0, t1, function(u)
                local x, y = ax + (bx - ax) * u, ay + (by - ay) * u
                if not Inside(x, y, hw, hh, quarters) then return end
                if n >= PL.MINI_MAX then return false end
                -- a dot on a loop point is drawn once (a closed loop's last leg ends where its first leg ends);
                -- only leg ends are compared, so a dot never drops out because another one passes close by
                if u >= 1 - 1e-9 then
                    for j = 1, nEnds do
                        if abs(placedX[j] - x) < 0.5 and abs(placedY[j] - y) < 0.5 then return end
                    end
                    nEnds = nEnds + 1
                    placedX[nEnds], placedY[nEnds] = x, y
                end
                n = n + 1
                local d = Dot(set, holder, n)
                d:SetSize(size, size)
                d:SetVertexColor(cr, cg, cb, ca)
                -- fixed draw order: the leg you walk now on top (same layer + sublevel = no fixed order)
                local sub = k == first and 2 or 1
                if set.sub[n] ~= sub then
                    set.sub[n] = sub
                    d:SetDrawLayer("OVERLAY", sub)
                end
                d:SetPoint("CENTER", mm, "CENTER", x, y)
                if not d:IsShown() then d:Show() end
            end)
        end
        if n >= PL.MINI_MAX then break end
    end
    HideFrom(set, n)
    return n
end

-- The part [t0, t1] of a -> b inside the ellipse (x/hw)^2 + (y/hh)^2 <= 1, nil when none.
local function ClipEllipse(ax, ay, bx, by, hw, hh)
    local dx, dy = bx - ax, by - ay
    local A = (dx / hw) ^ 2 + (dy / hh) ^ 2
    local B = 2 * (ax * dx / (hw * hw) + ay * dy / (hh * hh))
    local Cc = (ax / hw) ^ 2 + (ay / hh) ^ 2 - 1
    if A == 0 then
        if Cc <= 0 then return 0, 1 end
        return nil
    end
    local disc = B * B - 4 * A * Cc
    if disc < 0 then return nil end
    local r = sqrt(disc)
    local t0, t1 = math.max(0, (-B - r) / (2 * A)), math.min(1, (-B + r) / (2 * A))
    if t1 <= t0 then return nil end
    return t0, t1
end
PL.ClipEllipse = ClipEllipse

-- One go-to leg a -> b (pixels) as 0-3 pieces inside the minimap's shape: cut to the box; a round shape cuts to
-- the ellipse; a mixed shape (some corners square) is split at the axes first, each quarter cut by its own rule.
local function Pieces(ax, ay, bx, by, hw, hh, quarters, out)
    local t0, t1 = ClipBox(ax, ay, bx, by, -hw, -hh, hw, hh)
    if not t0 or t1 <= t0 then return end
    local dx, dy = bx - ax, by - ay
    ax, ay, bx, by = ax + dx * t0, ay + dy * t0, ax + dx * t1, ay + dy * t1
    local allRound = quarters[1] and quarters[2] and quarters[3] and quarters[4]
    local allSquare = not (quarters[1] or quarters[2] or quarters[3] or quarters[4])
    if allSquare then out[#out + 1] = { ax, ay, bx, by } return end
    if allRound then
        local u0, u1 = ClipEllipse(ax, ay, bx, by, hw, hh)
        if u0 then
            dx, dy = bx - ax, by - ay
            out[#out + 1] = { ax + dx * u0, ay + dy * u0, ax + dx * u1, ay + dy * u1 }
        end
        return
    end
    dx, dy = bx - ax, by - ay
    local ts = { 0, 1 }
    if dx ~= 0 then local t = -ax / dx if t > 0 and t < 1 then ts[#ts + 1] = t end end
    if dy ~= 0 then local t = -ay / dy if t > 0 and t < 1 then ts[#ts + 1] = t end end
    table.sort(ts)
    for k = 1, #ts - 1 do
        local sx, sy = ax + dx * ts[k], ay + dy * ts[k]
        local ex, ey = ax + dx * ts[k + 1], ay + dy * ts[k + 1]
        local mx, my = (sx + ex) / 2, (sy + ey) / 2
        local q = (mx >= 0 and my < 0 and 1) or (mx < 0 and my < 0 and 2) or (mx >= 0 and 3) or 4
        if quarters[q] then
            local u0, u1 = ClipEllipse(sx, sy, ex, ey, hw, hh)
            if u0 then
                local ddx, ddy = ex - sx, ey - sy
                out[#out + 1] = { sx + ddx * u0, sy + ddy * u0, sx + ddx * u1, sy + ddy * u1 }
            end
        elseif ex - sx ~= 0 or ey - sy ~= 0 then
            out[#out + 1] = { sx, sy, ex, ey }
        end
    end
end
PL.Pieces = Pieces

-- Places the go-to legs as solid lines (xs / ys = pixel points, the player first). Updated in place.
local pieces = {}
function PlaceLines(mm, holder, xs, ys, npts, w, h, corpse)
    local L = PL.miniLines
    if type(holder.CreateLine) ~= "function" then return nil end   -- no Line regions: the dots instead
    local thick = math.max(1, Th.Size("pathMiniLine"))
    local hw, hh = w / 2 - thick / 2, h / 2 - thick / 2
    local quarters = Quarters()
    local n = 0
    for k = 1, npts do
        local ax, ay, bx, by = xs[k], ys[k], xs[k + 1], ys[k + 1]
        if not (ax and bx) then break end
        for j = #pieces, 1, -1 do pieces[j] = nil end
        Pieces(ax, ay, bx, by, hw, hh, quarters, pieces)
        local color = LegColor(k, corpse)
        for _, pc in ipairs(pieces) do
            if n >= PL.MINI_LINES then break end
            n = n + 1
            local g = L.segs[n]
            if not g then
                g = holder:CreateLine(nil, "OVERLAY")
                if g.SetSnapToPixelGrid then g:SetSnapToPixelGrid(false) end
                if g.SetTexelSnappingBias then g:SetTexelSnappingBias(0) end
                L.segs[n] = g
                L.made = L.made + 1
            end
            if L.color[n] ~= color then
                L.color[n] = color
                g:SetColorTexture(Th.Color(color))
                g:SetDrawLayer("OVERLAY", color == "pathLater" and 1 or 2)
            end
            g:SetThickness(thick)
            g:SetStartPoint("CENTER", mm, pc[1], pc[2])
            g:SetEndPoint("CENTER", mm, pc[3], pc[4])
            local e = L.ends[n] or {}
            e[1], e[2], e[3], e[4] = pc[1], pc[2], pc[3], pc[4]
            L.ends[n] = e
            if not g:IsShown() then g:Show() end
        end
    end
    for i = n + 1, L.used do
        local g = L.segs[i]
        if g then g:Hide() end
    end
    L.used = n
    return n
end

function PL.DrawMini()
    local mm = Co.fn.Minimap
    if not mm or not MiniOn() then
        ClearMini()
        for k in pairs(last) do last[k] = nil end
        return 0
    end
    local pm, px, py, radius, w, h, facing, rotate = Read(mm)
    last.pm, last.px, last.py, last.radius, last.w, last.h, last.facing, last.rotate = pm, px, py, radius, w, h, facing, rotate
    last.route, last.i = RouteKey(Target())
    last.shape = Quarters()
    return PL.PlaceMini(mm, pm, px, py, radius, w, h, facing, rotate)
end

-- ------------------------------------------------------------------ keeping it current
-- One look: the own look at the mob spots (every POLL s while the arrow is hidden), the minimap when a reading or
-- the route changed, the open world map when the player or the route changed (at most every POLL s).
-- Returns true when something was placed again.
local sincePoll, sinceWorld = 0, 0
local UpdateDriver
function PL.Check(elapsed)
    PL.checks = PL.checks + 1
    elapsed = tonumber(elapsed) or 0
    sincePoll, sinceWorld = sincePoll + elapsed, sinceWorld + elapsed
    local t = Target()
    if not t then
        -- the target went away without a bus event (cleared elsewhere): drop the dots and
        -- stop the driver; the next target comes with StepChanged / WaypointChanged (Refresh starts it again)
        ClearMini()
        for k in pairs(last) do last[k] = nil end
        if PL.world.used > 0 then Clear(PL.world) end
        PL.wpm = nil
        UpdateDriver()
        return false
    end
    local changed = false
    local pm, px, py
    if t and sincePoll >= PL.POLL then
        sincePoll = 0
        pm, px, py = ns.Geo.Player()
        if pm then Poll(t, pm, px, py) end
    end
    local route, i = RouteKey(t)
    local mm = Co.fn.Minimap
    if mm and MiniOn() and not (mm.IsVisible and not mm:IsVisible()) then
        local rpm, rpx, rpy, radius, w, h, facing, rotate = Read(mm)
        local quarters = Quarters()
        if rpm ~= last.pm or rpx ~= last.px or rpy ~= last.py or radius ~= last.radius or w ~= last.w or h ~= last.h
            or facing ~= last.facing or rotate ~= last.rotate or route ~= last.route or i ~= last.i
            or quarters ~= last.shape then
            last.pm, last.px, last.py, last.radius, last.w, last.h, last.facing, last.rotate = rpm, rpx, rpy, radius, w, h, facing, rotate
            last.route, last.i, last.shape = route, i, quarters
            PL.PlaceMini(mm, rpm, rpx, rpy, radius, w, h, facing, rotate)
            changed = true
        end
    elseif PL.mini.used > 0 or PL.miniLines.used > 0 or last.pm ~= nil then
        ClearMini()
        for k in pairs(last) do last[k] = nil end   -- placed again in full when it shows
    end
    if MapOpen() and WorldOn() and sinceWorld >= PL.POLL then
        sinceWorld = 0
        if not pm then pm, px, py = ns.Geo.Player() end
        if pm ~= PL.wpm or px ~= PL.wpx or py ~= PL.wpy or route ~= PL.wroute or i ~= PL.wi then
            PL.wpm, PL.wpx, PL.wpy, PL.wroute, PL.wi = pm, px, py, route, i
            RedrawWorld()
            changed = true
        end
    end
    return changed
end

-- follow (OnUpdate every frame) / watch (a WATCH s ticker that only checks), like the minimap pins
local driver = CreateFrame("Frame")
PL.driver = driver
local calm = 0

local function OnFrame(_, elapsed) ns.Errors.Call("pathline", PL.Follow, elapsed) end
local function OnWatch() ns.Errors.Call("pathline", PL.Watch) end

function PL.SetMode(mode)
    if mode == PL.mode then return end
    PL.mode = mode
    calm = 0
    driver:SetScript("OnUpdate", mode == "follow" and OnFrame or nil)
    if mode == "watch" then
        if not PL.watcher then PL.watcher = Co.Ticker(PL.WATCH, OnWatch) end
    elseif PL.watcher then
        PL.watcher:Cancel()
        PL.watcher = nil
    end
end

function PL.Follow(elapsed)
    if PL.Check(elapsed) then calm = 0 else calm = calm + (tonumber(elapsed) or 0) end
    if calm >= PL.CALM and not PL.moving and not last.rotate then PL.SetMode("watch") end
end

function PL.Watch()
    if PL.Check(PL.WATCH) then PL.SetMode("follow") end
end

local function OnMoving(event)
    PL.moving = event == "PLAYER_STARTED_MOVING"
    if PL.moving and PL.mode then PL.SetMode("follow") end
end
local function OnZoom()
    if PL.mode then PL.SetMode("follow") end
end
local EVENTS = { PLAYER_STARTED_MOVING = OnMoving, PLAYER_STOPPED_MOVING = OnMoving, MINIMAP_UPDATE_ZOOM = OnZoom }

-- Something to show at all: a target, and the minimap trail on or the world map open with its trail on.
function PL.Wanted()
    if not Target() then return false end
    return (MiniOn() and Co.fn.Minimap ~= nil) or (WorldOn() and MapOpen())
end

function UpdateDriver()
    local want = PL.Wanted()
    if want and not PL.mode then
        for e, fn in pairs(EVENTS) do ns.Events.On(e, PL, fn, "pathline") end
        PL.SetMode("follow")
    elseif not want and PL.mode then
        PL.SetMode(nil)
        for e in pairs(EVENTS) do ns.Events.Off(e, PL) end
        PL.moving = nil
    end
end

function PL.Refresh()
    if not PL.attached and WorldOn() then PL.AttachWorld() end
    PL.wpm = nil
    if WorldOn() then RedrawWorld() else Clear(PL.world) end
    PL.DrawMini()
    UpdateDriver()
end

-- In-game self-test: attached when on, caps kept, no driver running with nothing to show.
ns.SelfChecks[#ns.SelfChecks + 1] = { label = "path", fn = function(h)
    h.Count()
    if WorldOn() and not PL.attached then h.Problem("path: world map path line is on but not attached to the world map") end
    if PL.world.used > PL.WORLD_MAX or PL.mini.used > PL.MINI_MAX or PL.miniLines.used > PL.MINI_LINES then
        h.Problem("path: more dots / lines than the cap")
    end
    if (PL.driver:GetScript("OnUpdate") ~= nil) ~= (PL.mode == "follow") then
        h.Problem("path: follow OnUpdate doesn't match its mode")
    end
    if PL.mode and not PL.Wanted() then h.Problem("path: follow runs with nothing to show") end
    h.Info(("path: world %d, minimap %d dots %d lines, follow %s"):format(PL.world.used, PL.mini.used, PL.miniLines.used,
        tostring(PL.mode or "off")))
end }

local function Later() ns.Errors.Call("pathline", PL.Refresh) end
ns.Bus.On("Login", PL, function()
    PL.AttachWorld()
    for _, ev in ipairs({ "StepChanged", "WaypointChanged", "WindowToggled", "ZoneChanged", "LookChanged",
        "HuntChanged", "WorldMapShown", "WorldMapHidden" }) do
        ns.Bus.On(ev, PL, Later, "pathline", 95)
    end
    ns.Bus.On("CombatEnded", PL, function()
        if PL.worldWait then
            PL.wpm = nil
            ns.Errors.Call("pathline", RedrawWorld)
        end
    end, "pathline", 95)
    ns.Bus.On("SettingsChanged", PL, function(_, key)
        if key == "pathMap" or key == "pathMinimap" or key == "arrow" then Later() end
    end, "pathline", 95)
    Later()
end, "pathline", 86)
