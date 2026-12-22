-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The way search of the new arrow (2026-12-15): one whole way on foot, from where you stand to the goal, over the
-- surfaces Ground.lua reads. It runs in small slices, one a frame, and ends in a short list of bends with straight,
-- walkable stretches between them. Written from our own design notes.
--   ns.Walk.Goal(M, goal) -> { wx, wy, spots }     goal = { map, x, y, pin, npc, room ... }: which floor the goal is on
--   ns.Walk.Who(goal) -> { pin id, ... }, n        who or what stands there (the first n: the goal says so itself)
--   ns.Walk.Start(M, wx, wy, list, goal) -> job     list = the surfaces you may stand on (ns.Footing.See)
--   ns.Walk.Work(job, ms) -> done                   .Run(job): a slice each frame until done   .Stop(job)
--     job.done, .partial (no way all the way), .bestH (yards short of the goal), .D.cs, .yards, .cost
--     job.points = { { wx, wy, spot, kind, drop, tight } ... } from you to the goal   job.at[cell] = the surface used there
--   ns.Walk.Line(M, spot, ax, ay, bx, by, gap) -> end spot, cost | nil   can you walk straight from a to b?
--     (gap = yards free on both sides; here = also right where you stand)
--   ns.Walk.Shut(M, spot) marks a cell you ran into as closed for a while   .ShutStep(M, spot, dx, dy): only the one
--     step from that surface into the next cell that way (a stair stays open from its other sides)
local _, ns = ...
local W = {
    -- what a yard costs, next to a yard of road
    GROUND = 1.15, ROAD = 1, WATER = 3.45, ROOF = 1.15,
    ENTER = 20,        -- yards more for going under a roof (no short cuts through houses)
    EDGE = 0.04,       -- more per yard for each side of a cell that is shut (a little room to walls)
    CUT = 8, CUT2 = 30, -- yards more for a slanted step past one / two shut corners
    CUT_ROOF = 28,     -- ... past a corner shut on its far half, both squares under a roof
    DROP = 40,         -- yards more for jumping down an edge
    STAIR_DZ = 5,      -- a step this many yards up or down in a house or cave is a stair ...
    STAIR_CUT = 30,    -- ... and yards more for taking one across a corner (nobody walks in at a stair's side)
    BESIDE_OUT = true,   -- ... under the open sky too (a ramp, a ruin's stair: Undercity 84.8,20.4, 52.8,53.5)
    BESIDE_DZ = 3, BESIDE = 60, -- yards more for a step onto a floor when that square has one this much nearer your height
    GUESS = 30, GUESS_FAR = 400, -- yards more for starting on a less likely floor, on one that hardly can be it
    OTHER = 200,       -- yards more for ending on another floor than the goal's likely one
    PULL = 1.1,        -- how hard the search leans towards the goal (1 = the very best way, slower)
    PIN_YD = 20,       -- yards: a pin farther from the goal than this is somebody's other place
    MAX = 60000,       -- surfaces looked at before it gives up
    SLICE = 2,         -- ms a frame
    READ = 8,          -- surfaces between two looks at the clock
    GAP = 4,           -- yards a stretch keeps from walls; where that can't be, it goes from cell to cell
    CORNER = 2,        -- yards: a line this near a corner of four cells counts as through it
    LONG = 500,        -- yards: no single stretch longer than this
    SHUT_S = 300, SHUT_YD = 200,
    shut = {},
}
ns.Walk = W

local floor, abs, sqrt, max, min, huge = math.floor, math.abs, math.sqrt, math.max, math.min, math.huge

local function Ms() return ns.Compat.Ms() end
local function Now() return ns.Compat.Now and ns.Compat.Now() or 0 end

-- ------------------------------------------------------------------ closed for a while
-- (2026-12-21: closed again and again, the real way on is farther round than one SHUT_YD: each time counts, up to SHUT_N)
W.SHUT_N = 5
local function More(s, key)
    s.times = s.times or {}
    s.times[key] = min(W.SHUT_N, (s.times[key] or 0) + 1)
end
function W.Shut(M, spot)
    local s = W.shut[M.cont] or {}
    W.shut[M.cont] = s
    s[spot] = Now() + W.SHUT_S
    More(s, spot)
end
local function IsShut(M, spot)
    local s = W.shut[M.cont]
    local at = s and s[spot]
    if not at then return false end
    if Now() > at then s[spot] = nil return false end
    return true
end
-- (2026-12-15: the step the map calls open, but something held you there and you turned out to be on another floor)
function W.ShutStep(M, spot, dx, dy)
    local s = W.shut[M.cont] or {}
    W.shut[M.cont] = s
    s.steps = s.steps or {}
    local t = s.steps[spot] or {}
    s.steps[spot] = t
    local to = floor(spot / 4) + dx * M.GY + dy
    t[to] = Now() + W.SHUT_S
    More(s, spot .. ">" .. to)
end
local function ShutCost(M, spot, to, cell)
    local times = W.shut[M.cont] and W.shut[M.cont].times
    return W.SHUT_YD * max(1, times and max(times[to] or 0, times[spot .. ">" .. cell] or 0) or 1)
end
-- the closed steps from this surface (cell -> until when), or nil
local function Steps(M, spot)
    local s = W.shut[M.cont]
    return s and s.steps and s.steps[spot]
end
local function StepShut(t, to)
    local at = t and t[floor(to / 4)]
    return at ~= nil and Now() <= at
end

-- ------------------------------------------------------------------ near creatures that attack you on sight
-- (2026-12-18, c5) the walking map's danger list (WM.danger, handed over by AllinOneGuide.RegisterDanger; in the
-- tests by livewalk_lib): per continent, records of 11 characters (x, y: 3 each, level, flags, creature id: 3).
-- A yard within DANGER_YD of a creature hostile to your side costs up to DANGER times more (elites count twice).
W.DANGER, W.DANGER_YD, W.DANGER_ELITE_YD, W.DANGER_GREY = 4, 20, 5, 6
-- (c8) reach as the game's aggro: DANGER_YD + (its level - yours), from 10 to 40 yd, elites DANGER_ELITE_YD more;
-- each creature in reach adds 1 (four or more: DANGER + 1 = 5x)
W.DANGER_MIN, W.DANGER_MAX = 10, 40
-- (c6) no price this near the goal: you have to go there anyway, and a price there only makes the search look wider
-- (2026-12-21: only when the goal itself is in some creature's reach; else a quiet spot was reached through the camp
-- beside it)
W.DANGER_FREE = 40
-- (2026-12-21) yards the price reaches past the creature's own reach: the cells are 8 yd and nobody walks exactly on
-- the line, so a way right along the edge still woke the camp
W.DANGER_PAD = 5
-- (2026-12-21, the order of places) ... but not from one place to kill at to the next: you fight there anyway, and
-- between the camps it made 35 of 51 longer ways and 19 walks back over the same ground (364 hunt walks)
W.DANGER_PAD_HUNT = 0
local B64 = {}
do
    local a = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
    for i = 1, 64 do B64[a:byte(i)] = i - 1 end
end
local dz = { key = nil }
local function Side()
    local p = ns.Compat.Player and ns.Compat.Player()
    local f, lv = type(p) == "table" and p.faction, type(p) == "table" and p.level
    if not f and UnitFactionGroup then f = UnitFactionGroup("player") end
    if not lv and UnitLevel then lv = UnitLevel("player") end
    return f == "Alliance" and 1 or f == "Horde" and 2 or nil, tonumber(lv) or 0
end
-- the creatures of this continent hostile to your side, in 64-yd buckets: b[bx * 4096 + by] = { x, y, r, ... }
local function Buckets(M)
    local data = W.dangerData
    local side, lv = Side()
    if not (data and side and data[M.cont]) then return nil end
    local key = M.cont .. ":" .. side .. ":" .. lv
    if dz.key == key then return dz.b end
    local off, b = data.off or 20000, {}
    for _, line in pairs(data[M.cont]) do
        local recs = type(line) == "string" and line:match("^([^|]*)") or ""
        for i = 1, #recs - 10, 11 do
            local x = B64[recs:byte(i)] + B64[recs:byte(i + 1)] * 64 + B64[recs:byte(i + 2)] * 4096 - off
            local y = B64[recs:byte(i + 3)] + B64[recs:byte(i + 4)] * 64 + B64[recs:byte(i + 5)] * 4096 - off
            local level, flags = B64[recs:byte(i + 6)], B64[recs:byte(i + 7)]
            local id = B64[recs:byte(i + 8)] + B64[recs:byte(i + 9)] * 64 + B64[recs:byte(i + 10)] * 4096
            if flags % (side * 2) >= side and level + W.DANGER_GREY >= lv then
                local r = max(W.DANGER_MIN, min(W.DANGER_MAX, W.DANGER_YD + level - lv))
                if flags % 8 >= 4 then r = r + W.DANGER_ELITE_YD end
                local k = floor(x / 64) * 4096 + floor(y / 64)
                local t = b[k] or {}
                b[k] = t
                local n = #t
                t[n + 1], t[n + 2], t[n + 3], t[n + 4] = x, y, r, id
            end
        end
    end
    dz.key, dz.b, dz.memo, dz.n = key, b, {}, 0
    return b
end
-- how much more a yard costs in this surface's cell (1 = nobody near)
-- (c7) once per search (and per straight-line check of the arrow): the side and level are read here, not per cell
function W.DangerFor(M)
    local ok, b = pcall(Buckets, M)
    dz.cur, dz.curCont = ok and b or nil, M.cont
end
local function Danger(M, spot)
    local b = dz.curCont == M.cont and dz.cur
    if not b then return 1 end
    local cell = floor(spot / 4)
    local gx, gy = floor(cell / M.GY), cell % M.GY
    local wx, wy = M.x0 + (gx + 0.5) * M.cs, M.y0 + (gy + 0.5) * M.cs
    if dz.goalX then
        local fx, fy = wx - dz.goalX, wy - dz.goalY
        if dz.free and fx * fx + fy * fy <= W.DANGER_FREE * W.DANGER_FREE then return 1 end
    end
    local v = dz.memo[cell]
    if v then return v end
    local bx, by, n = floor(wx / 64), floor(wy / 64), 0
    for i = bx - 1, bx + 1 do
        for j = by - 1, by + 1 do
            local t = b[i * 4096 + j]
            if t then
                for k = 1, #t, 4 do
                    local dx, dy, r = t[k] - wx, t[k + 1] - wy, t[k + 2] + (dz.pad or W.DANGER_PAD)
                    if dx * dx + dy * dy <= r * r and not (dz.own and dz.own[t[k + 3]]) then n = n + 1 end
                end
            end
        end
    end
    v = 1 + min(n, W.DANGER)
    if dz.n > 200000 then dz.memo, dz.n = {}, 0 end
    dz.memo[cell], dz.n = v, dz.n + 1
    return v
end
W.DangerAt = Danger
-- (2026-12-21, B18: the way went round the camp, but the arrow left its bends up to 25 yd early, through the camp) what
-- a straight line costs more for the creatures near it, in yards; 0 = nobody near. For the map of the last search.
function W.DangerOn(M, ax, ay, bx, by)
    if dz.curCont ~= M.cont or not dz.cur then return 0 end
    local G = ns.Ground
    local len = sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
    local n, sum = max(1, floor(len / 4 + 0.5)), 0
    for i = 0, n do
        local gx, gy = G.Cell(M, ax + (bx - ax) * i / n, ay + (by - ay) * i / n)
        sum = sum + (Danger(M, G.Spot(M, gx, gy, 0)) - 1) * (i > 0 and i < n and 1 or 0.5)
    end
    return sum * len / n
end
-- (B20 camps) how many creatures hostile to you have this world point in their aggro reach (the same reach as the
-- danger price); 0 when unknown. Used to keep a walking NPC's track points out of camps (Engine\HuntPath.lua).
-- extra: yards added to each reach (c47c: a point just outside a camp still drew the walk through it, because the
-- price is off within DANGER_FREE of a leg's goal, so HuntPath asks with extra = DANGER_FREE)
-- skip: creature ids (a set) not counted (the ones you are there for)
-- reach: only creatures with at least this reach (yards) of their own (levels above you, elites)
function W.HostilesAt(cont, wx, wy, extra, skip, reach)
    local ok, b = pcall(Buckets, { cont = cont })
    if not (ok and b) then return 0 end
    extra = extra or 0
    local bx, by, n = floor(wx / 64), floor(wy / 64), 0
    local span = 1 + floor((W.DANGER_MAX + W.DANGER_ELITE_YD + extra) / 64)
    for i = bx - span, bx + span do
        for j = by - span, by + span do
            local t = b[i * 4096 + j]
            if t then
                for k = 1, #t, 4 do
                    local dx, dy, r = t[k] - wx, t[k + 1] - wy, t[k + 2] + extra
                    if dx * dx + dy * dy <= r * r and not (skip and skip[t[k + 3]]) and not (reach and t[k + 2] < reach) then
                        n = n + 1
                    end
                end
            end
        end
    end
    return n
end

-- ------------------------------------------------------------------ a straight line
local function Factor(kind)
    return kind == 2 and W.ROAD or kind == 3 and W.WATER or kind == 4 and W.ROOF or W.GROUND
end

-- (2026-12-22, the top of the stair to Gretchen in the Brill inn: level on, but across the corner of the stair's foot, and
-- the arrow led them down it again) the square beside you is open only by a stair: no floor of it at your height
local function Sheer(M, spot, to)
    local G = ns.Ground
    local up = to and G.Rise(M, spot, to)
    if not up or abs(up) < W.STAIR_DZ then return false end
    local x, y = G.Split(M, to)
    for l = 0, G.Count(M, x, y) - 1 do
        local rise = G.Rise(M, spot, G.Spot(M, x, y, l))
        if rise and abs(rise) < W.STAIR_DZ then return false end
    end
    return true
end

-- (2026-12-22, Jarven's cellar in Kharanos and the physician upstairs in Ironforge) one step up or down a stair, but straight
-- on is level too: you stay on the level floor and never get onto the stair. The real stair winds round through the squares
-- beside it, in small steps; it only looked longer.
local function Beside(M, spot, to, dx, dy)
    local G = ns.Ground
    if G.Count(M, G.Split(M, to)) < 2 then return false end
    local up = G.Rise(M, spot, to)
    if not up or abs(up) < W.BESIDE_DZ then return false end
    if W.STEEP and abs(up) > W.STEEP * (dx ~= 0 and dy ~= 0 and 1.42 or 1) then return true end
    local x, y, l0 = G.Split(M, to)
    for l = 0, G.Count(M, x, y) - 1 do
        local s = l ~= l0 and G.Spot(M, x, y, l)
        local rise = s and G.Rise(M, spot, s)
        if rise and abs(rise) <= abs(up) - W.BESIDE_DZ and G.Toward(M, s, -dx, -dy) == spot then return true end
    end
    return false
end

local function StairBeside(M, spot, to)
    local x, y = ns.Ground.Split(M, spot)
    local x2, y2 = ns.Ground.Split(M, to)
    return Beside(M, spot, to, x2 - x, y2 - y)
end

-- (2026-12-22, spf-ti-430, the rocks at 57.9,33.2: the way went slantwise over a corner, one of the squares beside it led
-- on to a lower floor, a dead end; half a yard off the line you stood down there) the far half of a corner is open only
-- when it comes out on the floor the slanted step itself goes to. Only out in the open: beside a stair indoors the next
-- square's floors differ as a rule (Jarven's cellar, dm-acc-308: nobody got down any more)
W.SAME_CORNER = true
local function Far(M, side, dx, dy, to)
    local G = ns.Ground
    local on = side and G.Toward(M, side, dx, dy)
    if on and to and on ~= to and W.SAME_CORNER and G.Kind(M, side) ~= 4 and G.Kind(M, on) ~= 4 and G.Kind(M, to) ~= 4 then return nil end
    return on
end

-- trail (a table): filled with the surfaces the line crosses, closed ones too
-- third result: how many times the line goes in under a roof
function W.Line(M, spot, ax, ay, bx, by, gap, here, trail)
    local G = ns.Ground
    local cs = M.cs
    local gx, gy = G.Cell(M, ax, ay)
    local sx, sy = G.Split(M, spot)
    if gx ~= sx or gy ~= sy then return nil end
    local vx, vy = bx - ax, by - ay
    local len = sqrt(vx * vx + vy * vy)
    local kind = G.Kind(M, spot)
    if len < 0.01 then return spot, 0 end
    local dx, dy = vx > 0 and 1 or -1, vy > 0 and 1 or -1
    -- yards along the line to the next cell edge each way, and between edges
    local tx = vx ~= 0 and ((M.x0 + (gx + (dx > 0 and 1 or 0)) * cs) - ax) / vx * len or huge
    local ty = vy ~= 0 and ((M.y0 + (gy + (dy > 0 and 1 or 0)) * cs) - ay) / vy * len or huge
    local ex, ey = vx ~= 0 and cs / abs(vx) * len or huge, vy ~= 0 and cs / abs(vy) * len or huge
    local nx, ny = -vy / len * (gap or 0), vx / len * (gap or 0)
    local t, cost, under = 0, 0, 0
    -- room on both sides at m yards along
    local function Room(m)
        local px, py = ax + vx * m / len, ay + vy * m / len
        for side = -1, 1, 2 do
            local cx, cy = G.Cell(M, px + nx * side, py + ny * side)
            if (cx ~= gx or cy ~= gy) and abs(cx - gx) <= 1 and abs(cy - gy) <= 1 then
                local to = G.Toward(M, spot, cx - gx, cy - gy)
                if not to or Sheer(M, spot, to) then return false end
            end
        end
        return true
    end
    if here and gap and not Room(min(tx, ty, len) / 2) then return nil end
    while true do
        local tn = min(tx, ty)
        if tn >= len then return spot, cost + (len - t) * Factor(kind) * Danger(M, spot), under end
        cost = cost + (tn - t) * Factor(kind) * Danger(M, spot)
        t = tn
        local to
        -- (close by a corner of cells: with a gap asked for, all three cells round it must be open)
        -- (2026-12-21, the inn at Brill 61.6,52.7: and open to each other: a wall on the corner's far half too)
        if gap and gap > 0 and abs(tx - ty) < W.CORNER and max(tx, ty) < len then
            local a, b = G.Toward(M, spot, dx, 0), G.Toward(M, spot, 0, dy)
            local slant = G.Toward(M, spot, dx, dy)
            if not (a and b and slant) or Sheer(M, spot, a) or Sheer(M, spot, b) then return nil end
            if W.FAR_CORNER and not (Far(M, a, 0, dy, slant) and Far(M, b, dx, 0, slant)) then return nil end
        end
        if abs(tx - ty) < 0.5 then
            to = G.Toward(M, spot, dx, dy)
            if to then
                gx, gy, tx, ty = gx + dx, gy + dy, tx + ex, ty + ey
            end
        end
        if not to then
            if tx <= ty then
                to = G.Toward(M, spot, dx, 0)
                gx, tx = gx + dx, tx + ex
            else
                to = G.Toward(M, spot, 0, dy)
                gy, ty = gy + dy, ty + ey
            end
        end
        if not to then return nil end
        if trail then trail[#trail + 1] = to
        elseif IsShut(M, to) or StepShut(Steps(M, spot), to) then return nil end
        -- (2026-12-22, Bethor in the Undercity: the way went round by the gentle steps, the straight line cut back over
        -- the edge and he was under the stair) a stair step beside a level floor costs the line what it costs the search
        if W.BESIDE_OUT and not trail and StairBeside(M, spot, to) then cost = cost + W.BESIDE end
        spot = to
        local k = G.Kind(M, spot)
        if k == 4 and kind ~= 4 then cost, under = cost + W.ENTER, under + 1 end
        kind = k
        -- (not right at the ends: you may start or end against a wall; `here`: the start counts too)
        if gap and gap > 0 then
            local m = (t + min(tx, ty, len)) / 2
            if (here or m > cs) and len - m > cs and not Room(m) then return nil end
        end
    end
end

-- ------------------------------------------------------------------ who stands there
-- the flight master of the travel table nearest to the goal
local function FlightMaster(goal)
    local T = ns.Travel
    local c, wx, wy = ns.Geo.World(goal.map, goal.x, goal.y)
    local best, bd
    for id, f in pairs(c and T and T.FP or {}) do
        if f[1] == goal.map then
            local c2, x, y = ns.Geo.World(f[1], f[2] / 100, f[3] / 100)
            local d = c2 == c and (x - wx) ^ 2 + (y - wy) ^ 2
            if d and d <= W.PIN_YD ^ 2 and (not bd or d < bd) then best, bd = id, d end
        end
    end
    return best
end

-- The pins to ask the map for, the surest first. Most steps don't name their person: the addon's own tables do (the
-- quest's giver and taker, the trainer picked live, the innkeeper, the flight master, the dock of a ride). Worked out
-- here and never written on the goal: other parts of the addon act on a step's own npc (target buttons, the 3D view,
-- the trainer pick). An objective names only what it names itself. -> list, how many of them the goal says itself
function W.Who(goal)
    local out, n = {}, 0
    local function Add(id)
        if id then n = n + 1 out[n] = id end
    end
    local function Npc(id)
        id = tonumber(id)
        if id and id > 0 then Add("npc:" .. id) end
    end
    Add(goal.pin)
    if goal.npc then Add("npc:" .. tostring(goal.npc)) end
    local said, kind = n, goal.type
    Npc(goal.trainer)   -- (Trainers.lua's stand-in)
    if not goal.npc and not goal.trainer then
        if kind == "accept" or kind == "turnin" then
            local g = ns.QuestGivers and ns.QuestGivers[tonumber(goal.quest) or 0]
            if type(g) == "table" then Npc(g[kind == "accept" and 1 or 2]) end   -- (below 0: a thing, nobody)
        elseif kind == "train" then
            local e = ns.Trainers and ns.Trainers.For and ns.Trainers.For(goal)
            if e then Npc(e.id) end
        elseif kind == "sethearth" or kind == "getfp" then
            local id = ns.ServiceNpcs and goal.id and ns.ServiceNpcs[goal.id]
            if type(id) == "number" then Npc(id) end
        end
    end
    if kind == "fly" or kind == "getfp" then   -- (a fly step's own node is where you fly to)
        local node = FlightMaster(goal)
        if node then Add("fp:" .. node) end
    elseif kind == "ride" then
        local SR = ns.SmartRoute
        Add(SR and SR.RidePin and SR.RidePin(goal))
    end
    return out, said
end

-- ------------------------------------------------------------------ the goal's floor
-- Inside a building: its ground floor. Else the land.
local function Guess(M, goal, out)
    local G = ns.Ground
    local gx, gy = G.Near(M, out.wx, out.wy, 4)
    if not gx then return out end
    local n, best = G.Count(M, gx, gy), G.Main(M, gx, gy)
    out.how = "land"
    local SR = ns.SmartRoute
    local id = SR and (type(goal.room) == "string" and SR.rooms[goal.room] and goal.room
        or SR.RoomAt(goal.map, goal.x, goal.y, nil))
    local room = id and SR.rooms[id]
    -- (2026-12-20, the user at Undead step 54: "pointed me to the outside of a house") an NPC standing close to
    -- the inside of a wall (Arren, 1-2 yd in) has the land outside as its nearest cell: the goal went outside the house.
    -- Inside a building, the nearest cell with a roofed surface (within 2 cells, ~16 yd) is the goal's cell instead
    if room and room.indoor then
        local function Roofed(cx, cy)
            for l = 0, G.Count(M, cx, cy) - 1 do
                if G.Kind(M, G.Spot(M, cx, cy, l)) == G.ROOF then return true end
            end
            return false
        end
        if not Roofed(gx, gy) then
            local cx, cy = G.Cell(M, out.wx, out.wy)
            local bd, bx, by
            for x = cx - 2, cx + 2 do
                for y = cy - 2, cy + 2 do
                    if Roofed(x, y) then
                        local mx, my = M.x0 + (x + 0.5) * M.cs, M.y0 + (y + 0.5) * M.cs
                        local d = (mx - out.wx) ^ 2 + (my - out.wy) ^ 2
                        if not bd or d < bd then bd, bx, by = d, x, y end
                    end
                end
            end
            if bx then gx, gy = bx, by; n, best = G.Count(M, gx, gy), G.Main(M, gx, gy) end
        end
    end
    if n > 1 and room and room.indoor and G.Kind(M, G.Spot(M, gx, gy, best)) ~= G.ROOF then
        -- the first roofed surface over the land, else the one under it
        local over, under
        for l = 0, n - 1 do
            if G.Kind(M, G.Spot(M, gx, gy, l)) == G.ROOF then
                if l > best then over = over or l else under = l end
            end
        end
        if over or under then best, out.how = over or under, "room" end
    end
    for l = 0, n - 1 do out.spots[G.Spot(M, gx, gy, l)] = l == best and 0 or W.OTHER end
    return out
end
-- A pin of the map wins (it knows the person's surface), else the guess. A pin the goal didn't name itself brings the
-- guess along (.guess): when no way to its floor is found, the arrow leads where it would without it.
-- the mobs a kill step is about, as a set, or nil (a hunt's camp brings those of its whole step: .own, Spots.lua)
local function Own(goal)
    if goal.own or goal.mobs then return goal.own or goal.mobs end
    local ids = ns.Spots and ns.Spots.Ids and ns.Spots.Ids(goal)
    if not ids then return nil end
    local own = {}
    for _, id in ipairs(ids) do own[id] = true end
    return own
end
local function GoalAt(M, goal)
    local G = ns.Ground
    local c, wx, wy = ns.Geo.World(goal.map, goal.x, goal.y)
    if c ~= M.cont then return nil end
    local who, said = W.Who(goal)
    local far
    for i, id in ipairs(who) do
        local pin = G.Pin(M, id)
        if pin then
            local mx, my = G.Mid(M, pin)
            -- (a person can have more places than one: a pin somewhere else says nothing about this one)
            if (mx - wx) ^ 2 + (my - wy) ^ 2 <= W.PIN_YD ^ 2 then
                return { wx = wx, wy = wy, spots = { [pin] = 0 }, how = "pin",
                    skipped = far, guess = (i > said or goal.spots) and Guess(   -- (a hunt's camp: its floor is only our data too)
                        M, goal, { wx = wx, wy = wy, spots = {} }) or nil }
            end
            far = true   -- (a mark for the tests: the map has a surer pin, but somewhere else)
        end
    end
    return Guess(M, goal, { wx = wx, wy = wy, spots = {} })
end
function W.Goal(M, goal)
    local g = GoalAt(M, goal)
    if g then
        g.own = Own(goal)
        g.pad = goal.own and (goal.mob or 0) > 0 and W.DANGER_PAD_HUNT or W.DANGER_PAD
    end
    return g
end

-- ------------------------------------------------------------------ the search
local function Push(hf, hs, n, f, spot)
    n = n + 1
    local i = n
    while i > 1 do
        local p = floor(i / 2)
        if hf[p] <= f then break end
        hf[i], hs[i] = hf[p], hs[p]
        i = p
    end
    hf[i], hs[i] = f, spot
    return n
end
local function Pop(hf, hs, n)
    local spot = hs[1]
    local lf, ls = hf[n], hs[n]
    hf[n], hs[n] = nil, nil
    n = n - 1
    if n > 0 then
        local i = 1
        while true do
            local c = 2 * i
            if c > n then break end
            if c < n and hf[c + 1] < hf[c] then c = c + 1 end
            if hf[c] >= lf then break end
            hf[i], hs[i] = hf[c], hs[c]
            i = c
        end
        hf[i], hs[i] = lf, ls
    end
    return spot, n
end

-- the two straight ways beside each slanted one
local SIDE1 = { [3] = 1, [4] = 5, [7] = 5, [8] = 1 }
local SIDE2 = { [3] = 2, [4] = 2, [7] = 6, [8] = 6 }
local DIAG = 2 ^ 0.5

local function Pause(job)
    if Ms() >= job.till then coroutine.yield() end
end

local function Search(job, list, dead)
    local G, M, goal = ns.Ground, job.D, job.goal
    local cs, spots = M.cs, goal.spots
    dz.goalX, dz.goalY = goal.wx, goal.wy
    W.DangerFor(M)
    -- (2026-12-21: the mobs the step sends you to kill are no danger to go round)
    if dz.own ~= goal.own or dz.pad ~= goal.pad then dz.own, dz.pad, dz.memo, dz.n = goal.own, goal.pad, {}, 0 end
    dz.free = dz.cur and W.HostilesAt(M.cont, goal.wx, goal.wy, 0, goal.own) > 0
    local tgx, tgy = G.Split(M, (next(spots)))
    -- dead: surfaces an earlier search of this job went through without coming to the goal (none of them leads there)
    local g, from, how, closed = {}, {}, {}, dead or {}
    local hf, hs, n = {}, {}, 0
    local lean, GY = W.PULL * cs, M.GY
    local function H(spot)
        local c = floor(spot / 4)
        local dx, dy = abs(floor(c / GY) - tgx), abs(c % GY - tgy)
        return dx > dy and dx + (DIAG - 1) * dy or dy + (DIAG - 1) * dx
    end
    for i, spot in ipairs(list) do
        g[spot] = i == 1 and 0 or list.far and list.far[i] and W.GUESS_FAR or (i - 1) * W.GUESS
        n = Push(hf, hs, n, g[spot] + H(spot) * lean, spot)
    end
    local best, bestH, looked = list[1], huge, 0
    -- a floor that only the addon's tables know: the way to the guessed floor is noted in passing
    -- (all the searches of this job together stay within the limit of one, also without such a floor; 2026-12-18: a
    -- second search from the less likely floors cost twice the limit where nobody can walk to the goal)
    local guess, other, otherAt = goal.guess and goal.guess.spots, nil, huge
    local most = W.MAX - (job.looked or 0)
    local ways, has = {}, {}
    local found
    while n > 0 do
        local spot
        spot, n = Pop(hf, hs, n)
        if spot < 0 then found = -spot break end   -- (a goal surface, its extra paid)
        if not closed[spot] then
            closed[spot] = true
            looked = looked + 1
            if looked % W.READ == 0 then Pause(job) end
            local here, h = g[spot], H(spot)
            if h < bestH then best, bestH = spot, h end
            local extra = spots[spot]
            if extra then n = Push(hf, hs, n, here + extra, -spot) end
            local second = guess and guess[spot]
            if second and here + second < otherAt then other, otherAt = spot, here + second end
            if looked > most then job.cap = true break end
            local count = G.Ways(M, spot, ways)
            for d = 1, 8 do has[d] = nil end
            local open = 0
            for i = 1, count do
                local d = ways[-i]
                if d <= 8 then has[d], open = ways[i], open + 1 end
            end
            local kind = G.Kind(M, spot)
            local edge = 1 + (8 - open) * W.EDGE
            local steps = Steps(M, spot)
            for i = 1, count do
                local to, d = ways[i], ways[-i]
                if not closed[to] then
                    local k = G.Kind(M, to)
                    local drop = d > 8
                    if drop then d = d - 8 end
                    local slant, far = SIDE1[d], nil
                    local cost = cs * (slant and DIAG or 1) * (Factor(kind) + Factor(k)) / 2 * edge * Danger(M, to)
                    if k == 4 and kind ~= 4 then cost = cost + W.ENTER end
                    if drop then cost = cost + W.DROP
                    elseif slant then
                        local a, b = has[slant], has[SIDE2[d]]
                        if k == 4 or kind == 4 then
                            local up = G.Rise(M, spot, to)
                            -- (or past a corner that is one: Sheer above)
                            if up and abs(up) >= W.STAIR_DZ or Sheer(M, spot, a) or Sheer(M, spot, b) then
                                cost = cost + W.STAIR_CUT
                            end
                        end
                        if not (a and b) then cost = cost + ((a or b) and W.CUT or W.CUT2) else far = a end
                    end
                    if not drop and (k == 4 or kind == 4 or W.BESIDE_OUT) and Beside(M, spot, to, G.DX[d], G.DY[d]) then cost = cost + W.BESIDE end
                    if IsShut(M, to) or StepShut(steps, to) then cost = cost + ShutCost(M, spot, to, floor(to / 4)) end
                    local total = here + cost
                    -- (2026-12-21, Brill 61.5,52.9: the wall on the far half of the corner: squeezed past for nothing, the
                    -- same yards one square further out had room) looked at only for a step that would be taken
                    if far and W.FAR_CORNER and (not g[to] or total < g[to]) then
                        local dx, dy = G.DX[d], G.DY[d]
                        local x, y = G.Split(M, far)
                        local x0, y0 = G.Split(M, spot)
                        local other = has[SIDE2[d]]
                        local a = Far(M, far, dx - (x - x0), dy - (y - y0), to)
                        local x2, y2 = G.Split(M, other)
                        local b = Far(M, other, dx - (x2 - x0), dy - (y2 - y0), to)
                        -- (2026-12-21, Brill 60.8,51.0: a porch's corner; one square out from under it and back in again
                        -- cost ENTER, more than the squeeze) under a roof a little dearer than that
                        if not (a and b) then
                            total = total + ((a or b) and (k == 4 and kind == 4 and W.CUT_ROOF or W.CUT) or W.CUT2)
                        end
                    end
                    if not g[to] or total < g[to] then
                        g[to], from[to], how[to] = total, spot, drop or nil
                        n = Push(hf, hs, n, total + H(to) * lean, to)
                    end
                end
            end
        end
    end
    job.looked = (job.looked or 0) + looked
    job.seen = closed
    job.partial = not found
    local at = found or best
    job.bestH = 0
    if not found then
        local mx, my = G.Mid(M, best)
        job.bestH = sqrt((mx - goal.wx) ^ 2 + (my - goal.wy) ^ 2)
    end
    local function Back(to)
        local path, back = {}, {}
        while to do
            back[#back + 1] = to
            to = from[to]
        end
        for i = #back, 1, -1 do
            local spot = back[i]
            path[#path + 1] = { spot = spot, drop = how[spot] }
        end
        return path
    end
    return Back(at), job.partial and other and Back(other) or nil
end

-- (2026-12-22, Jarven in the cellar of Kharanos, dm-acc-308) a slanted step up or down a stair, and a square beside its
-- corner isn't on the stair (level, or back the other way): the straight line to him clipped that square, and you were on
-- the upper floor again. So the arrow goes to the corner itself first: from anywhere in the square the line to its corner
-- stays inside it, and from the corner on the line stays inside the next one.
local function OffStair(M, spot, to, dx, dy)
    local G = ns.Ground
    if G.Kind(M, spot) ~= G.ROOF or G.Kind(M, to) ~= G.ROOF then return false end
    local up = G.Rise(M, spot, to)
    if not up or abs(up) < W.BESIDE_DZ then return false end
    for k = 1, 2 do
        local s = G.Toward(M, spot, k == 1 and dx or 0, k == 2 and dy or 0)
        local rise = s and G.Rise(M, spot, s)
        if rise and (up > 0 and rise or -rise) < 1 then return true end
    end
    return false
end
W.FAR_CORNER = true   -- (Straighten: a slanted step looks at both halves of the corner)
-- the cells of the way -> a few bends with straight stretches between them
local function Straighten(job, path)
    local G, M, goal = ns.Ground, job.D, job.goal
    local n = #path
    for _, p in ipairs(path) do
        p.wx, p.wy = G.Mid(M, p.spot)
        p.kind = G.Kind(M, p.spot)
    end
    local function InCell(p, wx, wy)
        local gx, gy = G.Cell(M, wx, wy)
        local sx, sy = G.Split(M, p.spot)
        return gx == sx and gy == sy
    end
    if n > 1 and InCell(path[n], goal.wx, goal.wy) then path[n].wx, path[n].wy = goal.wx, goal.wy end
    -- what the way itself costs up to each cell
    path[1].c = 0
    for i = 2, n do
        local a, b = path[i - 1], path[i]
        local d = sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2)
        b.c = a.c + d * (Factor(a.kind) + Factor(b.kind)) / 2 * Danger(M, b.spot) + (b.kind == 4 and a.kind ~= 4 and W.ENTER or 0)
            + (W.BESIDE_OUT and not b.drop and StairBeside(M, a.spot, b.spot) and W.BESIDE or 0)
    end
    -- a slanted step past a shut corner goes exactly from middle to middle: both its ends stay bends
    -- (2026-12-21, Brill 60.8,51.0 and 61.6,52.8: the wall was on the far half of the corner - you could step beside the
    -- way, but not on from there: the bend was left 2-3 yd early, into that wall, and the arrow swung back and forth)
    local function Round(spot, dx, dy, to)
        local a, b = G.Toward(M, spot, dx, 0), G.Toward(M, spot, 0, dy)
        return a and b and (not W.FAR_CORNER or Far(M, a, 0, dy, to) and Far(M, b, dx, 0, to)) and true or false
    end
    for i = 1, n - 1 do
        local x, y = G.Split(M, path[i].spot)
        local x2, y2 = G.Split(M, path[i + 1].spot)
        if x ~= x2 and y ~= y2 and not path[i + 1].drop and not Round(path[i].spot, x2 - x, y2 - y, path[i + 1].spot) then
            path[i].tight, path[i + 1].tight, path[i].cut = true, true, true
        elseif x ~= x2 and y ~= y2 and not path[i + 1].drop and OffStair(M, path[i].spot, path[i + 1].spot, x2 - x, y2 - y) then
            -- (just past the corner: who stands on the point is in the next square. 0.1 yd before it, ticket 5dde: they
            -- stopped on the point and the arrow never went on)
            local mx, my = G.Mid(M, path[i].spot)
            local r = M.cs / 2 + 0.1
            path[i].turn = { wx = mx + (x2 - x) * r, wy = my + (y2 - y) * r, spot = path[i + 1].spot, kind = path[i + 1].kind, tight = true, turn = true }
        end
    end
    -- where you really stand: straight to the second cell's middle when that is open from here, else first to the
    -- middle of your own cell
    local start
    if n > 1 and InCell(path[1], job.wx, job.wy) then
        if path[1].turn or not path[1].cut and not path[2].drop
            and W.Line(M, path[1].spot, job.wx, job.wy, path[2].wx, path[2].wy) == path[2].spot then
            path[1].wx, path[1].wy = job.wx, job.wy
        else
            start = { wx = job.wx, wy = job.wy, spot = path[1].spot, kind = path[1].kind }
        end
    end
    local function Ok(a, j, gap)
        local p, q = path[a], path[j]
        if (p.wx - q.wx) ^ 2 + (p.wy - q.wy) ^ 2 > W.LONG ^ 2 then return false end
        Pause(job)
        local spot, cost = W.Line(M, p.spot, p.wx, p.wy, q.wx, q.wy, gap)
        return spot == q.spot and cost <= q.c - p.c + 1
    end
    -- the farthest cell up to `top` that cell a can walk straight to
    local function Reach(a, top, gap)
        local good, step = a + 1, 1
        while good < top do
            local j = min(top, a + 1 + step)
            if not Ok(a, j, gap) then
                local lo, hi = good, j
                while hi - lo > 1 do
                    local mid = floor((lo + hi) / 2)
                    if Ok(a, mid, gap) then lo = mid else hi = mid end
                end
                return lo
            end
            good, step = j, step * 2
        end
        return good
    end
    -- (B26, arrow builder 2026-12-19) a step in a house between the land and a floor above it (a stair's foot) stays a
    -- bend at both ends, like a drop: a straight line past it cuts the stair's corner (down: stays on the upper floor;
    -- up, lch-ti-1339: steps off the landing onto the floor below)
    for i = 2, n do
        local a, b = path[i - 1], path[i]
        if a.kind == G.ROOF and b.kind == G.ROOF then
            local x, y, l = G.Split(M, b.spot)
            local x0, y0, l0 = G.Split(M, a.spot)
            b.floor = (l == G.Main(M, x, y)) ~= (l0 == G.Main(M, x0, y0)) or nil
        end
    end
    -- (2026-12-21, the cellar stair of the Brill inn) a stair: one step of STAIR_DZ yards or more. Its square is the
    -- higher one of the two. You go in from the square before, through its middle, and only then on: aimed past it to the
    -- zealot, the arrow pointed through the wall beside the stair (points: .stair = that square, .stairTop = the one before
    -- it on the way down; Lead leaves both only near their middle)
    for i = 2, n do
        local a, b = path[i - 1], path[i]
        local up = (a.kind == G.ROOF or b.kind == G.ROOF) and not b.drop and G.Rise(M, a.spot, b.spot)
        if up and abs(up) >= W.STAIR_DZ then
            local s = up > 0 and i or i - 1
            path[s].stair, path[s].floor = true, true
            b.climb = up > 0 and 1 or -1   -- (the leg that ends here goes up / down a stair: Lead's "Upstairs" / "Downstairs")
            if path[s + 1] then path[s + 1].floor = true end
            if s == i - 1 and s > 1 and not path[s - 1].stair and not path[s].drop then path[s - 1].stairTop = true end
        end
    end
    -- (you stand in that square before it, off its middle: first to the middle)
    if not start and n > 1 and path[1].stairTop and InCell(path[1], job.wx, job.wy) then
        local mx, my = G.Mid(M, path[1].spot)
        if (mx - job.wx) ^ 2 + (my - job.wy) ^ 2 > 3 ^ 2 then
            path[1].wx, path[1].wy = mx, my
            start = { wx = job.wx, wy = job.wy, spot = path[1].spot, kind = path[1].kind }
        end
    end
    local out, a = { path[1] }, 1
    if start then out = { start, path[1] } end
    while a < n do
        local top = n
        for i = a + 1, n do
            if path[i].drop or path[i].floor then top = i - 1 break end
            if path[i - 1].cut or path[i - 1].turn then top = i == a + 1 and i or i - 1 break end
        end
        local to = a + 1
        if top > a + 1 then
            to = Reach(a, top, W.GAP)
            -- (a narrow place: only on through the middles of the cells, straight along the rows of cells)
            if to == a + 1 and a > 1 then
                local x, y = path[to].wx - path[a].wx, path[to].wy - path[a].wy
                while to < top and (abs(x) < 0.1 or abs(y) < 0.1) and abs(path[to + 1].wx - path[to].wx - x) < 0.1 and abs(path[to + 1].wy - path[to].wy - y) < 0.1
                    and path[to + 1].kind == path[to].kind do to = to + 1 end
            end
        end
        if path[a].turn then out[#out + 1] = path[a].turn end
        out[#out + 1] = path[to]
        a = to
    end
    local yards = 0
    for i = 2, #out do yards = yards + sqrt((out[i].wx - out[i - 1].wx) ^ 2 + (out[i].wy - out[i - 1].wy) ^ 2) end
    job.yards, job.cost, job.points = yards, path[n].c, out
    job.at = {}
    for _, p in ipairs(path) do job.at[floor(p.spot / 4)] = p.spot end
end

function W.Start(M, wx, wy, list, goal)
    local job = { D = M, wx = wx, wy = wy, goal = goal, done = false, till = 0 }
    if #list == 0 or not next(goal.spots) then
        job.done, job.partial, job.points, job.yards, job.cost, job.at = true, true, {}, 0, 0, {}
        job.bestH = sqrt((wx - goal.wx) ^ 2 + (wy - goal.wy) ^ 2)
        return job
    end
    -- the floors you may well be on first; one that is hardly yours only when those have no way at all (a price
    -- for it isn't enough: a long way round from your own floor lost against a short one through your wall)
    local starts, all = {}, { far = list.far }
    for i, spot in ipairs(list) do
        all[i] = spot
        if not (list.far and list.far[i]) then starts[#starts + 1] = spot end
    end
    job.co = coroutine.create(function()
        local path, second = Search(job, starts)
        if job.partial and not job.cap and #starts < #all then
            local h = job.bestH
            -- (the first search went through all it could reach and never came to the goal: the second one only looks
            -- at what is new, from the less likely floors)
            local other, third = Search(job, all, job.seen)
            if not job.partial then path = other else job.bestH, second = h, second or third end
        end
        job.seen = nil   -- (the job is kept with the way it gave: not the surfaces it looked at)
        if job.partial and second then
            -- no way found to the floor of somebody the goal didn't name: as if we didn't know them, and for this goal
            -- from now on (looking for that floor again would cost a whole search each time)
            goal.gaveUp = job.cap and "cap" or "none"   -- (a mark for the tests: cut off, or there is no way)
            goal.spots, goal.how, goal.guess = goal.guess.spots, goal.guess.how, nil
            path, job.partial, job.bestH, job.cap = second, false, 0, nil
        end
        Straighten(job, path)
        job.done = true
    end)
    return job
end

function W.Work(job, ms)
    if job.done or job.stopped then return job.done end
    job.till = Ms() + ms
    local ok, err = coroutine.resume(job.co)
    if not ok then
        -- (never half a way: it counts as none found, the arrow points straight; the error goes to the error list)
        job.done, job.partial, job.failed, job.points, job.yards, job.cost, job.at = true, true, tostring(err), {}, 0, 0, {}
        job.bestH, job.cap, job.seen = huge, true, nil
        if ns.Errors and ns.Errors.Call then ns.Errors.Call("smartarrow", error, err, 0) end
    end
    return job.done
end

function W.Run(job)
    local function Slice()
        if job.done or job.stopped then return end
        if not W.Work(job, W.SLICE) then ns.Compat.After(0, Slice) end
    end
    ns.Compat.After(0, Slice)
end

function W.Stop(job) job.stopped = true end
