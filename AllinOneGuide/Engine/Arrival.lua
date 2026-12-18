-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Arrival (2026-12-11, the user: "Arrival + skip ahead (Recommended)", "Yes, build it (Recommended)"). The guide sees
-- by itself that you are there:
--   1. stuck next to the goal = arrived: one tracker for the arrow's current target (fed by UI\Arrow.lua ReadPosition
--      and the engine's 0.25 s poll through StepTypes Arrived, so it works with the arrow hidden). Counts only when
--      ALL hold: within STUCK_R (30 yd on foot, 40 mounted; 8 yd or the step's r when the goal is in one of our
--      rooms / roofed on the walking map / you are indoors), no GAIN yd of progress for WINDOW s while running at
--      least RUN_S of them (standing, AFK, a vendor never count), been farther than STUCK_R + AWAY since the target
--      came up (kept per step id in the guide save: survives /reload), the arrow aims at the goal itself and the
--      steady arrow's stuck re-routes at the goal are used up, the same room and (when both known) the same level,
--      out of combat (the clock pauses), never dead / a ghost / on a taxi / aboard. Confirmed after CONFIRM reads.
--   2. a goal in a building / cave: StepTypes.ArriveRadius drops its 15 / 25 / 40 yd minimum (TightGoal).
--   3. (Engine\Guide.lua PassedIt) a goto already left behind on the way to the next one.
--   4. a non-quest useitem step is done on your own successful cast of the item's spell (UNIT_SPELLCAST_SUCCEEDED for
--      "player" only, RegisterUnitEvent; a secret spell id is unknown = the step stays for you to tick). Read only:
--      nothing here casts, moves, targets or clicks (tos conditions).
-- Every game read that may be secret or missing (speed, indoors, spell id) counts as unknown = not arrived.
--   ns.Arrival.SetTarget(t, source), .Sample(t) -> here, .Here(t), .Stuck(step), .TightGoal(step), .Radius(t)
local _, ns = ...
local AR = {
    ON = true,
    STUCK_FOOT = 30, STUCK_MOUNT = 40, STUCK_TIGHT = 8,
    AWAY = 10,         -- been farther than STUCK_R + AWAY first
    WINDOW = 10,       -- s without GAIN yd of progress
    RUN_S = 5,         -- s of them running
    GAIN = 1,
    CONFIRM = 2,       -- reads in a row
    MIN_GAP = 0.2,     -- two feeders (arrow 0.25 s, engine 0.25 s): one sample per 0.2 s
    UNDO = 20,         -- the ring of a target that doesn't latch goes this far past STUCK_R
    ROOF = 4,          -- the walking map's kind of a roofed surface (LiveSearch: GROUND 1, ROAD 2, WATER 3, ROOF 4)
    stats = { samples = 0, arrived = 0, casts = 0 },
}
ns.Arrival = AR

local Co, Geo = ns.Compat, ns.Geo

local function Now() return Co.Now and Co.Now() or 0 end
local function Num(v) return type(v) == "number" and v == v end
local function Key(t) return (t and t.id ~= nil) and ("s:" .. tostring(t.id)) or t end

-- the focused guide's save (away flags of step targets)
local function Save()
    local E = ns.Engine
    local g = E and E.Focused and E.Focused()
    g = g and g.Top and g:Top() or g
    return g and g.save or nil
end

-- ------------------------------------------------------------------ goal and player places
local tightCache = setmetatable({}, { __mode = "k" })

-- the goal's walking-map cell has only roofed surfaces (a hut, an inn, a cave)
local function Roofed(t)
    local LW = ns.LiveWalk
    if not (LW and type(LW.raw) == "table" and LW.Reader and LW.Cell and LW.NL and LW.Kind) then return false end
    local c, wx, wy = Geo.World(t.map, t.x, t.y)
    local D = c and LW.raw[c]
    if type(D) ~= "table" then return false end
    local ok, V = pcall(LW.Reader, c)
    if not (ok and V) then return false end
    local gx, gy = LW.Cell(D, wx, wy)
    local n = LW.NL(V, gx, gy)
    if not Num(n) or n < 1 then return false end
    for l = 0, n - 1 do
        if LW.Kind(V, gx, gy, l) ~= AR.ROOF then return false end
    end
    return true
