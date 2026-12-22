-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The leader of the new arrow (2026-12-15; written from our own design notes). Others say WHERE you go (the step, a camp, a ride, your body); Walk.lua makes the one way there; only
-- this file moves the arrow, and only for a reason it writes down: a bend reached, a new goal, off the way, a clearly
-- better way, stuck, the floor now certain. Until a new way is ready the old one leads on.
--   ns.Lead.Aim(t, map, x, y) -> point, info     as SmartRoute.Aim; false = not for this arrow (the old one takes it)
--   ns.Lead.On()   .state() = the way being led, or nil   .log = { { at, why, what } ... } the last reasons
local _, ns = ...
local L = {
    USE = true,         -- the new arrow leads (2026-12-19: always; the old arrow is gone. Tests may set .force)
    -- every number a player could feel, in one place
    BEND = 25,          -- yards to a bend: the arrow may go on to the next one
    BEND_IN = 8,        -- ... under a roof or at a doorway
    BEND_AT = 1.5,      -- ... always, also where the next stretch isn't open from here
    BEND_TIGHT = 0.8,   -- ... where the way squeezes past a corner
    BEND_BY = 3,        -- ... or this near, when you are already walking on past it
    CALM_YD = 4,        -- a short cut may cost this much more for the enemies near it than the way itself (yards)
    AHEAD_N = 4, AHEAD_YD = 100, AHEAD_SIDE = 15,   -- bends it may skip on open ground, how far, how far beside them
    OFF = 15, OFF_IN = 8, OFF_S = 1.5,   -- yards beside the way, for this long = off the way
    BLOCK_S = 1,        -- the straight line to the bend is shut for this long = off the way
    BLOCK_YD = 60,      -- ... looked at this far
    PLAN_S = 3,         -- at most one such new way per so many seconds
    PLAN_HELD = 2,      -- ... but held against something so long after a new way (not one for being held): the next one
    BY_THERE = 15, WAIT_S = 4,   -- this near the goal, so long: "there" waits while a stair could have taken you elsewhere
    BY_GOAL = 25,       -- this near a goal whose floor is known, only the likeliest floor under you counts
    SETTLE_YD = 3,      -- at the goal this near while the floor guess is open: the way from the next floor (B26)
    STAND_YD = 4, STAND_S = 5,   -- this near the person's spot for so long and no window opened: another floor (B23)
    HOUSE_YD = 40,      -- yards: a stair this near the goal is in the goal's own house (the strict stair rule)
    SAY_YD = 10,        -- this near the bend where a stair begins: "Upstairs" / "Downstairs"
    STAIR_AT = 2.5, STAIR_TOP = 3,   -- this near the middle of a stair's square / of the one before it: on to the next
    HOLD_AT = 1, HOLD_OFF = 8,   -- running this long without getting nearer to a stair bend: its strict rule rests so long
    QUIET_S = 60,       -- a quiet look for a better way this often ...
    SAVE_S = 30, SAVE_PART = 0.1, SAVE_SHORT = 300, -- ... taken if it saves this many seconds (a tenth under 5 min)
    HARDLY = 15,        -- doubt over the likeliest floor: this one is hardly it
    STUCK_S = 1, STUCK_PART = 0.35,    -- running, but this slow for this long = stuck
    WALL_S = 20, WALL_YD = 12, WALL_N = 4,   -- held so often within this time and this near: the steps beside are closed too
    ROUND_N = 6, ROUND_S = 90, ROUND_YD = 25, ROUND_FAR = 60,   -- so many missed bends in this time, all this near: the place is closed
    NEAR_OK = 20,       -- a way that ends this near the goal counts as a way
    RETRY = { 3, 6, 15, 30 },  -- seconds until it looks again when there is no way (also after each search to its limit)
    FIRST_MS = 40,      -- ms spent at once on a new goal, so the way is there in the same read (2026-12-18: 8 -> 40, the first jump)
    HOLD_S = 1,         -- a new goal: the arrow stays where it was this long while its way is being found
    LOG = 40,
    log = {}, force = nil,
}
ns.Lead = L

local sqrt, floor, max, min = math.sqrt, math.floor, math.max, math.min
local function Num(v) return type(v) == "number" end
local function Yd(ax, ay, bx, by) return sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) end
local function Now() return ns.Compat.Now and ns.Compat.Now() or 0 end
local function InCombat() return ns.Compat.InCombat and ns.Compat.InCombat() == true end

function L.On()
    if L.force ~= nil then return L.force end
    return true
end
function L.state()
    local s = ns.SmartRoute and ns.SmartRoute.state
    return s and s.lead and s or nil
