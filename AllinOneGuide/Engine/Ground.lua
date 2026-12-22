-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The map reader of the new arrow (2026-12-15). The only file that knows how the walking map is stored (packs-src\
-- FORMAT.md section 11): another map later means another reader here, nothing else of the arrow changes.
-- A "spot" is one surface of one cell, as a number: (gx * GY + gy) * 4 + layer.
--   ns.Ground.Open(cont) -> M | nil        M.cs = cell size in yards
--   .Cell(M, wx, wy) -> gx, gy   .Mid(M, spot) -> wx, wy   .Spot(M, gx, gy, l)   .Split(M, spot) -> gx, gy, l
--   .Count(M, gx, gy) -> surfaces there   .Kind(M, spot) -> GROUND / ROAD / WATER / ROOF   .Main(M, gx, gy) -> layer
--   .Ways(M, spot, out) -> n               out[i] = spot you can step to, out[-i] = its way 1..8 (+ 8: a drop down)
--   .Toward(M, spot, dx, dy) -> spot | nil (one step that way, never a drop)
--   .Near(M, wx, wy, cells) -> gx, gy      the nearest cell with ground
--   .Pin(M, id) -> spot | nil              the surface a known place or person stands on
--   .Rise(M, a, b) -> yards | nil          how much higher b lies than a (houses and caves; nil = not known)
local _, ns = ...
local G = { GROUND = 1, ROAD = 2, WATER = 3, ROOF = 4, KEEP = 160, maps = {} }
ns.Ground = G

local floor, byte, char, concat = math.floor, string.byte, string.char, table.concat

-- ways 1..8 as the map's builder numbers them
local DX = { 1, 0, 1, -1, -1, 0, -1, 1 }
local DY = { 0, 1, 1, 1, 0, -1, -1, -1 }
G.DX, G.DY = DX, DY
local WAY = {}
for d = 1, 8 do WAY[DX[d] * 3 + DY[d]] = d end

-- the 88 letters: '#' to '~' without '[', '\' and ']'
local VAL, ESC = {}, 87
do
    local n = 0
    for c = 35, 126 do
        if (c < 91 or c > 93) and n < 88 then VAL[c], n = n, n + 1 end
    end
end
local function Num(s, pos, len)
    local v = 0
    for i = pos, pos + len - 1 do v = v * 88 + (VAL[byte(s, i)] or 0) end
    return v
end

-- ------------------------------------------------------------------ tiles
-- the open-air layer of one tile: text (1 or 2 bytes a cell into pal), or one number for the whole tile, or false
local function Decode(s, C)
    if type(s) == "number" then return s end
    local head = type(s) == "string" and VAL[byte(s, 1)]
    if not head then return false end
    local pal, out, n, len = {}, {}, 0, #s
    if head == ESC then
        local count = Num(s, 2, 2)
        for i = 1, count do pal[i - 1] = Num(s, 2 + 2 * i, 2) end
        local wide = count > 256
        for pos = 4 + 2 * count, len - 2, 3 do
            local e = Num(s, pos, 2)
            local one = wide and char(floor(e / 256), e % 256) or char(e)
            n = n + 1
            out[n] = one:rep((VAL[byte(s, pos + 2)] or 0) + 1)
        end
        local t = concat(out)
        return #t == C * C * (wide and 2 or 1) and t or false, pal, wide
    end
    for i = 1, head do pal[i - 1] = Num(s, 2 * i, 2) end
    local last, pos = char(0), 2 + 2 * head
    while pos <= len do
        local v = VAL[byte(s, pos)] or 0
        n = n + 1
        if v < head then
            last = char(v)
            out[n], pos = last, pos + 1
        elseif v < ESC then
            out[n], pos = last:rep(v - head + 1), pos + 1
        else
            out[n], pos = last:rep(Num(s, pos + 1, 2)), pos + 3
        end
    end
    local t = concat(out)
    return #t == C * C and t or false, pal, false
end

-- where each cell's record starts in the tile's text of cells with several surfaces
local function Index(s)
    if type(s) ~= "string" then return nil end
    local at, pos, cell, len = {}, 1, -1, #s
    while pos < len do
        local gap = VAL[byte(s, pos)] or 0
        if gap == ESC then cell, pos = Num(s, pos + 1, 2), pos + 3 else cell, pos = cell + 1 + gap, pos + 1 end
        at[cell] = pos
        local h = VAL[byte(s, pos)] or 0
        local more = h % 4
        pos = pos + 1 + (h % 8 >= 4 and 3 or 0) + 3 * more + (more > 0 and 1 or 0)
        if h >= 32 then pos = pos + 1 + 2 * (VAL[byte(s, pos)] or 0) end
    end
    return at
