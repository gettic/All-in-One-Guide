-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The ghost's walk back to the corpse, for the new arrow (Engine\Lead.lua; 2026-12-19). The new arrow leads it like any
-- goal: its own way from the graveyard to the corpse. The trail you walked before you died (Engine\CorpseRun.lua)
-- helps it twice:
--   the corpse's floor: the game gives the corpse only x / y. Where the map has more floors there (upstairs, a cave
--     under the hill), the trail is walked over the map from its last spot with only one floor to its end: the floor
--     it ends on is the one you died on. Not sure (the map shuts the trail too often) = the usual guess.
--   no way at all on our map to the corpse: the arrow follows your own trail back from where it is nearest to you,
--     instead of pointing straight.
-- Nothing here clicks, moves or picks a spirit healer for you: the arrow only points.
--   ns.LeadGhost.Goal(M, t)   -> the goal for Walk.Start (nil: not a corpse; Lead makes its usual one)
--   ns.LeadGhost.Trail(t, me, r) -> true when the trail's points were put in the route r (no way found)
local _, ns = ...
local LG = {
    BACK = 80,      -- trail points looked back from its end for a spot with only one floor
    MISS = 3,       -- times the map may shut the trail before its floor isn't trusted
    END_YD = 25,    -- the trail must end this near the goal to say anything about it
    THIN = 10,      -- yards between two trail points the arrow is led over
    stats = { floors = 0, trails = 0 },
}
ns.LeadGhost = LG

local max = math.max

-- the trail's points on this continent (its last piece there), in world yards; built once per trail
local function Points(M)
    local CR = ns.CorpseRun
    local f = CR and CR.frozen
    local w = f and f.walk
    if type(w) ~= "table" or #w < 2 then return nil end
    if LG.forW == w and LG.forC == M.cont then return LG.pts end
    local out = {}
    for k = 1, #w do
        local q = w[k]
        local c, wx, wy = ns.Geo.World(q.map, q.x / 100, q.y / 100)
        if c == M.cont and wx then
            out[#out + 1] = { map = q.map, x = q.x / 100, y = q.y / 100, wx = wx, wy = wy }
        else
            out = {}   -- (another continent between: only what comes after it leads here)
        end
    end
    LG.forW, LG.forC, LG.pts = w, M.cont, #out >= 2 and out or false
    return LG.pts or nil
end

-- the surface the trail ends on, walked over the map from its last spot with only one floor; nil = not sure
local function Floor(M, pts, gx, gy)
    local G, W = ns.Ground, ns.Walk
    local n, s = #pts, nil
    for k = n, max(1, n - LG.BACK), -1 do
        local cx, cy = G.Cell(M, pts[k].wx, pts[k].wy)
        if G.Count(M, cx, cy) == 1 then s = k break end
    end
    if not s then return nil end
    local a = pts[s]
    local ax, ay = G.Cell(M, a.wx, a.wy)
    local spot, miss = G.Spot(M, ax, ay, G.Main(M, ax, ay)), 0
    -- (the goal's square last: the corpse lies where you died, the trail's last point)
    local goal = { wx = M.x0 + (gx + 0.5) * M.cs, wy = M.y0 + (gy + 0.5) * M.cs }
    for k = s + 1, n + 1 do
        local b = pts[k] or goal
        local bx, by = G.Cell(M, b.wx, b.wy)
        local cnt = G.Count(M, bx, by)
        if cnt > 0 then
            -- (a trail table: closed steps the arrow learnt don't count here, only the map's own walls)
            local to = W.Line(M, spot, a.wx, a.wy, b.wx, b.wy, nil, nil, {})
            if not to then
                miss = miss + 1
                if miss > LG.MISS then return nil end
                -- the map shuts what you walked: the same floor number there, else its land
                local _, _, l = G.Split(M, spot)
                to = G.Spot(M, bx, by, l < cnt and l or G.Main(M, bx, by))
            end
            spot, a = to, b
        end
    end
    local sx, sy = G.Split(M, spot)
    return sx == gx and sy == gy and spot or nil
end

function LG.Goal(M, t)
    if not (t and t.source == "corpse") then return nil end
    local goal = ns.Walk.Goal(M, t)
    if not goal or goal.how == "pin" then return goal end
    local n = 0
    for _ in pairs(goal.spots) do n = n + 1 end
    if n < 2 then return goal end   -- (one floor there: nothing to choose)
    local pts = Points(M)
    if not pts then return goal end
    local last = pts[#pts]
    if (last.wx - goal.wx) ^ 2 + (last.wy - goal.wy) ^ 2 > LG.END_YD ^ 2 then return goal end
    local G = ns.Ground
    local gx, gy = G.Near(M, goal.wx, goal.wy, 4)
    local spot = gx and Floor(M, pts, gx, gy)
    if not (spot and goal.spots[spot]) then return goal end
    LG.stats.floors = LG.stats.floors + 1
    -- known like a pin: "You're there" only on that floor; no way to it found = the usual guess
    return { wx = goal.wx, wy = goal.wy, spots = { [spot] = 0 }, how = "pin", guess = goal, trail = true }
end

-- No way to the corpse on our map: the trail from its point nearest to you on, as the route's points.
function LG.Trail(t, me, r)
    if not (t and t.source == "corpse") then return false end
    local pts = Points(me.M)
    if not pts then return false end
    local best, k0
    for k = 1, #pts do
        local d = (pts[k].wx - me.wx) ^ 2 + (pts[k].wy - me.wy) ^ 2
        if not best or d < best then best, k0 = d, k end
    end
    local lx, ly, c = me.wx, me.wy, me.M.cont
    local n0 = #r
    for k = k0 + 1, #pts - 1 do
        local q = pts[k]
        if (q.wx - lx) ^ 2 + (q.wy - ly) ^ 2 >= LG.THIN ^ 2 then
            r[#r + 1] = { map = q.map, x = q.x, y = q.y, c = c, wx = q.wx, wy = q.wy, hint = "CORPSE_WAY_BACK" }
            lx, ly = q.wx, q.wy
        end
    end
    if #r == n0 then return false end
    LG.stats.trails = LG.stats.trails + 1
    return true
end
