-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The new arrow on flights and rides on the same continent (2026-12-19, builder "ride"; our own design). Lead.lua
-- leads the walk to the flight master, the class flight NPC or the dock itself (the travel pick's aim, a ride step's
-- dock: Walk.Who pins "fp:<node>" / "dock:<leg>"); this file covers the moments that used to go to the old arrow:
--   on a flight      the arrow is hidden (UI\Arrow "taxi"): the way is dropped, nothing is searched, nothing old runs
--   on board         a ride step's boat / zeppelin / tram (Ride.lua phase "board"): no walk is searched from the
--                    water; the arrow points on to where the ride lands
--   at a tower dock  Ride.lua's "still climbing" (the dock is 2-D right over you, on the tower's top) from the new
--                    arrow's floors, not from the old search's ramp points
--   a held pick      TravelPick's "yards still to walk to the flight master / dock" along the new arrow's way
--   ns.LeadRide.Aim(t, map, x, y) -> nil (not a ride moment) | point, info (Lead returns these)
--   .Climbing(step) -> true while led up to a dock above you    .Left(aim, map, x, y) -> yards | nil
local _, ns = ...
local LR = {}
ns.LeadRide = LR

local sqrt = math.sqrt
local function Num(v) return type(v) == "number" end
local function Yd(ax, ay, bx, by) return sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) end

-- the new arrow leads (else the hub's own answers stay)
function LR.Leads()
    local L = ns.Lead
    return L ~= nil and L.On() == true
end

-- the way being led, when it leads to this very point
local function LedTo(p)
    local L = ns.Lead
    local st = L and L.state()
    local tg = st and st.target
    if not (tg and p) then return nil end
    if tg ~= p and not (tg.map == p.map and tg.x == p.x and tg.y == p.y) then return nil end
    return st
end

-- drop the way being led (its search stops)
local function Drop()
    local L = ns.Lead
    local st = L and L.state()
    if st then
        if st.job then ns.Walk.Stop(st.job) end
        ns.SmartRoute.state = nil
    end
end

-- Called first by Lead.Aim. nil = not a ride moment (Lead goes on as usual).
function LR.Aim(t, map, x, y)
    local Co = ns.Compat
    if Co.OnTaxi and Co.OnTaxi() then
        -- (the arrow is hidden on a flight; after landing a fresh way starts from where you are)
        Drop()
        return t, nil
    end
    local R = ns.Ride
    if t.type == "ride" and R and R.OnBoard and R.OnBoard(t) then
        Drop()
        local to = R.To and R.To(t)
        if to and Num(to.map) and Num(to.x) and Num(to.y) and ns.Geo.World(to.map, to.x, to.y) then
            return to, { via = true, point = to, kind = "path", index = 0, left = 0, ride = true }
        end
        return t, nil
    end
    return nil
end

-- (Ride.lua: still led up a tower's ramp to a dock on its top, not at the dock yet) the walking map knows the dock's
-- floor (its pin), the new arrow's way ends on it, and the floor you most likely stand on isn't beside that end
function LR.Climbing(step)
    if not LR.Leads() then return false end
    local st = LedTo(step)
    if not (st and st.goal and st.goal.how == "pin" and st.route and not st.only) then return false end
    local last = st.route[#st.route]
    local F = ns.Footing
    if not (last and last.spot and F.M and F.list and F.list[1]) then return false end
    return not F.Beside(F.M, F.list[1], last.spot)
end

-- yards still to go along the new arrow's way to aim, from map / x / y (nil: it isn't leading there)
function LR.Left(aim, map, x, y)
    local st = LedTo(aim)
    local r = st and st.route
    local p = r and st.i and r[st.i]
    if not p then return nil end
    local c, wx, wy = ns.Geo.World(map, x, y)
    if not c or c ~= p.c then return nil end
    local yd = Yd(wx, wy, p.wx, p.wy)
    for k = st.i + 1, #r do yd = yd + Yd(r[k - 1].wx, r[k - 1].wy, r[k].wx, r[k].wy) end
    return yd
end
