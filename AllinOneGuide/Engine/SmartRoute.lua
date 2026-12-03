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
function SR.Register(data)
    if type(data) ~= "table" or type(data.area) ~= "string" then return false, "bad data" end
    if not SR.sources[data.area] then SR.order[#SR.order + 1] = data.area end
    SR.sources[data.area] = data
    SR.dirty = true
    return true
end

local function Problem(text)
    if #SR.problems < 50 then SR.problems[#SR.problems + 1] = text end
end

local function PolyArea(poly)
    local a = 0
    for i = 1, #poly do
        local p, q = poly[i], poly[i % #poly + 1]
        a = a + p[1] * q[2] - q[1] * p[2]
    end
    return math.abs(a) / 2
end

local function AddEdge(adj, from, to, cost)
    local list = adj[from]
    if not list then list = {} adj[from] = list end
    for _, e in ipairs(list) do
        if e.to == to then
            if cost then e.cost = cost end
            return
        end
    end
    list[#list + 1] = { to = to, cost = cost }
end

-- Turns the registered data into nodes (x / y 0-1), rooms per map and the link list (both ways unless oneWay).
function SR.Build()
    SR.nodes, SR.rooms, SR.roomsByMap, SR.adj, SR.problems = {}, {}, {}, {}, {}
    local byInside = {}
    for _, area in ipairs(SR.order) do
        local data = SR.sources[area]
        for _, c in ipairs(Items(data.connectors)) do
            if type(c) == "table" and type(c.id) == "string" and Num(c.map) and Num(c.x) and Num(c.y) then
                if SR.nodes[c.id] then Problem("duplicate connector " .. c.id) end
                local kind = SR.RADIUS[c.kind] and c.kind or "path"
                SR.nodes[c.id] = { id = c.id, map = c.map, x = c.x / 100, y = c.y / 100, kind = kind,
                    r = Num(c.r) and c.r or SR.RADIUS[kind], hint = type(c.hint) == "string" and c.hint or nil,
                    inside = type(c.inside) == "string" and c.inside or nil, src = c, area = area }
            else
                Problem("bad connector in " .. area)
            end
        end
        for _, r in ipairs(Items(data.rooms)) do
            local poly, ok = {}, type(r) == "table" and type(r.id) == "string" and Num(r.map)
            for _, p in ipairs(ok and Items(r.poly) or {}) do
                if type(p) == "table" and Num(p[1]) and Num(p[2]) then poly[#poly + 1] = { p[1] / 100, p[2] / 100 }
                else ok = false end
            end
            if ok and #poly >= 3 then
                local room = { id = r.id, map = r.map, poly = poly, indoor = r.indoor == true, chain = r.chain == true,
                    grid = r.grid == true,
                    area = PolyArea(poly),
                    minx = huge, maxx = -huge, miny = huge, maxy = -huge }
                for _, p in ipairs(poly) do
                    room.minx, room.maxx = math.min(room.minx, p[1]), math.max(room.maxx, p[1])
                    room.miny, room.maxy = math.min(room.miny, p[2]), math.max(room.maxy, p[2])
                end
                SR.rooms[r.id] = room
                local list = SR.roomsByMap[r.map] or {}
                list[#list + 1] = room
                SR.roomsByMap[r.map] = list
            else
                Problem("bad room in " .. area)
            end
        end
    end
    for id, n in pairs(SR.nodes) do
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
-- the polygon decides alone).
function SR.RoomAt(map, x, y, indoors)
    if not (Num(map) and Num(x) and Num(y)) then return nil end
    Ready()
    local best
    for _, r in ipairs(SR.roomsByMap[map] or {}) do
        if x >= r.minx and x <= r.maxx and y >= r.miny and y <= r.maxy and not (r.indoor and indoors == false)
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
        for _, e in ipairs(SR.adj and SR.adj[n.id] or {}) do
            local o = SR.nodes[e.to]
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
        via = true, c = n.c, wx = n.wx, wy = n.wy }
end

local function GoalPoint(t, room)
    return { map = t.map, x = t.x, y = t.y, r = t.r, room = room, goal = true }
end

local function Linked(a, b)
    for _, e in ipairs(SR.adj and SR.adj[a] or {}) do
        if e.to == b then return true end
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
local function Doorways(route)
    for k = 1, #route - 1 do
        local a, b = route[k], route[k + 1]
        if a.id and b.id and not a.door and a.kind ~= "stairs" and a.room ~= b.room and a.map == b.map
            and Linked(a.id, b.id) then
            a.x, a.y, a.door = (a.x + b.x) / 2, (a.y + b.y) / 2, true
            a.c, a.wx, a.wy = nil, nil, nil
        end
    end
    -- v0.3.1 P4: a ride (tram, portal, a walk's lift / portal far landing) is no walking leg: marked so the path line
    -- doesn't draw a line over the land between its two ends
    for k = 2, #route do
        local a, b = route[k - 1], route[k]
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
            for _, e in ipairs(SR.adj[a.id] or {}) do
                local b = SR.nodes[e.to]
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

-- Plain Dijkstra (linear-scan minimum; graphs are 20-300 nodes). Start = the player, joined to the player's room
-- ("" = outdoors) by StartLinks; goal linked from every node of the goal's room.
local function Dijkstra(start, goal, startRoom, goalRoom)
    local dist, prev, done = {}, {}, {}
    local open = {}
    for id, d in pairs(StartLinks(start, startRoom)) do
        dist[id], open[id] = d, true
    end
    local goalNodes = {}
    for _, n in ipairs(SR.byInside[goalRoom or ""] or {}) do goalNodes[n.id] = true end
    local bestGoal, bestLast = huge, nil
    while true do
        local cur, cd = nil, huge
        for id in pairs(open) do
            local d = dist[id]
            if d < cd or (d == cd and cur and id < cur) then cur, cd = id, d end
        end
        if not cur or cd >= bestGoal then break end
        open[cur], done[cur] = nil, true
        local node = SR.nodes[cur]
        if goalNodes[cur] then
            local g = Yards(node, goal)
            if g and cd + g < bestGoal then bestGoal, bestLast = cd + g, cur end
        end
        for _, e in ipairs(SR.adj[cur] or {}) do
            if not done[e.to] then
                local to = SR.nodes[e.to]
                local c = e.cost
                if not c then
                    c = Yards(node, to)
                    if c then c = c * (SR.FACTOR[node.kind] or SR.FACTOR[to.kind] or 1) end
                end
                if c and (dist[e.to] == nil or cd + c < dist[e.to]) then
                    dist[e.to], prev[e.to], open[e.to] = cd + c, cur, true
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

-- The route from the player to the target: a list of points, the last one the goal. why = "straight" (same
-- room / no data / via = false), "via" (the step's own list), "walk" (the step's baked walk), "graph", "nopath"
-- (fell back to straight).
function SR.Plan(t, map, x, y, indoors, fromRoom, minK)
    SR.stats.plans = SR.stats.plans + 1
    if not (type(t) == "table" and Num(t.map) and Num(t.x) and Num(t.y)) then return nil, "notarget" end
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
    if startRoom == goalRoom then return { GoalPoint(t, goalRoom) }, "straight" end
    local start = { map = map, x = x, y = y }
    local goal = GoalPoint(t, goalRoom)
    local ids = Dijkstra(start, goal, startRoom, goalRoom)
    if not ids then return { goal }, "nopath" end
    local route = {}
    for _, id in ipairs(ids) do route[#route + 1] = Point(SR.nodes[id]) end
    route[#route + 1] = goal
    return Doorways(route), "graph"
end

-- ------------------------------------------------------------------ following the route
function SR.On()
    local S = ns.Settings
    if not (S and S.Get) then return true end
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

local function NewPlan(t, player, indoors, room, why, snapped)
    local route, how = SR.Plan(t, player.map, player.x, player.y, indoors, snapped and room or nil,
        WalkProgress(SR.state, t))
    SR.state = { target = t, key = Key(t), route = route or { GoalPoint(t, nil) }, i = 1, room = room,
        how = how, why = why, prev = player, off = 0, offAt = SR.state and SR.state.offAt or -huge, c = player.c,
        roomAt = why ~= "target" and SR.state and SR.state.roomAt or -huge, pendN = 0 }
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
local function Passed(p, v, n, room, from)
    local through = v.room ~= n.room and room ~= n.room
    if through and not v.door then return false end
    local cv, vx, vy = World(v)
    local cn, nx, ny = World(n)
    local cp, px, py = World(p)
    if not (cv and cn and cp) or cv ~= cn or cn ~= cp then return false end
    if v.walk and from then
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

-- Per position poll (the arrow's 0.25 s read): the point to aim at and what it is. info = nil means
-- "point straight at the target" (setting off, straight for this target, no route needed, no data).
--   info = { via = true, point, hint, kind, left (via points left), goalYards (along the route), route }
function SR.Aim(t, map, x, y)
    if not (t and SR.On()) or SR.straightFor == t then return t, nil end
    if not (Num(map) and Num(x) and Num(y)) then return t, nil end
    SR.stats.polls = SR.stats.polls + 1
    local player = { map = map, x = x, y = y }
    if not World(player) then return t, nil end
    local indoors = Indoors()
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
        if st.pendRoom == room then st.pendN = st.pendN + 1 else st.pendRoom, st.pendN = room, 1 end
        local now = Now()
        if hold then
            room = st.room
            st.pendRoom, st.pendN = nil, 0
        elseif expected then
            st = NewPlan(t, player, indoors, room, "room", snapped)
            follow = false
        elseif st.pendN >= SR.ROOM_POLLS and now - st.roomAt >= SR.ROOM_EVERY then
            st = NewPlan(t, player, indoors, room, "room", snapped)
            st.roomAt = now
            follow = false
        end
    else
        st.pendRoom, st.pendN = nil, 0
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
                reached = (d and d <= (p.r or 3)) or Passed(player, p, n, room, st.prev)
            end
            if reached then
                st.prev, st.i, st.off = p, st.i + 1, 0
            else
                break
            end
        end
        if st.i < #route then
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
    local p = st.route[st.i]
    if not p or p.goal then return t, nil end
    return p, { via = true, point = p, hint = SR.Hint(p), kind = p.kind, left = #st.route - st.i,
        goalYards = Left(st, player), route = st.route, index = st.i }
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
function SR.Hint(p)
    local L = ns.L
    if type(p) ~= "table" then return nil end
    local en = ns.Locale and ns.Locale.en or {}
    if p.hint and en[p.hint] ~= nil then return L[p.hint] end
    local key = "VIA_KIND_" .. (p.kind or "path"):upper()
    if en[key] ~= nil then return L[key] end
    return L.VIA_KIND_PATH
end

-- "Abbey door > Yard > Goal" for the arrow's tooltip (from the current point on).
function SR.RouteText()
    local st = SR.state
    if not st or not st.route then return nil end
    local parts = {}
    for k = st.i, #st.route do
        local p = st.route[k]
        parts[#parts + 1] = p.goal and ns.L.VIA_GOAL or SR.Hint(p)
    end
    if #parts < 2 then return nil end
    return table.concat(parts, " > ")
end

if ns.Bus and ns.Bus.On then
    ns.Bus.On("SettingsChanged", SR, function(_, key) if key == "smartArrow" then SR.Reset() end end, "ui", 70)
end
