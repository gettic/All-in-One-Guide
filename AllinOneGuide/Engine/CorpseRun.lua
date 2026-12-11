-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Corpse run (2026-12-11, arrow extras plan B): "Lead me back the way
-- I came" (setting corpseTrail, on by default).
--   Alive: your own way is kept as a trail, in memory only. A 0.25 s poll runs only while you move
--   (PLAYER_STARTED_MOVING .. PLAYER_STOPPED_MOVING); each poll reads only your own x / y (Co.UnitXY: plain numbers,
--   no table made per poll) and adds a point (map position) once you are STEP yards on from the last one. Kept: the
--   last MAX_YARDS / MAX_POINTS. A jump of more than JUMP yards (hearth, portal, loading screen, a boat across) or a
--   flight starts a new trail (you can't walk back through those). A walked loop of at least LOOP_MIN yards is cut
--   out. No position (an instance, a restricted or secret read) = nothing recorded: only what the game gives.
--   Death: the trail is frozen (plus the spot you died on) and saved in the character's module "corpse" (a /reload
--   or relog as a ghost keeps it); dropped when you are alive again, at a login alive, or after MAX_AGE seconds.
--   Ghost: the corpse target (Engine\Waypoint.lua) carries the trail as a `walk` (the format of a step's baked walk,
--   x / y in percent; the first point's hint CORPSE_WAY_BACK), so the smart arrow joins it within its JOIN_YARDS.
--   Once you were on it, more than OFF_YARDS off it for OFF_SECS = the walk is dropped and the arrow plans as for any
--   target; back on it = the walk again. Died in a dungeon: the target is the trail's last point outside (its
--   entrance, "Back into the dungeon"), never a guess inside. A 2 s ticker runs only as a ghost (re-reads the corpse
--   spot and the off-trail check); map switches (ZONE_CHANGED / _INDOORS) re-read at once.
--   CORPSE_IN_RANGE / CORPSE_OUT_OF_RANGE (DeathInfoDocumentation): CR.inRange, bus CorpseRange(inRange); the arrow
--   shows its arrived ring and "Close enough to revive". Nothing is ever clicked, accepted or moved for you: the
--   arrow only points (no RetrieveCorpse / RepopMe / AcceptResurrect, no popup buttons, no movement calls).
local _, ns = ...
local Co = ns.Compat
local sqrt, floor = math.sqrt, math.floor

local CR = {
    POLL = 0.25, STEP = 6, JUMP = 40, MAX_YARDS = 1500, MAX_POINTS = 250, LOOP_MIN = 120, LOOP_SKIP = 4,
    MAX_AGE = 7200, TICK = 2, OFF_YARDS = 15, OFF_SECS = 10, SCHEMA = 1,
    -- the live trail: parallel arrays of numbers (no table per point): map, x, y (0-1); ux / uy = Co.UnitXY at the
    -- point (distances only, never saved); cl = the length walked up to the point
    n = 0, pm = {}, px = {}, py = {}, ux = {}, uy = {}, cl = {},
    broken = false, inside = false,
    frozen = nil,           -- the way back: { at = server time, inst = died in an instance, walk = { {map, x, y} } }
    dead = false, ghost = false, inRange = false,
    offTrail = false, joined = false, offFor = 0,
    stats = { polls = 0, points = 0, resets = 0, cuts = 0, freezes = 0, ghostTicks = 0 },
}
ns.CorpseRun = CR

function CR.On()
    local S = ns.Settings
    return not (S and S.Get) or S.Get("corpseTrail") ~= false
end

-- ------------------------------------------------------------------ the live trail
function CR.Reset()
    if CR.n > 0 then CR.stats.resets = CR.stats.resets + 1 end
    CR.n, CR.broken, CR.inside = 0, false, false
end

local remove = table.remove
local function Drop1()
    remove(CR.pm, 1) remove(CR.px, 1) remove(CR.py, 1) remove(CR.ux, 1) remove(CR.uy, 1) remove(CR.cl, 1)
    CR.n = CR.n - 1
