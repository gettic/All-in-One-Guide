-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Danger data for the smart arrow (round 13): where creatures that attack you on sight stand, so the live walk goes
-- round enemy towns and guard posts, camps much higher than you and elites.
-- Inputs (paths are arguments, never stored; nothing from them is shipped but the computed numbers below):
--   CMaNGOS classic-db dump (GPL-3.0): creature spawns (maps 0 / 1), creature_template Faction, MaxLevel, Rank,
--     UnitFlags (not selectable = a trigger, left out)
--   the WoW Forever client's FactionTemplate and Faction tables (wago.tools CSV export, client facts: numbers only;
--     the Faction table's name / description text is never read into the output)
-- Rule per creature template t and player side S (the server's creature -> player reaction):
--   contested guard (FactionTemplate Flags & 0x1000): not hostile (only to a PvP-flagged attacker)
--   t's faction has a reputation: hostile when every race of S starts Hostile / Hated with it (<= -3001); kept with
--     its faction id (the arrow reads your real standing: Timbermaw, the centaur clans ...)
--   else: S's player faction in Enemies -> hostile, in Friend -> not, else EnemyGroup & S's FactionGroup
-- Output: AllinOneGuide_WalkMap\Danger.lua - per continent, per 64-yd square, a string of 11-character records
--   x, y (3 each: world yards + 20000), level (1), flags (1: 1 hostile to Alliance, 2 to Horde, 4 elite, 8 has a
--   reputation), creature id (3) - plus rep = { [creature id] = faction id } for the reputation ones.
-- Run (from the repository folder):
--   luajit tools/import/danger.lua --sql <ClassicDB.sql> --csv <folder with FactionTemplate-*.csv / Faction-*.csv>
--          [--out AllinOneGuide_WalkMap/Danger.lua] [--date YYYY-MM-DD]
local D = {}
D.B = 64
D.ALPHA = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
D.OFF = 20000
D.LAY_DZ = 15  -- (round 19) a creature reaches every surface of its own cell within this many yd of its height
D.SIDES = { { races = { 1, 4, 8, 64 }, templates = { 1, 3, 4, 115 } },     -- Alliance: Human, Dwarf, Night Elf, Gnome
            { races = { 2, 16, 32, 128 }, templates = { 2, 5, 6, 116 } } } -- Horde: Orc, Undead, Tauren, Troll

local function band(a, b) return bit and bit.band(a, b) or (a % (2 * b) >= b and b or 0) end

-- one SQL VALUES row -> fields (quoted strings with backslash escapes)
local function Fields(row)
    local out, i, n = {}, 1, #row
    while i <= n do
        local c = row:sub(i, i)
        if c == "'" then
            local j, buf = i + 1, {}
            while j <= n do
                local d = row:sub(j, j)
                if d == "\\" then buf[#buf + 1] = row:sub(j + 1, j + 1) j = j + 2
                elseif d == "'" then break
                else buf[#buf + 1] = d j = j + 1 end
            end
            out[#out + 1] = table.concat(buf)
            i = j + 2
        else
            local j = row:find(",", i, true) or (n + 1)
            out[#out + 1] = row:sub(i, j - 1)
            i = j + 1
        end
    end
    return out
end
-- every row of INSERT INTO `tbl` VALUES (...),(...);
local function Rows(sql, tbl, fn)
    local pat = "INSERT INTO `" .. tbl .. "` VALUES "
    local i = 1
    while true do
        local s, e = sql:find(pat, i, true)
        if not s then break end
        local stop = sql:find(";\n", e, true)
        local body = sql:sub(e + 1, stop - 1)
        -- rows: split at "),(" outside quotes
        local p, q, start = 1, false, nil
        while p <= #body do
            local c = body:sub(p, p)
            if q then
                if c == "\\" then p = p + 1 elseif c == "'" then q = false end
            elseif c == "'" then q = true
            elseif c == "(" then start = p + 1
            elseif c == ")" then fn(Fields(body:sub(start, p - 1))) end
            p = p + 1
        end
        i = stop
    end
end
-- CSV with a header line (quoted fields may hold commas)
local function Csv(path)
    local fh = assert(io.open(path, "rb"))
    local text = fh:read("*a")
    fh:close()
    local rows, head = {}, nil
    for line in text:gmatch("[^\r\n]+") do
        local f, i, n = {}, 1, #line
        while i <= n + 1 do
            if line:sub(i, i) == '"' then
                local j, buf = i + 1, {}
                while j <= n do
                    local c = line:sub(j, j)
                    if c == '"' and line:sub(j + 1, j + 1) == '"' then buf[#buf + 1] = '"' j = j + 2
                    elseif c == '"' then break
                    else buf[#buf + 1] = c j = j + 1 end
                end
                f[#f + 1] = table.concat(buf)
                i = j + 2
            else
                local j = line:find(",", i, true) or (n + 1)
                f[#f + 1] = line:sub(i, j - 1)
                i = j + 1
            end
        end
        if not head then head = {} for k, v in ipairs(f) do head[v] = k end
        else
            local r = {}
            for k, idx in pairs(head) do r[k] = f[idx] end
            rows[#rows + 1] = r
        end
    end
    return rows
end

function D.Hostility(ftRows, faRows)
    local FT, FA = {}, {}
    for _, r in ipairs(ftRows) do
        local t = { faction = tonumber(r.Faction) or 0, flags = tonumber(r.Flags) or 0, group = tonumber(r.FactionGroup) or 0,
            enemy = tonumber(r.EnemyGroup) or 0, enemies = {}, friends = {} }
        for k = 0, 7 do
            local e, f = tonumber(r["Enemies_" .. k]) or 0, tonumber(r["Friend_" .. k]) or 0
            if e > 0 then t.enemies[e] = true end
            if f > 0 then t.friends[f] = true end
        end
        FT[tonumber(r.ID)] = t
    end
    for _, r in ipairs(faRows) do
        local a = { rep = tonumber(r.ReputationIndex) or -1, masks = {}, base = {} }
        for k = 0, 3 do
            a.masks[k] = tonumber(r["ReputationRaceMasks" .. k .. "_0"]) or 0
            a.base[k] = tonumber(r["ReputationBase_" .. k]) or 0
        end
        FA[tonumber(r.ID)] = a
    end
    local function Base(fa, race)
        for k = 0, 3 do if band(fa.masks[k], race) ~= 0 then return fa.base[k] end end
        return 0
    end
    -- hostile(t, side) -> hostile, repFaction
    return function(t, side)
        local ft = FT[t]
        if not ft then return false, nil end
        if band(ft.flags, 0x1000) ~= 0 then return false, nil end
        local fa = FA[ft.faction]
        local S = D.SIDES[side]
        if fa and fa.rep >= 0 then
            local all = true
            for _, race in ipairs(S.races) do if Base(fa, race) > -3001 then all = false end end
            return all, ft.faction
        end
        for _, pt in ipairs(S.templates) do
            local p = FT[pt]
            if p then
                if ft.enemies[p.faction] then return true, nil end
                if not ft.friends[p.faction] and band(ft.enemy, p.group) ~= 0 then return true, nil end
            end
        end
        return false, nil
    end
end

local function Enc(v, n)
    local s = {}
    for _ = 1, n do
        local d = v % 64
        s[#s + 1] = D.ALPHA:sub(d + 1, d + 1)
        v = math.floor(v / 64)
    end
    return table.concat(s)
end
D.Enc = Enc

function D.Build(sql, ftRows, faRows)
    local hostile = D.Hostility(ftRows, faRows)
    local tpl = {}
    Rows(sql, "creature_template", function(f)
        local id = tonumber(f[1])
        if id then
            tpl[id] = { lvl = tonumber(f[5]) or 1, faction = tonumber(f[10]) or 0, unitFlags = tonumber(f[18]) or 0,
                rank = tonumber(f[34]) or 0 }
        end
    end)
    local out = { [0] = {}, [1] = {} }
    local pos = { [0] = {}, [1] = {} }   -- (round 18) the spawn's x, y, z per record, in the same order (D.Layers)
    local rep, n, kept = {}, 0, 0
    local cache = {}
    Rows(sql, "creature", function(f)
        local id, map = tonumber(f[2]), tonumber(f[3])
        local t = id and tpl[id]
        if not (t and (map == 0 or map == 1)) then return end
        n = n + 1
        if band(t.unitFlags, 0x02000000) ~= 0 then return end    -- not selectable: a trigger / an effect
        local c = cache[t.faction]
        if not c then
            local ha, ra = hostile(t.faction, 1)
            local hh, rh = hostile(t.faction, 2)
            c = { (ha and 1 or 0) + (hh and 2 or 0), ra or rh }
            cache[t.faction] = c
        end
        local flags = c[1]
        if c[2] then flags = flags + 8 rep[id] = c[2] end
        if flags == 0 then return end                               -- neutral / friendly to both, no reputation
        if t.rank == 1 or t.rank == 2 or t.rank == 3 then flags = flags + 4 end
        local x, y = tonumber(f[5]), tonumber(f[6])
        local key = (math.floor(x / D.B) + 500) * 1000 + (math.floor(y / D.B) + 500)
        local list = out[map][key] or {}
        out[map][key] = list
        list[#list + 1] = Enc(math.floor(x + D.OFF + 0.5), 3) .. Enc(math.floor(y + D.OFF + 0.5), 3)
            .. Enc(math.max(1, math.min(63, t.lvl)), 1) .. Enc(flags, 1) .. Enc(id, 3)
        local pl = pos[map][key] or {}
        pos[map][key] = pl
        pl[#pl + 1] = { x, y, tonumber(f[7]) }
        kept = kept + 1
    end)
    return out, rep, n, kept, pos
end

-- (round 18) The walking-map surface each creature stands on, where its cell has more than one (a bridge, a mesa
-- edge, a ledge, a cave over or under it): the live walk's reach of a camp starts on that surface only (Mulgore's
-- wildlife under Thunder Bluff's bridges was put on the bridge deck 100 yd over it). W = tools/import/spfwalk.lua
-- opened on SPF, WM = tools/import/walkmap.lua (the same layers WalkMap<c>.lua was made with). Returns
-- lay[map][square] = one letter per record: the set of layers it reaches from its spot (bits 1 2 4 8 = layers 0..3,
-- letter 1..15 of D.ALPHA: the layers within LAY_DZ yd of its height), "x" = any (one surface, all of them, or not
-- found in its own cell); then the spawn's height (z + 1000, 2 letters, "AA" with "x"): 3 letters a record. Squares whose records are
-- all "x" are left out.
-- (round 20, judge review #15) aggro is distance and sight, not a walking way: a creature also reaches every spot within
-- its reach in 3-D at most R3_DZ yd over / under its spawn height (a ledge over a path), whatever the steps. The live
-- walk can't see heights on the walking map, so each record gets its list of such walking-map surfaces that its steps
-- may not reach (Reach3): { cell offset dx, dy (-8..8), layer, 3-D yards (floor) }; the arrow counts one when its
-- yards <= reach + cell size (LiveSearch Reaches), as the wander test's judge does on SPF's grid. Only surfaces the
-- steps don't surely reach at that reach are kept (an upper bound of the reach the steps need, so never one too few).
-- (round 22) r3 is now the creature's TRUE reach wherever the arrow's own walk-map reach (LiveSearch ReachNeed, its
-- steps on the walking map) would need more: per walking-map surface the least reach at which the creature gets
-- there (TrueNeed: SPF's own steps - the old judge's JReach rule, every step count at once - or in 3-D within
-- R3_DZ yd of its height, aggro being distance and sight), the smallest over that surface's SPF nodes. Kept where the
-- walk-map steps need more than that; the arrow (and the wander test's judge, which reads the same LiveSearch table)
-- then never counts less reach than the true one. Yards letter = that reach + a cell (floor, at most 63).
D.R3_DZ, D.RMAX, D.REACH_CAP, D.SLACK = 10, 40, 16, 3   -- LiveSearch LW.DANGER_RMAX / REACH_CAP / REACH_SLACK
local r3buf = {}
local function TrueNeed(W, G, st, x, y, cz, cdz)
    local cs, C, GYs = st.cs, st.C, st.GY
    local cap = D.RMAX + cs + D.REACH_CAP
    local K = 3 * math.ceil(8 / cs)
    local maxS = math.ceil(cap / cs) + K
    local gx, gy = math.floor((x - st.x0) / cs), math.floor((y - st.y0) / cs)
    local function KL(tx, ty) return math.floor(tx / C) * st.ny + math.floor(ty / C), (tx % C) * C + ty % C end
    local need, best, fr, fv = {}, {}, {}, {}
    -- its first nodes, as the judge's JReach: its own cell (with its height: the nodes within LAY_DZ of it, else the
    -- nearest; without: all), else the first cell with nodes 1 or 2 cells round
    for r = 0, 2 do
        for ddx = -r, r do for ddy = -r, r do
            if #fr == 0 or r == 0 then
                local tx, ty = gx + ddx, gy + ddy
                if math.max(math.abs(ddx), math.abs(ddy)) == r and tx >= 0 and ty >= 0 and tx < st.GX and ty < GYs then
                    local kk, lc = KL(tx, ty)
                    if W.PG.grid(st, kk) then
                        local nodes = W:CellNodes(st, kk, lc)
                        if cz and r == 0 and #nodes > 1 then
                            local bestN, bestD, near2 = nil, nil, {}
                            for _, nn in ipairs(nodes) do
                                local d = math.abs(st.z[kk][nn + 1] - cz)
                                if not bestD or d < bestD then bestN, bestD = nn, d end
                                if d <= (cdz or 0) then near2[#near2 + 1] = nn end
                            end
                            nodes = #near2 > 0 and near2 or { bestN }
                        end
                        for _, nn in ipairs(nodes) do
                            local id = kk * 100000 + nn
                            if not need[id] then need[id], best[id] = 0, 0 fr[#fr + 1], fv[#fv + 1] = id, 0 end
                        end
                    end
                end
            end
        end end
    end
    local zs = {}
    if cz then zs[1] = cz else for j = 1, #fr do zs[j] = st.z[math.floor(fr[j] / 100000)][fr[j] % 100000 + 1] end end
    -- its steps: a node at reach rp by at most ceil(rp / cs) + K steps whose every node is within rp + cs of it
    for s = 1, maxS do
        local g = s > K and (s - K - 1) * cs + 1e-6 or 0
        local nf, nv, at = {}, {}, {}
        for j = 1, #fr do
            local id, bu = fr[j], fv[j]
            for q = 1, W:Steps(st, math.floor(id / 100000), id % 100000, r3buf) do
                local e = r3buf[q]
                local nid = e[1] * 100000 + e[2]
                local mx, my = W:NodeWorld(st, e[1], e[2])
                local rv = math.sqrt((mx - x) ^ 2 + (my - y) ^ 2) - cs
                if rv <= cap then
                    local c = math.max(bu, rv)
                    if not best[nid] or c < best[nid] then
                        best[nid] = c
                        local k = at[nid]
                        if k then nv[k] = c else nf[#nf + 1] = nid nv[#nf] = c at[nid] = #nf end
                        c = math.max(c, g)
                        if not need[nid] or c < need[nid] then need[nid] = c end
                    end
                end
            end
        end
        fr, fv = nf, nv
        if #fr == 0 then break end
    end
    -- in 3-D: every node within its reach + a cell, at most R3_DZ yd over / under it
    local R = cap + cs
    local rr = math.ceil(R / cs)
    local T = {}
    for tx = math.max(0, gx - rr), math.min(st.GX - 1, gx + rr) do
        for ty = math.max(0, gy - rr), math.min(GYs - 1, gy + rr) do
            local kk, lc = KL(tx, ty)
            if W.PG.grid(st, kk) then
                for _, nn in ipairs(W:CellNodes(st, kk, lc)) do
                    local id = kk * 100000 + nn
                    local t = need[id]
                    local mx, my = W:NodeWorld(st, kk, nn)
                    local d2 = (mx - x) ^ 2 + (my - y) ^ 2
                    if d2 <= R * R then
                        local zn = st.z[kk][nn + 1]
                        for _, z0 in ipairs(zs) do
                            local dd = zn - z0
                            if math.abs(dd) <= D.R3_DZ then
                                local v = math.sqrt(d2 + dd * dd) - cs
                                if not t or v < t then t = v end
                            end
                        end
                    end
                    -- the walking-map surface it is part of (none: a dropped island / a 5th surface)
                    local l = G.layerOf[id]
                    if t and t <= cap and l then
                        local w = (tx * GYs + ty) * 4 + l
                        if not T[w] or t < T[w] then T[w] = t end
                    end
                end
            end
        end
    end
    return T
end

-- (round 22) the addon's own LiveSearch.lua on the shipped walking map of `map` and the danger records + lay made so
-- far (no r3): the arrow's walk-map reach, LW.ReachNeed
local function Harness(mapDir, map, DZ)
    local LW = { raw = {}, tiles = {}, used = {}, tileCount = 0, useClock = 0, TILE_MAX = 400, SNAP = 4,
        stats = { jobs = 0, slices = 0, expanded = 0, worstMs = 0, decoded = 0, found = 0, partial = 0 } }
    local WMns = { danger = DZ }
    local here = mapDir
    _G.AllinOneGuide = {
        RegisterWalkSearch = function(f) f(LW, {}) end,
        RegisterWalkMap = function(c, d) if c == map then LW.raw[c] = d end end,
    }
    assert(loadfile(D.SEARCH or (here .. "/LiveSearch.lua")))("AllinOneGuide_WalkMap", WMns)
    assert(loadfile(here .. "/WalkMap" .. map .. ".lua"))("AllinOneGuide_WalkMap", WMns)
    _G.AllinOneGuide = nil
    assert(LW.ReachNeed and LW.raw[map], "LiveSearch.lua / WalkMap not loaded")
    return LW
end

local function R3String(W, G, st, LW, map, sq, i, x, y, cz, cdz)
    local job = LW.genJob
    if not job then job = { cont = map } LW.genJob = job end
    local T = TrueNeed(W, G, st, x, y, cz, cdz)
    local Wm = LW.ReachNeed(job, sq, i, x, y) or {}
    local D2 = LW.raw[map]
    local GY, cs = D2.GY, D2.cs
    local ox, oy = math.floor((x - D2.x0) / cs), math.floor((y - D2.y0) / cs)
    local list = {}
    for w, t in pairs(T) do
        local Y = math.min(63, math.floor(t + cs))
        local wv = Wm[w]
        -- (the walk map's steps get there by the true reach already: nothing to keep; judge review round 22: no
        -- rounding slack, any walk-map need over the true one is kept)
        if not wv or wv > t then
            local c = math.floor(w / 4)
            local dx, dy = math.floor(c / GY) - ox, c % GY - oy
            if math.abs(dx) <= 8 and math.abs(dy) <= 8 then list[#list + 1] = { ((dx + 8) * 17 + dy + 8) * 4 + w % 4, Y } end
        end
    end
    if #list == 0 then return "A", 0 end
    table.sort(list, function(a, b) if a[2] ~= b[2] then return a[2] < b[2] end return a[1] < b[1] end)
    -- the count: 1 letter (0..62), or "_" (63) and 2 letters
    local s = { #list < 63 and Enc(#list, 1) or ("_" .. Enc(#list, 2)) }
    for j = 1, #list do s[#s + 1] = Enc(list[j][1], 2) .. Enc(list[j][2], 1) end
    return table.concat(s), #list
end

-- (round 22) the judge's surface of each SPF node in a cell with several walking-map surfaces (wander test,
-- routing_wander.lua): "<node key> <layer>" lines, layer -1 = none; first line "walkmap <bytes of WalkMap<map>.lua>"
-- (judge review round 22 hole A) also "-1" for every SPF node with no surface in ANY cell (a dropped island, a known
-- exploit place, a cell the walk map keeps no surface for): the judge's "not listed = surface 0" is then right only for
-- single-surface layer-0 nodes, and every surfaceless spot keeps SPF's own steps (JReach). The stamp line gets the
-- Danger.lua size after D.Write (StampLayerOf)
local function WriteLayerOf(W, G, st, path, stamp)
    local fh = assert(io.open(path, "wb"))
    fh:write("walkmap ", stamp, "\n")
    local C, GY = st.C, G.GY
    local n = 0
    local ntx = math.ceil(G.GX / C)
    for kk = 0, ntx * st.ny - 1 do
        if W.PG.grid(st, kk) then
            local bx, by = math.floor(kk / st.ny) * C, (kk % st.ny) * C
            for lc = 0, C * C - 1 do
                local gx, gy = bx + math.floor(lc / C), by + lc % C
                local e = G.extra[gx * GY + gy]
                local multi = e and #e > 0
                for _, nn in ipairs(W:CellNodes(st, kk, lc)) do
                    local id = kk * 100000 + nn
                    local l = G.layerOf[id]
                    if multi or l == nil then
                        fh:write(id, " ", l or -1, "\n")
                        n = n + 1
                    end
                end
            end
        end
    end
    fh:close()
    D.layerFiles = D.layerFiles or {}
    D.layerFiles[#D.layerFiles + 1] = path
    return n
end

-- the layerof files' stamp: "walkmap <bytes> danger <bytes of the Danger.lua written>" (the judge checks both)
local function StampLayerOf(dangerPath)
    local fh = io.open(dangerPath, "rb")
    local size = fh and fh:seek("end") or 0
    if fh then fh:close() end
    for _, path in ipairs(D.layerFiles or {}) do
        local f = assert(io.open(path, "rb"))
        local head, rest = f:read("*l"), f:read("*a")
        f:close()
        f = assert(io.open(path, "wb"))
        f:write(head, " danger ", size, "\n", rest)
        f:close()
    end
end

function D.Layers(W, WM, pos, log, mapDir, out, cacheDir)
    local lay, count = { [0] = {}, [1] = {} }, 0
    local r3, n3 = { [0] = {}, [1] = {} }, 0
    for _, map in ipairs({ 0, 1 }) do
        local G = WM.Extract(W, map, nil, log)
        local st = G.st
        -- the layers must be the shipped walking map's: its layer records compared with these
        if mapDir then
            local shipped
            _G.AllinOneGuide = { RegisterWalkMap = function(_, d) shipped = d end }
            local fn = loadfile(mapDir .. "/WalkMap" .. map .. ".lua")
            if fn then fn() end
            _G.AllinOneGuide = nil
            WM.Encode(G)
            local same, diff = 0, 0
            for k, s in pairs(shipped and shipped.layers or {}) do
                if G.layers[k] == s then same = same + 1 else diff = diff + 1 end
            end
            for k in pairs(G.layers or {}) do if not (shipped and shipped.layers[k]) then diff = diff + 1 end end
            print(("danger: map %d layer tiles same as WalkMap%d.lua %d, different %d"):format(map, map, same, diff))
            assert(shipped and diff == 0, "the walking map was made from other data: rebuild it first")
        end
        local chs = {}
        for sq, list in pairs(pos[map]) do
            local s, any = {}, false
            for i, p in ipairs(list) do
                local ch = "xAA"
                local gx, gy = math.floor((p[1] - G.x0) / G.cs), math.floor((p[2] - G.y0) / G.cs)
                local idx = gx * G.GY + gy
                local e = gx >= 0 and gy >= 0 and gx < G.GX and gy < G.GY and G.extra[idx]
                if e and #e > 0 and p[3] then
                    -- its own cell's SPF node nearest its height (a snap may take the next cell's; the tile loaded:
                    -- Extract lets them go)
                    local C = st.C
                    local kk, lc = math.floor(gx / C) * st.ny + math.floor(gy / C), (gx % C) * C + gy % C
                    W.PG.grid(st, kk)
                    local bestN, bestD
                    for _, nn in ipairs(W:CellNodes(st, kk, lc)) do
                        local d = math.abs(st.z[kk][nn + 1] - p[3])
                        if not bestD or d < bestD then bestN, bestD = nn, d end
                    end
                    local l = bestN and G.layerOf[kk * 100000 + bestN]
                    if l then
                        -- (round 19) every surface of its cell within LAY_DZ yd of its height: a guard on a ledge
                        -- 3 yd under the ground's surface (Valley of Trials) steps onto it; one far up / down doesn't
                        local mask = 2 ^ l
                        for _, nn in ipairs(W:CellNodes(st, kk, lc)) do
                            local l2 = G.layerOf[kk * 100000 + nn]
                            if l2 and math.abs(st.z[kk][nn + 1] - p[3]) <= D.LAY_DZ and math.floor(mask / 2 ^ l2) % 2 == 0 then
                                mask = mask + 2 ^ l2
                            end
                        end
                        if mask < 2 ^ (#e + 1) - 1 then
                            -- (the mask, 1 letter (1..15), and its height, 2 letters: z + 1000 rounded; the wander
                            -- test's judge seeds SPF's own nodes within LAY_DZ of it, the same surfaces)
                            ch = Enc(mask, 1) .. Enc(math.max(0, math.min(4095, math.floor(p[3] + 1000.5))), 2)
                            any = true count = count + 1
                        end
                    end
                end
                s[i] = ch
            end
            chs[sq] = s
            if any then lay[map][sq] = table.concat(s) end
        end
        -- (round 22) r3: the true reach where the arrow's walk-map reach needs more (R3String), with the addon's own
        -- LiveSearch on the records + lay of this map
        if out and mapDir then
            local DZ = { format = 1, B = D.B, off = D.OFF, layDz = D.LAY_DZ, [map] = {} }
            for sq, recs in pairs(out[map]) do
                DZ[map][sq] = lay[map][sq] and (table.concat(recs) .. "|" .. lay[map][sq] .. "|") or table.concat(recs)
            end
            local LW = Harness(mapDir, map, DZ)
            local t0, done, total, entries = os.clock(), 0, 0, 0
            for _, list in pairs(pos[map]) do total = total + #list end
            for sq, list in pairs(pos[map]) do
                local s3, any3 = {}, false
                for i, p in ipairs(list) do
                    local ch = chs[sq][i]
                    local cz = ch ~= "xAA" and math.floor(p[3] + 1000.5) - 1000 or nil
                    local n
                    s3[i], n = R3String(W, G, st, LW, map, sq, 5 * (i - 1) + 1, math.floor(p[1] + 0.5),
                        math.floor(p[2] + 0.5), cz, cz and D.LAY_DZ)
                    if n > 0 then any3 = true n3 = n3 + 1 entries = entries + n end
                    done = done + 1
                    if log and done % 5000 == 0 then log(("map %d r3: %d/%d creatures, %d surfaces, %.0f s"):format(map, done, total, entries, os.clock() - t0)) end
                end
                if any3 then r3[map][sq] = table.concat(s3) end
            end
            print(("danger: map %d r3 %d surfaces where the walk map needs more reach than the true one, %.0f s"):format(map, entries, os.clock() - t0))
            if cacheDir then
                local fh = io.open(mapDir .. "/WalkMap" .. map .. ".lua", "rb")
                local stamp = fh and fh:seek("end") or 0
                if fh then fh:close() end
                local nl = WriteLayerOf(W, G, st, cacheDir .. "/layerof" .. map .. ".txt", stamp)
                print(("danger: map %d layerof%d.txt %d nodes (the wander test's judge)"):format(map, map, nl))
            end
        end
    end
    return lay, count, r3, n3
end

function D.Write(path, out, rep, date, lay, r3)
    local o = {
        "-- SPDX-License-Identifier: GPL-3.0-or-later",
        "-- Danger data for the All-in-One Guide smart arrow: where creatures that attack a player on sight stand (enemy",
        "-- towns and guards, camps, elites), by side. Generated by tools/import/danger.lua; do not edit by hand.",
        "-- Sources: CMaNGOS classic-db (https://github.com/cmangos/classic-db, GPL-3.0): creature spawns, levels, ranks;",
        "-- the WoW Forever client's FactionTemplate / Faction tables (build 1.60.1.71139, via wago.tools CSV export): who",
        "-- is hostile to whom (numbers only). Converted and changed by gettic, " .. (date or os.date("%Y-%m-%d")) .. ".",
        "-- Per continent and 64-yd square: 11-character records (x, y, level, flags 1 = hostile to Alliance, 2 = Horde,",
        "-- 4 = elite, 8 = reputation faction; creature id). rep = { [creature id] = faction id }. A square with the",
        "-- creatures' surfaces / 3-D reach: \"records|lay|r3\" (FORMAT.md s11).",
        "local _, WM = ...",
        "WM.danger = { format = 1, B = " .. D.B .. ", off = " .. D.OFF .. ",",
    }
    local ids = {}
    for id in pairs(rep) do ids[#ids + 1] = id end
    table.sort(ids)
    local r = {}
    for _, id in ipairs(ids) do r[#r + 1] = ("[%d] = %d"):format(id, rep[id]) end
    o[#o + 1] = "    rep = { " .. table.concat(r, ", ") .. " },"
    -- (round 18/19) lay: 3 letters per record: its walking-map surfaces (layer bit set 1..15 as one D.ALPHA letter,
    -- "x" any), then its height z + 1000 (2 letters)
    -- (round 20) r3: per record a count (1 letter), then per surface 3 letters: cell offset and layer
    -- ((dx + 8) * 17 + dy + 8) * 4 + layer (2 letters), 3-D yards (1 letter) (Reach3)
    -- (round 21) one line a square, no indent: "records|lay|r3" when it has lay or r3 (either part may be empty), else
    -- the records alone - the same data as round 20's own lay / r3 tables, 1.94 MB -> ~1.5 MB
    if lay then o[#o + 1] = "    layDz = " .. D.LAY_DZ .. "," end
    if r3 then o[#o + 1] = "    r3Dz = " .. D.R3_DZ .. "," end
    for _, m in ipairs({ 0, 1 }) do
        o[#o + 1] = ("    [%d] = {"):format(m)
        local keys = {}
        for k in pairs(out[m]) do keys[#keys + 1] = k end
        table.sort(keys)
        local l, t = lay and lay[m] or {}, r3 and r3[m] or {}
        for k in pairs(l) do assert(out[m][k], "lay for a square with no records") end
        for k in pairs(t) do assert(out[m][k], "r3 for a square with no records") end
        for _, k in ipairs(keys) do
            local s = table.concat(out[m][k])
            if l[k] or t[k] then s = s .. "|" .. (l[k] or "") .. "|" .. (t[k] or "") end
            o[#o + 1] = ("[%d]=%q,"):format(k, s)
        end
        o[#o + 1] = "    },"
    end
    o[#o + 1] = "}"
    local fh = assert(io.open(path, "wb"))
    fh:write(table.concat(o, "\n"), "\n")
    fh:close()
end

local args = { ... }
if args[1] == "--lib" then return D end
local opts = { out = "AllinOneGuide_WalkMap/Danger.lua" }
local i = 1
while args[i] do
    local a = args[i]
    if a == "--sql" or a == "--csv" or a == "--out" or a == "--date" or a == "--spf" or a == "--cache" then
        opts[a:sub(3)] = args[i + 1] i = i + 2
    else i = i + 1 end
end
if not (opts.sql and opts.csv) then
    print("usage: luajit tools/import/danger.lua --sql <ClassicDB.sql> --csv <folder> [--out file] [--date YYYY-MM-DD]")
    return
end
local ftPath, faPath
for f in io.popen('dir /b "' .. opts.csv:gsub("/", "\\") .. '"'):lines() do
    if f:match("^FactionTemplate%-.*%.csv$") then ftPath = opts.csv .. "/" .. f
    elseif f:match("^Faction%-.*%.csv$") then faPath = opts.csv .. "/" .. f end
end
assert(ftPath and faPath, "FactionTemplate-*.csv / Faction-*.csv not found")
-- (the dump's text only while it is read: D.Layers needs the memory)
local out, rep, n, kept, pos
do
    local fh = assert(io.open(opts.sql, "rb"))
    local sql = fh:read("*a")
    fh:close()
    out, rep, n, kept, pos = D.Build(sql, Csv(ftPath), Csv(faPath))
end
collectgarbage()
-- (round 18) --spf <SPF folder> --cache <SPF cache>: each creature's walking-map surface (D.Layers)
local lay, r3
if opts.spf and opts.cache then
    local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
    local SW = assert(loadfile(here .. "/spfwalk.lua"))()
    local W = assert(SW.Open({ spf = opts.spf, cache = opts.cache }))
    local WM = assert(loadfile(here .. "/walkmap.lua"))()
    D.SEARCH = here .. "/../../AllinOneGuide_WalkMap/LiveSearch.lua"   -- (round 22) the addon's own walk-map reach
    do   -- the street rooms, as walkmap.lua's own run sets them (they decide some surfaces' kinds)
        local pinDir = "packs-src/connectors"
        local CC = assert(loadfile(here .. "/../connectors.lua"))("--lib", here .. "/..")
        for _, data in ipairs(CC.LoadAll(pinDir) or {}) do
            for _, r in ipairs(data.rooms or {}) do
                if r.openRoofs and type(r.poly) == "table" then WM.streetRooms[#WM.streetRooms + 1] = { map = r.map, poly = r.poly } end
            end
        end
        WM.ST = assert(loadfile(here .. "/streets.lua"))()
        WM.streets = WM.ST.Load(W, CC.LoadAll(pinDir))
    end
    local nl, n3
    lay, nl, r3, n3 = D.Layers(W, WM, pos, function(s) io.stderr:write(s, "\n") end, (opts.out:match("^(.*)[/\\]") or "."),
        out, opts.cache)
    print(("danger: %d creatures on one surface of a cell with several (lay), %d whose true reach the walk map's steps miss (r3)"):format(nl, n3))
end
D.Write(opts.out, out, rep, opts.date, lay, r3)
StampLayerOf(opts.out)
local nr = 0
for _ in pairs(rep) do nr = nr + 1 end
print(("danger: %d spawns on maps 0/1, %d kept (hostile to a side or with a reputation), %d creatures with a reputation faction -> %s"):format(n, kept, nr, opts.out))
