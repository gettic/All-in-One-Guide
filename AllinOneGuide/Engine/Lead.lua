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
    AHEAD_N = 4, AHEAD_YD = 100, AHEAD_SIDE = 15,   -- bends it may skip on open ground, how far, how far beside them
    OFF = 15, OFF_IN = 8, OFF_S = 1.5,   -- yards beside the way, for this long = off the way
    BLOCK_S = 1,        -- the straight line to the bend is shut for this long = off the way
    BLOCK_YD = 60,      -- ... looked at this far
    PLAN_S = 3,         -- at most one such new way per so many seconds
    BY_THERE = 15, WAIT_S = 4,   -- this near the goal, so long: "there" waits while a stair could have taken you elsewhere
    BY_GOAL = 25,       -- this near a goal whose floor is known, only the likeliest floor under you counts
    QUIET_S = 60,       -- a quiet look for a better way this often ...
    SAVE_S = 30, SAVE_PART = 0.1, SAVE_SHORT = 300, -- ... taken if it saves this many seconds (a tenth under 5 min)
    HARDLY = 15,        -- doubt over the likeliest floor: this one is hardly it
    STUCK_S = 1, STUCK_PART = 0.35,    -- running, but this slow for this long = stuck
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
        local to = (i == 1 or not ns.Footing.back[me.list[i]]) and ns.Walk.Line(me.M, me.list[i], me.ox or me.wx, me.oy or me.wy, bx, by, gap, true)
        if to and (cut or not p.spot or to == p.spot) then return true end
    end
    return false
end

-- ------------------------------------------------------------------ the way
local function Go(st, me, why)
    if st.job then ns.Walk.Stop(st.job) end
    local from, doubt = { far = {} }, ns.Footing.doubt
    -- (right over or under the goal a way from a less likely floor is always the shortest: it would end where you stand)
    local by = st.goal.how == "pin" and Yd(me.wx, me.wy, st.goal.wx, st.goal.wy) <= L.BY_GOAL
    for i, spot in ipairs(me.list) do
        from[i], from.far[i] = spot, i > 1 and (by or ns.Footing.back[spot]) or (doubt[spot] or 0) - (doubt[me.list[1]] or 0) >= L.HARDLY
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

-- from bend st.i on: the farthest one that is open from here over easy ground
local function LookAhead(st, me)
    local r, best = st.route, st.i
    local p = r[best]
    if p.kind == 4 or me.roof or p.drop or p.tight then return end
    local yd = Yd(me.wx, me.wy, p.wx, p.wy)
    for k = st.i + 1, min(#r, st.i + L.AHEAD_N) do
        local a, b = r[k - 1], r[k]
        yd = yd + Yd(a.wx, a.wy, b.wx, b.wy)
        if yd > L.AHEAD_YD or b.drop or b.tight or b.kind == 4 or b.kind == 3 then break end
        local beside = 0
        for j = st.i, k - 1 do beside = max(beside, (Side(r[j].wx, r[j].wy, me.wx, me.wy, b.wx, b.wy))) end
        if beside > L.AHEAD_SIDE or not Open(me, b, ns.Walk.GAP) then break end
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
    if not (st.goal and st.goal.how == "pin") then
        -- (a place goal: only when the floor guess is sure and the way ends on another floor than yours)
        return (F.sure and last and last.spot and F.M and F.list[1] and not F.Beside(F.M, F.list[1], last.spot)) and true or false
    end
    if not (last and last.spot and F.M and F.list[1]) then return true end
    for i, spot in ipairs(F.list) do
        if i > 1 and (not all or F.doubt[spot] - F.doubt[F.list[1]] >= L.HARDLY) then break end
        if not F.Beside(F.M, spot, last.spot) then
            local soft = i > 1
            if not soft or not st.byAt or Now() - st.byAt < L.WAIT_S then return true end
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
                    kind = q.kind, drop = q.drop, tight = q.tight, detour = true, hint = "VIA_WALK_AROUND" }
            end
        end
    end
    local last = job.points[#job.points]
    r[#r + 1] = { map = t.map, x = t.x, y = t.y, c = me.M.cont, wx = st.goal.wx, wy = st.goal.wy, goal = true,
        spot = not job.partial and last and last.spot or nil, kind = last and last.kind }
    r.lw = job
    st.only = far or nil   -- (no way known: the arrow shows only the direction)
    st.tries = far and (st.tries or 0) + 1 or 0
    st.route, st.i, st.why, st.how = r, 1, why, far and "direction" or "live"
    st.unsure = not st.jobSure or nil
    st.quietAt = Now()
    if not far then LookAhead(st, me) end
    -- the same bend as before stays the very same point: the arrow doesn't move at all
    local p = r[st.i]
    if old and not old.goal and not p.goal and Yd(old.wx, old.wy, p.wx, p.wy) <= 5 and old.spot == p.spot then
        r[st.i] = old
    else
        Log(why, p.goal and "goal" or st.i)
        -- (what held you was on the old line: the new one isn't to blame for it)
        st.slow = nil
    end
    Aimed(st, me)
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
        -- (2026-12-18: leaving a bend before you reach it needs the next one open from the floor you are most likely on:
        -- open only from a less likely floor, the bend where the way changes floor was left and you walked under it)
        if run <= (p.tight and L.BEND_TIGHT or L.BEND_AT) or (run <= L.BEND_BY and d > run + 0.5) or (d <= near and Open(me, q, ns.Walk.GAP, nil, true))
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

-- why a new way is needed now, or nil
local function Wrong(st, me)
    local r, i = st.route, st.i
    local p, now = r[i], Now()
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
    if st.slow and now - st.slow >= L.STUCK_S and now - (st.planAt or 0) >= L.PLAN_S then
        st.slow = nil
        local d = Yd(me.wx, me.wy, p.wx, p.wy)
        local G, cs = ns.Ground, me.M.cs
        CloseStep(st, me, p)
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
            Go(st, me, why)
        end
    end
    local p = st.route[st.i]
    st.byAt = p.goal and Yd(wx, wy, st.goal.wx, st.goal.wy) <= L.BY_THERE and (st.byAt or now) or nil
    if p.goal then return t, nil end
    return p, { via = true, point = p, hint = SR.Hint(p, st.route[st.i + 1]), kind = "path", left = #st.route - st.i,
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