end

-- Adds the point (ux, uy) at the player's map position; false when the map position isn't there.
local function Add(ux, uy)
    local map = Co.PlayerMap()
    local x, y
    if map then x, y = Co.PlayerPos(map) end
    if not x then return false end
    local n = CR.n
    local pux, puy, cl = CR.ux, CR.uy, CR.cl
    local len = 0
    if n > 0 then
        local dx, dy = ux - pux[n], uy - puy[n]
        len = cl[n] + sqrt(dx * dx + dy * dy)
        -- a loop walked back to an earlier point: cut it out (stairs and tight turns, shorter than LOOP_MIN, stay)
        for k = 1, n - CR.LOOP_SKIP do
            local ex, ey = ux - pux[k], uy - puy[k]
            if ex * ex + ey * ey < CR.STEP * CR.STEP and len - cl[k] >= CR.LOOP_MIN then
                n = k - 1
                CR.stats.cuts = CR.stats.cuts + 1
                if n > 0 then
                    local fx, fy = ux - pux[n], uy - puy[n]
                    len = cl[n] + sqrt(fx * fx + fy * fy)
                else
                    len = 0
                end
                break
            end
        end
    end
    n = n + 1
    CR.pm[n], CR.px[n], CR.py[n], pux[n], puy[n], cl[n] = map, x, y, ux, uy, len
    CR.n = n
    CR.stats.points = CR.stats.points + 1
    while CR.n > CR.MAX_POINTS or (CR.n > 1 and cl[CR.n] - cl[1] > CR.MAX_YARDS) do Drop1() end
    return true
end

-- One poll (0.25 s while moving). Reads numbers only; a map position (one game table) only when a point is added.
function CR.Poll()
    CR.stats.polls = CR.stats.polls + 1
    if CR.dead or not CR.On() then return end
    if Co.OnTaxi() then CR.broken = true return end
    local ux, uy = Co.UnitXY()
    if not ux then
        -- no position: in an instance (restricted) the trail keeps its last point outside, the entrance
        if Co.InInstance() then CR.inside = true end
        return
    end
    if CR.broken then CR.Reset() end
    local n = CR.n
    if n > 0 then
        local dx, dy = ux - CR.ux[n], uy - CR.uy[n]
        local d2 = dx * dx + dy * dy
        if d2 > CR.JUMP * CR.JUMP then
            CR.Reset()
        elseif d2 < CR.STEP * CR.STEP then
            -- back out of an instance at its entrance: the trail goes on from there
            CR.inside = false
            return
        end
    end
    CR.inside = false
    Add(ux, uy)
end

function CR.StartPoll()
    if CR.ticker or CR.dead or not CR.On() then return end
    CR.ticker = Co.Ticker(CR.POLL, function() ns.Errors.Call("waypoint", CR.Poll) end)
    CR.Poll()
end

function CR.StopPoll(last)
    local t = CR.ticker
    CR.ticker = nil
    if t and t.Cancel then t:Cancel() end
    if last then CR.Poll() end
end

-- ------------------------------------------------------------------ saved (character module "corpse")
local function Saved(create)
    local root = ns.DB.char
    if not root or type(root.modules) ~= "table" or ns.DB.readOnly.char or ns.safeMode then return nil end
    local m = root.modules.corpse
    if type(m) ~= "table" then
        if not create then return nil end
        m = ns.DB.Module("corpse", "char", CR.SCHEMA)
    end
    return m
end

local function Num(v) return type(v) == "number" and v == v end
local function Round(v) return floor(v * 100 * 100 + 0.5) / 100 end   -- 0-1 -> percent, 2 decimals

function CR.Save()
    local f = CR.frozen
    local m = Saved(f ~= nil)
    if not m then return end
    m.at, m.inst, m.walk = nil, nil, nil
    if not f then return end
    m.at, m.inst, m.walk = f.at, f.inst, f.walk
