-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The live walk's search (smart walk live, 2026-12-04): tile reader, floor tracker, A* walk search, straightening and
-- the frame driver of the guide's Engine\LiveWalk.lua. It ships in this load-on-demand addon with the walking map
-- (loaded first, before WalkMap0/1.lua), so its code is only read when the arrow needs the map, never at login.
-- The guide hands it its LiveWalk table and namespace through AllinOneGuide.RegisterWalkSearch.
-- (round 13) this addon's own namespace: Danger.lua puts the danger data there (WM.danger)
local _, WM = ...
local A = AllinOneGuide
if not (A and A.RegisterWalkSearch) then return end
A.RegisterWalkSearch(function(LW, ns)
local floor, sqrt, abs, byte, huge, find = math.floor, math.sqrt, math.abs, string.byte, math.huge, string.find
local GROUND, ROAD, WATER, ROOF = 1, 2, 3, 4
-- the 8 ways out of a cell (d = 1..8); a surface's steps: 3 bits a way (8 ^ (d - 1)): 0 = none, t + 1 = onto layer t
-- of that next cell (the one nearest in height: where you land walking that way)
local FX, FY = { 1, 0, 1, -1, -1, 0, -1, 1 }, { 0, 1, 1, 1, 0, -1, -1, -1 }
local P2 = {}
for i = 0, 40 do P2[i] = 2 ^ i end
local P8 = {}
for d = 1, 8 do P8[d] = 8 ^ (d - 1) end
local function Bit(v, b) return floor(v / P2[b]) % 2 == 1 end
local DIR = {}
for d = 1, 8 do DIR[(FX[d] + 1) * 3 + FY[d] + 1] = d end

-- the 88-letter alphabet of tools\import\walkmap.lua: printable ASCII from '#' on, without '[', '\' and ']'
local LET = {}
do
    local i = 0
    for c = 35, 126 do
        if c ~= 91 and c ~= 92 and c ~= 93 and i < 88 then LET[c] = i i = i + 1 end
    end
end
local ESC = 87
-- layer 0's steps from its 2-D value (8 bits: onto layer 0) and from a record's "up" part (8 ways x 2 bits, layers 1-3)
local MAINF, UPF = {}, {}
for m = 0, 255 do
    local f = 0
    for d = 1, 8 do if Bit(m, d - 1) then f = f + P8[d] end end
    MAINF[m] = f
end
local function Up(u)
    local f = UPF[u]
    if f then return f end
    f = 0
    for d = 1, 8 do
        local t = floor(u / P2[(d - 1) * 2]) % 4
        if t > 0 then f = f + (t + 1) * P8[d] end
    end
    UPF[u] = f
    return f
end

local function Num(v) return type(v) == "number" and v == v end

-- ------------------------------------------------------------------ tiles
local function Digits(s, pos, n)
    local v = 0
    for i = 0, n - 1 do v = v * 88 + (LET[byte(s, pos + i)] or 0) end
    return v
end

-- An unpacked tile's layer 0: a string of C * C palette entries (one letter each, two when the palette is bigger
-- than 256) and the palette (entry -> value), a number (the whole tile one value) or false (none).
local CH = {}
for i = 0, 255 do CH[i] = string.char(i) end
local function Unpack(s, C)
    if type(s) == "number" then return s end
    if type(s) ~= "string" then return false end
    local h = LET[byte(s, 1)]
    if not h then return false end
    local out, n = {}, 0
    local pal = {}
    if h == ESC then
        -- wide: runs of (entry, length - 1)
        local P = Digits(s, 2, 2)
        for i = 1, P do pal[i - 1] = Digits(s, 2 + 2 * i, 2) end
        local two = P > 256
        local pos, len = 4 + 2 * P, #s
        while pos + 2 <= len do
            local e = Digits(s, pos, 2)
            local c = two and (CH[floor(e / 256)] .. CH[e % 256]) or CH[e]
            n = n + 1 out[n] = c:rep((LET[byte(s, pos + 2)] or 0) + 1)
            pos = pos + 3
        end
        local t = table.concat(out)
        if #t ~= C * C * (two and 2 or 1) then return false end
        return t, pal, two
    end
    local P = h
    for i = 1, P do pal[i - 1] = Digits(s, 2 * i, 2) end
    local last = CH[0]
    local pos, len = 2 + 2 * P, #s
    while pos <= len do
        local c = LET[byte(s, pos)] or 0
        if c < P then
            last = CH[c]
            n = n + 1 out[n] = last
            pos = pos + 1
        else
            local r
            if c < ESC then r = c - P + 1 pos = pos + 1
            else r = (LET[byte(s, pos + 1)] or 0) * 88 + (LET[byte(s, pos + 2)] or 0) pos = pos + 3 end
            n = n + 1 out[n] = last:rep(r)
        end
    end
    local t = table.concat(out)
    if #t ~= C * C then return false end
    return t, pal, false
end
LW.Unpack = Unpack

-- the records of a tile's cells with several layers: local cell -> position of the record's header in s
-- (format 3: the gap to the record before, 1 letter, or ESC + the cell in 2; the header (layers - 1) + 4 x up + 8 x
-- ground layer; the up part 3 letters; 3 letters per layer above 0; with layers above 0 one letter of their kinds)
local function Records(s)
    if type(s) ~= "string" then return nil end
    local pos, len, at, last = 1, #s, {}, -1
    while pos < len do
        local gap = LET[byte(s, pos)]
        if not gap then return nil end
        local lc
        if gap == ESC then lc = Digits(s, pos + 1, 2) pos = pos + 3
        else lc = last + 1 + gap pos = pos + 1 end
        last = lc
        local h = LET[byte(s, pos)]
        if not h then return nil end
        at[lc] = pos
        local L = h % 4
        pos = pos + 1 + (floor(h / 4) % 2 == 1 and 3 or 0) + 3 * L + (L > 0 and 1 or 0)
        -- (round 19) extra drop steps: a count, 2 letters each
        if h >= 32 then pos = pos + 1 + 2 * (LET[byte(s, pos)] or 0) end
    end
    return at
end

