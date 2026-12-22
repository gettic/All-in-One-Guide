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
    -- (our own connector data, Routes\Connectors.lua), and its name on the walking map: the marks <name>-bottom / -top
    -- (2026-12-22, the Undercity's lift at 60.6,44.0: without its mark the arrow led to the canal 20 yards under the landing)
    CITIES = {
        -- (over = the game names the city's map up in the ruins over it too: LC.In)
        { inside = 1458, outside = 1420, room = "uc-city", over = true, lifts = {
            { 60.6, 44.0, -42, 60.9, 74.4, 56, "uc-lift-w" }, { 71.4, 44.2, -42, 62.8, 74.4, 56, "uc-lift-e" }, { 65.7, 52.8, -42, 61.8, 75.7, 56, "uc-lift-s" } } },
        { inside = 1456, outside = 1412, room = "tb-city", lifts = {
            { 32.4, 64.9, 130, 37.1, 38.0, 60, "tb-lift-w" }, { 53.7, 27.1, 141, 40.9, 31.8, 60, "tb-lift-n" } } },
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
            local a = { map = c.inside, x = l[1] / 100, y = l[2] / 100, z = l[3], kind = "lift", room = c.room, lift = i,
                pin = l[7] .. (l[3] < l[6] and "-bottom" or "-top") }
            local b = { map = c.outside, x = l[4] / 100, y = l[5] / 100, z = l[6], kind = "lift", lift = i,
                pin = l[7] .. (l[3] < l[6] and "-top" or "-bottom") }
            a.other, b.other = b, a
            list[i] = { a, b }
        end
        built[#built + 1] = { inside = c.inside, over = c.over, list = list }
    end
end

local function World(map, x, y)
    local c, wx, wy = ns.Geo.World(map, x, y)
    return c, wx, wy
end

-- (2026-12-22, undead-10, "learn the flight path in the Undercity": the arrow turned back at the gate of the ruins) The
-- game names the Undercity's map from the gate of the ruins on, up there too (real players' recorded walks), and the ride
-- in a lift doesn't change it. So its map alone doesn't say that you are down in the city:
--   * from outside: up in the ruins, until you ride down;
--   * a lift's shaft is open on one side only down in the city and on the other one only up in the ruins, with walls all
--     round: out of it on the bottom landing's side = down, on the top landing's = up (also back in the game in the lift);
--   * a /reload or login where you left the game: as it was (saved with where you stood);
--   * else (moved by a flight, a hearthstone, a portal): down, as the map says. The floors you could be on
--     (Engine\Footing.lua) can't tell: right after a landing they are a guess (the ruins over the flight master,
--     spf-ti-6323), and at a lift's landing both floors are likely.
-- (the game's indoors flag doesn't help: much of the city is in the open for it)
LC.JUMP = 30                         -- yards between two looks: no walk
LC.SIDE, LC.WIDE = 0.35, 8            -- a landing's side of the shaft (part of the way between the two); yards beside it
LC.IN = 4                            -- ... and in the lift itself, between the two sides
local where = {}                     -- per city: { c, x, y, up, at = lift, side = 1 bottom / 2 top / 0 in the lift }

-- which lift you are at, and on which side of it: 1 = the bottom landing's, 2 = the top one's, 0 = in it; else nil
local function Landing(city, c, wx, wy)
    for i, pair in ipairs(city.list) do
        local bc, bx, by = World(pair[1].map, pair[1].x, pair[1].y)
        local tc, tx, ty = World(pair[2].map, pair[2].x, pair[2].y)
        local dx, dy = (tx or 0) - (bx or 0), (ty or 0) - (by or 0)
        local d2 = dx * dx + dy * dy
        if bc == c and tc == c and d2 > 0 then
            local part = ((wx - bx) * dx + (wy - by) * dy) / d2
            local d = sqrt(d2)
            local beside = math.abs((wx - bx) * dy - (wy - by) * dx) / d
            if beside <= LC.WIDE and part * d >= -LC.WIDE and (part - 1) * d <= LC.WIDE then
                return i, part <= LC.SIDE and 1 or part >= 1 - LC.SIDE and 2 or beside <= LC.IN and 0 or nil
            end
        end
    end
end

function LC.In(city, map, c, wx, wy)
    if not city.over then return map == city.inside end
    local w = where[city.inside]
    if not (w and w.c == c and (wx - w.x) ^ 2 + (wy - w.y) ^ 2 <= LC.JUMP ^ 2) then
        w = {}
        where[city.inside] = w
    end
    w.c, w.x, w.y = c, wx, wy
    if map ~= city.inside then w.up, w.at, w.side = true, nil, nil return false end
    local at, side = Landing(city, c, wx, wy)
    if at ~= w.at then w.at, w.side = at, nil end
    if side then
        if side > 0 and w.side and w.side ~= side then
            local up = side == 2 or nil
            if up ~= w.up and ns.Footing and ns.Footing.Rode then ns.Footing.Rode(city.list[at][side].pin) end
            w.up = up
        end
        w.side = side
    end
    return not w.up
end

-- kept over a /reload or login only: after any other loading screen you can be anywhere
local function Box()
    local DB = ns.DB
    if ns.safeMode or not (DB and DB.char and DB.Module) then return nil end
    local t, readOnly = DB.Module("leadcity", "char", 1)
    return not readOnly and t or nil
end
local Ev = ns.Events
if Ev and Ev.On then
    Ev.On("PLAYER_LOGOUT", LC, function()
        local t = Box()
        if t then t.where = next(where) and where or nil end
    end, "smartarrow")
    Ev.On("PLAYER_ENTERING_WORLD", LC, function(_, login, reload)
        where = {}
        local Co = ns.Compat
        if Co and Co.IsSecret and (Co.IsSecret(login) or Co.IsSecret(reload)) then return end
        local t = Box()
        if not t then return end
        if (login == true or reload == true) and type(t.where) == "table" then
            for inside, w in pairs(t.where) do
                if type(w) == "table" and Num(w.c) and Num(w.x) and Num(w.y) then
                    where[inside] = { c = w.c, x = w.x, y = w.y, up = w.up == true or nil, at = w.at, side = w.side }
                end
            end
        end
        t.where = nil
    end, "smartarrow")
end

-- The lift between you and the goal: down in the city and the goal not (or the other way round), on one continent.
-- The one with the shortest straight line from you to it and from its other landing to the goal.
function LC.Lift(t, map, x, y)
    if not (t and Num(map) and Num(x) and Num(y) and Num(t.map) and Num(t.x) and Num(t.y)) then return nil end
    if not built then Build() end
    local c, wx, wy = World(map, x, y)
    local tc, tx, ty = World(t.map, t.x, t.y)
    if not c or c ~= tc then return nil end
    for _, city in ipairs(built) do
        local me, it = LC.In(city, map, c, wx, wy), t.map == city.inside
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