end

-- Only a clean saved walk is used (map number, x / y in 0..100); anything odd = no trail.
local function CleanWalk(w)
    if type(w) ~= "table" then return nil end
    for k = 1, #w do
        local p = w[k]
        if type(p) ~= "table" or not (Num(p.map) and Num(p.x) and Num(p.y)) or p.x < 0 or p.x > 100 or p.y < 0 or p.y > 100 then
            return nil
        end
    end
    return #w > 0 and w or nil
end

function CR.Load()
    local m = Saved(false)
    if not m then return end
    local now = Co.ServerTime()
    local keep = Co.Dead() and m.walk ~= nil
    if keep and Num(m.at) and now and now - m.at > CR.MAX_AGE then keep = false end
    if keep then
        CR.frozen = { at = m.at, inst = m.inst == true or nil, walk = CleanWalk(m.walk) }
    else
        CR.frozen = nil
        m.at, m.inst, m.walk = nil, nil, nil
    end
end

-- ------------------------------------------------------------------ death, the ghost, revival
function CR.Freeze()
    CR.stats.freezes = CR.stats.freezes + 1
    CR.StopPoll(false)
    local inst = Co.InInstance() or CR.inside
    local walk
    if CR.On() then
        -- the spot you died on ends the trail (not inside an instance: no position there)
        if not inst then
            local ux, uy = Co.UnitXY()
            local n = CR.n
            if ux and (n == 0 or (ux - CR.ux[n]) ^ 2 + (uy - CR.uy[n]) ^ 2 >= 1) then
                if n > 0 and (ux - CR.ux[n]) ^ 2 + (uy - CR.uy[n]) ^ 2 > CR.JUMP * CR.JUMP then CR.Reset() end
                Add(ux, uy)
            end
        end
        if CR.n > 0 then
            walk = {}
            for k = 1, CR.n do walk[k] = { map = CR.pm[k], x = Round(CR.px[k]), y = Round(CR.py[k]) } end
            walk[1].hint = "CORPSE_WAY_BACK"
        end
    end
    CR.frozen = { at = Co.ServerTime(), inst = inst and true or nil, walk = walk }
    CR.cutFor, CR.cut, CR.gwFor = nil, nil, nil
    CR.offTrail, CR.joined, CR.offFor = false, false, 0
    CR.Reset()
    CR.Save()
end

local function SetRange(on)
    on = on and true or false
    if CR.inRange == on then return end
    CR.inRange = on
    ns.Bus.Fire("CorpseRange", on)
end

function CR.Revived()
    CR.frozen, CR.cutFor, CR.cut, CR.gwFor = nil, nil, nil, nil
    CR.offTrail, CR.joined, CR.offFor = false, false, 0
    CR.Reset()
    CR.Save()
    SetRange(false)
end

local ZONE_EVENTS = { "ZONE_CHANGED", "ZONE_CHANGED_INDOORS" }
local function Recheck()
    local WP = ns.Waypoint
    if WP and WP.CheckCorpse then ns.Errors.Call("waypoint", WP.CheckCorpse) end
end

function CR.GhostOn()
    if CR.ghostTicker then return end
    CR.ghost = true
    CR.ghostTicker = Co.Ticker(CR.TICK, function() ns.Errors.Call("waypoint", CR.GhostTick) end)
    for _, ev in ipairs(ZONE_EVENTS) do
        if Co.EventOk(ev) then ns.Events.On(ev, CR, Recheck, "waypoint") end
    end
end

function CR.GhostOff()
    CR.ghost = false
    local t = CR.ghostTicker
    CR.ghostTicker = nil
    if t and t.Cancel then t:Cancel() end
    for _, ev in ipairs(ZONE_EVENTS) do ns.Events.Off(ev, CR) end
end

