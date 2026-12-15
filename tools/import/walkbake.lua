-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Walk baker (v0.3.1 P1, smart arrow): writes packs-src\walks\<pack id>.lua, the points the arrow leads along
-- between two steps when the straight line runs into a wall, fence, cliff or water. For every leg of every shipped
-- route (tools\walklegs.lua) it finds the walk on Shortest Path Forever's walking grid (tools\import\spfwalk.lua,
-- SPF's own decoder run from a LOCAL copy) and keeps the fewest points a player can follow staying within
-- spfwalk's corridor (12 yd) of each straight piece. Only coordinates (and a hint key) are written.
-- It reads the compiled route files (AllinOneGuide_*\Routes\*.lua), so run tools\build.ps1 first. Steps with their
-- own `via` and legs inside one building / cave are left to the connectors. v0.3.1 P2: legs in a `grid` room (a
-- city) are walked on the grid, out to a lift / portal / tram and on from its other end (the connector ids sit in
-- the walk); legs into or out of any other room are walked from its way out / to its way in; an end on the wrong
-- floor (a roof, the mountain over a city) is tried on every floor near it; a long way round tries the lifts.
-- --report <file>: the legs with no walk (tab-separated), e.g. into a scratch folder.
-- Run (from the repository folder; the SPF copy, cache and SQL dump are arguments, never stored):
--   python -I tools/import/spf-unpack.py <SPF folder> <cache folder>        (once per SPF version)
--   luajit tools/import/walkbake.lua --spf <SPF folder> [--cache <folder>] [--sql <ClassicDB.sql>] [--check]
--          [--out packs-src/walks] [pack ids ...]
--   --cache: default %LOCALAPPDATA%\AllinOneGuide\spf-cache\<SPF version>
--   --check: write nothing, fail when a walks file would change
--   WARNING: always pass --sql. Without it the bake has no creature spawn heights, and every walks file it bakes
--   comes out different: it is rewritten without any warning (--check then says "would change").
-- Without --spf (or with a missing SPF copy) it says so and stops without error: the build never needs SPF, it only
-- merges the walks files that are already there.
local args = { ... }
local toolsDir = (arg and arg[0] and arg[0]:match("^(.*)[/\\]import[/\\][^/\\]+$")) or "tools"
local repo = toolsDir .. "/.."