end
local function Log(why, what)
    local l = L.log
    l[#l + 1] = { at = Now(), why = why, what = what }
    if #l > L.LOG then table.remove(l, 1) end
end

-- (who stands there belongs to it: another trainer at the same spot can be on another floor)
local function Key(t)
    local who = ns.Walk.Who(t)
    for i, id in ipairs(who) do who[i] = tostring(id) end
    return ("%s:%s:%s:%s"):format(tostring(t.map), tostring(t.x), tostring(t.y), table.concat(who, ","))
end

-- yards from (px, py) to the stretch a-b, and how far along it (0-1)
local function Side(px, py, ax, ay, bx, by)
    local vx, vy = bx - ax, by - ay
    local l2 = vx * vx + vy * vy
    local u = l2 > 0 and max(0, min(1, ((px - ax) * vx + (py - ay) * vy) / l2)) or 0
    return Yd(px, py, ax + u * vx, ay + u * vy), u
end

-- can you walk straight from where you stand to point p (on its floor)? far = look only this many yards
-- (2026-12-18) first = only from the floor you are most likely on
-- (2026-12-15: a surface that is hardly yours doesn't count: it has no wall where you are pressing one)
local function Open(me, p, gap, far, first)
    local bx, by = p.wx, p.wy
    local d = Yd(me.wx, me.wy, bx, by)
    local cut = far and d > far
    if cut then bx, by = me.wx + (bx - me.wx) * far / d, me.wy + (by - me.wy) * far / d end
    local doubt = ns.Footing.doubt
    local top = doubt[me.list[1]] or 0
    for i = 1, first and min(1, #me.list) or min(3, #me.list) do
        if (doubt[me.list[i]] or 0) - top >= L.HARDLY then break end   -- (the list is sorted, likeliest first)
        local to, _, under
        if i == 1 or not ns.Footing.back[me.list[i]] then
            to, _, under = ns.Walk.Line(me.M, me.list[i], me.ox or me.wx, me.oy or me.wy, bx, by, gap, true)
        end
        -- (B09, 2026-12-21: the way went round every house, but a bend beside one was left early for a line straight
        -- through it, Deathknell 34.4,64.0) out in the open and on to a point in the open: never in under a roof
        if to and gap and gap > 0 and p.kind ~= 4 and (under or 0) > 0 then to = nil end
        if to and (cut or not p.spot or to == p.spot) then return true end
    end
    return false
end

-- (2026-12-21, B18) straight to bend k instead of along the way (from bend i on): no closer to enemies than the way goes
local function Calm(me, r, i, k)
    local On = ns.Walk.DangerOn
    local cut = On(me.M, me.wx, me.wy, r[k].wx, r[k].wy)
    if cut <= L.CALM_YD then return true end
    local way = On(me.M, me.wx, me.wy, r[i].wx, r[i].wy)
    for j = i + 1, k do way = way + On(me.M, r[j - 1].wx, r[j - 1].wy, r[j].wx, r[j].wy) end
    return cut <= way + L.CALM_YD
end

-- ------------------------------------------------------------------ the way
-- (a surface on the land layer of its cell, not a floor above or below it)
local function Land(M, spot)
    local G = ns.Ground
    local x, y, l = G.Split(M, spot)
    return l == G.Main(M, x, y)
end
local function Go(st, me, why)
    if st.job then ns.Walk.Stop(st.job) end
    -- (2026-12-21) near a person whose floor is known and yours only guessed: first as if you were on theirs
    if not st.settle and st.goal.how == "pin" and Yd(me.wx, me.wy, st.goal.wx, st.goal.wy) <= L.BY_GOAL then
        ns.Footing.Prefer((next(st.goal.spots)))
    end
    local from, doubt = { far = {} }, ns.Footing.doubt
    -- (right over or under the goal a way from a less likely floor is always the shortest: it would end where you stand)
    local by = st.goal.how == "pin" and Yd(me.wx, me.wy, st.goal.wx, st.goal.wy) <= L.BY_GOAL
    -- (B26, 2026-12-19: at the goal while the floor is open: the way from the next floor, the one that would still be
    -- wrong here. If you are on it, it takes you to the right one; if not, the first step on it shows the floor)
    -- (B23: the floor the way you came along started from, not simply the second: the list may have changed since)
    local list = me.list
    if st.settle and list[2] then
        -- (the same floor in the cell you are in now: the same layer, land or not; the way's start was in another cell)
        local G, M = ns.Ground, me.M
        local _, _, sl = G.Split(M, st.fromTop or me.list[1])
        local sland = Land(M, st.fromTop or me.list[1])
        list = {}
        for i = 1, #me.list do
            local _, _, l = G.Split(M, me.list[i])
            if l ~= sl or Land(M, me.list[i]) ~= sland then list[#list + 1] = me.list[i] end
        end
        if not list[1] then list = me.list end
    end
    for i, spot in ipairs(list) do
        from[i], from.far[i] = spot, i > 1 and (by or ns.Footing.back[spot]) or (doubt[spot] or 0) - (doubt[list[1]] or 0) >= L.HARDLY
    end
    st.job, st.want, st.planAt = ns.Walk.Start(me.M, me.wx, me.wy, from, st.goal), why, Now()
    st.jobSure = me.sure
    if not st.route then ns.Walk.Work(st.job, L.FIRST_MS) end
    if not st.job.done then ns.Walk.Run(st.job) end
end

local function Left(st, me)
    local r = st.route
    local p = r[st.i]
    local yd = Yd(me.wx, me.wy, p.wx, p.wy)
    for k = st.i + 1, #r do yd = yd + Yd(r[k - 1].wx, r[k - 1].wy, r[k].wx, r[k].wy) end
    return yd
end

-- (B26, 2026-12-19) a bend where the way steps between the land and a floor above it (a stair's top or foot), or one
-- on the other of the two from the floor you are most likely on: the step is only at that bend, so it is left only
-- once you stand in its square. Left early, the straight line on stays on the floor you are on (over the goal).
local function Strict(me, r, k)
    local p, q, o = r[k], r[k + 1], r[k - 1]
    if not p.spot or (L.loose and Now() < L.loose) then return false end
    local G, M = ns.Ground, me.M
    -- (2026-12-21: only a stair of the house the goal is in. On a long way past any house the rule held you at a wall
    -- beside the bend's square: 12 hunt walks, Menethil 0 of 10 places reached, 9 with the rule off there)
    local last = r[#r]
    if last.kind ~= G.ROOF or Yd(p.wx, p.wy, last.wx, last.wy) > L.HOUSE_YD then return false end
    -- (only a stair inside a house: both floors under a roof; a door from the land into a house isn't one)
    if G.Kind(M, p.spot) ~= G.ROOF then return false end
    -- (only on the way down, from a floor above onto the land: going up a stair the old bends lead well, bar-acc-867)
    local land = Land(M, p.spot)
    if not land and q and q.spot and G.Kind(M, q.spot) == G.ROOF and Land(M, q.spot) then return true end
    if not land then return false end
    -- (the foot: the bend before it is on the floor above, B23 settle way; or you are most likely up there)
    if o and o.spot and G.Kind(M, o.spot) == G.ROOF and not Land(M, o.spot) then return true end
    local top = me.list[1]
    return top ~= nil and G.Kind(M, top) == G.ROOF and not Land(M, top)
end
-- (2026-12-21, 12 hunt walks pressed into walls, Menethil 0 of 10 places: a wall can keep you just beside a stair bend's
-- square, and the strict rule never let go of it) running, but no nearer to the bend for HOLD_AT s: held. The strict
-- rule rests HOLD_OFF s then. Kept here and not on the way: a hunt's new target begins a new way every few seconds.
local function Held(p, d)
    local h, now = L.hold, Now()
    if not h or h.spot ~= p.spot or h.turn ~= p.turn or now - h.seen > 2 or now < h.seen then
        L.hold = { spot = p.spot, turn = p.turn, best = d, at = now, seen = now }
        return false
    end
    h.seen = now
    local cur
    if ns.Compat.RunSpeed then cur = select(2, ns.Compat.RunSpeed()) end
    if d < h.best - 0.3 then h.best, h.at = d, now
    elseif not (Num(cur) and cur > 0) then h.at = now
    elseif now - h.at >= L.HOLD_AT then
        L.loose, L.hold = now + L.HOLD_OFF, nil
        return true
    end
    return false
end
-- (2026-12-22, Undercity 63.6,34.7) standing still: nobody walks past a corner he stands on
local function Standing()
    local cur
    if ns.Compat.RunSpeed then cur = select(2, ns.Compat.RunSpeed()) end
    return Num(cur) and cur == 0
end
local function InSquare(me, p)
    local G = ns.Ground
    local gx, gy = G.Cell(me.M, me.wx, me.wy)
    local sx, sy = G.Split(me.M, p.spot)
    return gx == sx and gy == sy
end

-- from bend st.i on: the farthest one that is open from here over easy ground
local function LookAhead(st, me)
    local r, best = st.route, st.i
    local p = r[best]
    if p.kind == 4 or me.roof or p.drop or p.tight or p.stair or p.stairTop or Strict(me, r, best) then return end
    local yd = Yd(me.wx, me.wy, p.wx, p.wy)
    for k = st.i + 1, min(#r, st.i + L.AHEAD_N) do
        local a, b = r[k - 1], r[k]
        yd = yd + Yd(a.wx, a.wy, b.wx, b.wy)
        if yd > L.AHEAD_YD or b.drop or b.tight or b.kind == 4 or b.kind == 3 or b.stair or b.stairTop or Strict(me, r, k) then break end
        local beside = 0
        for j = st.i, k - 1 do beside = max(beside, (Side(r[j].wx, r[j].wy, me.wx, me.wy, b.wx, b.wy))) end
        if beside > L.AHEAD_SIDE or not Open(me, b, ns.Walk.GAP) or not Calm(me, r, st.i, k) then break end
        best = k
    end
    st.i = best
end

local function Aimed(st, me)
    st.ox, st.oy = me.wx, me.wy   -- (the line you were sent along starts here)
    st.from = not me.lost and me.list[1] or nil
    st.been = {}   -- the cells you were in since then
    st.offAt, st.shutAt = nil, nil
end

-- The map knows the goal's floor, and most likely you are on another one, or no way ends on it: not "You're there".
-- (all: also when another floor is only about as likely)
local function OtherFloor(st, all)
    local F, r = ns.Footing, st.route
    local last = r and r[#r]
    -- (B26, 2026-12-19: a guess begun afresh under a roof isn't known yet: never "there" until a step tells the floor)
    -- (only for the hush, L.OtherFloor: as a reason to plan again near the goal it turned the arrow round at doors, getout)
    if all and F.open and F.list[2] then return true end
    if not (st.goal and st.goal.how == "pin") then
        -- (a place goal: only when the floor guess is settled and the way ends on another floor than yours)
        return (F.Settled() and last and last.spot and F.M and F.list[1] and not F.Beside(F.M, F.list[1], last.spot)) and true or false
    end
    if not (last and last.spot and F.M and F.list[1]) then return true end
    for i, spot in ipairs(F.list) do
        if i > 1 and (not all or F.doubt[spot] - F.doubt[F.list[1]] >= L.HARDLY) then break end
        if not F.Beside(F.M, spot, last.spot) then
            local soft = i > 1
            -- (2026-12-22, Gretchen upstairs in the Brill inn: "You're there" 7 yd under her once the wait was over) the wait
            -- ends only for a doorstep; never while a floor a stair away may be yours
            local rise = soft and ns.Ground.Rise(F.M, spot, last.spot)
            if not soft or rise and math.abs(rise) >= F.BIG or not st.byAt or Now() - st.byAt < L.WAIT_S then return true end
        end
    end
    return false
end
function L.OtherFloor(t)
    local st = L.state()
    return st ~= nil and t ~= nil and st.key == Key(t) and OtherFloor(st, true)
end

local function Take(st, me, job, why)
    local SR, t = ns.SmartRoute, st.target
    local old = st.route and st.route[st.i]
    local r = {}
    local far = job.partial and job.bestH > L.NEAR_OK
    -- (no way to a corpse: your own trail back, Engine\LeadGhost.lua)
    local trail = far and ns.LeadGhost and ns.LeadGhost.Trail(t, me, r)
    far = far and not trail
    if not far and not trail then
        for i = 2, #job.points do
            local q = job.points[i]
            local mx, my = SR.ToMap(t.map, me.M.cont, q.wx, q.wy)
            if mx and (i < #job.points or job.partial) then
                r[#r + 1] = { map = t.map, x = mx, y = my, c = me.M.cont, wx = q.wx, wy = q.wy, spot = q.spot,
                    kind = q.kind, drop = q.drop, tight = q.tight, stair = q.stair, stairTop = q.stairTop, climb = q.climb, turn = q.turn == true or nil,
                    detour = true, hint = "VIA_WALK_AROUND" }
            end
        end
    end
    local last = job.points[#job.points]
    r[#r + 1] = { map = t.map, x = t.x, y = t.y, c = me.M.cont, wx = st.goal.wx, wy = st.goal.wy, goal = true,
        spot = not job.partial and last and last.spot or nil, kind = last and last.kind,
        climb = not job.partial and last and last.climb or nil }
    r.lw = job
    -- (B23: the floor this way starts on, for the settle way: Go)
    if not st.settle and job.points[1] and job.points[1].spot then st.fromTop = job.points[1].spot end
    st.only = far or nil   -- (no way known: the arrow shows only the direction)
    st.tries = far and (st.tries or 0) + 1 or 0
    st.route, st.i, st.why, st.how = r, 1, why, far and "direction" or "live"
    st.unsure = not st.jobSure or nil
    st.quietAt = Now()
    if not far then LookAhead(st, me) end
    -- the same bend as before stays the very same point: the arrow doesn't move at all
    local p = r[st.i]
    if old and not old.goal and not p.goal and Yd(old.wx, old.wy, p.wx, p.wy) <= 5 and old.spot == p.spot and old.turn == p.turn then
        old.climb = p.climb
        r[st.i] = old
    else
        Log(why, p.goal and "goal" or st.i)
        -- (what held you was on the old line: the new one isn't to blame for it)
        st.slow = nil
    end
    Aimed(st, me)
end

-- (2026-12-22, the user on "Should the arrow say "Upstairs" or "Downstairs" at a stair, not just "Go around"?": "Yes, say
-- it") the words for a leg up or down a stair, and from SAY_YD before it. Only where the map knows both heights
-- (Walk.lua: .climb) and the floor under you is settled: else nil, "Go around" stays
local function Say(st, wx, wy)
    local p, q = st.route[st.i], st.route[st.i + 1]
    if st.only or not p or not ns.Footing.Settled() then return nil end
    local c = p.climb
    -- (you are on the floor it leads to already: the word goes with the last step, not with the next bend)
    local F = ns.Footing
    if c and p.spot and F.M and F.list[1] then
        local rise = ns.Ground.Rise(F.M, F.list[1], p.spot)
        if rise and math.abs(rise) <= F.LEVEL then c = nil end
    end
    if not c and q and q.climb and (p.said or Yd(wx, wy, p.wx, p.wy) <= L.SAY_YD) then c, p.said = q.climb, true end
    if not c then return nil end
    return c > 0 and ns.L.VIA_WALK_UPSTAIRS or ns.L.VIA_WALK_DOWNSTAIRS
end
-- the same words on the last leg, which has no bend of its own (UI\Arrow.lua)
function L.StairText(t)
    local st = L.state()
    return st and t ~= nil and st.key == Key(t) and st.route and st.say or nil
end

-- a better way only if it is clearly better
local function Better(st, me, job)
    if job.partial then return false end
    if st.only then return true end
    local run = ns.Compat.RunSpeed and ns.Compat.RunSpeed() or 7
    if not Num(run) or run <= 0 then run = 7 end
    local old, new = Left(st, me) / run, job.yards / run
    return old - new >= (old < L.SAVE_SHORT and max(3, old * L.SAVE_PART) or L.SAVE_S)
end

-- ------------------------------------------------------------------ on the way
local function Follow(st, me)
    local r, moved = st.route, false
    while st.i < #r do
        local p, q = r[st.i], r[st.i + 1]
        local d = Yd(me.wx, me.wy, p.wx, p.wy)
        -- (how near you came to the bend since the last read: a mount runs past it between two reads)
        local run = me.px and (Side(p.wx, p.wy, me.px, me.py, me.wx, me.wy)) or d
        local near = (p.kind == 4 or me.roof or p.drop or q.drop or q.kind == 4) and L.BEND_IN or L.BEND
        local off, u = Side(me.wx, me.wy, p.wx, p.wy, q.wx, q.wy)
        -- (B26, 2026-12-19: a stair's top or foot, Strict above: left only once you stand in its square)
        -- (2026-12-18: leaving a bend before you reach it needs the next one open from the floor you are most likely on:
        -- open only from a less likely floor, the bend where the way changes floor was left and you walked under it)
        local strict = Strict(me, r, st.i)
        -- (2026-12-21, the Brill cellar) a stair's square, and the one before it on the way down: only near its middle
        -- (or once you are on the floor it leads to)
        local stair = (p.stair or p.stairTop) and p.spot and not (L.loose and Now() < L.loose)
        if p.turn and not (L.loose and Now() < L.loose) then
            -- (2026-12-22, Walk.lua OffStair) a stair's corner: on only once you are past it, or stand on it
            if q.spot and InSquare(me, q) or d <= 0.3 or (d <= 1 and Standing()) or run <= L.BEND_BY and d > run + 0.5 then
                st.i = st.i + 1
                moved = true
            elseif not Held(p, d) then
                break
            end
        elseif stair then
            if run <= (p.stair and L.STAIR_AT or L.STAIR_TOP) or (q.spot and me.list[1] == q.spot and me.sure) then
                st.i = st.i + 1
                moved = true
            elseif not Held(p, d) then
                break
            end
        elseif strict and InSquare(me, p) then
            st.i = st.i + 1
            moved = true
        elseif strict and not Held(p, d) then
            break
        elseif run <= (p.tight and L.BEND_TIGHT or L.BEND_AT) or (run <= L.BEND_BY and d > run + 0.5) or (d <= near and Open(me, q, ns.Walk.GAP, nil, true) and Calm(me, r, st.i, st.i + 1))
            or (u > 0.02 and off <= L.OFF_IN and not q.drop and Open(me, q, ns.Walk.GAP, nil, true)) then
            st.i = st.i + 1
            moved = true
        else
            break
        end
    end
    if moved then
        LookAhead(st, me)
        Log("bend", r[st.i].goal and "goal" or st.i)
        st.slow = nil
        Aimed(st, me)
    end
end

-- Stuck: the step of the line you were sent along that you didn't make is closed for a while, so the next way doesn't
-- use it again. (2026-12-16: you often slide along the wall into the cell beside it and are held there, where the map
-- knows the wall: the step that really failed is the one out of the last cell of the line you were in.)
local function CloseStep(st, me, p)
    local G, M, spot = ns.Ground, me.M, st.from
    if not (spot and st.been) then return false end
    local trail = {}
    ns.Walk.Line(M, spot, st.ox, st.oy, p.wx, p.wy, nil, nil, trail)
    local a, b
    for _, to in ipairs(trail) do
        if st.been[floor(spot / 4)] then a, b = spot, to end
        spot = to
    end
    if not a or st.been[floor(b / 4)] then return false end
    local ax, ay = G.Split(M, a)
    local bx, by = G.Split(M, b)
    ns.Walk.ShutStep(M, a, bx - ax, by - ay)
    return true
end

-- (2026-12-21, the computer player: led round the same loop for minutes in Ban'ethil's den, at Tal's tower and at
-- Stonebrow's pit) the same bend missed again: something there isn't as the map says. The square of the line you never
-- got into (else the last one you did) is closed for a while, so the next way goes another way round.
L.MISS_N, L.MISS_S = 2, 120
-- (2026-12-21, tel-obj-933: a winding ramp, four floors over each other: another step went wrong each time round, and
-- closing one a time it went on for 8 minutes) ROUND_N bends missed in one place: the squares round you are closed, all
-- floors, so the next way goes somewhere else if there is another. Never the square you stand in or the goal's own.
local function Rounds(st, me, p, now)
    -- (never in or at the goal's own house: the inn at Brill, the flight tower of Thunder Bluff)
    if Yd(me.wx, me.wy, st.goal.wx, st.goal.wy) <= L.ROUND_FAR then return false end
    local t = {}
    for _, q in ipairs(L.rounds or {}) do
        if now >= q.at and now - q.at <= L.ROUND_S and Yd(me.wx, me.wy, q.wx, q.wy) <= L.ROUND_YD then t[#t + 1] = q end
    end
    t[#t + 1] = { at = now, wx = me.wx, wy = me.wy }
    L.rounds = t
    if #t < L.ROUND_N then return false end
    L.rounds = nil
    local G, M = ns.Ground, me.M
    local gx, gy = G.Cell(M, me.wx, me.wy)
    for x = gx - 2, gx + 2 do
        for y = gy - 2, gy + 2 do
            if x ~= gx or y ~= gy then
                for l = 0, G.Count(M, x, y) - 1 do ns.Walk.Shut(M, G.Spot(M, x, y, l)) end
            end
        end
    end
    Log("shutplace", p.spot or "goal")
    return true
end
local function Missed(st, me, p, why)
    if why ~= "off" and why ~= "stuck" and why ~= "floor" then return end
    if not p or p.wx == nil then return end
    local now, key = Now(), p.spot or "goal"
    if Rounds(st, me, p, now) then return end
    st.miss = st.miss or {}
    local m = st.miss[key]
    if not m or now - m.at > L.MISS_S then m = { n = 0 } st.miss[key] = m end
    m.n, m.at = m.n + 1, now
    -- (on another floor than the goal's: the step the map takes into the goal's square from here is no way up)
    local over = p.goal and why == "floor" and st.goal.how == "pin" and p.spot
    if m.n < (over and m.shut and 1 or L.MISS_N) then return end
    if over then
        local q = st.route[st.i - 1]
        local a = q and q.spot or st.from
        if a and floor(a / 4) ~= floor(p.spot / 4) then
            local trail, spot = {}, a
            local mx, my = ns.Ground.Mid(me.M, a)
            ns.Walk.Line(me.M, a, mx, my, p.wx, p.wy, nil, nil, trail)
            for _, to in ipairs(trail) do
                if to == p.spot then
                    local ax, ay = ns.Ground.Split(me.M, spot)
                    local bx, by = ns.Ground.Split(me.M, to)
                    ns.Walk.ShutStep(me.M, spot, bx - ax, by - ay)
                    m.n, m.shut = 0, true
                    Log("shutgoal", spot)
                    return
                end
                spot = to
            end
        end
    end
    m.n = 0
    local trail, spot, last = {}, st.from, nil
    if st.from and st.been and st.ox then
        ns.Walk.Line(me.M, spot, st.ox, st.oy, p.wx, p.wy, nil, nil, trail)
        for _, to in ipairs(trail) do
            if not st.been[floor(to / 4)] then last = to break end
            spot = to
        end
        last = last or (spot ~= st.from and spot) or nil
    end
    -- (2026-12-21, tel-obj-933: two ledges over each other, and by now you count as on the other one: no line from there
    -- to the bend, so nothing was closed and the arrow sent you to it 64 times) the way's own step to the bend instead
    local q = not last and not p.goal and st.route[st.i - 1]
    if q and q.spot and p.spot and q.spot ~= p.spot then
        local way = {}
        ns.Walk.Line(me.M, q.spot, q.wx, q.wy, p.wx, p.wy, nil, nil, way)
        if way[1] then
            local ax, ay = ns.Ground.Split(me.M, q.spot)
            local bx, by = ns.Ground.Split(me.M, way[1])
            ns.Walk.ShutStep(me.M, q.spot, bx - ax, by - ay)
            Log("shutstep", q.spot)
        end
        return
    end
    -- (never the square of the goal itself)
    if not last or (p.goal and p.spot and floor(last / 4) == floor(p.spot / 4)) then return end
    ns.Walk.Shut(me.M, last)
    Log("shut", last)
end

-- the steps left and right of (dx, dy) from surface `was` closed too (never one into the goal's own square)
local RING = { { 1, 0 }, { 1, 1 }, { 0, 1 }, { -1, 1 }, { -1, 0 }, { -1, -1 }, { 0, -1 }, { 1, -1 } }
local function Beside(me, was, dx, dy, p)
    for i, r in ipairs(RING) do
        if r[1] == dx and r[2] == dy then
            for _, k in ipairs({ i % 8 + 1, (i - 2) % 8 + 1 }) do
                local to = ns.Ground.Toward(me.M, was, RING[k][1], RING[k][2])
                if to and not (p.goal and p.spot and floor(to / 4) == floor(p.spot / 4)) then
                    ns.Walk.ShutStep(me.M, was, RING[k][1], RING[k][2])
                end
            end
        end
    end
end

-- why a new way is needed now, or nil
local function Wrong(st, me)
    local r, i = st.route, st.i
    local p, now = r[i], Now()
    -- (B26, 2026-12-19) the floor is open and the way from the likeliest one ends here: lead from the next floor
    -- (Go); once a step told the floor, the usual way from it
    local F = ns.Footing
    if st.settle and not F.open then st.settle = nil return "floor" end
    if not st.settle and F.open and me.list[2] and p.goal and now - (st.planAt or 0) >= L.PLAN_S
        and Yd(me.wx, me.wy, st.goal.wx, st.goal.wy) <= L.SETTLE_YD then
        st.settle = true
        return "floor"
    end
    -- (B23, 2026-12-21, the user upstairs in the Brill inn: the arrow said the innkeeper was right there, a floor below)
    -- (each other floor of the spot once a goal; not after somebody's window opened here, and not when the walk told
    -- which floor you are on: you may simply stand there)
    local stand = p.goal and p.spot and not F.Settled() and p.kind == ns.Ground.ROOF and ns.Walk.Who(st.target)[1] and Yd(me.wx, me.wy, st.goal.wx, st.goal.wy) <= L.STAND_YD
    st.standAt = stand and (st.standAt or now) or nil
    if stand and now - st.standAt >= L.STAND_S and (F.talkAt or 0) < st.standAt and (st.stood or 0) < 3 then
        st.stood, st.standAt = (st.stood or 0) + 1, nil
        if F.NotHere(p.spot) then
            st.settle, st.unsure = nil, nil
            me.list, me.sure = F.list, F.sure
            return "floor"
        end
    end
    if st.only then
        return now - st.quietAt >= L.RETRY[max(1, min(st.tries, #L.RETRY))] and "again" or nil
    end
    -- the floor got certain and it is not the one the way was made for
    if st.unsure and me.sure and me.list[1] then
        st.unsure = nil
        local was = r.lw.at[floor(me.list[1] / 4)]
        if was and was ~= me.list[1] then return "floor" end
    end
    -- running into something
    -- (2026-12-18, the jumping aim: a new way gets PLAN_S, as for every other reason, before "stuck" may replace it)
    if st.slow and now - st.slow >= L.STUCK_S and now - (st.planAt or 0) >= (st.want == "stuck" and L.PLAN_S or L.PLAN_HELD) then
        st.slow = nil
        local d = Yd(me.wx, me.wy, p.wx, p.wy)
        local G, cs = ns.Ground, me.M.cs
        CloseStep(st, me, p)
        -- (2026-12-21) held again close by: a long wall or ledge the map doesn't know. Not one step more of it each time
        local w = L.wall
        local again = w and now >= w.at and now - w.at <= L.WALL_S and Yd(me.wx, me.wy, w.wx, w.wy) <= L.WALL_YD
        L.wall = { at = now, wx = me.wx, wy = me.wy, n = again and w.n + 1 or 1 }
        -- (not before the 4th time: beside a short wall one of those steps is the way past it, tel-obj-2561)
        again = L.wall.n >= L.WALL_N
        if d > 0.5 and me.list[1] then
            -- the cell you are running into: the first one past your own on the line to the bend
            local gx, gy = G.Cell(me.M, me.wx, me.wy)
            for q = 1, 5 do
                local ax, ay = G.Cell(me.M, me.wx + (p.wx - me.wx) / d * cs * q / 4, me.wy + (p.wy - me.wy) / d * cs * q / 4)
                if ax ~= gx or ay ~= gy then
                    local was = me.list[1]
                    if not ns.Footing.Bump(ax - gx, ay - gy) then
                        local ahead = G.Toward(me.M, was, ax - gx, ay - gy)
                        if ahead then ns.Walk.Shut(me.M, ahead) end
                        if again then Beside(me, was, ax - gx, ay - gy, p) end
                    elseif G.Toward(me.M, was, ax - gx, ay - gy) then
                        -- another floor: remember the step that went wrong, or the next way comes right back here
                        ns.Walk.ShutStep(me.M, was, ax - gx, ay - gy)
                        -- ... and the one that brought you onto that floor, where the map is wrong
                        local by = ns.Footing.by and ns.Footing.by[was]
                        if by then
                            local bx, by2 = G.Split(me.M, by)
                            local wx, wy = G.Split(me.M, was)
                            ns.Walk.ShutStep(me.M, by, wx - bx, wy - by2)
                        end
                    end
                    me.list, me.sure = ns.Footing.list, ns.Footing.sure
                    break
                end
            end
        end
        return "stuck"
    end
    if now - (st.planAt or 0) < L.PLAN_S then return nil end
    -- the last stretch, but over or under the goal: a way from the floor you are on (later and later while that doesn't help)
    if not p.goal then st.under = nil
    elseif p.spot and Yd(me.wx, me.wy, p.wx, p.wy) <= L.BY_GOAL and OtherFloor(st)
        and now - st.planAt >= L.RETRY[min((st.under or 0) + 1, #L.RETRY)] then
        st.under = (st.under or 0) + 1
        return "floor"
    end
    local off = (Side(me.wx, me.wy, st.ox, st.oy, p.wx, p.wy))
    if i > 1 then off = min(off, (Side(me.wx, me.wy, r[i - 1].wx, r[i - 1].wy, p.wx, p.wy))) end
    if off > (me.roof and L.OFF_IN or L.OFF) then
        st.offAt = st.offAt or now
        if now - st.offAt >= L.OFF_S then return "off" end
    else
        st.offAt = nil
    end
    if not me.lost and not p.drop and Yd(me.wx, me.wy, p.wx, p.wy) > me.M.cs and not Open(me, p, 0, L.BLOCK_YD) then
        st.shutAt = st.shutAt or now
        if now - st.shutAt >= L.BLOCK_S then return "off" end
    else
        st.shutAt = nil
    end
    return nil
end

-- running but not getting anywhere; and where you were at the last read
local function Slow(st, me, now)
    local last = st.last
    if last and now > last.at then
        local dt = now - last.at
        local d = Yd(me.wx, me.wy, last.wx, last.wy)
        local cur
        if ns.Compat.RunSpeed then cur = select(2, ns.Compat.RunSpeed()) end
        if dt <= 1 and Num(cur) and cur > 0 and d < L.STUCK_PART * cur * dt then
            st.slow = st.slow or last.at
        else
            st.slow = nil
        end
        if d <= ns.Footing.JUMP then me.px, me.py = last.wx, last.wy
        else st.from = nil end   -- (moved without walking: you are no longer on the line you were sent along)
    end
    if not last or now > last.at then st.last = { wx = me.wx, wy = me.wy, at = now } end
end

-- ------------------------------------------------------------------ the arrow asks
local function Leave()
    local st = L.state()
    if st then
        if st.job then ns.Walk.Stop(st.job) end
        ns.SmartRoute.state = nil
    end
    return false
end
L.Leave = Leave

local function Aim(t, map, x, y)
    local SR, Co, G = ns.SmartRoute, ns.Compat, ns.Ground
    if not (t and Num(map) and Num(x) and Num(y) and Num(t.map) and Num(t.x) and Num(t.y)) then return Leave() end
    -- (2026-12-19) a flight, on board a ride: Engine\LeadRide.lua
    -- (a test loader with only the four files has no ns.LeadRide)
    local ra, rv = nil, nil
    if ns.LeadRide then ra, rv = ns.LeadRide.Aim(t, map, x, y) end
    if ra then return ra, rv end
    if Co.OnTaxi and Co.OnTaxi() then return Leave() end
    -- (2026-12-19: a ghost's own trail is led here too, Engine\LeadGhost.lua)
    if t.trail and not ns.LeadGhost then return Leave() end
    local c, wx, wy = ns.Geo.World(map, x, y)
    local tc = ns.Geo.World(t.map, t.x, t.y)
    -- (2026-12-19) a goal across the sea: the next boat / zeppelin / tram on this land is led (Engine\LeadCross.lua)
    if c and tc and c ~= tc and ns.LeadCross and not L.crossing then
        L.crossing = true
        local ok, a, v = pcall(ns.LeadCross.Aim, t, map, x, y)
        L.crossing = nil
        if not ok then error(a, 0) end
        if a then return a, v end
        return Leave()
    end
    local M = c and c == tc and G.Open(c)
    local indoors = Co.Indoors and Co.Indoors()
    -- (2026-12-19) Ironforge and the Undercity too: no longer handed to the old arrow (Engine\LeadCity.lua)
    if not M then return Leave() end

    local me = { M = M, wx = wx, wy = wy }
    local led = L.state()
    ns.Footing.way = led and led.route and not led.only and led.route.lw.at or nil   -- (the squares of the way being led)
    -- (the square it points you into)
    local to = led and led.route and not led.only and led.route[led.i]
    ns.Footing.aim = nil
    if to and to.turn then to = led.route[led.i + 1] or to end   -- (past the corner)
    if to and to.wx then
        local ax, ay = G.Cell(M, to.wx, to.wy)
        ns.Footing.aim = ax * M.GY + ay
    end
    me.list, me.sure = ns.Footing.See(M, wx, wy, indoors)
    if me.list[1] then
        me.roof = G.Kind(M, me.list[1]) == G.ROOF
        local gx, gy = G.Cell(M, wx, wy)
        local sx, sy = G.Split(M, me.list[1])
        if gx ~= sx or gy ~= sy then
            -- standing in a cell the map calls shut: look from the open one beside it
            me.ox, me.oy = G.Mid(M, me.list[1])
            me.lost = true
        end
    end

    local st, now = L.state(), Now()
    local key = Key(t)
    if not st or st.key ~= key then
        local held = st and st.route and st.route[st.i]
        if st and st.job then ns.Walk.Stop(st.job) end
        st = { lead = true, target = t, key = key, i = 1, why = "target", how = "live", c = c,
            goal = ns.LeadGhost and ns.LeadGhost.Goal(M, t) or ns.Walk.Goal(M, t), last = st and st.last, held = held and not held.goal and held or nil, startAt = now }
        SR.state = st
        Go(st, me, "goal")
    end
    st.target = t
    if st.been then
        local gx, gy = G.Cell(M, wx, wy)
        st.been[gx * M.GY + gy] = true
    end
    Slow(st, me, now)

    local job = st.job
    if job and job.done then
        st.job = nil
        local want = st.want
        -- (2026-12-16: a search that went to its limit and found no whole way isn't begun again at once: where nobody can
        -- walk to the goal on our map it ran one after the other for as long as you stood there)
        st.capped = job.cap and (st.capped or 0) + 1 or nil
        st.restAt = st.capped and now + L.RETRY[min(st.capped, #L.RETRY)] or nil
        local noway = job.partial and job.bestH > L.NEAR_OK
        -- (a way already leading is never given up for none; the quiet look only for a clearly better one)
        if not st.route or (want == "quiet" and Better(st, me, job)) or (want ~= "quiet" and (st.only or not noway)) then
            Take(st, me, job, want == "quiet" and "better" or want)
        end
        st.quietAt = now
    end
    if not st.route then
        -- the very first way to this goal is still being found: the arrow stays where it was for a moment
        st.finding = true
        local h = now - st.startAt <= L.HOLD_S and st.held
        if h then return h, { via = true, point = h, finding = true, hint = SR.Hint(h), kind = "path", index = 0, left = 0 } end
        return t, nil
    end
    st.finding = nil
    if not st.only then Follow(st, me) end
    if not st.job and not InCombat() and now >= (st.restAt or 0) then
        local why = Wrong(st, me)
        if not why and now - st.quietAt >= L.QUIET_S and not st.route[st.i].goal then why = "quiet" end
        if why then
            st.quietAt = now
            Missed(st, me, st.route[st.i], why)
            Go(st, me, why)
        end
    end
    local p = st.route[st.i]
    st.byAt = p.goal and Yd(wx, wy, st.goal.wx, st.goal.wy) <= L.BY_THERE and (st.byAt or now) or nil
    st.say = Say(st, wx, wy)
    if p.goal then return t, nil end
    return p, { via = true, point = p, hint = st.say or SR.Hint(p, st.route[st.i + 1]), kind = "path", left = #st.route - st.i,
        goalYards = Left(st, me), route = st.route, index = st.i }
end

-- (2026-12-19) a city behind a lift (the Undercity, Thunder Bluff): to the lift first (Engine\LeadCity.lua)
function L.Aim(t, map, x, y)
    local LC = ns.LeadCity
    if LC and type(t) == "table" then
        local a, v = LC.Aim(t, map, x, y, Aim)
        if a ~= nil then return a, v end
    end
    return Aim(t, map, x, y)
end
