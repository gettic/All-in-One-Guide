-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Live walking map (smart walk live, 2026-12-04): flattens Shortest Path Forever's walking grid (a LOCAL copy, read
-- through tools\import\spfwalk.lua; SPF is GPL-3.0-or-later by Cillian Berragan, credited) into a walking map of each
-- continent for the addon's live router (Engine\LiveWalk.lua), written as AllinOneGuide_WalkMap\WalkMap<c>.lua.
-- Per cell (SPF's own cells, 8.33 yd) up to 4 surfaces (layer 0 = dry, open air, most steps; then a road under a
-- bridge, a cave under a hill, a city's lower ring), each with its kind (ground / road / water / roofed) and the steps
-- out of it onto the 8 next cells' surfaces (one-way ones too: a drop off a ledge). Roofed = SPF's ceiling data says
-- a building is over it; road = SPF Data\RoadCells.lua cover (never RoadEdges / RoadNodeCoverage). Walkable pieces
-- smaller than WM.ISLAND nodes (roof tops, ledges) are left out.
-- Encoding (FORMAT.md section 11): per SPF cluster (64 x 64 cells, x-major) layer 0 as a palette + run-length string
-- in a printable 88-letter alphabet (or one number when the whole cluster is one value), and the cells with more
-- (WM.Record) in a second string.
-- Use (luajit): luajit tools\import\walkmap.lua <SPF folder> <cache folder> <out folder> [--maps 0,1] [--box map,x0,y0,x1,y1]
local ffi = require("ffi")
local floor, max, abs = math.floor, math.max, math.abs

local WM = {}
-- kinds:
WM.BLOCKED, WM.GROUND, WM.ROAD, WM.WATER, WM.ROOF = 0, 1, 2, 3, 4
-- the 8 ways, d = 1..8
WM.D8 = { { 1, 0 }, { 0, 1 }, { 1, 1 }, { -1, 1 }, { -1, 0 }, { 0, -1 }, { -1, -1 }, { 1, -1 } }
WM.ISLAND = 150        -- a walkable pocket smaller than this many cells, joined to nothing, is blocked
WM.LAND = 300          -- (2026-12-10) and every surface kept reaches this many by its steps (W:Mainland; 0 = off)
WM.FORMAT = 3          -- data format (Engine\LiveWalk.lua reads only this one: FORMAT.md section 11)
WM.GROUND_FIRST = 2000 -- layer order score of the surface on the land itself (below "part of the big land" 4000)
-- (2026-12-07, phase 7) the cell's "ground" nibble (where a player most likely stands, a cold start's guess) when the
-- land isn't the lowest open-air surface: "buried" = only where no surface is on the land (it's buried under a city);
-- "all" = always the lowest dry open-air surface (a cell on a cliff's edge: the floor below, not the rim)
WM.GROUND_LOW = os.getenv("AOG_WM_GROUND_LOW") or "buried"
-- (88 letters: printable ASCII from '#' (35) on, without '[', '\' and ']', so the strings sit in [[ ]] untouched)
do
    local a = {}
    for c = 35, 126 do if c ~= 91 and c ~= 92 and c ~= 93 and #a < 88 then a[#a + 1] = string.char(c) end end
    WM.ALPHA = table.concat(a)
end
assert(#WM.ALPHA == 88, "alphabet " .. #WM.ALPHA)
WM.ESC = 87            -- letter 87 + 2 letters = a long run (count < 88 * 88)

local function key(k, n) return k * 100000 + n end

-- ------------------------------------------------------------------ several levels (2026-12-04, round 2)
-- A cell can have up to WM.LAYERS surfaces (a road under a bridge, a cave under a hill, a wall walk over a yard, the
-- floors of a city). Layer 0 is the one above (the open-air surface you stand on outdoors); layers 1-3 are the others.
-- Only surfaces of a walkable piece of at least WM.ISLAND nodes count (a flood over SPF's own steps).
WM.LAYERS = 4
local oK, oN, oC = {}, {}, {}
-- the node keys one step (dx, dy) from node (k, n) at global cell (gx, gy) reaches
local function DirSteps(W, st, k, n, gx, gy, dx, dy, out)
    local ok, cnt = pcall(W.PG.neighbours, st, k, n, gx, gy, dx, dy, true, oK, oN, oC, false)
    local c = 0
    if ok then for q = 1, cnt do c = c + 1 out[c] = key(oK[q], oN[q]) end end
    return c
end

WM.SAME = 5            -- yd: surfaces of a cell this close in height, with steps the same ways, joined both ways within NEAR_STEPS steps, are one
                       -- floor (a steep slope sampled twice); the layer steps only where all of them do (never where
                       -- only one can)
WM.NEAR_STEPS = 3
-- (round 19) a step of SPF's onto another surface of the next cell this many yd or more under you that the layer's
-- one step that way doesn't take (a drop off a roofed walk into Stormwind's canal) is kept as an extra one-way step
WM.DROP_DZ = 3
WM.DROP_NEAR = 6       -- ... and only when the layers' own steps don't reach that surface within this many steps
WM.DROP_MAX = 12       -- ... and less than this many yd down (a deeper fall is no walk: the wander test's WALKER_DROP)
WM.DROP_WET = 7        -- ... into water only less than this many yd down (off a canal's walkway into the canal, Stormwind;
                       -- not off a pier into the sea under it: the pier is the way, Auberdine)
-- (2026-12-11, routing E: Kharanos inn dm-fa.learn from 40 yd east) a layer with no step one way where SPF's own step
-- that way lands on a surface WM.LAND left out (a pocket with no way out) keeps a cut mark in the cell's extra list
-- (WM.CUT_BASE + la * 8 + (d - 1), after the drops; LiveSearch's Drops never reads 128+). The corner check (LiveSearch
-- SideSame) then still sees that brushing the corner takes you onto another surface, as it did while the pocket was
-- a layer, not a wall you slide along. false = no marks (the map as before)
-- (mapdoors, 2026-12-19: 20 houses whose way in the map lacked) keep SPF's other steps onto the next cell as extra
-- steps (the same list and DROP_NEAR filter as the drops); env AOG_WM_SIDE=0: off (the map as beta.6)
WM.SIDE_STEPS = os.getenv("AOG_WM_SIDE") ~= "0"
-- (mapdoors round 2, BOSS 2026-12-19) a side step level with you or up (target less than DROP_DZ under you) is written
-- as WM.UP_BASE + la * 32 + (d - 1) * 4 + t (256-383): a normal step, not a drop; one 3-12 yd down stays a drop (< 128)
WM.UP_BASE = 256
WM.CUT_MARK = true
WM.CUT_BASE = 128
-- (B13 option A, 2026-12-14: 116 of the surfaces at the 269 wall presses of bug_spots were pockets WM.LAND left out)
-- a layer's step onto a next cell where the surface nearest in height (where a walker lands) is such a pocket is no
-- step: the walk goes round it, never up onto a rock top / ledge with no way off (env AOG_WM_TRAP=0: off)
WM.TRAP = os.getenv("AOG_WM_TRAP") ~= "0"
-- (round 2) yd: a trap step is left out only where the floor the map's step lands on is this far above / below the
-- pocket (env AOG_WM_TRAP_DZ; 0 = every trap step, as round 1); AOG_WM_TRAPLOG=<file>: one line per trap step found
-- (map gx gy way z kept-z pocket-z), for picking the number. Measured (AOG_WM_TRAPLOG): gaps 2-30 yd, 46 % under 5 yd.
-- Tried 5 yd (WM.SAME) in the offline tester: it gave back walls, while the A/B showed the cut was not what added the loops /
-- detours (the camp changes were) - so every trap step stays cut (0)
WM.TRAP_DZ = tonumber(os.getenv("AOG_WM_TRAP_DZ") or "") or 0
WM.trapLog = os.getenv("AOG_WM_TRAPLOG") and io.open(os.getenv("AOG_WM_TRAPLOG"), "wb") or nil
-- can node b (same cell) be walked to from node a within NEAR_STEPS steps, staying round the cell?
local nearBuf = {}
local function Near(W, st, k, a, b, gx, gy)
    local seen, q, head = { [key(k, a)] = true }, { { k, a, 0 } }, 1
    local target = key(k, b)
    while q[head] do
        local e = q[head] head = head + 1
        if e[3] < WM.NEAR_STEPS then
            for i = 1, W:Steps(st, e[1], e[2], nearBuf) do
                local s = nearBuf[i]
                local kk = key(s[1], s[2])
                if kk == target then return true end
                if not seen[kk] then
                    local sx, sy = W:Global(st, s[1], s[2])
                    if abs(sx - gx) <= 1 and abs(sy - gy) <= 1 then
                        seen[kk] = true
                        q[#q + 1] = { s[1], s[2], e[3] + 1 }
                    end
                end
            end
        end
    end
    return false
end

-- The layered surfaces of every cell and their steps.
--   G.node[idx]  layer 0 node key + 1; G.extra[idx] = { key1, key2, key3 } (layers 1..)
--   G.kind[idx] / G.mask[idx] layer 0 kind and its both-ways steps onto the next cells' layer 0 (the old 2-D map)
--   G.lk[idx * 4 + l] layer l's kind (l >= 1), G.ln[idx * 4 + l] 16-bit forward links (4 dirs x 4 target layers)
-- (round 12) a street in a city whose open streets SPF's ceiling data roofs (a connector room with `openRoofs`:
-- Stormwind): a roofed spot whose ceiling is STREET_CEIL yd or more up and that is open (no roof there, or as high a
-- one) on two opposite sides - an overhang, an arch, the gate - is open ground; a house's floor (ceiling 2-8 yd, the
-- Gilded Rose) stays a house. The same rule as the test judge (routing_wander.lua; round 24: "open" = no roof there,
-- as the judge since round 20). WM.streetRooms = { { map, poly } }
WM.STREET_CEIL = 10
WM.streetRooms = {}
local function InPoly(poly, x, y)
    local inside, j = false, #poly
    for i = 1, #poly do
        local xi, yi, xj, yj = poly[i][1], poly[i][2], poly[j][1], poly[j][2]
        if ((yi > y) ~= (yj > y)) and (x < (xj - xi) * (y - yi) / (yj - yi) + xi) then inside = not inside end
        j = i
    end
    return inside
end
local streetMemo, sbuf = {}, {}
function WM.Street(W, st, k, n)
    if not WM.streetRooms[1] then return false end
    local id = st.map * 1e9 + key(k, n)
    local v = streetMemo[id]
    if v ~= nil then return v end
    v = false
    local wx, wy = W:NodeWorld(st, k, n)
    local inCity = false
    for _, r in ipairs(WM.streetRooms) do
        local x, y = W:ToMap(r.map, wx, wy)
        if x and InPoly(r.poly, x, y) then inCity = true break end
    end
    if inCity then
        local roofed, gap = W:Roofed(st, k, n)
        if not roofed then v = true
        -- (round 13) on one of the city's own street lines (room key streets, tools\import\streets.lua)
        elseif WM.streets and WM.ST.On(WM.streets, st.map, wx, wy, st.z[k][n + 1]) then v = true
        elseif gap and gap >= WM.STREET_CEIL then
            local open = {}
            for i = 1, W:Steps(st, k, n, sbuf) do
                local s = sbuf[i]
                -- (round 24) a side is open only with no roof there, the judge's rule since round 20 (judge review #4:
                -- "or as high a roof" made a whole 10+ yd hall a street)
                if not W:Roofed(st, s[1], s[2]) then open[s[3] * 3 + s[4]] = true end
            end
            for dx = -1, 1 do for dy = -1, 1 do
                if (dx ~= 0 or dy ~= 0) and open[dx * 3 + dy] and open[-dx * 3 - dy] then v = true end
            end end
        end
    end
    streetMemo[id] = v
    return v
end

-- (tos B9, 2026-12-05) the known exploit places on continent `cont`: packs-src/known-exploits.lua `places = { { uiMap,
-- x, y, r yards } }` (r 10 when missing, as tools/pathcheck.lua) -> { { c, x, y, r, id = "<entry id>#<n>" } } in world
-- yards. WM.EXPLOITS: the file (run from the repository folder); WM.places: the list once read
WM.EXPLOITS = "packs-src/known-exploits.lua"
function WM.Places(W, cont)
    if not WM.places then
        WM.places = {}
        local fn = loadfile(WM.EXPLOITS)
        local list = fn and fn() or {}
        for _, x in ipairs(list) do
            for k, pl in ipairs(x.places or {}) do
                local wx, wy, c = W:ToWorld(pl[1], pl[2], pl[3])
                assert(wx, ("known exploit place %s#%d: map %s unknown"):format(tostring(x.id), k, tostring(pl[1])))
                WM.places[#WM.places + 1] = { c = c, x = wx, y = wy, r = pl[4] or 10, id = tostring(x.id) .. "#" .. k }
            end
        end
    end
    local out = {}
    for _, p in ipairs(WM.places) do if p.c == cont then out[#out + 1] = p end end
    return out
end

function WM.Extract(W, map, box, log)
    local st = W:State(map)
    local C, ny = st.C, st.ny
    local GX, GY = st.GX, st.GY
    local N = GX * GY
    local gx0, gy0, gx1, gy1 = 0, 0, GX - 1, GY - 1
    if box then
        gx0, gy0 = max(0, floor((box[1] - st.x0) / st.cs)), max(0, floor((box[2] - st.y0) / st.cs))
        gx1, gy1 = math.min(GX - 1, floor((box[3] - st.x0) / st.cs)), math.min(GY - 1, floor((box[4] - st.y0) / st.cs))
    end
    local t0 = os.clock()
    local function In(gx, gy) return gx >= gx0 and gx <= gx1 and gy >= gy0 and gy <= gy1 end
    -- pass 1: every node, its cell, and the walkable piece it belongs to (flood over SPF's steps)
    local kx0, kx1, ky0, ky1 = floor(gx0 / C), floor(gx1 / C), floor(gy0 / C), floor(gy1 / C)
    local clusters, comp, maxN = {}, {}, {}
    for kx = kx0, kx1 do
        for ky = ky0, ky1 do
            local k = kx * ny + ky
            if W.PG.grid(st, k) then
                local m = -1
                for lc = 0, C * C - 1 do
                    for _, n in ipairs(W:CellNodes(st, k, lc)) do if n > m then m = n end end
                end
                if m >= 0 then
                    clusters[#clusters + 1] = k
                    maxN[k] = m
                    comp[k] = ffi.new("int32_t[?]", m + 1)
                end
            end
        end
    end
    local total = 0
    for _, k in ipairs(clusters) do total = total + maxN[k] + 1 end
    local qk, qn = ffi.new("int32_t[?]", total + 1), ffi.new("int32_t[?]", total + 1)
    local size, edgeHit, joins = { 0 }, {}, {}
    local buf = {}
    local id = 1
    -- (SPF keeps only so many clusters decoded: every read decodes again when needed)
    local function Valid(k, n)
        local val = W.PG.grid(st, k)
        return val and val[n + 1] ~= nil and val[n + 1] ~= 0
    end
    for ci, k in ipairs(clusters) do
        local ck = comp[k]
        for n0 = 0, maxN[k] do
            if ck[n0] == 0 and Valid(k, n0) and In(W:Global(st, k, n0)) then
                do
                    id = id + 1
                    ck[n0] = id
                    qk[0], qn[0] = k, n0
                    local head, tail = 0, 1
                    local hit = false
                    while head < tail do
                        local vk, vn = qk[head], qn[head]
                        head = head + 1
                        W.PG.grid(st, vk)
                        local vx, vy = W:Global(st, vk, vn)
                        if vx == gx0 or vy == gy0 or vx == gx1 or vy == gy1 then hit = true end
                        for q = 1, W:Steps(st, vk, vn, buf) do
                            local s = buf[q]
                            local ca = comp[s[1]]
                            if ca and s[2] <= maxN[s[1]] and ca[s[2]] == 0 then
                                W.PG.grid(st, s[1])
                                local sx, sy = W:Global(st, s[1], s[2])
                                if In(sx, sy) then
                                    ca[s[2]] = id
                                    qk[tail], qn[tail] = s[1], s[2]
                                    tail = tail + 1
                                end
                            elseif ca and s[2] <= maxN[s[1]] and ca[s[2]] ~= id then
                                -- a step onto a piece found before (one way: a drop off a ledge, a slope)
                                local o = joins[id]
                                if not o then o = {} joins[id] = o end
                                o[ca[s[2]]] = true
                            end
                        end
                    end
                    size[id] = tail
                    edgeHit[id] = hit and box ~= nil
                end
            end
        end
        if log and #clusters > 20 and (ci % 50 == 0) then log(("map %d flood: %d/%d clusters, %.0f s"):format(map, ci, #clusters, os.clock() - t0)) end
    end
    -- a piece is kept when it is big, or when you can walk (or drop) from it onto a kept piece: pieces only reach
    -- pieces found before them, so one pass in order settles it (a hollow you can only drop into from a ledge but
    -- walk out of is no island)
    local keep = {}
    for c = 2, id do
        local ok = (size[c] or 0) >= WM.ISLAND or edgeHit[c] or false
        if not ok and joins[c] then
            for o in pairs(joins[c]) do if keep[o] then ok = true break end end
        end
        keep[c] = ok
    end
    -- (never the land under a city: SPF keeps it joined to the land round it, no player gets there; W:Buried)
    -- (tos B9) nor a known exploit place (packs-src/known-exploits.lua `places`): the live arrow never leads there
    local places = WM.Places(W, map)
    -- (2026-12-10, settings sweep R1: Silverpine / Tirisfal cliffs) only a surface whose own steps reach WM.LAND
    -- surfaces (W:Mainland, the wander judge's walker rule): a pocket of 150-299 surfaces with no way out (a ridge over a
    -- cliff SPF only steps onto) passed WM.ISLAND, so walks ran along it while a walker drops off it into the cliff
    local land = {}
    for _, k in ipairs(clusters) do land[k] = ffi.new("uint8_t[?]", maxN[k] + 1) end
    local lbuf = {}
    local function Land(k, n)
        local a = land[k]
        if a and n <= maxN[k] and a[n] ~= 0 then return a[n] == 1 end
        local seen, q, qi, cnt, v = { [key(k, n)] = true }, { k, n }, 1, 1, false
        while q[qi] and cnt < WM.LAND do
            local vk, vn = q[qi], q[qi + 1]
            qi = qi + 2
            W.PG.grid(st, vk)
            for i = 1, W:Steps(st, vk, vn, lbuf) do
                local s = lbuf[i]
                local b = land[s[1]]
                -- (reaching a surface known to be part of the land is enough: its reach is in yours)
                if b and s[2] <= maxN[s[1]] and b[s[2]] == 1 then v = true break end
                local kk = key(s[1], s[2])
                if not seen[kk] then seen[kk] = true cnt = cnt + 1 q[#q + 1] = s[1] q[#q + 1] = s[2] end
            end
            if v then break end
        end
        if cnt >= WM.LAND then v = true end
        if v then
            if a and n <= maxN[k] then a[n] = 1 end
        else
            -- (every surface of a pocket reaches less than it: all of them are no land)
            for kk in pairs(seen) do
                local b = land[floor(kk / 100000)]
                local nn = kk % 100000
                if b and nn <= maxN[floor(kk / 100000)] then b[nn] = 2 end
            end
        end
        -- (the flood decoded other clusters: the caller's own one again, as every SPF read here expects)
        W.PG.grid(st, k)
        return v
    end
    WM.landCut = 0
    -- (debug, WM.why = {}: node key -> why it has no layer of its own: island / buried / land / place / merge / cap)
    local why = WM.why
    local function Kept(k, n)
        local c = comp[k] and comp[k][n] or 0
        if not (c > 0 and keep[c] == true) then if why then why[key(k, n)] = "island" end return false end
        if W:Buried(st, k, n) then if why then why[key(k, n)] = "buried" end return false end
        if WM.LAND > 0 and not Land(k, n) then WM.landCut = WM.landCut + 1 if why then why[key(k, n)] = "land" end return false end
        if places[1] then
            local x, y = W:NodeWorld(st, k, n)
            for _, p in ipairs(places) do
                if (x - p.x) ^ 2 + (y - p.y) ^ 2 <= p.r * p.r then if why then why[key(k, n)] = "place" end return false end
            end
        end
        return true
    end
    -- pass 2: the layers of each cell (best first: dry, open air, most steps, the ground)
    local node = ffi.new("int32_t[?]", N)
    local kind = ffi.new("uint8_t[?]", N)
    local mask = ffi.new("uint8_t[?]", N)
    local extra, lk, ln, members = {}, {}, {}, {}
    local ground = ffi.new("uint8_t[?]", N)
    local layerOf = {}   -- node key -> layer index (in its cell)
    local merged = 0
    local function KindOf(k, n)
        if W:Wet(st, k, n) then return WM.WATER end
        if W:Roofed(st, k, n) and not WM.Street(W, st, k, n) then return WM.ROOF end
        if W:Road(st, k, n) >= 0.5 then return WM.ROAD end
        return WM.GROUND
    end
    local dropped, multi = 0, 0
    for _, k in ipairs(clusters) do
        local kx, ky = floor(k / ny), k % ny
        for lc = 0, C * C - 1 do
            local gx, gy = kx * C + floor(lc / C), ky * C + lc % C
            if In(gx, gy) then
                local list = {}
                for i, n in ipairs(W:CellNodes(st, k, lc)) do
                    if Kept(k, n) then
                        local cnt = W:Steps(st, k, n, buf)
                        local dirs, deg, dm = {}, 0, 0
                        for q = 1, cnt do
                            local d = buf[q][3] * 3 + buf[q][4]
                            if not dirs[d] then dirs[d] = true deg = deg + 1 dm = dm + 2 ^ (d + 4) end
                        end
                        -- (the base surface first: the ground a player stands on where nothing says otherwise)
                        -- (a small piece kept only because it leads onto the land: after every surface of the land)
                        local c = comp[k][n]
                        local s = (W:Wet(st, k, n) and 0 or 1000) + (W:Roofed(st, k, n) and 0 or 400)
                            + (n < C * C and 300 or 0) + deg * 2 + (i == 1 and 1 or 0)
                            + ((size[c] >= WM.ISLAND or edgeHit[c]) and 4000 or 0)
                        local wx, wy = W:NodeWorld(st, k, n)
                        -- (the land itself first: one even sheet from cell to cell, so most steps stay on layer 0 and
                        -- roofs, bridges and ledges over it are the extra layers)
                        local onGround = W.PG.ground(map, wx, wy, st.z[k][n + 1]) == nil
                        if onGround then s = s + WM.GROUND_FIRST end
                        list[#list + 1] = { n = n, s = s, g = onGround, dm = dm, big = (size[c] >= WM.ISLAND or edgeHit[c]) and true or false }
                    elseif #list == 0 then
                        dropped = dropped + 1
                    end
                end
                table.sort(list, function(a, b) if a.s ~= b.s then return a.s > b.s end return a.n < b.n end)
                -- surfaces of one floor (a steep slope SPF keeps as nodes a few yards apart, joined both ways within
                -- a few steps) are one layer
                local groups = {}
                for _, it in ipairs(list) do
                    local z = st.z[k][it.n + 1]
                    local into
                    for _, gr in ipairs(groups) do
                        local h = gr[1]
                        if abs(st.z[k][h + 1] - z) <= WM.SAME and W:Wet(st, k, h) == W:Wet(st, k, it.n)
                            and W:Roofed(st, k, h) == W:Roofed(st, k, it.n)
                            and gr.big == it.big and gr.dm == it.dm and Near(W, st, k, h, it.n, gx, gy) and Near(W, st, k, it.n, h, gx, gy) then
                            into = gr break
                        end
                    end
                    if into then into[#into + 1] = it.n into.g = into.g or it.g if why then why[key(k, it.n)] = "merge" end
                    elseif #groups < WM.LAYERS then groups[#groups + 1] = { it.n, g = it.g, big = it.big, dm = it.dm }
                    elseif why then why[key(k, it.n)] = "cap" end
                end
                if #groups > 0 then
                    local idx = gx * GY + gy
                    node[idx] = key(k, groups[1][1]) + 1
                    kind[idx] = KindOf(k, groups[1][1])
                    -- the layer on the land itself (the game's ground under you): where a player most likely stands
                    local hasG = false
                    for l, gr in ipairs(groups) do
                        if gr.g then ground[idx] = l - 1 hasG = true break end
                    end
                    -- (2026-12-07, steady arrow phase 7) no surface on the land (the land is buried under a city's
                    -- built floor and left out - Orgrimmar's canyon, W:Buried): the ground is the LOWEST dry open-air
                    -- surface (the street a player stands on), never the cliff top or a walkway over it (layer 0 by
                    -- score). Only open air: a whole city under a roof (Ironforge) keeps layer 0 (LW.Here `under`
                    -- drops the ground layer there)
                    if (not hasG or WM.GROUND_LOW == "all") and #groups > 1 then
                        local low, lz
                        for l, gr in ipairs(groups) do
                            local kd = KindOf(k, gr[1])
                            local z = st.z[k][gr[1] + 1]
                            if kd ~= WM.WATER and kd ~= WM.ROOF and (not lz or z < lz) then low, lz = l - 1, z end
                        end
                        if low and low ~= ground[idx] then
                            ground[idx] = low
                            WM.groundFix = (WM.groundFix or 0) + 1
                            if WM.groundFixOut then
                                local wx, wy = W:NodeWorld(st, k, groups[1][1])
                                WM.groundFixOut:write(("%d %.1f %.1f %.1f %.1f\n"):format(map, wx, wy, st.z[k][groups[1][1] + 1], lz))
                            end
                        end
                    end
                    for l, gr in ipairs(groups) do
                        for _, n in ipairs(gr) do layerOf[key(k, n)] = l - 1 end
                        if #gr > 1 then
                            local m = {}
                            for i, n in ipairs(gr) do m[i] = key(k, n) end
                            members[idx * 4 + l - 1] = m
                            merged = merged + #gr - 1
                        end
                    end
                    if #groups > 1 then
                        multi = multi + 1
                        local e = {}
                        for l = 2, #groups do
                            e[l - 1] = key(k, groups[l][1])
                            lk[idx * 4 + l - 1] = KindOf(k, groups[l][1])
                        end
                        extra[idx] = e
                    end
                end
            end
        end
    end
    if log then log(("map %d layers: %d cells with more than one, %d surfaces merged, %d ground = lowest open-air (buried land), %d surfaces left out (no way out to the land, WM.LAND), %.0f s"):format(map, multi, merged, WM.groundFix or 0, WM.landCut or 0, os.clock() - t0)) end
    WM.groundFix = 0
    -- pass 3: the steps out of every layer, 8 ways (one-way ones too: a drop off a ledge, down a slope too steep to
    -- climb back): 3 bits a way (WM.D8[d]): 0 = no step, t + 1 = onto layer t (the one nearest in height, as you walk)
    local out1 = {}
    local links = 0
    -- (round 19) ex[idx] = extra one-way drop steps of the cell: la * 32 + (d - 1) * 4 + target layer (WM.Record)
    local ex, drops2 = {}, 0
    -- (2026-12-11, routing E) cutM[idx] = cut marks of the cell: WM.CUT_BASE + la * 8 + (d - 1) (see WM.CUT_MARK)
    local cutM = {}
    for gx = gx0, gx1 do
        for gy = gy0, gy1 do
            local idx = gx * GY + gy
            local a0 = node[idx]
            if a0 > 0 then
                local ea = extra[idx]
                local L = 1 + (ea and #ea or 0)
                for la = 0, L - 1 do
                    local keys = members[idx * 4 + la] or { la == 0 and a0 - 1 or ea[la] }
                    local bits = 0
                    for d = 1, 8 do
                        local dx, dy = WM.D8[d][1], WM.D8[d][2]
                        local tx, ty = gx + dx, gy + dy
                        if In(tx, ty) and node[tx * GY + ty] > 0 then
                            -- the surface you walk onto: of the steps that way, the one nearest in height; a layer of
                            -- several surfaces (merged) steps only where every one of them lands on the same layer
                            local best, drops
                            local side, sideUp, trapped = {}, {}, {}
                            local anyCut = false
                            for i, ka in ipairs(keys) do
                                local k, n = floor(ka / 100000), ka % 100000
                                local c1 = DirSteps(W, st, k, n, gx, gy, dx, dy, out1)
                                local z = c1 > 0 and st.z[k][n + 1]
                                -- (round 19) SPF's other steps that way down onto another surface of the next cell,
                                -- DROP_DZ yd or more under you (every surface of a merged layer has it)
                                local mine2 = {}
                                for q = 1, c1 do
                                    local tl = layerOf[out1[q]]
                                    if tl then
                                        local tk, tn = floor(out1[q] / 100000), out1[q] % 100000
                                        W.PG.grid(st, tk)
                                        local ox, oy = W:Global(st, tk, tn)
                                        local tz = st.z[tk][tn + 1]
                                        if ox == tx and oy == ty and tz <= z - WM.DROP_DZ and tz > z - WM.DROP_MAX
                                            and (tz > z - WM.DROP_WET or not W:Wet(st, tk, tn)) then mine2[tl] = true end
                                    end
                                end
                                if i == 1 then drops = mine2
                                else for tl in pairs(drops) do if not mine2[tl] then drops[tl] = nil end end end
                                -- (mapdoors, 2026-12-19) WM.SIDE_STEPS: every other SPF step that way onto a kept
                                -- surface of the next cell (level, up, down; any surface of a merged layer) is an
                                -- extra step too, so a doorway step that is not the one nearest in height (a house
                                -- floor beside the land under it) or that the merged surfaces disagree on is kept
                                if WM.SIDE_STEPS and c1 > 0 then
                                    for q = 1, c1 do
                                        local tl = layerOf[out1[q]]
                                        if tl then
                                            local tk, tn = floor(out1[q] / 100000), out1[q] % 100000
                                            W.PG.grid(st, tk)
                                            local ox, oy = W:Global(st, tk, tn)
                                            local tz = st.z[tk][tn + 1]
                                            if ox == tx and oy == ty and tz > z - WM.DROP_MAX
                                                and (tz > z - WM.DROP_WET or not W:Wet(st, tk, tn)) then
                                                -- level or up (less than DROP_DZ down): WM.UP_BASE + ...; lower: a drop
                                                if tz > z - WM.DROP_DZ then sideUp[tl] = true else side[tl] = true end
                                            end
                                        end
                                    end
                                    W.PG.grid(st, k)
                                end
                                -- (W:PickStep: the nearest in height unless that one is a dead end going on
                                -- this way and another one is not - a bridge deck over a pocket under it)
                                local cand = {}
                                for q = 1, c1 do
                                    if layerOf[out1[q]] then
                                        local tk, tn = floor(out1[q] / 100000), out1[q] % 100000
                                        W.PG.grid(st, tk)
                                        local ox, oy = W:Global(st, tk, tn)
                                        if ox == tx and oy == ty then cand[#cand + 1] = out1[q] end
                                    elseif WM.CUT_MARK then
                                        -- (2026-12-11, routing E) a step onto a surface WM.LAND left out (land 2)
                                        local tk, tn = floor(out1[q] / 100000), out1[q] % 100000
                                        local lt = land[tk]
                                        if lt and tn <= maxN[tk] and lt[tn] == 2 then
                                            W.PG.grid(st, tk)
                                            local ox, oy = W:Global(st, tk, tn)
                                            if ox == tx and oy == ty then anyCut = true end
                                        end
                                    end
                                end
                                local mine, mineZ
                                if #cand > 0 then
                                    local p = W:PickStep(st, z, #cand, dx, dy, function(q)
                                        return floor(cand[q] / 100000), cand[q] % 100000
                                    end)
                                    mine = layerOf[cand[p]]
                                    local mk, mn = floor(cand[p] / 100000), cand[p] % 100000
                                    W.PG.grid(st, mk)
                                    mineZ = st.z[mk][mn + 1]
                                    W.PG.grid(st, k)
                                end
                                -- (B13 option A, WM.TRAP) where a walker stepping that way lands on the surface
                                -- nearest in height and that one is a pocket the map left out (no way back to the
                                -- land: WM.LAND / WM.ISLAND), the step is a trap, not a way: none (and a cut mark)
                                if WM.TRAP and mine and c1 > 0 then
                                    local wb, wd, wz
                                    for q = 1, c1 do
                                        local tk, tn = floor(out1[q] / 100000), out1[q] % 100000
                                        W.PG.grid(st, tk)
                                        local ox, oy = W:Global(st, tk, tn)
                                        if ox == tx and oy == ty then
                                            local dz = abs(st.z[tk][tn + 1] - z)
                                            if not wd or dz < wd then wb, wd, wz = out1[q], dz, st.z[tk][tn + 1] end
                                        end
                                    end
                                    if wb and not layerOf[wb] then
                                        local tk, tn = floor(wb / 100000), wb % 100000
                                        local cc = comp[tk] and tn <= maxN[tk] and comp[tk][tn] or 0
                                        local lt = land[tk]
                                        if (cc > 0 and keep[cc] ~= true) or (lt and tn <= maxN[tk] and lt[tn] == 2) then
                                            -- (round 2, WM.TRAP_DZ) only where the floor the map steps onto is far
                                            -- above / below the pocket: a pocket about level with it is the same
                                            -- ground's edge, the step stays
                                            local gap = abs((mineZ or wz) - wz)
                                            if WM.trapLog then
                                                WM.trapLog:write(("%d %d %d %d %.1f %.1f %.1f\n"):format(map, gx, gy, d, z, mineZ or -1, wz))
                                            end
                                            if gap >= WM.TRAP_DZ then
                                                trapped[mine] = true
                                                mine, anyCut = nil, true
                                                WM.traps = (WM.traps or 0) + 1
                                            end
                                        end
                                    end
                                    W.PG.grid(st, k)
                                end
                                if i == 1 then best = mine
                                elseif mine ~= best then best = false end
                            end
                            if best then
                                bits = bits + (best + 1) * 8 ^ (d - 1)
                                links = links + 1
                            elseif anyCut then
                                -- (routing E) no step that way, but SPF's own one lands on a cut pocket: a mark
                                local list = cutM[idx] or {}
                                cutM[idx] = list
                                list[#list + 1] = WM.CUT_BASE + la * 8 + (d - 1)
                            end
                            for tl in pairs(side) do if not trapped[tl] then drops = drops or {} drops[tl] = true end end
                            for tl in pairs(sideUp) do
                                if not trapped[tl] and tl ~= best then
                                    if drops then drops[tl] = nil end
                                    local list = ex[idx] or {}
                                    ex[idx] = list
                                    if #list < WM.ESC then list[#list + 1] = WM.UP_BASE + la * 32 + (d - 1) * 4 + tl drops2 = drops2 + 1 end
                                end
                            end
                            for tl in pairs(drops or {}) do
                                if tl ~= best then
                                    local list = ex[idx] or {}
                                    ex[idx] = list
                                    if #list < WM.ESC then list[#list + 1] = la * 32 + (d - 1) * 4 + tl drops2 = drops2 + 1 end
                                end
                            end
                        end
                    end
                    ln[idx * 4 + la] = bits
                    if la == 0 then
                        local m = 0
                        for d = 1, 8 do
                            if floor(bits / 8 ^ (d - 1)) % 8 == 1 then m = m + 2 ^ (d - 1) end
                        end
                        mask[idx] = m
                    end
                end
            end
        end
        if log and gx % 256 == 255 then log(("map %d links: %d/%d, %.0f s"):format(map, gx - gx0 + 1, gx1 - gx0 + 1, os.clock() - t0)) end
    end
    if log then log(("map %d done: %d links, %d drop steps, %d cells dropped (islands), %d trap steps left out (WM.TRAP), %.0f s"):format(map, links, drops2, dropped, WM.traps or 0, os.clock() - t0)) end
    WM.traps = 0
    -- (round 19) a drop is kept only where the layers' own steps don't already get you onto that surface within
    -- DROP_NEAR steps (most drops off a slope or a step edge are: 470 000 of them doubled the map's size)
    local kept, P8w = 0, {}
    for d = 1, 8 do P8w[d] = 8 ^ (d - 1) end
    local seenB = {}
    for idx, list in pairs(ex) do
        local gx, gy = floor(idx / GY), idx % GY
        local keepD = {}
        for _, v in ipairs(list) do
            local w = v % WM.UP_BASE
            local la, d, tl = floor(w / 32), floor(w / 4) % 8 + 1, w % 4
            local target = ((gx + WM.D8[d][1]) * GY + gy + WM.D8[d][2]) * 4 + tl
            local start = idx * 4 + la
            for k in pairs(seenB) do seenB[k] = nil end
            seenB[start] = true
            local q, qd, head, found = { start }, { 0 }, 1, false
            while q[head] and not found do
                local bid, s = q[head], qd[head]
                head = head + 1
                if s < WM.DROP_NEAR then
                    local cidx, cl = floor(bid / 4), bid % 4
                    local cx, cy = floor(cidx / GY), cidx % GY
                    local bits = ln[cidx * 4 + cl] or 0
                    for dd = 1, 8 do
                        local t = floor(bits / P8w[dd]) % 8
                        if t > 0 then
                            local nid = ((cx + WM.D8[dd][1]) * GY + cy + WM.D8[dd][2]) * 4 + t - 1
                            if nid == target then found = true break end
                            if not seenB[nid] then seenB[nid] = true q[#q + 1], qd[#qd + 1] = nid, s + 1 end
                        end
                    end
                end
            end
            if not found then keepD[#keepD + 1] = v end
        end
        if #keepD > 0 then table.sort(keepD) ex[idx] = keepD kept = kept + #keepD else ex[idx] = nil end
    end
    if log then log(("map %d drop steps kept: %d of %d (no way onto that surface within %d steps)"):format(map, kept, drops2, WM.DROP_NEAR)) end
    -- (routing E) the cut marks join the cell's extra list after its drops (the drop filter above never sees them)
    local marks = 0
    for idx, list in pairs(cutM) do
        local l = ex[idx] or {}
        ex[idx] = l
        for _, v in ipairs(list) do
            if #l < WM.ESC then l[#l + 1] = v marks = marks + 1 end
        end
        table.sort(l)
    end
    if log then log(("map %d cut marks: %d (a way whose SPF step lands on a pocket WM.LAND left out)"):format(map, marks)) end
    return { map = map, st = st, GX = GX, GY = GY, C = C, ny = ny, x0 = st.x0, y0 = st.y0, cs = st.cs, ex = ex,
        node = node, kind = kind, mask = mask, extra = extra, lk = lk, ln = ln, ground = ground, box = { gx0, gy0, gx1, gy1 },
        members = members, layerOf = layerOf, dropped = dropped, multi = multi, merged = merged, places = places }
end

-- The record of a cell with more than one layer, or whose layer 0 steps onto a layer above 0 next door; nil when the
-- 2-D value (kind * 256 + layer 0's steps onto layer 0) says it all. Returns layers, up, the extra layers' node keys,
-- the ground layer. Letters (format 3, WM.EncodeLayers): the gap to the record before (1 letter; ESC + 2 letters = the
-- cell itself), a header (layers - 1) + 4 x (has an up part) + 8 x ground layer, the up part: layer 0's steps onto
-- layers 1-3 (8 ways x 2 bits, 3 letters), per layer 1.. its steps (8 ways, base 5: 0 none, t + 1 = onto layer t;
-- 3 letters), and with more than one layer their kinds (kind - 1, 2 bits each, 1 letter).
function WM.Record(G, gx, gy)
    local idx = gx * G.GY + gy
    if G.node[idx] == 0 then return nil end
    local e = G.extra[idx]
    local L = 1 + (e and #e or 0)
    local l0 = G.ln[idx * 4] or 0
    local up = 0
    for d = 1, 8 do
        local t = floor(l0 / 8 ^ (d - 1)) % 8
        if t >= 2 then up = up + (t - 1) * 4 ^ (d - 1) end
    end
    local x = G.ex and G.ex[idx]
    if L == 1 and up == 0 and not x then return nil end
    return L, up, e, G.ground and G.ground[idx] or 0, x
end

-- ------------------------------------------------------------------ encoding
local LET = {}
for i = 1, #WM.ALPHA do LET[i - 1] = WM.ALPHA:sub(i, i) end
local function Digits(v, n)
    local o = {}
    for i = n, 1, -1 do o[i] = LET[v % 88] v = floor(v / 88) end
    return table.concat(o)
end

-- layer 0 of a cell: kind * 256 + its steps onto layer 0 of the 8 next cells (bit d - 1 = WM.D8[d]); < 256 = blocked
function WM.Value(G, gx, gy)
    local idx = gx * G.GY + gy
    return G.kind[idx] * 256 + G.mask[idx]
end

-- one cluster -> number (uniform) or string: a palette (count, then each value in 2 letters) and the cells (x-major)
-- as palette letters with run lengths: letter < P = a palette entry, P .. ESC - 1 = that many more of the last one,
-- ESC + 2 letters = a long run. Wide tiles (more than 80 values): ESC, count (2 letters), the palette, then each run
-- as entry (2 letters) + length - 1 (1 letter).
function WM.EncodeTile(G, k)
    local C, ny = G.C, G.ny
    local kx, ky = floor(k / ny), k % ny
    local vals = {}
    for lx = 0, C - 1 do
        for ly = 0, C - 1 do vals[#vals + 1] = WM.Value(G, kx * C + lx, ky * C + ly) end
    end
    local pal, idx = {}, {}
    for _, v in ipairs(vals) do
        if not idx[v] then pal[#pal + 1] = v idx[v] = #pal - 1 end
    end
    if #pal == 1 then return pal[1] end
    table.sort(pal)
    for i, v in ipairs(pal) do idx[v] = i - 1 end
    local P = #pal
    assert(P < 88 * 88, "palette too big")
    local i, n = 1, #vals
    if P > 80 then
        local out = { LET[WM.ESC], Digits(P, 2) }
        for _, v in ipairs(pal) do out[#out + 1] = Digits(v, 2) end
        while i <= n do
            local v = vals[i]
            local j = i
            while j < n and j - i < 87 and vals[j + 1] == v do j = j + 1 end
            out[#out + 1] = Digits(idx[v], 2) .. LET[j - i]
            i = j + 1
        end
        return table.concat(out)
    end
    local out = { LET[P] }
    for _, v in ipairs(pal) do out[#out + 1] = Digits(v, 2) end
    local REP = WM.ESC - P   -- repeat letters P .. ESC-1 = 1 .. REP more
    while i <= n do
        local v = vals[i]
        out[#out + 1] = LET[idx[v]]
        local j = i
        while j < n and vals[j + 1] == v do j = j + 1 end
        local run = j - i
        while run > 0 do
            if run > REP then
                local r = math.min(run, 88 * 88 - 1)
                out[#out + 1] = LET[WM.ESC] .. LET[floor(r / 88)] .. LET[r % 88]
                run = run - r
            else
                out[#out + 1] = LET[P + run - 1]
                run = 0
            end
        end
        i = j + 1
    end
    return table.concat(out)
end

-- the decoder (the addon's Engine\LiveWalk.lua reads the same way), for the round trip check: values in order
function WM.DecodeTile(s, C)
    local out = {}
    if type(s) == "number" then
        for i = 1, C * C do out[i] = s end
        return out
    end
    local L = {}
    for i = 1, #WM.ALPHA do L[WM.ALPHA:byte(i)] = i - 1 end
    local function D(pos, w)
        local v = 0
        for i = 0, w - 1 do v = v * 88 + L[s:byte(pos + i)] end
        return v
    end
    local n = 0
    local h = L[s:byte(1)]
    if h == WM.ESC then
        local P = D(2, 2)
        local pal = {}
        for i = 1, P do pal[i - 1] = D(2 + 2 * i, 2) end
        local pos = 4 + 2 * P
        while pos <= #s do
            local v = pal[D(pos, 2)]
            for _ = 0, L[s:byte(pos + 2)] do n = n + 1 out[n] = v end
            pos = pos + 3
        end
        return out
    end
    local P = h
    local pal = {}
    for i = 1, P do pal[i - 1] = D(2 * i, 2) end
    local pos, last = 2 + 2 * P, nil
    while pos <= #s do
        local c = L[s:byte(pos)]
        if c < P then last = pal[c] n = n + 1 out[n] = last pos = pos + 1
        elseif c < WM.ESC then for _ = 1, c - P + 1 do n = n + 1 out[n] = last end pos = pos + 1
        else
            local r = L[s:byte(pos + 1)] * 88 + L[s:byte(pos + 2)]
            for _ = 1, r do n = n + 1 out[n] = last end
            pos = pos + 3
        end
    end
    return out
end

-- one cluster's layer records (WM.Record) -> string (nil: none).
function WM.EncodeLayers(G, k)
    local C, ny = G.C, G.ny
    local kx, ky = floor(k / ny), k % ny
    local out = {}
    local last = -1
    for lx = 0, C - 1 do
        for ly = 0, C - 1 do
            local gx, gy = kx * C + lx, ky * C + ly
            local L, up, e, g, x = WM.Record(G, gx, gy)
            if L then
                local idx = gx * G.GY + gy
                local lc = lx * C + ly
                local gap = lc - last - 1
                local r = { gap < WM.ESC and LET[gap] or (LET[WM.ESC] .. Digits(lc, 2)) }
                last = lc
                r[#r + 1] = LET[(L - 1) + (up > 0 and 4 or 0) + 8 * g + (x and 32 or 0)]
                if up > 0 then r[#r + 1] = Digits(up, 3) end
                local kinds = 0
                for l = 1, L - 1 do
                    -- steps 3 bits a way (t + 1) -> base 5
                    local bits, v = G.ln[idx * 4 + l] or 0, 0
                    for d = 8, 1, -1 do v = v * 5 + floor(bits / 8 ^ (d - 1)) % 8 end
                    r[#r + 1] = Digits(v, 3)
                    local kd = G.lk[idx * 4 + l] or 1
                    assert(kd >= 1 and kd <= 4, "layer kind")
                    kinds = kinds + (kd - 1) * 4 ^ (l - 1)
                end
                if L > 1 then r[#r + 1] = LET[kinds] end
                -- (round 19) extra drop steps: count (1 letter), each la * 32 + (d - 1) * 4 + target layer (2)
                if x then
                    r[#r + 1] = LET[#x]
                    for _, v in ipairs(x) do r[#r + 1] = Digits(v, 2) end
                end
                out[#out + 1] = table.concat(r)
                assert(e == nil or #e == L - 1)
            end
        end
    end
    if #out == 0 then return nil end
    return table.concat(out)
end

-- decoder for the round trip: lc -> { L, up, g, { kind, steps (3 bits a way) }, ... }
function WM.DecodeLayers(s)
    local Lt = {}
    for i = 1, #WM.ALPHA do Lt[WM.ALPHA:byte(i)] = i - 1 end
    local function D(pos, n)
        local v = 0
        for i = 0, n - 1 do v = v * 88 + Lt[s:byte(pos + i)] end
        return v
    end
    local out, pos, last = {}, 1, -1
    while pos <= #s do
        local lc
        local gap = D(pos, 1)
        if gap == WM.ESC then lc = D(pos + 1, 2) pos = pos + 3 else lc = last + 1 + gap pos = pos + 1 end
        last = lc
        local h = D(pos, 1)
        pos = pos + 1
        local L, up, g = h % 4 + 1, 0, floor(h / 8) % 4
        if floor(h / 4) % 2 == 1 then up = D(pos, 3) pos = pos + 3 end
        local r = { L = L, up = up, g = g }
        for l = 1, L - 1 do
            local v, bits = D(pos, 3), 0
            for d = 1, 8 do bits = bits + (v % 5) * 8 ^ (d - 1) v = floor(v / 5) end
            r[l] = { 0, bits }
            pos = pos + 3
        end
        if L > 1 then
            local kinds = D(pos, 1)
            pos = pos + 1
            for l = 1, L - 1 do r[l][1] = floor(kinds / 4 ^ (l - 1)) % 4 + 1 end
        end
        if floor(h / 32) % 2 == 1 then
            local n = D(pos, 1)
            r.x = {}
            for j = 1, n do r.x[j] = D(pos + 1 + 2 * (j - 1), 2) end
            pos = pos + 1 + 2 * n
        end
        out[lc] = r
    end
    return out
end

function WM.Encode(G)
    local tiles, bytes, uniform = {}, 0, 0
    local gx0, gy0, gx1, gy1 = G.box[1], G.box[2], G.box[3], G.box[4]
    for kx = floor(gx0 / G.C), floor(gx1 / G.C) do
        for ky = floor(gy0 / G.C), floor(gy1 / G.C) do
            local k = kx * G.ny + ky
            local t = WM.EncodeTile(G, k)
            if t ~= 0 then
                tiles[k] = t
                if type(t) == "string" then bytes = bytes + #t + 8 else uniform = uniform + 1 bytes = bytes + 8 end
            end
            local x = WM.EncodeLayers(G, k)
            if x then
                G.layers = G.layers or {}
                G.layers[k] = x
                bytes = bytes + #x + 8
                G.layerBytes = (G.layerBytes or 0) + #x + 8
            end
        end
    end
    return tiles, bytes, uniform
end

function WM.Write(path, G, tiles, version)
    local keys = {}
    for k in pairs(tiles) do keys[#keys + 1] = k end
    table.sort(keys)
    local o = { "-- SPDX-License-Identifier: GPL-3.0-or-later",
        "-- Generated by tools\\import\\walkmap.lua from Shortest Path Forever " .. tostring(version)
            .. " (GPL-3.0-or-later, Cillian Berragan; road cover: Polestar's (Fitz) road texture list). Do not edit.",
        "-- Live walking map (FORMAT.md section 11): this continent's walking surfaces for Engine\\LiveWalk.lua.",
        "local AOG = AllinOneGuide",
    }
    -- (tos B9) the known exploit places left out (tools/pathcheck.lua PH.WalkMapCheck reads this line)
    if G.places and G.places[1] then
        local ids = {}
        for _, p in ipairs(G.places) do ids[#ids + 1] = ("%q"):format(p.id) end
        o[#o + 1] = "-- blocked = { " .. table.concat(ids, ", ") .. " }"
    end
    for _, l in ipairs({
        "if not (AOG and AOG.RegisterWalkMap) then return end",
        ("AOG.RegisterWalkMap(%d, { v = %d, x0 = %.17g, y0 = %.17g, cs = %.17g, C = %d, ny = %d, GX = %d, GY = %d, tiles = {"):format(
            G.map, WM.FORMAT, G.x0, G.y0, G.cs, G.C, G.ny, G.GX, G.GY) }) do o[#o + 1] = l end
    for _, k in ipairs(keys) do
        local t = tiles[k]
        if type(t) == "number" then o[#o + 1] = ("[%d]=%d,"):format(k, t)
        else o[#o + 1] = ("[%d]=[[%s]],"):format(k, t) end
    end
    o[#o + 1] = "}, layers = {"
    local lkeys = {}
    for k in pairs(G.layers or {}) do lkeys[#lkeys + 1] = k end
    table.sort(lkeys)
    for _, k in ipairs(lkeys) do o[#o + 1] = ("[%d]=[[%s]],"):format(k, G.layers[k]) end
    o[#o + 1] = "}, pins = {"
    local pkeys = {}
    for k in pairs(G.pins or {}) do pkeys[#pkeys + 1] = k end
    table.sort(pkeys)
    for _, k in ipairs(pkeys) do o[#o + 1] = ("[%q]=%d,"):format(k, G.pins[k]) end
    if G.heights then
        o[#o + 1] = "}, heights = {"
        local hkeys = {}
        for k in pairs(G.heights) do hkeys[#hkeys + 1] = k end
        table.sort(hkeys)
        for _, k in ipairs(hkeys) do o[#o + 1] = ("[%d]=[[%s]],"):format(k, G.heights[k]) end
    end
    o[#o + 1] = "} })"
    local fh = assert(io.open(path, "wb"))
    fh:write(table.concat(o, "\n"), "\n")
    fh:close()
end

-- ------------------------------------------------------------------ heights (2026-12-22)
-- The height of every floor of the squares where the arrow needs one (Engine\Ground.lua G.Rise): "}, heights = {" per tile,
-- a letter for the gap to the square before (as in the layers) and one letter a floor (yards, mod 87). Which squares:
--   1 more than one floor, one of them under a roof (houses, cellars, caves)
--   2 one floor, and a step (no drop) to or from a square of 1
--   3 under the open sky only round the places of WM.HIGH (ramps with floors over each other); the same two kinds. All of
--     them would be 780,000 squares (2 MB) and made the arrow less calm
-- { map, gx, gy }: every such square up to WM.HIGH_R squares from it
WM.HIGH = {
    { 0, 2229, 945 },    -- Undercity 84.8,20.4: the ramp to Bethor
    { 0, 2202, 983 },    -- Undercity 52.8,53.5: the stair by the mage trainer
    { 0, 2103, 1130 },   -- Silverpine 45.6,33.1: the bend to Dalar
}
WM.HIGH_R = 4
-- GR = Engine\Ground.lua's table, M = its reader of the map just written (the arrow's own steps decide, not the maker's)
-- -> tiles { [k] = letters }, squares
function WM.Heights(W, G, GR, M)
    local st = W:State(G.map)
    local function Z(v)
        local k, n = floor(v / 100000), v % 100000
        if not st.z[k] then W.PG.grid(st, k) end
        return st.z[k][n + 1]
    end
    local function Many(gx, gy, any)
        if gx < 0 or gy < 0 or gx >= M.GX or gy >= M.GY then return false end
        local n = GR.Count(M, gx, gy)
        if n < 2 then return false end
        if any then return true end
        for l = 0, n - 1 do if GR.Kind(M, GR.Spot(M, gx, gy, l)) == GR.ROOF then return true end end
        return false
    end
    local ways = {}
    local function Leads(a, x, y, at)
        for i = 1, GR.Ways(M, a, ways) do
            local tx, ty = GR.Split(M, ways[i])
            if ways[-i] <= 8 and tx == x and ty == y and (at == nil or ways[i] == at) then return true end
        end
        return false
    end
    local function Beside(gx, gy, any)
        local me = GR.Spot(M, gx, gy, 0)
        for dx = -1, 1 do for dy = -1, 1 do
            local x, y = gx + dx, gy + dy
            if (dx ~= 0 or dy ~= 0) and Many(x, y, any) then
                if Leads(me, x, y) then return true end
                for l = 0, GR.Count(M, x, y) - 1 do if Leads(GR.Spot(M, x, y, l), gx, gy, me) then return true end end
            end
        end end
        return false
    end
    local function High(gx, gy)
        for _, h in ipairs(WM.HIGH) do
            if h[1] == G.map and max(abs(gx - h[2]), abs(gy - h[3])) <= WM.HIGH_R then return true end
        end
        return false
    end
    local tiles, count = {}, 0
    local C, ny = G.C, G.ny
    for kx = floor(G.box[1] / C), floor(G.box[3] / C) do for ky = floor(G.box[2] / C), floor(G.box[4] / C) do
        local o, last = {}, -1
        for lx = 0, C - 1 do for ly = 0, C - 1 do
            local gx, gy = kx * C + lx, ky * C + ly
            local idx = gx * G.GY + gy
            local n = gx < M.GX and gy < M.GY and (G.node[idx] or 0) > 0 and GR.Count(M, gx, gy) or 0
            if n > 0 then
                local any = High(gx, gy)
                local e = G.extra[idx]
                if 1 + (e and #e or 0) == n and (n > 1 and Many(gx, gy, any) or n == 1 and Beside(gx, gy, any)) then
                    local lc = lx * C + ly
                    local gap = lc - last - 1
                    last = lc
                    o[#o + 1] = gap < WM.ESC and LET[gap] or (LET[WM.ESC] .. Digits(lc, 2))
                    for l = 0, n - 1 do o[#o + 1] = LET[tonumber(("%.0f"):format(Z(l == 0 and G.node[idx] - 1 or e[l]))) % 87] end
                    count = count + 1
                end
            end
        end end
        if #o > 0 then tiles[kx * ny + ky] = table.concat(o) end
    end end
    return tiles, count
end
-- the map file just written, read by the arrow's own reader -> GR, M
function WM.Reader(path, root, map)
    local ns = { Geo = {}, Compat = {}, Events = { On = function() end } }
    assert(loadfile(root .. "/AllinOneGuide/Engine/Ground.lua"))("AllinOneGuide", ns)
    local f = assert(loadfile(path))
    setfenv(f, { AllinOneGuide = { RegisterWalkMap = function(c, d) return ns.Ground.Register(c, d) end } })
    f()
    ns.Ground.tried = true
    return ns.Ground, assert(ns.Ground.Open(map))
end

-- Pins (round 10): a connector point with a height (`z`, FORMAT.md section 8: a lift's landing over a canal, a
-- ledge over a road; two lift landings right over each other) is on one surface of its cell; G.pins[connector id] =
-- that surface's node id ((cell index) * 4 + layer, as LiveSearch's Id), so a live walk to the point ends on it and
-- not on the surface under or over it. points = { { map, x, y (0-100), z, id }, ... } -> count, problems
function WM.Pins(W, G, points)
    local st = G.st
    G.pins = G.pins or {}
    local n, bad = 0, {}
    for _, p in ipairs(points) do
        local wx, wy, c = W:ToWorld(p[1], p[2], p[3])
        if wx and c == G.map then
            -- (round 25) a flight master's height: its CMaNGOS spawn (no spawn found: not pinned)
            local z = p[4]
            if not z and p.npc then
                local ez, how = W:EndZ(st, c, { npc = p.npc }, wx, wy)
                z = how == "npc" and ez or nil
            end
            if not z and p.door then z = WM.DoorZ(W, st, wx, wy, p, points) end
            local s = z and W:Snap(st, wx, wy, z)
            local l = s and G.layerOf[key(s.k, s.n)]
            if l then
                W.PG.grid(st, s.k)
                local gx, gy = W:Global(st, s.k, s.n)
                G.pins[p[5]] = (gx * G.GY + gy) * 4 + l
                n = n + 1
                if p.door then G.doorPins = (G.doorPins or 0) + 1 end
            elseif not (p.door and not z) then
                -- (a door with no height and nothing over it stays unpinned, as before: not a problem)
                bad[#bad + 1] = tostring(p[5]) .. ": no kept surface at its height"
            end
        end
    end
    return n, bad
end

-- (round 25, the user 2026-12-06: "for rouge step 44 on 1-20 horde it cant find the rainer in the cave, the arrow
-- wants me to go to the other side of a mounten") a door / cave mouth with no height whose spot has an open surface
-- (a hill, a roof top) over a roofed one (the cave / house floor): its way in ("inside" set) on the lowest roofed
-- surface under that open one (not the buried land under a city), its outer point on its cell's surface nearest
-- that (the floor outside the mouth, not the hill over it). Unpinned, a live walk to the Den's overhangs ended on the
-- hill over them. Spots with one surface, or no open surface over a roofed one, stay unpinned (as before).
function WM.DoorZ(W, st, wx, wy, p, points)
    local k, lc = W.PG.locate(st, wx, wy)
    if not k then return nil end
    local nodes = W:CellNodes(st, k, lc)
    if #nodes < 2 then return nil end
    if p.inside then
        local top
        for _, n in ipairs(nodes) do
            if not W:Roofed(st, k, n) and (not top or st.z[k][n + 1] > top) then top = st.z[k][n + 1] end
        end
        local best
        for _, n in ipairs(nodes) do
            local z = st.z[k][n + 1]
            if top and z < top - 6 and W:Roofed(st, k, n) and not W:Buried(st, k, n) and (not best or z < best) then best = z end
        end
        p.doorZ = best
        return best
    end
    -- the outer point: its way in's surface first (pinned above, the list is sorted with the way in resolved first
    -- by WM.Pins' two passes)
    local inZ
    for _, q in ipairs(points) do
        if q.inside and q.doorZ and q.inside == p.linkInside then inZ = q.doorZ break end
    end
    if not inZ then return nil end
    local best, bd
    for _, n in ipairs(nodes) do
        local d = math.abs(st.z[k][n + 1] - inZ)
        if not W:Buried(st, k, n) and (not bd or d < bd) then best, bd = st.z[k][n + 1], d end
    end
    -- only when that is not already the cell's highest surface (the hill over it): else nothing to fix
    local top = -1e9
    for _, n in ipairs(nodes) do top = math.max(top, st.z[k][n + 1]) end
    return (best and best < top - 6) and best or nil
end

-- (round 25, the user 2026-12-06: "it cant find the rainer in the cave, the arrow wants me to go to the other side of
-- a mounten") the shipped routes' NPC steps (talk, train, fly ...; not kill / loot spots): { map, x, y (0-100), npc }
-- from the compiled route rows "id|type|quest|npc|map|x|y|..." of every AllinOneGuide*\Routes\*.lua
WM.NPC_SKIP = { objective = true, kill = true, loot = true, collect = true, farm = true, ["goto"] = true, use = true,
    grind = true, ride = true }
function WM.RouteNpcs(root)
    local out, seen, files = {}, {}, {}
    -- the route files each pack addon's .toc loads
    for _, folder in ipairs({ "AllinOneGuide_Alliance", "AllinOneGuide_Horde", "AllinOneGuide" }) do
        local th = io.open(root .. "/" .. folder .. "/" .. folder .. "_Forever.toc", "rb")
        for line in (th and th:read("*a") or ""):gmatch("[^\r\n]+") do
            local f = line:match("^%s*(Routes[\\/][%w_%-]+%.lua)%s*$")
            if f then files[#files + 1] = root .. "/" .. folder .. "/" .. f:gsub("\\", "/") end
        end
        if th then th:close() end
    end
    for _, file in ipairs(files) do
        local fh = io.open(file, "rb")
        local src = fh and fh:read("*a") or ""
        if fh then fh:close() end
        for typ, npc, map, x, y in src:gmatch('"[^"|]*|(%a+)|[^|"]*|(%d+)|(%d+)|([%d.]+)|([%d.]+)|') do
            local sk = npc .. ":" .. map .. ":" .. x .. ":" .. y
            if not WM.NPC_SKIP[typ] and not seen[sk] then
                seen[sk] = true
                out[#out + 1] = { tonumber(map), tonumber(x), tonumber(y), tonumber(npc) }
            end
        end
    end
    return out
end

-- G.pins["npc:<id>"], ["npc:<id>/2"] ...: the surface of that NPC's CMaNGOS spawn nearest each route spot, only where
-- its cell has several surfaces (a cave under a hill, a house's floors; one surface needs no pin). LiveSearch's
-- LW.NpcPin picks the one within 2 cells of the step's spot; a spot further off keeps its old goal.
function WM.NpcPins(W, G, points)
    local st, n, count, byNode = G.st, 0, {}, {}
    G.pins = G.pins or {}
    for _, p in ipairs(points) do
        local wx, wy, c = W:ToWorld(p[1], p[2], p[3])
        if wx and c == G.map then
            -- the spawn nearest the spot (within 60 yd, as W:EndZ)
            local sp, bd
            for _, q in ipairs(W.db.byId[c] and W.db.byId[c][p[4]] or {}) do
                local d = math.sqrt((q.x - wx) ^ 2 + (q.y - wy) ^ 2)
                if d < 60 and (not bd or d < bd) then sp, bd = q, d end
            end
            local s = sp and W:Snap(st, sp.x, sp.y, sp.z)
            local l = s and G.layerOf[key(s.k, s.n)]
            local k, lc
            if sp then k, lc = W.PG.locate(st, sp.x, sp.y) end
            if l and k and #W:CellNodes(st, k, lc) >= 2 then
                W.PG.grid(st, s.k)
                local gx, gy = W:Global(st, s.k, s.n)
                local node = (gx * G.GY + gy) * 4 + l
                local id = p[4] .. ":" .. node
                if not byNode[id] then
                    byNode[id] = true
                    count[p[4]] = (count[p[4]] or 0) + 1
                    local i = count[p[4]]
                    G.pins[i == 1 and ("npc:" .. p[4]) or ("npc:" .. p[4] .. "/" .. i)] = node
                    n = n + 1
                end
            end
        end
    end
    return n
end

-- (B13 option A, 2026-12-14: walls-needed-camps - the hunt camps in a cave under a hill or under a cliff top, Loch
-- Modan 37.4,89.8, Feralas 55.0,32.3, Stranglethorn 48.9,4.5 ...: every one of their mobs stands on the LOWER surface,
-- the live walk went for the land surface on top) G.pins["s:<mob>@<uiMap>:<x>,<y>"] (x, y: the spot data's own 0.1 %
-- numbers, AllinOneGuide\Routes\Spots.lua) = the surface of that spot's CMaNGOS spawn (its height, within SPOT_NEAR yd),
-- only where the spot's cell has several surfaces and the spawn is not on the cell's ground layer (there the walk's
-- land goal is already right). Spots.lua hands it to the walk as the camp's pin: the walk ends on the mobs' floor.
WM.SPOT_NEAR = 12      -- yd: the CMaNGOS spawn this close to the spot is the spot's own
WM.SPOT_DZ = 6         -- yd: the surface found must be this close to the spawn's height
function WM.SpotPins(W, G, path)
    local fh = io.open(path, "rb")
    if not (fh and W.db) then if fh then fh:close() end return 0 end
    local src = fh:read("*a")
    fh:close()
    local st, n, seen = G.st, 0, {}
    G.pins = G.pins or {}
    for mob, map, list in src:gmatch("\n(%d+)@(%d+)\t([^\n]+)") do
        mob, map = tonumber(mob), tonumber(map)
        local spawns = nil
        for xs, ys in list:gmatch("(%d+),(%d+),%d+") do
            local pk = "s:" .. mob .. "@" .. map .. ":" .. xs .. "," .. ys
            if not seen[pk] then
                seen[pk] = true
                local wx, wy, c = W:ToWorld(map, tonumber(xs) / 10, tonumber(ys) / 10)
                if wx and c == G.map then
                    spawns = spawns or (W.db.byId[c] and W.db.byId[c][mob]) or {}
                    local sp, bd
                    for _, q in ipairs(spawns) do
                        local d = math.sqrt((q.x - wx) ^ 2 + (q.y - wy) ^ 2)
                        if d <= WM.SPOT_NEAR and (not bd or d < bd) then sp, bd = q, d end
                    end
                    local k, lc
                    if sp then k, lc = W.PG.locate(st, sp.x, sp.y) end
                    if k and #W:CellNodes(st, k, lc) >= 2 then
                        local s = W:Snap(st, sp.x, sp.y, sp.z)
                        local l = s and G.layerOf[key(s.k, s.n)]
                        -- (round 2, Feralas 54.1,32.5: the mobs' floor at z 142 is an SPF node with no way on at
                        -- all - a walk ended there leaves you nowhere to go) only a floor with a way to the land
                        if l and not W:Mainland(st, s.k, s.n) then l = nil end
                        if l then
                            W.PG.grid(st, s.k)
                            if abs(st.z[s.k][s.n + 1] - sp.z) <= WM.SPOT_DZ then
                                local gx, gy = W:Global(st, s.k, s.n)
                                local idx = gx * G.GY + gy
                                if l ~= G.ground[idx] then
                                    G.pins[pk] = idx * 4 + l
                                    n = n + 1
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return n
end

-- the connector points with a height, from packs-src\connectors (read with tools\connectors.lua)
function WM.ConnectorPoints(dir, toolsDir)
    local CC = assert(loadfile(toolsDir .. "/connectors.lua"))("--lib", toolsDir)
    local list = CC.LoadAll(dir)
    local out = {}
    for _, data in ipairs(list or {}) do
        local byId = {}
        for _, c in ipairs(data.connectors or {}) do byId[c.id] = c end
        for _, c in ipairs(data.connectors or {}) do
            if type(c.z) == "number" then out[#out + 1] = { c.map, c.x, c.y, c.z, c.id }
            elseif c.kind == "door" or c.kind == "cave" then
                -- (round 25) doors / cave mouths with no height: WM.DoorZ (the way in "inside", the outer point by
                -- the room of the way in it links to)
                local linkInside
                for _, l in ipairs(type(c.link) == "table" and c.link or {}) do
                    if byId[l] and byId[l].inside then linkInside = byId[l].inside break end
                end
                if c.inside or linkInside then
                    out[#out + 1] = { c.map, c.x, c.y, false, c.id, door = true, inside = c.inside, linkInside = linkInside }
                end
            end
        end
    end
    -- (round 12) and the travel legs' docks with a height (a zeppelin tower's platform: packs-src\travel\legs.lua
    -- `z`): pin "dock:<leg id>", the id TravelPick gives its dock aim
    local root = toolsDir .. "/.."
    local fn = loadfile(root .. "/packs-src/travel/travel.lua")
    local ok, t = pcall(fn or error)
    if ok and type(t) == "table" then
        for _, l in ipairs(t.legs or {}) do
            local d = l.dock
            if type(d) == "table" and type(d[5]) == "number" then out[#out + 1] = { d[1], d[2], d[3], d[5], "dock:" .. l.id } end
        end
        -- (round 25) the flight masters: pin "fp:<node>", the id TravelPick gives its flight master aim, on the
        -- surface of the flight master's own spawn height (CMaNGOS, W:EndZ in WM.Pins; z nil here). Orgrimmar's Doras
        -- stands on a tower top 52 yd over the ground under it: unpinned, the walk led to the tower's foot.
        for _, f in ipairs(t.fp or {}) do
            if type(f.node) == "number" and type(f.npc) == "number" and f.map and f.x and f.y then
                out[#out + 1] = { f.map, f.x, f.y, false, "fp:" .. f.node, npc = f.npc }
            end
        end
    end
    table.sort(out, function(a, b) return a[5] < b[5] end)
    -- (round 25) the ways in first: WM.DoorZ places an outer point by its way in's surface
    local ins, rest = {}, {}
    for _, p in ipairs(out) do if p.door and p.inside then ins[#ins + 1] = p else rest[#rest + 1] = p end end
    for _, p in ipairs(rest) do ins[#ins + 1] = p end
    return ins
end

-- ------------------------------------------------------------------ command line
local function Main(args)
    local spf, cache, outDir = args[1], args[2], args[3]
    if not (spf and cache and outDir) then
        print("usage: luajit walkmap.lua <SPF folder> <cache folder> <out folder> [--maps 0,1] [--box map,x0,y0,x1,y1]")
        return 2
    end
    local maps, box = { 0, 1 }, nil
    local pinDir = "packs-src/connectors"
    for i = 4, #args do
        if args[i] == "--pins" then pinDir = args[i + 1]
        elseif args[i] == "--maps" then
            maps = {}
            for m in args[i + 1]:gmatch("%d+") do maps[#maps + 1] = tonumber(m) end
        elseif args[i] == "--box" then
            box = {}
            for v in args[i + 1]:gmatch("[%-%d%.]+") do box[#box + 1] = tonumber(v) end
        end
    end
    local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
    local SW = assert(loadfile(here .. "/spfwalk.lua"))()
    -- (round 25) the CMaNGOS dump (GPL) for the flight masters' spawn heights (fp pins); --sql <file> (no
    -- default); without it the flight masters are not pinned (a WARN each)
    local sql = nil
    for i = 4, #args do if args[i] == "--sql" then sql = args[i + 1] end end
    do
        local fh = sql and io.open(sql, "rb")
        if fh then fh:close() else sql = nil end
    end
    local W = assert(SW.Open({ spf = spf, cache = cache, sql = sql }))
    -- (phase 7) env AOG_WM_GROUNDFIX=<file>: every cell whose ground became its lowest open-air surface
    -- ("map x y z(layer 0) z(ground)" a line), to check each city / multi-floor place
    if os.getenv("AOG_WM_GROUNDFIX") then WM.groundFixOut = io.open(os.getenv("AOG_WM_GROUNDFIX"), "wb") end
    local version
    do
        local fh = io.open(spf .. "/ShortestPathForever.toc", "rb")
        version = fh and fh:read("*a"):match("## Version:%s*(%S+)")
        if fh then fh:close() end
    end
    -- (round 12) the cities whose streets SPF's ceiling data roofs (rooms with openRoofs): WM.Street
    do
        local CC = assert(loadfile(here .. "/../connectors.lua"))("--lib", here .. "/..")
        for _, data in ipairs(CC.LoadAll(pinDir) or {}) do
            for _, r in ipairs(data.rooms or {}) do
                if r.openRoofs and type(r.poly) == "table" then WM.streetRooms[#WM.streetRooms + 1] = { map = r.map, poly = r.poly } end
            end
        end
        WM.ST = assert(loadfile(here .. "/streets.lua"))()
        WM.streets = WM.ST.Load(W, CC.LoadAll(pinDir))
        print(("street rooms (openRoofs): %d, street lines %d"):format(#WM.streetRooms, WM.streets.lines))
    end
    for _, map in ipairs(maps) do
        local b = box and box[1] == map and { box[2], box[3], box[4], box[5] } or nil
        if not box or b then
            local G = WM.Extract(W, map, b, function(s) io.stderr:write(s, "\n") end)
            local pins, bad = WM.Pins(W, G, WM.ConnectorPoints(pinDir, here .. "/.."))
            for _, s in ipairs(bad) do print("WARN pin " .. s) end
            print(("map %d: %d pins (connector points with a height)"):format(map, pins))
            if W.db then
                print(("map %d: %d NPC pins (the shipped routes' NPCs on a cell with several surfaces)"):format(map,
                    WM.NpcPins(W, G, WM.RouteNpcs(here .. "/../.."))))
                print(("map %d: %d spot pins (hunt spawn spots off their cell's ground layer: a cave floor, under a cliff top)"):format(map,
                    WM.SpotPins(W, G, here .. "/../../AllinOneGuide/Routes/Spots.lua")))
            end
            local tiles, bytes, uniform = WM.Encode(G)
            -- round trip
            for k, t in pairs(tiles) do
                local dec = WM.DecodeTile(t, G.C)
                local kx, ky = floor(k / G.ny), k % G.ny
                local i = 0
                for lx = 0, G.C - 1 do for ly = 0, G.C - 1 do
                    i = i + 1
                    assert(dec[i] == WM.Value(G, kx * G.C + lx, ky * G.C + ly), "round trip " .. k)
                end end
            end
            for k, s in pairs(G.layers or {}) do
                local kx, ky = floor(k / G.ny), k % G.ny
                for lc, r in pairs(WM.DecodeLayers(s)) do
                    local gx, gy = kx * G.C + floor(lc / G.C), ky * G.C + lc % G.C
                    local L, up, _, g, x = WM.Record(G, gx, gy)
                    assert(L == r.L and up == r.up and g == r.g, "layer round trip " .. k)
                    assert(table.concat(x or {}, ",") == table.concat(r.x or {}, ","), "drop step round trip " .. k)
                    local idx = gx * G.GY + gy
                    for l = 1, L - 1 do
                        assert(r[l][1] == G.lk[idx * 4 + l] and r[l][2] == (G.ln[idx * 4 + l] or 0), "layer round trip " .. k)
                    end
                end
            end
            local path = outDir .. "/WalkMap" .. map .. ".lua"
            WM.Write(path, G, tiles, version)
            do   -- (which squares need a height is read off the written map: a second write, with them)
                local GR, M = WM.Reader(path, here .. "/../..", map)
                local n
                G.heights, n = WM.Heights(W, G, GR, M)
                print(("map %d: heights of %d squares"):format(map, n))
                WM.Write(path, G, tiles, version)
            end
            print(("map %d: %d tiles (%d uniform), ~%d KB (layers %d KB, %d cells with several), islands dropped %d cells -> %s"):format(map,
                (function() local n = 0 for _ in pairs(tiles) do n = n + 1 end return n end)(), uniform, floor(bytes / 1024),
                floor((G.layerBytes or 0) / 1024), G.multi or 0, G.dropped or 0, path))
        end
    end
    if WM.groundFixOut then WM.groundFixOut:close() end
    return 0
end

if arg and arg[0] and arg[0]:match("walkmap%.lua$") then os.exit(Main(arg)) end
return WM