local opts = { packs = {} }
do
    local i = 1
    while i <= #args do
        local a = args[i]
        if a == "--spf" or a == "--cache" or a == "--sql" or a == "--out" or a == "--report" then
            opts[a:sub(3)] = args[i + 1]
            i = i + 2
        elseif a == "--check" then opts.check = true i = i + 1
        else opts.packs[#opts.packs + 1] = a opts.only = true i = i + 1 end
    end
end
opts.out = opts.out or (repo .. "/packs-src/walks")

local function Exists(path) local fh = io.open(path, "rb") if fh then fh:close() return true end return false end
if not opts.spf or not Exists(opts.spf .. "/Routing/PathGrid.lua") then
    print("walkbake: SPF copy not found (--spf <Shortest Path Forever folder>): walks not baked, nothing changed")
    os.exit(0)
end
local version = "?"
do
    local fh = io.open(opts.spf .. "/ShortestPathForever.toc", "rb")
    if fh then
        version = fh:read("*a"):match("## Version:%s*(%S+)") or "?"
        fh:close()
    end
end
local navBuild = "?"
do
    local fh = io.open(opts.spf .. "/Nav/Nav0.lua", "rb")
    if fh then
        navBuild = (fh:read(600) or ""):match("local wowf ([%d%.]+)") or "?"
        fh:close()
    end
end
opts.cache = opts.cache or ((os.getenv("LOCALAPPDATA") or ".") .. "/AllinOneGuide/spf-cache/" .. version)
do
    local fh = io.open(opts.cache .. "/stamp.txt", "rb")
    local stamp = fh and (fh:read("*l") or ""):match("^%s*(.-)%s*$")
    if fh then fh:close() end
    if stamp ~= version then
        print(("walkbake: no unpacked grid for SPF %s in %s; run first:"):format(version, opts.cache))
        print(('  python -I tools/import/spf-unpack.py "%s" "%s"'):format(opts.spf, opts.cache))
        os.exit(1)
    end
end

local Lib = assert(loadfile(toolsDir .. "/packlib.lua"))()
local WL = assert(loadfile(toolsDir .. "/walklegs.lua"))()
local SW = assert(loadfile(toolsDir .. "/import/spfwalk.lua"))()
local ns = Lib.AddonParts(repo .. "/AllinOneGuide")
local Fm = ns.Format
local folders = assert(Lib.LoadData(toolsDir .. "/data/pack-folders.lua"))

local W, err = SW.Open({ spf = opts.spf, cache = opts.cache, sql = opts.sql })
if not W then print("walkbake: " .. tostring(err)) os.exit(1) end
for _, n in ipairs(W.notes) do print("walkbake: " .. n) end
-- smart walk (2026-12-03): every leg strict like the spot rounds (a straight piece passes no wall and no house, a walk
-- goes round houses), and a walk follows a road only where the road leads the same way (spfwalk W:Choose)
W.strict, W.roads = true, true
if not W.roadCells then print("walkbake: SPF copy has no Data/RoadCells.lua: no road facts") end

-- the addon's own SmartRoute with the built connector rooms: a leg with an end inside a room (by its outline, also
-- when the step has no `room` key) is the connectors' job, like a step with its own via
local SR
local connZ = {}   -- connector id -> its height (packs-src\connectors key z)
do
    local sns = {
        Bus = { Fire = function() end, On = function() end },
        L = setmetatable({}, { __index = function(_, k) return k end }),
        Locale = { en = {} },
        Settings = { Get = function() return true end },
        Compat = { Indoors = function() return nil end, Now = function() return 0 end },
        Geo = { World = function(map, x, y)
            local wx, wy, c = W:ToWorld(map, x * 100, y * 100)
            if not wx then return nil end
            return c, wx, wy
        end },
    }
    assert(loadfile(repo .. "/AllinOneGuide/Engine/SmartRoute.lua"))("AllinOneGuide", sns)
    local conn = loadfile(repo .. "/AllinOneGuide/Routes/Connectors.lua")
    if conn then conn("AllinOneGuide", sns) end
    SR = sns.SmartRoute
    SR.Build()
    W:SetRooms(SR)   -- (smart walk) no piece through one of our own building outlines
    -- (round 17) the connectors' own heights (key z, checked but not compiled): a walk from a building's way out
    -- starts on that floor (Stormwind's Cathedral door at z 102 over the canal floor at z 60)
    local ccChunk = loadfile(toolsDir .. "/connectors.lua")
    local okCC, CC = false, nil
    if ccChunk then okCC, CC = pcall(ccChunk, "--lib", toolsDir) end
    if okCC and type(CC) == "table" and CC.LoadAll then
        for _, data in ipairs((CC.LoadAll(repo .. "/packs-src/connectors"))) do
            for _, c in ipairs(data.connectors or {}) do
                if type(c) == "table" and c.id and type(c.z) == "number" then connZ[c.id] = c.z end
            end
        end
    end
end

-- a compiled route file, run in an empty sandbox that only offers RegisterPack
local function LoadCompiled(path)
    local chunk = loadfile(path)
    if not chunk then return nil end
    local got
    setfenv(chunk, { AllinOneGuide = { RegisterPack = function(meta, routes) got = { meta = meta, routes = routes } end } })
    if not pcall(chunk) then return nil end
    return got
end

local function Num(v) return (Fm.Num(v)) end
local function Pt(p) return ("{ %d, %s, %s }"):format(p[1], Num(p[2]), Num(p[3])) end
local function Round(p) return { p[1], math.floor(p[2] * 100 + 0.5) / 100, math.floor(p[3] * 100 + 0.5) / 100 } end

local function Text(packId, entries)
    local L = {
        "-- SPDX-License-Identifier: GPL-3.0-or-later",
        "-- Copyright (C) 2026 gettic",
        "-- Walk points of pack " .. packId .. " (packs-src\\FORMAT.md section 8, `walk`): positions found on Shortest",
        "-- Path Forever's walking grid (https://github.com/cjber/shortest-path-forever, GPL-3.0-or-later, SPF " .. version,
        "-- baked from WoW Forever " .. navBuild .. ") by tools\\import\\walkbake.lua. Coordinates only. Generated: do not",
        "-- edit by hand; a step whose two spots (a, b) no longer match gets no walk until it is baked again.",
        "return {",
        ('    pack = "%s", formatVersion = 1, license = "GPL-3.0-or-later", spf = "%s", corridor = %d,'):format(packId,
            version, SW.CORRIDOR),
        "    steps = {",
    }
    for _, e in ipairs(entries) do
        local pts = {}
        for _, p in ipairs(e.points) do
            if type(p) == "string" then
                pts[#pts + 1] = ("%q"):format(p)
            elseif p[5] then
                -- a floor point: its height too (6th, for the test's restart-on-every-floor pass; not shipped)
                pts[#pts + 1] = ('{ %d, %s, %s, %s, %d%s }'):format(p[1], Num(p[2]), Num(p[3]),
                    p[4] and ("%q"):format(p[4]) or "nil", p[5], p[6] and (", %d"):format(math.floor(p[6] + 0.5)) or "")
            else
                pts[#pts + 1] = p[4] and ('{ %d, %s, %s, "%s" }'):format(p[1], Num(p[2]), Num(p[3]), p[4]) or Pt(p)
            end
        end
        -- za / zb: the heights the bake stood the two ends at (for the routing_walk_all test; the build drops them)
        local zs = (e.za and (", za = %d"):format(math.floor(e.za + 0.5)) or "")
            .. (e.zb and (", zb = %d"):format(math.floor(e.zb + 0.5)) or "")
        L[#L + 1] = ('        [%q] = { from = %q, a = %s, b = %s%s,'):format(e.id, e.from, Pt(e.a), Pt(e.b), zs)
        L[#L + 1] = "            points = { " .. table.concat(pts, ", ") .. " } },"
    end
    L[#L + 1] = "    },"
    L[#L + 1] = "}"
    return table.concat(L, "\n") .. "\n"
end

-- ------------------------------------------------------------------ v0.3.1 P2: rooms, lifts, floors
-- Room kinds: a `grid` room (a whole city) is walked on the grid inside; any other room (a building, cave, crypt)
-- keeps its hand connectors: the bake only walks the part outside it, from its way out / to its way in.
-- Lifts, portals and trams are gaps in the grid: a walk that needs one goes to it, and on from its other end; the
-- pair of connector ids sits in the walk. A leg whose walk is long (> LIFT_RATIO x straight) or missing also tries
-- every lift whose two landings lie on the way.
local GAP = { lift = true, portal = true, tram = true }
local LIFT_RATIO = 1.5
-- (2026-12-07, steady arrow phase 7: Goldshire's forge, Smith Argus at 41.71,65.54 on the smithy's outline edge -
-- the bake took him outside and baked a walk out of the door and back in; in the game the indoors flag puts you in
-- the smithy, as Stages / SR RoomHere do: the nearest indoor room within SR.SNAP_FRESH yd) a spot under a roof on
-- SPF's grid with no outline holding it: that room
local function RoomOf(p)
    local id = SR.RoomAt(p[1], p[2] / 100, p[3] / 100, nil)
    if id or not SR.NearRoom then return id end
    local wx, wy, c = W:ToWorld(p[1], p[2], p[3])
    if not wx then return nil end
    local st = W:State(c)
    local s = st and W:Snap(st, wx, wy, nil)
    if not (s and W:Roofed(st, s.k, s.n)) then return nil end
    return SR.NearRoom(p[1], p[2] / 100, p[3] / 100, SR.SNAP_FRESH or 4)
end
local function IsGrid(id) local r = id and SR.rooms[id] return r ~= nil and r.grid == true end
-- the room around a building: the city (`grid` room) on its map, else nil (outdoors)
local function OuterOf(id)
    local r = SR.rooms[id]
    local best
    for gid, g in pairs(SR.rooms) do
        if g.grid and r and g.map == r.map and (not best or gid < best) then best = gid end
    end
    return best
end
local function Linked(a, b)
    local l = SR.adj[a] or {}   -- flat { to, cost, ... } (cost false = by distance)
    for i = 1, #l, 2 do if l[i] == b then return { to = b, cost = l[i + 1] or nil } end end
    return nil
end
local function NodeStop(n)
    local c = n.src
    return { map = c.map, x = c.x, y = c.y, z = n.kind == "lift" and W:DockZ(c.map, c.x, c.y, n.id) or connZ[n.id] or nil,
        node = n }
end
local function Dist(p, q)
    local ax, ay, ca = W:ToWorld(p.map, p.x, p.y)
    local bx, by, cb = W:ToWorld(q.map, q.x, q.y)
    if not ax or not bx or ca ~= cb then return nil end
    return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
end
local function Z(r, node) return node and r.st and r.st.z[node.k][node.n + 1] or nil end

-- Walks stops[1] -> stops[2] -> ... ; gaps[i] = { u id, v id } between stops (stop i is u, stop i + 1 is v: no
-- walk between them, the ids go in instead). Returns r like W:Leg (status, points incl. ids, len, ...).
local function Chain(stops, gaps)
    local out = { status = "open", points = {}, len = 0 }
    for i = 1, #stops - 1 do
        local g = gaps[i]
        if g then
            out.points[#out.points + 1] = g[1]
            out.points[#out.points + 1] = g[2]
            out.len = out.len + (g[3] or 0)
            out.lift = true
            out.status = "walk"
        else
            local r = W:Leg(stops[i], stops[i + 1])
            if r.status == "nowalk" or (r.status == "skip" and r.why ~= "short") then
                return { status = r.status, why = r.why, yards = r.yards }
            end
            -- (a building's way out / in is not where the leg starts / ends: no height for it)
            if i == 1 and not stops[1].anchor then out.za, out.st = Z(r, r.a), r.st end
            if i == #stops - 1 then
                out.gap = r.gap
                if not stops[i + 1].anchor then out.zb = Z(r, r.b) end
            end
            out.retry = out.retry or r.retry
            out.stacked = out.stacked or r.stacked
            out.len = out.len + (r.len or r.yards or 0)
            if r.status == "walk" then
                for _, p in ipairs(r.points) do out.points[#out.points + 1] = p end
                out.status = "walk"
            end
        end
        -- a hand room's way out / in is a plain point of the walk (the arrow gets there by the connectors)
        local s = stops[i + 1]
        if s.anchor and i + 1 == #stops then
            out.points[#out.points + 1] = { s.map, s.x, s.y }
            out.status = "walk"
        end
    end
    if stops[1].anchor then
        table.insert(out.points, 1, { stops[1].map, stops[1].x, stops[1].y })
        out.status = "walk"
    end
    return out
end

-- Lift pairs (both ways) on the continent of p.
local lifts
local function Lifts()
    if lifts then return lifts end
    lifts = {}
    local ids = {}
    for id, n in pairs(SR.nodes) do if n.kind == "lift" then ids[#ids + 1] = id end end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local l = SR.adj[id] or {}
        for i = 1, #l, 2 do
            local v = SR.nodes[l[i]]
            if v and v.kind == "lift" then lifts[#lifts + 1] = { u = SR.nodes[id], v = v, cost = l[i + 1] or 0 } end
        end
    end
    return lifts
end

-- One leg -> r (status "open" / "walk" / "nowalk" / "skip", points, room, lift, ...), or nil = the connectors' job
-- (both ends inside the same building / cave).
local BakeOne
-- the same leg comes back in every class / race variant of a route: bake it once
local memo = {}
local function BakeLeg(leg, from, to)
    local ra = from.room or RoomOf(leg.a)
    local rb = to.room or RoomOf(leg.b)
    local k = table.concat({ leg.a[1], leg.a[2], leg.a[3], tostring(from.type), tostring(from.npc), leg.b[1], leg.b[2],
        leg.b[3], tostring(to.type), tostring(to.npc), tostring(ra), tostring(rb) }, "|")
    if memo[k] == nil then memo[k] = BakeOne(leg, from, to, ra, rb) or false end
    return memo[k] or nil
end
function BakeOne(leg, from, to, ra, rb)
    local handA, handB = ra ~= nil and not IsGrid(ra), rb ~= nil and not IsGrid(rb)
    if handA and ra == rb then return nil end
    -- a hand-made outdoor area (the Deathknell hill with its fence gaps and chapel) is all the connectors' job
    if (handA and not SR.rooms[ra].indoor) or (handB and not SR.rooms[rb].indoor) then return nil end
    local A = { map = leg.a[1], x = leg.a[2], y = leg.a[3], type = from.type, npc = from.npc }
    local B = { map = leg.b[1], x = leg.b[2], y = leg.b[3], type = to.type, npc = to.npc }
    local function Spot01(s) return { map = s.map, x = s.x / 100, y = s.y / 100 } end
    -- a building's way out (to the room around it: a city, or outdoors) and the next building's way in, by the
    -- connectors (the arrow does the same at run time); the walk runs between them
    local startStop, endStop, fromR, toR = A, B, ra, rb
    if handA then
        fromR = OuterOf(ra)
        local ids = SR.Dijkstra(Spot01(A), Spot01(B), ra, fromR)
        -- the way out: the first point outside the building (its door's outer side)
        local k = 1
        while ids and ids[k] and SR.nodes[ids[k]].inside == ra do k = k + 1 end
        if not (ids and ids[k]) then return { status = "nowalk", why = "no way out of " .. ra, room = ra } end
        startStop = NodeStop(SR.nodes[ids[k]])
        startStop.anchor = true
    end
    if handB then
        toR = OuterOf(rb)
        local ids = SR.Dijkstra(Spot01(startStop), Spot01(B), toR, rb)
        -- the way in: the last point before the first one inside the building (its door's outer side)
        local k = 1
        while ids and ids[k] and SR.nodes[ids[k]].inside ~= rb do k = k + 1 end
        if not (ids and ids[1]) then return { status = "nowalk", why = "no way into " .. rb, room = rb } end
        endStop = NodeStop(SR.nodes[ids[math.max(1, k - 1)]])
        endStop.anchor = true
    end
    -- a way out / in that opens into another hand-made room (a chapel on a fenced hill): left to the connectors
    local function Open(s)
        local id = RoomOf({ s.map, s.x, s.y })
        return id == nil or IsGrid(id)
    end
    if (handA and not Open(startStop)) or (handB and not Open(endStop)) then return nil end
    local stops, gaps = { startStop }, {}
    if fromR ~= toR then
        local route = SR.Plan({ map = endStop.map, x = endStop.x / 100, y = endStop.y / 100, room = toR },
            startStop.map, startStop.x / 100, startStop.y / 100, nil, fromR) or {}
        local first, last = 1, #route - 1
        local k = first
        while k < last do
            local p, q = route[k], route[k + 1]
            local e = p.id and q.id and Linked(p.id, q.id)
            if e and GAP[SR.nodes[p.id].kind] and GAP[SR.nodes[q.id].kind] then
                stops[#stops + 1] = NodeStop(SR.nodes[p.id])
                gaps[#stops] = { p.id, q.id, e.cost }
                stops[#stops + 1] = NodeStop(SR.nodes[q.id])
                k = k + 2
            else
                k = k + 1
            end
        end
    end
    stops[#stops + 1] = endStop
    local r = Chain(stops, gaps)
    r.room = ra or rb
    -- a long way round or none: is a lift on the way shorter?
    if not ra and not rb then
        local yards = Dist(A, B)
        local direct = (r.status == "walk" or r.status == "open") and r.len or nil
        if yards and yards >= SW.MIN_YARDS and yards <= SW.RETRY_YARDS and (not direct or direct > yards * LIFT_RATIO) then
            local best, bestLen = nil, direct
            for _, l in ipairs(Lifts()) do
                local su, sv = NodeStop(l.u), NodeStop(l.v)
                local du, dv = Dist(A, su), Dist(sv, B)
                if du and dv and du + dv + l.cost < (bestLen or yards * 4) then
                    local c = Chain({ A, su, sv, B }, { [2] = { l.u.id, l.v.id, l.cost } })
                    if (c.status == "walk" or c.status == "open") and (not bestLen or c.len < bestLen) then
                        best, bestLen = c, c.len
                    end
                end
            end
            if best then best.status = "walk" r = best end
        end
    end
    return r
end

local BEAT = package.loaded["os-beat"]   -- (routing J) nil on the PC
local MAX_POINTS = 120                   -- (routing J) routing_walk_all's limit
local want = {}
for _, id in ipairs(opts.packs) do want[id] = true end
local total = { legs = 0, open = 0, walk = 0, nowalk = 0, skip = 0, points = 0, offEnd = 0, rooms = 0, floor = 0,
    roomWalks = 0, lifts = 0, stacked = 0 }
local noWalk = {}
local changed, files = 0, 0
local t0 = os.clock()
for _, fd in ipairs(folders) do
    for _, f in ipairs(Lib.ListDir(repo .. "/" .. fd.folder .. "/Routes", "lua")) do
        local got = LoadCompiled(repo .. "/" .. fd.folder .. "/Routes/" .. f)
        local id = got and got.meta and got.meta.id
        if id and not id:match("^demo%-") and (not opts.only or want[id]) then
            local entries, seen = {}, {}
            for _, route in ipairs(got.routes) do
                local steps = {}
                for _, row in ipairs(route.rows or {}) do
                    local s = Fm.DecodeRow(row)
                    if s then steps[#steps + 1] = s end
                end
                for _, leg in ipairs(WL.Legs(steps, false)) do
                    local from, to = steps[leg.from], steps[leg.to]
                    total.legs = total.legs + 1
                    -- (routing J) run on the test server: each leg tells its stuck check we are still working
                    if BEAT and BEAT.Walk then BEAT.Walk(id .. " " .. tostring(to.id)) end
                    local lt = os.clock()
                    local r = to.via == nil and BakeLeg(leg, from, to) or nil
                    if os.clock() - lt > 10 then
                        io.stderr:write(("walkbake: slow leg %s %s: %.0f s\n"):format(id, tostring(to.id), os.clock() - lt))
                    end
                    if not r then
                        total.rooms = total.rooms + 1
                    else
                        total[r.status] = total[r.status] + 1
                        if r.retry then total.floor = total.floor + 1 end
                        if r.status == "nowalk" then
                            noWalk[#noWalk + 1] = ("%s\t%s\tfrom %s\t%s\t%s"):format(id, tostring(to.id), tostring(from.id),
                                tostring(r.why), r.room or "-")
                        end
                        if r.status == "walk" and not seen[to.id] then
                            seen[to.id] = true
                            if r.room then total.roomWalks = total.roomWalks + 1 end
                            if r.lift then total.lifts = total.lifts + 1 end
                            if r.stacked then total.stacked = total.stacked + 1 end
                            -- hints only where they change (the arrow carries the last one on; it starts as "go around")
                            local last = "VIA_WALK_AROUND"
                            local pts = {}
                            for _, p in ipairs(r.points) do
                                if type(p) == "string" then
                                    pts[#pts + 1] = p
                                else
                                    local h = p[4]
                                    pts[#pts + 1] = { p[1], p[2], p[3], h ~= last and h or nil, p[5], p[5] and p.z or nil }
                                    if h then last = h end
                                end
                            end
                            -- (routing J) a walk longer than the arrow's test follows (routing_walk_all: 120 points, e.g.
                            -- Orgrimmar -> Moonglade on foot) is no walk: the live walk / travel leads there
                            if #pts > MAX_POINTS then
                                total.nowalk = total.nowalk + 1
                                noWalk[#noWalk + 1] = table.concat({ id, tostring(to.id), tostring(from.id), "over " .. MAX_POINTS .. " points", "" }, "\t")
                            else
                                entries[#entries + 1] = { id = to.id, from = from.id, a = Round(leg.a), b = Round(leg.b), points = pts,
                                    za = r.za, zb = r.zb }
                                total.points = total.points + #pts
                                if (r.gap or 0) > SW.CLIMB then total.offEnd = total.offEnd + 1 end
                            end
                        end
                    end
                end
            end
            files = files + 1
            local text = Text(id, entries)
            local path = opts.out .. "/" .. id .. ".lua"
            local old = Lib.ReadFile(path)
            if old ~= text then
                changed = changed + 1
                if opts.check then
                    print("walkbake --check: " .. id .. " would change")
                else
                    local fh = io.open(path, "wb")
                    if not fh then
                        os.execute('mkdir "' .. opts.out:gsub("/", "\\") .. '" 2>nul')
                        fh = assert(io.open(path, "wb"))
                    end
                    fh:write(text)
                    fh:close()
                end
            end
        end
    end
end
print(("walkbake: SPF %s, %d packs, %d legs: %d straight, %d walks (%d points; %d at a room, %d by lift / portal, %d over themselves, %d only on another floor), %d no walk, %d skipped, %d inside one building / own via; %d ends off their floor by > %d yd; %d file(s) %s; %.0f s")
    :format(version, files, total.legs, total.open, total.walk, total.points, total.roomWalks, total.lifts,
        total.stacked, total.floor, total.nowalk, total.skip, total.rooms, total.offEnd, SW.CLIMB, changed,
        opts.check and "out of date" or "written", os.clock() - t0))
print(("walkbake: %d piece(s) cut shorter so every spot of a piece reaches its end (foot-safe, P5)"):format(W.footRejects or 0))
if opts.report then
    local fh = io.open(opts.report, "wb")
    if fh then
        table.sort(noWalk)
        fh:write("pack\tstep\tfrom\twhy\troom\n", table.concat(noWalk, "\n"), "\n")
        fh:close()
    end
end
if opts.check and changed > 0 then os.exit(1) end
