-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Walks on Shortest Path Forever's walking grid, for tools\import\walkbake.lua and the routing_walk_all test
-- (v0.3.1 P1). SPF (https://github.com/cjber/shortest-path-forever, GPL-3.0-or-later, by Cillian Berragan) is read
-- from a LOCAL copy given at run time: its Nav headers, Data\Zones.lua and its own unchanged Routing\PathGrid.lua
-- run in an empty sandbox (only math / string / table / coroutine / os.clock), the clusters come from the cache
-- tools\import\spf-unpack.py wrote. Nothing of SPF is copied into the repository; callers keep only coordinates.
-- Roads (smart walk, 2026-12-03): SPF's Data\RoadCells.lua (road cover of each grid cell, made by SPF from the
-- client's road ground textures, with Polestar's (Fitz) road texture list, GPL-3.0-or-later; credited) is read as
-- data with our own reader of its documented format. A walk that must go round something prefers a road only when
-- the road leads the same way (W:Choose).
-- Optional facts from a LOCAL CMaNGOS classic-db SQL dump (GPL-3.0, read as text): creature spawn heights (to stand a
-- step's end on the NPC's floor, not a roof) and door / gate game objects (for the "Through the gate" hint).
-- Use: local SW = assert(loadfile(toolsDir .. "/import/spfwalk.lua"))()
--      local W = SW.Open({ spf = <SPF folder>, cache = <cache folder>, sql = <ClassicDB.sql or nil> })
--      local r = W:Leg(fromStep, toStep)   -- steps with map, x, y in percent, type, npc
local SW = { CORRIDOR = 12, MIN_YARDS = 10, SWIM = 3, CLIMB = 8, GATE_YARDS = 12, SNAP_CELLS = 4,
    FLOOR_CELLS = 6, FLOOR_GAP = 6, RETRY_EXP = 600000, LANDING_YARDS = 30, RETRY_YARDS = 2500, ROOF_COST = 6, ROOF_GAP = 25 }
local floor, sqrt, abs, max, min = math.floor, math.sqrt, math.abs, math.max, math.min

local FIELDS = { "graph", "grid", "height", "floor", "terrain", "ceiling" }
local NPC_TYPES = { accept = true, turnin = true, train = true, getfp = true, sethearth = true, learn = true }

-- An empty sandbox for SPF's files: only what they need, nothing that reaches the disk.
local function Sandbox(data)
    local env = {
        math = math, string = string, table = table, coroutine = coroutine, os = { clock = os.clock },
        ipairs = ipairs, pairs = pairs, next = next, select = select, type = type, tostring = tostring,
        tonumber = tonumber, setmetatable = setmetatable, getmetatable = getmetatable, rawget = rawget,
        rawset = rawset, rawequal = rawequal, error = error, assert = assert, pcall = pcall, unpack = unpack,
        print = function() end, ShortestPathForeverPathData = data,
    }
    return env
end
local function Run(path, env, ...)
    local chunk, err = loadfile(path)
    if not chunk then return nil, err end
    setfenv(chunk, env)
    return pcall(chunk, ...)
end