end

local function Tile(M, k)
    local t = M.tiles[k]
    if not t then
        if M.held >= G.KEEP then M.tiles, M.held = {}, 0 end   -- (cheap to unpack again)
        local s = M.D.layers and M.D.layers[k]
        local text, pal, wide = Decode(M.D.tiles[k], M.C)
        t = { text = text, pal = pal, wide = wide, rec = s, at = Index(s) }
        t.high = M.D.heights and M.D.heights[k] or nil
        M.tiles[k], M.held = t, M.held + 1
        M.read = M.read + 1
    end
    M.lastK, M.last = k, t
    return t
end

-- a cell's open-air value, and its record (text, position) when it has several surfaces
local function Read(M, gx, gy)
    if gx < 0 or gy < 0 or gx >= M.GX or gy >= M.GY then return 0 end
    local C = M.C
    local k = floor(gx / C) * M.ny + floor(gy / C)
    local t = k == M.lastK and M.last or Tile(M, k)
    local text = t.text
    if not text then return 0 end
    local lc = (gx % C) * C + gy % C
    local v
    if type(text) == "number" then v = text
    elseif t.wide then v = t.pal[byte(text, 2 * lc + 1) * 256 + byte(text, 2 * lc + 2)]
    else v = t.pal[byte(text, lc + 1)] end
    local pos = t.at and t.at[lc]
    return v or 0, pos and t.rec, pos
end