end

-- the goal's room of ours (a step's `room`, else the room its spot is in) and whether the goal is "tight" (in a
-- room that isn't a whole city, or roofed on the walking map). Cached per target table (a spot never moves).
local function MapLoaded(t)
    local LW = ns.LiveWalk
    local cw = Geo.World(t.map, t.x, t.y)
    return LW ~= nil and type(LW.raw) == "table" and cw ~= nil and type(LW.raw[cw]) == "table"
end
function AR.GoalPlace(t)
    local c = tightCache[t]
    -- (worked out again only once the walking map of its continent came in)
    if c and not (c.noMap and MapLoaded(t)) then return c.room, c.tight end
    local SR = ns.SmartRoute
    local room = type(t.room) == "string" and t.room or nil
    if not room and SR and SR.RoomAt then room = SR.RoomAt(t.map, t.x, t.y, nil) end
    local r = room and SR and SR.rooms and SR.rooms[room]
    local tight = r and not r.grid and true or false
    local roofed = false
    if not tight then
        local ok, v = pcall(Roofed, t)
        roofed = ok and v == true
        tight = roofed
    end
    c = { room = room, tight = tight, roofed = roofed, noMap = not MapLoaded(t) }
    tightCache[t] = c
    return room, tight
end

-- your room (cached for MIN_GAP s: ArriveRadius is asked every frame by the arrow's Draw)
local hereRoom = { at = -1 }
function AR.PlayerRoom()
    local now = Now()
    if now - hereRoom.at < AR.MIN_GAP then return hereRoom.room end
    local SR = ns.SmartRoute
    local pm, px, py = Geo.Player()
    local room
    if pm and SR and SR.RoomAt then room = SR.RoomAt(pm, px, py, Co.Indoors and Co.Indoors()) end
    hereRoom.at, hereRoom.room = now, room
    return room
end

-- a step's goal in a building / cave you are not in: true (StepTypes.ArriveRadius then drops its minimum)
function AR.TightGoal(step)
    if not (step and Num(step.map) and Num(step.x) and Num(step.y)) then return false end
    local room, tight = AR.GoalPlace(step)
    if not tight then return false end
    if room and AR.PlayerRoom() == room then return false end
    return true
end

-- STUCK_R for target t now, and whether it is the tight one
function AR.Radius(t)
    local _, tight = AR.GoalPlace(t)
    local ind = Co.Indoors and Co.Indoors()
    -- (unknown indoors = the tight radius: never wider on a read we can't trust)
    if tight or ind ~= false then return math.max(AR.STUCK_TIGHT, Num(t.r) and t.r or 0), true end
    local run = Co.RunSpeed and Co.RunSpeed()
    local ST = ns.StepTypes
    if Num(run) and ST and run >= ST.MOUNT_SPEED then return AR.STUCK_MOUNT, false end
    return AR.STUCK_FOOT, false
end

-- your level differs from the goal's on the walking map (both known): true. Unknown = false (the room / radius /
-- aim guards still hold).
local function OtherLevel(t)
    -- (2026-12-18) the new arrow leads: its floor counts. The old arrow's floor (ns.LiveWalk.here) isn't kept while
    -- the new one leads, so it could be old and let "You're there" happen on another floor.
    local Ld = ns.Lead
    if Ld and Ld.On and Ld.On() and Ld.state and Ld.state() then return Ld.OtherFloor(t) == true end
    local LW = ns.LiveWalk
    local h = LW and LW.here
    if not (h and h.level and LW.Split and LW.Cell and LW.NL and LW.Ground and LW.Reader and type(LW.raw) == "table") then return false end
    local gc, gwx, gwy = Geo.World(t.map, t.x, t.y)
    local pm, px0, py0 = Geo.Player()
    if not pm then return false end
    local pc, pwx, pwy = Geo.World(pm, px0, py0)
    if not (gc and pc == gc and h.cont == gc) then return false end
    local D = LW.raw[gc]
    if type(D) ~= "table" then return false end
    local V = LW.Reader(gc)
    if not V then return false end
    local px, py, pl = LW.Split(D.GY, h.level)
    -- (the floor tracker's cell must be yours: a stale one says nothing)
    local cx, cy = LW.Cell(D, pwx, pwy)
    if math.max(math.abs(cx - px), math.abs(cy - py)) > 2 then return false end
    local gx, gy = LW.Cell(D, gwx, gwy)
    local gl
    local pin = t.npc and LW.NpcPin and LW.NpcPin(gc, t.npc, gwx, gwy)
    local node = pin and type(D.pins) == "table" and D.pins[pin]
    if Num(node) then gx, gy, gl = LW.Split(D.GY, node)
    elseif LW.NL(V, gx, gy) == 1 then gl = 0 end
    if gl == nil then return false end
    if px == gx and py == gy then return pl ~= gl end
    local pGround = LW.NL(V, px, py) <= 1 or pl == LW.Ground(V, px, py)
    local gGround = LW.NL(V, gx, gy) <= 1 or gl == LW.Ground(V, gx, gy)
    return pGround ~= gGround
end
AR.OtherLevel = OtherLevel

-- the arrow aims at the goal itself and the steady arrow's stuck re-routes at the goal are used up (or it isn't
-- leading this target: hidden, straight, another mode)
local function AimDone(t, d)
    local A = ns.Arrow
    if not (A and A.target and Key(A.target) == Key(t) and A.frame and A.frame:IsShown()) then return true end
    local v = A.via
    if v and not v.turnGoal then return false end
    local SR, Stg = ns.SmartRoute, ns.Stages
    if not (SR and SR.On and SR.On() and Stg and Stg.Steady and Stg.Steady() and Stg.STILL_GOAL) then return true end
    if SR.straightFor == A.target then return true end
    if d <= (Stg.STILL_GOAL_YD or 0) then return true end
    local g, st = Stg.stillGoal, SR.state
    return g ~= nil and st ~= nil and g.key == st.key and (g.n or 0) >= (Stg.STILL_GOAL_N or 0)
end

-- ------------------------------------------------------------------ the tracker
local function Reset(c)
    c.best, c.bestAt, c.runS, c.hits = nil, nil, 0, 0
end

local function New(t, key)
    local c = { t = t, key = key, away = false, here = false, runS = 0, hits = 0 }
    local sv = t.id ~= nil and Save()
    if sv and ((type(sv.away) == "table" and sv.away[t.id]) or (AR.pend[sv] and AR.pend[sv][t.id])) then c.away = true end
    return c
end

-- the away flags go into the guide save at logout / /reload only (the save isn't written while you play: a
-- self-test or a look at the save in between sees it unchanged); a flag already there stays
AR.pend = setmetatable({}, { __mode = "k" })
function AR.Flush()
    for sv, p in pairs(AR.pend) do
        sv.away = type(sv.away) == "table" and sv.away or {}
        for id in pairs(p) do sv.away[id] = true end
    end
    AR.pend = setmetatable({}, { __mode = "k" })
end
function AR.Away(id)
    local sv = Save()
    if not (sv and id ~= nil) then return false end
    return (type(sv.away) == "table" and sv.away[id] == true) or (AR.pend[sv] ~= nil and AR.pend[sv][id] == true)
end
ns.Events.On("PLAYER_LOGOUT", AR, function() AR.Flush() end, "engine")

-- the arrow's (or the engine's) current target; nil / corpse = none
function AR.SetTarget(t, source)
    if not t or source == "corpse" or not (Num(t.map) and Num(t.x) and Num(t.y)) then AR.cur = nil return end
    local key = Key(t)
    if AR.cur and AR.cur.key == key then AR.cur.t = t return end
    AR.cur = New(t, key)
end

local function Blocked(t)
    local GS = ns.GameState
    if (GS and (GS.dead or GS.taxi)) or Co.Dead() or Co.OnTaxi() then return true end
    local A = ns.Arrow
    if A and A.target and Key(A.target) == Key(t) and A.aboard ~= nil then return true end
    local R = ns.Ride
    if R and R.OnBoard and t.type == "ride" and R.OnBoard(t) then return true end
    return false
end

-- one read for target t (only the current target is tracked): true while it counts as arrived by being stuck
function AR.Sample(t)
    local c = AR.cur
    if not (AR.ON and c and t and c.key == Key(t)) then return false end
    c.t = t
    local now = Now()
    if c.lastT and now - c.lastT < AR.MIN_GAP then return c.here end
    local dt = c.lastT and math.min(now - c.lastT, 1) or 0
    c.lastT = now
    AR.stats.samples = AR.stats.samples + 1
    local d = Geo.PlayerDistance(t.map, t.x, t.y)
    if not Num(d) then Reset(c) return c.here end
    local R = AR.Radius(t)
    c.d, c.R = d, R
    if d > R + AR.AWAY and not c.away then
        c.away = true
        local sv = t.id ~= nil and Save()
        if sv then
            local p = AR.pend[sv] or {}
            p[t.id] = true
            AR.pend[sv] = p
        end
    end
    if c.here then
        -- (a target that doesn't latch - a quest NPC, a /way: the ring goes once you walk UNDO past STUCK_R)
        if d > R + AR.UNDO then c.here = false Reset(c) end
        return c.here
    end
    if Blocked(t) then Reset(c) return false end
    -- (combat: the clock pauses)
    if Co.InCombat() then
        if c.bestAt then c.bestAt = c.bestAt + dt end
        c.hits = 0
        return false
    end
    if not c.best or d < c.best - AR.GAIN then
        c.best, c.bestAt, c.runS, c.hits = d, now, 0, 0
        return false
    end
    local _, cur = nil, nil
    if Co.RunSpeed then _, cur = Co.RunSpeed() end
    if Num(cur) and cur > 0 then c.runS = c.runS + dt end
    local ok = c.away and d <= R and now - c.bestAt >= AR.WINDOW and c.runS >= AR.RUN_S
    if ok then ok = AimDone(t, d) end
    if ok then
        local goalRoom = AR.GoalPlace(t)
        ok = AR.PlayerRoom() == goalRoom
    end
    if ok then ok = not AR.OtherLevel(t) end
    if not ok then c.hits = 0 return false end
    c.hits = c.hits + 1
    if c.hits >= AR.CONFIRM then
        c.here = true
        AR.stats.arrived = AR.stats.arrived + 1
        c.at = { d = d, R = R, t = now }
    end
    return c.here
end

-- arrived by being stuck (no new read)
function AR.Here(t)
    local c = AR.cur
    return c ~= nil and t ~= nil and c.key == Key(t) and c.here == true
end

-- StepTypes Arrived: the current target's stuck arrival (reads once; other steps - the ones ahead - never)
function AR.Stuck(step)
    if not (AR.ON and step and AR.cur and AR.cur.key == Key(step)) then return false end
    return AR.Sample(step) == true
end

-- ------------------------------------------------------------------ useitem: your own cast of the item's spell
-- the focused guide's current step is a useitem step without a quest and spell is its item's spell: done
function AR.OnCast(unit, _, spell)
    if unit ~= "player" then return end
    spell = Co.Num(spell)   -- (secret = nil: never compared, never decoded)
    if not spell then return end
    local E = ns.Engine
    local g = E and E.Focused and E.Focused()
    local top = g and g:Top()
    local s = top and top:Current()
    if not (s and s.type == "useitem" and not s.quest and Num(s.useItem)) then return end
    local want = Co.ItemSpell and Co.ItemSpell(s.useItem)
    if not want or want ~= spell then return end
    top.save.done = top.save.done or {}
    if top.save.done[s.id] then return end
    top.save.done[s.id] = true
    AR.stats.casts = AR.stats.casts + 1
    E.RefreshAll()
end

do
    local CF = rawget(_G, "CreateFrame")
    if CF then
        local f = CF("Frame")
        AR.castFrame = f
        f:SetScript("OnEvent", function(_, _, ...) ns.Errors.Call("engine", AR.OnCast, ...) end)
        -- (tos: the player's own casts only)
        if f.RegisterUnitEvent then f:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player") end
    end
end