-- ------------------------------------------------------------------ the way back (read by Engine\Waypoint.lua)
-- The trail as the corpse target's walk. A corpse in a building / cave of ours (a room that isn't a whole city):
-- the trail's points inside it are left out, so its doors and stairs (the connectors) lead in. Built once per trail.
local function Cut(f)
    local w = f.walk
    if not w then return nil end
    local SR = ns.SmartRoute
    local last = #w
    local p = w[last]
    if SR and SR.RoomAt and SR.rooms then
        local ok, room = pcall(SR.RoomAt, p.map, p.x / 100, p.y / 100, nil)
        local r = ok and room and SR.rooms[room]
        if r and r.indoor and not r.grid then
            while last > 0 do
                local q = w[last]
                local ok2, at = pcall(SR.RoomAt, q.map, q.x / 100, q.y / 100, nil)
                if not (ok2 and at == room) then break end
                last = last - 1
            end
        end
    end
    if last < 2 then return nil end
    if last == #w then return w end
    local out = {}
    for k = 1, last do out[k] = w[k] end
    return out
end

local function TrailWalk()
    local f = CR.frozen
    if not (f and f.walk) then return nil end
    if CR.cutFor ~= f then CR.cutFor, CR.cut = f, Cut(f) or false end
    return CR.cut or nil
end

-- The walk for the corpse target, or nil (setting off, no trail, off it for a while).
function CR.Walk()
    if not CR.On() or CR.offTrail then return nil end
    return TrailWalk()
end