local function Tile(cont, D, k)
    local id = cont * 1e6 + k
    LW.useClock = LW.useClock + 1
    local t = LW.tiles[id]
    if t ~= nil then
        LW.used[id] = LW.useClock
        return t
    end
    local m, pal, two = Unpack(D.tiles[k], D.C)
    local s = D.layers and D.layers[k]
    t = { m = m, pal = pal, two = two, s = s, at = s and Records(s) or nil }
    LW.stats.decoded = LW.stats.decoded + 1
    if LW.tileCount >= LW.TILE_MAX then
        -- drop the least recently used quarter
        local list = {}
        for key in pairs(LW.tiles) do list[#list + 1] = key end
        -- (ties by key: the same tiles dropped whatever pairs() order this session has)
        table.sort(list, function(a, b)
            local ua, ub = LW.used[a] or 0, LW.used[b] or 0
            if ua ~= ub then return ua < ub end
            return tostring(a) < tostring(b)
        end)
        for i = 1, floor(#list / 4) + 1 do
            LW.tiles[list[i]], LW.used[list[i]] = nil, nil
            LW.tileCount = LW.tileCount - 1
        end
    end
    LW.tiles[id], LW.used[id] = t, LW.useClock
    LW.tileCount = LW.tileCount + 1
    return t
end

-- A reader for one continent: Cell(gx, gy) -> layer 0 value (kind * 256 + its 8 steps onto layer 0; below 256 =
-- blocked, 0 off the map), and the cell's layer record (string, position) when it has one.
local function Reader(cont)
    local D = LW.raw[cont]
    if not D then return nil end
    local C, ny, GX, GY = D.C, D.ny, D.GX, D.GY
    local lastK, lastT = -1, nil
    return function(gx, gy)
        if gx < 0 or gy < 0 or gx >= GX or gy >= GY then return 0 end
        local k = floor(gx / C) * ny + floor(gy / C)
        local t
        if k == lastK then t = lastT
        else t = Tile(cont, D, k) lastK, lastT = k, t end
        local m = t.m
        if not m then return 0 end
        local lc = (gx % C) * C + gy % C
        local v
        if type(m) == "number" then v = m
        elseif t.two then v = t.pal[byte(m, 2 * lc + 1) * 256 + byte(m, 2 * lc + 2)]
        else v = t.pal[byte(m, lc + 1)] end
        local at = t.at
        if at then
            local pos = at[lc]
            if pos then return v, t.s, pos end
        end
        return v
    end, D
end
LW.Reader = Reader

-- cell of a world point; world point of a cell's middle
function LW.Cell(D, wx, wy) return floor((wx - D.x0) / D.cs), floor((wy - D.y0) / D.cs) end
function LW.Mid(D, gx, gy) return D.x0 + (gx + 0.5) * D.cs, D.y0 + (gy + 0.5) * D.cs end

-- ------------------------------------------------------------------ layers
-- number of layers of a cell (0 = blocked)
local function NL(V, gx, gy)
    local v, s, pos = V(gx, gy)
    if v < 256 then return 0 end
    if s then return (LET[byte(s, pos)] or 0) % 4 + 1 end
    return 1
end
LW.NL = NL
-- where layer l's letters start in a record (l = layers: the kinds letter)
local function At(s, pos, l)
    return pos + 1 + (floor((LET[byte(s, pos)] or 0) / 4) % 2 == 1 and 3 or 0) + 3 * (l - 1)
end
-- kind of layer l
local function Kind(V, gx, gy, l)
    local v, s, pos = V(gx, gy)
    if l == 0 or not s then return floor(v / 256) end
    local L = (LET[byte(s, pos)] or 0) % 4 + 1
    return floor((LET[byte(s, At(s, pos, L))] or 0) / P2[2 * (l - 1)]) % 4 + 1
end
LW.Kind = Kind
-- the ground layer of a cell (the one on the land itself: where a player most likely stands)
local function Ground(V, gx, gy)
    local _, s, pos = V(gx, gy)
    if not s then return 0 end
    return floor((LET[byte(s, pos)] or 0) / 8) % 4
end
LW.Ground = Ground
-- a layer's steps, base 5 a way (0 none, t + 1) -> 3 bits a way (P8): 4 ways at a time
local B5 = {}
for v = 0, 624 do
    local f, x = 0, v
    for d = 1, 4 do f = f + (x % 5) * P8[d] x = floor(x / 5) end
    B5[v] = f
end
-- the steps out of layer l (3 bits a way, see P8)
-- (2nd / 3rd: the cell's record string and position, when it has extra drop steps)
local function Links(V, gx, gy, l)
    local v, s, pos = V(gx, gy)
    if v < 256 then return 0 end
    local h = s and LET[byte(s, pos)] or 0
    local xs = h >= 32 and s or nil
    if l == 0 then
        local f = MAINF[v % 256]
        if floor(h / 4) % 2 == 1 then f = f + Up(Digits(s, pos + 1, 3)) end
        return f, xs, pos
    end
    if not s then return 0 end
    local b = Digits(s, At(s, pos, l), 3)
    return B5[b % 625] + B5[floor(b / 625)] * 4096, xs, pos
end
LW.Links = Links
-- (round 19) a cell's extra one-way drop steps (FORMAT.md s11: onto a surface of the next cell under the one its
-- layer's own step that way lands on): calls fn(d, target layer) for those out of layer l
local function Drops(s, pos, l, fn)
    local h = LET[byte(s, pos)] or 0
    local L = h % 4 + 1
    local q = At(s, pos, L) + (L > 1 and 1 or 0)
    for j = 0, (LET[byte(s, q)] or 0) - 1 do
        local e = Digits(s, q + 1 + 2 * j, 2)
        if floor(e / 32) == l then fn(floor(e / 4) % 8 + 1, e % 4) end
    end
end

-- the layers of (tx, ty) one step from (gx, gy) layer l reaches (a 4-bit set); 0 when none / not next to it.
-- drops: also the cell's one-way drop steps that way (only the search and a path's own drop use them, never a
-- straight-line check: a line that goes over an edge the search didn't take leads you off it unmarked)
local function LinkTo(V, gx, gy, l, tx, ty, drops)
    local dx, dy = tx - gx, ty - gy
    if abs(dx) > 1 or abs(dy) > 1 then return 0 end
    local d = DIR[(dx + 1) * 3 + dy + 1]
    if not d then return 0 end
    local f, s, pos = Links(V, gx, gy, l)
    local t = floor(f / P8[d]) % 8
    local set = t > 0 and P2[t - 1] or 0
    if s and drops then
        Drops(s, pos, l, function(d2, tl)
            if d2 == d and floor(set / P2[tl]) % 2 == 0 then set = set + P2[tl] end
        end)
    end
    return set
end
LW.LinkTo = LinkTo

-- the nodes you can step to from (gx, gy) layer l: calls fn(nx, ny, nl, diagonal)
-- A diagonal step only past two cells with ground (no corner cut past a wall: a player isn't a point).
LW.DIAG_ONE = true
-- (round 19) yards: an open-air goal reached on another surface of its cell than its land costs this much more
-- (Start's `land`, job.goalG)
LW.GOAL_OFF = 200
-- (round 23) a goal over water with a dry surface in its cell is on that surface (Start; a dock's pier)
LW.WATER_GOAL = true
-- (round 19) yards: a drop step (off an edge, no way back up) costs this much more than walking - taken only where
-- it saves a real way round (Stormwind's canal), not to cut a corner (off Auberdine's pier into the sea under it)
LW.DROP_COST = 40
local function Hop(V, gx, gy, d, tl, fn, drop)
    local dx, dy = FX[d], FY[d]
    local nx, ny = gx + dx, gy + dy
    local diag = dx ~= 0 and dy ~= 0
    if not diag then fn(nx, ny, tl, diag, drop)
    else
        -- (round 17, DIAG_ONE: one corner cell with ground is enough - a ridge path up a slope with nothing
        -- walkable on one side, Eastern Plaguelands 11.1,43.7; both sides empty stays shut)
        local a, b = NL(V, nx, gy) > 0, NL(V, gx, ny) > 0
        if (a and b) or (LW.DIAG_ONE and (a or b)) then fn(nx, ny, tl, diag, drop) end
    end
end
local function Each(V, gx, gy, l, fn)
    local f, xs, pos = Links(V, gx, gy, l)
    if f ~= 0 then
        for d = 1, 8 do
            local t = floor(f / P8[d]) % 8
            if t > 0 then Hop(V, gx, gy, d, t - 1, fn) end
        end
    end
    -- (round 19) and the cell's extra drop steps out of this layer
    -- (fn's 5th argument true: a drop - you step off an edge onto the surface under the one you'd walk on)
    if xs then Drops(xs, pos, l, function(d, tl) Hop(V, gx, gy, d, tl, fn, true) end) end
end
LW.Each = Each

-- node id <-> cell and layer
local function Id(GY, gx, gy, l) return (gx * GY + gy) * 4 + l end
local function Split(GY, id)
    local c = floor(id / 4)
    return floor(c / GY), c % GY, id % 4
end
LW.Id, LW.Split = Id, Split
-- which surface of a cell a walk tries first when it can't tell (lower = first): the ground, then by layer
-- (round 17: water after every dry surface of the cell - off a boat onto Auberdine's pier the walk started in the
-- sea under it and swam 220 yd)
local function Prio(V, GY, id)
    local x, y, l = Split(GY, id)
    local wet = 0
    if Kind(V, x, y, l) == WATER then
        for o = 0, NL(V, x, y) - 1 do
            if o ~= l and Kind(V, x, y, o) ~= WATER then wet = 8 break end
        end
    end
    if l == Ground(V, x, y) then return wet end
    return 1 + l + wet
end
LW.Prio = Prio

-- nearest cell with ground within SNAP of (gx, gy) (the cell itself first)
local function Snap(V, gx, gy)
    if NL(V, gx, gy) > 0 then return gx, gy end
    local best, bx, by
    for r = 1, LW.SNAP do
        for dx = -r, r do for dy = -r, r do
            if math.max(abs(dx), abs(dy)) == r and NL(V, gx + dx, gy + dy) > 0 then
                local d = dx * dx + dy * dy
                if not best or d < best then best, bx, by = d, gx + dx, gy + dy end
            end
        end end
        if best then return bx, by end
    end
    return nil
end

-- The roofed surfaces of the building round node (gx, gy, l) (cells next to each other with a roofed layer, at most
-- BUILDING cells, within BUILDING_R cells of it) into set; none when the node isn't roofed.
LW.BUILDING = 300
LW.BUILDING_R = 4
-- a goal under a roof: its roofed area this far round (cells, r) is the place you are going into (a cave, a canyon
-- with a roof: Orgrimmar's Cleft of Shadow; the walk went 300 yd round the city to stay out of it)
LW.GOAL_R = 20
LW.GOAL_CELLS = 3000
LW.goalRoofs, LW.goalRoofOrder = {}, {}
function LW.Building(V, GY, gx, gy, l, set, r, cap)
    if Kind(V, gx, gy, l) ~= ROOF then return end
    r = r or LW.BUILDING_R
    local q, n, qi = { { gx, gy } }, 1, 1
    local seen = { [gx * GY + gy] = true }
    set[Id(GY, gx, gy, l)] = true
    cap = cap or LW.BUILDING
    while qi <= n and n < cap do
        local c = q[qi] qi = qi + 1
        for dx = -1, 1 do for dy = -1, 1 do
            local x, y = c[1] + dx, c[2] + dy
            local cid = x * GY + y
            if not seen[cid] and abs(x - gx) <= r and abs(y - gy) <= r then
                seen[cid] = true
                local any = false
                for lb = 0, NL(V, x, y) - 1 do
                    if Kind(V, x, y, lb) == ROOF then set[Id(GY, x, y, lb)] = true any = true end
                end
                if any then n = n + 1 q[n] = { x, y } end
            end
        end end
    end
end

-- ------------------------------------------------------------------ where you stand (several levels)
-- The surfaces you may stand on, followed from read to read: a surface stays possible while the map has a step from
-- it to the cell you reached (within the box round both cells); none left, a jump, another continent: all of the
-- cell's again. indoors (the game's flag) picks the roofed ones (true) or the open ones (false) when there are both.
local function Reach(V, GY, nodes, ox, oy, gx, gy)
    local depth = math.max(abs(gx - ox), abs(gy - oy)) + 1
    local x0, x1 = math.min(ox, gx) - 1, math.max(ox, gx) + 1
    local y0, y1 = math.min(oy, gy) - 1, math.max(oy, gy) + 1
    local seen, q, found = {}, {}, {}
    for _, id in ipairs(nodes) do
        if not seen[id] then seen[id] = true q[#q + 1] = { id, 0 } end
    end
    local head = 1
    while q[head] do
        local id, dep = q[head][1], q[head][2]
        head = head + 1
        local x, y, l = Split(GY, id)
        if x == gx and y == gy then found[#found + 1] = id end
        if dep < depth then
            Each(V, x, y, l, function(nx, ny, nl)
                if nx >= x0 and nx <= x1 and ny >= y0 and ny <= y1 then
                    local nid = Id(GY, nx, ny, nl)
                    if not seen[nid] then seen[nid] = true q[#q + 1] = { nid, dep + 1 } end
                end
            end)
        end
    end
    return found
end

-- The surfaces you reach walking the straight line from (ax, ay) to (bx, by) (cell units) from nodes: each cell the
-- line enters is stepped onto from the one before by the map's own steps (right through a corner: past either side
-- cell or straight across). nil when the line jumps a cell (a fast move); {} when no step leads along it.
local function Trace(V, GY, nodes, ax, ay, bx, by)
    local dx, dy = bx - ax, by - ay
    local n = math.max(1, math.ceil(sqrt(dx * dx + dy * dy) * 4))
    local px, py = floor(ax), floor(ay)
    local cur = nodes
    local function Step(list, tx, ty, out, seen)
        for _, id in ipairs(list) do
            local x, y, l = Split(GY, id)
            local ts = LinkTo(V, x, y, l, tx, ty)
            for t = 0, 3 do
                local nid = Id(GY, tx, ty, t)
                if Bit(ts, t) and not seen[nid] then seen[nid] = true out[#out + 1] = nid end
            end
        end
    end
    for i = 1, n do
        local cx, cy = floor(ax + dx * i / n), floor(ay + dy * i / n)
        if cx ~= px or cy ~= py then
            if abs(cx - px) > 1 or abs(cy - py) > 1 then return nil end
            local out, seen = {}, {}
            Step(cur, cx, cy, out, seen)
            if cx ~= px and cy ~= py then
                local a, b = {}, {}
                Step(cur, cx, py, a, {})
                Step(a, cx, cy, out, seen)
                Step(cur, px, cy, b, {})
                Step(b, cx, cy, out, seen)
            end
            if #out == 0 then return out end
            cur, px, py = out, cx, cy
        end
    end
    return cur
end

local function Pick(V, GY, nodes, indoors)
    if indoors == nil or #nodes < 2 then return nodes end
    local out = {}
    for _, id in ipairs(nodes) do
        local x, y, l = Split(GY, id)
        if (Kind(V, x, y, l) == ROOF) == (indoors == true) then out[#out + 1] = id end
    end
    if #out == 0 then return nodes end
    return out
end

-- (round 11) a whole city under the land (the Undercity under Lordaeron's ruins, Ironforge inside its mountain): you
-- never stand on the land over it, so a cell's land surface is no start there while it has another
local function NoGround(V, GY, nodes)
    local out = {}
    for _, id in ipairs(nodes) do
        local x, y, l = Split(GY, id)
        if l ~= Ground(V, x, y) or NL(V, x, y) < 2 then out[#out + 1] = id end
    end
    if #out == 0 then return nodes end
    return out
end

-- (round 25, the user 2026-12-06: "it cant find the rainer in the cave, the arrow wants me to go to the other side of
-- a mounten") the walk map's pin of NPC npc's spawn within 2 cells of (wx, wy) ("npc:<id>", "npc:<id>/2" ...: the
-- surface it stands on, CMaNGOS height, only where its cell has several), or nil
LW.NPC_PINS = 8
function LW.NpcPin(cont, npc, wx, wy)
    if not (cont and tonumber(npc) and wx and wy) then return nil end
    local V, D = Reader(cont)
    if not (V and type(D.pins) == "table") then return nil end
    local gx, gy = LW.Cell(D, wx, wy)
    for i = 1, LW.NPC_PINS do
        local key = i == 1 and ("npc:" .. npc) or ("npc:" .. npc .. "/" .. i)
        local node = D.pins[key]
        if type(node) ~= "number" then return nil end
        local px, py = Split(D.GY, node)
        if math.max(abs(px - gx), abs(py - gy)) <= 2 then return key end
    end
    return nil
end

-- (B13) the node an NPC is pinned on in cell (gx, gy) (walk map pins "npc:<id>"; nil = none, or NPCs of that cell on
-- different surfaces)
-- (off: offline tester 20261213-193654-1afc, arrow set 378 off vs 380 on, spot walls 489 vs 487 - no gain; kept for a later look)
LW.NPC_COLD = false
function LW.NpcCell(D, gx, gy)
    if type(D.pins) ~= "table" then return nil end
    local idx = D.npcCells
    if not idx then
        idx = {}
        for id, node in pairs(D.pins) do
            if type(id) == "string" and id:sub(1, 4) == "npc:" and type(node) == "number" then
                local c = floor(node / 4)
                if idx[c] == nil then idx[c] = node elseif idx[c] ~= node then idx[c] = false end
            end
        end
        for c, node in pairs(idx) do if node == false then idx[c] = nil end end
        D.npcCells = idx
    end
    return idx[gx * D.GY + gy]
end

-- (round 13) the node of a ride's platform pinned in cell (gx, gy) (walk map pins "dock:<leg>"), or nil
function LW.DockPin(D, gx, gy)
    if type(D.pins) ~= "table" then return nil end
    local idx = D.dockCells
    if not idx then
        idx = {}
        -- (round 17: a lift's landings too - off the Thunder Bluff lift the tracker started on the land under the
        -- mesa; two landings of one cell, a lift straight up and down, say nothing)
        for id, node in pairs(D.pins) do
            if type(id) == "string" and (id:sub(1, 5) == "dock:" or id:find("-lift-", 1, true)) and type(node) == "number" then
                local c = floor(node / 4)
                if idx[c] == nil then idx[c] = node elseif idx[c] ~= node then idx[c] = false end
            end
        end
        for c, node in pairs(idx) do if node == false then idx[c] = nil end end
        D.dockCells = idx
    end
    return idx[gx * D.GY + gy]
end

-- (round 13) are you on the surface of walk map node `node` (a live point's cell + layer; a pinned goal)? From the
-- floor tracker: in that cell, when it is one of the surfaces followed; in a cell next to it, when one of them steps
-- onto it. nil = can't tell (no map, nothing followed, another continent, farther, or a cell with one surface).
function LW.OnSurface(cont, node)
    local D = LW.raw[cont]
    local h = LW.here
    if not (D and type(node) == "number" and h and h.cont == cont) then return nil end
    LW.readers = LW.readers or {}
    local V = LW.readers[cont]
    if not V then V = Reader(cont) LW.readers[cont] = V end
    if not V then return nil end
    local GY = D.GY
    local nx, ny, nl = Split(GY, node)
    if NL(V, nx, ny) < 2 then return nil end
    if h.gx == nx and h.gy == ny then
        for _, id in ipairs(h.nodes) do if id == node then return true end end
        return false
    end
    if math.max(abs(h.gx - nx), abs(h.gy - ny)) > 1 then return nil end
    for _, id in ipairs(h.nodes) do
        local x, y, l = Split(GY, id)
        local ts = LinkTo(V, x, y, l, nx, ny)
        if ts and ts ~= 0 and Bit(ts, nl) then return true end
    end
    return false
end

-- (round 16) do you stand over the land (a tower's platform, its ramp)? true when the floor tracker follows only
-- surfaces other than the land of a cell with several; nil = can't tell (no map, nothing followed, one surface)
function LW.Upper(cont)
    local D = LW.raw[cont]
    local h = LW.here
    if not (D and h and h.cont == cont and h.nodes and h.nodes[1]) then return nil end
    local V = LW.readers and LW.readers[cont]
    if not V then return nil end
    if NL(V, h.gx, h.gy) < 2 then return nil end
    local g = Ground(V, h.gx, h.gy)
    for _, id in ipairs(h.nodes) do
        local _, _, l = Split(D.GY, id)
        if l == g then return false end
    end
    return true
end

-- (round 21) the floor tracker follows only the pinned surface of one of these docks ({ ["dock:<leg>"] = true }):
-- you are on the platform. Upper can't say so where the platform is the cell's land surface (the Durotar tower's
-- Grom'gol dock: off that zeppelin the arrow walked down the spiral by itself, not along its measured ramp)
function LW.AtPin(cont, pins)
    local D, h = LW.raw[cont], LW.here
    if not (D and h and h.cont == cont and type(D.pins) == "table" and type(pins) == "table") then return nil end
    -- (2026-12-07, phase 7: level by continuity) the level you are taken to be on: on a pinned dock's platform when
    -- that surface leads from the pin to your cell within PIN_NEAR cells (the platform is wider than its pin's cell:
    -- off the Durotar zeppelin 2 cells from the pin, the arrow led straight off the edge, not down the ramp)
    local one = (LW.LEVEL and h.level) or (h.nodes and #h.nodes == 1 and h.nodes[1]) or nil
    if not one then return nil end
    local V = LW.readers and LW.readers[cont]
    for pin in pairs(pins) do
        local node = D.pins[pin]
        if node == one then return true end
        if V and type(node) == "number" and LW.PIN_NEAR then
            local px, py = Split(D.GY, node)
            if math.max(abs(px - h.gx), abs(py - h.gy)) <= LW.PIN_NEAR then
                for _, id in ipairs(Reach(V, D.GY, { node }, px, py, h.gx, h.gy)) do
                    if id == one then return true end
                end
            end
        end
    end
    return nil
end

-- (2026-12-07, steady arrow phase 5: level by continuity; Orgrimmar 40-50, the start areas' upper floors) The game
-- gives no height. The tracker keeps every surface you may stand on (h.nodes), and ONE level it takes you to be on
-- (h.level, one of them): the walk is planned from that level only. The level moves only along the map's own steps
-- from the cell before (a ramp, stairs, a door's step), never re-guessed from where you stand. It is corrected (h.gen
-- + 1: the steady arrow builds its chain again) only when the walk shows it can't be yours: no step of that level
-- leads along the line you walked, or the indoors flag has said the other thing for LEVEL_FLAG reads in a row while a
-- surface that fits it is followed. Cold (login, reload, a hearth): the likeliest (the flag's kind, then the land).
LW.LEVEL = true
LW.LEVEL_FLAG = 4
LW.DOCK_NEAR = true   -- (phase 7) a cold start beside a ride's pinned platform starts on that platform ...
LW.PIN_NEAR = 2       -- ... within this many cells (also LW.AtPin: your level is that platform's surface)
LW.DOCK_NEAR_ARRIVE = true   -- (routing H) ... only arriving from afar (LW.Here; base switch DOCK_NEAR_ARRIVE=0)
local function Likely(V, GY, nodes, indoors)
    local best, bp
    for _, id in ipairs(Pick(V, GY, nodes, indoors)) do
        local p = Prio(V, GY, id)
        if not best or p < bp or (p == bp and id < best) then best, bp = id, p end
    end
    return best
end
-- the level on from `level` into the new cell (one of `nodes` when it can): the same kind first, then Prio
local function Follow(V, GY, level, list, nodes, strict, cont)
    if not list or #list == 0 then return nil end
    local in_ = {}
    for _, id in ipairs(nodes) do in_[id] = true end
    local lx, ly, ll = Split(GY, level)
    local kind = Kind(V, lx, ly, ll)
    -- (where the walk you follow goes: at a fork - the foot of a ramp, stairs off a street - you took the way the arrow
    -- led; LW.prefer = the walk the arrow follows, set by the steady arrow)
    local walk = LW.prefer
    if walk and walk.cont ~= cont then walk = nil end
    local on = walk and walk.cells and walk.onSet
    if walk and walk.cells and not on then
        on = {}
        for _, id in ipairs(walk.cells) do on[id] = true end
        walk.onSet = on
    end
    local best, bs
    for pass = 1, strict and 1 or 2 do
        for _, id in ipairs(list) do
            if pass == 2 or in_[id] then
                local x, y, l = Split(GY, id)
                local s = (on and on[id] and 0 or 1000) + (Kind(V, x, y, l) == kind and 0 or 100) + Prio(V, GY, id)
                if not best or s < bs then best, bs = id, s end
            end
        end
        if best then return best end
    end
    return nil
end
-- the level kept against the indoors flag (same cell or new): LEVEL_FLAG reads the other way with a surface that fits
local function FlagCheck(V, GY, h, indoors)
    if indoors == nil then return end
    if not h.level then h.flagN = 0 return end
    -- (once a read: several callers ask in the same frame)
    local Co = ns.Compat
    local now = Co and Co.Now and Co.Now() or 0
    if h.flagAt == now then return end
    h.flagAt = now
    local x, y, l = Split(GY, h.level)
    if (Kind(V, x, y, l) == ROOF) == (indoors == true) then h.flagN = 0 return end
    local fits = Pick(V, GY, h.nodes, indoors)
    if #fits == #h.nodes then h.flagN = 0 return end
    h.flagN = (h.flagN or 0) + 1
    if h.flagN >= LW.LEVEL_FLAG then
        h.level = Likely(V, GY, fits, nil)
        h.gen = (h.gen or 0) + 1
        h.flagN, h.src = 0, "flag"
    end
end
-- (2026-12-11, Azshara hang: the fake player bounced over a wall corner in Ashenvale 54.88,53.01 between two cells
-- whose map step is one-way; every bounce the way the map has no step "corrected" the level, the steady arrow built
-- its chain again every 2nd read and never let go of the stage it couldn't reach) a walk with no step from your level
-- into the new cell: a surface there whose own plain step (never a drop) leads onto that level is the same pair of
-- surfaces (LEVEL_BACK); a fix that only puts you back on the level you had in that cell a read ago is no proof
-- either (LEVEL_PINGPONG). Neither bumps h.gen.
LW.LEVEL_BACK = true
LW.LEVEL_PINGPONG = true
local function Back(V, GY, level, gx, gy)
    local ox, oy, ol = Split(GY, level)
    local best, bp
    for l = 0, NL(V, gx, gy) - 1 do
        local ts = LinkTo(V, gx, gy, l, ox, oy)
        if ts ~= 0 and Bit(ts, ol) then
            local id = Id(GY, gx, gy, l)
            local p = Prio(V, GY, id)
            if not best or p < bp then best, bp = id, p end
        end
    end
    return best
end
-- what LW.Here hands out: your level alone (LEVEL), else the surfaces the flag allows
local function Out(V, GY, h, indoors)
    if LW.LEVEL and h.level then return { h.level } end
    return Pick(V, GY, h.nodes, indoors)
end

-- under: you are in a whole city under the land (true / false; nil = as at the last read, on the same continent)
function LW.Here(cont, wx, wy, indoors, under)
    local D = LW.raw[cont]
    if not (D and Num(wx) and Num(wy)) then return nil end
    LW.readers = LW.readers or {}
    local V = LW.readers[cont]
    if not V then V = Reader(cont) LW.readers[cont] = V end
    local GY = D.GY
    local gx, gy = LW.Cell(D, wx, wy)
    gx, gy = Snap(V, gx, gy)
    if not gx then LW.here = nil return nil end
    local h = LW.here
    if under == nil then under = h and h.cont == cont and h.under or false end
    if h and h.under ~= under then h = nil end
    -- (cell units of where you stand: the line walked since the last read is followed cell by cell)
    local fx, fy = (wx - D.x0) / D.cs, (wy - D.y0) / D.cs
    if floor(fx) ~= gx or floor(fy) ~= gy then fx, fy = nil, nil end
    if h and h.cont == cont and h.gx == gx and h.gy == gy then
        if fx then h.fx, h.fy = fx, fy end
        if LW.LEVEL then
            if not h.level then h.level, h.src = Likely(V, GY, h.nodes, indoors), "cold" end
            FlagCheck(V, GY, h, indoors)
        end
        return Out(V, GY, h, indoors)
    end
    local nodes
    local near = h and h.cont == cont and math.max(abs(h.gx - gx), abs(h.gy - gy)) <= LW.REACH
    if near then
        if h.fx and fx then nodes = Trace(V, GY, h.nodes, h.fx, h.fy, fx, fy) end
        if not nodes or #nodes == 0 then nodes = Reach(V, GY, h.nodes, h.gx, h.gy, gx, gy) end
    end
    -- (LEVEL) your level walked on by the map's own steps along the same line
    local list
    if LW.LEVEL and near and h.level then
        local one = { h.level }
        if h.fx and fx then list = Trace(V, GY, one, h.fx, h.fy, fx, fy) end
        if not list or #list == 0 then list = Reach(V, GY, one, h.gx, h.gy, gx, gy) end
    end
    if not nodes or #nodes == 0 then
        nodes = {}
        -- (round 13) nothing followed yet and a ride's platform in this cell (a zeppelin tower's top, pinned
        -- "dock:<leg>" by the walk map): you just got off there - nobody else stands in that cell untracked
        local dock = LW.DockPin(D, gx, gy)
        -- (2026-12-07, phase 7: off the Durotar zeppelin the start was 1 cell beside the pinned platform cell and the
        -- tracker took the land 55 yd below) a pin in a cell next to yours: its surface followed into your cell
        -- (2026-12-11, routing H: a reload / login at the Durotar tower's FOOT took the platform 30 yd over it - the
        -- pin 2 cells off - so the arrow led down a ramp you stood under) DOCK_NEAR_ARRIVE: only when you came from
        -- afar this read (another continent: off a zeppelin or a ship; a jump of more than REACH cells), never on a
        -- cold start with nothing read before (login, reload: the land first, as everywhere)
        local pinNear
        if not dock and LW.DOCK_NEAR and not (LW.DOCK_NEAR_ARRIVE and not h) then
            local R = LW.PIN_NEAR or 1
            for ddx = -R, R do
                for ddy = -R, R do
                    local pin = (ddx ~= 0 or ddy ~= 0) and LW.DockPin(D, gx + ddx, gy + ddy)
                    if pin and not pinNear then
                        local got = Reach(V, GY, { pin }, gx + ddx, gy + ddy, gx, gy)
                        if #got == 1 then pinNear = got[1] end
                    end
                end
            end
        end
        if dock then nodes[1] = dock
        elseif pinNear then nodes[1] = pinNear
        else
            for l = 0, NL(V, gx, gy) - 1 do nodes[#nodes + 1] = Id(GY, gx, gy, l) end
        end
    end
    -- (B13, 2026-12-13: a reload / a fresh start upstairs in the Goldshire inn beside Priestess Josetta, in Northshire
    -- Abbey's upper rooms - the cold start took the land floor and led through the wall below) NPC_COLD: a cold start
    -- (nothing followed near) in a cell where an NPC of the guide stands on another surface than the land (walk map pin
    -- "npc:<id>", one surface only) starts on that NPC's surface: you most likely just talked to them. Every surface
    -- of the cell stays followed, so the stuck doubt can still take the land.
    local npcCold
    if LW.NPC_COLD and LW.LEVEL and not near and #nodes > 1 then
        local pin = LW.NpcCell(D, gx, gy)
        if pin then
            local _, _, pl = Split(GY, pin)
            if pl ~= Ground(V, gx, gy) then
                for _, id in ipairs(nodes) do if id == pin then npcCold = pin break end end
            end
        end
    end
    if under then nodes = NoGround(V, GY, nodes) end
    local nh = { cont = cont, gx = gx, gy = gy, nodes = nodes, fx = fx, fy = fy, under = under,
        gen = h and h.gen or 0, flagN = h and h.flagN or 0, flagAt = h and h.flagAt,
        prev = h and h.cont == cont and { gx = h.gx, gy = h.gy, level = h.level } or nil }
    if LW.LEVEL then
        local level = list and Follow(V, GY, h.level, list, nodes, under, cont)
        -- (src: where the level came from - "cold" / "fix" / "flag" / "doubt", kept while followed; tests read it)
        nh.src = h and h.src or "cold"
        if level then
            local has = false
            for _, id in ipairs(nodes) do if id == level then has = true break end end
            if not has then nodes[#nodes + 1] = level end
        else
            level = near and h.level and LW.LEVEL_BACK and Back(V, GY, h.level, gx, gy) or nil
            if level then
                local has = false
                for _, id in ipairs(nodes) do if id == level then has = true break end end
                if not has then nodes[#nodes + 1] = level end
                -- (2026-12-11) a step the map has only the other way (from a surface here onto the level you were
                -- on): the same two surfaces, no correction
                LW.stats.levelBack = (LW.stats.levelBack or 0) + 1
            else
                level = npcCold or Likely(V, GY, nodes, indoors)
                if npcCold then LW.stats.npcCold = (LW.stats.npcCold or 0) + 1 end
                -- (the level you were on has no step along the line you walked: it wasn't yours - corrected;
                -- 2026-12-11: unless it is the level you stood on in this same cell a read ago - bouncing to and
                -- fro over a wall corner is no proof)
                local pv = h and h.prev
                if near and h.level and LW.LEVEL_PINGPONG and pv and pv.gx == gx and pv.gy == gy and pv.level == level then
                    LW.stats.levelPing = (LW.stats.levelPing or 0) + 1
                elseif near and h.level then
                    nh.gen = nh.gen + 1 LW.stats.levelFix = (LW.stats.levelFix or 0) + 1 nh.src = "fix"
                else nh.src = "cold" end
            end
        end
        nh.level = level
        FlagCheck(V, GY, nh, indoors)
    end
    LW.here = nh
    return Out(V, GY, nh, indoors)
end

-- The walk `job` got you stuck (you move but get no closer): the surface it took you to be on, in the cell you stand
-- in, isn't yours. Dropped from the ones followed (never the last one). True when one was dropped.
-- (2026-12-11, routing B: Darkshore -> Westfall stuck 26 yd from Sentinel Hill on z 56 under z 60, Azshara level 1
-- vs the walker on 0) DOUBT_LEVEL: with a level tracked (LEVEL) the walk was planned from that one surface - it is the
-- one doubted (before: the walk's cells in your cell, or after a slide into the next cell the likeliest surface,
-- which left the wrong level standing). job may be LW.Ctx(cont) (no walk: a straight line to the goal).
LW.DOUBT_LEVEL = true
function LW.Ctx(cont)
    local D = LW.raw and LW.raw[cont]
    if not D then return nil end
    LW.readers = LW.readers or {}
    local V = LW.readers[cont]
    if not V then V = Reader(cont) LW.readers[cont] = V end
    return { cont = cont, V = V, D = D, GY = D.GY, cells = {} }
end
-- (B13, 2026-12-13: a cold start upstairs in the Goldshire inn - the tracker took the land floor, the doubt the upper
-- one, the next doubt the land again: 4 walks pressed the same wall) DOUBT_DIR: you ran toward (ax, ay) and didn't get
-- into the cell ahead, so the surface you stand on has no step into it. A level with no step there fits that and is
-- kept (the wall is on your own floor: LW.Block's blocked step steers the next walk); else the new level is one that
-- fits first. The cell ahead: the first one the line from (wx, wy) enters (within 1.5 cells); nil = can't tell.
LW.DOUBT_DIR = true
local function AheadCell(job, wx, wy, ax, ay)
    local h = LW.here
    if not (h and Num(wx) and Num(wy) and Num(ax) and Num(ay) and job.D) then return nil end
    local D = job.D
    local fx, fy = (wx - D.x0) / D.cs, (wy - D.y0) / D.cs
    local gx, gy = floor(fx), floor(fy)
    if gx ~= h.gx or gy ~= h.gy then return nil end
    local dx, dy = ax - wx, ay - wy
    local len = sqrt(dx * dx + dy * dy)
    if len < 0.5 then return nil end
    dx, dy = dx / len / D.cs, dy / len / D.cs
    for k = 1, 12 do
        local cx, cy = floor(fx + dx * k * 0.125), floor(fy + dy * k * 0.125)
        if cx ~= gx or cy ~= gy then return cx, cy end
    end
    return nil
end
-- the surfaces of `nodes` (in your cell) with no step into cell (tx, ty); nil when none or all of them
local function DirFits(job, nodes, tx, ty)
    local h = LW.here
    local out = {}
    for _, id in ipairs(nodes) do
        local x, y, l = Split(job.GY, id)
        if x == h.gx and y == h.gy and LinkTo(job.V, x, y, l, tx, ty) == 0 then out[#out + 1] = id end
    end
    if #out == 0 or #out == #nodes then return nil end
    return out
end
function LW.Doubt(job, wx, wy, ax, ay)
    local h = LW.here
    if type(job) ~= "table" or not job.cells or not job.V or not h or h.cont ~= job.cont then return false end
    local tx, ty
    if LW.DOUBT_DIR then tx, ty = AheadCell(job, wx, wy, ax, ay) end
    if tx and LW.LEVEL and h.level then
        local x, y, l = Split(job.GY, h.level)
        if x == h.gx and y == h.gy and LinkTo(job.V, x, y, l, tx, ty) == 0 then
            LW.stats.doubtKept = (LW.stats.doubtKept or 0) + 1
            return false
        end
    end
    local mine, any = {}, false
    if LW.DOUBT_LEVEL and LW.LEVEL and h.level then
        mine[h.level], any = true, true
        LW.stats.doubtLevel = (LW.stats.doubtLevel or 0) + 1
    else
        for _, id in ipairs(job.cells) do
            local x, y = Split(job.GY, id)
            if x == h.gx and y == h.gy then mine[id] = true any = true end
        end
    end
    if not any then
        -- (you slid off the walk into the next cell: the surface a walk from here starts on first)
        local low
        for _, id in ipairs(h.nodes) do
            if not low or Prio(job.V, job.GY, id) < Prio(job.V, job.GY, low) then low = id end
        end
        if low then mine[low] = true end
    end
    local keep = {}
    for _, id in ipairs(h.nodes) do if not mine[id] then keep[#keep + 1] = id end end
    if #keep == #h.nodes then return false end
    if #keep == 0 then
        -- every surface followed was tried: the cell's other ones (the tracker lost you: a jump, a fall)
        for l = 0, NL(job.V, h.gx, h.gy) - 1 do
            local id = Id(job.GY, h.gx, h.gy, l)
            if not mine[id] then keep[#keep + 1] = id end
        end
        if #keep == 0 then return false end
    end
    h.nodes = keep
    -- (2026-12-10) a doubt makes the next walk a new one (SmartRoute's search reuse keys on it)
    LW.doubtN = (LW.doubtN or 0) + 1
    if h.level then
        local has = false
        for _, id in ipairs(keep) do if id == h.level then has = true break end end
        if not has then
            -- (B13, DOUBT_DIR above: a surface with no step into the cell ahead first)
            local fits = tx and DirFits(job, keep, tx, ty) or nil
            h.level = Likely(job.V, job.GY, fits or keep, nil) h.gen = (h.gen or 0) + 1 h.src = "doubt"
            if fits then LW.stats.doubtDir = (LW.stats.doubtDir or 0) + 1 end
        end
    end
    return true
end

-- (round 17) Steps you got stuck on: running into something on a walk (SmartRoute's blocked stuck) blocks the step
-- from the surfaces you are followed on to the cell you ran at, for the rest of the session (in memory only). The
-- walk map joins two surfaces a few yards apart in height into one now and then (Eastern Plaguelands 10.93,43.95:
-- z 208 and 212); the step it keeps is only there from one of them, and every walk tried it again. A walk planned
-- after that goes round it. LW.blocked[cont] = { [from node id] = { [to cell key] = true } }, BLOCKED_MAX steps.
LW.blocked, LW.blockedN, LW.BLOCKED_MAX = {}, 0, 200
local function Blocked(blk, fromId, key)
    local s = blk and blk[fromId]
    return s ~= nil and s[key] == true
end
-- you got stuck at world (wx, wy) running toward (ax, ay) on walk job; true when a step was blocked
function LW.Block(job, wx, wy, ax, ay)
    local h = LW.here
    if type(job) ~= "table" or not job.V or not h or h.cont ~= job.cont or not h.nodes or not h.nodes[1] then return false end
    if LW.blockedN >= LW.BLOCKED_MAX or not (Num(wx) and Num(wy) and Num(ax) and Num(ay)) then return false end
    local D, GY = job.D, job.GY
    local fx, fy = (wx - D.x0) / D.cs, (wy - D.y0) / D.cs
    local gx, gy = floor(fx), floor(fy)
    if gx ~= h.gx or gy ~= h.gy then return false end
    local dx, dy = ax - wx, ay - wy
    local len = sqrt(dx * dx + dy * dy)
    if len < 0.5 then return false end
    dx, dy = dx / len / D.cs, dy / len / D.cs
    -- the first cell the line toward the aim enters (within 1.5 cells)
    local tx, ty
    for k = 1, 12 do
        local cx, cy = floor(fx + dx * k), floor(fy + dy * k)
        if cx ~= gx or cy ~= gy then tx, ty = cx, cy break end
    end
    if not tx or math.max(abs(tx - gx), abs(ty - gy)) > 1 then return false end
    local per = LW.blocked[job.cont]
    if not per then per = {} LW.blocked[job.cont] = per end
    local any = false
    local function Add(id, cx, cy)
        local key = cx * GY + cy
        local s = per[id]
        if not s then s = {} per[id] = s end
        if not s[key] and LW.blockedN < LW.BLOCKED_MAX then s[key] = true LW.blockedN = LW.blockedN + 1 any = true end
    end
    for _, id in ipairs(h.nodes) do Add(id, tx, ty) end
    -- (2026-12-11, routing D: Silverpine 38.08,37.65 - a wall along part of the edge between two cells the walk map
    -- joins; the step straight across was blocked, so the next walk crossed the same edge on a diagonal next to it and
    -- ran into the same wall 3 times, each re-route a new long search) a straight step blocks every step across that
    -- edge: from your cell onto the two cells beside the one ahead, and from the two cells beside yours onto it.
    -- OFF: the cause there was a corner you get caught in (LW.CORNER_STUCK fixes it); this alone made that walk worse
    -- (test run 20261211-043706-d0ef: 35 wall bumps, 8 stuck re-routes; CORNER_STUCK alone 6 / 0)
    if LW.BLOCK_EDGE and (tx == gx or ty == gy) then
        local px, py = (ty ~= gy) and 1 or 0, (tx ~= gx) and 1 or 0
        for _, id in ipairs(h.nodes) do
            local _, _, l = Split(GY, id)
            for s = -1, 1, 2 do
                Add(id, tx + px * s, ty + py * s)
                local nx, ny = gx + px * s, gy + py * s
                local set = LinkTo(job.V, gx, gy, l, nx, ny)
                for t = 0, 3 do
                    if Bit(set, t) then Add(Id(GY, nx, ny, t), tx, ty) end
                end
            end
        end
    end
    return any
end
LW.BLOCK_EDGE = false   -- (measured: see the comment above; on = also the steps beside it)
-- (2026-12-11, routing D: Silverpine spf-ti-443 from 39.03,41.77 - pinned on a cell corner, jittering between two
-- cells; every stuck re-route found the same first point again: the one step blocked was from the cell the floor
-- tracker held, the next walk started from the other one; 32 re-routes, no progress) the same pin again: every step
-- into the cell ahead from any surface of the cells round you is blocked (no other cell kept the tracker's check).
-- Stages calls it on a second stuck re-route at the same spot toward the same point. True when a step was blocked
function LW.BlockAround(job, wx, wy, ax, ay)
    if type(job) ~= "table" or not job.V or not job.cont then return false end
    if LW.blockedN >= LW.BLOCKED_MAX or not (Num(wx) and Num(wy) and Num(ax) and Num(ay)) then return false end
    local D, GY, V = job.D, job.GY, job.V
    local fx, fy = (wx - D.x0) / D.cs, (wy - D.y0) / D.cs
    local gx, gy = floor(fx), floor(fy)
    local dx, dy = ax - wx, ay - wy
    local len = sqrt(dx * dx + dy * dy)
    if len < 0.5 then return false end
    dx, dy = dx / len / D.cs, dy / len / D.cs
    local tx, ty
    for k = 1, 12 do
        local cx, cy = floor(fx + dx * k), floor(fy + dy * k)
        if cx ~= gx or cy ~= gy then tx, ty = cx, cy break end
    end
    if not tx or math.max(abs(tx - gx), abs(ty - gy)) > 1 then return false end
    local per = LW.blocked[job.cont]
    if not per then per = {} LW.blocked[job.cont] = per end
    local key, any = tx * GY + ty, false
    for cx = gx - 1, gx + 1 do
        for cy = gy - 1, gy + 1 do
            if (cx ~= tx or cy ~= ty) and abs(cx - tx) <= 1 and abs(cy - ty) <= 1 then
                for l = 0, NL(V, cx, cy) - 1 do
                    if LinkTo(V, cx, cy, l, tx, ty) ~= 0 then
                        local id = Id(GY, cx, cy, l)
                        local s = per[id]
                        if not s then s = {} per[id] = s end
                        if not s[key] and LW.blockedN < LW.BLOCKED_MAX then s[key] = true LW.blockedN = LW.blockedN + 1 any = true end
                    end
                end
            end
        end
    end
    return any
end

-- ------------------------------------------------------------------ the search
local function Clock()
    local Co = ns.Compat
    if Co and Co.Ms then
        local ok, v = pcall(Co.Ms)
        if ok and Num(v) then return v end
    end
    return os.clock() * 1000
end

local function Push(job, id, f)
    local hid, hf = job.hid, job.hf
    local i = job.hs + 1
    job.hs = i
    while i > 1 do
        local p = floor(i / 2)
        if hf[p] <= f then break end
        hid[i], hf[i] = hid[p], hf[p]
        i = p
    end
    hid[i], hf[i] = id, f
end

-- the search's first nodes: the surfaces you may stand on (job.starts, first = 0, the others START_OTHER dearer)
local function Seed(job)
    local h, GY, V = job.h0, job.GY, job.V
    for i, id in ipairs(job.starts) do
        if not job.g[id] then
            local g0 = i == 1 and 0 or LW.START_OTHER
            job.g[id] = g0
            Push(job, id, h + g0)
        end
    end
    -- the cell's surfaces the tracker ruled out still start, START_UNSURE dearer: a wrong guess (no height in the
    -- game: a jump, a fall, a ledge the steps can't tell) never leaves you without a walk
    for l = 0, LW.START_UNSURE and NL(V, job.sx, job.sy) - 1 or -1 do
        local id = Id(GY, job.sx, job.sy, l)
        if not job.g[id] then
            job.g[id] = LW.START_UNSURE
            Push(job, id, h + LW.START_UNSURE)
        end
    end
end

-- A new walk from world (ax, ay) to (bx, by) on continent cont; nil when there is no map or no walkable cell.
-- starts = node ids you may stand on (LW.Here); default every surface of your cell.
-- goalId: the connector the walk goes to; when the map pins it to one surface of its cell (D.pins, from the
-- connector's height: a lift's landing over a canal, the top of two lifts over each other) the walk ends on that one.
function LW.Start(cont, ax, ay, bx, by, starts, free, goalId, land)
    local V, D = Reader(cont)
    if not V then return nil end
    local GY = D.GY
    local sgx, sgy = LW.Cell(D, ax, ay)
    local tgx, tgy = LW.Cell(D, bx, by)
    local pin = goalId ~= nil and type(D.pins) == "table" and D.pins[goalId] or nil
    local pinL
    if type(pin) == "number" then
        local px, py, pl = Split(GY, pin)
        -- (only when the pin is where the point is: a stale map never moves a goal)
        if math.max(abs(px - tgx), abs(py - tgy)) <= 2 and pl < NL(V, px, py) then tgx, tgy, pinL = px, py, pl end
    end
    local ogx, ogy = sgx, sgy
    local list = {}
    if type(starts) == "table" then
        for _, id in ipairs(starts) do list[#list + 1] = id end
    end
    if #list > 0 then
        sgx, sgy = Split(GY, list[1])
    else
        sgx, sgy = Snap(V, sgx, sgy)
        if not sgx then return nil end
        for l = 0, NL(V, sgx, sgy) - 1 do list[#list + 1] = Id(GY, sgx, sgy, l) end
    end
    local ggx, ggy = Snap(V, tgx, tgy)
    -- a goal cell an earlier walk couldn't reach (a spot shut in by walls the map keeps: inside a hut, behind a
    -- fence) while it got right next to it: walked to that nearest cell (found fast instead of MAX_NODES each time)
    local near = ggx and not pinL and LW.near[cont .. ":" .. (ggx * GY + ggy)]
    if near then ggx, ggy = Split(GY, near) end
    local job = { cont = cont, V = V, D = D, GY = GY, ax = ax, ay = ay, bx = bx, by = by,
        sx = sgx, sy = sgy, gx = ggx or tgx, gy = ggy or tgy, goalOpen = ggx ~= nil,
        g = {}, prev = {}, hid = {}, hf = {}, hs = 0, exp = 0, done = false, edge = {} }
    job.goalCell = job.gx * GY + job.gy
    job.goalL = pinL
    job.blk = LW.blocked[cont]
    job.danger = LW.DangerCtx(cont)
    job.nearKey = ggx and not near and not pinL and (cont .. ":" .. job.goalCell) or nil
    if sgx == ogx and sgy == ogy then job.fx, job.fy = (ax - D.x0) / D.cs, (ay - D.y0) / D.cs end
    -- a start / goal under a roof: that one building's cells cost as open ground (you are in it / going in)
    job.roofOk = {}
    -- a whole city under a roof (Ironforge, the Undercity: free = world boxes { x0, y0, x1, y1 }): its halls are its
    -- streets, every roofed cell in it costs as open ground
    if type(free) == "table" and free[1] then
        setmetatable(job.roofOk, { __index = function(set, id)
            local x, y = Split(GY, id)
            local wx, wy = LW.Mid(D, x, y)
            local v = false
            for _, b in ipairs(free) do
                if wx >= b[1] and wx <= b[3] and wy >= b[2] and wy <= b[4] then v = true break end
            end
            rawset(set, id, v)
            return v
        end })
    end
    for _, id in ipairs(list) do
        local x, y, l = Split(GY, id)
        LW.Building(V, GY, x, y, l, job.roofOk)
        -- an open yard shut in by a building (every step out of it leads under that roof: a courtyard, an atrium):
        -- you are in that building, so its roofs cost as open ground and the walk takes the shortest way out
        -- (Brill 60.70,50.88: the walk went round under the roof instead of straight out)
        if Kind(V, x, y, l) ~= ROOF then
            local out, roofs = false, {}
            Each(V, x, y, l, function(nx, ny, nl)
                if Kind(V, nx, ny, nl) == ROOF then roofs[#roofs + 1] = { nx, ny, nl } else out = true end
            end)
            if not out and roofs[1] then
                for _, r in ipairs(roofs) do LW.Building(V, GY, r[1], r[2], r[3], job.roofOk) end
            end
        end
    end
    -- (a goal with open land in its cell is walked to on that: no building on the way is free; open air only above a
    -- roofed land surface - a tower's top, a balcony - is still inside the building)
    if ggx then
        if Kind(V, ggx, ggy, Ground(V, ggx, ggy)) == ROOF then
            -- from that building's cells near the goal (GOAL_IN) the walk may go on straight to it (Run: GOAL_JUMP):
            -- a tower's upper floor may only be reached by stairs the map doesn't keep; the floors are the
            -- connectors' job
            -- (the same goal is walked to again every few seconds: its roofed area is kept for the last few goals)
            local key = cont .. ":" .. (ggx * GY + ggy)
            local gb = LW.goalRoofs[key]
            if not gb then
                local b = {}
                for l = 0, NL(V, ggx, ggy) - 1 do LW.Building(V, GY, ggx, ggy, l, b, LW.GOAL_R, LW.GOAL_CELLS) end
                gb = { all = b, near = {} }
                for id in pairs(b) do
                    local x, y = Split(GY, id)
                    if math.max(abs(x - ggx), abs(y - ggy)) <= LW.GOAL_IN then gb.near[id] = true end
                end
                local order = LW.goalRoofOrder
                order[#order + 1] = key
                LW.goalRoofs[key] = gb
                if #order > 4 then LW.goalRoofs[table.remove(order, 1)] = nil end
            end
            job.goalSet = gb.near
            for id in pairs(gb.all) do job.roofOk[id] = true end
        elseif land == "roof" and not pinL and not near and NL(V, ggx, ggy) > 1 and (function()
            for l = 0, NL(V, ggx, ggy) - 1 do if Kind(V, ggx, ggy, l) == ROOF then return true end end
            return false end)() then
            -- (round 25) a goal in one of our indoor rooms (a cave under a hill, a house) is on its cell's roofed
            -- surface (the lowest such: the floor), the open hill / roof over it only GOAL_OFF yd dearer (Run): the
            -- Den's rogue trainer was walked to on the hill over the Den
            for l = 0, NL(V, ggx, ggy) - 1 do
                if Kind(V, ggx, ggy, l) == ROOF then job.goalG = l break end
            end
        elseif LW.WATER_GOAL and not pinL and not near and NL(V, ggx, ggy) > 1 and Kind(V, ggx, ggy, Ground(V, ggx, ggy)) == WATER then
            -- (round 23) a goal with no height over water with a dry surface in its cell (a dock's pier: Auberdine)
            -- is on that surface: reached in the water under it only GOAL_OFF yd dearer (Run), so the walk keeps to
            -- the pier instead of swimming under it
            for l = 0, NL(V, ggx, ggy) - 1 do
                if Kind(V, ggx, ggy, l) ~= WATER then job.goalG = l break end
            end
        elseif land and not pinL and not near and NL(V, ggx, ggy) > 1 then
            -- (round 19) an open-air goal with no height (land: not in a room of ours, no pin): on its cell's land
            -- surface, unless only much dearer (Run, GOAL_OFF)
            job.goalG = Ground(V, ggx, ggy)
        end
    end
    LW.stats.jobs = LW.stats.jobs + 1
    local h = sqrt((job.gx - sgx) ^ 2 + (job.gy - sgy) ^ 2) * D.cs
    -- not sure which surface you are on: the one on the land itself first, the others only when they are clearly
    -- the better start (START_OTHER yd)
    local prio = {}
    for _, id in ipairs(list) do prio[id] = Prio(V, GY, id) end
    table.sort(list, function(a, b) if prio[a] ~= prio[b] then return prio[a] < prio[b] end return a < b end)
    job.start, job.best, job.bestH = list[1], list[1], h
    job.starts, job.h0 = list, h
    Seed(job)
    return job
end

local function Pop(job)
    local hid, hf = job.hid, job.hf
    local top = hid[1]
    local lid, lf = hid[job.hs], hf[job.hs]
    hid[job.hs], hf[job.hs] = nil, nil
    job.hs = job.hs - 1
    local n, i = job.hs, 1
    if n > 0 then
        while true do
            local c = i * 2
            if c > n then break end
            if c + 1 <= n and hf[c + 1] < hf[c] then c = c + 1 end
            if hf[c] >= lf then break end
            hid[i], hf[i] = hid[c], hf[c]
            i = c
        end
        hid[i], hf[i] = lid, lf
    end
    return top
end

-- beside a house: one of the 4 cells next to it is roofed (layer 0)
local function Edge(job, gx, gy, id)
    local e = job.edge[id]
    if e ~= nil then return e end
    local V = job.V
    e = floor(V(gx + 1, gy) / 256) == ROOF or floor(V(gx - 1, gy) / 256) == ROOF
        or floor(V(gx, gy + 1) / 256) == ROOF or floor(V(gx, gy - 1) / 256) == ROOF
    job.edge[id] = e
    return e
end
LW.EdgeOf = Edge

-- ------------------------------------------------------------------ danger (round 13)
-- Creatures that attack you on sight (Danger.lua, tools\import\danger.lua): the walk keeps out of their reach -
-- enemy towns and guard posts (hostile to your side only) at all levels, elites up to 2 levels under you, other
-- camps 3+ levels over you - in every mode. Your real reputation (Timbermaw, the centaur clans, a city you made
-- hostile) and what the nameplates / your target showed this session (LW.seen, LiveWalk.lua) come first. The
-- start and the goal's own surroundings (DANGER_END yd: you are there / going there) are never avoided.
LW.DANGER = true
LW.DANGER_ENEMY, LW.DANGER_ELITE, LW.DANGER_RED = 10, 6, 3
-- (round 18) a camp FAR_GAP+ levels over you costs RED_FAR. Kept at RED (3): x4 fixed one Brill walk (a level 1 by
-- level 6-7 corpses) but broke four (Brill -> Silverpine, Silverpine to the Sepulcher, a swim); x5 for every red camp
-- broke walks round 3-4 levels over
LW.DANGER_RED_FAR, LW.DANGER_FAR_GAP = 3, 5
LW.DANGER_END = 30
LW.DANGER_START = 12
-- (round 15) a cell is priced by its middle: by the share of it within reach (a ramp this share of a cell inside and
-- outside the reach), not all or nothing (8-yd cells: the walk passed 14 yd from a 20-yd guard, or went round a gap
-- the judge's finer grid walks through)
-- (round 16: 0 = off. The ramp made cells half in reach cheaper than the full price, and walks cut through camp edges:
-- the full wander run went from 49 to 39 FAIL with it off, none new; the outward-only ramp made 53)
LW.DANGER_PAD = 0
-- (round 19) a cell within reach costs this much more a yard on top of its price (Factor): only decides near ties
LW.DANGER_TIE = 0.25
-- (round 20) a cell is priced as within reach when its middle is within the reach + this many yd: the walk keeps
-- clear of the edge (the fair judge weighs every yard in an enemy guard's reach x9; 8-yd cells are priced by their
-- middle, so a walk along a cell's edge passed up to ~5 yd inside the reach)
-- (full run with 5: 63 -> 97 FAIL, longer ways round; 0 = off)
LW.DANGER_MARGIN = 0
-- (round 20) a short cut (straightening, Ok) never crosses a cell whose middle is within the reach + this many yd
-- (full runs: 6 fixed 2 walks, broke 2 others (Eastern Plaguelands, Thunder Bluff's flight master); 3: one more FAIL;
-- 0 = off, the code stays for a later look)
LW.DANGER_LINE_MARGIN = 0
-- (2026-12-11, routing H, J5: Brill for an Alliance player, Tanaris inn <-> east road) the same two margins for a
-- creature that attacks only your side (an enemy town's guards, x10): cells priced by their middle let walks along a
-- cell's edge pass up to ~5 yd inside a guard's reach. Red camps and elites keep 0 (the round-20 runs above).
-- Base switch: AOG_LWSET=DANGER_MARGIN_ENEMY=0,DANGER_LINE_MARGIN_ENEMY=0
LW.DANGER_MARGIN_ENEMY = 4
LW.DANGER_LINE_MARGIN_ENEMY = 4
-- (round 17) a pocket of at most POCKET nodes round the start: the search goes on from cells within POCKET_R (LW.Run)
LW.POCKET, LW.POCKET_R, LW.POCKET_COST = 300, 2, 3
-- (round 17) a capped danger search tries once more with roofs at their plain price (LW.Run) before danger goes off
LW.DANGER_ROOF_RETRY = true
-- (round 17) with danger on a roof costs this x DANGER_ENEMY a yard (at least ROOF): a house stays dearer than a camp
-- (round 24, tried and kept at 1.1: 1.4 fixed Shadowglen 57.8,40.7 (6 roof yd to save camp yd) but sent Feralas
-- 74.6,44.7 and Thunder Bluff 51.0,36.3 under roofs; 1.6 / 2 also sent the Durotar zeppelin walk through more camp yd)
LW.DANGER_ROOF, LW.DANGER_ROOF_NEAR = 1.1, 30
LW.DANGER_R, LW.DANGER_RMIN, LW.DANGER_RMAX = 20, 5, 40   -- aggro yards at your level, +/- 1 a level, clamped
local AL = {}
for i = 1, 64 do AL[byte("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_", i)] = i - 1 end
local function Dec(s, p, n)
    local v, m = 0, 1
    for i = 0, n - 1 do v = v + AL[byte(s, p + i)] * m m = m * 64 end
    return v
end
LW.dangerDec = {}
-- the records of one 64-yd square: { x, y, level, flags, creature id, ... } (decoded once)
local function Square(cont, key)
    local DZ = WM and WM.danger
    local per = LW.dangerDec[cont]
    if not per then per = {} LW.dangerDec[cont] = per end
    local v = per[key]
    if v ~= nil then return v end
    local s = DZ and DZ[cont] and DZ[cont][key]
    v = false
    if type(s) == "string" then
        v = {}
        local off = DZ.off or 20000
        -- (round 21) one string a square: "records|lay|r3" (lay / r3 empty when none; read in place, v.layP / v.r3P =
        -- the letter before each part); older files: records only, lay / r3 in their own tables
        local nRec, layP, r3P = #s, nil, nil
        local b1 = find(s, "|", 1, true)
        if b1 then
            local b2 = find(s, "|", b1 + 1, true)
            nRec = b1 - 1
            if b2 > b1 + 1 then layP = b1 end
            if b2 < #s then r3P = b2 end
        end
        for p = 1, nRec - 10, 11 do
            v[#v + 1] = Dec(s, p, 3) - off
            v[#v + 1] = Dec(s, p + 3, 3) - off
            v[#v + 1] = Dec(s, p + 6, 1)
            v[#v + 1] = Dec(s, p + 7, 1)
            v[#v + 1] = Dec(s, p + 8, 3)
        end
        -- (round 18) the surface each one stands on where its cell has several (3 letters a record: "0".."3", "x" =
        -- any, then its height)
        local lay = DZ.lay and DZ.lay[cont] and DZ.lay[cont][key]
        if layP then v.lay, v.layP = s, layP
        elseif type(lay) == "string" then v.lay, v.layP = lay, 0 end
        -- (round 20) the surfaces each one reaches in 3-D beyond its steps (Danger.lua r3; Reaches)
        local r3 = DZ.r3 and DZ.r3[cont] and DZ.r3[cont][key]
        if r3P then v.r3, v.r3P = s, r3P
        elseif type(r3) == "string" then v.r3, v.r3P = r3, 0 end
    end
    per[key] = v
    return v
end
-- (round 18) the height of record i (1, 6, 11, ...) of square sq when Danger.lua has it (a cell with several
-- surfaces), else nil; 2nd: the yards round it whose surfaces it reaches (Danger.lua layDz)
function LW.DangerZ(cont, sq, i)
    local v = Square(cont, sq)
    local s = v and v.lay
    if not s then return nil end
    local p = (i - 1) / 5 * 3 + 1 + v.layP
    if byte(s, p) == 120 then return nil end
    return Dec(s, p + 1, 2) - 1000, WM.danger.layDz or 0
end
-- the walk's danger setting: nil when off / no data / your side or level unknown
LW.DANGER_GHOST_OFF = true   -- (2026-12-11) no danger pricing while you are a ghost
function LW.DangerCtx(cont)
    local DZ = WM and WM.danger
    if not (LW.DANGER and DZ and DZ.format == 1 and DZ[cont]) then return nil end
    local Co = ns.Compat
    local p = Co and Co.Player and Co.Player()
    local side = p and (p.faction == "Alliance" and 1 or p.faction == "Horde" and 2) or nil
    local lvl = p and p.level
    if not side or type(lvl) ~= "number" or lvl < 1 then return nil end
    -- (2026-12-11) a ghost is never attacked (camps, elites, enemy towns and guards alike): no danger pricing until
    -- you are alive again (the next search after revival prices it again). Base switch: AOG_LWSET=DANGER_GHOST_OFF=0
    if LW.DANGER_GHOST_OFF and Co.Ghost and Co.Ghost() then return nil end
    -- your standings, read at most every 30 s (in memory only)
    local now = (Co.Now and Co.Now()) or 0
    if not LW.standAt or now - LW.standAt > 30 then
        LW.standAt = now
        LW.stand = (Co.FactionStandings and Co.FactionStandings()) or {}
    end
    return { side = side, lvl = lvl, B = DZ.B or 64, rep = DZ.rep or {}, stand = LW.stand or {}, cells = {} }
end
-- hostile to you (the reaction seen this session first, then your standing with its reputation faction, then the
-- baked side bits)
local function Hostile(dz, flags, cid)
    local seen = LW.seen and LW.seen[cid]
    if seen ~= nil then return seen end
    if flags % 16 >= 8 then
        local f = dz.rep[cid]
        local st = f and dz.stand[f]
        if type(st) == "number" then return st <= -3001 end
    end
    return floor(flags / dz.side) % 2 == 1
end
-- (round 15) can the creature at world (x, y) get to node (gx, gy, l) (l nil: any surface of that cell) by the map's
-- own steps, staying within its reach (rp yd, cell middles; REACH_SLACK steps more than the straight way)? A camp on
-- the land under a mesa, a bridge or a cliff top, or in a cave under a road, is no danger up there: the 2-D reach
-- alone priced Thunder Bluff's tops (Mulgore's wildlife far below). The set of nodes per creature is kept for the
-- session (LW.dangerReach; once per creature and reach).
LW.DANGER_REACH = true
LW.REACH_SLACK = 3
-- (round 22) the need table is made for reaches up to DANGER_RMAX + a cell + this many yd (a bigger reach - only with
-- a DANGER_MARGIN over 10 - is counted as that much)
LW.REACH_CAP = 16
-- (2026-12-10) the search reads its clock after each creature's reach table is made (ReachNeed: a BFS round the
-- creature; a camp met for the first time can cost several ms in one step) so a slice keeps its frame budget
LW.HEAVY_CHECK = true
LW.RUN_MAX_SLICES = 8   -- (2026-12-10) the most slices one Run call may use (Stages FIRST_SLICES: 8 = 16 ms)
LW.FIRST_SKIP_HEAVY = true   -- (2026-12-11) a stage's first Run (LW.Run's `first`) skips the heavy check, see LW.Run
LW.dangerReach = {}
-- (round 22) Danger.lua r3, record i of a square: where its list starts (after the count) and its length (count
-- letter 0..62, or 63 and the count in 2 more letters)
local function R3List(s3, p0, i)
    local p = p0
    for j = 1, i do
        local c, h = AL[byte(s3, p)] or 0, 1
        if c == 63 then c, h = Dec(s3, p + 1, 2), 3 end
        if j == i then return p + h, c end
        p = p + h + 3 * c
    end
end
-- (round 22) the reach a creature (record i of square sq, at world x, y) needs to get to each walking-map node:
-- { [node id] = yd }; it gets there when that is <= its reach. Made once per creature (was: one walk per reach).
-- 1) by the map's steps (as before): a node is reached at reach rp by a walk of at most ceil(rp / cs) + REACH_SLACK
--    steps whose every cell middle is within rp + cs of it - the least such rp for every node, worked out for every
--    number of steps at once (per step count the walk with the smallest widest cell, kept only where it got better);
-- 2) Danger.lua r3 (tools\import\danger.lua): the surfaces the creature truly reaches (SPF's own steps, and in 3-D
--    over a ledge) at a smaller reach than 1) gives, with that reach + a cell in yd. So the arrow's reach is never
--    less than the true one; the wander test's judge reads this same table.
local function ReachNeed(job, sq, i, x, y)
    local V, D = job.V, job.D
    if not V then
        V, D = Reader(job.cont)
        if not V then return nil end
        job.V, job.D = V, D
    end
    local per = LW.dangerReach[job.cont]
    if not per then per = {} LW.dangerReach[job.cont] = per end
    local ps = per[sq]
    if not ps then ps = {} per[sq] = ps end
    local need = ps[i]
    if need then return need end
    need = {}
    ps[i] = need
    -- (2026-12-10) heavy work in a search step: Run reads the clock after it (frame budget, as after a tile unpacked;
    -- LW.HEAVY_CHECK)
    LW.stats.heavy = (LW.stats.heavy or 0) + 1
    local GY, cs = D.GY, D.cs
    local cx, cy = LW.Cell(D, x, y)
    local ox, oy = cx, cy
    cx, cy = Snap(V, cx, cy)
    if cx then
        local cap = LW.DANGER_RMAX + cs + LW.REACH_CAP
        local slack = LW.REACH_SLACK
        local maxS = math.ceil(cap / cs) + slack
        -- (round 18/19) from the surfaces it stands on when Danger.lua knows them (lay: a camp under a bridge
        -- stays under it; a set of layers - all within a few yd of its height), else from every surface of its cell
        local nl = NL(V, cx, cy)
        local sv = Square(job.cont, sq)
        local ch = sv and sv.lay and byte(sv.lay, (i - 1) / 5 * 3 + 1 + sv.layP)
        local only = ch and AL[ch]
        if only and (only < 1 or only > 15) then only = nil end
        -- (its surfaces are its own cell's: none when the map has no walk there and the next cell is taken)
        if only and (only >= 2 ^ nl or cx ~= ox or cy ~= oy) then only = nil end
        local best, fr, fv = {}, {}, {}
        for cl = 0, nl - 1 do
            if not only or floor(only / 2 ^ cl) % 2 == 1 then
                local id = Id(GY, cx, cy, cl)
                need[id], best[id] = 0, 0
                fr[#fr + 1], fv[#fv + 1] = id, 0
            end
        end
        local g, bu = 0, 0
        local nf, nv, at
        local function Step(nx, ny, tl)
            local nid = Id(GY, nx, ny, tl)
            local mx, my = D.x0 + (nx + 0.5) * cs, D.y0 + (ny + 0.5) * cs
            local rv = sqrt((mx - x) ^ 2 + (my - y) ^ 2) - cs
            if rv > cap then return end
            local c = bu > rv and bu or rv
            local b = best[nid]
            if b and b <= c then return end
            best[nid] = c
            local k = at[nid]
            if k then nv[k] = c else nf[#nf + 1] = nid nv[#nf] = c at[nid] = #nf end
            if c < g then c = g end
            local o = need[nid]
            if not o or c < o then need[nid] = c end
        end
        for s = 1, maxS do
            -- (a walk of s steps needs ceil(rp / cs) + slack >= s)
            g = s > slack and (s - slack - 1) * cs + 1e-6 or 0
            nf, nv, at = {}, {}, {}
            for j = 1, #fr do
                bu = fv[j]
                local px, py, pl = Split(GY, fr[j])
                Each(V, px, py, pl, Step)
            end
            fr, fv = nf, nv
            if not fr[1] then break end
        end
    end
    -- (round 20/22) Danger.lua r3: per record a count, then 3 letters each (cell offset + layer, yd = reach + a cell)
    local s3 = Square(job.cont, sq)
    s3 = s3 and s3.r3 and s3
    if s3 then
        local p, n = R3List(s3.r3, 1 + s3.r3P, (i - 1) / 5 + 1)
        local s = s3.r3
        for e = 0, n - 1 do
            local q = p + 3 * e
            local code = Dec(s, q, 2)
            local c2 = floor(code / 4)
            local tx, ty = ox + floor(c2 / 17) - 8, oy + c2 % 17 - 8
            if tx >= 0 and ty >= 0 and tx < D.GX and ty < GY then
                local id, v = Id(GY, tx, ty, code % 4), AL[byte(s, q + 2)] - cs
                local o = need[id]
                if not o or v < o then need[id] = v end
            end
        end
    end
    return need
end
LW.ReachNeed = ReachNeed
local function Reaches(job, sq, i, x, y, rp, gx, gy, l)
    local need = ReachNeed(job, sq, i, x, y)
    if not need then return true end
    local GY = job.D.GY
    if l then
        local v = need[Id(GY, gx, gy, l)]
        return v ~= nil and v <= rp
    end
    for cl = 0, 3 do
        local v = need[Id(GY, gx, gy, cl)]
        if v and v <= rp then return true end
    end
    return false
end
-- the price of a hostile creature's reach: an enemy town / guard, an elite, a camp far over you
local function Price(dz, flags, ml)
    if flags % 4 ~= 3 then return LW.DANGER_ENEMY end
    if floor(flags / 4) % 2 == 1 and ml >= dz.lvl - 2 then return LW.DANGER_ELITE end
    if ml >= dz.lvl + LW.DANGER_FAR_GAP then return LW.DANGER_RED_FAR end
    if ml >= dz.lvl + 3 then return LW.DANGER_RED end
    return 1
end
-- (debug, round 21: the wander test's AOG_WANDER_DPT) Reaches for one creature, any surface of cell (gx, gy)
-- (round 22: and the wander test's judge, l = the walking-map surface the fake player stands on; one reader a continent)
LW.reachJobs = {}
function LW.ReachesDbg(cont, sq, i, x, y, rp, gx, gy, l)
    local job = LW.reachJobs[cont]
    if not job then job = { cont = cont } LW.reachJobs[cont] = job end
    return Reaches(job, sq, i, x, y, rp, gx, gy, l)
end
-- cost factor of the danger at world (wx, wy) (1 = none); pad: yards added to every reach (a whole cell priced by
-- its middle); gx, gy, l: the node it is for (its creatures must reach it by the map's steps; l nil: any surface of
-- that cell; none: 2-D only)
-- (routing H) mgE: more margin yd for a creature that attacks only your side (an enemy town's guards; the walk's own
-- cells and short cuts only - the wander judge calls this with neither)
local function DangerAt(job, wx, wy, pad, gx, gy, l, mg, mgE)
    local dz = job.danger
    local B, best = dz.B, 1
    pad = pad or 0
    local bx, by = floor(wx / B) + 500, floor(wy / B) + 500
    for ix = bx - 1, bx + 1 do
        for iy = by - 1, by + 1 do
            local v = Square(job.cont, ix * 1000 + iy)
            if v then
                for i = 1, #v, 5 do
                    local x, y, ml, flags = v[i], v[i + 1], v[i + 2], v[i + 3]
                    local dx, dy = x - wx, y - wy
                    local r = LW.DANGER_R + ml - dz.lvl
                    if r < LW.DANGER_RMIN then r = LW.DANGER_RMIN elseif r > LW.DANGER_RMAX then r = LW.DANGER_RMAX end
                    local d2, rp = dx * dx + dy * dy, r + pad
                    -- (round 20) mg: yards of margin past the reach at the full price (the walk's cells)
                    local rm = rp + (mg or 0)
                    if mgE and flags % 4 ~= 3 then rm = rm + mgE end
                    if d2 <= rm * rm and Hostile(dz, flags, v[i + 4])
                        and (job.reach and job.reach(x, y, rm, ix * 1000 + iy, i)
                            or not job.reach and (not gx or not LW.DANGER_REACH
                                or Reaches(job, ix * 1000 + iy, i, x, y, rm, gx, gy, l))) then
                        local f = Price(dz, flags, ml)
                        -- (a cell priced by its middle: the share of it within reach, a ramp over the cell's width -
                        -- full from pad yd inside the reach, none from pad yd outside)
                        if pad > 0 then
                            local cover = (rp - sqrt(d2)) / (2 * pad)
                            if cover < 1 then f = 1 + (f - 1) * cover end
                        end
                        if f > best then best = f end
                    end
                end
            end
        end
    end
    return best
end
LW.DangerAt = DangerAt
-- the free circles: round you (only when you start within reach), the walk's end / goal / the goal building's ways in
-- (job.danger.startIn set)
local function FreeCell(job, wx, wy, e)
    local dz = job.danger
    e = e or LW.DANGER_END
    local s = dz.startIn and LW.DANGER_START or 0
    if (wx - job.ax) ^ 2 + (wy - job.ay) ^ 2 <= s * s then return true end
    if type(job.free) == "table" then
        -- (round 15, SmartRoute DangerFree: the walk's end, the real goal, the goal building's ways in)
        for _, f in ipairs(job.free) do
            local r = f[3] or e
            if (wx - f[1]) ^ 2 + (wy - f[2]) ^ 2 <= r * r then return true end
        end
        return false
    end
    return (wx - job.bx) ^ 2 + (wy - job.by) ^ 2 <= e * e
end
-- per cell (its middle), cached on the job; the start's and the goal's surroundings are free
local function Danger(job, gx, gy, l)
    local dz = job.danger
    if not dz then return 1 end
    l = l or Ground(job.V, gx, gy)
    local c = Id(job.GY, gx, gy, l)
    local v = dz.cells[c]
    if v then return v end
    local wx, wy = LW.Mid(job.D, gx, gy)
    local e = LW.DANGER_END
    -- (round 14) round where you stand only when you already are within reach (the way out is free), and only
    -- DANGER_START yd: a free circle round you on every re-plan let the walk cut into a camp it had kept out of
    if dz.startIn == nil then
        local sx, sy, sl = Split(job.GY, job.start)
        dz.startIn = DangerAt(job, job.ax, job.ay, 0, sx, sy, sl) > 1
    end
    if FreeCell(job, wx, wy, e) then v = 1 end
    if not v then
        v = DangerAt(job, wx, wy, LW.DANGER_PAD * job.D.cs, gx, gy, l, LW.DANGER_MARGIN,
            LW.DANGER_MARGIN_ENEMY > 0 and LW.DANGER_MARGIN_ENEMY or nil)
    end
    dz.cells[c] = v
    return v
end
LW.Danger = Danger

-- (round 17) a camp hostile to you within its reach + DANGER_ROOF_NEAR yd of cell (gx, gy)'s middle (2-D; cached)
local function RoofNear(job, gx, gy)
    local dz = job.danger
    dz.near = dz.near or {}
    local c = gx * job.GY + gy
    local v = dz.near[c]
    if v == nil then
        local wx, wy = LW.Mid(job.D, gx, gy)
        v = DangerAt(job, wx, wy, LW.DANGER_ROOF_NEAR) > 1
        dz.near[c] = v
    end
    return v
end

-- (round 21) the reach's edge at the real distance: a cell is priced by its middle, so one whose middle is just
-- outside a reach is free although a walk across it passes a few yd inside (Brill's and Deathknell's guards: 4-8 yd
-- clips where SPF's 2-yd grid walks round). Per such cell (middle outside every reach, a reach within half a cell's
-- diagonal of it) the creatures whose reach crosses it: { x, y, reach, price, ... } (false: none; cached per job)
LW.DANGER_EDGE = true
LW.EDGE_STEP = 2      -- yd between the samples along a step / a straight line
LW.EDGE_SLACK = 1     -- a short cut may add at most this many weighed yd (yd x (price - 1)) of edge to the walk's own
LW.EDGE_MARGIN = 0    -- yd added to each reach for the samples (the player walks a yd or two off the line)
LW.DANGER_TIGHT = true -- (round 22) a turn beside a reach is a tight point (PullStep)
local function EdgeList(job, gx, gy, l)
    local dz = job.danger
    local E = dz.edgeL
    if not E then E = {} dz.edgeL = E end
    local id = Id(job.GY, gx, gy, l)
    local v = E[id]
    if v ~= nil then return v end
    v = false
    if Danger(job, gx, gy, l) == 1 then
        local D = job.D
        local wx, wy = LW.Mid(D, gx, gy)
        local hd = D.cs * 0.7072
        local B = dz.B
        local bx, by = floor(wx / B) + 500, floor(wy / B) + 500
        for ix = bx - 1, bx + 1 do
            for iy = by - 1, by + 1 do
                local key = ix * 1000 + iy
                local sv = Square(job.cont, key)
                if sv then
                    for i = 1, #sv, 5 do
                        local x, y, ml, flags = sv[i], sv[i + 1], sv[i + 2], sv[i + 3]
                        local r = LW.DANGER_R + ml - dz.lvl
                        if r < LW.DANGER_RMIN then r = LW.DANGER_RMIN elseif r > LW.DANGER_RMAX then r = LW.DANGER_RMAX end
                        local rh = r + hd + LW.EDGE_MARGIN
                        if (x - wx) ^ 2 + (y - wy) ^ 2 <= rh * rh and Hostile(dz, flags, sv[i + 4]) then
                            local f = Price(dz, flags, ml)
                            if f > 1 and (job.reach and job.reach(x, y, rh, key, i)
                                or not job.reach and (not LW.DANGER_REACH
                                    or Reaches(job, key, i, x, y, rh, gx, gy, l))) then
                                v = v or {}
                                v[#v + 1], v[#v + 2], v[#v + 3], v[#v + 4] = x, y, r + LW.EDGE_MARGIN, f
                            end
                        end
                    end
                end
            end
        end
    end
    E[id] = v
    return v
end
-- the edge price at world (wx, wy) in a cell with edge list e: the dearest reach it is in, less 1 (0: none / free)
local function EdgeF(job, wx, wy, e)
    if not e then return 0 end
    local best = 0
    for k = 1, #e, 4 do
        local dx, dy, r = e[k] - wx, e[k + 1] - wy, e[k + 2]
        if dx * dx + dy * dy <= r * r and e[k + 3] - 1 > best then best = e[k + 3] - 1 end
    end
    if best > 0 and FreeCell(job, wx, wy) then return 0 end
    return best
end
-- the weighed edge yards of the step between two cells' middles (each half priced by its own cell's list)
local function SegEdge(job, ax, ay, al, bx, by, bl)
    local ea, eb = EdgeList(job, ax, ay, al), EdgeList(job, bx, by, bl)
    if not ea and not eb then return 0 end
    local D = job.D
    local x0, y0 = LW.Mid(D, ax, ay)
    local x1, y1 = LW.Mid(D, bx, by)
    local len = sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2)
    local n = math.max(2, math.ceil(len / LW.EDGE_STEP))
    local w = 0
    for k = 1, n do
        local u = (k - 0.5) / n
        local f = EdgeF(job, x0 + (x1 - x0) * u, y0 + (y1 - y0) * u, u < 0.5 and ea or eb)
        w = w + f
    end
    return w * len / n
end
LW.SegEdge = SegEdge

-- cost factor of stepping onto node id (cell gx, gy) of the given kind
local function Factor(job, gx, gy, kind, id)
    local m = kind == ROAD and 1 or LW.OFF_ROAD
    if job.danger then
        local dv = Danger(job, gx, gy, id % 4)
        m = m * dv
        -- (round 19) a tie goes to the safe way: on 8-yd cells the road's 25 % off tied a camp's road with the way
        -- round it to the yard (Brill 56.8,47.4: 301 / 301), and the first one found won
        if dv > 1 then m = m + LW.DANGER_TIE end
    end
    if kind == WATER then m = m * LW.WATER
    elseif kind == ROOF and not job.roofOk[id] then
        -- (round 15) with danger priced a house you aren't going to stays dearer than any camp: a walk round a camp
        -- never cuts through a house instead (Teldrassil, Mulgore)
        -- (round 17: just over the dearest camp, DANGER_ROOF x DANGER_ENEMY, not ROOF x DANGER_ENEMY - x75 a yard ran
        -- every search through a city's tents and tunnels out of nodes: Thunder Bluff off the lift, Dun Morogh)
        -- (and only near a camp - within its reach + DANGER_ROOF_NEAR yd: a pier's sheds far from any camp cost what
        -- they cost without danger; at x11 the walk off Auberdine's pier swam round them)
        m = m * ((job.danger and not job.roofPlain and RoofNear(job, gx, gy))
            and math.max(LW.ROOF, LW.DANGER_ENEMY * LW.DANGER_ROOF) or LW.ROOF)
    end
    if kind == GROUND and Edge(job, gx, gy, floor(id / 4)) then m = m * LW.EDGE end
    return m
end
LW.Factor = Factor

-- a corner cell next to a diagonal step from (x, y, l): open when no step reaches it (a wall the player slides
-- along) or a step reaches a surface there that isn't a house (or is the building you start in / go into)
-- (a diagonal onto a roofed surface (nx, ny, nl) past a roofed corner joined to it by a step: the same roof you go
-- under anyway, not a house's wall corner - Orgrimmar's covered walkway 56.8,46.1, SPF's own way)
LW.CORNER_SAME = true
-- (round 24) ... and a diagonal off a roofed surface out onto open ground past a roofed corner it steps onto: the
-- roof you stand under, not a wall's corner - the way out of a covered street goes straight out, not one more cell
-- under it (Stormwind Old Town 78.3,63.2: SPF's own way). Only with BOTH corners under that roof (the roof's edge
-- runs along the diagonal): one open corner = a house's corner door, and a walk then cut through the house to it
-- (Thunder Bluff 58.3,46.6 42 yd, Feralas 74.6,44.7 in the first full run)
LW.CORNER_FROM = true
local function RoofOnly(V, x, y, l, sx, sy)
    local ts = LinkTo(V, x, y, l, sx, sy)
    if ts == 0 then return false end
    for t = 0, 3 do
        if Bit(ts, t) and Kind(V, sx, sy, t) ~= ROOF then return false end
    end
    return true
end
local function SideOpen(V, GY, x, y, l, sx, sy, roofOk, nx, ny, nl)
    local ts = LinkTo(V, x, y, l, sx, sy)
    if ts == 0 then return true end
    local under = nx and LW.CORNER_SAME and Kind(V, nx, ny, nl) == ROOF
    local from = LW.CORNER_FROM and nx and Kind(V, x, y, l) == ROOF and Kind(V, nx, ny, nl) ~= ROOF
        and RoofOnly(V, x, y, l, x + nx - sx, y + ny - sy)
    for t = 0, 3 do
        if Bit(ts, t) and (Kind(V, sx, sy, t) ~= ROOF or roofOk[Id(GY, sx, sy, t)] or from
            or (under and Bit(LinkTo(V, sx, sy, t, nx, ny), nl))) then return true end
    end
    return false
end
LW.SideOpen = SideOpen
-- a diagonal step (x, y, l) -> (nx, ny, nl) past corner cell (sx, sy): a player who brushes that cell on the way must
-- still land on nl (a step from the corner cell onto another surface of the target - a ledge over it, the hollow
-- under it - would take them there instead); no step from the corner on to the target: a wall, slid along
-- (2026-12-11, routing E) layer l of (gx, gy) has a cut mark toward (tx, ty): no step that way, but the ground's own
-- step lands on a pocket the walk map left out (tools\import\walkmap.lua WM.CUT_MARK; 128+ in the extra list)
local function CutTo(V, gx, gy, l, tx, ty)
    local _, s, pos = V(gx, gy)
    if not s or (LET[byte(s, pos)] or 0) < 32 then return false end
    local dx, dy = tx - gx, ty - gy
    if abs(dx) > 1 or abs(dy) > 1 then return false end
    local d = DIR[(dx + 1) * 3 + dy + 1]
    if not d then return false end
    local h = LET[byte(s, pos)] or 0
    local L = h % 4 + 1
    local q = At(s, pos, L) + (L > 1 and 1 or 0)
    local want = 128 + l * 8 + d - 1
    for j = 0, (LET[byte(s, q)] or 0) - 1 do
        if Digits(s, q + 1 + 2 * j, 2) == want then return true end
    end
    return false
end
LW.CutTo = CutTo
LW.CUT_MARK = true   -- (false: the marks are not read - the corner check as in routing D)
local function SideSame(V, x, y, l, sx, sy, nx, ny, nl)
    local ts = LinkTo(V, x, y, l, sx, sy)
    if ts == 0 then return true end
    for t = 0, 3 do
        if Bit(ts, t) then
            local t2 = LinkTo(V, sx, sy, t, nx, ny)
            if t2 ~= 0 and not Bit(t2, nl) then return false end
            -- (routing E) no step on, but the ground's own step lands on a cut pocket: another surface, not a wall
            if t2 == 0 and LW.CUT_MARK and CutTo(V, sx, sy, t, nx, ny) then return false end
        end
    end
    return true
end
LW.SideSame = SideSame
-- (2026-12-11, routing D: Kharanos inn dm-fa.learn from 40 yd east, Silverpine 38.08,37.65) a corner you get caught
-- in: a diagonal past a side cell you can step onto whose surface has no step on to the target (a ledge or a pocket
-- beside the corner, not a wall you slide along). A player a little off the corner's line walks onto that surface
-- and stands pinned there. The search prices such a diagonal CORNER_STUCK_COST yd more (an even way round wins; the
-- only way still is one), and a straight line never cuts through one (the walk keeps a point before it). false = off
LW.CORNER_STUCK, LW.CORNER_STUCK_COST, LW.CORNER_STUCK_LINE = true, 24, true
local function SideStuck(V, x, y, l, sx, sy, nx, ny)
    if LW.CORNER_STUCK_OPEN and Kind(V, x, y, l) == ROOF then return false end
    local ts = LinkTo(V, x, y, l, sx, sy)
    if ts == 0 then return false end
    for t = 0, 3 do
        -- (a roofed side cell is a house: its wall is slid along - SideOpen judges houses; CORNER_STUCK_OPEN)
        if Bit(ts, t) and not (LW.CORNER_STUCK_OPEN and Kind(V, sx, sy, t) == ROOF)
            and LinkTo(V, sx, sy, t, nx, ny) == 0 then return true end
    end
    return false
end
LW.CORNER_STUCK_OPEN = false   -- (on = never a roofed corner: start rooms 214 -> 227 FAIL, test run 20261211-045229-1698)
LW.SideStuck = SideStuck
-- the surface a step from (x, y, l) onto cell (sx, sy) lands on; nil = no step
local function Land1(V, x, y, l, sx, sy)
    local ts = LinkTo(V, x, y, l, sx, sy)
    for t = 0, 3 do
        if Bit(ts, t) then return t end
    end
    return nil
end
-- yd: the price when the other corner is a clean way round (CORNER_STUCK_COST when it isn't). Measured on the test server
-- (20261211-051036-02cc / -051712-cc40 / -052016-55bc): 5 = no pinned wander walk worse, start rooms 248 -> 235;
-- 10 / 15 / 24 = start rooms 218 / 214 / 213 (Kharanos inn dm-fa.learn fixed) but 4-6 pinned wander walks worse (Brill
-- br-ti-360 / br-ti-361 / br-trn-br6.war, Silverpine spf-ti-479: the way round meets walk-map steps the walker can't
-- make). 0 = always the full price
LW.CORNER_STUCK_NEAR = 5
-- (B13) a diagonal past a wall corner with a clean way round the other corner: this many yd more (Run's Visit)
-- (off: offline tester 20261213-193654-1afc, arrow set 373 off vs 380 on; spots 20261213-192541-e325 walls 547 off vs 525 on)
LW.WALL_DIAG, LW.WALL_DIAG_COST = false, 5

-- (B13, 2026-12-13, stuck rows 216 / 217: Feralas fer-obj-2970, the arrow to the step's place 67.5,43.0 from the
-- ledge at 66.0,45.6) a walk whose danger-priced search ran out of nodes is searched again without it (Run, MAX_NODES
-- below); every stuck re-route there started over with danger on and paid the same two full searches before the plain
-- one (about 150 000 cells a re-route, 25 re-routes in 4 minutes: 90-120 s of test CPU, a steady load in game). WIDE:
-- the stage a search for that goal cell had to go to is kept WIDE_S s; a new search for the same goal from within
-- WIDE_R cells starts at that stage. At most WIDE_N goals kept. Never for a capped quick walk.
LW.WIDE, LW.WIDE_S, LW.WIDE_R, LW.WIDE_N = true, 60, 4, 8
LW.wide, LW.wideOrder = {}, {}
local function WideNow()
    local Co = ns.Compat
    local ok, v = pcall(function() return Co and Co.Now and Co.Now() end)
    return ok and Num(v) and v or 0
end
local function WideKeep(job)
    local key = job.cont .. ":" .. job.goalCell
    if not LW.wide[key] then
        local order = LW.wideOrder
        order[#order + 1] = key
        if #order > LW.WIDE_N then LW.wide[table.remove(order, 1)] = nil end
    end
    LW.wide[key] = { sx = job.sx, sy = job.sy, at = WideNow(), off = job.dangerOff == true }
end
local function WideSkip(job)
    local w = LW.wide[job.cont .. ":" .. job.goalCell]
    if not w then return end
    local now = WideNow()
    if now < w.at or now - w.at > LW.WIDE_S or math.max(abs(w.sx - job.sx), abs(w.sy - job.sy)) > LW.WIDE_R then return end
    if w.off then
        job.danger, job.dangerOff = nil, true
    elseif LW.DANGER_ROOF_RETRY then
        job.roofPlain = true
        job.danger = LW.DangerCtx(job.cont)
    end
    w.at = now   -- (still here: kept on, the start cell stays the one it was first worked out from)
    LW.stats.wideSkip = (LW.stats.wideSkip or 0) + 1
end
function LW.ForgetWide() LW.wide, LW.wideOrder = {}, {} end

-- Runs the search for up to `slices` slices (default 1). Returns true when done (found or given up).
-- first: the read that plans a new stage / target (SmartRoute planFirst) - its slices skip the HEAVY_CHECK clock read
-- (2026-12-11, Orgrimmar 40-50 "h4 Durotar, gate road": the reach tables of the camps outside the gate, made once a
-- session, ate the first read's slices; the arrow showed the part walk found so far - west, into the hills - and
-- swung 85 deg to the road north a read later). Its cells stay capped (slices x SLICE) and the plain clock checks
-- stay; the background slices (Tick) keep the heavy check.
function LW.Run(job, slices, first)
    if job.done then return true end
    local t0 = Clock()
    -- (2026-12-10) one call never gets more than RUN_MAX_SLICES slices' time / cells, whoever asks (a frame's cap)
    if slices and slices > LW.RUN_MAX_SLICES then slices = LW.RUN_MAX_SLICES end
    local heavyOn = LW.HEAVY_CHECK and not (first and LW.FIRST_SKIP_HEAVY)
    local budget = LW.BUDGET_MS * (slices or 1)
    if job.pull then return LW.PullRun(job, t0, budget, slices) end
    -- (WIDE) a search for a goal that had to drop its danger price from here a moment ago starts without it
    if not job.wideSeen then
        job.wideSeen = true
        if LW.WIDE and job.danger and not job.cap and job.exp == 0 then WideSkip(job) end
    end
    local V, GY, cs = job.V, job.GY, job.D.cs
    local g, prev = job.g, job.prev
    local goalCell, gx0, gy0 = job.goalCell, job.gx, job.gy
    local limit = (slices or 1) * LW.SLICE
    local n = 0
    local dec, heavy = LW.stats.decoded, heavyOn and LW.stats.heavy or nil
    local cur, curG, curX, curY, curL
    local roofOk, goalSet, goalL, blk = job.roofOk, job.goalSet, job.goalL, job.blk
    local edgeOn = LW.DANGER_EDGE
    -- (g[id] < 0: done, the cost was -1 - g; one table less to grow in the middle of a slice)
    local function Visit(nx, ny, nl, diag, drop)
        local nid = Id(GY, nx, ny, nl)
        local old = g[nid]
        if old and old < 0 then return end
        if blk and Blocked(blk, cur, nx * GY + ny) then return end
        -- a diagonal brushes both corner cells: never past a house you aren't going to (its corner is a wall)
        if diag and not (SideOpen(V, GY, curX, curY, curL, nx, curY, roofOk, nx, ny, nl)
            and SideOpen(V, GY, curX, curY, curL, curX, ny, roofOk, nx, ny, nl)
            and SideSame(V, curX, curY, curL, nx, curY, nx, ny, nl)
            and SideSame(V, curX, curY, curL, curX, ny, nx, ny, nl)) then return end
        local d = curG + (diag and 1.41421356 or 1) * cs * Factor(job, nx, ny, Kind(V, nx, ny, nl), nid)
            + (drop and LW.DROP_COST or 0)
        -- (B13, 2026-12-13: down the Goldshire inn's stairs, Tarren Mill's ledges) WALL_DIAG: a diagonal with a wall
        -- on one side (no step from you onto that corner cell) and a clean way round on the other: the player walks a
        -- line, not through the corner point, and a line a little off it runs into the wall. Priced WALL_DIAG_COST yd
        -- more, so the two straight steps round the open corner win (the walk keeps a turning point there)
        if diag and LW.WALL_DIAG then
            local w1 = LinkTo(V, curX, curY, curL, nx, curY) == 0
            local w2 = LinkTo(V, curX, curY, curL, curX, ny) == 0
            if w1 ~= w2 then
                local ox, oy = w1 and curX or nx, w1 and ny or curY
                local ol = Land1(V, curX, curY, curL, ox, oy)
                if ol and Bit(LinkTo(V, ox, oy, ol, nx, ny), nl) then d = d + LW.WALL_DIAG_COST end
            end
        end
        if diag and LW.CORNER_STUCK then
            local s1 = SideStuck(V, curX, curY, curL, nx, curY, nx, ny)
            local s2 = SideStuck(V, curX, curY, curL, curX, ny, nx, ny)
            if s1 or s2 then
                -- (the other corner a clean way round - you step onto it and on onto the target: only enough more
                -- that those two steps win, CORNER_STUCK_NEAR; else the full price)
                local ox, oy = s1 and curX or nx, s1 and ny or curY
                local ol = LW.CORNER_STUCK_NEAR > 0 and not (s1 and s2) and Land1(V, curX, curY, curL, ox, oy)
                local clean = ol and Bit(LinkTo(V, ox, oy, ol, nx, ny), nl)
                d = d + (clean and LW.CORNER_STUCK_NEAR or LW.CORNER_STUCK_COST)
            end
        end
        -- (round 21) and the yards of the step itself inside a reach whose cell middles are outside it
        if edgeOn and job.danger then d = d + SegEdge(job, curX, curY, curL, nx, ny, nl) end
        if not old or d < old then
            -- (round 19) reached by a drop step (Each's 5th argument): the straightening keeps it a point
            if drop then job.dropTo = job.dropTo or {} job.dropTo[nid] = cur
            elseif job.dropTo then job.dropTo[nid] = nil end
            g[nid], prev[nid] = d, cur
            local h = sqrt((gx0 - nx) ^ 2 + (gy0 - ny) ^ 2) * cs
            Push(job, nid, d + h)
        end
    end
    local found
    while job.hs > 0 do
        cur = Pop(job)
        local gc = g[cur]
        if gc >= 0 then
            g[cur] = -1 - gc
            job.exp = job.exp + 1
            n = n + 1
            local cx, cy, cl = Split(GY, cur)
            if cx * GY + cy == goalCell and (not goalL or cl == goalL) then
                -- (round 19) an open-air goal with no height (job.goalG: its cell's land surface) reached on another
                -- surface of its cell - the hill over the Den, 29 yd over Valley of Trials' floor: the land surface
                -- once more at GOAL_OFF yd dearer, so a real way down to it wins unless it is much longer
                local gg = job.goalG
                if not gg or cl == gg then job.found, found = true, cur break end
                local gid = Id(GY, cx, cy, gg)
                local old = g[gid]
                local d = gc + LW.GOAL_OFF
                if not (old and old < 0) and (not old or d < old) then
                    g[gid], prev[gid] = d, cur
                    if job.dropTo then job.dropTo[gid] = nil end
                    Push(job, gid, d)
                end
            end
            local h = sqrt((gx0 - cx) ^ 2 + (gy0 - cy) ^ 2) * cs
            if h < job.bestH then job.best, job.bestH = cur, h end
            curG, curX, curY, curL = gc, cx, cy, cl
            Each(V, cx, cy, cl, Visit)
            -- inside the goal's building near it: on to the goal through the building (its stairs and floors, which
            -- the map may not keep), GOAL_JUMP x dearer than a walk the map has
            -- (round 15: never onto a pinned surface - a zeppelin tower's platform is on the map with its ramp; the
            -- jump from the foot in the same cell cost nothing, so the arrow aimed under your feet)
            if goalSet and goalSet[cur] and not goalL then
                local gid = Id(GY, gx0, gy0, goalL or Ground(V, gx0, gy0))
                local old = g[gid]
                local d = gc + h * LW.GOAL_JUMP
                if not (old and old < 0) and (not old or d < old) then
                    g[gid], prev[gid] = d, cur
                    if job.dropTo then job.dropTo[gid] = nil end
                    Push(job, gid, d)
                end
            end
            if job.exp >= (job.cap or LW.MAX_NODES) then
                -- (round 15) the danger price made the search too wide (a whole hostile city at x10: Orgrimmar for
                -- the Alliance): searched again without it - the plain walk, not a part walk to the nearest cell
                -- (round 17) first once more with a roof at its plain price (not x DANGER_ENEMY): the only way round
                -- the guards may be a tunnel (Dun Morogh's North Gate pass, 120 yd under rock at x75 a yard: the
                -- search ran out of nodes and the plain walk went past the mountaineers); only then without danger
                if job.danger and not job.cap and not job.dangerOff then
                    if LW.DANGER_ROOF_RETRY and not job.roofPlain then
                        job.roofPlain = true
                        job.danger = LW.DangerCtx(job.cont)
                    else
                        job.danger, job.dangerOff = nil, true
                    end
                    if LW.WIDE then WideKeep(job) end
                    job.g, job.prev, job.hid, job.hf, job.hs, job.exp = {}, {}, {}, {}, 0, 0
                    job.dropTo = nil
                    job.best, job.bestH, job.pocket = job.start, job.h0, nil
                    g, prev = job.g, job.prev
                    Seed(job)
                else
                    job.capped = true
                    break
                end
            end
            if n >= limit or ((n % LW.CHECK == 0 or LW.stats.decoded ~= dec
                or (heavy and LW.stats.heavy ~= heavy))
                and Clock() - t0 >= budget) then
                LW.stats.slices = LW.stats.slices + 1
                LW.stats.expanded = LW.stats.expanded + n
                local ms = Clock() - t0
                if ms > LW.stats.worstMs and (slices or 1) == 1 then LW.stats.worstMs = ms end
                return false
            end
            dec, heavy = LW.stats.decoded, heavyOn and LW.stats.heavy or nil
        end
    end
    -- (round 17) everything reachable from where you stand searched and it was only a pocket of a few nodes (no way
    -- out on the map): you got in there, so the map lost the way out (Eastern Plaguelands 10.93,43.95: two surfaces
    -- 4 yd apart joined into one, the steps up the slope dropped). The search goes on from the cells round you
    -- (POCKET_R) outside the pocket, each POCKET_COST x its distance (the arrow leads to the nearest one); once a job
    if not job.found and not job.capped and not job.cap and not job.pocket and job.exp <= LW.POCKET
        and job.bestH > LW.NEAR_CELLS * cs then
        job.pocket = true
        local sx, sy, R, any = job.sx, job.sy, LW.POCKET_R, false
        for ddx = -R, R do
            for ddy = -R, R do
                local x, y = sx + ddx, sy + ddy
                -- (not that way when you got stuck going there: the first cell on the way is blocked - LW.Block)
                local len = sqrt(ddx * ddx + ddy * ddy)
                local fx, fy = sx, sy
                if len > 0 then
                    for k = 1, 8 do
                        fx, fy = floor(sx + 0.5 + ddx / len * k * 0.25), floor(sy + 0.5 + ddy / len * k * 0.25)
                        if fx ~= sx or fy ~= sy then break end
                    end
                end
                local shut = false
                if blk then
                    for _, sid in ipairs(job.starts) do
                        if Blocked(blk, sid, fx * GY + fy) then shut = true break end
                    end
                end
                for l = 0, shut and -1 or NL(V, x, y) - 1 do
                    local id = Id(GY, x, y, l)
                    if not g[id] then
                        local d = sqrt(ddx * ddx + ddy * ddy) * cs * LW.POCKET_COST
                        g[id], prev[id] = d, job.start
                        Push(job, id, d + sqrt((gx0 - x) ^ 2 + (gy0 - y) ^ 2) * cs)
                        any = true
                    end
                end
            end
        end
        if any then
            LW.stats.expanded = LW.stats.expanded + n
            return false
        end
    end
    LW.stats.expanded = LW.stats.expanded + n
    local last = found or job.best
    job.partial = not job.found
    if job.found then LW.stats.found = LW.stats.found + 1 else LW.stats.partial = LW.stats.partial + 1 end
    -- searched to the end (not a capped quick walk) and got within NEAR_CELLS of a goal it couldn't reach: later
    -- walks to this goal end at that cell
    -- (round 15: not after a search stopped at MAX_NODES - it never saw the way in)
    if not job.found and not job.cap and not job.capped and job.nearKey and job.bestH <= LW.NEAR_CELLS * cs then
        LW.near[job.nearKey] = job.best
    end
    local cells, at = {}, last
    while at do
        cells[#cells + 1] = at
        at = prev[at]
    end
    for i = 1, floor(#cells / 2) do cells[i], cells[#cells + 1 - i] = cells[#cells + 1 - i], cells[i] end
    job.cells = cells
    -- free the search tables (the job may be kept on the plan)
    job.g, job.prev, job.hid, job.hf = nil, nil, nil, nil
    -- the straightening goes on in the same time budget (a long walk: over the next slices)
    job.pull = LW.PullStart(job, cells)
    return LW.PullRun(job, t0, budget, slices)
end

-- (2026-12-07, steady arrow phase 7: the "poll 2" jumps) a search still running: the walk to its most promising open
-- cell so far (lowest cost + distance left: where A* goes on from), straightened, as a stand-in job { points, cells,
-- ... } (reads fall through to the job; nothing of the job is changed). It leads the way the long search is heading,
-- not along the straight line to the goal. nil: nothing open, or not straightened within budget ms.
function LW.Frontier(job, budget)
    if not job or job.done or job.pull or not (job.g and job.prev and job.hid and (job.hs or 0) > 0) then return nil end
    local g, prev, hid, hf = job.g, job.prev, job.hid, job.hf
    local best, bf
    for i = 1, job.hs do
        local id = hid[i]
        local gv = g[id]
        if gv and gv >= 0 and (not bf or hf[i] < bf) then best, bf = id, hf[i] end
    end
    if not best then return nil end
    local cells, at, guard = {}, best, 0
    while at and guard < 100000 do
        cells[#cells + 1] = at
        at = prev[at]
        guard = guard + 1
    end
    for i = 1, floor(#cells / 2) do cells[i], cells[#cells + 1 - i] = cells[#cells + 1 - i], cells[i] end
    if #cells < 2 then return nil end
    local q = setmetatable({ found = false, cells = cells, frontier = true }, { __index = job })
    local P = LW.PullStart(q, cells)
    if not LW.PullStep(q, P, Clock(), budget or LW.BUDGET_MS) then return nil end
    q.points, q.done = P.pts, true
    return q
end

-- the straightening part of Run: pieces until the budget is used up; true when the walk is ready (job.points)
function LW.PullRun(job, t0, budget, slices)
    local done = LW.PullStep(job, job.pull, t0, budget)
    LW.stats.slices = LW.stats.slices + 1
    local ms = Clock() - t0
    if ms > LW.stats.worstMs and (slices or 1) == 1 then LW.stats.worstMs = ms end
    if not done then return false end
    job.points = job.pull.pts
    job.pull = nil
    job.done = true
    return true
end

-- ------------------------------------------------------------------ straightening
-- may a straight line step onto node (x, y, l)? (a roofed, wet or house-side one only where the walk itself went)
local function Ok(job, x, y, l, set)
    local id = Id(job.GY, x, y, l)
    if set[id] then return true end
    local kind = Kind(job.V, x, y, l)
    if kind == ROOF or kind == WATER then return false end
    if kind == GROUND and Edge(job, x, y, x * job.GY + y) then return false end
    -- (round 13) never a short cut into a danger the walk kept out of
    if job.danger and Danger(job, x, y, l) > 1 then return false end
    -- (round 20) ... nor through a cell whose middle is outside the reach but whose corner is inside it (a line
    -- across a cell may pass up to half a diagonal from its middle): DANGER_LINE_MARGIN yd more for a short cut only
    -- (routing H) DANGER_LINE_MARGIN_ENEMY: the same for an enemy town's guards only
    if job.danger and (LW.DANGER_LINE_MARGIN > 0 or LW.DANGER_LINE_MARGIN_ENEMY > 0) and Danger(job, x, y, l) == 1 then
        local dz = job.danger
        dz.line = dz.line or {}
        local v = dz.line[id]
        if v == nil then
            local wx, wy = LW.Mid(job.D, x, y)
            -- (the same free circles as the cell's price: Danger said 1 there for a reason only when it is free)
            local mE = LW.DANGER_LINE_MARGIN_ENEMY - LW.DANGER_LINE_MARGIN
            v = DangerAt(job, wx, wy, 0, x, y, l, LW.DANGER_LINE_MARGIN, mE > 0 and mE or nil) > 1 and not FreeCell(job, wx, wy)
            dz.line[id] = v
        end
        if v then return false end
    end
    return true
end
-- the layer of (tx, ty) to go on with from (x, y, l) along a line: one the walk went on first, then the same layer,
-- then any allowed one; nil when none
local function Next(job, x, y, l, tx, ty, set)
    local s = LinkTo(job.V, x, y, l, tx, ty)
    -- (round 19) the path's own drop step (the search went over that edge there)
    local dt = job.dropTo
    if dt then
        local from = Id(job.GY, x, y, l)
        for t = 0, 3 do
            if dt[Id(job.GY, tx, ty, t)] == from then s = P2[t] break end
        end
    end
    if s == 0 then return nil end
    if job.blk and Blocked(job.blk, Id(job.GY, x, y, l), tx * job.GY + ty) then return nil end
    local same, any
    for t = 0, 3 do
        if Bit(s, t) and Ok(job, tx, ty, t, set) then
            if set[Id(job.GY, tx, ty, t)] then return t end
            if t == l then same = t elseif not any then any = t end
        end
    end
    return same or any
end

-- Can a player walk straight from node a (cell units, layer la) to node b (layer lb)? Every cell the line passes is
-- stepped onto from the one before (by the map's steps on the same surface), keeps MARGIN off walls and houses on
-- both sides (a side cell no step reaches is a wall), and the line keeps ROAD_KEEP of the road the walk ran on.
local function Clear(job, ax, ay, bx, by, set, road, la, lb)
    local V, cs, GY = job.V, job.D.cs, job.GY
    local dx, dy = bx - ax, by - ay
    local len = sqrt(dx * dx + dy * dy)
    local n = math.max(1, math.ceil(len * 3))
    local px, py, pl = floor(ax), floor(ay), la or 0
    local onRoad = 0
    local edgeOn, edgeW = job.danger and LW.DANGER_EDGE, 0
    -- (round 4) job.margin: the gap this walk keeps (SmartRoute SR.Margin: a hunt's walk / a travel walk)
    local mg = job.margin or LW.MARGIN
    local qx, qy = len > 0 and -dy / len * mg or 0, len > 0 and dx / len * mg or 0
    for i = 1, n do
        local u = i / n
        local fx, fy = ax + dx * u, ay + dy * u
        local cx, cy = floor(fx), floor(fy)
        if cx ~= px or cy ~= py then
            local nl
            if abs(cx - px) + abs(cy - py) == 2 then
                -- a corner: the side cell the line really crosses first; right through the corner (a player
                -- brushes both sides): the diagonal with both sides open
                local ux = dx ~= 0 and ((cx > px and cx or px) - ax) / dx or huge
                local uy = dy ~= 0 and ((cy > py and cy or py) - ay) / dy or huge
                if abs(ux - uy) * len < 0.05 then
                    local a1 = Next(job, px, py, pl, cx, py, set)
                    local b1 = a1 and Next(job, px, py, pl, px, cy, set)
                    if b1 then nl = Next(job, px, py, pl, cx, cy, set) end
                    if nl and not (SideSame(V, px, py, pl, cx, py, cx, cy, nl)
                        and SideSame(V, px, py, pl, px, cy, cx, cy, nl)) then nl = nil end
                    if nl and LW.CORNER_STUCK and LW.CORNER_STUCK_LINE and (SideStuck(V, px, py, pl, cx, py, cx, cy)
                        or SideStuck(V, px, py, pl, px, cy, cx, cy)) then nl = nil end
                elseif ux < uy then
                    local a1 = Next(job, px, py, pl, cx, py, set)
                    if a1 then nl = Next(job, cx, py, a1, cx, cy, set) end
                else
                    local b1 = Next(job, px, py, pl, px, cy, set)
                    if b1 then nl = Next(job, px, cy, b1, cx, cy, set) end
                end
            elseif abs(cx - px) <= 1 and abs(cy - py) <= 1 then
                nl = Next(job, px, py, pl, cx, cy, set)
            end
            if not nl then return false end
            if Kind(V, cx, cy, nl) == ROAD then onRoad = onRoad + 1 end
            px, py, pl = cx, cy, nl
        end
        -- (round 21) the yards of the line inside a reach the cells' middles keep out of (PullStep weighs them)
        if edgeOn then
            local e = EdgeList(job, px, py, pl)
            if e then edgeW = edgeW + EdgeF(job, job.D.x0 + fx * cs, job.D.y0 + fy * cs, e) * len * cs / n end
        end
        -- both sides of the line, MARGIN cells off: a step reaches them, no house there (a player isn't a point)
        local roofHere = Kind(V, px, py, pl) == ROOF
        for s = -1, 1, 2 do
            local sx, sy = floor(fx + s * qx), floor(fy + s * qy)
            if (sx ~= px or sy ~= py) and abs(sx - px) <= 1 and abs(sy - py) <= 1 then
                local ts = LinkTo(V, px, py, pl, sx, sy)
                if ts == 0 then return false end
                local good = false
                for t = 0, 3 do
                    if Bit(ts, t) and (roofHere or Kind(V, sx, sy, t) ~= ROOF or set[Id(GY, sx, sy, t)]) then good = true break end
                end
                if not good then return false end
            end
        end
    end
    if px ~= floor(bx) or py ~= floor(by) or (lb and pl ~= lb) then return false end
    -- road kept: cells on road along the line vs along the walk (each about a cell long)
    if road > 2 and onRoad < LW.ROAD_KEEP * road - 1 then return false end
    return true, len * cs, edgeW
end
LW.Clear = Clear

-- The straightening of a found walk, in steps (LW.PullStart, then LW.PullStep until true; LW.Pull does it at once).
function LW.Pull(job, cells)
    local P = LW.PullStart(job, cells)
    LW.PullStep(job, P)
    return P.pts
end

LW.ROAD_GAP_KEEP = true   -- (routing I) short off-road piece between road pieces keeps the road text (base: =0)
function LW.PullStart(job, cells)
    local GY, D = job.GY, job.D
    local n = #cells
    local pts = {}
    local P = { n = n, pts = pts, cells = cells, i = 1, prevRoad = false }
    if n < 2 then P.i, P.ended = n, true return P end
    local xs, ys, ls = {}, {}, {}
    for i = 1, n do xs[i], ys[i], ls[i] = Split(GY, cells[i]) end
    -- from where you stand the next cell can't be walked to straight (you stand at the edge of your cell, a wall
    -- beside it): first to the middle of your own cell
    -- (one of the next few cells in view will do: the first piece goes on from there, never back to the middle)
    local inView = false
    if job.fx then
        local set = { [cells[1]] = true }
        for j = 2, math.min(n, 4) do
            set[cells[j]] = true
            if not inView and Clear(job, job.fx, job.fy, xs[j] + 0.5, ys[j] + 0.5, set, 0, ls[1], ls[j]) then inView = true end
        end
    end
    if job.fx and (job.fx - xs[1] - 0.5) ^ 2 + (job.fy - ys[1] - 0.5) ^ 2 > 0.04 and not inView then
        local wx, wy = LW.Mid(D, xs[1], ys[1])
        pts[1] = { wx, wy, "VIA_WALK_AROUND", false, false, cell = cells[1], tight = true }
        job.fx, job.fy = nil, nil
    end
    -- the last piece ends where the goal really stands (the arrow leads there from the last point), not at its
    -- cell's middle
    local ex, ey
    if job.found then
        local tx, ty = (job.bx - D.x0) / D.cs, (job.by - D.y0) / D.cs
        if floor(tx) == xs[n] and floor(ty) == ys[n] then ex, ey = tx, ty end
    end
    P.xs, P.ys, P.ls, P.ex, P.ey, P.keepLast = xs, ys, ls, ex, ey, not ex
    return P
end

-- pieces of the straightening until done (true) or, with t0 / budget (ms), the time is used up (false)
function LW.PullStep(job, P, t0, budget)
    local GY, V, D = job.GY, job.V, job.D
    local n, pts, cells = P.n, P.pts, P.cells
    local xs, ys, ls, ex, ey = P.xs, P.ys, P.ls, P.ex, P.ey
    local i, prevRoad = P.i, P.prevRoad
    while i < n do
        if t0 and i > P.i and Clock() - t0 >= budget then
            P.i, P.prevRoad = i, prevRoad
            return false
        end
        local set, road, best = { [cells[i]] = true }, 0, i + 1
        local wet, roadLen, segLen = false, 0, 0
        local bestWet, bestRoad, bestLen = false, 0, 0
        local edgeOn, chainW = job.danger and LW.DANGER_EDGE, 0
        -- (round 15) a piece never ends on a cell it already crossed on another surface (a ramp round a tower, stairs
        -- over themselves: the foot and the top in one cell): the arrow would aim at your own feet; the ramp's cells
        -- stay points
        local xy = { [xs[i] * GY + ys[i]] = ls[i] }
        for j = i + 1, n do
            local kxy = xs[j] * GY + ys[j]
            if xy[kxy] ~= nil and xy[kxy] ~= ls[j] then break end
            xy[kxy] = ls[j]
            set[cells[j]] = true
            local kind = Kind(V, xs[j], ys[j], ls[j])
            local step = sqrt((xs[j] - xs[j - 1]) ^ 2 + (ys[j] - ys[j - 1]) ^ 2) * D.cs
            segLen = segLen + step
            if edgeOn then chainW = chainW + SegEdge(job, xs[j - 1], ys[j - 1], ls[j - 1], xs[j], ys[j], ls[j]) end
            if kind == ROAD then road = road + 1 roadLen = roadLen + step end
            if kind == WATER then wet = true end
            -- the first piece starts where the player really stands, the others at a cell's middle
            local fx, fy = xs[i] + 0.5, ys[i] + 0.5
            if i == 1 and job.fx then fx, fy = job.fx, job.fy end
            local tx, ty = xs[j] + 0.5, ys[j] + 0.5
            if j == n and ex then tx, ty = ex, ey end
            if j == i + 1 then
                best, bestWet, bestRoad, bestLen = j, wet, roadLen, segLen
                -- one cell to the goal's: straight to the goal itself only when nothing is in the way
                if j == n and ex and not Clear(job, fx, fy, tx, ty, set, 0, ls[i], ls[j]) then P.keepLast = true end
            else
                local ok, len, ew = Clear(job, fx, fy, tx, ty, set, road, ls[i], ls[j])
                if not ok or len > LW.PIECE_MAX then break end
                -- (round 21) never a short cut deeper into a reach's edge than the walk's own steps went
                if ew and ew > 0 and ew > chainW + LW.EDGE_SLACK then break end
                best, bestWet, bestRoad, bestLen = j, wet, roadLen, segLen
            end
            -- (round 19) a drop (off an edge onto the surface under the one you'd walk on) ends a piece: its cell is
            -- a point, so you are led over the edge there
            if job.dropTo and job.dropTo[cells[j]] == cells[j - 1] then break end
        end
        local wx, wy = LW.Mid(D, xs[best], ys[best])
        local onRoad = bestLen > 0 and bestRoad / bestLen >= LW.ROAD_HINT and bestLen >= LW.ROAD_HINT_MIN
        local hint = (bestWet and "VIA_WALK_SWIM") or (onRoad and "VIA_WALK_ROAD")
            or (prevRoad and "VIA_WALK_ROAD_OFF") or "VIA_WALK_AROUND"
        -- a turn next to a wall, a drop or a house (tight): the arrow moves on only close to it, so the cut corner
        -- stays clear
        local tight = false
        local bx, by, bl = xs[best], ys[best], ls[best]
        local roofHere = Kind(V, bx, by, bl) == ROOF
        for dx = -1, 1 do for dy = -1, 1 do
            if (dx ~= 0 or dy ~= 0) and not tight then
                local ts = LinkTo(V, bx, by, bl, bx + dx, by + dy)
                if ts == 0 then tight = true
                elseif not roofHere then
                    local open = false
                    for t = 0, 3 do
                        if Bit(ts, t) and (Kind(V, bx + dx, by + dy, t) ~= ROOF or job.roofOk[Id(GY, bx + dx, by + dy, t)]) then open = true end
                    end
                    if not open then tight = true end
                end
            end
        end end
        -- (round 22) a turn beside a reach (its cell or one next to it in reach, or crossed by a reach's edge): the
        -- arrow moves on only close to it as well - a player let go 6 yd early cuts the corner into the reach
        if not tight and job.danger and LW.DANGER_TIGHT then
            for dx = -1, 1 do for dy = -1, 1 do
                if not tight and NL(V, bx + dx, by + dy) > 0 then
                    local l2 = (dx == 0 and dy == 0) and bl or nil
                    if Danger(job, bx + dx, by + dy, l2) > 1 or (LW.DANGER_EDGE
                        and EdgeList(job, bx + dx, by + dy, l2 or Ground(V, bx + dx, by + dy))) then
                        tight = true
                    end
                end
            end end
        end
        local drop = job.dropTo and job.dropTo[cells[best]] == cells[best - 1] or nil
        if drop then hint, tight = "VIA_WALK_DROP", true end
        pts[#pts + 1] = { wx, wy, hint, onRoad, bestWet, cell = cells[best], tight = tight, drop = drop, len = bestLen }
        prevRoad = onRoad
        i = best
    end
    P.i, P.prevRoad = i, prevRoad
    -- the last point is the goal's own cell: the caller's goal stands there (kept, tight, when the goal can't be walked
    -- to straight from the point before it, or the goal stands where nobody can: its cell's middle first)
    if job.found and #pts > 0 and not P.ended then
        if P.keepLast then pts[#pts].tight = true else pts[#pts] = nil end
    end
    -- (routing I, wander pin #87) a short piece off the road between two road pieces (under ROAD_HINT_MIN yd: a bend
    -- the straightening cut, a few cells beside the road) keeps "Follow the road": the text no longer flips to "Leave
    -- the road" and back within a second or two
    if LW.ROAD_GAP_KEEP and not P.ended then
        for k = 2, #pts - 1 do
            local q = pts[k]
            if q[3] == "VIA_WALK_ROAD_OFF" and (q.len or 0) < (LW.ROAD_HINT_MIN or 25)
                and pts[k - 1][3] == "VIA_WALK_ROAD" and pts[k + 1][3] == "VIA_WALK_ROAD" then
                q[3], q.roadGap = "VIA_WALK_ROAD", true
            end
        end
    end
    P.ended = true
    return true
end

-- Can the player at world (ax, ay) walk straight to world (bx, by) by the rules a finished walk's pieces keep (job:
-- the walk; its cells may be roofed / wet / beside a house)? From the surface(s) LW.Here follows. True when unsure
-- (no map, off it): the caller then goes on as before. The arrow moves on to the next point only when this holds,
-- so a corner cut by the reach radius never runs into a wall or through a house.
LW.SEES_FOLLOW = true   -- (round 11) Sees brings the floor tracker to your cell first (false: as before)
function LW.Sees(job, ax, ay, bx, by)
    if type(job) ~= "table" or not job.cells or not job.D then return true end
    local D = job.D
    if not job.V then return true end
    local set = job.cellSet
    if not set then
        set = {}
        job.cellLayer = {}
        for _, id in ipairs(job.cells) do
            set[id] = true
            local c = floor(id / 4)
            if not job.cellLayer[c] then job.cellLayer[c] = id % 4 end
        end
        job.cellSet = set
    end
    job.edge = job.edge or {}
    local fx, fy = (ax - D.x0) / D.cs, (ay - D.y0) / D.cs
    local tx, ty = (bx - D.x0) / D.cs, (by - D.y0) / D.cs
    local gx, gy = floor(fx), floor(fy)
    -- (within your own cell: always, as the walks themselves take it)
    if gx == floor(tx) and gy == floor(ty) then return true end
    local layers = {}
    local h = LW.here
    -- (round 11: the tracker follows you here first - it was only read when a walk was planned, so a cell walked
    -- into since fell back to all its surfaces: the Undercity's ruins over the canal "saw" a line the canal can't walk)
    if LW.SEES_FOLLOW and h and h.cont == job.cont and (h.gx ~= gx or h.gy ~= gy) and LW.raw[job.cont] then
        LW.Here(job.cont, ax, ay)
        h = LW.here
    end
    if h and h.cont == job.cont and h.gx == gx and h.gy == gy then
        -- (LEVEL: from your level only)
        if LW.LEVEL and h.level then layers[1] = h.level % 4
        else
            for _, id in ipairs(h.nodes) do layers[#layers + 1] = id % 4 end
        end
    end
    if #layers == 0 then
        local nl = NL(job.V, gx, gy)
        if nl == 0 then return true end
        for l = 0, nl - 1 do layers[#layers + 1] = l end
    end
    if NL(job.V, floor(tx), floor(ty)) == 0 then
        -- the point stands where the map keeps no surface (a goal inside a house, on a ledge): seen only through
        -- the walk's last cell (its way in): from there, or by a straight walk to that cell
        local last = job.cells[#job.cells]
        if not last then return true end
        local lx, ly = Split(job.GY, last)
        if gx == lx and gy == ly then return true end
        tx, ty = lx + 0.5, ly + 0.5
    end
    -- (a point on the walk: the line must arrive on the walk's own surface there, not a ledge over it)
    local lb = job.cellLayer and job.cellLayer[floor(tx) * job.GY + floor(ty)]
    for _, l in ipairs(layers) do
        if Clear(job, fx, fy, tx, ty, set, 0, l, lb) then return true end
    end
    return false
end

-- Runs a job to the end now (tests, tools): returns it.
function LW.Finish(job)
    while not LW.Run(job, 50) do end
    return job
end

-- ------------------------------------------------------------------ the frame driver
-- Pending jobs get one slice per frame (Compat After(0)); done jobs fire the bus so the arrow takes the new walk.
LW.pending = {}
local ticking = false
local function Tick()
    ticking = false
    -- one job a frame: the oldest queued first (2026-12-07: next() order follows table addresses, which differ from
    -- session to session - two jobs at once must always run in the same order)
    local job, seq
    for j, n in pairs(LW.pending) do
        local s = type(n) == "number" and n or 0
        if not seq or s < seq then job, seq = j, s end
    end
    if job then
        local ok, done = pcall(LW.Run, job, 1)
        if not ok or done then
            LW.pending[job] = nil
            job.done = true
            if ns.Bus and ns.Bus.Fire then ns.Bus.Fire("LiveWalkDone", job) end
        end
    end
    if next(LW.pending) then LW.Kick() end
end
function LW.Kick()
    if ticking then return end
    local Co = ns.Compat
    if not (Co and Co.After) then return end
    ticking = true
    Co.After(0, function()
        if ns.Errors and ns.Errors.Call then ns.Errors.Call("smartarrow", Tick) else Tick() end
    end)
end
-- (2026-12-10, Azshara hang: 484 searches waiting, the newest never reached) a hard cap on the queue: past
-- PENDING_MAX the oldest are given up (done, failed: no walk; their search tables let go). The arrow's own jobs are
-- kept apart by LW.KeepOnly; this cap is the safety net whatever queues them.
LW.PENDING_MAX = 3
function LW.Queue(job)
    if not LW.pending[job] then
        LW.queueSeq = (LW.queueSeq or 0) + 1
        LW.pending[job] = LW.queueSeq
        while true do
            local n, old, oldSeq = 0, nil, nil
            for j, s in pairs(LW.pending) do
                n = n + 1
                local q = type(s) == "number" and s or 0
                if j ~= job and (not oldSeq or q < oldSeq) then old, oldSeq = j, q end
            end
            if n <= LW.PENDING_MAX or not old then break end
            LW.pending[old] = nil
            old.done, old.failed = true, true
            old.g, old.prev, old.hid, old.hf, old.pull = nil, nil, nil, nil, nil
            LW.stats.dropped = (LW.stats.dropped or 0) + 1
        end
    end
    LW.Kick()
end
-- (2026-12-11) a fresh session for the searches: nothing queued, the frame driver idle, the creature reach tables
-- and decoded danger squares let go (the offline walks call it per walk: a queued search or a warm reach table from
-- the walk before moved where this walk's slices end - its verdict depended on the walks before it)
function LW.ClearQueue()
    for j in pairs(LW.pending) do LW.pending[j] = nil end
    ticking = false
    LW.queueSeq = 0
    LW.dangerReach, LW.dangerDec = {}, {}
end
end)
