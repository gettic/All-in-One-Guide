-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Smart arrow hub. (2026-12-19) The old arrow (its own connector graph, walking search and stages) is gone: the new
-- arrow (Engine\Lead.lua with Walk, Footing, Ground) leads everywhere. What stays here is what the rest of the addon
-- shares: SR.Aim (asks Lead; straight when it has nothing), the "rooms" (polygons of caves, houses and the two
-- underground capitals, from Routes\Connectors.lua R lines), the way texts and SR.state (the way being led).
-- It only shows directions; inputs are the player's own map position, IsIndoors() and our static data (tos).
--   ns.SmartRoute.Aim(target, map, x, y) -> point, info   (info nil = point straight at the target)
--   ns.SmartRoute.RoomAt(map, x, y, indoors) -> room id | nil     .rooms[id]
--   ns.SmartRoute.Hint(point) -> text, .RouteText() -> "Abbey door > Goal", .Straight(target), .Reset()
local _, ns = ...
local SR = {
    rooms = {}, roomsByMap = {}, sources = {}, order = {}, dirty = false, problems = {},
    state = nil, straightFor = nil, stats = { plans = 0, polls = 0 },
}
ns.SmartRoute = SR

local sqrt, huge = math.sqrt, math.huge

-- Items of a plain list or a frozen pack list (proxies: no # / ipairs).
local function Items(list)
    local out, i = {}, 1
    if type(list) ~= "table" then return out end
    while list[i] ~= nil do
        out[i] = list[i]
        i = i + 1
    end
    return out
end

local function Num(v) return type(v) == "number" and v == v end

-- ------------------------------------------------------------------ data
-- Data stays as given until the first read (Build); a later Register marks it dirty again.
-- (speed fix 2026-12-05, login time) Routes\Connectors.lua hands its data over as one packed text (SR.Later): it is
-- unpacked on the first Build or the next Register, not at login. One record a line (tools\connectors.lua
-- CC.Compile), empty field = not set:
--   R id|map|flags|poly[|subzone]     poly "x,y" joined by ";"; flags i c g o = indoor, chain, grid, openRoofs true
--   (upper case = false); subzone = the room's place name (SR.Hint)
-- (older data may still have A / C / P lines: an A line starts an area, C and P lines are skipped)
SR.later = {}
local function Points2(s)
    local out = {}
    for a, b in s:gmatch("([^,;]+),([^,;]+)") do out[#out + 1] = { tonumber(a), tonumber(b) } end
    return out
end
local FLAGS = { i = "indoor", c = "chain", g = "grid", o = "openRoofs" }
local R_LINE = "^R ([^|]*)|([^|]*)|([^|]*)|([^|]*)|?(.*)$"
local function Unpack(text)
    local list, data, bad = {}, nil, 0
    for line in text:gmatch("[^\r\n]+") do
        local k = line:sub(1, 1)
        if k == "A" then
            data = { area = line:sub(3), rooms = {} }
            list[#list + 1] = data
        elseif k == "R" then
            if not data then
                data = { area = "rooms", rooms = {} }
                list[#list + 1] = data
            end
            local id, map, flags, poly, subzone = line:match(R_LINE)
            if id then
                local r = { id = id, map = tonumber(map), poly = Points2(poly) }
                if subzone ~= "" then r.subzone = subzone end
                for f in flags:gmatch(".") do
                    local key = FLAGS[f:lower()]
                    if key then r[key] = f == f:lower() end
                end
                data.rooms[#data.rooms + 1] = r
            else bad = bad + 1 end
        elseif k ~= "C" and k ~= "P" and k ~= "" then
            bad = bad + 1
        end
    end
    return list, bad
end
SR.Unpack = Unpack

local function Expand()
    if not SR.later[1] then return end
    local list = SR.later
    SR.later = {}
    for _, item in ipairs(list) do
        local ok, areas, bad = pcall(Unpack, item.text)
        if ok then for _, data in ipairs(areas) do SR.Register(data) end end
        -- (kept for Build's problem list)
        if not ok or bad > 0 then
            SR.unpackNotes[#SR.unpackNotes + 1] = "data " .. item.name .. ": " .. (ok and (bad .. " bad lines") or "not read")
        end
    end
end
SR.unpackNotes = {}
SR.Expand = Expand
function SR.Later(text, name)
    if type(text) ~= "string" then return false, "bad data" end
    SR.later[#SR.later + 1] = { text = text, name = type(name) == "string" and name or "data" }
    SR.dirty = true
    return true
end
function SR.Register(data)
    Expand()
    if type(data) ~= "table" or type(data.area) ~= "string" then return false, "bad data" end
    if not SR.sources[data.area] then SR.order[#SR.order + 1] = data.area end
    SR.sources[data.area] = data
    SR.dirty = true
    return true
end

local function Problem(text)
    if #SR.problems < 50 then SR.problems[#SR.problems + 1] = text end
end

-- a room's outline (x / y 0-1), made from its data on first read and kept
-- (and its box minx / maxx / miny / maxy, the same way: a room table stays at 8 fields until its map is walked)
local BOX = { minx = true, maxx = true, miny = true, maxy = true }
local RoomMeta = { __index = function(room, k)
    if k == "poly" then
        local poly = {}
        for i, p in ipairs(Items(rawget(room, "raw"))) do poly[i] = { p[1] / 100, p[2] / 100 } end
        rawset(room, "poly", poly)
        return poly
    elseif BOX[k] then
        local minx, maxx, miny, maxy = huge, -huge, huge, -huge
        for _, p in ipairs(Items(rawget(room, "raw"))) do
            local x, y = p[1] / 100, p[2] / 100
            if x < minx then minx = x end
            if x > maxx then maxx = x end
            if y < miny then miny = y end
            if y > maxy then maxy = y end
        end
        rawset(room, "minx", minx) rawset(room, "maxx", maxx) rawset(room, "miny", miny) rawset(room, "maxy", maxy)
        return rawget(room, k)
    end
    return nil
end }

-- Turns the registered data into rooms per map.
function SR.Build()
    Expand()
    SR.rooms, SR.roomsByMap, SR.problems = {}, {}, {}
    for _, text in ipairs(SR.unpackNotes) do Problem(text) end
    for _, area in ipairs(SR.order) do
        local data = SR.sources[area]
        for _, r in ipairs(Items(data.rooms)) do
            local ok = type(r) == "table" and type(r.id) == "string" and Num(r.map)
            local pts = ok and Items(r.poly) or {}
            local a = 0
            for i, p in ipairs(pts) do
                if type(p) == "table" and Num(p[1]) and Num(p[2]) then
                    local x, y = p[1] / 100, p[2] / 100
                    local q = pts[i % #pts + 1]
                    if type(q) == "table" and Num(q[1]) and Num(q[2]) then a = a + x * q[2] / 100 - q[1] / 100 * y end
                else ok = false end
            end
            if ok and #pts >= 3 then
                -- (round 15, memory) the outline (room.poly, x / y 0-1) is made from the data the first time it is
                -- read (RoomPoly): only the rooms by where you go ever need it
                -- (flags only when set: nil reads as false everywhere)
                local room = setmetatable({ id = r.id, map = r.map, indoor = r.indoor == true or nil,
                    chain = r.chain == true or nil, grid = r.grid == true or nil, openRoofs = r.openRoofs == true or nil,
                    area = math.abs(a) / 2, raw = r.poly }, RoomMeta)
                -- (routing K) its place name, only when it has one (the table stays at 8 fields otherwise - memory)
                if type(r.subzone) == "string" and r.subzone ~= "" then rawset(room, "subzone", r.subzone) end
                SR.rooms[r.id] = room
                local list = SR.roomsByMap[r.map] or {}
                list[#list + 1] = room
                SR.roomsByMap[r.map] = list
            else
                Problem("bad room in " .. area)
            end
        end
    end
    SR.built = (SR.built or 0) + 1
    SR.dirty = false
    return SR.problems
end

local function Ready()
    if SR.dirty or not SR.built then SR.Build() end
    return next(SR.rooms) ~= nil
end

function SR.Count()
    Ready()
    local r = 0
    for _ in pairs(SR.rooms) do r = r + 1 end
    return 0, r
end

-- ------------------------------------------------------------------ geometry
-- A point's world position, cached on the point (nodes never move; the Geo cache is shared and small).
local function World(p)
    if p.c == nil then
        local c, wx, wy = ns.Geo.World(p.map, p.x, p.y)
        p.c, p.wx, p.wy = c or false, wx, wy
    end
    if not p.c then return nil end
    return p.c, p.wx, p.wy
end

local function Yards(a, b)
    local ca, ax, ay = World(a)
    local cb, bx, by = World(b)
    if not ca or ca ~= cb then return nil end
    local dx, dy = bx - ax, by - ay
    return sqrt(dx * dx + dy * dy)
end
SR.Yards = Yards

local function InPoly(poly, x, y)
    local inside, j = false, #poly
    for i = 1, #poly do
        local xi, yi, xj, yj = poly[i][1], poly[i][2], poly[j][1], poly[j][2]
        if (yi > y) ~= (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi then inside = not inside end
        j = i
    end
    return inside
end
SR.InPoly = InPoly

-- The smallest room whose polygon holds the point. An indoor room needs indoors ~= false (nil = unknown, then
-- the polygon decides alone), but a whole city's (grid) only its map.
function SR.RoomAt(map, x, y, indoors)
    if not (Num(map) and Num(x) and Num(y)) then return nil end
    Ready()
    local best
    for _, r in ipairs(SR.roomsByMap[map] or {}) do
        -- (a whole city's room, grid: its own zone map tells you are in it, the flag doesn't - an open canal or
        -- square in the Undercity / Ironforge)
        if x >= r.minx and x <= r.maxx and y >= r.miny and y <= r.maxy and not (r.indoor and not r.grid and indoors == false)
            and InPoly(r.poly, x, y) and (not best or r.area < best.area) then
            best = r
        end
    end
    return best and best.id or nil
end

-- a world point as map 0-1 on `map` (zone maps are axis-aligned: map x follows world y, map y world x)
local function ToMap(map, c, wx, wy)
    if not Num(map) then return nil end
    local c0, x0, y0 = ns.Geo.World(map, 0, 0)
    local c1, x1, y1 = ns.Geo.World(map, 1, 1)
    if not c0 or c0 ~= c or c1 ~= c or x1 == x0 or y1 == y0 then return nil end
    return (wy - y0) / (y1 - y0), (wx - x0) / (x1 - x0)
end
SR.ToMap = ToMap

-- the dock pin of a route's own ride step (its leg's dock with a height, as TravelPick's docks): "dock:<leg>"
function SR.RidePin(t)
    if type(t) ~= "table" or t.type ~= "ride" or type(t.leg) ~= "string" then return nil end
    local T = ns.Travel
    local leg = T and type(T.Leg) == "table" and T.Leg[t.leg]
    return type(leg) == "table" and type(leg.dock) == "table" and type(leg.dock[5]) == "number" and ("dock:" .. t.leg) or nil
end

-- ------------------------------------------------------------------ following the route
function SR.On()
    local S = ns.Settings
    if not (S and S.Get) then return true end
    -- (2026-12-07) the arrow mode: straight doesn't lead (a save with the smart arrow off reads straight)
    if S.ArrowMode then return S.ArrowMode() ~= "straight" end
    return S.Get("smartArrow") ~= false
end

-- route length from the player along route from point i (nil when a leg can't be measured)
local function RouteLeft(route, i, player)
    local total = route[i] and Yards(player, route[i])
    if not total then return nil end
    for k = i, #route - 1 do
        local d = Yards(route[k], route[k + 1])
        if not d then return nil end
        total = total + d
    end
    return total
end
SR.RouteLeft = RouteLeft

-- Per position poll (the arrow's 0.25 s read): the point to aim at and what it is. info = nil means
-- "point straight at the target" (straight arrow, straight for this target, or the new arrow has no way there).
--   info = { via = true, point, hint, kind, left (via points left), goalYards (along the way), route }
function SR.Aim(t, map, x, y)
    if not (t and SR.On()) or SR.straightFor == t then return t, nil end
    if not (Num(map) and Num(x) and Num(y)) then return t, nil end
    SR.stats.polls = SR.stats.polls + 1
    local Ld = ns.Lead
    if Ld and Ld.On() then
        local a, v = Ld.Aim(t, map, x, y)
        if a then return a, v end
    end
    if SR.state and SR.state.lead then SR.state = nil end
    return t, nil
end

-- "Point straight at the goal" for this one target (arrow menu); a new target ends it.
function SR.Straight(t)
    SR.straightFor = t
    ns.Bus.Fire("SmartRouteChanged", "straight")
end

function SR.Reset()
    SR.state = nil
end

-- ------------------------------------------------------------------ texts
-- nxt = the route point after p (routing K, arrow extras A4): a lift ride says up / down (the two landings' heights)
-- and the other end's map name; a cave mouth whose next point is in a named room says "Into <place>". No name / no
-- height: the point's own text as before.
-- A place name used inside a sentence starts with a small article ("Into the Den", "down to the Barrens"); only a
-- whole leading word "The" / "A" / "An" changes, so "Theramore Isle" stays as it is. The one helper for every place
-- slot in a sentence (lift / cave hints here, Arrow "Go to {zone}" / "Stay aboard - to {place}", TravelPick's
-- fly / boat / zeppelin / tram / gossip / hearth lines); anything that is not a string comes back unchanged.
local ARTICLE = { The = "the", A = "a", An = "an" }
function SR.InSentence(place)
    if type(place) ~= "string" then return place end
    local w, rest = place:match("^(%a+)( .+)$")
    if w and ARTICLE[w] then return ARTICLE[w] .. rest end
    return place
end

function SR.Hint(p, nxt)
    local L = ns.L
    if type(p) ~= "table" then return nil end
    if type(nxt) == "table" and ns.U and ns.U.Fill then
        if p.kind == "lift" and nxt.kind == "lift" and Num(p.z) and Num(nxt.z) and p.z ~= nxt.z then
            local up = nxt.z > p.z
            local place = nxt.map ~= p.map and ns.Compat and ns.Compat.MapName and ns.Compat.MapName(nxt.map) or nil
            if type(place) == "string" and place ~= "" and L.VIA_LIFT_UP then
                return ns.U.Fill(up and L.VIA_LIFT_UP or L.VIA_LIFT_DOWN, { place = SR.InSentence(place) })
            end
            if L.VIA_LIFT_UP_HERE then return up and L.VIA_LIFT_UP_HERE or L.VIA_LIFT_DOWN_HERE end
        elseif p.kind == "cave" and nxt.room and nxt.room ~= p.room and L.VIA_CAVE_INTO then
            local r = SR.rooms and SR.rooms[nxt.room]
            local place = r and rawget(r, "subzone")
            if type(place) == "string" and place ~= "" then return ns.U.Fill(L.VIA_CAVE_INTO, { place = SR.InSentence(place) }) end
        end
    end
    local en = ns.Locale and ns.Locale.en or {}
    if p.hint and en[p.hint] ~= nil then return L[p.hint] end
    local key = "VIA_KIND_" .. (p.kind or "path"):upper()
    if en[key] ~= nil then return L[key] end
    return L.VIA_KIND_PATH
end

-- "Abbey door > Yard > Goal" for the arrow's tooltip (from the current point on).
SR.ROUTE_PARTS = 4
function SR.RouteText()
    local st = SR.state
    if not st or not st.route then return nil end
    -- (beta.5 look check #1) a part equal to the one before is skipped (a tower ramp's 20 points, "Go around" at every
    -- live turn); at most SR.ROUTE_PARTS parts, then "..." before the goal
    local parts, goal = {}, nil
    for k = st.i, #st.route do
        local p = st.route[k]
        if p.goal then goal = ns.L.VIA_GOAL break end
        local h = SR.Hint(p, st.route[k + 1])
        if h ~= parts[#parts] then parts[#parts + 1] = h end
    end
    if #parts > SR.ROUTE_PARTS then
        for k = #parts, SR.ROUTE_PARTS + 1, -1 do parts[k] = nil end
        parts[#parts + 1] = "..."
    end
    if goal then parts[#parts + 1] = goal end
    if #parts < 2 then return nil end
    return table.concat(parts, " > ")
end

if ns.Bus and ns.Bus.On then
    ns.Bus.On("SettingsChanged", SR, function(_, key) if key == "smartArrow" or key == "arrowMode" then SR.Reset() end end, "ui", 70)
end
