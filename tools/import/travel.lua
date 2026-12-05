-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- B3 travel table converter (v0.3.0). Reads LOCAL copies only (nothing is downloaded, nothing is run):
--   Shortest Path Forever v1.41.0 (https://github.com/cjber/shortest-path-forever, GPL-3.0-or-later, by Cillian
--   Berragan): Data\Taxi.lua (taxi nodes, flight seconds measured by InFlight, MIT), Data\Routes.lua (boats,
--   zeppelins), Data\Transports.lua (Deeprun Tram, lifts), Data\Zones.lua (zone regions, for world -> map %);
--   QuestieDB (Questie project, GPL-3.0): NPC flags (8 flight master, 128 innkeeper) and spawns;
--   packs-src\travel\legs.lua (ours): our short keys for the docks.
-- Every SPF file is read as DATA ONLY with tools\import\luadata.lua; every name / site / comment string, path
-- points, frames and SPF's Nav maps are dropped (tos condition 1). Only numbers are kept: ids, uiMapID, x, y,
-- seconds, sides.
-- Writes packs-src\travel\travel.lua (the readable source); tools\build.lua compiles it into
-- AllinOneGuide\Routes\Travel.lua (TR.Compile) and fills the taxi node of fly / getfp steps (TR.FillNodes).
-- Run (from the repository folder):
--   luajit tools/import/travel.lua [--spf ../.addons/ShortestPathForever] [--questiedb ../.addons/QuestieDB]
--                                  [--out packs-src/travel/travel.lua] [--check] [--docks] [--date YYYY-MM-DD]
--   --check: write nothing, fail when the file would change.  --docks: list every dock (for legs.lua).
-- As a library: local TR = assert(loadfile("tools/import/travel.lua"))("--lib", "tools")
local args = { ... }
local toolsDir = (args[1] == "--lib" and args[2])
    or (arg and arg[0] and arg[0]:match("^(.*)[/\\]import[/\\][^/\\]+$")) or "tools"
local LD = assert(loadfile(toolsDir .. "/import/luadata.lua"))()
local bit = require("bit")

local TR = {
    FP_MATCH = 60,      -- yards: a QuestieDB flight master this close to a taxi node is that node's flight master
    STEP_MATCH = 80,    -- yards: a fly / getfp step this close to a flight master gets its node
    DOCK_R = 25, TO_R = 60,
    AT_R = 8,           -- yards: a dock on a tower's platform (legs.lua at / z): reached this close, on top
    CLASSIC_ROUTE_MAX = 10000,   -- route ids above this are WoW Forever's new lines: confirmed = false
    SIDES = { Alliance = "A", Horde = "H" },
}

local function ReadFile(path)
    local fh = io.open(path, "rb")
    if not fh then return nil end
    local t = fh:read("*a")
    fh:close()
    return t
end
TR.ReadFile = ReadFile

local function R1(v) return math.floor(v * 10 + 0.5) / 10 end