-- ------------------------------------------------------------------ CMaNGOS facts (optional)
local BUCKET = 32
local function Bkey(x, y) return floor(x / BUCKET) * 100000 + floor(y / BUCKET) end
local function ReadSql(path)
    local fh = io.open(path, "rb")
    if not fh then return nil end
    local tplFlags, goType = {}, {}
    local cr, go = {}, {}
    local NUM = "([%-%d%.eE]+)"
    for line in fh:lines() do
        local tbl = line:match("^INSERT INTO `([%w_]+)` VALUES ")
        if tbl == "creature_template" then
            -- Entry, Name, SubName, MinLevel, MaxLevel, ModelId1-4, Faction, Scale, Family, CreatureType, InhabitType,
            -- RegenerateStats, RacialLeader, NpcFlags: read only Entry and NpcFlags (the 17th field)
            local i, n, fields, buf, inq = 1, #line, nil, {}, false
            while i <= n do
                local c = line:sub(i, i)
                if inq then
                    if c == "\\" then i = i + 1 elseif c == "'" then inq = false end
                elseif c == "'" then inq = true
                elseif c == "(" and not fields then fields, buf = {}, {}
                elseif c == "," and fields then fields[#fields + 1] = table.concat(buf) buf = {}
                    if #fields == 17 then tplFlags[tonumber(fields[1])] = tonumber(fields[17]) end
                elseif c == ")" and fields then fields = nil
                elseif fields and #fields ~= 1 and #fields ~= 2 then buf[#buf + 1] = c end
                i = i + 1
            end
        elseif tbl == "gameobject_template" then
            -- entry, type, displayId, name: only DOOR objects (type 0) whose name says gate
            for entry, typ, name in line:gmatch("%((%d+),(%d+),%d+,'(.-)',") do
                if tonumber(typ) == 0 and name:lower():find("gate", 1, true) then goType[tonumber(entry)] = 0 end
            end
        elseif tbl == "creature" or tbl == "gameobject" then
            local into = tbl == "creature" and cr or go
            for _, id, map, x, y, z in line:gmatch("%((%d+),(%d+),(%d+),%d+," .. NUM .. "," .. NUM .. "," .. NUM) do
                map = tonumber(map)
                if map == 0 or map == 1 then
                    into[#into + 1] = { tonumber(id), map, tonumber(x), tonumber(y), tonumber(z) }
                end
            end
        end
    end
    fh:close()
    local db = { byId = { [0] = {}, [1] = {} }, npcs = { [0] = {}, [1] = {} }, doors = { [0] = {}, [1] = {} } }
    for _, c in ipairs(cr) do
        local p = { x = c[3], y = c[4], z = c[5] }
        local list = db.byId[c[2]][c[1]] or {}
        db.byId[c[2]][c[1]] = list
        list[#list + 1] = p
        if (tplFlags[c[1]] or 0) ~= 0 then
            local b = Bkey(p.x, p.y)
            db.npcs[c[2]][b] = db.npcs[c[2]][b] or {}
            table.insert(db.npcs[c[2]][b], p)
        end
    end
    for _, g in ipairs(go) do
        if goType[g[1]] == 0 then -- a gate
            local p = { x = g[3], y = g[4], z = g[5] }
            local b = Bkey(p.x, p.y)
            db.doors[g[2]][b] = db.doors[g[2]][b] or {}
            table.insert(db.doors[g[2]][b], p)
        end
    end
    return db
end
local function Near(tab, x, y, r, fn)
    if not tab then return end
    local bx, by, n = floor(x / BUCKET), floor(y / BUCKET), math.ceil(r / BUCKET)
    for i = bx - n, bx + n do for j = by - n, by + n do
        local l = tab[i * 100000 + j]
        if l then for _, p in ipairs(l) do
            local d = sqrt((p.x - x) ^ 2 + (p.y - y) ^ 2)
            if d <= r then fn(p, d) end
        end end
    end end
end

-- ------------------------------------------------------------------ opening
local W = {}
W.__index = W

function SW.Open(opts)
    local spf, cache = opts.spf, opts.cache
    local data = {}
    local env = Sandbox(data)
    local self = setmetatable({ reads = 0, states = {}, mainland = {}, notes = {} }, W)
    for _, map in ipairs({ 0, 1 }) do
        local ok, err = Run(spf .. "/Nav/Nav" .. map .. ".lua", env)
        if not ok then return nil, "SPF Nav header " .. map .. ": " .. tostring(err) end
        local D = env.ShortestPathForeverPathData[map]
        if type(D) ~= "table" then return nil, "SPF Nav header " .. map .. " has no data" end
        for _, f in ipairs(FIELDS) do
            local absent = {}
            setmetatable(D[f], { __index = function(t, key)
                if absent[key] then return nil end
                local fh = io.open(cache .. "/" .. map .. "/" .. key .. "." .. f, "rb")
                if not fh then absent[key] = true return nil end
                local s = fh:read("*a")
                fh:close()
                self.reads = self.reads + 1
                rawset(t, key, s)
                return s
            end })
        end
    end
    local ns = {}
    local ok, err = Run(spf .. "/Routing/PathGrid.lua", env, "ShortestPathForever", ns)
    if not ok or not ns.PathGrid then return nil, "SPF PathGrid.lua: " .. tostring(err) end
    self.PG, self.Path = ns.PathGrid, ns.Path
    self.Path.cacheKB, self.Path.clusters = 400 * 1024, 600
    -- SPF's own ceiling decoder (Routing\PathCeiling.lua, unchanged, same sandbox): a "structure" overhead surface
    -- over a node = a roof over it (inside a house, a crypt, a tent). Missing = no roof facts (W:Roofed says nil).
    self.roofs = Run(spf .. "/Routing/PathCeiling.lua", env, "ShortestPathForever", ns) and ns.PathCeilingAt ~= nil
    self.ns = ns
    local zns = {}
    ok, err = Run(spf .. "/Data/Zones.lua", env, "ShortestPathForever", zns)
    if not ok or type(zns.Zones) ~= "table" then return nil, "SPF Data/Zones.lua: " .. tostring(err) end
    self.zones = zns.Zones
    -- lift landings (P2): Data\Transports.lua's docks, read as data (world x / y / z); missing = no lift heights
    -- (a plain table: the file only runs itself when the namespace has no chunk list; only the docks are used,
    -- whatever else it builds may fail in this sandbox without harm)
    local tns = { Docks = {}, Transports = {}, TransportRoutes = {}, Routes = {} }
    Run(spf .. "/Data/Transports.lua", env, "ShortestPathForever", tns)
    self.docks = tns.Docks
    -- road cover (smart walk): Data\RoadCells.lua run as data in the same sandbox (only ns.RoadCells is read; never
    -- RoadEdges.lua / RoadNodeCoverage, those are recorded trails); missing = no road facts (W:Road says 0)
    local rns = {}
    if Run(spf .. "/Data/RoadCells.lua", env, "ShortestPathForever", rns) and type(rns.RoadCells) == "table" then
        self.roadCells = rns.RoadCells
    end
    if opts.sql then
        self.db = ReadSql(opts.sql)
        if not self.db then self.notes[#self.notes + 1] = "CMaNGOS dump not found: ends stand on the ground layer" end
    end
    return self
end

-- ------------------------------------------------------------------ grid helpers
local function key(k, n) return k * 100000 + n end
function W:State(map)
    local st = self.states[map]
    if not st then st = self.PG.State(map) self.states[map] = st end
    return st
end
function W:Global(st, k, node)
    local lc = self.PG.cellOf(st, k, node)
    local C = st.C
    return floor(k / st.ny) * C + floor(lc / C), (k % st.ny) * C + lc % C
end
local function CellWorld(st, gx, gy) return st.x0 + (gx + 0.5) * st.cs, st.y0 + (gy + 0.5) * st.cs end
function W:NodeWorld(st, k, n) return CellWorld(st, self:Global(st, k, n)) end

local oK, oN, oC = {}, {}, {}
function W:Steps(st, k, n, out)
    local gx, gy = self:Global(st, k, n)
    local c = 0
    for dx = -1, 1 do for dy = -1, 1 do
        if dx ~= 0 or dy ~= 0 then
            local ok, cnt = pcall(self.PG.neighbours, st, k, n, gx, gy, dx, dy, true, oK, oN, oC, false)
            if ok then
                for q = 1, cnt do
                    c = c + 1
                    local e = out[c] or {}
                    out[c] = e
                    e[1], e[2], e[3], e[4] = oK[q], oN[q], dx, dy
                end
            end
        end
    end end
    return c
end
function W:Wet(st, k, n) return st.val[k] ~= nil and st.val[k] and st.val[k][n + 1] == 2 end

function W:CellNodes(st, k, lc)
    local val = self.PG.grid(st, k)
    if not val then return {} end
    local out = {}
    if val[lc + 1] and val[lc + 1] ~= 0 then out[#out + 1] = lc end
    local f = st.at[k][-(lc + 1)]
    while f and st.at[k][f + 1] == lc do out[#out + 1] = f f = f + 1 end
    return out
end
function W:GroundZ(st, wx, wy)
    local k, lc = self.PG.locate(st, wx, wy)
    if not k then return nil end
    local nodes = self:CellNodes(st, k, lc)
    if #nodes == 0 then return nil end
    if #nodes == 1 then return st.z[k][nodes[1] + 1] end
    for _, n in ipairs(nodes) do
        local z = st.z[k][n + 1]
        if self.PG.ground(st.map, wx, wy, z) == nil then return z end
    end
    return st.z[k][nodes[1] + 1]
end
-- part of the walkable land (a flood reaches 300 nodes)?
function W:Mainland(st, k, n)
    local id = st.map * 1e9 + key(k, n)
    if self.mainland[id] ~= nil then return self.mainland[id] end
    local seen, q, qi, cnt, buf = { [key(k, n)] = true }, { { k, n } }, 1, 1, {}
    while qi <= #q and cnt < 300 do
        local v = q[qi] qi = qi + 1
        for i = 1, self:Steps(st, v[1], v[2], buf) do
            local s = buf[i]
            local kk = key(s[1], s[2])
            if not seen[kk] then seen[kk] = true cnt = cnt + 1 q[#q + 1] = { s[1], s[2] } end
        end
    end
    self.mainland[id] = cnt >= 300
    return self.mainland[id]
end
-- Which surface a step lands on (2026-12-04, round 10; the manager's call: "when the nearest surface in a direction is
-- a dead end (pocket), link the surface that continues"). A cell can hold two surfaces one step away the same way (a
-- bridge deck and the ground under it); a walker lands on the one nearest in height, unless that one is a dead end
-- going on that way and another one is not. Dead end: from the node, never stepping back against (dx, dy) (SPF's
-- steps whose direction has a dot product >= 0 with it: on or sideways), no node SW.AHEAD steps' worth farther that
-- way than the cell the step came from is reached, searching at most SW.AHEAD_NODES nodes (Thunder Bluff's bridge
-- onto Elder Rise: the ground under the deck ends 2 cells on; a ledge on Ruins of Alterac's slope: 3 nodes, while
-- the way on there turns 90 degrees). Used by the walk-map importer (walkmap.lua) and the wander judge's walker, so
-- both pick the same surface.
SW.AHEAD, SW.AHEAD_NODES = 4, 300
function W:Ahead(st, k, n, dx, dy)
    self.ahead = self.ahead or {}
    local id = (st.map * 1e9 + key(k, n)) * 9 + (dx + 1) * 3 + dy + 1
    local v = self.ahead[id]
    if v ~= nil then return v end
    v = false
    self.PG.grid(st, k)
    local tx, ty = self:Global(st, k, n)
    local sx, sy, dd = tx - dx, ty - dy, dx * dx + dy * dy
    local seen, q, qi, buf = { [key(k, n)] = true }, { { k, n } }, 1, {}
    while q[qi] and #q < SW.AHEAD_NODES and not v do
        local e = q[qi] qi = qi + 1
        for i = 1, self:Steps(st, e[1], e[2], buf) do
            local s = buf[i]
            local kk = key(s[1], s[2])
            if s[3] * dx + s[4] * dy >= 0 and not seen[kk] then
                seen[kk] = true
                self.PG.grid(st, s[1])
                local ax, ay = self:Global(st, s[1], s[2])
                if ((ax - sx) * dx + (ay - sy) * dy) / dd >= SW.AHEAD then v = true break end
                if not self:Buried(st, s[1], s[2]) then q[#q + 1] = { s[1], s[2] } end
            end
        end
    end
    self.ahead[id] = v
    return v
end
-- of m candidates one step (dx, dy) from a node at height z (kn(i) -> candidate i's k, n): the index of the one a
-- walker lands on (nearest in height; a dead end only when every one is)
function W:PickStep(st, z, m, dx, dy, kn)
    local best, bz, bestA, bzA
    for i = 1, m do
        local k, n = kn(i)
        self.PG.grid(st, k)
        local dz = abs(st.z[k][n + 1] - z)
        if not bz or dz < bz then best, bz = i, dz end
    end
    if m < 2 or not best then return best end
    local k0, n0 = kn(best)
    if self:Ahead(st, k0, n0, dx, dy) then return best end
    for i = 1, m do
        local k, n = kn(i)
        self.PG.grid(st, k)
        local dz = abs(st.z[k][n + 1] - z)
        if (not bzA or dz < bzA) and self:Ahead(st, k, n, dx, dy) then bestA, bzA = i, dz end
    end
    return bestA or best
end
-- (round 11) of a node's steps buf[1..cnt] (W:Steps): the set of indexes a walker takes - each way (dx, dy) only the
-- surface W:PickStep lands on, never into a pocket with no way out (W:Mainland) nor onto land under a city
-- (self.noBuried): the wander judge's own walker. SPF's grid also holds steps no walker on the map takes (a drop of
-- 17 yd off Thunder Bluff's Elder Rise ramp onto a roof), used by W:Walk with self.walkerOnly.
function W:WalkerPicks(st, k, n, buf, cnt)
    local z = st.z[k][n + 1]
    local byDir, out = {}, {}
    for q = 1, cnt do
        local s = buf[q]
        if self:Mainland(st, s[1], s[2]) and not (self.noBuried and self:Buried(st, s[1], s[2])) then
            local d = (s[3] + 1) * 3 + s[4] + 1
            local list = byDir[d] or {}
            byDir[d] = list
            list[#list + 1] = q
        end
    end
    for _, list in pairs(byDir) do
        local s0 = buf[list[1]]
        local p = self:PickStep(st, z, #list, s0[3], s0[4], function(i) return buf[list[i]][1], buf[list[i]][2] end)
        if p then out[list[p]] = true end
    end
    return out
end
-- Land under a city (2026-12-04): SPF keeps the land surface under a big built floor (Stormwind's streets stand ~35 yd
-- over a flat sheet of land, Grommash Hold ~30 yd over the valley floor) as walkable and joined to the land round it,
-- but no player can get there. A land node is buried when a built (not land) node stands at least BURY_DZ yd over it
-- in its cell and at least BURY_SHARE of the cells round it (BURY_R) are like that too (a bridge or an arch over a
-- road covers only a strip: the road stays).
SW.BURY_DZ, SW.BURY_R, SW.BURY_SHARE = 15, 5, 0.6
-- the covered land node of global cell (gx, gy), or false
function W:CoveredLand(st, gx, gy)
    st.covered = st.covered or {}
    local id = gx * st.GY + gy
    local v = st.covered[id]
    if v ~= nil then return v end
    v = false
    local C = st.C
    if gx >= 0 and gy >= 0 and gx < st.GX and gy < st.GY then
        local k, lc = floor(gx / C) * st.ny + floor(gy / C), (gx % C) * C + gy % C
        if self.PG.grid(st, k) then
            local wx, wy = CellWorld(st, gx, gy)
            local land, top
            for _, n in ipairs(self:CellNodes(st, k, lc)) do
                local z = st.z[k][n + 1]
                if self.PG.ground(st.map, wx, wy, z) == nil then
                    if not land or z < land[2] then land = { n, z } end
                elseif not top or z > top then
                    top = z
                end
            end
            if land and top and top - land[2] >= SW.BURY_DZ then v = land[1] end
            if not land and not top then v = nil end
        end
    end
    if v == nil then st.covered[id] = "none" return "none" end
    st.covered[id] = v
    return v
end
function W:Buried(st, k, n)
    local gx, gy = self:Global(st, k, n)
    if self:CoveredLand(st, gx, gy) ~= n then return false end
    st.buried = st.buried or {}
    local id = gx * st.GY + gy
    local b = st.buried[id]
    if b ~= nil then return b end
    local any, cov = 0, 0
    for dx = -SW.BURY_R, SW.BURY_R do for dy = -SW.BURY_R, SW.BURY_R do
        local c = self:CoveredLand(st, gx + dx, gy + dy)
        if c ~= "none" then
            any = any + 1
            if c then cov = cov + 1 end
        end
    end end
    b = cov >= SW.BURY_SHARE * any
    st.buried[id] = b
    return b
end

-- the end node: cheapest of distance + 2 x height gap within SNAP_CELLS that joins the walkable land
function W:Snap(st, wx, wy, zref)
    local gx, gy = floor((wx - st.x0) / st.cs), floor((wy - st.y0) / st.cs)
    local C, R = st.C, SW.SNAP_CELLS
    local cands = {}
    for dx = -R, R do for dy = -R, R do
        local tx, ty = gx + dx, gy + dy
        local k, lc = floor(tx / C) * st.ny + floor(ty / C), (tx % C) * C + ty % C
        if tx >= 0 and ty >= 0 and tx < st.GX and ty < st.GY and self.PG.grid(st, k) then
            local cx, cy = CellWorld(st, tx, ty)
            for _, n in ipairs(self:CellNodes(st, k, lc)) do
                -- (W.noBuried: never onto land under a city, W:Buried)
                if st.val[k][n + 1] ~= 2 and not (self.noBuried and self:Buried(st, k, n)) then
                    local d = sqrt((cx - wx) ^ 2 + (cy - wy) ^ 2)
                    local z = st.z[k][n + 1]
                    cands[#cands + 1] = { k = k, n = n, d = d, gap = zref and abs(z - zref) or 0,
                        cost = d + 2 * (zref and abs(z - zref) or 0), id = key(k, n) }
                end
            end
        end
    end end
    table.sort(cands, function(a, b) if a.cost ~= b.cost then return a.cost < b.cost end return a.id < b.id end)
    for _, c in ipairs(cands) do
        if self:Mainland(st, c.k, c.n) then return c end
    end
    return nil
end

-- A* (binary heap) over SPF's steps; a swum yard counts SW.SWIM yards
-- road: a yard off the road counts SW.ROAD_OFF yards (scaled by the cell's road cover), for W:Choose
function W:Walk(st, fk, fn, tk, tn, limit, maxExp, road)
    local tgx, tgy = self:Global(st, tk, tn)
    local cs = st.cs
    local function h(k, n) local gx, gy = self:Global(st, k, n) return sqrt((gx - tgx) ^ 2 + (gy - tgy) ^ 2) * cs end
    local hk, hn, hf, hs = {}, {}, {}, 0
    local function push(k, n, f)
        hs = hs + 1
        local i = hs
        while i > 1 do
            local p = floor(i / 2)
            if hf[p] <= f then break end
            hk[i], hn[i], hf[i] = hk[p], hn[p], hf[p]
            i = p
        end
        hk[i], hn[i], hf[i] = k, n, f
    end
    local function pop()
        local k, n = hk[1], hn[1]
        local lk, ln, lf = hk[hs], hn[hs], hf[hs]
        hs = hs - 1
        local i = 1
        while true do
            local c = i * 2
            if c > hs then break end
            if c + 1 <= hs and hf[c + 1] < hf[c] then c = c + 1 end
            if hf[c] >= lf then break end
            hk[i], hn[i], hf[i] = hk[c], hn[c], hf[c]
            i = c
        end
        if hs > 0 then hk[i], hn[i], hf[i] = lk, ln, lf end
        return k, n
    end
    -- spot rounds (self.strict): a yard under a roof counts ROOF_COST yards (round a house, not through it), unless
    -- an end is under one (a spot in a cave camp's hut)
    -- (round 22, judge review round 21 #1) forceRoofCost: roofs priced even when the start or goal is roofed (the
    -- wander judge's danger-aware walk whose roofed spots it grants: never a building cut through for free)
    local roofCost = self.strict and (self.forceRoofCost or not (self:Roofed(st, fk, fn) or self:Roofed(st, tk, tn)))
        and SW.ROOF_COST or nil
    -- (smart walk) and a cell beside a house (not a street: road cover under half) counts EDGE_COST: the walk keeps
    -- off the garden fences and walls the 8-yd grid can miss
    local roadOff = road and self.roadCells and SW.ROAD_OFF or nil
    local g, prev, closed = { [key(fk, fn)] = 0 }, {}, {}
    local goal = key(tk, tn)
    push(fk, fn, h(fk, fn))
    local exp, buf = 0, {}
    while hs > 0 do
        local k, n = pop()
        local ck = key(k, n)
        if ck == goal then break end
        if not closed[ck] then
            closed[ck] = true
            exp = exp + 1
            if exp > maxExp then return nil end
            local gc = g[ck]
            if gc + h(k, n) <= limit then
                local wetHere = self:Wet(st, k, n)
                local cnt = self:Steps(st, k, n, buf)
                local only = self.walkerOnly and self:WalkerPicks(st, k, n, buf, cnt)
                for q = 1, cnt do
                    local s = buf[q]
                    local nk = key(s[1], s[2])
                    -- (smart walk, self.roomHard: first try round our own building outlines, never into one)
                    -- (self.noBuried: never onto the land under a city, W:Buried)
                    -- (self.walkerOnly: only the step a walker takes each way, W:WalkerPicks)
                    if not closed[nk] and not (only and not only[q]) and not (self.roomHard and self:InRoom(st, s[1], s[2]))
                        and not (self.noBuried and self:Buried(st, s[1], s[2])) then
                        local wet = wetHere or self:Wet(st, s[1], s[2])
                        local d = gc + sqrt(s[3] * s[3] + s[4] * s[4]) * cs * (wet and SW.SWIM or 1)
                            -- (self.roofFree: a roofed spot a test judge counts as open - a high-ceiling street)
                            * ((roofCost and (self:Roofed(st, s[1], s[2]) or self:InRoom(st, s[1], s[2], true))
                                and not (self.roofFree and self.roofFree(st, s[1], s[2]))) and roofCost or 1)
                            * ((roofCost and self:Edge(st, s[1], s[2]) and self:Road(st, s[1], s[2]) < 0.5) and SW.EDGE_COST or 1)
                            * (roadOff and (1 + (1 - self:Road(st, s[1], s[2])) * (roadOff - 1)) or 1)
                            -- (self.costOf: a test judge's own extra price of a spot - the danger walk, round 14)
                            * (self.costOf and self.costOf(st, s[1], s[2]) or 1)
                        if not g[nk] or d < g[nk] then
                            g[nk], prev[nk] = d, ck
                            push(s[1], s[2], d + h(s[1], s[2]))
                        end
                    end
                end
            end
        end
    end
    if not g[goal] then return nil end
    local chain, at = {}, goal
    while at do
        local k, n = floor(at / 100000), at % 100000
        local wx, wy = self:NodeWorld(st, k, n)
        table.insert(chain, 1, { k = k, n = n, wx = wx, wy = wy, z = st.z[k][n + 1], wet = self:Wet(st, k, n) })
        at = prev[at]
    end
    return chain
end

local function SegDist(px, py, ax, ay, bx, by)
    local vx, vy = bx - ax, by - ay
    local l2 = vx * vx + vy * vy
    local t = l2 > 0 and max(0, min(1, ((px - ax) * vx + (py - ay) * vy) / l2)) or 0
    return sqrt((px - ax - t * vx) ^ 2 + (py - ay - t * vy) ^ 2)
end
SW.SegDist = SegDist

-- Corridor check: from node (ak, an) to node (bk, bn) within D yd of the straight segment, at most 1.3x its length
-- (+16 yd): a player who follows the arrow there only sidesteps (trees, posts, rails), never meets a wall.
-- anySurface: any surface of (bk, bn)'s cell counts as arrived (a player led to a spot on the map, not to a floor);
-- then it also returns the node reached.
function W:Corridor(st, ak, an, bk, bn, D, anySurface)
    D = D or SW.CORRIDOR
    local ax, ay = self:NodeWorld(st, ak, an)
    local bx, by = self:NodeWorld(st, bk, bn)
    local len = sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
    local limit = len * 1.3 + 16
    local goal = key(bk, bn)
    local gx, gy = self:Global(st, bk, bn)
    local function Arrived(k, n)
        if key(k, n) == goal then return true end
        if not anySurface then return false end
        local x, y = self:Global(st, k, n)
        return x == gx and y == gy
    end
    local g, closed, open = { [key(ak, an)] = 0 }, {}, { { ak, an, len } }
    local buf, exp = {}, 0
    while #open > 0 do
        local bi = 1
        for i = 2, #open do if open[i][3] < open[bi][3] then bi = i end end
        local cur = open[bi]
        open[bi] = open[#open] open[#open] = nil
        local ck = key(cur[1], cur[2])
        if Arrived(cur[1], cur[2]) then return true, cur[1], cur[2] end
        if not closed[ck] then
            closed[ck] = true
            exp = exp + 1
            if exp > 4000 then return false end
            for q = 1, self:Steps(st, cur[1], cur[2], buf) do
                local s = buf[q]
                local nk = key(s[1], s[2])
                if not closed[nk] then
                    local wx, wy = self:NodeWorld(st, s[1], s[2])
                    if SegDist(wx, wy, ax, ay, bx, by) <= D then
                        local d = g[ck] + sqrt(s[3] * s[3] + s[4] * s[4]) * st.cs
                        local hh = sqrt((bx - wx) ^ 2 + (by - wy) ^ 2)
                        if d + hh <= limit and (not g[nk] or d < g[nk]) then
                            g[nk] = d
                            open[#open + 1] = { s[1], s[2], d + hh }
                        end
                    end
                end
            end
        end
    end
    return false
end

-- Openness of a spot (spawn spot tours, tools\import\spottour.lua): the share of the grid cells in the ring
-- OPEN_IN..OPEN_OUT yd round the spot's node that a short walk reaches (at most 1.25 x the straight line + 4 yd).
-- Open ground is near 1; a spot boxed in by walls (inside a house, a walled yard) or against a cliff is low.
-- Returns share, node (nil when the spot doesn't snap to the walkable grid).
SW.OPEN_IN, SW.OPEN_OUT = 16, 32
function W:Openness(st, wx, wy, z)
    local a = self:Snap(st, wx, wy, z)
    if not a then return nil end
    local lim = SW.OPEN_OUT * 1.25 + 4
    local g, open, buf, best = { [key(a.k, a.n)] = 0 }, { { a.k, a.n, 0 } }, {}, {}
    while #open > 0 do
        local bi = 1
        for i = 2, #open do if open[i][3] < open[bi][3] then bi = i end end
        local cur = open[bi]
        open[bi] = open[#open] open[#open] = nil
        local ck = key(cur[1], cur[2])
        if cur[3] <= g[ck] then
            local gx, gy = self:Global(st, cur[1], cur[2])
            local cell = gx * 100000 + gy
            if not best[cell] or cur[3] < best[cell] then best[cell] = cur[3] end
            for q = 1, self:Steps(st, cur[1], cur[2], buf) do
                local s = buf[q]
                local nk = key(s[1], s[2])
                local d = cur[3] + sqrt(s[3] * s[3] + s[4] * s[4]) * st.cs
                if d <= lim and (not g[nk] or d < g[nk]) then
                    g[nk] = d
                    open[#open + 1] = { s[1], s[2], d }
                end
            end
        end
    end
    local agx, agy = self:Global(st, a.k, a.n)
    local R = math.ceil(SW.OPEN_OUT / st.cs)
    local tot, ok = 0, 0
    for dx = -R, R do for dy = -R, R do
        local e = sqrt(dx * dx + dy * dy) * st.cs
        if e >= SW.OPEN_IN and e <= SW.OPEN_OUT then
            tot = tot + 1
            local b = best[(agx + dx) * 100000 + agy + dy]
            if b and b <= e * 1.25 + 4 then ok = ok + 1 end
        end
    end end
    return tot > 0 and ok / tot or nil, a
end

-- Roofed (v0.3.1 spot fix 2): node (k, n) has a building's surface over it (SPF's ceiling data, kind "structure"):
-- inside a house, a crypt, under a tent roof. A cave's rock ("terrain") is not a building, nor is anything more than
-- ROOF_GAP yd up (Teldrassil's canopy, 200+ yd over the forest floor). Returns roofed, the gap. nil = no roof facts.
function W:Roofed(st, k, n)
    if not self.roofs then return nil end
    self.roofMemo = self.roofMemo or {}
    local id = st.map * 1e9 + key(k, n)
    local hit = self.roofMemo[id]
    if hit ~= nil then return hit ~= false, hit or nil end
    local wx, wy = self:NodeWorld(st, k, n)
    local z = st.z[k][n + 1]
    local ok, h, kind, sh = pcall(self.PG.ceiling, st.map, wx, wy, z)
    local roof = ok and h ~= nil and ((kind == "structure" and h) or sh) or nil
    hit = roof and roof - z or false
    if hit and hit > SW.ROOF_GAP then hit = false end
    self.roofMemo[id] = hit
    return hit ~= false, hit or nil
end

-- ------------------------------------------------------------------ roads (smart walk, 2026-12-03)
-- A road is used only when it really leads the same way (the user: "only when it makes sens, dont have players go to
-- a road just to go there"): W:Choose bakes the best house-free walk without roads (or takes the straight line when
-- it can be walked) and the road walk, and keeps the road walk only when it is at most ROAD_EXTRA longer (min
-- ROAD_EXTRA_MIN yd), runs at least ROAD_MIN yd and ROAD_SHARE_MIN of its length on road (the road leads the same
-- way: a walk that only touches a road isn't one), and ROAD_GAIN yd more on road than the other. Legs shorter than
-- ROAD_OPEN_MIN yd that can be walked straight stay straight.
SW.ROAD_FULL, SW.ROAD_OFF, SW.EDGE_COST = 0.5, 2, 1.5
SW.ROAD_EXTRA, SW.ROAD_EXTRA_MIN, SW.ROAD_MIN, SW.ROAD_GAIN, SW.ROAD_SHARE_MIN = 0.2, 8, 40, 20, 0.6
SW.ROAD_OPEN_MIN = 60
SW.ROAD_KEEP, SW.ROAD_BEND = 0.75, 6       -- Pull: a piece keeps 75 % of the road it replaces, unless within 6 yd of it
SW.ROAD_HINT, SW.ROAD_SHARE = 40, 0.7      -- "Follow the road": a piece with 40+ yd on road and 70 % of its length

local RB64 = {}
do
    local s = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    for i = 1, #s do RB64[s:byte(i)] = i - 1 end
end
-- cluster k's road cover { [local cell] = 0..1 } (runs of 2 base64 length symbols + 1 cover symbol, x-major)
function W:RoadSet(st, k)
    self.roadMemo = self.roadMemo or {}
    local id = st.map * 1e7 + k
    local set = self.roadMemo[id]
    if set then return set end
    set = {}
    local list = self.roadCells and self.roadCells[st.map]
    local s = list and list[k + 1] or ""
    local lc, pos = 0, 1
    while pos + 2 <= #s do
        local a, b, c = RB64[s:byte(pos)], RB64[s:byte(pos + 1)], RB64[s:byte(pos + 2)]
        if not (a and b and c) then break end
        local run = a * 64 + b
        if c > 0 then for cell = lc, lc + run - 1 do set[cell] = c / 63 end end
        lc, pos = lc + run, pos + 3
    end
    self.roadMemo[id] = set
    return set
end
-- road share of a node's cell, 0..1 (cover ROAD_FULL and up = 1)
function W:Road(st, k, n)
    if not self.roadCells then return 0 end
    local lc = self.PG.cellOf(st, k, n)
    local c = lc and self:RoadSet(st, k)[lc] or 0
    return min(1, c / SW.ROAD_FULL)
end
function W:RoadAt(st, wx, wy)
    if not self.roadCells then return 0 end
    local k, lc = self.PG.locate(st, wx, wy)
    if not k then return 0 end
    return min(1, (self:RoadSet(st, k)[lc] or 0) / SW.ROAD_FULL)
end
-- a node beside a house: one of the 4 cells next to it has a roofed node near its height (the node itself not roofed)
function W:Edge(st, k, n)
    if not self.roofs then return false end
    self.edgeMemo = self.edgeMemo or {}
    local id = st.map * 1e9 + key(k, n)
    local hit = self.edgeMemo[id]
    if hit ~= nil then return hit end
    hit = false
    if not self:Roofed(st, k, n) then
        local gx, gy = self:Global(st, k, n)
        local z, C = st.z[k][n + 1], st.C
        for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
            local tx, ty = gx + d[1], gy + d[2]
            if tx >= 0 and ty >= 0 and tx < st.GX and ty < st.GY then
                local k2, lc2 = floor(tx / C) * st.ny + floor(ty / C), (tx % C) * C + ty % C
                if self.PG.grid(st, k2) then
                    for _, n2 in ipairs(self:CellNodes(st, k2, lc2)) do
                        if abs(st.z[k2][n2 + 1] - z) <= SW.CLIMB and self:Roofed(st, k2, n2) then hit = true break end
                    end
                end
            end
            if hit then break end
        end
    end
    self.edgeMemo[id] = hit
    return hit
end
-- yards of chain[i..j] (along the walk) and how many of them on road
function W:ChainRoad(st, chain, i, j)
    local len, road = 0, 0
    for q = i + 1, j do
        local d = sqrt((chain[q].wx - chain[q - 1].wx) ^ 2 + (chain[q].wy - chain[q - 1].wy) ^ 2)
        len = len + d
        road = road + d * self:Road(st, chain[q].k, chain[q].n)
    end
    return road, len
end
-- yards of the straight line on road (samples every half cell)
function W:LineRoad(st, ax, ay, bx, by)
    local len = sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
    local n = max(1, math.ceil(len / (st.cs / 2)))
    local road = 0
    for i = 1, n do
        local u = (i - 0.5) / n
        road = road + self:RoadAt(st, ax + (bx - ax) * u, ay + (by - ay) * u)
    end
    return road * len / n, len
end
-- the road walk or the plain one (see SW.ROAD_*). plain = the house-free walk without roads (nil: the leg is
-- straight-open, then its length is the straight line). Returns chain, onRoad (true = the road walk won), info.
function W:Choose(st, a, b, yards, plain, limit, maxExp)
    if not self.roadCells then return plain, false end
    local open = plain == nil
    if open and yards < SW.ROAD_OPEN_MIN then return nil, false end
    local road = self:Walk(st, a.k, a.n, b.k, b.n, limit, maxExp, true)
    if not road then return plain, false end
    local rr, rl = self:ChainRoad(st, road, 1, #road)
    local pr, pl
    if plain then pr, pl = self:ChainRoad(st, plain, 1, #plain)
    else
        local ax, ay = self:NodeWorld(st, a.k, a.n)
        local bx, by = self:NodeWorld(st, b.k, b.n)
        pr, pl = self:LineRoad(st, ax, ay, bx, by)
    end
    local allowed = max(SW.ROAD_EXTRA_MIN, SW.ROAD_EXTRA * pl)
    local info = { roadLen = rl, roadOn = rr, plainLen = pl, plainOn = pr, allowed = allowed }
    if rl - pl <= allowed and rr >= SW.ROAD_MIN and rr >= SW.ROAD_SHARE_MIN * rl and rr >= pr + SW.ROAD_GAIN then
        return road, true, info
    end
    return plain, false, info
end

-- Our own building outlines (smart walk): the indoor rooms of the connector data (a chapel, a crypt, a cave), as
-- world polygons. The 8-yd grid can miss a building's corner; a walk piece never cuts through an outline we drew
-- (more than ROOM_END yd from its own ends: a door point sits right at the wall), and the walk prices a yard inside
-- one like a yard under a roof; a room holding an end of the leg is that walk's own (a camp in a cave, W:OwnRooms).
-- SR = the addon's SmartRoute, built.
SW.ROOM_END = 3
SW.START_OFF = 10   -- a walk whose start node lies farther than this from the step's spot gets that node as point 1
function W:SetRooms(SR)
    self.rooms, self.cities = {}, {}
    -- (2026-12-07) in room id order: pairs() order of string keys differs per process, and the lists below are
    -- searched first-match
    local ids = {}
    for id in pairs(SR and SR.rooms or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, rid in ipairs(ids) do
        local r = SR.rooms[rid]
        -- (round 17) whole cities under a roof, for EndZ (their spots stand on the city's floor)
        if r.indoor and r.grid and r.poly then
            local poly, cont = {}, nil
            for _, p in ipairs(r.poly) do
                local wx, wy, c = self:ToWorld(r.map, p[1] * 100, p[2] * 100)
                if not wx then poly = nil break end
                cont = cont or c
                poly[#poly + 1] = { wx, wy }
            end
            if poly then
                local R = { id = r.id, cont = cont, poly = poly, minx = math.huge, maxx = -math.huge, miny = math.huge, maxy = -math.huge }
                for _, p in ipairs(poly) do
                    R.minx, R.maxx = min(R.minx, p[1]), max(R.maxx, p[1])
                    R.miny, R.maxy = min(R.miny, p[2]), max(R.maxy, p[2])
                end
                self.cities[#self.cities + 1] = R
            end
        end
        if r.indoor and not r.grid then
            local poly, cont = {}, nil
            for _, p in ipairs(r.poly) do
                local wx, wy, c = self:ToWorld(r.map, p[1] * 100, p[2] * 100)
                if not wx then poly = nil break end
                cont = cont or c
                poly[#poly + 1] = { wx, wy }
            end
            if poly then
                local R = { id = r.id, cont = cont, poly = poly, minx = math.huge, maxx = -math.huge, miny = math.huge, maxy = -math.huge }
                for _, p in ipairs(poly) do
                    R.minx, R.maxx = min(R.minx, p[1]), max(R.maxx, p[1])
                    R.miny, R.maxy = min(R.miny, p[2]), max(R.maxy, p[2])
                end
                self.rooms[#self.rooms + 1] = R
            end
        end
    end
    table.sort(self.rooms, function(a, b) return a.id < b.id end)
end
local function InPolyW(poly, x, y)
    local inside, j = false, #poly
    for i = 1, #poly do
        local xi, yi, xj, yj = poly[i][1], poly[i][2], poly[j][1], poly[j][2]
        if (yi > y) ~= (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi then inside = not inside end
        j = i
    end
    return inside
end
-- a node inside one of our building outlines (any = also the leg's own: the walk prices every outline like a roof,
-- so it goes into the goal's cave as late as it can and out of the start's as soon as it can; the arrow leads
-- straight to a goal once you are in its room)
function W:InRoom(st, k, n, any)
    if not self.rooms or #self.rooms == 0 then return false end
    self.roomMemo = self.roomMemo or {}
    local id = st.map * 1e9 + key(k, n)
    local hit = self.roomMemo[id]
    if hit == nil then
        local wx, wy = self:NodeWorld(st, k, n)
        local R
        for _, r in ipairs(self.rooms) do
            if r.cont == st.map and wx >= r.minx and wx <= r.maxx and wy >= r.miny and wy <= r.maxy and InPolyW(r.poly, wx, wy) then
                R = r.id break
            end
        end
        hit = R or false
        self.roomMemo[id] = hit
    end
    return hit ~= false and (any or not (self.ownRooms and self.ownRooms[hit]))
end
-- the leg's own rooms (an end inside a cave or a building: that walk goes in there), for RoomAtW / InRoom / CrossesRoom
function W:OwnRooms(cont, ax, ay, bx, by)
    local own = {}
    for _, R in ipairs(self.rooms or {}) do
        if R.cont == cont and (InPolyW(R.poly, ax, ay) or InPolyW(R.poly, bx, by)) then own[R.id] = true end
    end
    self.ownRooms = own
end
-- the room a straight piece cuts through (world coordinates on continent st.map), or nil
function W:CrossesRoom(st, ax, ay, bx, by)
    if not self.rooms or #self.rooms == 0 then return nil end
    local len = sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
    if len <= 2 * SW.ROOM_END then return nil end
    for _, R in ipairs(self.rooms) do
        if R.cont == st.map and max(ax, bx) >= R.minx and min(ax, bx) <= R.maxx and max(ay, by) >= R.miny
            and min(ay, by) <= R.maxy and not (self.ownRooms and self.ownRooms[R.id]) then
            local s = SW.ROOM_END
            while s <= len - SW.ROOM_END do
                local u = s / len
                if InPolyW(R.poly, ax + (bx - ax) * u, ay + (by - ay) * u) then return R.id end
                s = s + 1
            end
        end
    end
    return nil
end

-- Straight (v0.3.1 spot fix 3): can the straight line from node a to node b ({ k, n }) be walked as the arrow points,
-- cell by cell over SPF's own steps (walls, fences, steep slopes block a step)? A player who follows a straight
-- arrow walks into a wall: the corridor check (12 yd to each side) lets a walk round a small house pass, this doesn't.
-- roofOk: going under a roof is fine (the walk itself goes through that building); else a roofed cell on the line
-- that neither end is under = through a house. Returns true, or false, why ("wall" / "roof"), world x, y there.
SW.LINE_STEP = 0.25   -- of a cell: the samples along the line
function W:Straight(st, a, b, roofOk)
    local ax, ay = self:NodeWorld(st, a.k, a.n)
    local bx, by = self:NodeWorld(st, b.k, b.n)
    local cs = st.cs
    local len = sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
    local roofEnd = roofOk or self:Roofed(st, a.k, a.n) or self:Roofed(st, b.k, b.n)
    local ck, cn = a.k, a.n
    local cgx, cgy = self:Global(st, ck, cn)
    local tgx, tgy = self:Global(st, b.k, b.n)
    local buf = {}
    local function StepTo(k, n, dx, dy, z)
        local best, bz
        for q = 1, self:Steps(st, k, n, buf) do
            local s = buf[q]
            if s[3] == dx and s[4] == dy then
                local dz = abs(st.z[s[1]][s[2] + 1] - z)
                if not bz or dz < bz then best, bz = { s[1], s[2] }, dz end
            end
        end
        return best
    end
    local nSamp = max(1, math.ceil(len / (cs * SW.LINE_STEP)))
    local function CellAt(i)
        if i >= nSamp then return tgx, tgy end
        local u = i / nSamp
        return floor((ax + (bx - ax) * u - st.x0) / cs), floor((ay + (by - ay) * u - st.y0) / cs)
    end
    local i = 0
    while i < nSamp do
        i = i + 1
        local u = i / nSamp
        local x, y = ax + (bx - ax) * u, ay + (by - ay) * u
        local gx, gy = CellAt(i)
        if gx ~= cgx or gy ~= cgy then
            local dx, dy = gx - cgx, gy - cgy
            if abs(dx) > 1 or abs(dy) > 1 then return false, "wall", x, y end
            local z = st.z[ck][cn + 1]
            local nxt
            if dx == 0 or dy == 0 then
                -- the line passes close by a cell corner (centre to centre on a diagonal): the grid's own diagonal
                -- step to the cell after the next one comes first, as the walk takes it
                for i2 = i + 1, math.min(nSamp, i + 2) do
                    local hx, hy = CellAt(i2)
                    if (hx ~= gx or hy ~= gy) then
                        local ex, ey = hx - cgx, hy - cgy
                        if abs(ex) == 1 and abs(ey) == 1 then
                            local d = StepTo(ck, cn, ex, ey, z)
                            if d then nxt, gx, gy, i = d, hx, hy, i2 end
                        end
                        break
                    end
                end
            end
            nxt = nxt or StepTo(ck, cn, dx, dy, z)
            if not nxt and dx ~= 0 and dy ~= 0 then
                -- a diagonal over a corner: either way round it
                for _, o in ipairs({ { dx, 0, 0, dy }, { 0, dy, dx, 0 } }) do
                    local m = StepTo(ck, cn, o[1], o[2], z)
                    if m then
                        local ok2 = true
                        if not roofEnd and self:Roofed(st, m[1], m[2]) then ok2 = false end
                        local e = ok2 and StepTo(m[1], m[2], o[3], o[4], st.z[m[1]][m[2] + 1]) or nil
                        if e then nxt = e break end
                    end
                end
            end
            if not nxt then return false, "wall", x, y end
            ck, cn = nxt[1], nxt[2]
            cgx, cgy = gx, gy
            if not roofEnd and self:Roofed(st, ck, cn) then return false, "roof", x, y end
        end
    end
    -- arrived on b's floor (not on a floor above / below it)
    if (ck ~= b.k or cn ~= b.n) and abs(st.z[ck][cn + 1] - st.z[b.k][b.n + 1]) > SW.CLIMB then return false, "wall", bx, by end
    return true
end

-- Greedy pull: the farthest walk node the corridor check still reaches (galloping, then halving). Returns indexes.
-- footSafe (P5): a piece must also pass W:FootOk (every spot on it reaches its end).
-- self.strict (spot rounds): a piece must also be walkable straight (W:Straight), under a roof only at its ends.
function W:Pull(st, chain, D, footSafe)
    local out, i = {}, 1
    while i < #chain do
        local function ok(j)
            if not self:Corridor(st, chain[i].k, chain[i].n, chain[j].k, chain[j].n, D) then return false end
            -- (a walk that must go through a building gets a point where it goes in and where it comes out: a piece
            -- may only be under a roof at its own ends, so the arrow points at the door, not through the walls)
            if self.strict and not self:Straight(st, chain[i], chain[j]) then return false end
            -- (smart walk) never through one of our own building outlines (unless the walk itself is in there)
            if self.strict and not self.roomsCrossed
                and self:CrossesRoom(st, chain[i].wx, chain[i].wy, chain[j].wx, chain[j].wy) then
                return false
            end
            -- (smart walk) a road walk stays on its road: a piece may not cut a bend across the fields
            if self.pullRoad and j - i > 1 then
                local cr = self:ChainRoad(st, chain, i, j)
                if cr >= 16 then
                    local a, b, dev = chain[i], chain[j], 0
                    for q = i + 1, j - 1 do dev = max(dev, SegDist(chain[q].wx, chain[q].wy, a.wx, a.wy, b.wx, b.wy)) end
                    if dev > SW.ROAD_BEND and self:LineRoad(st, a.wx, a.wy, b.wx, b.wy) < SW.ROAD_KEEP * cr then
                        return false
                    end
                end
            end
            if footSafe and not self:FootOk(st, chain, i, j) then
                self.footRejects = (self.footRejects or 0) + 1
                return false
            end
            return true
        end
        local lo, step, hi = i + 1, 1, nil
        while true do
            local j = min(#chain, i + step * 2)
            if ok(j) then
                lo = j
                if j == #chain then break end
                step = step * 2
            else hi = j break end
        end
        if hi then
            while hi - lo > 1 do
                local mid = floor((lo + hi) / 2)
                if ok(mid) then lo = mid else hi = mid end
            end
        end
        if lo < #chain then out[#out + 1] = lo end
        i = lo
    end
    return out
end

-- ------------------------------------------------------------------ zones
function W:ToWorld(m, x, y)
    local Z = self.zones[m]
    if not Z then return nil end
    return Z.maxX - y / 100 * (Z.maxX - Z.minX), Z.maxY - x / 100 * (Z.maxY - Z.minY), Z.map
end
function W:ToMap(m, wx, wy)
    local Z = self.zones[m]
    return (Z.maxY - wy) / (Z.maxY - Z.minY) * 100, (Z.maxX - wx) / (Z.maxX - Z.minX) * 100
end
-- a point in the first of the given maps whose box holds it, else the smallest zone of that continent that does
function W:MapOf(wx, wy, cont, prefer)
    local function inside(m)
        local Z = self.zones[m]
        if not Z or Z.map ~= cont then return nil end
        local x, y = self:ToMap(m, wx, wy)
        if x >= 0 and x <= 100 and y >= 0 and y <= 100 then return x, y end
    end
    for _, m in ipairs(prefer) do
        local x, y = inside(m)
        if x then return m, x, y end
    end
    local best, bx, by, area
    for m, Z in pairs(self.zones) do
        if not Z.city then
            local x, y = inside(m)
            local a = (Z.maxX - Z.minX) * (Z.maxY - Z.minY)
            if x and (not best or a < area or (a == area and m < best)) then best, bx, by, area = m, x, y, a end
        end
    end
    return best, bx, by
end

-- height of a step's end: its NPC's spawn (same map, within 60 yd), else an NPC-flagged spawn within 10 yd for
-- NPC steps, else the ground layer
function W:EndZ(st, cont, step, wx, wy)
    local db = self.db
    if db then
        local npc = tonumber(step.npc)
        if npc and db.byId[cont][npc] then
            local best, bd
            for _, p in ipairs(db.byId[cont][npc]) do
                local d = sqrt((p.x - wx) ^ 2 + (p.y - wy) ^ 2)
                if d < 60 and (not bd or d < bd) then best, bd = p, d end
            end
            if best then return best.z, "npc" end
        end
        if NPC_TYPES[step.type] then
            local best, bd
            Near(db.npcs[cont], wx, wy, 10, function(p, d) if not bd or d < bd then best, bd = p, d end end)
            if best then return best.z, "npc-near" end
        end
        -- a flight's or hearth's landing (P2): the flight master's / innkeeper's floor, not a roof over them
        if step.type == "fly" or step.type == "hearth" then
            local best, bd
            Near(db.npcs[cont], wx, wy, SW.LANDING_YARDS, function(p, d) if not bd or d < bd then best, bd = p, d end end)
            if best then return best.z, "landing" end
        end
    end
    local gz = self:GroundZ(st, wx, wy)
    -- (round 17) a spot in a whole city under a roof (an indoor grid room: the Undercity) stands on the city's floor,
    -- not on the land over it (the Ruins of Lordaeron): the roofed surface of the cell nearest the ground guess
    if gz and self.cities and self.cities[1] then
        local inCity = false
        for _, R in ipairs(self.cities) do
            if R.cont == st.map and wx >= R.minx and wx <= R.maxx and wy >= R.miny and wy <= R.maxy
                and InPolyW(R.poly, wx, wy) then inCity = true break end
        end
        if inCity then
            local k, lc = self.PG.locate(st, wx, wy)
            local best, bd
            for _, n in ipairs(k and self:CellNodes(st, k, lc) or {}) do
                local z = st.z[k][n + 1]
                if self:Roofed(st, k, n) and (not bd or abs(z - gz) < bd) then best, bd = z, abs(z - gz) end
            end
            if best then return best, "city" end
        end
    end
    return gz, "ground"
end

-- The height of a lift landing at (map, x%, y%): SPF's dock within 15 yd, its "Top" for an id ending in -top, its
-- "Bottom" for -bottom (a lift's landings share one spot on the map), else the nearest. nil when there is none.
function W:DockZ(map, x, y, id)
    local wx, wy, c = self:ToWorld(map, x, y)
    if not wx then return nil end
    local want = type(id) == "string" and (id:match("%-top$") and "Top" or id:match("%-bottom$") and "Bottom") or nil
    local best, bd
    for _, d in pairs(self.docks or {}) do
        if type(d) == "table" and d.map == c and d.z then
            local dist = sqrt((d.x - wx) ^ 2 + (d.y - wy) ^ 2)
            if dist <= 15 and (not want or d.name == want) and (not bd or dist < bd) then best, bd = d, dist end
        end
    end
    return best and best.z or nil
end

-- the hint of a walk point: a gate next to it, a swim, a climb or drop since the point before, else "go around"
function W:Hint(st, chain, from, to)
    local p = chain[to]
    if self.db then
        local gate = false
        Near(self.db.doors[st.map], p.wx, p.wy, SW.GATE_YARDS, function(q) if abs((q.z or p.z) - p.z) < 10 then gate = true end end)
        if gate then return "VIA_KIND_GATE" end
    end
    for i = from + 1, to do if chain[i].wet then return "VIA_WALK_SWIM" end end
    local dz = p.z - chain[from].z
    if dz > SW.CLIMB then return "VIA_WALK_UP" end
    if dz < -SW.CLIMB then return "VIA_WALK_DOWN" end
    return "VIA_WALK_AROUND"
end

-- v0.3.1 P2 (several floors): every distinct floor (surfaces > FLOOR_GAP yd apart) within FLOOR_CELLS cells of a
-- spot, nearest first per floor, ordered by height gap to zref (when known) then distance. Land that
-- joins the walkable grid first; only when there is none, surfaces on a small island of the grid (a cave, a ruin
-- the bake cut off), then wet ones (an objective under water); at most 3. Each: { k, n, z, d, gap, island, wet }.
function W:Floors(st, wx, wy, zref)
    local gx, gy = floor((wx - st.x0) / st.cs), floor((wy - st.y0) / st.cs)
    local C, R = st.C, SW.FLOOR_CELLS
    local land, island, wet = {}, {}, {}
    for dx = -R, R do for dy = -R, R do
        local tx, ty = gx + dx, gy + dy
        local k, lc = floor(tx / C) * st.ny + floor(ty / C), (tx % C) * C + ty % C
        if tx >= 0 and ty >= 0 and tx < st.GX and ty < st.GY and self.PG.grid(st, k) then
            local cx, cy = CellWorld(st, tx, ty)
            for _, n in ipairs(self:CellNodes(st, k, lc)) do
                local z = st.z[k][n + 1]
                local c = { k = k, n = n, z = z, d = sqrt((cx - wx) ^ 2 + (cy - wy) ^ 2), gap = zref and abs(z - zref) or 0,
                    id = key(k, n) }
                if st.val[k][n + 1] == 2 then c.wet = true wet[#wet + 1] = c
                elseif self:Mainland(st, k, n) then land[#land + 1] = c
                else c.island = true island[#island + 1] = c end
            end
        end
    end end
    local list = #land > 0 and land or #island > 0 and island or wet
    table.sort(list, function(a, b) if a.d ~= b.d then return a.d < b.d end return a.id < b.id end)
    local floors = {}
    for _, c in ipairs(list) do
        local new = true
        for _, f in ipairs(floors) do if abs(f.z - c.z) < SW.FLOOR_GAP then new = false break end end
        if new then floors[#floors + 1] = c end
    end
    table.sort(floors, function(a, b)
        local ca, cb = a.gap * 2 + a.d, b.gap * 2 + b.d
        if ca ~= cb then return ca < cb end
        return a.id < b.id
    end)
    while #floors > 3 do floors[#floors] = nil end
    return floors
end

-- A walk that passes over or under itself (Undercity's rings over the canal, the Cleft under the Valley of Strength):
-- two nodes at least 6 steps apart along it, within 12 yd on the map and more than FLOOR_GAP yd apart in height.
function W:Stacked(chain)
    local n = #chain
    for i = 1, n do
        local p = chain[i]
        for j = i + 6, n do
            local q = chain[j]
            if abs(p.z - q.z) > SW.FLOOR_GAP and (p.wx - q.wx) ^ 2 + (p.wy - q.wy) ^ 2 < 144 then return true end
        end
    end
    return false
end

-- Floor numbers (1 = lowest, at most 9) for heights: sorted, a new floor after every gap of more than FLOOR_GAP yd.
local function FloorRanks(zs)
    local sorted = {}
    for i, z in ipairs(zs) do sorted[i] = z end
    table.sort(sorted)
    local rank, f, last = {}, 0, nil
    for _, z in ipairs(sorted) do
        if (not last or z - last > SW.FLOOR_GAP) and f < 9 then f = f + 1 end
        rank[z], last = f, z
    end
    return rank
end

-- v0.3.1 P5 (foot-safe pieces): the arrow may lead a player who is off the walk to any spot of a piece first (the
-- "foot", up to 10 yd before its end), so every spot of a piece must also reach its end within the corridor, not
-- only its start. Spots every FOOT_STEP yd along chain[i] -> chain[j]; true when every spot reaches chain[j]. Pull
-- takes a piece only when this holds too (a piece of two neighbour nodes always does).
SW.FOOT_STEP, SW.FOOT_END = 10, 10
function W:FootOk(st, chain, i, j)
    if j - i < 2 then return true end
    local a, b = chain[i], chain[j]
    local len = sqrt((b.wx - a.wx) ^ 2 + (b.wy - a.wy) ^ 2)
    local s = SW.FOOT_STEP
    while s < len - SW.FOOT_END do
        local u = s / len
        local x, y, z = a.wx + (b.wx - a.wx) * u, a.wy + (b.wy - a.wy) * u, a.z + (b.z - a.z) * u
        local k, lc = self.PG.locate(st, x, y)
        local nodes = k and self:CellNodes(st, k, lc) or {}
        local near = {}
        for _, n in ipairs(nodes) do
            if abs(st.z[k][n + 1] - z) <= SW.CLIMB then near[#near + 1] = n end
        end
        if #near == 0 then near = nodes end
        local ok = false
        for _, n in ipairs(near) do
            if self:Corridor(st, k, n, b.k, b.n, nil, true) then ok = true break end
        end
        if #near == 0 then
            -- the spot itself is no ground (a post, a rock the line grazes): the nearest ground, as a player stands
            local c = self:Snap(st, x, y, z)
            ok = c ~= nil and self:Corridor(st, c.k, c.n, b.k, b.n, nil, true) or false
        end
        if not ok then return false end
        s = s + SW.FOOT_STEP
    end
    return true
end

-- The points of a walk chain (pulled tight), each { map, x, y, hint, floor, z }; floor only on a stacked walk,
-- where a climb / drop says "upstairs" / "downstairs".
function W:Points(st, chain, cont, prefer)
    local pts, prev = {}, 1
    local onRoadBefore = false
    local stacked = self:Stacked(chain)
    local idx = self:Pull(st, chain, nil, true)
    local zs = {}
    for _, i in ipairs(idx) do zs[#zs + 1] = chain[i].z end
    local ranks = stacked and FloorRanks(zs) or nil
    -- the floor of any height (the walk's start is not among the points): the nearest point's floor when within
    -- FLOOR_GAP of it, else half a floor below / above it (a height between or outside the points' floors)
    local function FloorOf(z)
        local best, bd
        for _, pz in ipairs(zs) do
            local d = abs(pz - z)
            if not bd or d < bd then best, bd = pz, d end
        end
        if not best or bd <= SW.FLOOR_GAP then return best and ranks[best] or 0 end
        return ranks[best] + (z < best and -0.5 or 0.5)
    end
    for _, i in ipairs(idx) do
        local m, x, y = self:MapOf(chain[i].wx, chain[i].wy, cont, prefer)
        if m then
            local h = self:Hint(st, chain, prev, i)
            -- "Upstairs" / "Downstairs" only when the floor really changes that way; a climb or drop on one floor (a
            -- ramp, a slope, a hillside) stays "Follow the path up / down"
            if stacked and (h == "VIA_WALK_UP" or h == "VIA_WALK_DOWN") then
                local f0, f1 = FloorOf(chain[prev].z), FloorOf(chain[i].z)
                if h == "VIA_WALK_UP" and f1 > f0 then h = "VIA_WALK_UPSTAIRS" end
                if h == "VIA_WALK_DOWN" and f1 < f0 then h = "VIA_WALK_DOWNSTAIRS" end
            end
            -- (smart walk) "Follow the road" only on a piece that really runs along it (ROAD_HINT yd, ROAD_SHARE of
            -- it), "Leave the road here" on the piece that turns off it
            if self.pullRoad and (h == "VIA_WALK_AROUND" or h == "VIA_WALK_UP" or h == "VIA_WALK_DOWN") then
                local on, len = self:ChainRoad(st, chain, prev, i)
                -- (a short piece further along the same road keeps the hint: no flicker at every bend)
                if on >= SW.ROAD_SHARE * len and (on >= SW.ROAD_HINT or onRoadBefore) then h = "VIA_WALK_ROAD"
                elseif onRoadBefore and on < 0.3 * len and h == "VIA_WALK_AROUND" then h = "VIA_WALK_ROAD_OFF" end
                onRoadBefore = h == "VIA_WALK_ROAD"
            end
            -- (smart walk) rounded to 0.01 % but kept in the node's own grid cell: by a cliff or a wall a point
            -- rounded into the next cell stands on other ground than the walk found
            local rx, ry = floor(x * 100 + 0.5) / 100, floor(y * 100 + 0.5) / 100
            local tgx, tgy = self:Global(st, chain[i].k, chain[i].n)
            local function CellOf(px, py)
                local wx, wy = self:ToWorld(m, px, py)
                if not wx then return nil end
                return floor((wx - st.x0) / st.cs), floor((wy - st.y0) / st.cs)
            end
            local gx, gy = CellOf(rx, ry)
            if gx and (gx ~= tgx or gy ~= tgy) then
                local lx, ly = floor(x * 100) / 100, floor(y * 100) / 100
                for _, c in ipairs({ { lx, ly }, { lx + 0.01, ly }, { lx, ly + 0.01 }, { lx + 0.01, ly + 0.01 } }) do
                    local cx, cy = CellOf(c[1], c[2])
                    if cx == tgx and cy == tgy then rx, ry = floor(c[1] * 100 + 0.5) / 100, floor(c[2] * 100 + 0.5) / 100 break end
                end
            end
            pts[#pts + 1] = { m, rx, ry, h, ranks and ranks[chain[i].z] or nil, z = chain[i].z }
        end
        prev = i
    end
    return pts, stacked
end

-- One leg. fromStep / toStep: { map, x, y (percent), type, npc, z (optional: the height to stand at, e.g. a lift
-- landing) }. Returns r = { status = "open" | "walk" | "nowalk" | "skip", why, yards, points = { { map, x, y, hint,
-- floor }, ... }, walk = chain, st, a = start node, b = end node, retry = "floor" when only the floor search found it,
-- stacked }.
-- First as P1 (the NPC's / ground height at each end); when that finds no walk, every floor near each end (P2).
function W:Leg(fromStep, toStep)
    local fwx, fwy, fc = self:ToWorld(fromStep.map, fromStep.x, fromStep.y)
    local twx, twy, tc = self:ToWorld(toStep.map, toStep.x, toStep.y)
    if not fwx or not twx then return { status = "skip", why = "no zone box" } end
    if fc ~= tc then return { status = "skip", why = "other continent" } end
    self:OwnRooms(fc, fwx, fwy, twx, twy)   -- (smart walk) a building outline holding an end is this walk's own
    local yards = sqrt((twx - fwx) ^ 2 + (twy - fwy) ^ 2)
    if yards < SW.MIN_YARDS then return { status = "skip", why = "short", yards = yards } end
    local st = self:State(fc)
    local fz, fsrc = fromStep.z, "given"
    if not fz then fz, fsrc = self:EndZ(st, fc, fromStep, fwx, fwy) end
    local tz, zsrc = toStep.z, "given"
    if not tz then tz, zsrc = self:EndZ(st, fc, toStep, twx, twy) end
    local a, b = self:Snap(st, fwx, fwy, fz), self:Snap(st, twx, twy, tz)
    local r = { yards = yards, st = st, a = a, b = b, zsrc = zsrc, gap = b and b.gap }
    local chain
    if a and b then
        local open = self:Corridor(st, a.k, a.n, b.k, b.n)
        -- spot rounds (self.strict): open only when the straight line itself can be walked (no wall, no house on it)
        if open and self.strict then
            local ok, why = self:Straight(st, a, b)
            if not ok then open, r.blocked = false, why end
            local ax, ay = self:NodeWorld(st, a.k, a.n)
            local bx, by = self:NodeWorld(st, b.k, b.n)
            if open and self:CrossesRoom(st, ax, ay, bx, by) then open, r.blocked = false, "room" end
        end
        local onRoad
        if open then
            -- (smart walk, self.roads) a straight leg takes a road only when it costs next to nothing extra
            if self.roads then chain, onRoad, r.road = self:Choose(st, a, b, yards, nil, yards * 4 + 400, 400000) end
            if not chain then r.status = "open" return r end
        else
            -- (smart walk) round our own building outlines when there is a way round, else through them as priced
            self.roomHard = self.strict and self.rooms ~= nil and #self.rooms > 0
            chain = self:Walk(st, a.k, a.n, b.k, b.n, yards * 4 + 400, 400000)
            if not chain and self.roomHard then
                self.roomHard = false
                chain = self:Walk(st, a.k, a.n, b.k, b.n, yards * 4 + 400, 400000)
                r.roomsCrossed = chain and true or nil
            end
            if chain and self.roads then
                local rc, ok, info = self:Choose(st, a, b, yards, chain, yards * 4 + 400, 400000)
                chain, onRoad, r.road = rc or chain, ok, info
            end
            self.roomHard = false
        end
        r.onRoad = onRoad or nil
    end
    if not chain and yards > SW.RETRY_YARDS then
        -- far (another island, Moonglade: a flight, boat or portal's job, P3): no floor search
        r.status, r.why = "nowalk", (a and b) and "no walk" or "no grid at an end"
        return r
    end
    if not chain then
        -- P2: the wrong floor at an end (a roof, the mountain over a city, the floor under a lift) or an end cut off
        -- an end whose height is known (the NPC's spawn, a flight master, a lift landing) stays on that floor: only a
        -- ground-layer guess may move to another one (never onto a roof or mountain top over the NPC: out of bounds)
        local function Keep(list, src)
            if src == "ground" then return list end
            local out = {}
            for _, c in ipairs(list) do if c.gap <= SW.CLIMB then out[#out + 1] = c end end
            return out
        end
        local fa, fb = Keep(self:Floors(st, fwx, fwy, fz), fsrc), Keep(self:Floors(st, twx, twy, tz), zsrc)
        -- (smart walk) each floor as Snap stands it at that floor's height: the za / zb written for the walk lead
        -- the arrow's tests (and a re-bake) back to the very node the walk starts / ends at
        local function Stable(list, wx, wy)
            local out, seen = {}, {}
            for _, c in ipairs(list) do
                local cz = st.z[c.k][c.n + 1]
                local s = self:Snap(st, wx, wy, cz)
                if not (s and abs(st.z[s.k][s.n + 1] - cz) <= SW.CLIMB) then s = c end
                if not seen[s.id] then
                    seen[s.id] = true
                    s.gap = c.gap
                    out[#out + 1] = s
                end
            end
            return out
        end
        fa, fb = Stable(fa, fwx, fwy), Stable(fb, twx, twy)
        for _, ca in ipairs(fa) do
            for _, cb in ipairs(fb) do
                if not chain and not (a and b and ca.id == a.id and cb.id == b.id) then
                    if self:Corridor(st, ca.k, ca.n, cb.k, cb.n) and not (self.strict and not self:Straight(st, ca, cb)) then
                        r.a, r.b, r.retry, r.status = ca, cb, "floor", "open"
                        return r
                    end
                    -- (smart walk) round our own building outlines first, as on the first try
                    self.roomHard = self.strict and self.rooms ~= nil and #self.rooms > 0
                    chain = self.roomHard and self:Walk(st, ca.k, ca.n, cb.k, cb.n, yards * 6 + 800, SW.RETRY_EXP) or nil
                    local hard = chain ~= nil
                    self.roomHard = false
                    chain = chain or self:Walk(st, ca.k, ca.n, cb.k, cb.n, yards * 6 + 800, SW.RETRY_EXP)
                    r.roomsCrossed = (chain and not hard) or nil
                    if chain then
                        r.a, r.b, r.retry = ca, cb, "floor"
                        -- (smart walk) the same road rule as the first try
                        if self.roads then
                            local onRoad
                            chain, onRoad, r.road = self:Choose(st, ca, cb, yards, chain, yards * 6 + 800, SW.RETRY_EXP)
                            r.onRoad = onRoad or nil
                        end
                    end
                end
            end
        end
        if not chain then
            r.status = "nowalk"
            r.why = (#fa == 0 or #fb == 0) and "no grid at an end" or "no walk"
            return r
        end
    end
    r.walk, r.status, r.len = chain, "walk", 0
    for i = 2, #chain do
        r.len = r.len + sqrt((chain[i].wx - chain[i - 1].wx) ^ 2 + (chain[i].wy - chain[i - 1].wy) ^ 2)
    end
    self.pullRoad = r.onRoad
    -- (a walk that found no way round an outline: its pieces may cross it, so the points stay outside where they can)
    self.roomsCrossed = r.roomsCrossed
    r.points, r.stacked = self:Points(st, chain, fc, { toStep.map, fromStep.map })
    self.pullRoad, self.roomsCrossed = nil, nil
    -- (smart walk) the walk starts at the grid node of the start's floor; when that lies away from the step's spot
    -- (a cave's floor next to the spot, a spot over a ledge) the walk goes there first: the arrow would else lead
    -- back to the spot and onto the wrong floor
    local c1 = chain[1]
    if c1 and sqrt((c1.wx - fwx) ^ 2 + (c1.wy - fwy) ^ 2) > SW.START_OFF then
        local mx, my = self:ToMap(fromStep.map, c1.wx, c1.wy)
        local p1 = r.points[1]
        if mx and not (p1 and p1[1] == fromStep.map and abs(p1[2] - mx) < 0.05 and abs(p1[3] - my) < 0.05) then
            table.insert(r.points, 1, { fromStep.map, floor(mx * 100 + 0.5) / 100, floor(my * 100 + 0.5) / 100, nil,
                r.points[1] and r.points[1][5] or nil, z = st.z[c1.k][c1.n + 1] })
        end
    end
    if #r.points == 0 then r.status = "open" end
    return r
end

return SW