-- (2026-12-21, the user at the zealot in the Brill cellar: "got me in the house now but not in the baisment") the map
-- knew floors but no heights: a step 7 yd down looked like any other. Its heights: per tile the squares with more than
-- one floor, one of them under a roof: the gap to the next square (as in the floors' own text), then a letter a floor
-- = its height in yards modulo 87 (floors one step apart are never that far from each other).
local function HighAt(t)
    local s, rec = t.high, t.rec
    if type(s) ~= "string" then return {} end
    local at, pos, cell, len = {}, 1, -1, #s
    while pos <= len do
        local gap = VAL[byte(s, pos)] or 0
        if gap == ESC then cell, pos = Num(s, pos + 1, 2), pos + 3 else cell, pos = cell + 1 + gap, pos + 1 end
        -- (2026-12-22, the inn's upstairs stair: no height at its foot, a square with one floor) also the one-floor squares
        -- a step away from those; one without a record of its own has one floor
        local r = t.at and t.at[cell]
        at[cell] = pos
        pos = pos + (r and (VAL[byte(rec, r)] or 0) % 4 or 0) + 1
    end
    return pos == len + 1 and at or {}
end
local function High(M, spot)
    local c, l = floor(spot / 4), spot % 4
    local gx, gy = floor(c / M.GY), c % M.GY
    if gx < 0 or gy < 0 or gx >= M.GX or gy >= M.GY then return nil end
    local C = M.C
    local k = floor(gx / C) * M.ny + floor(gy / C)
    local t = k == M.lastK and M.last or Tile(M, k)
    if not t.high then return nil end
    if not t.hat then t.hat = HighAt(t) end
    local pos = t.hat[(gx % C) * C + gy % C]
    return pos and VAL[byte(t.high, pos + l)] or nil
end
function G.Rise(M, a, b)
    local za = High(M, a)
    local zb = za and High(M, b)
    if not zb then return nil end
    return (zb - za + 43) % 87 - 43
end

-- ------------------------------------------------------------------ the map addon (2026-12-19: moved here from the
-- old arrow's LiveWalk.lua, which is gone with the old arrow)
--   ns.Ground.Register(cont, data) -> bool (AllinOneGuide.RegisterWalkMap)   ns.Ground.Ready(cont) -> bool
G.raw, G.ADDON, G.FORMAT, G.TELL_AFTER = {}, "AllinOneGuide_WalkMap", 3, 30

local function Ok(v) return type(v) == "number" and v == v end

function G.Register(cont, data)
    if not Ok(cont) or type(data) ~= "table" or type(data.tiles) ~= "table" then return false end
    for _, f in ipairs({ "x0", "y0", "cs", "C", "ny", "GX", "GY" }) do
        if not Ok(data[f]) then return false end
    end
    if data.layers ~= nil and type(data.layers) ~= "table" then return false end
    -- (only the format this code reads: an older or newer data addon is left unused, the arrow points straight)
    if data.v ~= G.FORMAT then G.oldFormat = tostring(data.v) return false end
    G.raw[cont] = data
    G.maps[cont] = nil
    return true
end

-- G.status: nil (not tried yet), "loaded", "missing", "disabled", "old" (another data format / interface) or "failed";
-- anything but "loaded" is said once a login in chat (G.Tell, TELL_AFTER s after the try) and shown by the self-test.
local TELL = { missing = "WALKMAP_MISSING", disabled = "WALKMAP_DISABLED", old = "WALKMAP_OLD", failed = "WALKMAP_FAILED" }
-- (once a LOGIN, the user 2026-12-05: "Once per login (Recommended)") kept over a /reload in the character's save
-- (module "walkmap", told = true; cleared on a real login). Told() reads, Told(true / false) sets.
local function Told(set)
    local DB = ns.DB
    if ns.safeMode or not (DB and type(DB.char) == "table" and DB.Module) or (DB.readOnly and DB.readOnly.char) then return nil end
    local mods = DB.char.modules
    local m = type(mods) == "table" and type(mods.walkmap) == "table" and mods.walkmap or nil
    if set == nil then return m ~= nil and m.told == true end
    if set == false then
        if m then m.told = nil end
        return
    end
    local mod, ro = DB.Module("walkmap", "char", 1)
    if mod and not ro then mod.told = true end
end
G.Told = Told

function G.Tell()
    if G.told or not TELL[G.status or ""] then return end
    G.told = true
    Told(true)
    local text = ns.L and ns.L[TELL[G.status]]
    if text and ns.Print then ns.Print(text) end
end

-- The data addon: loaded once (LoadOnDemand). Not in combat (a big file: no hitch in a fight).
function G.Load()
    if G.tried then return next(G.raw) ~= nil end
    local Co = ns.Compat
    if not (Co and Co.LoadAddOn) then return false end
    if Co.InCombat and Co.InCombat() then return false end
    G.tried = true
    G.triedAt = Co.Now and Co.Now() or 0
    -- (the client answers "not loadable, DEMAND_LOADED" for every load-on-demand addon not loaded yet: that one is
    -- loaded, as the pack loader does)
    local PL = ns.PackLoader
    if PL and PL.State then
        local ok, state = pcall(PL.State, G.ADDON)
        state = ok and state or nil
        if state == "missing" or state == "disabled" or state == "old" or state == "broken" then
            G.status = state == "broken" and "failed" or state
            return false
        end
    end
    local _, _, reason = pcall(Co.LoadAddOn, G.ADDON)
    if next(G.raw) ~= nil then
        G.status = "loaded"
        return true
    end
    if G.oldFormat or reason == "INTERFACE_VERSION" then G.status = "old"
    elseif reason == "MISSING" then G.status = "missing"
    elseif reason == "DISABLED" then G.status = "disabled"
    else G.status = "failed" end
    return false
end

-- Self-test: the walking map's state (loaded with its data format and version, or why not).
ns.SelfChecks = ns.SelfChecks or {}
ns.SelfChecks[#ns.SelfChecks + 1] = { label = "walkmap", fn = function(h)
    h.Count()
    local Co = ns.Compat
    local version = Co and Co.AddOnMeta and Co.AddOnMeta(G.ADDON, "Version") or nil
    local conts = {}
    for c in pairs(G.raw) do conts[#conts + 1] = tostring(c) end
    table.sort(conts)
    local s = G.status or (G.tried and "failed" or "not loaded yet")
    if s == "loaded" then
        h.Info(("walkmap: loaded, format %d, version %s, continents %s"):format(G.FORMAT, tostring(version),
            table.concat(conts, ",")))
    else
        local extra = G.oldFormat and (", data format " .. G.oldFormat .. " (this guide reads " .. G.FORMAT .. ")") or ""
        h.Info(("walkmap: %s%s, version %s - the arrow points straight"):format(s, extra, tostring(version)))
        -- (not installed / turned off is the player's choice: told, not a fault)
        if s == "old" or s == "failed" then
            h.Problem("walkmap: " .. s .. extra .. " (arrow falls back to the straight line)")
        end
    end
end }

-- off only with the straight arrow (Settings S.ArrowMode; an old save's smart arrow off = straight)
function G.On()
    local S = ns.Settings
    if S and S.ArrowMode then return S.ArrowMode() ~= "straight" end
    if S and S.Get and S.Get("smartArrow") == false then return false end
    return true
end

function G.Ready(cont)
    if not G.On() then return false end
    if G.raw[cont] then return true end
    G.Load()
    -- (said when the arrow wants the map, TELL_AFTER s after the load was tried: never among the login lines)
    if G.status and G.status ~= "loaded" and not G.told then
        local Co = ns.Compat
        local now = Co and Co.Now and Co.Now()
        if type(now) == "number" and G.triedAt and now - G.triedAt >= G.TELL_AFTER then G.Tell() end
    end
    return G.raw[cont] ~= nil
end

-- Load the data while the loading screen is up (no hitch later).
if ns.Events and ns.Events.On then
    ns.Events.On("PLAYER_ENTERING_WORLD", G, function(_, isInitialLogin)
        -- (the user, 2026-12-05: "Once per login (Recommended)") the map note is said once a LOGIN: the first
        -- PLAYER_ENTERING_WORLD of a /reload (isInitialLogin false, or unknown / a secret value) keeps it quiet
        if not G.pewSeen then
            G.pewSeen = true
            local Co = ns.Compat
            local secret = Co and Co.IsSecret and Co.IsSecret(isInitialLogin)
            if not secret and isInitialLogin == true then Told(false)
            elseif Told() then G.told = true end
        end
        if G.On() and not G.tried then G.Load() end
    end, "smartarrow")
end

function G.Open(cont)
    if not G.Ready(cont) then return nil end
    local D = G.raw[cont]
    local M = G.maps[cont]
    if not M or M.D ~= D then
        M = { D = D, cont = cont, cs = D.cs, C = D.C, ny = D.ny, GX = D.GX, GY = D.GY, x0 = D.x0, y0 = D.y0,
            tiles = {}, held = 0, read = 0 }
        G.maps[cont] = M
    end
    return M
end

-- ------------------------------------------------------------------ cells and spots
function G.Cell(M, wx, wy) return floor((wx - M.x0) / M.cs), floor((wy - M.y0) / M.cs) end
function G.Spot(M, gx, gy, l) return (gx * M.GY + gy) * 4 + l end
function G.Split(M, spot)
    local c = floor(spot / 4)
    return floor(c / M.GY), c % M.GY, spot % 4
end
function G.Mid(M, spot)
    local c = floor(spot / 4)
    return M.x0 + (floor(c / M.GY) + 0.5) * M.cs, M.y0 + (c % M.GY + 0.5) * M.cs
end

function G.Count(M, gx, gy)
    local v, s, pos = Read(M, gx, gy)
    if v < 256 then return 0 end
    return s and (VAL[byte(s, pos)] or 0) % 4 + 1 or 1
end

-- the layer of the land itself
function G.Main(M, gx, gy)
    local _, s, pos = Read(M, gx, gy)
    return s and floor((VAL[byte(s, pos)] or 0) / 8) % 4 or 0
end

-- the first letter of layer l's steps (l >= 1; l = layers: the letter after them, their kinds)
local function LayerAt(h, pos, l) return pos + 1 + (h % 8 >= 4 and 3 or 0) + 3 * (l - 1) end

function G.Kind(M, spot)
    local gx, gy, l = G.Split(M, spot)
    local v, s, pos = Read(M, gx, gy)
    if l == 0 or not s then return floor(v / 256) end
    local h = VAL[byte(s, pos)] or 0
    return floor((VAL[byte(s, LayerAt(h, pos, h % 4 + 1))] or 0) / 4 ^ (l - 1)) % 4 + 1
end

local POW2, POW4, POW5 = {}, {}, {}
for d = 1, 8 do POW2[d], POW4[d], POW5[d] = 2 ^ (d - 1), 4 ^ (d - 1), 5 ^ (d - 1) end

function G.Ways(M, spot, out)
    local gx, gy, l = G.Split(M, spot)
    local v, s, pos = Read(M, gx, gy)
    if v < 256 then return 0 end
    local GY, n = M.GY, 0
    local U = out.up   -- (when the caller keeps one: true for a stair step >= 256, false for the others)
    local h = s and VAL[byte(s, pos)] or 0
    local low = v % 256
    local up = l == 0 and h % 8 >= 4 and Num(s, pos + 1, 3) or 0
    local own = l > 0 and s and Num(s, LayerAt(h, pos, l), 3) or 0
    for d = 1, 8 do
        local to   -- the layer landed on
        if l == 0 then
            if floor(low / POW2[d]) % 2 == 1 then to = 0
            else
                local u = floor(up / POW4[d]) % 4
                if u > 0 then to = u end
            end
        else
            local t = floor(own / POW5[d]) % 5
            if t > 0 then to = t - 1 end
        end
        if to then
            n = n + 1
            out[n], out[-n] = ((gx + DX[d]) * GY + gy + DY[d]) * 4 + to, d
            if U then U[n] = false end
        end
    end
    -- the cell's extra steps: one-way drops off an edge (< 128), and (2026-12-19, the map's stairs into houses) steps
    -- onto a surface as high or higher (>= 256: 256 + layer * 32 + (way - 1) * 4 + target layer), plain steps like the
    -- others: no drop price, no "down", the line goes on through them. (128-159: cut marks, not steps.)
    if h >= 32 then
        local layers = h % 4 + 1
        local q = LayerAt(h, pos, layers) + (layers > 1 and 1 or 0)
        for j = 0, (VAL[byte(s, q)] or 0) - 1 do
            local e = Num(s, q + 1 + 2 * j, 2)
            local up = e >= 256
            if up then e = e - 256 end
            if (up or e < 128) and floor(e / 32) == l then
                local d = floor(e / 4) % 8 + 1
                n = n + 1
                out[n], out[-n] = ((gx + DX[d]) * GY + gy + DY[d]) * 4 + e % 4, up and d or d + 8
                if U then U[n] = up end
            end
        end
    end
    return n
end

-- the target layer of a stair step (an extra step >= 256) of layer l the way d, or nil
local function Stair(s, pos, h, l, d)
    if h < 32 then return nil end
    local layers = h % 4 + 1
    local q = LayerAt(h, pos, layers) + (layers > 1 and 1 or 0)
    for j = 0, (VAL[byte(s, q)] or 0) - 1 do
        local e = Num(s, q + 1 + 2 * j, 2)
        if e >= 256 then
            e = e - 256
            if floor(e / 32) == l and floor(e / 4) % 8 + 1 == d then return e % 4 end
        end
    end
    return nil
end

function G.Toward(M, spot, dx, dy)
    local d = WAY[dx * 3 + dy]
    if not d then return nil end
    local gx, gy, l = G.Split(M, spot)
    local v, s, pos = Read(M, gx, gy)
    if v < 256 then return nil end
    local to
    if l == 0 then
        if floor(v % 256 / POW2[d]) % 2 == 1 then to = 0
        elseif s then
            local h = VAL[byte(s, pos)] or 0
            local u = h % 8 >= 4 and floor(Num(s, pos + 1, 3) / POW4[d]) % 4 or 0
            if u > 0 then to = u end
        end
    elseif s then
        local h = VAL[byte(s, pos)] or 0
        local t = floor(Num(s, LayerAt(h, pos, l), 3) / POW5[d]) % 5
        if t > 0 then to = t - 1 end
    end
    if not to and s then to = Stair(s, pos, VAL[byte(s, pos)] or 0, l, d) end
    return to and ((gx + dx) * M.GY + gy + dy) * 4 + to or nil
end

function G.Near(M, wx, wy, cells)
    local cx, cy = G.Cell(M, wx, wy)
    if G.Count(M, cx, cy) > 0 then return cx, cy end
    local best, bx, by
    for gx = cx - cells, cx + cells do
        for gy = cy - cells, cy + cells do
            if G.Count(M, gx, gy) > 0 then
                local mx, my = M.x0 + (gx + 0.5) * M.cs, M.y0 + (gy + 0.5) * M.cs
                local d = (mx - wx) ^ 2 + (my - wy) ^ 2
                if not best or d < best then best, bx, by = d, gx, gy end
            end
        end
    end
    return bx, by
end

function G.Pin(M, id)
    local pins = M.D.pins
    local spot = id ~= nil and type(pins) == "table" and pins[id] or nil
    return type(spot) == "number" and spot or nil
end
