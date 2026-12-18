-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Smart arrow (v0.2): leads the arrow through doors, cave mouths, ramps, gates and paths instead of a straight
-- line. The game has no pathfinding, so all routing comes from our own data: connector points ("nodes") joined
-- by walkable links, and "rooms" (polygons you can only leave through a connector). It only shows directions:
-- it never moves the player, and it never reads combat or unit data (tos check 2026-11-25). Inputs are the
-- player's own map position, IsIndoors() (a hint next to the polygons, never alone) and our static data; since
-- v0.3.1 P5 also whether you are in combat (Compat InCombat), only to keep the arrow as before then (tos guard).
--   ns.SmartRoute.Register(data)                 data = { area, connectors = {...}, rooms = {...} } (x / y in %)
--   ns.SmartRoute.Aim(target, map, x, y) -> point, info   (info nil = point straight at the target)
--   ns.SmartRoute.Plan(target, map, x, y, indoors, fromRoom) -> route list, why (fromRoom: a NearRoom snap)
--   ns.SmartRoute.RoomAt(map, x, y, indoors) -> room id | nil
--   ns.SmartRoute.NearRoom(map, x, y, yards, prefer) -> the nearest indoor room id within yards | nil
--   ns.SmartRoute.Hint(point) -> text, .RouteText() -> "Abbey door > Goal", .Straight(target), .Reset()
-- Setting smartArrow off (or the "point straight" choice for one target) = the old arrow exactly.
local _, ns = ...
local SR = {
    nodes = {}, rooms = {}, roomsByMap = {}, sources = {}, order = {}, dirty = false, problems = {},
    state = nil, straightFor = nil, stats = { plans = 0, polls = 0 },
    OFF_YARDS = 40,     -- off the planned leg by more than this ...
    OFF_POLLS = 2,      -- ... for this many polls in a row = re-plan
    OFF_EVERY = 5,      -- but at most once per 5 s while off-route
    PASS_SLACK = 2,     -- yards of slack for "walked past the point" (corner cut)
    ROOM_POLLS = 2,     -- a room change off the route must hold this many polls in a row before a re-plan ...
    ROOM_EVERY = 2,     -- ... and such re-plans come at most once per 2 s (doorway flicker)
    SNAP_YARDS = 12,    -- the game says indoors but no outline holds you: the nearest indoor room this close ...
    SNAP_FRESH = 4,     -- ... (only this close with no plan yet)
    SNAP_EXIT = 4,     -- ... unless you stand in its way out to the open (half the door pair + this many yards)
    HOLD_YARDS = 8,     -- a room the route already left doesn't pull you back while you're this close to the leg
    JOIN_YARDS = 50,    -- a baked walk (step `walk`) is joined only from this close to its line (else: as before)
    -- reach radius by kind (yards) when a connector has no r
    RADIUS = { door = 3, stairs = 3, cave = 5, ramp = 5, tram = 5, gate = 6, bridge = 6, path = 10, lift = 5, portal = 5 },
    -- walking cost factor by kind (either end of a link)
    FACTOR = { stairs = 1.2, ramp = 1.2 },
    KINDS = { "door", "cave", "ramp", "bridge", "gate", "tram", "path", "stairs", "lift", "portal" },
    LIFT_OFF = 15,      -- a lift's far landing on the same map counts as reached once you are this far from the shaft
    STACK_SLACK = 15,   -- a stacked walk is joined at the first piece within this much of the nearest one
    -- v0.3.1 P5 (back to the walk): farther than this from the piece you join, the arrow first leads to the nearest
    -- spot on it (the "foot"), never in combat (tos: no new behaviour in combat)
    FOOT_YARDS = 12,
    TWIN_YARDS = 3,     -- a stacked walk's point this close with no point of another floor as close = your floor
    OFF_WALK_YARDS = 20, -- on a walk, off the leg by more than this (2 polls) = re-plan (out of combat) ...
    OFF_WALK_EVERY = 3,  -- ... at most once per 3 s (tos cap)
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
-- Data stays as given until the first plan (Build); a later Register marks it dirty again.
-- (speed fix 2026-12-05, login time) Routes\Connectors.lua hands its data over as one packed text (SR.Later): it is
-- unpacked into the same Register calls on the first Build or the next Register, not at login (a Lua table of the
-- same data cost 0.6 ms to compile at every login). Same tables, same order. One record a line (tools\connectors.lua
-- CC.Compile), empty field = not set:
--   A area | C id|map|x|y|r|kind|hint|inside|oneWay|links[|z] | R id|map|flags|poly[|subzone] |
--   P id|map|r|hint|hintDown|upLead|pins|points|down   (routing K: z = a lift's landing height, subzone = a room's
--   place name, both for SR.Hint; older data without them still reads)
--   links "to" or (a link table) "to:[cost][!]" (! = oneWay) joined by ","; points "x,y" (ramp down "x,y,z") joined by
--   ";"; pins joined by ",";
--   booleans 1 / 0; room flags: i c g o = indoor, chain, grid, openRoofs true (upper case = false)
SR.later = {}
local function Str(s) return s ~= "" and s or nil end
local function Bool(s) if s == "1" then return true elseif s == "0" then return false end return nil end
local function Points2(s)
    local out = {}
    for a, b in s:gmatch("([^,;]+),([^,;]+)") do out[#out + 1] = { tonumber(a), tonumber(b) } end
    return out
end
local function Points(s)
    local out = {}
    for p in s:gmatch("[^;]+") do
        local a, b, c = p:match("^([^,]*),([^,]*),?(.*)$")
        out[#out + 1] = c ~= "" and { tonumber(a), tonumber(b), tonumber(c) } or { tonumber(a), tonumber(b) }
    end
    return out
end
local FLAGS = { i = "indoor", c = "chain", g = "grid", o = "openRoofs" }
local C_LINE = "^C " .. ("([^|]*)|"):rep(9) .. "([^|]*)|?(.*)$"
local R_LINE = "^R ([^|]*)|([^|]*)|([^|]*)|([^|]*)|?(.*)$"
local P_LINE = "^P " .. ("([^|]*)|"):rep(8) .. "(.*)$"
local function Unpack(text)
    local list, data, bad = {}, nil, 0
    for line in text:gmatch("[^\r\n]+") do
        local k = line:sub(1, 1)
        if k == "A" then
            data = { area = line:sub(3), connectors = {}, rooms = {} }
            list[#list + 1] = data
        elseif k == "C" and data then
            local id, map, x, y, r, kind, hint, inside, oneWay, links, z = line:match(C_LINE)
            if id then
                -- (only the fields that are set: a table made with empty keys holds twice the room - memory)
                local c = { id = id, map = tonumber(map), x = tonumber(x), y = tonumber(y) }
                if r ~= "" then c.r = tonumber(r) end
                if z ~= "" then c.z = tonumber(z) end
                c.kind, c.hint, c.inside, c.oneWay = Str(kind), Str(hint), Str(inside), Bool(oneWay)
                if links ~= "" then
                    local l = {}
                    for item in links:gmatch("[^,]+") do
                        local to, colon, cost, one = item:match("^([^:!]*)(:?)([^!]*)(!?)$")
                        if colon == "" then l[#l + 1] = to
                        else
                            local lt = { to }
                            lt.cost = tonumber(cost)
                            if one == "!" then lt.oneWay = true end
                            l[#l + 1] = lt
                        end
                    end
                    c.link = l
                end
                data.connectors[#data.connectors + 1] = c
            else bad = bad + 1 end
        elseif k == "R" and data then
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
        elseif k == "P" and data then
            local id, map, r, hint, hintDown, upLead, pins, pts, down = line:match(P_LINE)
            if id then
                local rp = { id = id, map = tonumber(map), pins = {}, points = Points2(pts) }
                rp.r, rp.hint, rp.hintDown, rp.upLead = tonumber(r), Str(hint), Str(hintDown), Bool(upLead)
                if down ~= "" then rp.down = Points(down) end
                for pin in pins:gmatch("[^,]+") do rp.pins[#rp.pins + 1] = pin end
                data.ramps = data.ramps or {}
                data.ramps[#data.ramps + 1] = rp
            else bad = bad + 1 end
        elseif k ~= "" then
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

-- (round 18, memory) SR.adj[from] is one flat list { to1, cost1, to2, cost2, ... } (cost false = by distance),
-- not a table per link: read it with `for i = 1, #l, 2 do local to, cost = l[i], l[i + 1] ... end`
local function AddEdge(adj, from, to, cost)
    local list = adj[from]
    if not list then list = {} adj[from] = list end
    for i = 1, #list, 2 do
        if list[i] == to then
            if cost then list[i + 1] = cost end
            return
        end
    end
    list[#list + 1] = to
    list[#list + 1] = cost or false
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

-- Turns the registered data into nodes (x / y 0-1), rooms per map and the link list (both ways unless oneWay).
function SR.Build()
    Expand()
    SR.nodes, SR.rooms, SR.roomsByMap, SR.adj, SR.problems, SR.ramps = {}, {}, {}, {}, {}, {}
    for _, text in ipairs(SR.unpackNotes) do Problem(text) end
    local byInside = {}
    for _, area in ipairs(SR.order) do
        local data = SR.sources[area]
        for _, c in ipairs(Items(data.connectors)) do
            if type(c) == "table" and type(c.id) == "string" and Num(c.map) and Num(c.x) and Num(c.y) then
                if SR.nodes[c.id] then Problem("duplicate connector " .. c.id) end
                local kind = SR.RADIUS[c.kind] and c.kind or "path"
                SR.nodes[c.id] = { id = c.id, map = c.map, x = c.x / 100, y = c.y / 100, kind = kind,
                    r = Num(c.r) and c.r or SR.RADIUS[kind], hint = type(c.hint) == "string" and c.hint or nil,
                    inside = type(c.inside) == "string" and c.inside or nil, src = c, area = area,
                    z = kind == "lift" and Num(c.z) and c.z or nil }
            else
                Problem("bad connector in " .. area)
            end
        end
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
        -- (round 16) tower ramps: points foot first (x / y 0-1), the dock pins on its top
        for _, rp in ipairs(Items(data.ramps)) do
            local pts, pins, down = {}, {}, {}
            for _, p in ipairs(type(rp) == "table" and Items(rp.points) or {}) do
                if type(p) == "table" and Num(p[1]) and Num(p[2]) then pts[#pts + 1] = { p[1] / 100, p[2] / 100 } end
            end
            -- (the way down, top first: a walker's steps down can differ from the ones up; none = no lead down)
            for _, p in ipairs(type(rp) == "table" and Items(rp.down) or {}) do
                -- (round 21: with its height, when given - LivePlan starts down at the platform point nearest you)
                if type(p) == "table" and Num(p[1]) and Num(p[2]) then down[#down + 1] = { p[1] / 100, p[2] / 100, Num(p[3]) and p[3] or nil } end
            end
            -- (phase 11) stairs up to an NPC's floor: pins "npc:<id>" (a building's upper floor, a raised platform)
            local stairs
            for _, pin in ipairs(type(rp) == "table" and Items(rp.pins) or {}) do
                if type(pin) == "string" then
                    pins[pin] = true
                    if pin:sub(1, 4) == "npc:" then stairs = true end
                end
            end
            if type(rp) == "table" and type(rp.id) == "string" and Num(rp.map) and #pts >= 2 then
                SR.ramps[#SR.ramps + 1] = { id = rp.id, map = rp.map, pts = pts, pins = pins, down = down[2] and down or nil,
                    r = Num(rp.r) and rp.r or nil, hint = type(rp.hint) == "string" and rp.hint or nil,
                    hintDown = type(rp.hintDown) == "string" and rp.hintDown or nil,
                    noUp = rp.upLead == false or nil,   -- (round 18: a lead down only)
                    stairs = stairs }
            else
                Problem("bad ramp in " .. area)
            end
        end
    end
    -- (2026-12-07) in id order: the edge lists come out the same in every session (pairs() order follows table
    -- addresses), so nothing that takes a first edge can differ between runs
    local nodeIds = {}
    for id in pairs(SR.nodes) do nodeIds[#nodeIds + 1] = id end
    table.sort(nodeIds)
    for _, id in ipairs(nodeIds) do
        local n = SR.nodes[id]
        for _, l in ipairs(Items(n.src.link)) do
            local to, cost, oneWay = l, nil, n.src.oneWay == true
            if type(l) == "table" then to, cost, oneWay = l[1] or l.id, l.cost, oneWay or l.oneWay == true end
            if type(to) == "string" and SR.nodes[to] and to ~= id then
                cost = Num(cost) and cost > 0 and cost or nil
                AddEdge(SR.adj, id, to, cost)
                if not oneWay then AddEdge(SR.adj, to, id, cost) end
            else
                Problem("link " .. id .. " -> " .. tostring(to))
            end
        end
        if n.inside and not SR.rooms[n.inside] then Problem("room " .. n.inside .. " of " .. id) end
        local key = n.inside or ""
        byInside[key] = byInside[key] or {}
        byInside[key][#byInside[key] + 1] = n
    end
    -- nodes per room ("" = outdoors), sorted by id so plans don't depend on table order
    for _, list in pairs(byInside) do table.sort(list, function(a, b) return a.id < b.id end) end
    SR.byInside = byInside
    SR.built = (SR.built or 0) + 1   -- cached walk lines (WalkLine) from an older build are made again
    SR.dirty = false
    SR.state = nil
    return SR.problems
end

local function Ready()
    if SR.dirty or not SR.adj then SR.Build() end
    return next(SR.nodes) ~= nil
end

function SR.Count()
    Ready()
    local n, r = 0, 0
    for _ in pairs(SR.nodes) do n = n + 1 end
    for _ in pairs(SR.rooms) do r = r + 1 end
    return n, r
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

-- Yards from p (map x / y 0-1) to a room's outline, 0 inside; nil when it can't be measured.
local function RoomYards(r, map, x, y)
    if InPoly(r.poly, x, y) then return 0 end
    local c, px, py = ns.Geo.World(map, x, y)
    if not c then return nil end
    if not r.wpoly then
        r.wpoly = {}
        for i, q in ipairs(r.poly) do
            local cq, qx, qy = ns.Geo.World(r.map, q[1], q[2])
            r.wpoly[i] = cq and { cq, qx, qy } or false
        end
    end
    local best
    for i = 1, #r.wpoly do
        local a, b = r.wpoly[i], r.wpoly[i % #r.wpoly + 1]
        if a and b and a[1] == c and b[1] == c then
            local vx, vy = b[2] - a[2], b[3] - a[3]
            local len2 = vx * vx + vy * vy
            local u = len2 > 0 and math.max(0, math.min(1, ((px - a[2]) * vx + (py - a[3]) * vy) / len2)) or 0
            local dx, dy = px - (a[2] + u * vx), py - (a[3] + u * vy)
            local d = sqrt(dx * dx + dy * dy)
            if not best or d < best then best = d end
        end
    end
    return best
end
-- The game says indoors but no indoor outline holds the point (our outlines are rough, bug 2026-11-27 "it stops
-- working in the middle of the room"): the nearest indoor room on this map within `yards`; `prefer` (the room
-- you were in) wins when it is that close too. A room is skipped while you stand in one of its ways out to the
-- open (within half the pair's length + SNAP_EXIT yards of the middle between its inside point and the outside
-- point it links to): that's someone stepping out of its door while the indoor flag still lags.
local function NearExit(r, map, x, y)
    local p = { map = map, x = x, y = y }
    for _, n in ipairs(SR.byInside and SR.byInside[r.id] or {}) do
        local l = SR.adj and SR.adj[n.id] or {}
        for i = 1, #l, 2 do
            local o = SR.nodes[l[i]]
            local orr = o and o.inside and SR.rooms[o.inside]
            if o and o.map == n.map and (not orr or not orr.indoor) then
                local len = Yards(n, o)
                local d = len and Yards(p, { map = n.map, x = (n.x + o.x) / 2, y = (n.y + o.y) / 2 })
                if d and d <= len / 2 + SR.SNAP_EXIT then return true end
            end
        end
    end
    return false
end

function SR.NearRoom(map, x, y, yards, prefer)
    if not (Num(map) and Num(x) and Num(y)) then return nil end
    Ready()
    local best, bestD
    for _, r in ipairs(SR.roomsByMap[map] or {}) do
        if r.indoor then
            local d = RoomYards(r, map, x, y)
            if d and d <= yards and (d == 0 or not NearExit(r, map, x, y)) then
                if r.id == prefer then return r.id end
                if not bestD or d < bestD then best, bestD = r.id, d end
            end
        end
    end
    return best
end

-- ------------------------------------------------------------------ planning
local function Point(n)
    return { id = n.id, map = n.map, x = n.x, y = n.y, r = n.r, kind = n.kind, hint = n.hint, room = n.inside,
        via = true, c = n.c, wx = n.wx, wy = n.wy, z = n.z }
end
SR.Point = Point

local function GoalPoint(t, room)
    return { map = t.map, x = t.x, y = t.y, r = t.r, room = room, goal = true, pin = t.pin or SR.RidePin(t),
        npc = t.type ~= "objective" and tonumber(t.npc) or nil }
end

local function Linked(a, b)
    local l = SR.adj and SR.adj[a] or {}
    for i = 1, #l, 2 do
        if l[i] == b then return true end
    end
    return false
end

-- A door (cave mouth, gate) is two linked points, one on each side of the wall, often 10-35 yards apart. Aiming
-- at the near one led to a spot in front of the door (and to its side when you came at an angle), and it only
-- counted within its 3-5 yd radius, so walking straight to the door kept the arrow pointing beside it. The arrow
-- now aims at the doorway itself: the middle between the two points (same map), with the near point's radius.
-- The node's own data is untouched (planning still uses it); only this route's aim point moves.
-- Stairs are not doorways: the bottom and the top of a flight (a landing, a turn) are each a point to walk to
-- (bug 2026-11-27, Deathknell crypt: "i want way points on the stairs").
-- A live walk that ends at a door's outer point (round 10, Stormwind Cathedral: the walk ended beside the outer point
-- and the middle lay past a wall corner) keeps the pair as two points: the outer one the walk leads to, then the inner
-- one straight through the doorway (`keep` = that outer point's index).
local function Doorways(route, keep)
    for k = 1, #route - 1 do
        local a, b = route[k], route[k + 1]
        if a.id and b.id and not a.door and a.kind ~= "stairs" and a.room ~= b.room and a.map == b.map
            and Linked(a.id, b.id) and k ~= keep then
            a.x, a.y, a.door = (a.x + b.x) / 2, (a.y + b.y) / 2, true
            a.c, a.wx, a.wy = nil, nil, nil
        end
    end
    -- v0.3.1 P4: a ride (tram, portal, a walk's lift / portal far landing) is no walking leg: marked so the path line
    -- doesn't draw a line over the land between its two ends
    for k = 2, #route do
        local a, b = route[k - 1], route[k]
        -- a lift of the graph between two maps (both landings often right over each other): its far landing is
        -- held until you are on its map, as a baked walk's (Aim)
        if not b.gapFar and a.id and b.id and a.kind == "lift" and b.kind == "lift" and a.map ~= b.map
            and Linked(a.id, b.id) then
            b.gapFar, b.gapFrom = true, a
        end
        if b.gapFar or (a.id and b.id and (a.kind == "tram" or a.kind == "portal") and a.kind == b.kind
            and Linked(a.id, b.id)) then
            b.ride = true
        end
    end
    return route
end
SR.Doorways = Doorways

-- A step's own `via` list: connector ids or inline points { map, x, y (%), hint }.
local function ForcedRoute(t, goalRoom)
    local route = {}
    for _, v in ipairs(Items(t.via)) do
        if type(v) == "string" and SR.nodes[v] then
            route[#route + 1] = Point(SR.nodes[v])
        elseif type(v) == "table" and Num(v.map) and Num(v.x) and Num(v.y) then
            local kind = SR.RADIUS[v.kind] and v.kind or "path"
            route[#route + 1] = { map = v.map, x = v.x / 100, y = v.y / 100, r = Num(v.r) and v.r or SR.RADIUS[kind],
                kind = kind, hint = type(v.hint) == "string" and v.hint or nil, via = true }
        end
    end
    route[#route + 1] = GoalPoint(t, goalRoom)
    return Doorways(route)
end

-- A step's baked `walk` (v0.3.1, tools\import\walkbake.lua): the leg's start (where the step before is), then the
-- points of the real walk round fences, cliffs and water, then the goal. A point's hint key is written only where it
-- changes, so each point carries the last one on (from "go around"). The player joins at the nearest piece of that
-- line and is led to the end of that piece; farther than JOIN_YARDS from all of it (you came another way, skipped
-- steps, wandered off) there is no walk route and the arrow plans as before.
-- v0.3.1 P2: a walk may also hold connector ids, always as a linked pair (a lift, portal or tram on the way: a gap
-- in the walking grid); the pair's second point is the far landing (gapFar, gapFrom = the first). A point may carry
-- a floor number (a walk that passes over or under itself: Undercity's rings, Orgrimmar's Cleft): such a walk is
-- "stacked", and as the game gives no height, the arrow then joins it in walking order. Every point keeps its
-- place in the line (wi). Returns line, stacked.
local lines = setmetatable({}, { __mode = "k" })   -- P6: target -> its walk line, built once (cleared by Build)
local function WalkLine(t)
    local hit = lines[t]
    if hit and hit.walk == t.walk and hit.built == SR.built then return hit.line, hit.stacked end
    local line, hint, stacked, pend = {}, "VIA_WALK_AROUND", false, nil
    for _, v in ipairs(Items(t.walk)) do
        if type(v) == "table" and Num(v.map) and Num(v.x) and Num(v.y) then
            if type(v.hint) == "string" then hint = v.hint end
            if Num(v.floor) then stacked = true end
            line[#line + 1] = { map = v.map, x = v.x / 100, y = v.y / 100, r = SR.RADIUS.path, kind = "path",
                hint = hint, via = true, walk = true, floor = v.floor, wi = #line + 1 }
            pend = nil
        elseif type(v) == "string" and SR.nodes[v] then
            local pt = Point(SR.nodes[v])
            pt.wi = #line + 1
            if pend then
                pt.gapFar, pt.gapFrom, pend = true, pend, nil
            else
                pend = pt
            end
            line[#line + 1] = pt
        end
    end
    if #line < 2 then line, stacked = nil, nil end
    lines[t] = { walk = t.walk, built = SR.built, line = line, stacked = stacked }
    return line, stacked
end

-- The index in line .. goal of the point to walk to from p, or nil when p is more than JOIN_YARDS from the line.
-- goal = nil: the line's own pieces only. minK: no piece before it (a stacked walk is joined in walking order).
-- stacked: the first piece in reach rather than the nearest (a piece on another floor may lie right above you).
-- A lift between two maps splits the line: you join the side your map is on. Never past a lift's far landing from
-- the near side: its first point instead.
-- P5: every walk point within TWIN_YARDS of p is on one floor (none of another floor right above / below it), so p
-- is on that floor and the nearest piece is the right one (the 21 "reload on a floor point" fails of P2).
local function OneFloorAt(all, p)
    local seen, fl = false, nil
    for _, v in ipairs(all) do
        if v.walk then
            local d = Yards(p, v)
            if d and d <= SR.TWIN_YARDS then
                if seen and v.floor ~= fl then return false end
                seen, fl = true, v.floor
            end
        end
    end
    return seen
end

local function JoinIndex(line, goal, p, minK, stacked)
    local cp, px, py = World(p)
    if not cp then return nil end
    local all = {}
    for k = 1, #line do all[k] = line[k] end
    if goal then all[#all + 1] = goal end
    local lo, hi = math.max(1, (minK or 1) - 1), #all - 1
    for k = 1, #all do
        local v = all[k]
        if v.gapFar and v.gapFrom and v.gapFrom.map ~= v.map then
            if p.map == v.gapFrom.map and k - 1 < hi then hi = k - 1
            elseif p.map == v.map and k > lo then lo = k end
        end
    end
    local d = {}
    local best, bestD
    for k = lo, hi do
        local ca, ax, ay = World(all[k])
        local cb, bx, by = World(all[k + 1])
        if ca and ca == cp and cb == cp then
            local vx, vy = bx - ax, by - ay
            local len2 = vx * vx + vy * vy
            local u = len2 > 0 and ((px - ax) * vx + (py - ay) * vy) / len2 or 0
            u = math.max(0, math.min(1, u))
            local dx, dy = px - (ax + u * vx), py - (ay + u * vy)
            d[k] = sqrt(dx * dx + dy * dy)
            -- ties go to the piece further on
            if not bestD or d[k] <= bestD then best, bestD = k + 1, d[k] end
        end
    end
    if not best or bestD > SR.JOIN_YARDS then return nil end
    if stacked and not OneFloorAt(all, p) then
        for k = lo, hi do
            if d[k] and d[k] <= math.min(SR.JOIN_YARDS, bestD + SR.STACK_SLACK) then best = k + 1 break end
        end
    end
    local v = all[best]
    if v and v.gapFar and v.gapFrom and not (v.gapFrom.map ~= v.map and p.map == v.map) then best = best - 1 end
    return best
end
SR.JoinIndex = JoinIndex

-- The room the line runs through at index k (nil = outdoors): a connector's own, else the room outline holding it.
local function LineRoom(line, k)
    local v = line[k]
    if not v then return nil end
    if v.id then return v.room end
    return SR.RoomAt(v.map, v.x, v.y, nil)
end

-- The walk route from (map, x, y): points from the join on, then the goal. A player in a building / cave (a room
-- that isn't `grid`) is first led out by the connectors (graph) and joins the walk from the last door point; a
-- walk that ends at a building's way in goes on inside by the connectors. In a `grid` room (a city) the walk itself
-- leads (P2). minK: see JoinIndex.
local function InCombat()
    local Co = ns.Compat
    return Co ~= nil and type(Co.InCombat) == "function" and Co.InCombat() == true
end

-- P5, back to the walk (the "foot rule"): from more than FOOT_YARDS off the piece you join (line[j - 1] -> line[j] /
-- the goal), the arrow first leads to the nearest spot on that piece, not straight to its end (that line can cross
-- the fence or cliff the walk goes round). Not in combat (tos), not on a ride, not when that spot is the piece's end.
local function Foot(line, goal, p, j)
    local a, b = line[j - 1], line[j] or goal
    if not (a and b) or b.gapFar or InCombat() then return nil end
    local cp, px, py = World(p)
    local ca, ax, ay = World(a)
    local cb, bx, by = World(b)
    if not (cp and ca == cp and cb == cp) then return nil end
    local vx, vy = bx - ax, by - ay
    local len2 = vx * vx + vy * vy
    local u = len2 > 0 and math.max(0, math.min(1, ((px - ax) * vx + (py - ay) * vy) / len2)) or 0
    local fx, fy = ax + u * vx, ay + u * vy
    if sqrt((px - fx) ^ 2 + (py - fy) ^ 2) <= SR.FOOT_YARDS then return nil end
    if (1 - u) * sqrt(len2) < SR.RADIUS.path then return nil end
    local m
    if a.map == b.map then
        m = { map = a.map, x = a.x + u * (b.x - a.x), y = a.y + u * (b.y - a.y) }
    else
        local e = u < 0.5 and a or b
        m = { map = e.map, x = e.x, y = e.y }
    end
    m.r, m.kind, m.hint, m.via, m.walk, m.foot = SR.RADIUS.path, "path", "VIA_WALK_REJOIN", true, true, true
    m.floor, m.wi = a.floor, a.wi
    return m
end
SR.Foot = Foot

local function WalkRoute(t, map, x, y, startRoom, goalRoom, dijkstra, minK)
    local line, stacked = WalkLine(t)
    if not line then return nil end
    local goal = GoalPoint(t, goalRoom)
    local sRoom, gRoom = startRoom and SR.rooms[startRoom], goalRoom and SR.rooms[goalRoom]
    local handStart, handGoal = sRoom and not sRoom.grid, gRoom and not gRoom.grid
    if handGoal and startRoom == goalRoom then return nil end
    local route, from = {}, { map = map, x = x, y = y }
    if handStart then
        if not dijkstra then return nil end
        local ids = dijkstra({ map = map, x = x, y = y }, handGoal and line[#line] or goal, startRoom, LineRoom(line, 2))
        if not ids then return nil end
        for _, id in ipairs(ids) do route[#route + 1] = Point(SR.nodes[id]) end
        from = route[#route]
        -- (2026-12-07, phase 9: Auberdine's inn, dks-ti-957 - a walk baked from inside the building joined from its
        -- door, and its foot point led back in through the wall) led out of the room by its doors: the walk is joined
        -- only on its pieces outside that room
        local k0 = 1
        while line[k0] and LineRoom(line, k0) == startRoom do k0 = k0 + 1 end
        if k0 > 1 and line[k0 + 1] then minK = math.max(minK or 1, k0 + 1) end
    end
    local j = JoinIndex(line, not handGoal and goal or nil, from, minK, stacked)
    if not j then return nil end
    -- (a spawn spot's walk starts at the spot before it, which you only reach within its ARRIVE radius: no foot
    -- back to that spot, t.noFoot; Engine\Spots.lua)
    local foot = not t.noFoot and Foot(line, not handGoal and goal or nil, from, j)
    if foot then route[#route + 1] = foot end
    for k = j, #line do route[#route + 1] = line[k] end
    if handGoal then
        if not dijkstra then return nil end
        local last = line[#line]
        local ids = dijkstra(last, goal, LineRoom(line, #line), goalRoom)
        if not ids then return nil end
        for _, id in ipairs(ids) do route[#route + 1] = Point(SR.nodes[id]) end
    end
    route[#route + 1] = goal
    -- the walk's end (or start) at a building is the door's own spot (baked as a plain point): the connector there
    -- leads instead, with its id and hint ("Through the door")
    for k = #route - 1, 2, -1 do
        local a, b = route[k - 1], route[k]
        if a and b and a ~= goal and b ~= goal and (a.id == nil) ~= (b.id == nil) then
            local d = Yards(a, b)
            if d and d < 1 then table.remove(route, a.id and k or k - 1) end
        end
    end
    -- a walk point close to the one before or after (a turn on stairs, a short switchback) is reached only near it,
    -- so it is never skipped from the point before
    for k = 1, #route - 1 do
        local v = route[k]
        if v.walk then
            local d = Yards(v, route[k + 1])
            local b = k > 1 and Yards(route[k - 1], v) or (k == 1 and j > 1 and Yards(line[j - 1], v)) or nil
            if b and (not d or b < d) then d = b end
            if d then v.r = math.max(3, math.min(SR.RADIUS.path, d / 2)) end
        end
    end
    return Doorways(route)
end

-- Where the player joins the graph: every node of the player's room, each at its straight distance. A `chain`
-- room (a stairwell: its points are walked in order, a straight line to a later one would cut through a wall)
-- joins at the nearest leg between two of its own points instead: before the leg's first point only that point,
-- past its last only that one, else both, each at the distance along the leg (so the way on wins).
local function StartLinks(start, startRoom)
    local out = {}
    local list = SR.byInside[startRoom or ""] or {}
    local room = startRoom and SR.rooms[startRoom]
    if room and room.chain then
        local cs, sx, sy = World(start)
        local best
        for _, a in ipairs(list) do
            local l = SR.adj[a.id] or {}
            for i = 1, #l, 2 do
                local b = SR.nodes[l[i]]
                local ca, ax, ay = World(a)
                local cb, bx, by = World(b)
                if b.inside == startRoom and cs and ca == cs and cb == cs then
                    local vx, vy = bx - ax, by - ay
                    local len = sqrt(vx * vx + vy * vy)
                    local u = len > 0 and ((sx - ax) * vx + (sy - ay) * vy) / (len * len) or 0
                    local cu = math.max(0, math.min(1, u))
                    local dx, dy = sx - (ax + cu * vx), sy - (ay + cu * vy)
                    local d = sqrt(dx * dx + dy * dy)
                    if not best or d < best.d then best = { d = d, u = u, a = a, b = b, len = len } end
                end
            end
        end
        if best then
            if best.u <= 0 then
                out[best.a.id] = Yards(start, best.a)
            elseif best.u >= 1 then
                out[best.b.id] = Yards(start, best.b)
            else
                out[best.a.id] = best.d + best.u * best.len
                out[best.b.id] = best.d + (1 - best.u) * best.len
            end
            return out
        end
    end
    for _, n in ipairs(list) do out[n.id] = Yards(start, n) end
    return out
end

-- Plain Dijkstra. Start = the player, joined to the player's room ("" = outdoors) by StartLinks; goal linked from
-- every node of the goal's room.
-- (2026-12-10: a binary heap on (dist, id) instead of a linear scan of the open set with pairs() per node - O(n^2)
-- in pairs calls: with every outdoor node start-linked the re-plan was 13-15 ms in the shuffled-pairs test run against
-- its 0.5 ms budget. Same pick as the scan: the lowest dist, ties by the lower id; stale heap entries are skipped.)
local function Dijkstra(start, goal, startRoom, goalRoom)
    local dist, prev, done = {}, {}, {}
    local open = {}
    local hd, hi, hn = {}, {}, 0
    local function Less(d1, i1, d2, i2) return d1 < d2 or (d1 == d2 and i1 < i2) end
    local function HPush(id, d)
        hn = hn + 1
        local k = hn
        while k > 1 do
            local p = math.floor(k / 2)
            if not Less(d, id, hd[p], hi[p]) then break end
            hd[k], hi[k] = hd[p], hi[p]
            k = p
        end
        hd[k], hi[k] = d, id
    end
    local function HPop()
        local d, id = hd[1], hi[1]
        local ld, li = hd[hn], hi[hn]
        hd[hn], hi[hn] = nil, nil
        hn = hn - 1
        local k = 1
        if hn > 0 then
            while true do
                local c = k * 2
                if c > hn then break end
                if c + 1 <= hn and Less(hd[c + 1], hi[c + 1], hd[c], hi[c]) then c = c + 1 end
                if not Less(hd[c], hi[c], ld, li) then break end
                hd[k], hi[k] = hd[c], hi[c]
                k = c
            end
            hd[k], hi[k] = ld, li
        end
        return id, d
    end
    for id, d in pairs(StartLinks(start, startRoom)) do
        dist[id], open[id] = d, true
        HPush(id, d)
    end
    local goalNodes = {}
    local gRoom = goalRoom and SR.rooms[goalRoom]
    if gRoom and gRoom.chain then
        -- (round 15) a goal in a stairwell / ramp: reached from the leg it stands on only (a ramp's foot and its top
        -- are one spot on the map; a straight line from the foot to a goal up top would aim under your feet)
        for id in pairs(StartLinks(goal, goalRoom)) do goalNodes[id] = true end
    else
        for _, n in ipairs(SR.byInside[goalRoom or ""] or {}) do goalNodes[n.id] = true end
    end
    local bestGoal, bestLast = huge, nil
    while true do
        local cur, cd = nil, huge
        while hn > 0 do
            local id, d = HPop()
            if open[id] and dist[id] == d then cur, cd = id, d break end
        end
        if not cur or cd >= bestGoal then break end
        open[cur], done[cur] = nil, true
        local node = SR.nodes[cur]
        if goalNodes[cur] then
            local g = Yards(node, goal)
            if g and cd + g < bestGoal then bestGoal, bestLast = cd + g, cur end
        end
        local l = SR.adj[cur] or {}
        for i = 1, #l, 2 do
            local tid = l[i]
            if not done[tid] then
                local to = SR.nodes[tid]
                local c = l[i + 1]
                if not c then
                    c = Yards(node, to)
                    if c then c = c * (SR.FACTOR[node.kind] or SR.FACTOR[to.kind] or 1) end
                end
                if c and (dist[tid] == nil or cd + c < dist[tid]) then
                    dist[tid], prev[tid], open[tid] = cd + c, cur, true
                    HPush(tid, cd + c)
                end
            end
        end
    end
    if not bestLast then return nil end
    local ids, id = {}, bestLast
    while id do
        table.insert(ids, 1, id)
        id = prev[id]
    end
    return ids, bestGoal
end
SR.Dijkstra = Dijkstra -- (tools\import\walkbake.lua: a building's way out / in)

-- (round 15) two spots in one room that may be aimed at straight: always, but in a `chain` room (stairwell / ramp)
-- only on the same leg of its points
local function SameLeg(a, b, room)
    local r = room and SR.rooms[room]
    if not (r and r.chain) then return true end
    local la, lb = StartLinks(a, room), StartLinks(b, room)
    for id in pairs(la) do if not lb[id] then return false end end
    for id in pairs(lb) do if not la[id] then return false end end
    return true
end
SR.SameLeg = SameLeg

-- The route from the player to the target: a list of points, the last one the goal. why = "straight" (same
-- room / no data / via = false), "via" (the step's own list), "walk" (the step's baked walk), "graph", "nopath"
-- (fell back to straight).
local function PlanBase(t, map, x, y, indoors, fromRoom, minK)
    local hasData = Ready()
    local goalRoom = type(t.room) == "string" and SR.rooms[t.room] and t.room or SR.RoomAt(t.map, t.x, t.y, nil)
    if t.via == false then return { GoalPoint(t, goalRoom) }, "straight" end
    if type(t.via) == "table" and t.via[1] ~= nil then return ForcedRoute(t, goalRoom), "via" end
    local startRoom = hasData and (fromRoom or SR.RoomAt(map, x, y, indoors)) or nil
    -- a baked walk (v0.3.1; P2: also into a room: a city's walk, or the walk to a building's way in)
    if type(t.walk) == "table" and t.walk[1] ~= nil then
        local route = WalkRoute(t, map, x, y, startRoom, goalRoom, hasData and Dijkstra or nil, minK)
        if route then return route, "walk" end
    end
    if not hasData then return { GoalPoint(t, goalRoom) }, "straight" end
    local start = { map = map, x = x, y = y }
    local goal = GoalPoint(t, goalRoom)
    if startRoom == goalRoom and not SameLeg(start, goal, goalRoom) then
        -- (round 15) in a stairwell / ramp: on along its points to the goal's leg (one spot on the map, two floors)
        local ids = Dijkstra(start, goal, startRoom, goalRoom)
        if ids then
            local route = {}
            for _, id in ipairs(ids) do route[#route + 1] = Point(SR.nodes[id]) end
            route[#route + 1] = goal
            return route, "graph"
        end
    end
    if startRoom == goalRoom then return { goal }, "straight" end
    local ids = Dijkstra(start, goal, startRoom, goalRoom)
    if not ids then return { goal }, "nopath" end
    local route = {}
    for _, id in ipairs(ids) do route[#route + 1] = Point(SR.nodes[id]) end
    route[#route + 1] = goal
    return Doorways(route), "graph"
end
SR.PlanBase = PlanBase

-- ------------------------------------------------------------------ live walk (2026-12-04)
-- Outdoors the walk is planned from where you stand now on the walking map (Engine\LiveWalk.lua), every time you
-- move: round houses, fences, cliffs and water, along a road when it leads the same way, never back to where a baked
-- walk started. A goal in a building (an indoor room) is walked to its way in, then the connectors lead inside.
-- Indoors (a room of ours), on a step's own `via`, or a baked walk with floors / lifts: as before. Baked walks are
-- only used without the walking map (the data addon off or missing) or while the first live walk is still found.
SR.LIVE = true
SR.LIVE_MIN = 3         -- yards: a goal this close is aimed at straight
-- maps with no live walk (the connectors and baked walks lead there as before). Since 2026-12-04 Ironforge and the
-- Undercity walk live (their lifts / the tram are rides of the connectors' graph: LivePlan walks up to them).
-- Orgrimmar walks live since 2026-12-04 round 9 (a diagonal past a roof corner joined to the roof you step under),
-- Stormwind since round 10 (the Cathedral's door aimed outer point, then inner: LIVE_DOOR_LINE), Thunder Bluff
-- since round 12 (LIVE_KEEP_MID on, with the hairpin rule that kept the Desolace switchback walking into a wall).
SR.LIVE_SKIP = {}
-- from inside a whole city out by a ride (the Undercity's lifts up, Thunder Bluff's down): walked live to the lift
-- (on since round 11: the landings pinned to their surface, the tracker never on the ruins over the Undercity -
-- LW.Here `under`); false = the graph leads there as before
SR.LIVE_RIDE_OUT = true
-- graph links that are rides (no walking way on the map between their two ends)
SR.RIDES = { lift = true, tram = true, portal = true, boat = true, zeppelin = true }
SR.LIVE_EVERY = 2       -- s: planned again from where you are after moving ...
SR.LIVE_MOVE = 8        -- ... at least this far
SR.LIVE_OFF = 15        -- off the leg by more than this for OFF_POLLS polls: planned again at once ...
SR.LIVE_OFF_EVERY = 1   -- ... at most once a second
SR.LIVE_R = 6           -- yards: a live point counts as reached this close (less near the next one: corners stay tight)
SR.LIVE_TIGHT = 2.5     -- yards: ... and a turn right next to a wall or a house only this close
SR.LIVE_OVERSHOOT = 12  -- yards: (round 26) a walk's last point past its goal by at most this is left out (LiveRoute)
SR.AROUND_TURN = 30     -- degrees: a live point's "Go around" only where the way turns more than this
SR.LIVE_STUCK = 3       -- s: trying to move this long without getting LIVE_GAIN yd closer to the point = stuck (Aim)
                        -- (round 25: was 1 s - a player stopping to look round or fight re-planned the walk)
SR.LIVE_LOOK = 4        -- a walk found after you moved on: of its first this many points, on from the farthest in view
SR.LIVE_GAIN = 1
SR.LIVE_UNDER_POLLS = 4 -- (round 26) a point the tracker puts on another surface, stood on this many reads: passed ...
SR.LIVE_UNDER_YD = 0.5  -- ... at most this far from it (the arrow points at your feet)
SR.LIVE_BLOCKED = 3     -- running without moving (LIVE_STILL yd: 2 a read) or sliding (1 a read) = stuck at once
SR.LIVE_STILL = 0.1
SR.LIVE_SLIDE = 0.65    -- sliding: moving less than this share of your speed (a slope this steep is a wall)
SR.LIVE_SEE_AIM = false
SR.LIVE_UNSEEN = 1      -- s: a point you can't walk to straight from here re-plans at most this often
SR.LIVE_FIRST = 40      -- yards: while a long walk is still being found, a quick one this far along the line leads ...
SR.LIVE_FIRST_NODES = 400 -- ... found in at most this many cells (one slice)
SR.LIVE_FIRST_FRONT = true -- (phase 7) ... or rather the long search's own way so far (LW.Frontier), straightened in
SR.LIVE_FIRST_FRONT_MS = 3 -- ... at most this many ms
-- (2026-12-11, arrow hold best; the user: "Yes, build it") ... rather still: the walk to the cell nearest the goal the
-- search has reached so far (job.best), cut LIVE_FIRST yd from the start, straightened (QuickLive). Trace: 10 % over
-- 45 deg off the walk found a read later (the frontier stand-in: 33 %); its points carry `bestHold` (Stages holds them)
SR.LIVE_FIRST_BEST = true
SR.LIVE_FIRST_SLICES = 4 -- (round 26) slices a new target's / room's / stuck walk gets in the read that plans it
SR.LIVE_DOOR_LINE = true -- a walk ending at a door's outer point: that point, then the inner one (LiveRoute)
-- (round 25, the user 2026-12-06: "it jumps all over the place, changes all the time"; steadier live arrow)
-- (round 26: off - with the walk map's straight-line check the aimed spot slid back and forth: A-B-A flips 324 ->
-- 850, Orgrimmar jumps 874 -> 1332; a number turns it on again, e.g. AOG_SRSET="LIVE_AHEAD=30")
SR.LIVE_AHEAD = 0       -- yards: the arrow aims this far ahead along the live walk you follow (never past a turn that
SR.LIVE_AHEAD_IN = 10   -- must be reached: tight, drop, ramp, door, hairpin; only along a line you can walk); indoors
SR.LIVE_STEADY = true   -- no re-plan while you follow the walk: only off it, stuck, a new target / room, or a walk
SR.LIVE_AGE = 20        -- that ends short of the goal (a capped search, a quick stand-in) older than this many s ...
SR.LIVE_AGE_MOVE = 15   -- ... once you moved this far
SR.LIVE_KEEP_YD = 30    -- a re-planned walk takes over only when also this many yards shorter (and LIVE_KEEP) ...
SR.LIVE_HOLD = 15       -- ... and a walk that took over so is held this many s
SR.LIVE_REJOIN = true   -- off the walk: back onto the same walk ahead first (a slant join REJOIN_F x as far ahead as
SR.REJOIN_F = 1.25      -- you are off, then 2x, 3x, only where you can walk straight there) before planning it anew;
SR.REJOIN_MAX = 80      -- farther off than this: planned anew

-- a world point as map 0-1 on `map` (zone maps are axis-aligned: map x follows world y, map y world x)
local function ToMap(map, c, wx, wy)
    if not Num(map) then return nil end
    local c0, x0, y0 = ns.Geo.World(map, 0, 0)
    local c1, x1, y1 = ns.Geo.World(map, 1, 1)
    if not c0 or c0 ~= c or c1 ~= c or x1 == x0 or y1 == y0 then return nil end
    return (wy - y0) / (y1 - y0), (wx - x0) / (x1 - x0)
end
SR.ToMap = ToMap

-- (round 13) on that walk map node's surface (LW.OnSurface): true / false, nil = can't tell
local function OnSurface(cont, node)
    local LW = ns.LiveWalk
    if not (LW and LW.OnSurface and cont and node) then return nil end
    return LW.OnSurface(cont, node)
end
-- ... on the surface a connector / dock id is pinned to (walk map pins); nil = no pin or can't tell
local function OnPin(cont, pin)
    local LW = ns.LiveWalk
    local D = LW and LW.raw and LW.raw[cont]
    local node = D and type(D.pins) == "table" and D.pins[pin]
    if type(node) ~= "number" then return nil end
    return OnSurface(cont, node)
end
SR.OnPin = OnPin

-- the route from a finished live walk: its points (on the player's map, else the goal's), then `rest`
local function LiveRoute(job, map, rest, pre)
    local route = {}
    -- (round 16) pre: the points before the walk (down a tower's ramp to the walk's start)
    for _, v in ipairs(pre or {}) do route[#route + 1] = v end
    local first = #route + 1
    local tmap = rest[#rest] and rest[#rest].map
    for _, p in ipairs(job.points or {}) do
        local m, x, y = map, ToMap(map, job.cont, p[1], p[2])
        if not x or x < 0 or x > 1 or y < 0 or y > 1 then
            local x2, y2 = ToMap(tmap, job.cont, p[1], p[2])
            if x2 and x2 >= 0 and x2 <= 1 and y2 >= 0 and y2 <= 1 then m, x, y = tmap, x2, y2 end
        end
        if x then
            route[#route + 1] = { map = m, x = x, y = y, r = SR.RADIUS.path, kind = "path", hint = p[3], via = true,
                walk = true, live = true, road = p[4] or nil, tight = p.tight or nil, c = job.cont, wx = p[1], wy = p[2],
                node = p.cell, drop = p.drop }
        end
    end
    -- (round 26, Orgrimmar's flight master: "line turns back 135 deg") the walk's last point is its goal cell's middle;
    -- with the goal itself back toward the point before (within LIVE_OVERSHOOT yd), that point is left out: the line
    -- never runs past the goal and turns back to it
    local g, last = rest[1], route[#route]
    if g and last and #route >= first and last.live and last.wx and not (last.drop or last.tight) then
        local cg, gx, gy = World(g)
        local ax, ay
        if #route > first then local _, x0, y0 = World(route[#route - 1]) ax, ay = x0, y0 else ax, ay = job.ax, job.ay end
        if cg == job.cont and ax then
            local ux, uy, wx, wy = last.wx - ax, last.wy - ay, gx - last.wx, gy - last.wy
            local lu, lw = sqrt(ux * ux + uy * uy), sqrt(wx * wx + wy * wy)
            if lu >= 1 and lw >= 1 and lw <= SR.LIVE_OVERSHOOT and (ux * wx + uy * wy) / (lu * lw) < 0 then
                route[#route] = nil
            end
        end
    end
    -- a point close to the one before or after is reached only near it (never skipped from the point before)
    for k = first, #route do
        local v = route[k]
        local n = route[k + 1] or rest[1]
        local d = n and Yards(v, n)
        local b = k > first and Yards(route[k - 1], v) or nil
        if b and (not d or b < d) then d = b end
        if d then v.r = math.max(3, math.min(SR.LIVE_R, d / 3)) end
        if v.tight then v.r = SR.LIVE_TIGHT end
        -- (beta.5 look check #6, the user's choice 2026-12-05: "Only on sharp turns") "Go around" only where the way
        -- turns by more than SR.AROUND_TURN degrees there; an easy bend shows the step's own line (Arrow A.NextLine)
        if v.hint == "VIA_WALK_AROUND" and n then
            local px, py
            if k > first then px, py = route[k - 1].wx, route[k - 1].wy else px, py = job.ax, job.ay end
            local nc, nx, ny = World(n)
            if px and nc == job.cont and nx then
                local ax, ay, bx, by = v.wx - px, v.wy - py, nx - v.wx, ny - v.wy
                local la, lb = sqrt(ax * ax + ay * ay), sqrt(bx * bx + by * by)
                if la > 0.5 and lb > 0.5 then
                    local c = (ax * bx + ay * by) / (la * lb)
                    if c > 1 then c = 1 elseif c < -1 then c = -1 end
                    if math.deg(math.acos(c)) <= SR.AROUND_TURN then v.hint = nil end
                end
            end
        end
    end
    local keep = #route + 1
    for _, v in ipairs(rest) do route[#route + 1] = v end
    route.lw = job
    -- (planned again from inside the doorway - no farther from the inner point than the outer one is: the middle as
    -- before, never back out to the outer point; Grommash Hold looped there)
    local a, b = route[keep], route[keep + 1]
    if a and b and job.ax then
        local ca, ax, ay = World(a)
        local cb, bx, by = World(b)
        if ca and ca == cb and ca == job.cont
            and sqrt((job.ax - bx) ^ 2 + (job.ay - by) ^ 2) <= sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) + 1 then
            keep = nil
        end
    end
    -- (the walk's own goal is the door's outer point: aimed at, then the inner one - a door pair met later in the
    -- connectors' way is aimed at its middle as before)
    return Doorways(route, SR.LIVE_DOOR_LINE and keep or nil)
end
SR.LiveRoute = LiveRoute

-- (live walk) a live point counts as reached only when the next one can be walked to straight from where you stand
-- (the reach radius cuts corners: never into a wall or through a house); right at it always
SR.LIVE_AT = 2
local function LiveSees(route, p, n, player)
    if not (p.live and route.lw and ns.LiveWalk and ns.LiveWalk.Sees) then return true end
    local d = Yards(player, p)
    if d and d <= SR.LIVE_AT then return true end
    local cp, px, py = World(player)
    local cn, nx, ny = World(n)
    if not (cp and cn and cp == cn and cp == route.lw.cont) then return true end
    return ns.LiveWalk.Sees(route.lw, px, py, nx, ny)
end

-- (round 12) the walk turns back on itself at v (coming from a, on to n): a turn sharper than a right angle
-- (cos of the turn below LIVE_HAIRPIN)
SR.LIVE_HAIRPIN = 0
local function Hairpin(a, v, n)
    if not (a and v and n) then return false end
    local ca, ax, ay = World(a)
    local cv, vx, vy = World(v)
    local cn, nx, ny = World(n)
    if not (ca and ca == cv and cv == cn) then return false end
    local ux, uy, wx, wy = vx - ax, vy - ay, nx - vx, ny - vy
    local lu, lw = sqrt(ux * ux + uy * uy), sqrt(wx * wx + wy * wy)
    if lu < 1 or lw < 1 then return false end
    return (ux * wx + uy * wy) / (lu * lw) < SR.LIVE_HAIRPIN
end
SR.Hairpin = Hairpin
-- (round 12) p has come as far as turn v along the way from a (at most LIVE_SHORT yd short of it)
SR.LIVE_SHORT = 0.75
local function AtTurn(p, a, v)
    local ca, ax, ay = World(a)
    local cv, vx, vy = World(v)
    local cp, px, py = World(p)
    if not (ca and ca == cv and cv == cp) then return true end
    local ux, uy = vx - ax, vy - ay
    local lu = sqrt(ux * ux + uy * uy)
    if lu < 1 then return true end
    return ((px - vx) * ux + (py - vy) * uy) / lu >= -SR.LIVE_SHORT
end

-- (live walk) world boxes of the whole cities under a roof (an indoor grid room: Ironforge, the Undercity) on
-- continent c: their halls cost as open ground (LW.Start `free`). A grid city with `openRoofs` (Stormwind) is not one
-- of them since round 13: the walk map marks its streets as open ground by the city's own street lines (connector
-- room key streets, tools\import\streets.lua), so its houses cost as houses.
-- Made once per Build.
local cityBoxes, cityBuilt = {}, nil
local function CityBoxes(c)
    if cityBuilt ~= SR.built then cityBoxes, cityBuilt = {}, SR.built end
    local list = cityBoxes[c]
    if list then return list end
    list = {}
    for _, r in pairs(SR.rooms) do
        if r.grid and r.indoor then
            local b, ok = nil, true
            for _, p in ipairs(r.poly) do
                local cc, wx, wy = ns.Geo.World(r.map, p[1], p[2])
                if cc ~= c then ok = false break end
                if not b then b = { wx, wy, wx, wy } end
                b[1], b[2] = math.min(b[1], wx), math.min(b[2], wy)
                b[3], b[4] = math.max(b[3], wx), math.max(b[4], wy)
            end
            if ok and b then list[#list + 1] = b end
        end
    end
    cityBoxes[c] = list
    return list
end
SR.CityBoxes = CityBoxes

-- (round 14) a building on one floor: an indoor room (not a whole city) with no stairs, lift, portal or tram among
-- its points and no `chain`. The walking map holds its floor, so the walk is planned live inside it too (round the
-- inner walls to the NPC, out to its door) instead of straight across from the door. Rooms with floors (the
-- Deathknell crypt's stairs) keep their connectors.
SR.LIVE_FLAT = true
local FLOORS = { stairs = true, lift = true, portal = true, tram = true }
local function Flat(id)
    local r = id and SR.rooms[id]
    if not (SR.LIVE_FLAT and r and r.indoor and not r.grid and not r.chain) then return false end
    for _, n in ipairs(SR.byInside and SR.byInside[id] or {}) do
        if FLOORS[n.kind] then return false end
    end
    return true
end
SR.Flat = Flat

-- (round 16) tower ramps (connector key `ramps`): a zeppelin tower's spiral walks round several loops over one spot of
-- the map, so neither the walking map's layers nor the arrow (no height) can tell the loops apart. Its points are
-- walked in order, each reached only by standing at it (never cut, never planned again on it): up to a dock on its
-- top the live walk leads to the foot first; from its platform down the same points, then the live walk from the foot.
SR.RAMP_R = 3       -- reach radius of a ramp point (yards) when the ramp gives none
SR.RAMP_NEAR = 40   -- on the platform: this near (2-D) the ramp's top and over the land (walking map's floor tracker)
SR.RAMP_LEAVE = 25  -- led along a ramp: no re-plan while within this many yards of the point aimed at
SR.RAMP_FOOT = 12   -- this near (2-D) a ramp's foot, and nearer it than its top: down already (round 18)
SR.RAMP_FOOT_LED = true   -- (routing F) ... only when led down that ramp (its last reached point one of its way down)
local function RampPoints(rp, up)
    local out = {}
    for k, p in ipairs(up and rp.pts or rp.down) do
        out[k] = { map = rp.map, x = p[1], y = p[2], r = rp.r or SR.RAMP_R, kind = "ramp",
            hint = (up and rp.hint or rp.hintDown) or nil, via = true, ramp = rp.id, ri = up and k or -k }
    end
    return out
end
-- the ramp up to a goal pinned on its top (a dock)
-- (phase 11) or the stairs up to the step's NPC on an upper floor / raised platform (ramp pinned "npc:<id>", its top
-- within RAMP_NEAR of the goal: the walking map has the floors but the game gives no height, so a walk ending under
-- the NPC on the floor below looked "arrived"; the stairs' points lead up them, "Upstairs")
local function RampTo(goal)
    if not (goal and Ready()) then return nil end
    local npcPin = goal.goal and goal.npc and ("npc:" .. tostring(goal.npc)) or nil
    if not (goal.pin or npcPin) then return nil end
    for _, rp in ipairs(SR.ramps) do
        if not rp.noUp then
            if goal.pin and rp.pins[goal.pin] then return rp end
            if npcPin and rp.stairs and rp.pins[npcPin] and rp.map == goal.map then
                local top = rp.pts[#rp.pts]
                local d = Yards(goal, { map = rp.map, x = top[1], y = top[2] })
                if d and d <= SR.RAMP_NEAR then return rp end
            end
        end
    end
    return nil
end
-- (phase 11) the first point of ramp rp to lead up from: past the ones already walked up for this target (the plan
-- made at a point of the stairs - a room change, a reached stage - began again at their foot: the game gives no
-- height), while you are still within RAMP_KEEP yd of the last one reached. nil = all walked.
SR.RAMP_KEEP = 15
local function RampStart(rp, player)
    local st = SR.state
    local last
    local pv = st and st.prev
    if pv and pv.ramp == rp.id and (pv.ri or 0) > 0 then last = pv end
    local ps = st and st.passed and st.passed["ramp:" .. rp.id]
    if ps and ps.top and (not last or ps.ri > last.ri) then last = ps.top end
    if not last then
        -- (standing at its foot - on the floor it starts from, the one place that can't be over / under another
        -- point of it - already: on from the next one; a plan made right there, the room change at the foot inside a
        -- house, aimed at the foot again)
        local foot = { map = rp.map, x = rp.pts[1][1], y = rp.pts[1][2] }
        local df = player and Yards(player, foot)
        if df and df <= (rp.r or SR.RAMP_R) and rp.stairs then
            -- (phase 12, judge review: the arrow swapped foot <-> next point - a plan made a few yd on from the foot
            -- had no record of it and began at the foot again) the foot counts as walked for this target
            if st and st.passed then
                st.passed["ramp:" .. rp.id] = { ri = 1, top = { map = rp.map, x = foot.x, y = foot.y, ri = 1, ramp = rp.id } }
            end
            return 2
        end
        return 1
    end
    local d = player and Yards(player, last)
    if not (d and d <= SR.RAMP_KEEP) then return 1 end
    if last.ri >= #rp.pts then return nil end
    return last.ri + 1
end
SR.RampStart = RampStart
-- (phase 11) stairs inside a room of ours: only from inside that room (the room round its top; false = none)
local function StairsRoom(rp)
    if rp.room == nil then
        local top = rp.down and rp.down[1] or rp.pts[#rp.pts]
        rp.room = SR.RoomAt(rp.map, top[1], top[2], true) or false
    end
    return rp.room
end
-- the ramp down from the platform you stand on (nil: none, or the walking map can't tell you are up there)
local function RampFrom(cp, map, x, y)
    local LW = ns.LiveWalk
    if not (cp and Ready() and SR.ramps[1] and LW and LW.Upper) then return nil end
    local me = { map = map, x = x, y = y }
    for _, rp in ipairs(SR.ramps) do
        local top = rp.down and rp.down[1] or rp.pts[#rp.pts]
        local d = Yards(me, { map = rp.map, x = top[1], y = top[2] })
        -- (round 18) by its foot, nearer the foot than the top: walked down already (the floor tracker isn't read
        -- while led down the ramp, so it may still say "up")
        local foot = rp.down and rp.down[#rp.down]
        local df = foot and Yards(me, { map = rp.map, x = foot[1], y = foot[2] })
        local below = df and d and df <= SR.RAMP_FOOT and df < d
        -- (2026-12-11, routing F, keeper J4: off the Durotar zeppelin at the platform's west end, 8 yd over the
        -- spiral's foot, this rule took you for down already and the live walk cut across the spiral) only after being
        -- led down this ramp (the point reached last, or the one aimed at, is one of its way down) - the case the rule
        -- is for
        -- (towers only: stairs in a house keep the 2-D rule - start rooms 235 -> 242 FAIL with it on stairs)
        if below and SR.RAMP_FOOT_LED and not rp.stairs then
            local st = SR.state
            local r, i = st and st.route, st and st.i
            local function Down(p) return p ~= nil and p.ramp == rp.id and (p.ri or 0) < 0 end
            local led = r ~= nil and i ~= nil and (Down(r[i - 1]) or Down(r[i]))
            -- (remembered while you stay by the foot: a re-plan after the walk on from the foot took over)
            SR.rampDown = SR.rampDown or {}
            if led then SR.rampDown[rp.id] = true end
            below = led or SR.rampDown[rp.id] == true
        elseif SR.rampDown and not below then
            SR.rampDown[rp.id] = nil
        end
        -- (round 21: or in the one-surface cell of one of its pinned docks - just off a zeppelin there)
        local inRoom, on = true
        if rp.stairs then
            -- (stairs: from inside the room round its top; on its NPC's floor by the pin, or - stairs that climb - over
            -- the land; stairs down to a cellar: by the pin only)
            if StairsRoom(rp) then inRoom = SR.RoomAt(map, x, y, true) == rp.room end
            on = LW.AtPin and LW.AtPin(cp, rp.pins)
            local dn = rp.down
            if not on and dn and dn[1][3] and dn[#dn][3] and dn[1][3] > dn[#dn][3] then on = LW.Upper(cp) end
        else
            on = LW.Upper(cp) or (LW.AtPin and LW.AtPin(cp, rp.pins))
        end
        if d and d <= SR.RAMP_NEAR and not below and inRoom and on then return rp end
    end
    return nil
end
SR.RampTo, SR.RampFrom = RampTo, RampFrom
-- the point aimed at is on a ramp (or the dock right after its top) and you are still by it
local function OnRamp(route, i, player)
    local v, pv = route and route[i], route and route[i - 1]
    if not (v and (v.ramp or (v.goal and pv and pv.ramp))) then return false end
    local d = Yards(player, v)
    -- (or by the ramp point just reached: its top, the platform's way to the dock)
    local d2 = pv and pv.ramp and Yards(player, pv)
    if d2 and (not d or d2 < d) then d = d2 end
    return d ~= nil and d <= SR.RAMP_LEAVE
end

-- The live plan: route (or nil), the job (nil = not live), args to finish a job still running.
-- (round 15) where the walk's danger price is off (LiveSearch Danger: DANGER_END yd round each): the walk's own end,
-- the real goal and the goal building's ways in (a quest giver in a guarded town is reached by its nearest door, not
-- by the one door the graph took) - world { x, y } on continent cp
-- (a walk's end that is only on the way - a lift, a ride, another building's door - only LW.DANGER_START yd: a wide
-- free circle there drew the walk the long way round to it through the camp)
local function DangerFree(cp, gx, gy, goal, goalRoom)
    local LW = ns.LiveWalk
    local list = {}
    local cg, wx, wy = World(goal)
    if cg == cp then list[#list + 1] = { wx, wy } end
    if not (cg == cp and math.abs(wx - gx) < 1 and math.abs(wy - gy) < 1) then
        list[#list + 1] = { gx, gy, LW and LW.DANGER_START or 12 }
    end
    local R = goalRoom and SR.rooms[goalRoom]
    if R and R.indoor and not R.grid then
        for _, n in ipairs(SR.byInside[goalRoom] or {}) do
            local l = SR.adj[n.id] or {}
            for i = 1, #l, 2 do
                local o = SR.nodes[l[i]]
                if o and o.inside ~= goalRoom then
                    local co, ox, oy = World(o)
                    if co == cp then list[#list + 1] = { ox, oy } end
                end
            end
        end
    end
    return list
end
SR.DangerFree = DangerFree

-- (2026-12-10, Azshara hang: the floor tracker flipped between two levels at a wall, the steady arrow rebuilt its
-- chain every 2nd read and each rebuild started the same 2400-yd search again - 744 searches, none finished)
-- The same walk asked for again reuses the search made or still running for it: same start cell and surfaces, same
-- goal, pin and land rule, no doubt / blocked step since. Kept: the last LIVE_REUSE_N searches; a finished one for
-- LIVE_REUSE_S s, a running one for LIVE_REUSE_RUN s.
SR.LIVE_REUSE = true
SR.LIVE_REUSE_N, SR.LIVE_REUSE_S, SR.LIVE_REUSE_RUN = 4, 20, 60
-- ... and a hard budget whatever asks for walks: at most LIVE_BUDGET_NODES cells searched (LiveWalk stats) in a
-- LIVE_BUDGET_S s window; past it no new search starts (running ones finish; the graph / straight line leads)
SR.LIVE_BUDGET_NODES, SR.LIVE_BUDGET_S = 2000000, 60
SR.liveCache = {}
-- (tests: each walk a session of its own) forget the kept searches and the budget window
function SR.ForgetLive()
    SR.liveCache, SR.budgetAt, SR.budgetBase, SR.rampDown = {}, nil, nil, nil
    local LW = ns.LiveWalk
    if LW and LW.ForgetWide then LW.ForgetWide() end   -- (B13: the kept danger stages, LiveSearch WIDE)
end
-- (round 4, 2026-12-13; the user: "Try mixed first (Recommended, player's pick)") the gap a straightened walk keeps off
-- walls and houses, in cells: LiveWalk MARGIN (0.3) near camps - a spot hunt's way to its camp (Engine\Spots.lua sets
-- SR.huntAim around its SR.Aim call) and the way to a kill / collect step that hunts (Hunt.Kind: spots or a loop; camps
-- sit among trees and huts) - and MARGIN_TRAVEL (0.5) on every other walk (a step's NPC, a travel leg). t = the target
-- (nil: by SR.huntAim only). nil = the walk map's own MARGIN.
function SR.Margin(t)
    local LW = ns.LiveWalk
    if not LW then return nil end
    if SR.huntAim then return LW.MARGIN end
    local H = ns.Hunt
    if type(t) == "table" and t.type == "objective" and H and H.Kind then
        local ok, kind = pcall(H.Kind, t)
        if ok and kind then return LW.MARGIN end
    end
    return LW.MARGIN_TRAVEL or LW.MARGIN
end
local function LiveKey(cp, px, py, gx, gy, starts, pin, land, margin)
    local LW = ns.LiveWalk
    local D = LW and LW.raw and LW.raw[cp]
    local cs = D and D.cs or 8
    local sx, sy = math.floor((px - (D and D.x0 or 0)) / cs), math.floor((py - (D and D.y0 or 0)) / cs)
    local s = {}
    for i, id in ipairs(starts or {}) do s[i] = id end
    table.sort(s)
    -- (2026-12-11) ghost or alive in the key: a ghost's walk (no danger pricing) is never reused after revival
    local Co = ns.Compat
    local ghost = Co and Co.Ghost and Co.Ghost() and "g" or "a"
    -- (round 4) the wall gap the walk keeps (SR.Margin): a hunt's walk and a travel walk are never the same job
    return ("%s:%d,%d:%s:%.0f,%.0f:%s:%s:%s:%s:%s:%s:%s"):format(tostring(cp), sx, sy, table.concat(s, ","), gx, gy,
        tostring(pin), tostring(land), tostring(LW and LW.doubtN), tostring(LW and LW.blockedN), tostring(SR.built), ghost,
        tostring(margin))
end
local function LiveReuse(key)
    if not SR.LIVE_REUSE then return nil end
    local Co = ns.Compat
    local now = (Co and Co.Now and Co.Now()) or 0
    for _, e in ipairs(SR.liveCache) do
        local j = e.job
        if e.key == key and not j.failed and now - e.at <= (j.done and SR.LIVE_REUSE_S or SR.LIVE_REUSE_RUN)
            and (not j.done or j.points) then
            SR.stats.reused = (SR.stats.reused or 0) + 1
            return j, true
        end
    end
    return nil
end
local function LiveRemember(key, job)
    local Co = ns.Compat
    table.insert(SR.liveCache, 1, { key = key, job = job, at = (Co and Co.Now and Co.Now()) or 0 })
    SR.liveCache[SR.LIVE_REUSE_N + 1] = nil
end
local function LiveBudget()
    local LW, Co = ns.LiveWalk, ns.Compat
    local now = (Co and Co.Now and Co.Now()) or 0
    local spent = LW and LW.stats and LW.stats.expanded or 0
    if not SR.budgetAt or now - SR.budgetAt > SR.LIVE_BUDGET_S or now < SR.budgetAt then
        SR.budgetAt, SR.budgetBase = now, spent
    end
    if spent - SR.budgetBase > SR.LIVE_BUDGET_NODES then
        SR.stats.overBudget = (SR.stats.overBudget or 0) + 1
        return false
    end
    return true
end

local function LivePlan(t, map, x, y, startRoom, goalRoom)
    local LW = ns.LiveWalk
    if not (SR.LIVE and LW) then return nil end
    local sRoom = startRoom and SR.rooms[startRoom]
    local flatStart = Ready() and Flat(startRoom)
    -- in a building (a room of ours) with floors: its connectors lead out; a whole city under a roof (grid) and a
    -- building on one floor walk live
    if sRoom and sRoom.indoor and not sRoom.grid and not flatStart then return nil end
    -- a baked walk with lifts, portals or floors (a city's rings) still leads
    if type(t.walk) == "table" and t.walk[1] ~= nil then
        local line, stacked = WalkLine(t)
        if line then
            if stacked then return nil end
            for _, v in ipairs(line) do if v.id then return nil end end
        end
    end
    local goal = GoalPoint(t, goalRoom)
    local first, rest = goal, { goal }
    local gRoom = goalRoom and SR.rooms[goalRoom]
    local house = gRoom and gRoom.indoor and not gRoom.grid
    if startRoom ~= goalRoom and Ready() and (sRoom or gRoom) then
        -- the graph's way between the two rooms: walked live up to its first ride (a lift up a mesa, the tram: the
        -- map has no walking way there), or into a building up to its way in; then the connectors lead. Past the
        -- ride / the door you are in the next room and the walk is planned live again from there.
        local ids = Dijkstra({ map = map, x = x, y = y }, goal, startRoom, goalRoom)
        -- (round 15) no graph way from your room to the goal's building (a city's gate links to the zone, not on to
        -- a tower or a hut out there): the live walk leads to the building's nearest way in, the graph on from there
        if house and not (ids and ids[1]) then
            local bestD
            for _, n in ipairs(SR.byInside[goalRoom] or {}) do
                local l = SR.adj[n.id] or {}
                for i = 1, #l, 2 do
                    local o = SR.nodes[l[i]]
                    if o and o.inside ~= goalRoom then
                        local d0 = Yards({ map = map, x = x, y = y }, o)
                        local ids2, d1 = Dijkstra(o, goal, o.inside, goalRoom)
                        if d0 and ids2 and ids2[1] and (not bestD or d0 + d1 < bestD) then
                            bestD = d0 + d1
                            ids = ids2
                            if ids[1] ~= o.id then table.insert(ids, 1, o.id) end
                        end
                    end
                end
            end
        end
        local cut
        for k, id in ipairs(ids or {}) do
            if SR.RIDES[SR.nodes[id].kind] then cut = k break end
        end
        if cut and sRoom and sRoom.grid and not SR.LIVE_RIDE_OUT then return nil end
        if house or cut then
            if not ids or not ids[1] then return nil end
            local from = cut or 1
            if not cut then
                -- (round 14) walked live up to the goal building's way in: the graph point just before its room (the
                -- door's outer point). The points on the way there - a whole city's streets, the gaps of a fence we
                -- drew round an outdoor area (Deathknell's hill), the door of a one-floor building you start in - are
                -- the live walk's job (it knows the real gaps)
                for k, id in ipairs(ids) do
                    if SR.nodes[id].inside == goalRoom then from = math.max(1, k - 1) break end
                end
            end
            rest = {}
            for k = from, #ids do rest[#rest + 1] = Point(SR.nodes[ids[k]]) end
            local r1 = rest[1].room and SR.rooms[rest[1].room]
            if r1 and r1.indoor and not (r1.grid and rest[1].room == startRoom)
                and not (flatStart and rest[1].room == startRoom) then
                return nil
            end
            rest[#rest + 1] = goal
            first = rest[1]
        end
    elseif house and not (flatStart and startRoom == goalRoom) then
        return nil
    end
    -- cities built on several levels (a city over / under another, lifts, tunnels): the 2-D map can't tell the levels
    -- apart there, the connectors and baked walks lead as before
    if SR.LIVE_SKIP[map] or SR.LIVE_SKIP[first.map] then return nil end
    local cp, px, py = World({ map = map, x = x, y = y })
    -- (round 16) a tower's ramp: up to a dock on its top (the live walk to its foot, then its points), down from its
    -- platform (its points, then the live walk from its foot); both on one tower: the platform's own way
    local up = RampTo(first)
    local down = cp and LW.Ready(cp) and RampFrom(cp, map, x, y) or nil
    if up and up == down then up, down = nil, nil end
    -- (round 18: a lead-down-only ramp never leads down to a dock on its own top)
    if down and first.pin and down.pins[first.pin] then down = nil end
    -- (a ramp with no way down listed: the live walk leads down as before)
    if down and not down.down then down = nil end
    local pre
    if up then
        local pts = RampPoints(up, true)
        -- (phase 11: on from the points not walked up yet; none left = up already)
        local from = RampStart(up, { map = map, x = x, y = y })
        for k = #pts, from or (#pts + 1), -1 do table.insert(rest, 1, pts[k]) end
        first = rest[1]
    end
    if down then
        pre = RampPoints(down, false)
        -- (round 21) on the platform the way down starts at its point nearest you among those at the platform's own
        -- height (the first ones): off the Grom'gol zeppelin, at the platform's north end, the first point (by the
        -- Undercity dock) was aimed at straight across the tower's middle and you walked into its wall
        local top = down.down[1][3]
        if top then
            local me, best, bd = { map = map, x = x, y = y }, 1, nil
            for k, p in ipairs(down.down) do
                if p[3] ~= top then break end
                local dk = Yards(me, pre[k])
                if dk and (not bd or dk < bd) then best, bd = k, dk end
            end
            for _ = 2, best do table.remove(pre, 1) end
        end
        local cf, fx, fy = World(pre[#pre])
        if cf ~= cp then return nil end
        px, py = fx, fy
    end
    local cg, gx, gy = World(first)
    if not cp or cp ~= cg or not LW.Ready(cp) then return nil end
    local d = sqrt((gx - px) ^ 2 + (gy - py) ^ 2)
    local job
    -- (round 13) a goal pinned to a surface (a zeppelin tower's platform) right over you is no goal reached: the walk
    -- leads up to it
    if d < SR.LIVE_MIN and not (first.pin and OnPin(cp, first.pin) == false) then
        job = { done = true, points = {}, cont = cp, short = true, ax = px, ay = py }
    else
        -- from every surface you may stand on (a bridge or the road under it, a cave or the hill over it)
        local Co = ns.Compat
        -- (a whole city under the land - an indoor grid room: the Undercity, Ironforge - never on the land over it;
        -- the game's indoors flag holds all over it, so it can't tell its floors apart: not used there)
        local under = sRoom and sRoom.grid and sRoom.indoor and true or false
        local indoors
        if not under and Co and Co.Indoors then indoors = Co.Indoors() end
        -- (down a ramp: from its foot, on the land there)
        local starts = not pre and LW.Here and LW.Here(cp, px, py, indoors, under) or nil
        -- (first.id: a connector the map may pin to one surface - a lift's landing over the canal under it;
        -- first.pin: a dock on a tower, round 12)
        -- (round 19: the step's own open-air goal, in no room of ours and with no pin, is on its cell's land surface
        -- unless only much dearer - not on a hill over it)
        -- (round 25, the user 2026-12-06: the rogue trainer in the Den, "the arrow wants me to go to the other side of
        -- a mounten") the step's own goal in one of our indoor rooms (a cave, a house) is on its cell's roofed surface,
        -- never on the hill / roof over it ("roof"; LiveSearch: the others only GOAL_OFF dearer)
        -- the step's NPC on the walk map (its spawn's surface where the spot has several: a cave under a hill, a
        -- house's upper floor - Anvilmar under Coldridge's hill, the Den): the walk ends on the floor it stands on
        if first.goal and not first.pin and first.npc and LW.NpcPin then
            first.pin = LW.NpcPin(cp, first.npc, gx, gy)
        end
        local landArg
        if first.goal and not first.pin then
            if not first.room then landArg = true
            elseif SR.rooms[first.room] and SR.rooms[first.room].indoor then landArg = "roof" end
        end
        -- (2026-12-10, Azshara hang) the same walk asked for again (a chain rebuilt every read: the floor tracker
        -- flipping between two levels at a wall) is the search already made or running, not a new one; and a target
        -- that used up its search budget gets no new search for a while (the graph / straight line leads)
        local margin = SR.Margin(t)
        local key = LiveKey(cp, px, py, gx, gy, starts, first.pin or first.id, landArg, margin)
        local reused
        job, reused = LiveReuse(key)
        if not job then
            if not LiveBudget() then return nil end
            job = LW.Start(cp, px, py, gx, gy, starts, CityBoxes(cp), first.pin or first.id, landArg)
            if not job then return nil end
            job.margin = margin
            LiveRemember(key, job)
        end
        if not reused then
            job.free = DangerFree(cp, gx, gy, goal, goalRoom)
            -- (round 19) re-planned on the way (NewPlan why "live") while within a camp's reach: the free circle
            -- round you (LW.DANGER_START, for a walk that starts in a camp) let the new walk cut deeper into it
            -- (Brill 47.3,36.8)
            if SR.planOnWay and job.danger then job.danger.startIn = false end
        end
        -- (round 26) a new target / room / stuck walk gets LIVE_FIRST_SLICES slices at once: found in this read, its
        -- first aim is the walk's own (the quick stand-in turned up to 180 degrees on the next read: "poll 2" jumps)
        -- (2026-12-11: those first slices skip LiveSearch's heavy-work clock read, LW.Run's 3rd argument)
        LW.Run(job, SR.planFirst or 1, SR.planFirst ~= nil)
    end
    local args = { map = map, rest = rest, pre = pre }
    if not job.done then
        LW.Queue(job)
        return nil, job, args
    end
    return LiveRoute(job, map, rest, pre), job, args
end

-- (round 20, tester beta.5 #2 / #3) a plan without the live walk (a route's own ride step with its baked walk, the
-- walking map off or missing): up to a dock on a ramp's top (the goal's pin: SR.RidePin for a ride step) the plan's
-- points near the tower are left out and the ramp's own points lead up; with no ramp in the plan, a point on a ramp's
-- way says the ramp (up or down by the way it goes), not "Through the door"
SR.RAMP_HINT_YD = 8
function SR.RampFix(route, map, x, y)
    if type(route) ~= "table" or not (SR.ramps and SR.ramps[1]) then return route end
    for _, p in ipairs(route) do if p.ramp then return route end end
    local goal = route[#route]
    local up = goal and goal.goal and RampTo(goal)
    if up then
        local top = up.pts[#up.pts]
        local topP = { map = up.map, x = top[1], y = top[2] }
        local me = map and { map = map, x = x, y = y }
        local dMe = me and Yards(me, topP)
        -- (on its platform by the walking map: no ramp)
        local LW = ns.LiveWalk
        local cp = me and World(me)
        local mapOn = cp and LW and LW.Ready and LW.Ready(cp) and LW.Upper
        if dMe and dMe <= SR.RAMP_NEAR and mapOn and LW.Upper(cp) then return route end
        -- (no walking map: a plan made within the dock's own radius - you came up already, or you were put there - is
        -- on the platform; on the way up the plan made below is kept while you are on the ramp, OnRamp)
        local dGoal = me and Yards(me, goal)
        if not mapOn and dGoal and dGoal <= (goal.r or 15) then return route end
        local out = {}
        if up.stairs then
            -- (phase 11, stairs in a building: the plan's way in - its door - is kept up to its point nearest the
            -- stairs' foot; the rest led under the NPC on the floor below)
            local foot = { map = up.map, x = up.pts[1][1], y = up.pts[1][2] }
            local cut, bd = 0, nil
            for k = 1, #route - 1 do
                local d = Yards(route[k], foot)
                if d and (not bd or d < bd) then cut, bd = k, d end
            end
            local from = RampStart(up, me)
            if not from then return route end
            if from > 1 then cut = 0 end
            for k = 1, cut do out[#out + 1] = route[k] end
            local pts = RampPoints(up, true)
            for k = from, #pts do out[#out + 1] = pts[k] end
            out[#out + 1] = goal
            return out
        end
        for k = 1, #route - 1 do
            local d = Yards(route[k], topP)
            if d and d <= SR.RAMP_NEAR then break end
            out[#out + 1] = route[k]
        end
        -- (by the tower already: on from the ramp point nearest you, the higher one of two over each other)
        local pts, from = RampPoints(up, true), 1
        if dMe and dMe <= SR.RAMP_NEAR then
            local bd
            for k, p in ipairs(pts) do
                local d = Yards(me, p)
                if d and (not bd or d <= bd + 1) then from, bd = k, math.min(d, bd or d) end
            end
        end
        for k = from, #pts do out[#out + 1] = pts[k] end
        out[#out + 1] = goal
        return out
    end
    for _, rp in ipairs(SR.ramps) do
        local first, last
        for k = 1, #route - 1 do
            local p = route[k]
            for _, q in ipairs(rp.pts) do
                local d = Yards(p, { map = rp.map, x = q[1], y = q[2] })
                if d and d <= SR.RAMP_HINT_YD then
                    first, last = first or k, k
                    break
                end
            end
        end
        if first then
            local top = rp.pts[#rp.pts]
            local topP = { map = rp.map, x = top[1], y = top[2] }
            local d1, d2 = Yards(route[first], topP), Yards(route[last], topP)
            local down = d1 and d2 and d1 < d2
            for k = first, last do
                -- (a copy: plan points may be shared / read-only tables)
                local c = {}
                for key, v in pairs(route[k]) do c[key] = v end
                c.hint = (down and rp.hintDown or rp.hint) or c.hint
                route[k] = c
            end
        end
    end
    return route
end
-- the dock pin of a route's own ride step (its leg's dock with a height, as TravelPick's docks): "dock:<leg>"
function SR.RidePin(t)
    if type(t) ~= "table" or t.type ~= "ride" or type(t.leg) ~= "string" then return nil end
    local T = ns.Travel
    local leg = T and type(T.Leg) == "table" and T.Leg[t.leg]
    return type(leg) == "table" and type(leg.dock) == "table" and type(leg.dock[5]) == "number" and ("dock:" .. t.leg) or nil
end
-- (tester beta.5 #2) still led up a ramp to the step's dock (Engine\Ride.lua: not "at the dock" yet)
-- (map, x, y: where you are - nearer the ramp point aimed at than the dock: on the ramp under it, not on top)
function SR.Climbing(t, map, x, y)
    local st = SR.state
    local p = st and st.target == t and st.route and st.route[st.i]
    if not (p and p.ramp and (p.ri or 0) > 0) then return false end
    if not map then return true end
    local me = { map = map, x = x, y = y }
    local dp, dg = Yards(me, p), Yards(me, { map = t.map, x = t.x, y = t.y })
    return not (dp and dg and dg < dp)
end

function SR.Plan(t, map, x, y, indoors, fromRoom, minK)
    SR.stats.plans = SR.stats.plans + 1
    if not (type(t) == "table" and Num(t.map) and Num(t.x) and Num(t.y)) then return nil, "notarget" end
    local job, args, live
    -- (2026-12-11, arrow-live-fix; the user: the arrow "wants me to go far back, even though there's plenty of open
    -- field") the live walk from where you stand leads on every leg; a ghost's own trail (corpse run) is only a hint:
    -- taken when the live walk can't get to the corpse (it ends short of it) or there is no live walk
    if t.via == nil and SR.On() then
        local startRoom = fromRoom or (Ready() and SR.RoomAt(map, x, y, indoors)) or nil
        local goalRoom = type(t.room) == "string" and SR.rooms[t.room] and t.room or SR.RoomAt(t.map, t.x, t.y, nil)
        local route
        route, job, args = LivePlan(t, map, x, y, startRoom, goalRoom)
        if route and not (t.trail and job and job.partial) then return route, "live", job, args end
        live = route
    end
    if t.trail then
        local route, how = PlanBase(t, map, x, y, indoors, fromRoom, minK)
        if route and how == "walk" then return SR.RampFix(route, map, x, y), how, job, args end
        if live then return live, "live", job, args end
    end
    local route, how = PlanBase(t, map, x, y, indoors, fromRoom, minK)
    return SR.RampFix(route, map, x, y), how, job, args
end

-- ------------------------------------------------------------------ following the route
function SR.On()
    local S = ns.Settings
    if not (S and S.Get) then return true end
    -- (2026-12-07) the arrow mode: steady / walk lead by points, straight doesn't (a save with the smart arrow off
    -- reads straight)
    if S.ArrowMode then return S.ArrowMode() ~= "straight" end
    return S.Get("smartArrow") ~= false
end

local function Key(t) return ("%s:%s:%s"):format(tostring(t.map), tostring(t.x), tostring(t.y)) end

local function Indoors()
    local Co = ns.Compat
    if Co and Co.Indoors then return Co.Indoors() end
    return nil
end

local function Now()
    local Co = ns.Compat
    return (Co and Co.Now and Co.Now()) or 0
end

-- On a stacked walk (P2) a re-plan for the same target keeps the walking order: no piece before the last walk
-- point passed (the game gives no height, so a piece on the floor above / below must not pull you back).
local function WalkProgress(st, t)
    if not (st and st.target == t and st.how == "walk" and st.route) then return nil end
    local stacked = false
    for _, v in ipairs(st.route) do if v.floor then stacked = true break end end
    if not stacked then return nil end
    local prev, cur = st.route[st.i - 1], st.route[st.i]
    if prev and prev.wi then return prev.wi end
    if cur and cur.wi then return cur.wi - 1 end
    return nil
end

-- (2026-12-11, arrow hold best) a search still running: the walk to the cell nearest the goal it has reached so far
-- (job.best, back along job.prev), cut at its first cell LIVE_FIRST yd (straight) from the start and straightened, as a
-- stand-in job { points, cells, ... } (reads fall through to the job; nothing of the job is changed). The settled part
-- of the search: the walk found later goes the same way 72 % of the time (offline trace, 2026-12-11).
-- nil: no progress yet, the search tables already freed, or not straightened within LIVE_FIRST_FRONT_MS.
local function BestSoFar(job)
    local LW = ns.LiveWalk
    if not (LW and LW.PullStart and LW.PullStep and LW.Split and LW.Mid) then return nil end
    if job.done or job.pull or not (job.best and job.prev and job.D and job.GY) then return nil end
    local prev, D, GY = job.prev, job.D, job.GY
    local back, at, guard = {}, job.best, 0
    while at and guard < 100000 do
        back[#back + 1] = at
        at = prev[at]
        guard = guard + 1
    end
    if #back < 2 then return nil end
    local sx, sy = LW.Mid(D, LW.Split(GY, back[#back]))
    local cells = {}
    for i = #back, 1, -1 do
        local id = back[i]
        cells[#cells + 1] = id
        local x, y = LW.Mid(D, LW.Split(GY, id))
        if sqrt((x - sx) ^ 2 + (y - sy) ^ 2) >= SR.LIVE_FIRST then break end
    end
    if #cells < 2 then return nil end
    local q = setmetatable({ found = false, cells = cells, frontier = true, bestSoFar = true }, { __index = job })
    local P = LW.PullStart(q, cells)
    local Co = ns.Compat
    local t0 = Co and Co.Ms and Co.Ms() or nil
    if not LW.PullStep(q, P, t0, SR.LIVE_FIRST_FRONT_MS) then return nil end
    q.points, q.done = P.pts, true
    if #q.points == 0 then return nil end
    return q
end
SR.BestSoFar = BestSoFar

-- (live walk) the long walk is still being found and nothing else leads but the straight line: a quick short walk
-- (LIVE_FIRST yd along the line, at most LIVE_FIRST_NODES cells, done at once) leads the first steps round what stands
-- right beside you (a hut, a fence) until the long one is ready. nil when it can't be found in one go.
local function QuickLive(job, player, args)
    local LW = ns.LiveWalk
    if not (LW and LW.Start and SR.LIVE_FIRST and args) then return nil end
    -- (round 16) down a tower's ramp first: its points lead meanwhile (NewPlan)
    if args.pre then
        local route = {}
        for _, v in ipairs(args.pre) do route[#route + 1] = v end
        route[#route + 1] = args.rest[#args.rest]
        return route
    end
    local cp, px, py = World(player)
    if not cp or cp ~= job.cont or not (Num(job.bx) and Num(job.by)) then return nil end
    local d = sqrt((job.bx - px) ^ 2 + (job.by - py) ^ 2)
    if d < SR.LIVE_MIN then return nil end
    if SR.LIVE_FIRST_BEST then
        local okb, b = pcall(BestSoFar, job)
        if okb and b then
            local r = LiveRoute(b, args.map, args.rest)
            for _, v in ipairs(r) do if v.live then v.bestHold = true end end
            r.bestHold = true
            return r
        end
    end
    -- (2026-12-07, steady arrow phase 7: Orgrimmar's "poll 2" jumps - the quick walk along the straight line went one
    -- way, the long walk a read later the other) the long search's own way so far (LiveSearch LW.Frontier): the walk to
    -- the cell it goes on from
    if SR.LIVE_FIRST_FRONT and LW.Frontier then
        local okf, f = pcall(LW.Frontier, job, SR.LIVE_FIRST_FRONT_MS)
        if okf and f and f.points and #f.points > 0 then return LiveRoute(f, args.map, args.rest) end
    end
    local u = math.min(1, SR.LIVE_FIRST / d)
    local h = LW.here
    -- (2026-12-07, level by continuity: from your level, LiveSearch LW.Here)
    local starts = h and h.cont == cp and (LW.LEVEL and h.level and { h.level } or h.nodes) or nil
    local q = LW.Start(cp, px, py, px + (job.bx - px) * u, py + (job.by - py) * u, starts, SR.CityBoxes(cp))
    if not q then return nil end
    -- (round 15) the danger price is off round the long walk's end, not round this short walk's own end (that let
    -- the first steps cut into a camp on the straight line)
    q.free = job.free or { { job.bx, job.by } }
    q.margin = job.margin
    q.cap = SR.LIVE_FIRST_NODES
    if not LW.Run(q, 2) or not q.points or #q.points == 0 then return nil end
    return LiveRoute(q, args.map, args.rest)
end
SR.QuickLive = QuickLive

SR.LIVE_KEEP = 0.9      -- a walk planned again on the way takes over only at most this share of the old one's length
                        -- (round 25: was 0.97; + LIVE_KEEP_YD, LIVE_HOLD)
SR.LIVE_KEEP_MID = true -- ... nor when you stand on its piece (KeepOld; round 12: on again, a hairpin is only
-- reached right at its turn - round 11's Desolace switchback wall came from cutting that turn)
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
local function KeepOld(old, t, room, route, player)
    if not (old and old.target == t and old.how == "live" and old.room == room and old.route and old.route.lw) then
        return false
    end
    local a = RouteLeft(old.route, old.i, player)
    local b = RouteLeft(route, 1, player)
    if not (a and b) then return false end
    -- (round 25) clearly shorter = LIVE_KEEP share AND LIVE_KEEP_YD yards; a walk that took over is held LIVE_HOLD s
    local better = b <= a * SR.LIVE_KEEP and a - b >= (SR.LIVE_KEEP_YD or 0)
    if better and not (old.holdUntil and Now() < old.holdUntil) then return false end
    -- (only while the old walk's next point can still be walked to straight from here: its length is measured in
    -- straight lines, and a point behind a wall is farther than that)
    local LW, p = ns.LiveWalk, old.route[old.i]
    if not (LW and LW.Sees and p) then return true end
    local cp, px, py = World(player)
    local cv, vx, vy = World(p)
    if not (cp and cv == cp and cp == old.route.lw.cont) then return true end
    if LW.Sees(old.route.lw, px, py, vx, vy) then return true end
    -- (you stand right on the straight piece the walk was cleared along - its point before to its next one - next to
    -- a corner the line brushes: the one you follow stays, no step back to your cell's middle; off it, you cut a
    -- corner by the reach radius: the new walk leads)
    -- (never right after running into something: that line may be the wall)
    if not SR.LIVE_KEEP_MID or (old.blockAt and Now() - old.blockAt < 2 * SR.LIVE_EVERY) then return false end
    local ca, ax, ay = World(old.prev)
    if not (ca and ca == cp) then return false end
    local ux, uy = vx - ax, vy - ay
    local len = sqrt(ux * ux + uy * uy)
    if len < 1 then return false end
    local u = ((px - ax) * ux + (py - ay) * uy) / (len * len)
    -- (not near its end: stuck against a wall right before the point, a new walk leads)
    if u < 0 or u > 0.8 then return false end
    local side = math.abs((px - ax) * uy - (py - ay) * ux) / len
    if side <= SR.LIVE_ON_LINE then return true end
    -- (round 12) a little more to the side, but the new walk only puts one point (your cell's middle) before the
    -- one you aim at: it leads to the same point, the one you follow stays (Auberdine's pier walk)
    local r2 = route[2]
    local d2 = r2 and Yards(r2, p)
    return side <= SR.LIVE_ON_SIDE and d2 ~= nil and d2 <= 1
end
SR.LIVE_ON_LINE = 0.5   -- yards off a walk's straight piece that still count as standing on it (KeepOld)
SR.LIVE_ON_SIDE = 2     -- (round 12) ... as far, when the new walk only adds your cell's middle before that point

local function NewPlan(t, player, indoors, room, why, snapped)
    local old = SR.state
    -- (round 16) led along a tower's ramp (connector `ramps`): its points still ahead stay, whatever made the re-plan
    if old and old.target == t and old.route and old.i and why ~= "target" and OnRamp(old.route, old.i, player) then
        if old.liveJob and ns.LiveWalk then ns.LiveWalk.Drop(old.liveJob) end
        old.liveJob, old.liveWhy = nil, nil
        old.at, old.from, old.room = Now(), player, room
        if old.how == "stuck" then old.how = "live" end
        return old
    end
    -- (round 15) planned again on a stairwell / ramp (a `chain` room) you are already being led up or down: its
    -- flights lie over each other on the map, so the nearest leg can be the one above you; the points still ahead
    -- of you in it stay (never sent to the top from the foot, or back down from half way)
    local cr = room and SR.rooms[room]
    if cr and cr.chain and old and old.target == t and old.route and old.i and why ~= "target" then
        for k = old.i, #old.route do
            if old.route[k].room == room and not old.route[k].goal then
                old.at, old.from, old.room = Now(), player, room
                if old.liveJob and ns.LiveWalk then ns.LiveWalk.Drop(old.liveJob) end
                old.liveJob, old.liveWhy = nil, nil
                return old
            end
        end
    end
    if old and old.liveJob and ns.LiveWalk then ns.LiveWalk.Drop(old.liveJob) end
    -- (round 17) just off a lift onto another map (its far landing ahead in the walk you had): the floor tracker
    -- starts again there - top and foot share one spot on the walking map, and the land under Thunder Bluff's lift
    -- top was taken for the one you stand on (the walk map pins the landing: LiveSearch DockPin)
    local lp = old and old.route and old.i and old.route[old.i]
    local offLift = lp and lp.gapFar and lp.gapFrom and lp.gapFrom.map ~= lp.map and player.map == lp.map
    if offLift
        and ns.LiveWalk and ns.LiveWalk.Forget then
        ns.LiveWalk.Forget()
    end
    -- (a stairwell / ramp you are on counts whatever the indoors flag says: round 15)
    local onChain = room and SR.rooms[room] and SR.rooms[room].chain
    -- (round 19) a re-plan on the way along a walk you follow: no free circle round you in a camp's reach (LivePlan)
    SR.planOnWay = why == "live" and old and old.target == t or nil
    SR.planFirst = why ~= "live" and SR.LIVE_FIRST_SLICES or nil
    local route, how, job, args = SR.Plan(t, player.map, player.x, player.y, indoors,
        (snapped or onChain) and room or nil, WalkProgress(old, t))
    SR.planOnWay, SR.planFirst = nil, nil
    -- (recorder N3: count only) a finished search that found no way (not one stopped at its node cap)
    if job and job.done and job.partial and not job.cap and not job.capped and ns.Gather and ns.Gather.ArrowLost then ns.Gather.ArrowLost("w") end
    -- (round 17: also just off a lift, when the walk you had isn't kept: Thunder Bluff's top was led
    -- straight at the goal into the landing's rail while the long walk was found)
    if job and not job.done and (how == "straight" or (args and args.pre))
        and not (old and old.target == t and old.how == "live" and not offLift) then
        local quick = QuickLive(job, player, args)
        if quick then route, how = quick, "live" end
    end
    -- (live walk) a new walk for the same target still being found: keep following the one you have meanwhile
    if job and not job.done and old and old.target == t and old.how == "live" and old.room == room then
        old.liveJob, old.liveArgs, old.at, old.from, old.liveWhy = job, args, Now(), player, why
        return old
    end
    -- (live walk) the walk planned again on the way (why "live": every LIVE_EVERY s) only takes over when it is
    -- clearly shorter than what is left of the one you follow (LIVE_KEEP): two walks about as long, found from two
    -- surfaces the tracker can't tell apart (a hill top, a roof beside it), never swap back and forth
    if why == "live" and how == "live" and route and KeepOld(old, t, room, route, player) then
        old.at, old.from = Now(), player
        return old
    end
    SR.state = { target = t, key = Key(t), route = route or { GoalPoint(t, nil) }, i = 1, room = room,
        how = how, why = why, prev = player, off = 0, offAt = old and old.offAt or -huge, c = player.c,
        roomAt = why ~= "target" and old and old.roomAt or -huge, pendN = 0,
        liveJob = job and not job.done and job or nil, liveArgs = args, at = Now(), from = player, liveOff = 0,
        holdUntil = why == "live" and how == "live" and Now() + SR.LIVE_HOLD or nil }
    ns.Bus.Fire("SmartRouteChanged", why)
    return SR.state
end

-- Perpendicular distance from p to the leg a -> b (yards), nil when unknown.
local function OffLeg(p, a, b)
    local ca, ax, ay = World(a)
    local cb, bx, by = World(b)
    local cp, px, py = World(p)
    if not (ca and cb and cp) or ca ~= cb or cb ~= cp then return nil end
    local vx, vy = bx - ax, by - ay
    local len2 = vx * vx + vy * vy
    local u = len2 > 0 and ((px - ax) * vx + (py - ay) * vy) / len2 or 0
    u = math.max(0, math.min(1, u))
    local dx, dy = px - (ax + u * vx), py - (ay + u * vy)
    return sqrt(dx * dx + dy * dy)
end

-- Walked past via point v towards n without touching its radius (corner cut): on n's side of v and not
-- further from n than v is (+ slack). A step that crosses a room wall (v and n in different rooms: door,
-- cave mouth) only counts once the player is in n's room (`room` = the player's room, nil = outdoors), so
-- standing outside next to a cave never moves the arrow on to the point inside.
-- A doorway point (v.door) also counts as passed while the room outline doesn't say so yet (our outlines are
-- rough): stepping over its middle towards the far side, at most its radius + slack to the side.
-- A baked walk point (v.walk) is a turn round something in the way (a switchback up a slope, the end of a fence):
-- it only counts as cut once the player is also past it coming from `from` (the point before / where the plan
-- started), never from the far side of a sharp turn; a player who cuts the corner off the line re-plans instead.
local function Passed(p, v, n, room, from, how)
    -- (round 16) a tower ramp's point: only ever reached (its loops lie over each other)
    if v.ramp then return false end
    local through = v.room ~= n.room and room ~= n.room
    if through and not v.door then return false end
    -- (round 15) a stairwell / ramp's point (a `chain` room: flights over each other) is only ever reached, never
    -- cut: from the foot of a ramp the turn above looks "passed"
    local vr = v.room and SR.rooms[v.room]
    if vr and vr.chain then return false end
    local cv, vx, vy = World(v)
    local cn, nx, ny = World(n)
    local cp, px, py = World(p)
    if not (cv and cn and cp) or cv ~= cn or cn ~= cp then return false end
    -- (round 16) a building's inner door point is never cut from outside the building while still more than twice
    -- its radius away: standing at the outer point, a goal across the hall made the inner one (straight through
    -- the doorway, 90 degrees off the way on) look passed. Close by (a doorway beside the way) it may be cut.
    if v.kind == "door" and not v.door and v.room and room ~= v.room and not through and vr and vr.indoor
        and (px - vx) ^ 2 + (py - vy) ^ 2 > (2 * (v.r or 3)) ^ 2 then
        return false
    end
    -- (round 17) nor right after its own doorway's middle on a walk we made (baked, the graph): the goal across the
    -- hall made it look passed from there (Northshire Abbey's trainers). A live walk knows the walls: left as it was.
    if how ~= "live" and v.kind == "door" and not v.door and vr and vr.indoor and room ~= v.room and from and from.door
        and Linked(from.id, v.id) then
        return false
    end    if v.walk and from then
        local cf, fx, fy = World(from)
        if cf == cv and (px - vx) * (vx - fx) + (py - vy) * (vy - fy) <= 0 then return false end
    end
    local ex, ey = nx - vx, ny - vy
    local dvn = sqrt(ex * ex + ey * ey)
    if dvn <= 0 then return true end
    local dot = (px - vx) * ex + (py - vy) * ey
    if through then
        local side = math.abs((px - vx) * ey - (py - vy) * ex) / dvn
        return dot > 0 and dot <= dvn * dvn and side <= (v.r or 3) + SR.PASS_SLACK
    end
    local dpn = sqrt((nx - px) ^ 2 + (ny - py) ^ 2)
    return dot > 0 and dpn < dvn + SR.PASS_SLACK
end
SR.Passed = Passed

-- Route length from the player along the rest of the route, nil when a leg can't be measured.
local function Left(st, player)
    local route, total = st.route, Yards(player, st.route[st.i])
    if not total then return nil end
    for k = st.i, #route - 1 do
        local d = Yards(route[k], route[k + 1])
        if not d then return nil end
        total = total + d
    end
    return total
end

-- (round 25) a point you may aim past along a live walk: none that must be reached itself (a tight turn by a wall,
-- a drop, a ramp's point, a door, a point in another room, a hairpin)
local function Soft(route, k)
    local v = route[k]
    if not (v and v.live) or v.tight or v.drop or v.ramp or v.door or v.gapFar or v.goal then return false end
    local n = route[k + 1]
    if not n or n.room ~= v.room then return false end
    return not Hairpin(route[k - 1], v, n)
end

-- (round 25, steadier arrow) the arrow aims LIVE_AHEAD yd ahead along the live walk you follow (LIVE_AHEAD_IN
-- indoors) instead of at its next point: a walk's turns come one after another without the arrow swinging at each.
-- Never past a point that must be reached (Soft), only to a spot you can walk to straight from here (LW.Sees); the
-- progress point stays route[st.i]. nil = aim at route[st.i].
local function Ahead(st, player, indoors)
    local route, i = st.route, st.i
    local p = route and route[i]
    local LW = ns.LiveWalk
    if not ((SR.LIVE_AHEAD or 0) > 0 and st.how == "live" and p and p.live and route.lw and LW and LW.Sees) then return nil end
    local cp, px, py = World(player)
    if not cp or cp ~= route.lw.cont then return nil end
    local left = (indoors and SR.LIVE_AHEAD_IN or SR.LIVE_AHEAD) - (Yards(player, p) or huge)
    local best
    for k = i, #route - 1 do
        if left <= 0 or not Soft(route, k) then break end
        local v, n = route[k], route[k + 1]
        local cv, vx, vy = World(v)
        local cn, nx, ny = World(n)
        if not (cv == cp and cn == cp) then break end
        local seg = sqrt((nx - vx) ^ 2 + (ny - vy) ^ 2)
        local f = seg > 0 and math.min(1, left / seg) or 1
        local tx, ty = vx + (nx - vx) * f, vy + (ny - vy) * f
        if not LW.Sees(route.lw, px, py, tx, ty) then break end
        best = { k + 1, tx, ty, k + f }
        if f < 1 then break end
        left = left - seg
    end
    -- (round 26: the A-B-A flips went 335 -> 850 with round 25's aim ahead) the aimed spot only ever moves on along
    -- the walk: one that would fall back (the farther spot can't be seen from this step, you came nearer to the
    -- point) keeps the last one while it still is ahead of the point you go to and can be walked to straight
    local last = st.ahead
    if last and last.route == route and last.at >= i and (not best or best[4] < last.at)
        and LW.Sees(route.lw, px, py, last.wx, last.wy) then
        return last.p
    end
    if not best then st.ahead = nil return nil end
    local n = route[best[1]]
    local x, y = ToMap(n.map, cp, best[2], best[3])
    if not x then st.ahead = nil return nil end
    local a = { map = n.map, x = x, y = y, r = n.r, kind = n.kind, live = true, ahead = true }
    st.ahead = { route = route, at = best[4], wx = best[2], wy = best[3], p = a }
    return a
end
SR.Ahead = Ahead

-- (round 25, steadier arrow) off the walk you follow: back onto it ahead of you - a slant join REJOIN_F x (then 2x,
-- 3x) as far along it as you are off, where you can walk straight - instead of a new walk. The join is put in as the
-- next point (the walk and the line stay). false = no such join (then planned anew).
function SR.Rejoin(st, player)
    local route = st.route
    local LW = ns.LiveWalk
    if not (SR.LIVE_REJOIN and st.how == "live" and route and route.lw and LW and LW.Sees and st.prev) then return false end
    local p = route[st.i]
    if not (p and p.live) then return false end
    local cp, px, py = World(player)
    local ca, ax, ay = World(st.prev)
    local cb, bx, by = World(p)
    if not (cp and cp == ca and cp == cb and cp == route.lw.cont) then return false end
    local vx, vy = bx - ax, by - ay
    local l2 = vx * vx + vy * vy
    local u = l2 > 0 and math.max(0, math.min(1, ((px - ax) * vx + (py - ay) * vy) / l2)) or 0
    local jx, jy = ax + u * vx, ay + u * vy
    local off = sqrt((px - jx) ^ 2 + (py - jy) ^ 2)
    if off > SR.REJOIN_MAX then return false end
    for _, f in ipairs({ SR.REJOIN_F, 2, 3 }) do
        local want = math.max(off * f, 5)
        local sx, sy, k = jx, jy, st.i
        local tx, ty
        while route[k] do
            local v = route[k]
            local cv, wx, wy = World(v)
            if cv ~= cp then break end
            local seg = sqrt((wx - sx) ^ 2 + (wy - sy) ^ 2)
            if want <= seg then
                tx, ty = sx + (wx - sx) * want / seg, sy + (wy - sy) * want / seg
                break
            end
            -- (never past a point that must be reached: the join is that point itself)
            if not Soft(route, k) then tx, ty = wx, wy break end
            want = want - seg
            sx, sy, k = wx, wy, k + 1
        end
        if tx and route[k] and LW.Sees(route.lw, px, py, tx, ty) then
            local v = route[k]
            local x, y = ToMap(v.map, cp, tx, ty)
            if x then
                local _, wx, wy = World(v)
                if (tx - wx) ^ 2 + (ty - wy) ^ 2 > 1 then
                    table.insert(route, k, { map = v.map, x = x, y = y, r = SR.LIVE_R, kind = "path", via = true, walk = true,
                        live = true, c = cp, wx = tx, wy = ty, rejoin = true, room = v.room })
                end
                st.i, st.prev, st.off, st.liveOff = k, player, 0, 0
                st.stuckD, st.ahead = nil, nil
                st.rejoins = (st.rejoins or 0) + 1
                ns.Bus.Fire("SmartRouteChanged", "rejoin")
                return true
            end
        end
    end
    return false
end

-- Per position poll (the arrow's 0.25 s read): the point to aim at and what it is. info = nil means
-- "point straight at the target" (setting off, straight for this target, no route needed, no data).
--   info = { via = true, point, hint, kind, left (via points left), goalYards (along the route), route }
function SR.Aim(t, map, x, y)
    if not (t and SR.On()) or SR.straightFor == t then return t, nil end
    if not (Num(map) and Num(x) and Num(y)) then return t, nil end
    -- (2026-12-15) the new arrow (Engine\Lead.lua); false = not for it (a ride, another continent, a city under a roof)
    local Ld = ns.Lead
    if Ld and Ld.On() then
        local a, v = Ld.Aim(t, map, x, y)
        if a then return a, v end
    elseif SR.state and SR.state.lead then
        SR.state = nil
    end
    -- (2026-12-07) the steady arrow (the default mode): one fixed point per stage (Engine\Stages.lua)
    local Stg = ns.Stages
    -- (2026-12-11, corpse run) a ghost's own trail (t.trail) is led here by its walk, not by the steady stages
    if Stg and Stg.Steady() and not t.trail then return Stg.Aim(t, map, x, y) end
    if SR.state and SR.state.steady then SR.state = nil end
    SR.stats.polls = SR.stats.polls + 1
    local player = { map = map, x = x, y = y }
    local pc, pwx, pwy = World(player)
    if not pc then return t, nil end
    local indoors = Indoors()
    -- (live walk) the surface you stand on is followed on every read (several levels: a walk starts on yours)
    local LWk = ns.LiveWalk
    if SR.LIVE and LWk and LWk.raw and LWk.raw[pc] and LWk.Here then LWk.Here(pc, pwx, pwy, indoors) end
    local room = SR.RoomAt(map, x, y, indoors)
    local st = SR.state
    -- indoors, but just outside every outline (rough outlines, a wide hall): the nearest indoor room, so the
    -- arrow keeps leading to that room's next point instead of falling back to straight through the wall
    -- Only from inside a room (the last poll was in one: up to SNAP_YARDS) or with no plan yet (a /reload, a new
    -- step: up to SNAP_FRESH); someone who was outdoors stays outdoors (a lagging flag near a cave isn't a way in).
    -- An outdoor room (a walled city, the hill over the Deathknell crypt) counts as "no outline" here: indoors
    -- under it you are in a building or crypt below, not on its open ground (2026-11-27, the crypt hill room).
    local snapped = false
    local here = room and SR.rooms[room]
    if (room == nil or not (here and here.indoor)) and indoors == true then
        local fresh = not st or st.target ~= t
        local was = not fresh and st.room and SR.rooms[st.room]
        if fresh or (was and was.indoor) then
            local near = SR.NearRoom(map, x, y, fresh and SR.SNAP_FRESH or SR.SNAP_YARDS, not fresh and st.room or nil)
            if near then room, snapped = near, true end
        end
    end
    -- hysteresis (beta.5 "arrow jumps while I stand still"): IsIndoors flickers in doorways and cave mouths. The
    -- flag alone never takes you out of the room you are in while you still stand inside its outline: only
    -- leaving the outline does (entering an indoor room still needs the flag, as before).
    if st and st.room and room ~= st.room and indoors == false and SR.RoomAt(map, x, y, nil) == st.room then
        room = st.room
    end
    -- (round 15) led onto a stairwell / ramp (a `chain` room: the point aimed at is on it) and inside its outline:
    -- on it, whatever the indoors flag says (an open zeppelin tower's ramp); its points then lead on in order
    if st and room == nil and st.target == t and st.route then
        local p = st.route[st.i]
        local pr = p and p.room and SR.rooms[p.room]
        if pr and pr.chain and pr.map == map and x >= pr.minx and x <= pr.maxx and y >= pr.miny and y <= pr.maxy
            and SR.InPoly(pr.poly, x, y) then
            room, snapped = p.room, true
        end
    end
    local follow = true
    if not st or st.target ~= t or st.key ~= Key(t) then
        st = NewPlan(t, player, indoors, room, "target", snapped)
        follow = false
    elseif player.c ~= st.c then
        st = NewPlan(t, player, indoors, room, "room", snapped)
        follow = false
    elseif room ~= st.room then
        -- A room the route leads into (a point ahead is in it) re-plans at once. Any other room change
        -- (stepping back over a doorway) must hold for ROOM_POLLS polls in a row, and such re-plans come at
        -- most once per ROOM_EVERY seconds: walking along a room edge flickered the arrow.
        local expected, behind = false, false
        for k = st.i, #st.route do
            if st.route[k].room == room then expected = true break end
        end
        for k = 1, st.i - 1 do
            if room ~= nil and st.route[k].room == room then behind = true break end
        end
        -- A room the route already took you out of, while you still walk the current leg (a way out that runs
        -- over a lower floor: the crypt's last stairs above its hall), doesn't send you back down.
        local hold = false
        if behind and not expected and st.i <= #st.route then
            local off = OffLeg(player, st.prev, st.route[st.i])
            hold = off ~= nil and off <= SR.HOLD_YARDS
        end
        -- (round 26, Orgrimmar: the walk over the gate's wall-walk read as Durotar, the graph sent you out through the
        -- gate and back, every 2 polls) following a live walk from open ground to open ground (a city's outdoor grid
        -- room, its edge, the zone round it): the walk crosses that edge itself, no re-plan while on its leg
        if not hold and st.how == "live" and st.i <= #st.route and st.route[st.i].live then
            local cur, was = room and SR.rooms[room], st.room and SR.rooms[st.room]
            if not (cur and cur.indoor) and not (was and was.indoor) then
                local off = OffLeg(player, st.prev, st.route[st.i])
                if off ~= nil and off <= SR.LIVE_OFF then hold, expected = true, false end
            end
        end
        if st.pendRoom == room then st.pendN = st.pendN + 1 else st.pendRoom, st.pendN = room, 1 end
        local now = Now()
        if hold then
            room = st.room
            st.pendRoom, st.pendN = nil, 0
        elseif expected then
            -- (phase 11: a plan kept as it was - led along a ramp / the stairs - follows on in this read: at the stairs'
            -- foot inside a house the foot was aimed at once more)
            local was = st
            st = NewPlan(t, player, indoors, room, "room", snapped)
            follow = st == was
        elseif st.pendN >= SR.ROOM_POLLS and now - st.roomAt >= SR.ROOM_EVERY then
            local was = st
            st = NewPlan(t, player, indoors, room, "room", snapped)
            st.roomAt = now
            follow = st == was
        end
    else
        st.pendRoom, st.pendN = nil, 0
    end
    -- (live walk) the walk being found in the background (one slice a frame, and one more on each poll) is ready:
    -- follow it from here
    -- (round 15) a walk found from outside that reaches you once you are on a stairwell / ramp (a `chain` room):
    -- its points lead you there, in order; the walk would start again from the 2-D spot under / over you
    local onChainNow = room and SR.rooms[room] and SR.rooms[room].chain
    if follow and st.liveJob and onChainNow then
        if ns.LiveWalk and ns.LiveWalk.Drop then ns.LiveWalk.Drop(st.liveJob) end
        st.liveJob, st.liveWhy = nil, nil
    end
    if follow and st.liveJob and not st.liveJob.done and ns.LiveWalk then
        local job = st.liveJob
        if ns.LiveWalk.Run(job, 1) then ns.LiveWalk.Drop(job) end
    end
    if follow and st.liveJob and st.liveJob.done then
        local job, args = st.liveJob, st.liveArgs
        st.liveJob = nil
        local why = st.liveWhy
        st.liveWhy = nil
        -- (recorder N3: count only) the background search found no way (not stopped at its node cap)
        if job.partial and not job.cap and not job.capped and ns.Gather and ns.Gather.ArrowLost then ns.Gather.ArrowLost("w") end
        -- (round 16) on a tower's ramp meanwhile: the new walk only when it holds the ramp point you are led to (down
        -- the ramp: the walk on from its foot), from that point on
        local cur = st.route and st.route[st.i]
        local rampAt
        if job.points and args and cur and cur.ramp and OnRamp(st.route, st.i, player) then
            local nr = LiveRoute(job, args.map, args.rest, args.pre)
            for k, v in ipairs(nr) do
                if v.ramp == cur.ramp and v.ri == cur.ri then rampAt = k break end
            end
            if not rampAt then job = { done = true } end
        end
        if job.points and args and why == "live" and not rampAt
            and KeepOld(st, t, st.room, LiveRoute(job, args.map, args.rest, args.pre), player) then
            -- (planned again on the way, not clearly shorter: the walk you follow stays, LIVE_KEEP)
            st.at, st.from = Now(), player
        elseif job.points and args then
            st.route, st.i, st.how, st.prev, st.off, st.liveOff = LiveRoute(job, args.map, args.rest, args.pre), 1, "live",
                player, 0, 0
            st.stuckD = nil
            if why == "live" then st.holdUntil = Now() + SR.LIVE_HOLD end
            if rampAt then st.i = rampAt end
            -- the walk was found from where you stood a moment ago (a long one takes a few frames): on from the
            -- farthest of its first points you can walk to straight from here; none (you dropped off a ledge
            -- meanwhile): planned again at once
            local moved = st.from and Yards(player, st.from)
            if moved and moved > SR.LIVE_AT and ns.LiveWalk.Sees and not rampAt and not st.route[1].ramp then
                local cp, px, py = World(player)
                local seen
                for k = 1, math.min(#st.route, SR.LIVE_LOOK) do
                    local v = st.route[k]
                    local cv, vx, vy = World(v)
                    if cp and cv == cp and ns.LiveWalk.Sees(job, px, py, vx, vy) then seen = k end
                    if not v.live then break end
                end
                if seen then st.i = seen else st.replanNow = true end
            end
            ns.Bus.Fire("SmartRouteChanged", "live")
        end
    end
    if follow then
        local route = st.route
        while st.i < #route do
            local p, n = route[st.i], route[st.i + 1]
            local d = Yards(player, p)
            local reached
            if p.gapFar and p.gapFrom then
                -- a lift's / portal's far landing (P2): reached once you are on its map, or (both landings on one
                -- map, one above the other) once you have stepped off and walked away from the shaft
                if p.gapFrom.map ~= p.map then reached = player.map == p.map
                else reached = d ~= nil and d > SR.LIFT_OFF end
            elseif n.gapFar then
                reached = d ~= nil and d <= (p.r or 3) -- the lift itself: only by standing at it
            else
                local a = route[st.i - 1] or st.prev
                if p.live and Hairpin(a, p, n) then
                    -- (round 12) a live walk's hairpin (a switchback's turn, round a wall's end): its inside is the
                    -- wall or the drop between the two ramps, and the walking map's cells are too coarse to tell
                    -- a line past its tip from one into it: only right at the turn and not short of it
                    reached = d ~= nil and d <= SR.LIVE_AT and AtTurn(player, a, p)
                else
                    reached = (d and d <= (p.r or 3)) or Passed(player, p, n, room, st.prev, st.how)
                    if reached and p.live then reached = LiveSees(route, p, n, player) end
                    -- (round 13) a live point on a cell with surfaces over each other (a tower's spiral ramp, a
                    -- bridge over a road) is reached only on its own surface: never from the floor under it
                    if reached and p.node and OnSurface(p.c, p.node) == false then
                        -- (round 26) standing right on it for LIVE_UNDER_POLLS reads (the arrow points at your feet:
                        -- round 25's 3 s stuck wait came too late): on to the next point
                        if d and d <= SR.LIVE_UNDER_YD then st.underN = (st.underN or 0) + 1 else st.underN = 0 end
                        reached = st.underN >= SR.LIVE_UNDER_POLLS
                    end
                end
            end
            if reached then
                -- (round 18) a ramp walked down to its foot: the floor tracker followed the walk map's own steps, not
                -- the ramp, so it may still hold the platform; it starts over from every surface of the cell
                if p.ramp and p.ri and p.ri < 0 and not n.ramp and ns.LiveWalk then ns.LiveWalk.here = nil end
                st.prev, st.i, st.off, st.underN = p, st.i + 1, 0, 0
            else
                break
            end
        end
        if st.how == "live" then
            local now, fight = Now(), InCombat()
            -- (round 16) led along a tower's ramp: never planned again there (its loops lie over each other)
            local onRamp = OnRamp(route, st.i, player)
            if onRamp then st.replanNow = nil end
            -- the point aimed at can't be walked to straight from where you stand now (you went on past it round a
            -- corner, slid along a wall, stand on another surface): on to the farthest of the next LIVE_LOOK points
            -- that can; none: planned again from here (at most every LIVE_UNSEEN s). Checked once a cell.
            local aimP = route[st.i]
            if SR.LIVE_SEE_AIM and aimP and aimP.live and route.lw and ns.LiveWalk.Sees and ns.LiveWalk.here then
                local h = ns.LiveWalk.here
                local key = h.gx * 65536 + h.gy
                if st.seeKey ~= key or st.seeI ~= st.i then
                    st.seeKey, st.seeI = key, st.i
                    local cp, px, py = World(player)
                    local cv, vx, vy = World(aimP)
                    if cp and cp == cv and cp == route.lw.cont and not ns.LiveWalk.Sees(route.lw, px, py, vx, vy) then
                        local seen
                        for k = st.i + 1, math.min(#route, st.i + SR.LIVE_LOOK) do
                            local v = route[k]
                            local cw, wx, wy = World(v)
                            if cw == cp and ns.LiveWalk.Sees(route.lw, px, py, wx, wy) then seen = k end
                            if not v.live then break end
                        end
                        if seen then
                            st.prev, st.i, st.off, st.seeI = route[seen - 1], seen, 0, seen
                        elseif not st.liveJob and now - (SR.unseenAt or -huge) >= SR.LIVE_UNSEEN then
                            SR.unseenAt, st.replanNow = now, true
                        end
                    end
                end
            end
            -- planned again from where you are: after moving LIVE_MOVE yd (every LIVE_EVERY s), at once when off the
            -- leg (in combat only as far off as before: OFF_YARDS / OFF_EVERY, tos)
            local off = st.i <= #route and OffLeg(player, st.prev, route[st.i]) or nil
            if off and off > (fight and SR.OFF_YARDS or SR.LIVE_OFF) then st.liveOff = (st.liveOff or 0) + 1
            else st.liveOff = 0 end
            local moved = st.from and Yards(player, st.from)
            -- stuck: trying to move (sliding along something, running against it) for LIVE_STUCK s without getting
            -- closer to the point: the walk started on a surface you aren't on (a ledge over you, the hollow under
            -- it): that one is dropped and the walk planned again from the others
            local aim = route[st.i]
            local da = aim and Yards(player, aim)
            local replanned = false
            -- (trying to move: moved since the last read, or running against something: the game's speed > 0)
            local step = st.lastP and Yards(player, st.lastP) or 0
            local dt = st.lastT and now - st.lastT or 0
            st.lastP, st.lastT = player, now
            local trying = (step or 0) > 0.2
            local running, speed
            speed = 0
            do
                local Co = ns.Compat
                local ok, _, cur = false, nil, nil
                if Co and Co.RunSpeed then ok, _, cur = pcall(Co.RunSpeed) end
                running = ok and type(cur) == "number" and cur > 0
                if running then speed = cur end
            end
            trying = trying or running
            -- running against something: not moving at all (pressed into a wall, a ledge you can't step off: 2 a
            -- read) or sliding along it (moving less than LIVE_SLIDE of your speed: 1 a read); LIVE_BLOCKED in a
            -- row = stuck at once, also while a new walk is still being found (it starts on the same wrong surface)
            if running and dt > 0 and da and da > SR.LIVE_AT then
                local s = step or 0
                if s <= SR.LIVE_STILL then st.blockN = (st.blockN or 0) + 2 st.blockAt = now
                elseif s < speed * dt * SR.LIVE_SLIDE then st.blockN = (st.blockN or 0) + 1 st.blockAt = now
                else st.blockN = 0 end
            else
                st.blockN = 0
            end
            -- (round 26) standing right at the point while the floor tracker puts you on another surface (under a
            -- bridge, beside a ledge): it is never reached and the arrow points at your feet - stuck at once (round
            -- 25's 3 s wait left it there), at most once a LIVE_UNDER s
            if da and not fight and not onRamp then
                if st.blockN >= SR.LIVE_BLOCKED then
                    st.blockN = 0
                    local lw = route.lw
                    -- (round 17) the step you ran into is remembered for the session: later walks go round it
                    local hx, hy, hax, hay
                    if lw and ns.LiveWalk.Block then
                        local cp, px, py = World(player)
                        local ca, ax, ay = World(aim)
                        if cp and cp == ca and cp == lw.cont then
                            hx, hy, hax, hay = px, py, ax, ay
                            ns.LiveWalk.Block(lw, px, py, ax, ay)
                        end
                    end
                    -- (B13) the way you were held back tells which surface you stand on (LiveWalk.DOUBT_DIR)
                    if lw and ns.LiveWalk.Doubt then ns.LiveWalk.Doubt(lw, hx, hy, hax, hay) end
                    -- (not kept while the new walk is found: that route is the one you are stuck on; a quick
                    -- short walk from the surfaces left leads meanwhile)
                    st.how = "stuck"
                    st = NewPlan(t, player, indoors, room, "stuck", snapped)
                    st.offAt = now
                    replanned = true
                elseif not st.stuckD or st.stuckI ~= st.i or da < st.stuckD - SR.LIVE_GAIN then
                    st.stuckD, st.stuckI, st.stuckTry = da, st.i, 0
                else
                    if trying then st.stuckTry = (st.stuckTry or 0) + dt end
                    if st.stuckTry >= SR.LIVE_STUCK and not st.liveJob then
                        -- (also with no other surface to try: planned again from right here, e.g. after a drop
                        -- off a ledge while the walk was still being found)
                        local lw = route.lw
                        if lw and ns.LiveWalk.Doubt then ns.LiveWalk.Doubt(lw) end
                        st = NewPlan(t, player, indoors, room, "stuck", snapped)
                        st.offAt = now
                        replanned = true
                    end
                end
            end
            -- (round 13) the walk is used up but the goal is pinned to a surface you aren't on (under a tower's
            -- platform): planned again from here (at most every LIVE_UNSEEN s), up to it
            local gp = route[st.i]
            if gp and gp.goal and gp.pin and not replanned and not st.liveJob and not onRamp
                and now - (SR.pinAt or -huge) >= SR.LIVE_UNSEEN then
                local cg = World(gp)
                if cg and OnPin(cg, gp.pin) == false then SR.pinAt, st.replanNow = now, true end
            end
            -- (round 25, LIVE_STEADY) no re-plan while you follow the walk; only a walk that ends short of the goal (a
            -- capped search, a quick stand-in) is planned again on the way, every LIVE_AGE s after LIVE_AGE_MOVE yd
            local again
            if SR.LIVE_STEADY then
                local lw = route.lw
                again = lw and (lw.partial or lw.cap) and not fight and moved and moved >= SR.LIVE_AGE_MOVE
                    and now - st.at >= SR.LIVE_AGE
            else
                again = not fight and moved and moved >= SR.LIVE_MOVE and now - st.at >= SR.LIVE_EVERY
            end
            local offNow = st.liveOff >= SR.OFF_POLLS and now - st.at >= (fight and SR.OFF_EVERY or SR.LIVE_OFF_EVERY)
            -- (round 25) off the walk: back onto the same walk ahead first
            if offNow and not replanned and not onRamp and not st.liveJob and SR.Rejoin(st, player) then
                offNow, st.liveOff = false, 0
            end
            if not replanned and not st.liveJob and not onRamp and (st.replanNow or offNow or again) then
                st.replanNow = nil
                st = NewPlan(t, player, indoors, room, st.liveOff >= SR.OFF_POLLS and "off" or "live", snapped)
                st.offAt = now
            end
        elseif st.i < #route then
            local off = OffLeg(player, st.prev, route[st.i])
            -- P5: on a walk, back to it from 20 yd off (every 3 s at most); in combat as before (tos)
            local onWalk = st.how == "walk" and not InCombat()
            if off and off > (onWalk and SR.OFF_WALK_YARDS or SR.OFF_YARDS) then
                st.off = st.off + 1
                local now = Now()
                if st.off >= SR.OFF_POLLS and now - st.offAt >= (onWalk and SR.OFF_WALK_EVERY or SR.OFF_EVERY) then
                    st = NewPlan(t, player, indoors, room, "off", snapped)
                    st.offAt = now
                end
            else
                st.off = 0
            end
        end
    end
    -- (2026-12-10, Azshara hang) only the search this plan waits for stays queued (LiveWalk KeepOnly)
    if LWk and LWk.KeepOnly then LWk.KeepOnly(st.liveJob) end
    local p = st.route[st.i]
    if not p or p.goal then return t, nil end
    -- (round 25) aimed a little ahead along the walk; the point (progress, hint, pulse) stays p
    local a = Ahead(st, player, indoors) or p
    return a, { via = true, point = p, hint = SR.Hint(p, st.route[st.i + 1]), kind = p.kind, left = #st.route - st.i,
        goalYards = Left(st, player), route = st.route, index = st.i }
end

-- "Point straight at the goal" for this one target (arrow menu); a new target ends it.
function SR.Straight(t)
    SR.straightFor = t
    ns.Bus.Fire("SmartRouteChanged", "straight")
end

function SR.Reset()
    SR.state, SR.unseenAt = nil, nil
    SR.ForgetLive()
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
