-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- A step to fly somewhere has its landing place as its own. Until you are in the air, the arrow leads to the nearest
-- flight master on this continent instead (ns.Travel.FP), or to the landing place itself when that is nearer.
-- Display only: you talk to the flight master and pick the flight.
--   ns.Flights.Stand(step) -> the step, or a stand-in at the flight master
local _, ns = ...
local F = { R = 8, stand = {} }
ns.Flights = F

local function Nearest(step)
    local map, x, y = ns.Geo.Player()
    if not map or not (step.map and step.x and step.y) then return nil end
    local best
    local yards = ns.Geo.Distance(map, x, y, step.map, step.x, step.y) or math.huge
    for node, fm in pairs(ns.Travel and ns.Travel.FP or {}) do
        local d = node ~= step.node and ns.Geo.Distance(map, x, y, fm[2], fm[3] / 100, fm[4] / 100)
        if d and d < yards then best, yards = fm, d end
    end
    return best
end

function F.Stand(step)
    if type(step) ~= "table" or step.type ~= "fly" then return step end
    local fm = Nearest(step)
    if not fm then return step end
    local key = tostring(step.id or step) .. "|" .. fm[1]
    local s = F.stand[key]
    if s and s.base == step then return s end
    s = setmetatable({ map = fm[2], x = fm[3] / 100, y = fm[4] / 100, r = F.R, npc = fm[1], standIn = true, base = step },
        { __index = step })
    F.stand[key] = s
    return s
end

-- Another zone can have a nearer flight master.
local function Again()
    local cur = ns.Engine and ns.Engine.Current and ns.Engine.Current()
    if cur and cur.type == "fly" then ns.Waypoint.Set("step", cur) end
end
ns.Bus.On("ZoneChanged", F, Again, "waypoint", 73)