-- ------------------------------------------------------------------ SPF files (data only)
-- Splits a generated SPF file into its `ns.Name = value` / `ns.Name[k] = value` assignments and parses each value
-- with the literal-only parser. Returns { { name, key, value }, ... }.
function TR.Assignments(text)
    local out, cur = {}, nil
    local function Close()
        if not cur then return end
        local v, err = LD.Parse("return " .. table.concat(cur.lines, "\n"), { maxDepth = 24 })
        if v == nil then error(("ns.%s%s: %s"):format(cur.name, cur.key and ("[" .. cur.key .. "]") or "", tostring(err))) end
        out[#out + 1] = { name = cur.name, key = cur.key, value = v }
        cur = nil
    end
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        line = line:gsub("\r$", "")
        local name, key, rest = line:match("^ns%.([%a_][%w_]*)%[(%-?%d+)%]%s*=%s*(.*)$")
        if not name then
            name, rest = line:match("^ns%.([%a_][%w_]*)%s*=%s*(.*)$")
            key = nil
        end
        if name then
            Close()
            cur = { name = name, key = key and tonumber(key), lines = { rest } }
        elseif cur then
            cur.lines[#cur.lines + 1] = line
        end
    end
    Close()
    return out
end

function TR.ReadSpf(dir)
    local spf = { nodes = {}, paths = {}, docks = {}, routes = {}, zones = {} }
    local function Load(file)
        local text = ReadFile(dir .. "/Data/" .. file)
        if not text then error("can't read " .. dir .. "/Data/" .. file) end
        return TR.Assignments(text)
    end
    for _, a in ipairs(Load("Taxi.lua")) do
        if a.name == "TaxiNodes" then
            for id, n in pairs(a.value) do
                spf.nodes[id] = { map = n.map, x = n.x, y = n.y, side = TR.SIDES[n.faction] or "N" }
            end
        elseif a.name == "TaxiPaths" then
            for _, p in ipairs(a.value) do
                spf.paths[#spf.paths + 1] = { p.from, p.to, p.seconds }
            end
        end
    end
    local function Dock(d)
        local w = d.walk or d.pin or d
        return { map = w.map, x = w.x, y = w.y, cont = d.map }
    end
    local function Route(r)
        local stops = {}
        for i, s in ipairs(r.stops or {}) do stops[i] = { dock = s.dock, arrive = s.arrive, depart = s.depart } end
        return { kind = r.kind, faction = r.faction, period = r.period, stops = stops }
    end
    for _, file in ipairs({ "Routes.lua", "Transports.lua" }) do
        for _, a in ipairs(Load(file)) do
            if a.name == "Docks" and a.key then spf.docks[a.key] = Dock(a.value)
            elseif a.name == "Docks" then for i, d in pairs(a.value) do spf.docks[i] = Dock(d) end
            elseif a.name == "Routes" and a.key then spf.routes[a.key] = Route(a.value)
            elseif a.name == "Routes" then for id, r in pairs(a.value) do spf.routes[id] = Route(r) end end
        end
    end
    for _, a in ipairs(Load("Zones.lua")) do
        if a.name == "Zones" then
            for id, z in pairs(a.value) do
                spf.zones[id] = { map = z.map, minX = z.minX, minY = z.minY, maxX = z.maxX, maxY = z.maxY, city = z.city ~= nil }
            end
        end
    end
    local toc = ReadFile(dir .. "/ShortestPathForever.toc") or ""
    spf.version = toc:match("## Version: (%S+)") or "?"
    return spf
end

-- ------------------------------------------------------------------ world yards <-> zone map percent
-- SPF world coords: x = north, y = west. Map %: px = (maxY - y) / (maxY - minY), py = (maxX - x) / (maxX - minX).
function TR.Pct(z, x, y)
    return (z.maxY - y) / (z.maxY - z.minY) * 100, (z.maxX - x) / (z.maxX - z.minX) * 100
end
function TR.Size(z) return z.maxY - z.minY, z.maxX - z.minX end

-- The zone (uiMapID) a world point is in: a city region first, else the zone whose region holds it most centrally
-- (regions overlap). `force` (a uiMapID) wins when given. Returns map, px, py or nil.
function TR.ToMap(zones, cont, x, y, force)
    if force then
        local z = zones[force]
        if not z or z.map ~= cont then return nil end
        local px, py = TR.Pct(z, x, y)
        return force, R1(px), R1(py)
    end
    local best, bestScore
    for id, z in pairs(zones) do
        if z.map == cont then
            local px, py = TR.Pct(z, x, y)
            if px >= 0 and px <= 100 and py >= 0 and py <= 100 then
                local score = math.min(px, 100 - px, py, 100 - py) + (z.city and 1000 or 0)
                if not bestScore or score > bestScore or (score == bestScore and id < best) then best, bestScore = id, score end
            end
        end
    end
    if not best then return nil end
    local px, py = TR.Pct(zones[best], x, y)
    return best, R1(px), R1(py)
end

-- yards between two points on one zone map (percent), with the map's size (w, h)
function TR.Yards(w, h, x1, y1, x2, y2)
    local dx, dy = (x1 - x2) * w / 100, (y1 - y2) * h / 100
    return math.sqrt(dx * dx + dy * dy)
end

-- ------------------------------------------------------------------ QuestieDB flight masters and innkeepers
function TR.ReadQuestie(qdir)
    local QS = assert(loadfile(toolsDir .. "/import/questie-spawns.lua"))("--lib", toolsDir)
    local toc = qdir .. "/QuestieDB_Forever.toc"
    local all = setmetatable({}, { __index = function() return true end })
    local ents, stats, meta = QS.ReadEntities(toc, { Npc = { ids = all, fields = { S = true, [15] = true } } })
    if not ents then error(tostring(stats)) end
    local want, fm, inn = {}, {}, {}
    for id, e in pairs(ents.Npc) do
        local f = e[15]
        if type(f) == "number" then
            if bit.band(f, 8) ~= 0 then fm[id] = true want[id] = true end
            if bit.band(f, 128) ~= 0 then inn[id] = true want[id] = true end
        end
    end
    local areaMaps = assert(QS.AreaMaps(qdir .. "/support/Forever/Zones/areaIdToUiMapId.lua"))
    local spawns, missing, st2 = QS.ReadToc(toc, want, areaMaps)
    local q = { fm = {}, inn = {}, noSpawn = {}, version = meta.Version or "?", commit = meta["BUILD-COMMIT"] or "?",
        decodeErrors = stats.decodeError + (st2 and st2.decodeError or 0) }
    for _, id in ipairs(missing) do q.noSpawn[#q.noSpawn + 1] = id end
    for id in pairs(fm) do if spawns[id] then q.fm[id] = spawns[id] end end
    for id in pairs(inn) do if spawns[id] then q.inn[id] = spawns[id] end end
    q.fmCount, q.innCount = 0, 0
    for _ in pairs(fm) do q.fmCount = q.fmCount + 1 end
    for _ in pairs(inn) do q.innCount = q.innCount + 1 end
    q.fmIds, q.innIds = fm, inn
    return q
end

-- ------------------------------------------------------------------ building the source records
local function Sorted(t)
    local k = {}
    for id in pairs(t) do k[#k + 1] = id end
    table.sort(k)
    return k
end

local function Mod(v, p) return ((v % p) + p) % p end

-- legsDef = packs-src\travel\legs.lua: { docks = { [spfDock] = { key, map = optional forced uiMapID } },
--   routes = { [routeId] = { every = optional minutes override } }, skip = { [routeId] = "why" } }
function TR.Build(spf, q, legsDef, date, maps)
    local src = { fp = {}, inn = {}, flights = {}, routes = {}, docks = {}, legs = {}, gaps = {} }
    local function Gap(s) src.gaps[#src.gaps + 1] = s end
    -- flight masters: node -> nearest QuestieDB flight master spawn within FP_MATCH yards
    local usedFm = {}
    for _, node in ipairs(Sorted(spf.nodes)) do
        local n = spf.nodes[node]
        local best, bestD, bm, bx, by, near
        for _, npc in ipairs(Sorted(q.fm)) do
            local pts = q.fm[npc]
            for k = 1, #pts, 3 do
                local z = spf.zones[pts[k]]
                if z and z.map == n.map then
                    local px, py = TR.Pct(z, n.x, n.y)
                    local w, h = TR.Size(z)
                    local d = TR.Yards(w, h, px, py, pts[k + 1], pts[k + 2])
                    if not near or d < near then near = d end
                    if d <= TR.FP_MATCH and (not bestD or d < bestD) then best, bestD, bm, bx, by = npc, d, pts[k], pts[k + 1], pts[k + 2] end
                end
            end
        end
        if best then
            usedFm[best] = true
            src.fp[#src.fp + 1] = { node = node, npc = best, map = bm, x = R1(bx), y = R1(by), side = n.side,
                src = "spf+questie", confirmed = true }
        else
            local map, px, py = TR.ToMap(spf.zones, n.map, n.x, n.y)
            if map then
                src.fp[#src.fp + 1] = { node = node, map = map, x = px, y = py, side = n.side, src = "spf", confirmed = false }
                Gap(("taxi node %d (map %d): no QuestieDB flight master within %d yd (nearest %s yd; kept at the node, npc unknown)")
                    :format(node, map, TR.FP_MATCH, near and tostring(math.floor(near)) or "none"))
            else
                Gap(("taxi node %d: on continent %d outside every known zone region: dropped"):format(node, n.map))
            end
        end
    end
    for _, npc in ipairs(Sorted(q.fm)) do
        if not usedFm[npc] then Gap(("flight master %d: no taxi node within %d yd (not shipped)"):format(npc, TR.FP_MATCH)) end
    end
    -- innkeepers: every QuestieDB spawn on a map our routes know (tools\data\maps.lua)
    for _, npc in ipairs(Sorted(q.inn)) do
        local pts, dropped = q.inn[npc], {}
        for k = 1, #pts, 3 do
            if not maps or maps[pts[k]] then
                src.inn[#src.inn + 1] = { npc = npc, map = pts[k], x = R1(pts[k + 1]), y = R1(pts[k + 2]), src = "questie", confirmed = true }
            else
                dropped[pts[k]] = (dropped[pts[k]] or 0) + 1
            end
        end
        for m, c in pairs(dropped) do Gap(("innkeeper %d: %d spot(s) on map %d, not in tools\\data\\maps.lua yet: dropped"):format(npc, c, m)) end
    end
    for _, id in ipairs(q.noSpawn) do
        if q.innIds[id] then Gap(("innkeeper %d: no spawn in QuestieDB (recorder)"):format(id)) end
        if q.fmIds[id] then Gap(("flight master %d: no spawn in QuestieDB"):format(id)) end
    end
    -- flight seconds
    local nodeOk = {}
    for _, f in ipairs(src.fp) do nodeOk[f.node] = true end
    for _, p in ipairs(spf.paths) do
        if nodeOk[p[1]] and nodeOk[p[2]] and type(p[3]) == "number" then src.flights[#src.flights + 1] = { p[1], p[2], math.floor(p[3] + 0.5) } end
    end
    table.sort(src.flights, function(a, b) if a[1] ~= b[1] then return a[1] < b[1] end return a[2] < b[2] end)
    -- boats, zeppelins, tram (lifts stay smart arrow connectors; the user's answer, 2026-11-30)
    local keyOf, mapOf = {}, {}
    local atOf = {}
    for d, def in pairs(legsDef.docks or {}) do
        keyOf[d], mapOf[d] = def[1], def.map
        -- (round 13) a tower's platform: where you board (map percent) and its height
        if type(def.at) == "table" and type(def.z) == "number" then atOf[d] = { def.at[1], def.at[2], def.z } end
    end
    -- a leg's dock / landing point: the platform with its height (5th value) when legs.lua has one
    local function DockPt(sd, r, rAt)
        local a = atOf[sd.spf]
        if a then return { sd.map, a[1], a[2], rAt or r, a[3] } end
        return { sd.map, sd.x, sd.y, r }
    end
    for _, rid in ipairs(Sorted(spf.routes)) do
        local r = spf.routes[rid]
        if r.kind == "boat" or r.kind == "zeppelin" or r.kind == "tram" then
            if (legsDef.skip or {})[rid] then
                Gap(("route %d (%s): skipped: %s"):format(rid, r.kind, legsDef.skip[rid]))
            else
                local period = r.period / 1000
                local n = #r.stops
                local route = { route = rid, ride = r.kind, side = TR.SIDES[r.faction] or "N", period = math.floor(period + 0.5),
                    stops = {}, legs = {}, wait = {}, src = "spf",
                    confirmed = r.kind == "tram" or rid < TR.CLASSIC_ROUTE_MAX }
                local ok = true
                local stopDocks = {}
                for i, s in ipairs(r.stops) do
                    local d = spf.docks[s.dock]
                    local map, px, py
                    if d then map, px, py = TR.ToMap(spf.zones, d.map, d.x, d.y, mapOf[s.dock]) end
                    if not map then
                        ok = false
                        Gap(("route %d: dock %s outside every known zone region: route dropped"):format(rid, tostring(s.dock)))
                    else
                        local id = rid * 10 + i
                        route.stops[i] = id
                        route.wait[i] = math.floor(Mod(s.depart - s.arrive, r.period) / 1000 + 0.5)
                        local nxt = r.stops[i % n + 1]
                        route.legs[i] = math.floor(Mod(nxt.arrive - s.depart, r.period) / 1000 + 0.5)
                        stopDocks[i] = { dock = id, spf = s.dock, map = map, x = px, y = py, cont = d.cont }
                    end
                end
                if ok then
                    -- one train per SPF route: the two tram routes run on one line; keep the first, halve the wait
                    src.routes[#src.routes + 1] = route
                    for i, sd in ipairs(stopDocks) do
                        src.docks[#src.docks + 1] = { dock = sd.dock, route = rid, map = sd.map, x = sd.x, y = sd.y, src = "spf",
                            confirmed = route.confirmed }
                        if not keyOf[sd.spf] then Gap(("route %d stop %d (SPF dock %d): no key in legs.lua: no leg"):format(rid, i, sd.spf)) end
                    end
                    -- directed legs: every ordered pair of stops (a 3-stop line gives 6)
                    local def = (legsDef.routes or {})[rid] or {}
                    for a = 1, n do
                        for b = 1, n do
                            local A, B = stopDocks[a], stopDocks[b]
                            if a ~= b and keyOf[A.spf] and keyOf[B.spf] and not def.noLegs then
                                local secs, i = 0, a
                                while i ~= b do
                                    secs = secs + route.legs[i]
                                    i = i % n + 1
                                    if i ~= b then secs = secs + route.wait[i] end
                                end
                                local every = def.every or (period / 60)
                                src.legs[#src.legs + 1] = {
                                    id = keyOf[A.spf] .. ">" .. keyOf[B.spf], kind = r.kind,
                                    faction = r.faction == "Alliance" and "Alliance" or r.faction == "Horde" and "Horde" or "both",
                                    dock = DockPt(A, TR.DOCK_R, TR.AT_R), to = DockPt(B, TR.TO_R),
                                    every = R1(every), rideMin = R1(secs / 60), cross = A.cont ~= B.cont or nil,
                                    route = rid, src = "spf", seen = date, confirmed = route.confirmed,
                                }
                            end
                        end
                    end
                end
            end
        end
    end
    -- two lines giving the same leg (the direct Menethil - Auberdine boat and the one calling at Southshore):
    -- keep the shorter ride
    local best = {}
    for _, l in ipairs(src.legs) do
        local b = best[l.id]
        if not b or l.rideMin < b.rideMin or (l.rideMin == b.rideMin and l.route < b.route) then best[l.id] = l end
    end
    local legs = {}
    for _, l in ipairs(src.legs) do
        if best[l.id] == l then legs[#legs + 1] = l
        else Gap(("leg %s of route %d dropped: route %d gives it with a shorter ride"):format(l.id, l.route, best[l.id].route)) end
    end
    table.sort(legs, function(a, b) return a.id < b.id end)
    src.legs = legs
    -- class-only gossip flights (our own hand list in legs.lua): copied through as they are
    src.gossip = {}
    for _, g in ipairs(legsDef.gossip or {}) do src.gossip[#src.gossip + 1] = g end
    table.sort(src.gossip, function(a, b) return tostring(a.id) < tostring(b.id) end)
    return src
end

-- ------------------------------------------------------------------ writing the readable source
local Lit
local function Key(k)
    if type(k) == "string" and k:match("^[%a_][%w_]*$") then return k end
    return "[" .. Lit(k) .. "]"
end
Lit = function(v)
    local t = type(v)
    if t == "string" then return string.format("%q", v) end
    if t == "number" then
        if v == math.floor(v) then return string.format("%d", v) end
        return (string.format("%.2f", v):gsub("0+$", ""))
    end
    if t == "boolean" or t == "nil" then return tostring(v) end
    local parts, n = {}, #v
    for i = 1, n do parts[#parts + 1] = Lit(v[i]) end
    local keys = {}
    for k in pairs(v) do if not (type(k) == "number" and k >= 1 and k <= n) then keys[#keys + 1] = k end end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, k in ipairs(keys) do parts[#parts + 1] = Key(k) .. " = " .. Lit(v[k]) end
    return "{ " .. table.concat(parts, ", ") .. " }"
end
TR.Lit = Lit

local ORDER = {
    fp = { "node", "npc", "map", "x", "y", "side", "src", "confirmed" },
    inn = { "npc", "map", "x", "y", "src", "confirmed" },
    routes = { "route", "ride", "side", "period", "stops", "legs", "wait", "src", "confirmed" },
    docks = { "dock", "route", "map", "x", "y", "src", "confirmed" },
    legs = { "id", "kind", "faction", "dock", "to", "every", "rideMin", "cross", "npc", "route", "src", "seen", "confirmed" },
    gossip = { "id", "class", "side", "npc", "map", "x", "y", "to", "s", "src", "seen", "confirmed" },
}
local function Rec(r, order)
    local parts = {}
    for _, k in ipairs(order) do if r[k] ~= nil then parts[#parts + 1] = k .. " = " .. Lit(r[k]) end end
    return "{ " .. table.concat(parts, ", ") .. " }"
end

TR.MIT = {
    "MIT License",
    "",
    "Copyright (c) 2009-2024 TotalPackage, 2022 Deranjata, 2025-2026 LudiusMaximus",
    "",
    "Permission is hereby granted, free of charge, to any person obtaining a copy",
    "of this software and associated documentation files (the \"Software\"), to deal",
    "in the Software without restriction, including without limitation the rights",
    "to use, copy, modify, merge, publish, distribute, sublicense, and/or sell",
    "copies of the Software, and to permit persons to whom the Software is",
    "furnished to do so, subject to the following conditions:",
    "",
    "The above copyright notice and this permission notice shall be included in all",
    "copies or substantial portions of the Software.",
    "",
    "THE SOFTWARE IS PROVIDED \"AS IS\", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR",
    "IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,",
    "FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE",
    "AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER",
    "LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,",
    "OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE",
    "SOFTWARE.",
}

-- The notice both files start with (after the SPDX / copyright lines).
function TR.Notice(meta)
    local o = {
        "-- Travel table (B3): taxi nodes and their flight masters, innkeepers, flight seconds, boats, zeppelins and",
        "-- the Deeprun Tram, with directed legs for the `ride` step. Bare numbers only: ids, uiMapID, x, y, seconds,",
        "-- sides. Names are read in game at runtime; no Blizzard text, art or sound; nothing read from a WoW install.",
        "-- Sources:",
        "--   Shortest Path Forever " .. meta.spf .. " (https://github.com/cjber/shortest-path-forever), GPL-3.0-or-later,",
        "--     Copyright (C) Cillian Berragan: taxi nodes, boat / zeppelin / tram routes, docks, timetables and zone regions",
        "--     (its inputs: WoW Forever client tables via wago.tools build 1.60.1.70938 as facts; CMaNGOS classic-db",
        "--     22b51464, GPL-3.0; the CMaNGOS mangos-classic transport model, GPL-2.0-or-later).",
        "--   QuestieDB " .. meta.questie .. " (https://github.com/Questie/Questie), GPL-3.0: flight master and innkeeper",
        "--     NPC ids and spawn points.",
        "--   InFlight (https://github.com/LudiusMaximus/InFlight), MIT: the flight seconds (via SPF), notice below.",
        "-- Converted and changed by gettic, " .. meta.date .. ": world yards turned into zone map percent, flight masters",
        "-- matched to taxi nodes, legs built from the timetables, every name and path point dropped",
        "-- (tools\\import\\travel.lua).",
        "-- InFlight duration data license:",
    }
    for _, l in ipairs(TR.MIT) do o[#o + 1] = (l == "" and "--" or ("-- " .. l)) end
    return o
end

function TR.SourceText(src, meta)
    local o = { "-- SPDX-License-Identifier: GPL-3.0-or-later", "-- Copyright (C) 2026 gettic" }
    for _, l in ipairs(TR.Notice(meta)) do o[#o + 1] = l end
    o[#o + 1] = "-- Made by tools/import/travel.lua from local copies and packs-src/travel/legs.lua; rerun it, don't edit by hand."
    o[#o + 1] = "-- src: spf / questie / spf+questie; confirmed = false until the recorder (or a QuestieDB match) confirms it."
    o[#o + 1] = "return {"
    o[#o + 1] = "    formatVersion = 1,"
    o[#o + 1] = "    license = \"GPL-3.0-or-later\","
    o[#o + 1] = "    seen = " .. Lit(meta.date) .. ","
    o[#o + 1] = "    sources = " .. Lit({ spf = meta.spf, questie = meta.questie, spfBuild = "1.60.1.70938", cmangos = "22b51464" }) .. ","
    for _, part in ipairs({ "fp", "inn", "routes", "docks", "legs", "gossip" }) do
        if part == "gossip" then
            o[#o + 1] = "    -- gossip: class-only flights started by talking to an NPC (packs-src/travel/legs.lua; seconds: InFlight, MIT)"
        end
        o[#o + 1] = "    " .. part .. " = {"
        for _, r in ipairs(src[part] or {}) do o[#o + 1] = "        " .. Rec(r, ORDER[part]) .. "," end
        o[#o + 1] = "    },"
    end
    o[#o + 1] = "    -- flights: { from node, to node, seconds } (InFlight, MIT)"
    o[#o + 1] = "    flights = {"
    local line = {}
    for i, f in ipairs(src.flights) do
        line[#line + 1] = Lit(f)
        if #line == 6 or i == #src.flights then
            o[#o + 1] = "        " .. table.concat(line, ", ") .. ","
            line = {}
        end
    end
    o[#o + 1] = "    },"
    o[#o + 1] = "}"
    return table.concat(o, "\n") .. "\n"
end

-- ------------------------------------------------------------------ checking and compiling the source
TR.RIDES = { boat = true, zeppelin = true, tram = true }
function TR.Check(t, maps)
    local errs = {}
    local function E(f, ...) errs[#errs + 1] = "travel: " .. f:format(...) end
    if type(t) ~= "table" or t.formatVersion ~= 1 then return { "travel: formatVersion must be 1" } end
    local function Pos(where, map, x, y)
        if type(map) ~= "number" or (maps and not maps[map]) then E("%s: unknown map %s", where, tostring(map)) end
        if type(x) ~= "number" or type(y) ~= "number" or x < 0 or x > 100 or y < 0 or y > 100 then E("%s: x / y out of 0-100", where) end
    end
    local nodes = {}
    for i, f in ipairs(t.fp or {}) do
        if type(f.node) ~= "number" or nodes[f.node] then E("fp %d: missing or repeated node", i) end
        nodes[f.node or 0] = f.side or true
        Pos("fp " .. tostring(f.node), f.map, f.x, f.y)
        if not (f.side == "A" or f.side == "H" or f.side == "N") then E("fp %s: side must be A / H / N", tostring(f.node)) end
    end
    for i, n in ipairs(t.inn or {}) do
        if type(n.npc) ~= "number" then E("inn %d: npc missing", i) end
        Pos("inn " .. tostring(n.npc), n.map, n.x, n.y)
    end
    for _, f in ipairs(t.flights or {}) do
        if not (nodes[f[1]] and nodes[f[2]] and type(f[3]) == "number" and f[3] > 0) then E("flight %s>%s: unknown node or bad seconds", tostring(f[1]), tostring(f[2])) end
    end
    local docks = {}
    for _, d in ipairs(t.docks or {}) do
        if docks[d.dock] then E("dock %s repeated", tostring(d.dock)) end
        docks[d.dock] = d
        Pos("dock " .. tostring(d.dock), d.map, d.x, d.y)
    end
    for _, r in ipairs(t.routes or {}) do
        if not TR.RIDES[r.ride] then E("route %s: ride must be boat / zeppelin / tram", tostring(r.route)) end
        for _, s in ipairs(r.stops or {}) do if not docks[s] then E("route %s: unknown dock %s", tostring(r.route), tostring(s)) end end
    end
    local legs = {}
    for _, l in ipairs(t.legs or {}) do
        if type(l.id) ~= "string" or not l.id:match("^[a-z0-9%-]+>[a-z0-9%-]+$") then E("leg %s: id must be <from>><to>, lowercase", tostring(l.id)) end
        if legs[l.id] then E("leg %s repeated", l.id) end
        legs[l.id or "?"] = true
        if not TR.RIDES[l.kind] then E("leg %s: kind must be boat / zeppelin / tram", tostring(l.id)) end
        if not (l.faction == "Alliance" or l.faction == "Horde" or l.faction == "both") then E("leg %s: faction", tostring(l.id)) end
        for _, k in ipairs({ "dock", "to" }) do
            local p = l[k]
            if type(p) ~= "table" then E("leg %s: %s missing", tostring(l.id), k) else Pos("leg " .. tostring(l.id) .. " " .. k, p[1], p[2], p[3]) end
        end
        if type(l.every) ~= "number" or l.every <= 0 then E("leg %s: every", tostring(l.id)) end
        if not (l.src and l.seen and l.confirmed ~= nil) then E("leg %s: src / seen / confirmed needed", tostring(l.id)) end
    end
    -- class-only gossip flights
    local gids = {}
    for i, g in ipairs(t.gossip or {}) do
        local id = type(g.id) == "string" and g.id or ("#" .. i)
        if type(g.id) ~= "string" or not g.id:match("^[a-z0-9%-]+>[a-z0-9%-]+$") then E("gossip %s: id must be <from>><to>, lowercase", id) end
        if gids[id] then E("gossip %s repeated", id) end
        gids[id] = true
        if not TR.CLASSES[g.class] then E("gossip %s: class must be one of the class tokens (DRUID, MAGE, ...)", id) end
        if not (g.side == "A" or g.side == "H") then E("gossip %s: side must be A / H", id) end
        if type(g.npc) ~= "number" then E("gossip %s: npc missing", id) end
        Pos("gossip " .. id, g.map, g.x, g.y)
        local toSide = type(g.to) == "number" and nodes[g.to]
        if not toSide then E("gossip %s: to must be a taxi node of the fp list", id)
        elseif toSide ~= "N" and toSide ~= g.side then E("gossip %s: to node %d is the other side's (%s)", id, g.to, tostring(toSide)) end
        if type(g.s) ~= "number" or g.s <= 0 then E("gossip %s: s (seconds) must be above 0", id) end
        if not (g.src and g.seen and g.confirmed ~= nil) then E("gossip %s: src / seen / confirmed needed", id) end
    end
    return errs
end
TR.CLASSES = { WARRIOR = true, PALADIN = true, HUNTER = true, ROGUE = true, PRIEST = true, SHAMAN = true, MAGE = true,
    WARLOCK = true, DRUID = true }

-- The shipped file AllinOneGuide\Routes\Travel.lua (plain data; same source, same bytes).
function TR.Compile(t)
    local meta = { spf = t.sources.spf, questie = t.sources.questie, date = t.seen }
    local o = { "-- SPDX-License-Identifier: GPL-3.0-or-later", "-- Copyright (C) 2026 gettic" }
    for _, l in ipairs(TR.Notice(meta)) do o[#o + 1] = l end
    o[#o + 1] = "-- Compiled by tools\\build.lua from packs-src\\travel\\travel.lua; do not edit."
    o[#o + 1] = "local _, ns = ..."
    o[#o + 1] = "local T = {}"
    o[#o + 1] = "ns.Travel = T"
    o[#o + 1] = "-- FP[node] = { uiMapID, x, y, side (A / H / N), flight master npc or false, confirmed }"
    o[#o + 1] = "T.FP = {"
    for _, f in ipairs(t.fp) do
        o[#o + 1] = ("    [%d] = { %d, %s, %s, %q, %s, %s },"):format(f.node, f.map, Lit(f.x), Lit(f.y), f.side, f.npc and tostring(f.npc) or "false", tostring(f.confirmed))
    end
    o[#o + 1] = "}"
    o[#o + 1] = "-- Inn[npc] = { uiMapID, x, y, uiMapID, x, y, ... } (every spawn of that innkeeper)"
    o[#o + 1] = "T.Inn = {"
    local inn, order = {}, {}
    for _, n in ipairs(t.inn) do
        if not inn[n.npc] then inn[n.npc] = {} order[#order + 1] = n.npc end
        local l = inn[n.npc]
        l[#l + 1] = ("%d, %s, %s"):format(n.map, Lit(n.x), Lit(n.y))
    end
    table.sort(order)
    for _, id in ipairs(order) do o[#o + 1] = ("    [%d] = { %s },"):format(id, table.concat(inn[id], ", ")) end
    o[#o + 1] = "}"
    o[#o + 1] = "-- Flight[from][to] = seconds (InFlight, MIT)"
    o[#o + 1] = "T.Flight = {"
    local by, froms = {}, {}
    for _, f in ipairs(t.flights) do
        if not by[f[1]] then by[f[1]] = {} froms[#froms + 1] = f[1] end
        by[f[1]][#by[f[1]] + 1] = ("[%d] = %d"):format(f[2], f[3])
    end
    for _, a in ipairs(froms) do o[#o + 1] = ("    [%d] = { %s },"):format(a, table.concat(by[a], ", ")) end
    o[#o + 1] = "}"
    o[#o + 1] = "-- Route[id] = { ride, side, period s, stops = { dock ids }, legs = { s to the next stop }, wait = { s at each stop }, confirmed }"
    o[#o + 1] = "T.Route = {"
    for _, r in ipairs(t.routes) do
        o[#o + 1] = ("    [%d] = { %q, %q, %d, stops = %s, legs = %s, wait = %s, confirmed = %s },"):format(r.route, r.ride, r.side, r.period,
            Lit(r.stops), Lit(r.legs), Lit(r.wait), tostring(r.confirmed))
    end
    o[#o + 1] = "}"
    o[#o + 1] = "-- Dock[id] = { uiMapID, x, y, route }   (id = route * 10 + stop number)"
    o[#o + 1] = "T.Dock = {"
    for _, d in ipairs(t.docks) do o[#o + 1] = ("    [%d] = { %d, %s, %s, %d },"):format(d.dock, d.map, Lit(d.x), Lit(d.y), d.route) end
    o[#o + 1] = "}"
    o[#o + 1] = "-- Leg[\"<from>><to>\"] (B2 `ride` step): kind, faction, dock / to = { uiMapID, x, y, r yards }, every / rideMin"
    o[#o + 1] = "-- (minutes), cross (continents), route, src, seen, confirmed"
    o[#o + 1] = "T.Leg = {"
    for _, l in ipairs(t.legs) do
        local c = {}
        for k, v in pairs(l) do if k ~= "id" then c[k] = v end end
        o[#o + 1] = ("    [%q] = %s,"):format(l.id, Lit(c))
    end
    o[#o + 1] = "}"
    o[#o + 1] = "-- Gossip[\"<from>><to>\"] = { class, side, npc, uiMapID, x, y, landing node, seconds, confirmed }: class-only"
    o[#o + 1] = "-- flights started by talking to the NPC (the player talks; the addon only points at the NPC)"
    o[#o + 1] = "T.Gossip = {"
    for _, g in ipairs(t.gossip or {}) do
        o[#o + 1] = ("    [%q] = { %q, %q, %d, %d, %s, %s, %d, %d, %s },"):format(g.id, g.class, g.side, g.npc, g.map, Lit(g.x), Lit(g.y),
            g.to, g.s, tostring(g.confirmed))
    end
    o[#o + 1] = "}"
    return table.concat(o, "\n") .. "\n"
end

-- Build step: fill `node` on fly / getfp steps that have none, from the nearest flight master on the step's map
-- (within STEP_MATCH yards; the pack's side or neutral). mapSizes = tools\data\mapsizes.lua.
-- Returns filled, unmatched = { "route/step: why" }.
function TR.FillNodes(routes, t, mapSizes, faction)
    local side = faction == "Alliance" and "A" or faction == "Horde" and "H" or nil
    local filled, miss = 0, {}
    for _, r in ipairs(routes) do
        for _, s in ipairs(r.steps) do
            if (s.type == "fly" or s.type == "getfp") and s.node == nil then
                local size = s.map and mapSizes[s.map]
                local best, bestD
                local only, count = nil, 0
                for _, f in ipairs(t.fp) do
                    local sideOk = f.side == "N" or not side or f.side == side
                    -- a getfp step that names the flight master: that NPC's node
                    if s.type == "getfp" and s.npc and f.npc == s.npc and sideOk then best, bestD = f.node, 0 end
                    if f.map == s.map and sideOk then
                        count, only = count + 1, f.node
                        if size and s.x and s.y and not bestD then
                            local d = TR.Yards(size[1], size[2], s.x, s.y, f.x, f.y)
                            if d <= TR.STEP_MATCH and (not bestD or d < bestD) then best, bestD = f.node, d end
                        elseif size and s.x and s.y then
                            local d = TR.Yards(size[1], size[2], s.x, s.y, f.x, f.y)
                            if d < bestD then best, bestD = f.node, d end
                        end
                    end
                end
                -- a fly step lands at the only flight master of its side on that map (its spot may be the town)
                if not best and s.type == "fly" and count == 1 then best = only end
                if best then
                    s.node = best
                    filled = filled + 1
                else
                    miss[#miss + 1] = ("%s/%s (%s): no flight master of its side within %d yd on map %s")
                        :format(tostring(r.id), tostring(s.id), s.type, TR.STEP_MATCH, tostring(s.map))
                end
            end
        end
    end
    return filled, miss
end

-- ------------------------------------------------------------------ main
function TR.Main(argv)
    local opts = { spf = "../.addons/ShortestPathForever", questiedb = "../.addons/QuestieDB", out = "packs-src/travel/travel.lua",
        legs = "packs-src/travel/legs.lua", gaps = "plans/b3-travel-table/gaps.md" }
    local i = 1
    while i <= #argv do
        local a = argv[i]
        if a == "--check" or a == "--docks" then opts[a:sub(3)] = true i = i + 1
        else opts[a:sub(3)] = argv[i + 1] i = i + 2 end
    end
    local spf = TR.ReadSpf(opts.spf)
    if opts.docks then
        for _, rid in ipairs(Sorted(spf.routes)) do
            local r = spf.routes[rid]
            for si, s in ipairs(r.stops) do
                local d = spf.docks[s.dock]
                local map, px, py
                if d then map, px, py = TR.ToMap(spf.zones, d.map, d.x, d.y) end
                print(("route %d %s %s stop %d dock %d (%s: %s, %s) -> map %s %s,%s"):format(rid, r.kind, tostring(r.faction), si, s.dock,
                    tostring(d and d.map), tostring(d and d.x), tostring(d and d.y), tostring(map), tostring(px), tostring(py)))
            end
        end
        return true
    end
    local legsDef = {}
    local lt = ReadFile(opts.legs)
    if lt then legsDef = assert(LD.Parse(lt)) end
    local q = TR.ReadQuestie(opts.questiedb)
    local date = opts.date or (ReadFile(opts.out) or ""):match('seen = "([%d%-]+)"') or os.date("%Y-%m-%d")
    local maps = assert(loadfile(toolsDir .. "/data/maps.lua"))()
    local src = TR.Build(spf, q, legsDef, date, maps)
    local text = TR.SourceText(src, { spf = spf.version, questie = q.version, date = date })
    local parsed = assert(LD.Parse(text))
    local errs = TR.Check(parsed, maps)
    for _, e in ipairs(errs) do print("ERROR " .. e) end
    print(("travel: %d taxi nodes (%d with a QuestieDB flight master of %d), %d innkeeper spots (%d innkeepers), %d flights, "
        .. "%d routes, %d docks, %d legs, %d gaps, decode errors %d; %d bytes")
        :format(#src.fp, (function() local c = 0 for _, f in ipairs(src.fp) do if f.npc then c = c + 1 end end return c end)(),
            q.fmCount, #src.inn, q.innCount, #src.flights, #src.routes, #src.docks, #src.legs, #src.gaps, q.decodeErrors, #text))
    if opts.gaps and not opts.check then
        local g = { "# B3 travel table: gaps (made by tools/import/travel.lua, " .. date .. ")", "" }
        for _, s in ipairs(src.gaps) do g[#g + 1] = "- " .. s end
        local fh = io.open(opts.gaps, "wb")
        if fh then fh:write(table.concat(g, "\n") .. "\n") fh:close() end
    end
    if #errs > 0 then return false end
    local old = ReadFile(opts.out)
    if opts.check then
        if old ~= text then print("DIFFERS " .. opts.out) return false end
        return true
    end
    if old ~= text then
        local fh = assert(io.open(opts.out, "wb"))
        fh:write(text)
        fh:close()
        print("wrote " .. opts.out)
    end
    return true
end

if args[1] == "--lib" then return TR end
if not TR.Main(args) then os.exit(1) end
