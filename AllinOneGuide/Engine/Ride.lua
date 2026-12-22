-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The ride step (B2): a boat, zeppelin or tram leg from the travel table (Routes\Travel.lua, ns.Travel.Leg).
-- Works out the phase of the current ride step after each engine round, display only (tos condition 1: never
-- moves, interacts, targets or clicks anything; the guess only changes the window line and the arrow):
--   far   - not at the dock yet: the arrow leads to the dock (the step's own map / x / y)
--   dock  - within the dock radius: "wait here", how often it leaves, the time waited (counts up, session only)
--   board - on board: moves fast (>= SPEED yd/s) for FAST_READS samples in a row, or was at the dock and is ahead in
--           the dock-to-destination corridor, on the destination's continent after a loading screen, or without a position
--           (inside the tram: tos condition 2, nil is expected and never worked around). The arrow hides.
--   done  - arrived (the step type's Done: within the leg's `to` radius, latched like goto)
-- Nothing is saved (phase, latches and the wait start are per session). No ticker of its own: the engine's 0.25 s
-- position round calls R.Update (Engine.lua E.AfterRefresh).
--   ns.Ride.Update()  .Phase(step) -> phase | nil  .OnBoard(step)  .Leg(step)  .Kind(step)  .Dock(step)  .To(step)
--   .Since(step) -> wait start (Co.Now) | nil      bus: RideChanged(stepId, phase)
local _, ns = ...
local Co, Geo = ns.Compat, ns.Geo
local R = {
    state = {}, phase = nil, stepId = nil, changes = 0, updates = 0, points = setmetatable({}, { __mode = "k" }),
    DOCK_R = 25, TO_R = 60,       -- radius defaults (yards) when a leg has none
    DOCK_SLACK = 5,               -- once at the dock, it lets go 5 yd further out (no flicker on the edge)
    DOCK_STAY = 200,              -- walked off the dock but within this: still "waiting" (the wait time keeps counting)
    CORRIDOR = 150,               -- yards either side of the dock-to-destination line
    SPEED = 18, SPEED_MAX = 80,   -- yd/s: faster than any mount, slower than a teleport / hearth jump
    SAMPLE_MIN = 0.75, SAMPLE_MAX = 2,   -- seconds between the two position samples of a speed
    FAST_READS = 3,               -- (2026-12-22) that fast in this many samples in a row = carried by a ride. One jump
                                  -- (a mage's Blink, a warrior's Charge, a lift) is over before that: it used to count
                                  -- as "on board" far from the dock, and the arrow dropped the way for minutes
    EXPIRE_PAD = 120,             -- on board lasts the ride + one wait + this, without arrival (then back to "far")
    KINDS = { boat = true, zeppelin = true, tram = true },
}
ns.Ride = R

-- The step's leg from the travel table, or nil (no `leg`, unknown leg, not a ride).
function R.Leg(step)
    if type(step) ~= "table" or step.type ~= "ride" or type(step.leg) ~= "string" then return nil end
    local T = ns.Travel
    local leg = T and type(T.Leg) == "table" and T.Leg[step.leg]
    return type(leg) == "table" and leg or nil
end

-- boat / zeppelin / tram (boat when the leg or its kind is unknown).
function R.Kind(step)
    local leg = R.Leg(step)
    local k = leg and leg.kind
    return (k and R.KINDS[k]) and k or "boat"
end

-- A leg point { uiMapID, x %, y %, r } -> { map, x (0-1), y (0-1), r }.
local function Point(p, defR)
    if type(p) ~= "table" then return nil end
    local map, x, y = tonumber(p[1]), tonumber(p[2]), tonumber(p[3])
    if not (map and x and y) then return nil end
    return { map = map, x = x / 100, y = y / 100, r = tonumber(p[4]) or defR }
end

local function LegPoints(leg)
    local c = R.points[leg]
    if not c then
        c = { dock = Point(leg.dock, R.DOCK_R) or false, to = Point(leg.to, R.TO_R) or false }
        R.points[leg] = c
    end
    return c
end

-- Where to wait: the row's own spot (the build fills it from the leg), else the leg's dock.
function R.Dock(step)
    if type(step) ~= "table" then return nil end
    local leg = R.Leg(step)
    local lp = leg and LegPoints(leg)
    if step.map and step.x and step.y then
        return { map = step.map, x = step.x, y = step.y, r = step.r or (lp and lp.dock and lp.dock.r) or R.DOCK_R }
    end
    return lp and lp.dock or nil
end

-- The arrival spot (the leg's `to`), or nil.
function R.To(step)
    local leg = R.Leg(step)
    local lp = leg and LegPoints(leg)
    return lp and lp.to or nil
end

-- The phase of this step (only the current ride step has one), or nil.
function R.Phase(step)
    if type(step) ~= "table" or step.id == nil or step.id ~= R.stepId then return nil end
    return R.phase
end

function R.OnBoard(step) return R.Phase(step) == "board" end

-- When the player came to the dock (Co.Now), while waiting there.
function R.Since(step)
    if R.Phase(step) ~= "dock" then return nil end
    local st = R.state[step.id]
    return st and st.since or nil
end

-- Speed in yd/s from two position samples SAMPLE_MIN..SAMPLE_MAX s apart (nil: not known). A new continent or
-- a lost position starts again (a loading screen is never a speed).
function R.Speed(now, c, wx, wy)
    local s = R.sample
    if not c then
        R.sample, R.speed, R.fast = nil, nil, 0
        return nil
    end
    if not s or s.c ~= c then
        R.sample, R.speed, R.fast = { t = now, c = c, x = wx, y = wy }, nil, 0
        return nil
    end
    local dt = now - s.t
    if dt < R.SAMPLE_MIN then return R.speed end
    if dt > R.SAMPLE_MAX then
        R.sample, R.speed, R.fast = { t = now, c = c, x = wx, y = wy }, nil, 0
        return nil
    end
    local dx, dy = wx - s.x, wy - s.y
    R.speed = math.sqrt(dx * dx + dy * dy) / dt
    R.fast = (R.speed >= R.SPEED and R.speed <= R.SPEED_MAX) and (R.fast or 0) + 1 or 0
    s.t, s.x, s.y = now, wx, wy
    return R.speed
end

-- The corridor maths on world yards: point w, dock d, destination t, dock radius dockR.
function R.Corridor(wx, wy, dx, dy, tx, ty, dockR)
    local lx, ly = tx - dx, ty - dy
    local len2 = lx * lx + ly * ly
    if len2 <= 0 then return false end
    local px, py = wx - dx, wy - dy
    local t = (px * lx + py * ly) / len2
    local len = math.sqrt(len2)
    -- ahead of the dock radius, not past the far end (a little slack for the boat's turn into the dock)
    if t * len < (dockR or R.DOCK_R) or t > 1.1 then return false end
    return math.abs(px * ly - py * lx) / len <= R.CORRIDOR
end

-- Ahead of the dock on the line to the destination, within CORRIDOR yards of it (same continent only).
function R.InCorridor(c, wx, wy, dock, to)
    if not (dock and to) then return false end
    local dc, dx, dy = Geo.World(dock.map, dock.x, dock.y)
    local tc, tx, ty = Geo.World(to.map, to.x, to.y)
    if not (dc and tc) or dc ~= tc or dc ~= c then return false end
    return R.Corridor(wx, wy, dx, dy, tx, ty, dock.r)
end

-- On the destination's continent, which isn't the dock's (a crossing with a loading screen).
function R.OverThere(c, dock, to)
    if not (c and dock and to) then return false end
    local dc = Geo.World(dock.map, dock.x, dock.y)
    local tc = Geo.World(to.map, to.x, to.y)
    return dc ~= nil and tc ~= nil and dc ~= tc and c == tc
end

local function Clear(st) st.atDock, st.since, st.board, st.boardAt, st.onFoot = nil, nil, nil, nil, nil end

-- (2026-12-22) left the dock on your own legs: st.onFoot. Back into town on foot is no ride: the Undercity lies on the
-- line from its tower to Grom'gol, Ironforge's forge beside the one to Stormwind; 25 yd from the dock that counted as on
-- board and the arrow was gone for minutes. Walking onto the deck counts as on foot too, so it ends once you move with
-- still legs. Without the game's word on your legs nothing changes.
local function Feet(st, speed, now)
    local _, cur
    if Co.RunSpeed then _, cur = Co.RunSpeed() end
    if not (cur and speed) then return end
    if cur > 0 then
        st.legsAt = now
        if st.atDock and speed < R.SPEED then st.onFoot = true end
    elseif speed > 2 and now - (st.legsAt or 0) > R.SAMPLE_MAX then st.onFoot = nil end
end

-- The phase of `step` now (and its session state updated).
function R.Compute(step, guide, now)
    local ST = ns.StepTypes
    if guide and ((guide.reached and guide.reached[step.id]) or (ST and ST.ByHand(step, guide))) then return "done" end
    local st = R.state[step.id]
    if not st then
        st = {}
        R.state[step.id] = st
    end
    -- no position reading at all (feature off): the player moves past it with Next; only the dock line shows
    if not (ns.Engine.CanTrack and ns.Engine.CanTrack()) then return "far" end
    local GS = ns.GameState
    -- dead / a ghost: the corpse arrow wins; the phase stays as it was
    if GS.dead or GS.ghost then return (R.stepId == step.id and R.phase) or "far" end
    local dock, to = R.Dock(step), R.To(step)
    local pm, px, py = Geo.Player()
    local c, wx, wy
    if pm then c, wx, wy = Geo.World(pm, px, py) end
    local speed = R.Speed(now, c, wx, wy)
    if not c then
        -- tos condition 2: no position (the tram's instance) right after the dock = on board; never worked around
        if st.atDock or st.board then
            st.board, st.boardAt = true, st.boardAt or now
            st.atDock, st.since = nil, nil
            return "board"
        end
        return "far"
    end
    local dDock = dock and Geo.Distance(pm, px, py, dock.map, dock.x, dock.y)
    -- (round 20) still led up a tower's ramp to a dock on its top: not at the dock yet (2-D it is right over you)
    -- (2026-12-19) from the new arrow's floors (Engine\LeadRide.lua); the old search is gone
    local LRd = ns.LeadRide
    local climbing = not st.atDock and LRd and LRd.Leads() and LRd.Climbing(step) or false
    if dDock and not climbing and dDock <= (dock.r or R.DOCK_R) + (st.atDock and R.DOCK_SLACK or 0) then
        st.atDock, st.since = true, st.since or now
        st.board, st.boardAt, st.onFoot = nil, nil, nil
        return "dock"
    end
    local onBoard = speed ~= nil and R.fast >= R.FAST_READS
    Feet(st, speed, now)
    if not onBoard and (st.atDock or st.board) then
        onBoard = (not st.onFoot and R.InCorridor(c, wx, wy, dock, to)) or R.OverThere(c, dock, to)
    end
    if onBoard then
        st.board, st.boardAt = true, st.boardAt or now
        st.atDock, st.since, st.onFoot = nil, nil, nil
        return "board"
    end
    if st.board then
        local leg = R.Leg(step)
        local limit = ((leg and tonumber(leg.rideMin) or 5) + (leg and tonumber(leg.every) or 5)) * 60 + R.EXPIRE_PAD
        if now - (st.boardAt or now) <= limit then return "board" end
        Clear(st)
        return "far"
    end
    if st.atDock and dDock and dDock <= R.DOCK_STAY then return "dock" end
    Clear(st)
    return "far"
end

local function Set(id, phase)
    if id == R.stepId and phase == R.phase then return end
    -- a step that is no longer current forgets its session state (coming back starts fresh)
    if R.stepId ~= nil and R.stepId ~= id then R.state[R.stepId] = nil end
    R.stepId, R.phase = id, phase
    R.changes = R.changes + 1
    if ns.Waits then ns.Errors.Call("waits", ns.Waits.Update) end
    ns.Bus.Fire("RideChanged", id, phase)
end

-- After each engine round (Engine.lua E.AfterRefresh): the current step's phase.
function R.Update()
    R.updates = R.updates + 1
    local cur, top = ns.Engine.Current()
    if not (cur and cur.type == "ride") then
        if R.stepId ~= nil then Set(nil, nil) end
        return
    end
    Set(cur.id, R.Compute(cur, top, Co.Now()))
end

-- Self-test: the phase maths on a fixed made-up leg (no player position needed), the waits line kind and the
-- tile / glyph keys of the three kinds.
ns.SelfChecks[#ns.SelfChecks + 1] = { label = "ride", fn = function(h)
    h.Count()
    -- corridor: half-way along a 1000 yd line (in), far off to the side (out), behind the dock (out)
    local a = R.Corridor(500, 40, 0, 0, 1000, 0, 25)
    local b = R.Corridor(500, 400, 0, 0, 1000, 0, 25)
    local c = R.Corridor(-100, 0, 0, 0, 1000, 0, 25)
    if not (a == true and b == false and c == false) then h.Problem("ride: corridor maths wrong") end
    for k in pairs(R.KINDS) do
        if not ns.Media.Get("tile." .. k) then h.Problem("ride: no tile art for " .. k) end
        if not ns.Media.Get("glyph.step." .. k) then h.Problem("ride: no glyph for " .. k) end
        if not ns.L["RIDE_WAIT_" .. k:upper()] then h.Problem("ride: no wait text for " .. k) end
    end
    local cur = ns.Engine.Current()
    -- (a ride already reached, e.g. picked again while standing at its far end, is "done": no line, rightly)
    if cur and cur.type == "ride" and R.Phase(cur) ~= "done" then
        local w = ns.Waits and ns.Waits.ForStep(cur)
        if not (w and w.kind == "ride") then h.Problem("ride: the waits line has no ride kind") end
        h.Info("ride: " .. tostring(cur.leg) .. " phase " .. tostring(R.phase))
    end
end }
