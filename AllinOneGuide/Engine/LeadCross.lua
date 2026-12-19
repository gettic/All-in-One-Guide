-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The new arrow across the sea (2026-12-19). A goal on another continent (or on an island you can't walk to): the
-- boats, zeppelins and the tram of the travel table (Routes\Travel.lua) make a chain of crossings from the land you
-- stand on to the goal's land, and the arrow (Engine\Lead.lua) walks you to the first one's dock on this land - its
-- pinned platform where the walking map has one, never the water under it. On board it lets the ride carry you; on
-- the far side the next crossing, or the goal itself, is led as any other. No times on screen.
--   ns.LeadCross.Aim(t, map, x, y) -> point, info | false   (false = no crossing known: the old way)
--   ns.LeadCross.Plan(from, goal, faction) -> { leg, leg, ... } | nil   (from / goal = { map, x, y } 0-1)
local _, ns = ...
local X = {
    WALK_F = 1.15, SPEED = 7,      -- walk seconds = straight yards * WALK_F / SPEED (only to weigh one chain against another)
    MAX_LEGS = 4,                  -- crossings in one chain at most
    DOCK_SLACK = 5,                -- at the dock: within its radius + this
    ABOARD = 18,                   -- yd/s after the dock: on board (faster than any mount)
    SAMPLE_MIN = 0.75, SAMPLE_MAX = 2,
    -- a route's own travel steps lead themselves (Ride.lua, the hearth, the flight master)
    SKIP = { hearth = true, ride = true, fly = true },
    plans = 0,
}
ns.LeadCross = X

local huge = math.huge
local function TP() return ns.TravelPick end
local function Now() return ns.Compat.Now and ns.Compat.Now() or 0 end

-- ------------------------------------------------------------------ the crossings as points (built once)
local legs
function X.Reset() legs = nil X.state = nil end
local function Legs()
    if legs then return legs end
    legs = {}
    local T, P = ns.Travel, TP()
    for key, l in pairs(T and T.Leg or {}) do
        if type(l.dock) == "table" and type(l.to) == "table" then
            local d = { map = l.dock[1], x = l.dock[2] / 100, y = l.dock[3] / 100, r = math.min(l.dock[4] or 25, 25),
                cross = key }
            -- (a dock on a tower or a pier: the walking map pins "dock:<leg>" to its platform)
            if type(l.dock[5]) == "number" then d.pin = "dock:" .. key end
            local to = { map = l.to[1], x = l.to[2] / 100, y = l.to[3] / 100, r = l.to[4] or 60 }
            P.Fill(d)
            P.Fill(to)
            if d.c and to.c then
                legs[#legs + 1] = { key = key, kind = l.kind or "boat", faction = l.faction or "both", dock = d, to = to,
                    s = (tonumber(l.every) or 5) * 30 + (tonumber(l.rideMin) or 2) * 60, every = tonumber(l.every) or 5,
                    ride = tonumber(l.rideMin) or 2 }
            end
        end
    end
    table.sort(legs, function(a, b) return a.key < b.key end)
    return legs
end

local function Open(l, faction)
    local caps = TP().CAPITALS
    local cd, ct = caps[l.dock.map], caps[l.to.map]
    return (l.faction == "both" or l.faction == faction) and (not cd or cd == faction) and (not ct or ct == faction)
end

-- The cheapest chain of crossings from `from` to `goal` (points 0-1; filled here), or nil. One that needs no
-- crossing at all is {} (the same land).
function X.Plan(from, goal, faction)
    local P = TP()
    if not P then return nil end
    from = P.Fill({ map = from.map, x = from.x, y = from.y })
    goal = P.Fill({ map = goal.map, x = goal.x, y = goal.y })
    if not (from.c and goal.c) then return nil end
    X.plans = X.plans + 1
    if P.Yards(from, goal) < huge then return {} end
    local L = Legs()
    -- Dijkstra over the crossings: cost[i] = seconds until you get off leg i
    local cost, prev, done, hops = {}, {}, {}, {}
    for i, l in ipairs(L) do
        if Open(l, faction) then
            local a = P.Yards(from, l.dock)
            if a < huge then cost[i], hops[i] = a * X.WALK_F / X.SPEED + l.s, 1 end
        end
    end
    local best, bestEnd = huge, nil
    while true do
        local u, cu = nil, huge
        for i, v in pairs(cost) do
            if not done[i] and (v < cu or (v == cu and u and i < u)) then u, cu = i, v end
        end
        if not u or cu >= best then break end
        done[u] = true
        local at = L[u].to
        local g = P.Yards(at, goal)
        if g < huge and cu + g * X.WALK_F / X.SPEED < best then best, bestEnd = cu + g * X.WALK_F / X.SPEED, u end
        if hops[u] < X.MAX_LEGS then
            for i, l in ipairs(L) do
                if not done[i] and i ~= u and Open(l, faction) then
                    local a = P.Yards(at, l.dock)
                    local c = a < huge and cu + a * X.WALK_F / X.SPEED + l.s or huge
                    if c < (cost[i] or huge) then cost[i], prev[i], hops[i] = c, u, hops[u] + 1 end
                end
            end
        end
    end
    if not bestEnd then return nil end
    local chain, i = {}, bestEnd
    while i do
        table.insert(chain, 1, L[i])
        i = prev[i]
    end
    return chain
end

-- ------------------------------------------------------------------ the arrow asks
local function Faction()
    local ctx = ns.Engine and ns.Engine.ctx
    local f = ctx and ctx.faction
    return (f == "Alliance" or f == "Horde") and f or nil
end

local function Hint(l)
    local P = TP()
    local ok, text = pcall(P.HintOf, { kind = l.kind, leg = l.key })   -- (no .save: no time in it)
    return ok and text or nil
end

-- own speed from two samples (a loading screen or a new continent starts again)
local function Speed(st, now, c, wx, wy)
    local s = st.sample
    if not s or s.c ~= c then st.sample, st.speed = { t = now, c = c, x = wx, y = wy }, nil return nil end
    local dt = now - s.t
    if dt < X.SAMPLE_MIN then return st.speed end
    if dt > X.SAMPLE_MAX then st.sample, st.speed = { t = now, c = c, x = wx, y = wy }, nil return nil end
    st.speed = math.sqrt((wx - s.x) ^ 2 + (wy - s.y) ^ 2) / dt
    s.t, s.x, s.y = now, wx, wy
    return st.speed
end

local function Info(point, l, info)
    info = info or { via = true, point = point, kind = "path", index = 0, left = 0 }
    info.hint, info.cross, info.crossKind = Hint(l) or info.hint, l.key, l.kind
    return info
end

-- t is on another continent than (map, x, y): lead to the next crossing's dock on this land.
function X.Aim(t, map, x, y)
    if X.SKIP[t.type] then return false end
    local faction = Faction()
    if not faction then return false end
    local P = TP()
    local me = P and P.Fill({ map = map, x = x, y = y })
    if not (me and me.c) then return false end
    local st = X.state
    -- a new plan only for a new goal or a new land (on the far side of a crossing): the dock never flips on the way
    if not st or st.target ~= t or st.land ~= me.land or st.c ~= me.c then
        local old = st
        st = { target = t, land = me.land, c = me.c, sample = old and old.sample, speed = old and old.speed }
        st.chain = X.Plan(me, t, faction)
        -- (still on board the last crossing: the land under the boat is the one you left)
        if old and old.aboard and old.target == t then st.aboard, st.leg = old.aboard, old.leg end
        X.state = st
    end
    local chain = st.chain
    if not chain or #chain == 0 then return false end
    local l = st.leg or chain[1]
    local now = Now()
    local speed = Speed(st, now, me.c, me.wx, me.wy)
    local d = P.Yards(me, l.dock)
    if d <= (l.dock.r or 25) + X.DOCK_SLACK then st.atDock, st.leg = true, l end
    if st.atDock and d > (l.dock.r or 25) + X.DOCK_SLACK and speed and speed >= X.ABOARD then st.aboard = now end
    if st.aboard and speed and speed >= X.ABOARD then st.aboard = now end
    -- on board: the ride carries you (off it again, slow and away from the ride for a while = walked off)
    if st.aboard and now - st.aboard <= 10 + (l.ride or 2) * 60 then
        local Ld = ns.Lead
        if Ld.Leave then Ld.Leave() end
        local to = l.to
        local tc = ns.Geo.World(to.map, to.x, to.y)
        local text = ns.L and ns.L.STAGE_STAY_ABOARD and ns.U and ns.U.Fill(ns.L.STAGE_STAY_ABOARD,
            { place = (ns.Compat.MapName and ns.Compat.MapName(to.map)) or ns.L.VIA_TRAVEL_THERE }) or nil
        local p = tc == me.c and to or t
        return p, { via = true, point = p, kind = "path", index = 0, left = 0, hint = text, cross = l.key, aboard = true }
    end
    st.aboard = nil
    if not st.atDock or d > (l.dock.r or 25) + X.DOCK_SLACK + 200 then st.atDock, st.leg = nil, nil end
    l = st.leg or chain[1]
    -- the walk to the dock is the new arrow's own (Lead.lua); where it can't walk (no walking map, a city it doesn't
    -- know yet) the arrow points at the dock itself, never at a goal across the sea
    local a, v = ns.Lead.Aim(l.dock, map, x, y)
    if a then return a, Info(a, l, v) end
    return l.dock, Info(l.dock, l, nil)
end
