-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The new arrow in the capitals (2026-12-19). Ironforge and the Undercity are led by Engine\Lead.lua itself, like
-- every other place: their floors, doors and ramps are on the walking map (before, Lead handed both cities to the old
-- arrow). A city you only reach by a lift - the Undercity under the ruins, Thunder Bluff on its mesas - is led in
-- three parts: to the nearest lift on your side (the arrow holds still at it), the ride, and on from the other landing.
--   ns.LeadCity.Aim(t, map, x, y, aim) -> point, info; false = not for the new arrow; nil = no lift in the way
--   (aim = Lead's own aim, asked with the lift's landing in place of the step's goal)
--   ns.LeadCity.Lift(t, map, x, y) -> near landing, far landing, or nil
local _, ns = ...
local LC = {
    -- the cities behind a lift: inside = the city's own map; each lift's two landings, inside first: x, y (0-100), height
    -- (our own connector data, Routes\Connectors.lua)
    CITIES = {
        { inside = 1458, outside = 1420, room = "uc-city", lifts = {
            { 60.6, 44.0, -42, 60.9, 74.4, 56 }, { 71.4, 44.2, -42, 62.8, 74.4, 56 }, { 65.7, 52.8, -42, 61.8, 75.7, 56 } } },
        { inside = 1456, outside = 1412, room = "tb-city", lifts = {
            { 32.4, 64.9, 130, 37.1, 38.0, 60 }, { 53.7, 27.1, 141, 40.9, 31.8, 60 } } },
    },
}
ns.LeadCity = LC

local sqrt = math.sqrt
local function Num(v) return type(v) == "number" and v == v end

-- the landings as goals for Lead (made once: Lead knows a goal by its place, the same table each read)
local built
local function Build()
    built = {}
    for _, c in ipairs(LC.CITIES) do
        local list = {}
        for i, l in ipairs(c.lifts) do
            local a = { map = c.inside, x = l[1] / 100, y = l[2] / 100, z = l[3], kind = "lift", room = c.room, lift = i }
            local b = { map = c.outside, x = l[4] / 100, y = l[5] / 100, z = l[6], kind = "lift", lift = i }
            a.other, b.other = b, a
            list[i] = { a, b }
        end
        built[#built + 1] = { inside = c.inside, list = list }
    end
end

local function World(map, x, y)
    local c, wx, wy = ns.Geo.World(map, x, y)
    return c, wx, wy
end

-- The lift between you and the goal: on the city's map and the goal not (or the other way round), on one continent.
-- The one with the shortest straight line from you to it and from its other landing to the goal.
function LC.Lift(t, map, x, y)
    if not (t and Num(map) and Num(x) and Num(y) and Num(t.map) and Num(t.x) and Num(t.y)) then return nil end
    if not built then Build() end
    local c, wx, wy = World(map, x, y)
    local tc, tx, ty = World(t.map, t.x, t.y)
    if not c or c ~= tc then return nil end
    for _, city in ipairs(built) do
        local me, it = map == city.inside, t.map == city.inside
        if me ~= it then
            local best, bd
            for _, pair in ipairs(city.list) do
                local near = me and pair[1] or pair[2]
                local far = near.other
                local nc, nx, ny = World(near.map, near.x, near.y)
                local fc, fx, fy = World(far.map, far.x, far.y)
                if nc == c and fc == c then
                    local d = sqrt((nx - wx) ^ 2 + (ny - wy) ^ 2) + sqrt((tx - fx) ^ 2 + (ty - fy) ^ 2)
                    if not bd or d < bd then best, bd = near, d end
                end
            end
            if best then return best, best.other end
        end
    end
    return nil
end

function LC.Aim(t, map, x, y, aim)
    if t.trail then return nil end
    local near, far = LC.Lift(t, map, x, y)
    if not near then return nil end
    local a, v = aim(near, map, x, y)
    if a == false then return false end
    if v then return a, v end
    -- at the lift (the way there ends at its landing) or the way to it still being found: the lift itself, held still
    -- (UI\Arrow.lua: via.held), with "Take the lift up / down to ..." (SmartRoute.Hint reads both landings)
    local SR = ns.SmartRoute
    return near, { via = true, point = near, held = true, lift = true, kind = "path", index = 0, left = 1,
        hint = SR and SR.Hint and SR.Hint(near, far) or nil }
end