-- Died in a dungeon / raid and now outside: its entrance (the trail's last point outside) as map, x, y (0-1).
function CR.Dungeon()
    local f = CR.frozen
    if not (f and f.inst and f.walk and f.walk[1]) or not CR.On() or Co.InInstance() then return nil end
    local p = f.walk[#f.walk]
    local x, y = p.x / 100, p.y / 100
    local pm, px, py = ns.Geo.Player()
    if pm then
        local c1 = ns.Geo.World(pm, px, py)
        local c2 = ns.Geo.World(p.map, x, y)
        if c1 and c2 and c1 ~= c2 then return nil end   -- (another continent: no arrow, as for the corpse)
    end
    return p.map, x, y
end

-- Yards from the player to the trail (nearest piece), nil when it can't be measured.
local function TrailYards(w)
    local pm, px, py = ns.Geo.Player()
    if not pm then return nil end
    local c, wx, wy = ns.Geo.World(pm, px, py)
    if not c then return nil end
    if CR.gwFor ~= w then
        CR.gwFor, CR.gc, CR.gx, CR.gy = w, {}, {}, {}
        for k = 1, #w do
            local q = w[k]
            local qc, qx, qy = ns.Geo.World(q.map, q.x / 100, q.y / 100)
            CR.gc[k], CR.gx[k], CR.gy[k] = qc or false, qx, qy
        end
    end
    local best
    local gc, gx, gy = CR.gc, CR.gx, CR.gy
    for k = 1, #w - 1 do
        if gc[k] == c and gc[k + 1] == c then
            local ax, ay, vx, vy = gx[k], gy[k], gx[k + 1] - gx[k], gy[k + 1] - gy[k]
            local len2 = vx * vx + vy * vy
            local u = len2 > 0 and math.max(0, math.min(1, ((wx - ax) * vx + (wy - ay) * vy) / len2)) or 0
            local dx, dy = wx - (ax + u * vx), wy - (ay + u * vy)
            local d = sqrt(dx * dx + dy * dy)
            if not best or d < best then best = d end
        end
    end
    return best
end
CR.TrailYards = function() local w = TrailWalk() return w and TrailYards(w) or nil end

-- The 2 s ghost tick: the corpse spot again, then on / off the trail.
function CR.GhostTick()
    CR.stats.ghostTicks = CR.stats.ghostTicks + 1
    if not Co.Ghost() then CR.GhostOff() return end
    local w = CR.On() and TrailWalk()
    if w then
        local d = TrailYards(w)
        local was = CR.offTrail
        if d and d <= CR.OFF_YARDS then
            CR.joined, CR.offFor, CR.offTrail = true, 0, false
        elseif CR.joined and not CR.offTrail then
            CR.offFor = CR.offFor + CR.TICK
            if CR.offFor >= CR.OFF_SECS then CR.offTrail = true end
        end
        if was ~= CR.offTrail then CR.stats.switches = (CR.stats.switches or 0) + 1 end
    end
    Recheck()
end

-- ------------------------------------------------------------------ wiring
local function OnDead(d, g)
    if d and not CR.dead then
        CR.dead = true
        CR.Freeze()
    elseif not d and CR.dead then
        CR.dead = false
        CR.Revived()
    end
    if g then CR.GhostOn() else CR.GhostOff() end
end

local function OnMoving(event)
    if event == "PLAYER_STARTED_MOVING" then CR.StartPoll() else CR.StopPoll(true) end
end

ns.Bus.On("Login", CR, function()
    CR.dead, CR.ghost = Co.Dead(), false
    CR.Load()
    if not CR.dead and CR.frozen then CR.Revived() end
    -- before Engine\Waypoint.lua's own (order 50): the trail is frozen before the corpse arrow asks for it
    ns.Bus.On("DeadChanged", CR, function(_, d, g) ns.Errors.Call("waypoint", OnDead, d == true, g == true) end, "waypoint", 40)
    ns.Bus.On("SettingsChanged", CR, function(_, key)
        if key ~= "corpseTrail" then return end
        if not CR.On() then CR.StopPoll(false) CR.Reset() end
        Recheck()
    end, "waypoint")
    CR.moveEvents = Co.EventOk("PLAYER_STARTED_MOVING") and Co.EventOk("PLAYER_STOPPED_MOVING")
    if CR.moveEvents then
        ns.Events.On("PLAYER_STARTED_MOVING", CR, function() ns.Errors.Call("waypoint", OnMoving, "PLAYER_STARTED_MOVING") end, "waypoint")
        ns.Events.On("PLAYER_STOPPED_MOVING", CR, function() ns.Errors.Call("waypoint", OnMoving, "PLAYER_STOPPED_MOVING") end, "waypoint")
    elseif not CR.dead then
        CR.StartPoll()   -- (no moving events in this client: the poll runs while alive)
    end
    if Co.EventOk("CORPSE_IN_RANGE") then
        ns.Events.On("CORPSE_IN_RANGE", CR, function() SetRange(Co.Dead()) end, "waypoint")
    end
    if Co.EventOk("CORPSE_OUT_OF_RANGE") then
        ns.Events.On("CORPSE_OUT_OF_RANGE", CR, function() SetRange(false) end, "waypoint")
    end
    if Co.Ghost() then CR.GhostOn() end
end, "waypoint", 55)
ns.Events.On("PLAYER_LOGOUT", CR, function() CR.Save() end, "waypoint")

-- In-game self-test: the trail is sane and the tickers only run when they should.
ns.SelfChecks[#ns.SelfChecks + 1] = { label = "corpse run", fn = function(h)
    h.Count()
    if CR.n > CR.MAX_POINTS then h.Problem("corpse run: trail longer than its cap") end
    if CR.ghostTicker and not Co.Ghost() then h.Problem("corpse run: ghost ticker running while alive") end
    if CR.ticker and Co.Dead() then h.Problem("corpse run: trail poll running while dead") end
    local f = CR.frozen
    if f and not Co.Dead() then h.Problem("corpse run: a way back kept while alive") end
    h.Info(("corpse run: %s, trail %d points, %d polls, %d resets, %d cuts%s"):format(CR.On() and "on" or "off", CR.n,
        CR.stats.polls, CR.stats.resets, CR.stats.cuts, f and (", way back " .. (f.walk and #f.walk or 0) .. " points") or ""))
end }
