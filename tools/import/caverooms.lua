-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Cave / hall rooms (routing, night 2026-12-11, arrow fix job F1 + F5): writes packs-src\connectors\caves-auto.lua,
-- an indoor room with its ways out for every cave or hall at or near a shipped step that is in none of our rooms, so
-- the arrow's general room rules work there (a goal inside is walked to on the cave's floor, not on the hill over it;
-- you are led in by its mouth; the step gets its `room`). Found on Shortest Path Forever's walking grid (GPL-3.0-or-
-- later, read with its own decoder from a LOCAL copy, tools\import\spfwalk.lua) - nothing hand-made, nothing copied:
--   * every shipped step's spot and 8 spots 10 yd round it (the step's NPC / object under that roof);
--   * a roofed surface there (SPF's ceiling data: a structure over it) in none of our indoor / city rooms;
--   * all roofed dry surfaces joined to it by SPF's steps (at most REGION_MAX; at least REGION_MIN) = the cave / hall;
--   * its outline = the outer edge of its grid cells; its ways out = steps from it onto open dry walkable land,
--     joined when within MOUTH_JOIN yd (one connector pair each: inside point on the last roofed cell, outside point
--     on the first open one); kind "cave" when most of it lies under another walkable surface (a hill), else "door".
-- Regions with no way out, too many (MOUTH_MAX: an open-sided shelter, not a room) or that touch one of our rooms are
-- left out. Same SPF version + same routes + same connectors = same bytes.
-- Run (from the repository folder, after tools\build.ps1):
--   luajit tools/import/caverooms.lua --spf <SPF folder> [--cache <folder>] [--out packs-src/connectors/caves-auto.lua]
--          [--check] [--report <file>]
local args = { ... }
local toolsDir = (arg and arg[0] and arg[0]:match("^(.*)[/\\]import[/\\][^/\\]+$")) or "tools"
local repo = toolsDir .. "/.."

local opts = {}
do
    local i = 1
    while i <= #args do
        local a = args[i]
        if a == "--spf" or a == "--cache" or a == "--out" or a == "--report" then opts[a:sub(3)] = args[i + 1] i = i + 2
        elseif a == "--check" then opts.check = true i = i + 1
        else error("caverooms: unknown argument " .. tostring(a)) end
    end
end
opts.out = opts.out or (repo .. "/packs-src/connectors/caves-auto.lua")
local AREA = "caves-auto"

local function Exists(path) local fh = io.open(path, "rb") if fh then fh:close() return true end return false end
if not opts.spf or not Exists(opts.spf .. "/Routing/PathGrid.lua") then
    print("caverooms: SPF copy not found (--spf <Shortest Path Forever folder>): nothing changed")
    os.exit(0)
end
local version = "?"
do
    local fh = io.open(opts.spf .. "/ShortestPathForever.toc", "rb")
    if fh then version = fh:read("*a"):match("## Version:%s*(%S+)") or "?" fh:close() end
end
opts.cache = opts.cache or ((os.getenv("LOCALAPPDATA") or ".") .. "/AllinOneGuide/spf-cache/" .. version)

local REGION_MIN, REGION_MAX = 20, 6000
local MOUTH_JOIN, MOUTH_MAX = 24, 6
local PROBE_R = { 10 }
local CAVE_SHARE, CAVE_DZ = 0.3, 6

local Lib = assert(loadfile(toolsDir .. "/packlib.lua"))()
local SW = assert(loadfile(toolsDir .. "/import/spfwalk.lua"))()
local CC = assert(loadfile(toolsDir .. "/connectors.lua"))("--lib", toolsDir)
local ns = Lib.AddonParts(repo .. "/AllinOneGuide")
local Fm = ns.Format
local folders = assert(Lib.LoadData(toolsDir .. "/data/pack-folders.lua"))
local W, err = SW.Open({ spf = opts.spf, cache = opts.cache })
if not W then print("caverooms: " .. tostring(err)) os.exit(1) end
W.noBuried = true
local floor, sqrt, abs = math.floor, math.sqrt, math.abs

-- our own rooms (every connector file but this one): indoor / city rooms by map
local roomsByMap = {}
do
    local list = CC.LoadAll(repo .. "/packs-src/connectors")
    for _, data in ipairs(list) do
        if data.area ~= AREA then
            for _, r in ipairs(data.rooms or {}) do
                if r.indoor or r.grid then
                    local l = roomsByMap[r.map] or {}
                    roomsByMap[r.map] = l
                    l[#l + 1] = r
                end
            end
        end
    end
end
local function InPoly(poly, x, y)
    local inside, j = false, #poly
    for i = 1, #poly do
        local xi, yi, xj, yj = poly[i][1], poly[i][2], poly[j][1], poly[j][2]
        if (yi > y) ~= (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi then inside = not inside end
        j = i
    end
    return inside
end
local function OurRoom(map, mx, my)
    for _, r in ipairs(roomsByMap[map] or {}) do
        if InPoly(r.poly, mx, my) then return r.id end
    end
    return nil
end

-- the shipped steps' spots (compiled route files: run tools\build.ps1 first), sorted for stable output
local spots, seenSpot = {}, {}
local function LoadCompiled(path)
    local chunk = loadfile(path)
    if not chunk then return nil end
    local got
    setfenv(chunk, { AllinOneGuide = { RegisterPack = function(meta, routes) got = { meta = meta, routes = routes } end } })
    if not pcall(chunk) then return nil end
    return got
end
-- (hunt path points by map, percent: a cave / hall a hunt path runs into is left out - a hunt path stays in its
-- step's own room, pathcheck)
local pathPts = {}
for _, fd in ipairs(folders) do
    for _, f in ipairs(Lib.ListDir(repo .. "/" .. fd.folder .. "/Routes", "lua")) do
        local got = LoadCompiled(repo .. "/" .. fd.folder .. "/Routes/" .. f)
        local paths = got and got.meta and Lib.LoadPaths(got.meta.id)
        for _, route in ipairs(got and got.routes or {}) do
            for _, row in ipairs(route.rows or {}) do
                local s = Fm.DecodeRow(row)
                local pe = s and paths and paths.steps and paths.steps[s.id]
                if pe and type(pe.points) == "table" and type(s.map) == "number" then
                    local l = pathPts[s.map] or {}
                    pathPts[s.map] = l
                    for _, p in ipairs(pe.points) do
                        if type(p) == "table" and type(p[1]) == "number" then l[#l + 1] = { p[1], p[2] } end
                    end
                end
                if s and type(s.map) == "number" and type(s.x) == "number" and type(s.y) == "number" then
                    local key = ("%d:%.4f:%.4f"):format(s.map, s.x, s.y)
                    if not seenSpot[key] then
                        seenSpot[key] = true
                        spots[#spots + 1] = { map = s.map, x = s.x * 100, y = s.y * 100, key = key }
                    end
                end
            end
        end
    end
end
table.sort(spots, function(a, b) return a.key < b.key end)

local function K(k, n) return k * 100000 + n end
local buf = {}
local function Usable(st, k, n)
    return not W:Wet(st, k, n) and W:Mainland(st, k, n) and not W:Buried(st, k, n)
end
local function Open(st, k, n) return not W:Roofed(st, k, n) and Usable(st, k, n) end

-- a cave / hall from roofed node (k, n): its nodes (key -> { k, n }), in a stable order, or nil when too big
local function Region(st, k, n)
    local seen, list = { [K(k, n)] = true }, { { k, n } }
    local qi = 1
    while list[qi] do
        local v = list[qi] qi = qi + 1
        for i = 1, W:Steps(st, v[1], v[2], buf) do
            local s = buf[i]
            local id = K(s[1], s[2])
            if not seen[id] then
                seen[id] = true
                if W:Roofed(st, s[1], s[2]) and not W:Wet(st, s[1], s[2]) then
                    list[#list + 1] = { s[1], s[2] }
                    if #list > REGION_MAX then return nil, seen end
                end
            end
        end
    end
    return list, seen
end

-- outer outline of a set of grid cells ({ [gx * 1e6 + gy] = true }) as corner points (grid units), counter-clockwise
local function Outline(cells)
    local C = {}
    for c in pairs(cells) do C[c] = true end
    local function Has(x, y) return C[x * 1000000 + y] == true end
    -- (diagonal pinches filled so the outline never touches itself at one corner)
    local again = true
    while again do
        again = false
        local add = {}
        for c in pairs(C) do
            local x, y = floor(c / 1000000), c % 1000000
            for _, d in ipairs({ { 1, 1 }, { 1, -1 } }) do
                local nx, ny = x + d[1], y + d[2]
                if Has(nx, ny) and not Has(nx, y) and not Has(x, ny) then add[#add + 1] = nx * 1000000 + y end
            end
        end
        for _, c in ipairs(add) do if not C[c] then C[c] = true again = true end end
    end
    -- boundary edges (corner -> corner), the cell on the left
    local out = {}
    local function E(ax, ay, bx, by)
        local a = ax * 1000000 + ay
        out[a] = out[a] or {}
        local l = out[a]
        l[#l + 1] = { bx, by }
    end
    local keys = {}
    for c in pairs(C) do keys[#keys + 1] = c end
    table.sort(keys)
    for _, c in ipairs(keys) do
        local x, y = floor(c / 1000000), c % 1000000
        if not Has(x, y - 1) then E(x, y, x + 1, y) end
        if not Has(x + 1, y) then E(x + 1, y, x + 1, y + 1) end
        if not Has(x, y + 1) then E(x + 1, y + 1, x, y + 1) end
        if not Has(x - 1, y) then E(x, y + 1, x, y) end
    end
    -- loops; the one with the largest area is the outer edge
    local best, bestA
    local starts = {}
    for a in pairs(out) do starts[#starts + 1] = a end
    table.sort(starts)
    for _, a0 in ipairs(starts) do
        while out[a0] and out[a0][1] do
            local loop = {}
            local a = a0
            local guard = 0
            repeat
                local l = out[a]
                if not (l and l[1]) then break end
                local b = table.remove(l, 1)
                loop[#loop + 1] = { floor(a / 1000000), a % 1000000 }
                a = b[1] * 1000000 + b[2]
                guard = guard + 1
            until a == a0 or guard > 200000
            if a == a0 and #loop >= 4 then
                local area = 0
                for i = 1, #loop do
                    local p, q = loop[i], loop[i % #loop + 1]
                    area = area + p[1] * q[2] - q[1] * p[2]
                end
                if not bestA or abs(area) > bestA then best, bestA = loop, abs(area) end
            end
        end
    end
    if not best then return nil end
    -- straight runs: only the corners kept
    local pts = {}
    local n = #best
    for i = 1, n do
        local p, a, b = best[i], best[(i - 2) % n + 1], best[i % n + 1]
        if not ((a[1] == p[1] and p[1] == b[1]) or (a[2] == p[2] and p[2] == b[2])) then pts[#pts + 1] = p end
    end
    return pts
end

-- fewer corners (Douglas-Peucker on the closed outline, tolerance in grid units); the outline as it was when that
-- would cross itself
local function Cross(a, b, c, d)
    local function O(p, q, r) return (q[1] - p[1]) * (r[2] - p[2]) - (q[2] - p[2]) * (r[1] - p[1]) end
    local d1, d2, d3, d4 = O(c, d, a), O(c, d, b), O(a, b, c), O(a, b, d)
    return ((d1 > 0 and d2 < 0) or (d1 < 0 and d2 > 0)) and ((d3 > 0 and d4 < 0) or (d3 < 0 and d4 > 0))
end
local function SelfCrossing(poly)
    local n = #poly
    for i = 1, n do
        for j = i + 1, n do
            if j ~= i + 1 and not (i == 1 and j == n) and Cross(poly[i], poly[i % n + 1], poly[j], poly[j % n + 1]) then return true end
        end
    end
    return false
end
local function Simplify(pts, tol)
    if #pts <= 8 then return pts end
    local function DP(list, i, j, keep)
        local a, b = list[i], list[j]
        local dx, dy = b[1] - a[1], b[2] - a[2]
        local len = sqrt(dx * dx + dy * dy)
        local far, fd = nil, tol
        for k = i + 1, j - 1 do
            local p = list[k]
            local d
            if len == 0 then d = sqrt((p[1] - a[1]) ^ 2 + (p[2] - a[2]) ^ 2)
            else d = abs(dx * (a[2] - p[2]) - dy * (a[1] - p[1])) / len end
            if d > fd then far, fd = k, d end
        end
        if far then
            keep[far] = true
            DP(list, i, far, keep)
            DP(list, far, j, keep)
        end
    end
    -- split at the point farthest from the first one
    local n = #pts
    local m, md = 1, -1
    for k = 2, n do
        local d = (pts[k][1] - pts[1][1]) ^ 2 + (pts[k][2] - pts[1][2]) ^ 2
        if d > md then m, md = k, d end
    end
    local ring = {}
    for k = 1, n do ring[k] = pts[k] end
    ring[n + 1] = pts[1]
    local keep = { [1] = true, [m] = true, [n + 1] = true }
    DP(ring, 1, m, keep)
    DP(ring, m, n + 1, keep)
    local out = {}
    for k = 1, n do if keep[k] then out[#out + 1] = pts[k] end end
    if #out < 3 or SelfCrossing(out) then return pts end
    return out
end

local function R3(v) return floor(v * 100 + 0.5) / 100 end
local rooms, conns, report = {}, {}, {}
local taken = {}            -- node key -> true: in a region already looked at
local stat = { spots = #spots, probes = 0, regions = 0, small = 0, big = 0, ours = 0, noMouth = 0, many = 0, edge = 0,
    kept = 0, caves = 0, halls = 0, hunt = 0 }
local ids = {}
local autoCells = {}        -- "map:cell" -> room id: cells of the caves / halls kept here (other floors join none)
-- (2026-12-11) an outline round one of our rooms (its corners inside it) is that room too
local function OverOurs(map, poly)
    for _, r in ipairs(roomsByMap[map] or {}) do
        for _, q in ipairs(r.poly or {}) do
            if InPoly(poly, q[1], q[2]) then return r.id end
        end
    end
    return nil
end
local DIRS = {}
for a = 0, 7 do DIRS[#DIRS + 1] = { math.cos(a * math.pi / 4), math.sin(a * math.pi / 4) } end

for _, sp in ipairs(spots) do
    local wx, wy, cont = W:ToWorld(sp.map, sp.x, sp.y)
    if wx then
        local st = W:State(cont)
        local probes = { { wx, wy } }
        for _, r in ipairs(PROBE_R) do for _, d in ipairs(DIRS) do probes[#probes + 1] = { wx + d[1] * r, wy + d[2] * r } end end
        for _, p in ipairs(probes) do
            stat.probes = stat.probes + 1
            local k, lc = W.PG.locate(st, p[1], p[2])
            for _, n in ipairs(k and W:CellNodes(st, k, lc) or {}) do
                local id = cont * 1e10 + K(k, n)
                if not taken[id] and W:Roofed(st, k, n) and Usable(st, k, n) then
                    local list, seen = Region(st, k, n)
                    for key in pairs(seen) do taken[cont * 1e10 + key] = true end
                    stat.regions = stat.regions + 1
                    if not list then stat.big = stat.big + 1
                    elseif #list < REGION_MIN then stat.small = stat.small + 1
                    else
                        local inR = {}
                        for _, v in ipairs(list) do inR[K(v[1], v[2])] = true end
                        -- cells, our rooms, the land over it
                        local cells, ours, edge, under, ncell = {}, nil, false, 0, 0
                        for _, v in ipairs(list) do
                            local gx, gy = W:Global(st, v[1], v[2])
                            local c = gx * 1000000 + gy
                            if not cells[c] then
                                cells[c] = true
                                ncell = ncell + 1
                                local cx, cy = W:NodeWorld(st, v[1], v[2])
                                local mx, my = W:ToMap(sp.map, cx, cy)
                                if mx < 0.5 or mx > 99.5 or my < 0.5 or my > 99.5 then edge = true end
                                ours = ours or OurRoom(sp.map, mx, my)
                                -- (a floor over / under a cave or hall kept already: one room for the place)
                                ours = ours or autoCells[sp.map .. ":" .. c]
                                -- (a walkable surface CAVE_DZ+ yd over it in its cell: under a hill / rock)
                                local z = st.z[v[1]][v[2] + 1]
                                local kk, ll = W.PG.locate(st, cx, cy)
                                for _, o in ipairs(kk and W:CellNodes(st, kk, ll) or {}) do
                                    if st.z[kk][o + 1] > z + CAVE_DZ and not inR[K(kk, o)] then under = under + 1 break end
                                end
                            end
                        end
                        if ours then stat.ours = stat.ours + 1
                        elseif edge then stat.edge = stat.edge + 1
                        else
                            -- ways out: steps onto open dry land (inside node, outside node), joined by place
                            local mouths = {}
                            for _, v in ipairs(list) do
                                for i = 1, W:Steps(st, v[1], v[2], buf) do
                                    local s = buf[i]
                                    if not inR[K(s[1], s[2])] and Open(st, s[1], s[2]) then
                                        local ax, ay = W:NodeWorld(st, v[1], v[2])
                                        local bx, by = W:NodeWorld(st, s[1], s[2])
                                        local joined = false
                                        for _, m in ipairs(mouths) do
                                            if sqrt((m.ax - ax) ^ 2 + (m.ay - ay) ^ 2) <= MOUTH_JOIN then
                                                m.n = m.n + 1
                                                m.sx, m.sy = m.sx + ax, m.sy + ay
                                                m.list[#m.list + 1] = { ax, ay, bx, by, st.z[v[1]][v[2] + 1], st.z[s[1]][s[2] + 1] }
                                                joined = true
                                                break
                                            end
                                        end
                                        if not joined then
                                            mouths[#mouths + 1] = { ax = ax, ay = ay, n = 1, sx = ax, sy = ay,
                                                list = { { ax, ay, bx, by, st.z[v[1]][v[2] + 1], st.z[s[1]][s[2] + 1] } } }
                                        end
                                    end
                                end
                            end
                            if #mouths == 0 then stat.noMouth = stat.noMouth + 1
                            elseif #mouths > MOUTH_MAX then stat.many = stat.many + 1
                            else
                                local pts = Outline(cells)
                                if pts then
                                    pts = Simplify(pts, 1.0)
                                    local poly = {}
                                    local okPoly = true
                                    for i, q in ipairs(pts) do
                                        local cwx, cwy = st.x0 + q[1] * st.cs, st.y0 + q[2] * st.cs
                                        local mx, my = W:ToMap(sp.map, cwx, cwy)
                                        if not (mx >= 0 and mx <= 100 and my >= 0 and my <= 100) then okPoly = false end
                                        poly[i] = { R3(mx), R3(my) }
                                    end
                                    local hunt = false
                                    for _, hp in ipairs(okPoly and pathPts[sp.map] or {}) do
                                        if InPoly(poly, hp[1], hp[2]) then hunt = true break end
                                    end
                                    if hunt then stat.hunt = stat.hunt + 1 end
                                    local over = okPoly and not hunt and OverOurs(sp.map, poly)
                                    if over then stat.ours = stat.ours + 1 end
                                    if okPoly and not hunt and not over and #poly >= 3 and not SelfCrossing(poly) then
                                        -- name: map + the middle of its cells (map %, one decimal); a clash gets a letter
                                        local sx, sy, cn = 0, 0, 0
                                        for _, v in ipairs(list) do
                                            local cx, cy = W:NodeWorld(st, v[1], v[2])
                                            sx, sy, cn = sx + cx, sy + cy, cn + 1
                                        end
                                        local mx, my = W:ToMap(sp.map, sx / cn, sy / cn)
                                        local rid = ("ac-%d-%d-%d"):format(sp.map, floor(mx * 10 + 0.5), floor(my * 10 + 0.5))
                                        local base, sfx = rid, 0
                                        while ids[rid] do sfx = sfx + 1 rid = base .. "-" .. string.char(96 + sfx) end
                                        ids[rid] = true
                                        for c in pairs(cells) do autoCells[sp.map .. ":" .. c] = rid end
                                        local cave = under >= CAVE_SHARE * ncell
                                        if cave then stat.caves = stat.caves + 1 else stat.halls = stat.halls + 1 end
                                        rooms[#rooms + 1] = { id = rid, map = sp.map, poly = poly, n = #list, cave = cave }
                                        for mi, m in ipairs(mouths) do
                                            -- the step of this mouth nearest its middle
                                            local cx, cy = m.sx / m.n, m.sy / m.n
                                            local best, bd
                                            for _, q in ipairs(m.list) do
                                                local d = (q[1] - cx) ^ 2 + (q[2] - cy) ^ 2
                                                if not bd or d < bd then best, bd = q, d end
                                            end
                                            local ix, iy = W:ToMap(sp.map, best[1], best[2])
                                            local ox, oy = W:ToMap(sp.map, best[3], best[4])
                                            conns[#conns + 1] = { id = ("%s-m%d-in"):format(rid, mi), map = sp.map, x = R3(ix), y = R3(iy),
                                                kind = cave and "cave" or "door", inside = rid, link = ("%s-m%d-out"):format(rid, mi), z = best[5] }
                                            conns[#conns + 1] = { id = ("%s-m%d-out"):format(rid, mi), map = sp.map, x = R3(ox), y = R3(oy),
                                                kind = cave and "cave" or "door", link = ("%s-m%d-in"):format(rid, mi), z = best[6] }
                                        end
                                        stat.kept = stat.kept + 1
                                        report[#report + 1] = ("%s\t%d nodes\t%d mouths\t%s\tnear %s"):format(rid, #list, #mouths,
                                            cave and "cave" or "hall", sp.key)
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

-- the file
local L = {
    "-- SPDX-License-Identifier: GPL-3.0-or-later",
    "-- Copyright (C) 2026 gettic",
    "-- GENERATED by tools/import/caverooms.lua (do not edit by hand; run it again): caves and halls at or near shipped",
    "-- steps that are in none of our other rooms, found on Shortest Path Forever's walking grid (GPL-3.0-or-later, its",
    ("-- own decoder, SPF %s): the roofed floor's outline and its ways out onto open land. See the tool's header."):format(version),
    "return {",
    ('    area = "%s", formatVersion = 1, license = "GPL-3.0-or-later",'):format(AREA),
    "    connectors = {",
}
local function N(v) return (Fm.Num(v)) end
for _, c in ipairs(conns) do
    L[#L + 1] = ('        { id = "%s", map = %d, x = %s, y = %s, kind = "%s",%s link = { "%s" }, z = %s, src = "spf", confirmed = false },')
        :format(c.id, c.map, N(c.x), N(c.y), c.kind, c.inside and (' inside = "%s",'):format(c.inside) or "", c.link,
            N(floor(c.z * 10 + 0.5) / 10))
end
L[#L + 1] = "    },"
L[#L + 1] = "    rooms = {"
for _, r in ipairs(rooms) do
    local p = {}
    for _, q in ipairs(r.poly) do p[#p + 1] = ("{ %s, %s }"):format(N(q[1]), N(q[2])) end
    L[#L + 1] = ('        { id = "%s", map = %d, indoor = true, poly = { %s }, src = "spf", confirmed = false },')
        :format(r.id, r.map, table.concat(p, ", "))
end
L[#L + 1] = "    },"
L[#L + 1] = "}"
local text = table.concat(L, "\n") .. "\n"

print(("caverooms: %d spots, %d probes, %d roofed regions: %d kept (%d caves, %d halls), %d small, %d too big, %d in our rooms, %d at a map edge, %d with no way out, %d with over %d ways out, %d with a hunt path in it")
    :format(stat.spots, stat.probes, stat.regions, stat.kept, stat.caves, stat.halls, stat.small, stat.big, stat.ours,
        stat.edge, stat.noMouth, stat.many, MOUTH_MAX, stat.hunt))
if opts.report then
    local fh = assert(io.open(opts.report, "wb"))
    fh:write(table.concat(report, "\n"), "\n")
    fh:close()
end
local old = Lib.ReadFile(opts.out)
if opts.check then
    if old ~= text then print("caverooms: " .. opts.out .. " is out of date") os.exit(1) end
    print("caverooms: up to date")
    os.exit(0)
end
if old ~= text then
    local fh = assert(io.open(opts.out, "wb"))
    fh:write(text)
    fh:close()
    print("caverooms: wrote " .. opts.out .. " (" .. #text .. " bytes)")
else
    print("caverooms: no change")
end
