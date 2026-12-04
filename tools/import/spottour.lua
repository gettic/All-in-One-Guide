-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Spawn spot rounds (v0.3.1 fix, routing): writes packs-src\spottours\tours.lua, the order the arrow leads round the
-- spawn spots of a kill step ("Spawn spot 1 of n", Engine\Spots.lua) and the walk of each leg of that round that
-- can't be walked straight (round a house, a fence, up a slope). Read on a LOCAL copy of Shortest Path Forever's
-- walking grid (https://github.com/cjber/shortest-path-forever, GPL-3.0-or-later, by Cillian Berragan; its own
-- decoder, tools\import\spfwalk.lua); nothing of SPF is copied, only our own coordinates are kept.
--   1. every spot list the addon builds (Engine\Spots.lua SP.For: an objective step's targetNpc / npc, else its
--      quest's mobs from Data\QuestMobs.lua; on the step's map, a step with no map on every map its mobs have
--      spots on), from packs-src\spots\*.lua merged as tools\build.lua compiles them (a later file wins a target)
--   2a. spots under a building's roof (SPF's ceiling data, W:Roofed: inside a house, a crypt) are left out when at
--      least ROOF_KEEP spots and half of the list stay outdoors (v0.3.1 fix: "the first spawn point was still in a
--      little house"); a roof over a spot open all round (ROOF_OPEN: a pavilion, a bridge) doesn't count
--   2. spots boxed in (W:Openness below OPEN_MIN: walls round them, a house) are left out when the list keeps at
--      least OPEN_KEEP of its spots and 3 that are open; a cave camp or hillside where most spots are boxed keeps all
--   3. the round: nearest neighbour from the list's first spot (the one nearest the step), then 2-opt, closed
--   4. each leg (spot before -> spot) the grid can't walk straight gets the walk's points (W.strict: the straight
--      line itself must be walkable cell by cell and pass under no roof, W:Straight; a walk through a building
--      gets a point at each door); a walk follows a road only where it leads the same way (spfwalk W:Choose)
--   5. entry walks (smart walk, 2026-12-03): for a kill step with no place of its own, from the step before it (out of
--      its building by the connectors) to the round's spot that walk reaches best (ST.Entry)
--   Our own facts: the order, which spots are left out, the walk points (map %).
-- Run (from the repository folder; the SPF copy and its unpacked cache are arguments, never stored):
--   luajit tools/import/spottour.lua --spf <SPF dir> --cache <cache dir> [--sql <ClassicDB.sql>] [--report file]
--   [--check]      --check: write nothing, fail when the file would change
-- As a library: local ST = assert(loadfile("tools/import/spottour.lua"))("--lib", "<tools folder>")
local args = { ... }
local toolsDir = (args[1] == "--lib" and args[2])
    or (arg and arg[0] and arg[0]:match("^(.*)[/\\]import[/\\][^/\\]+$")) or "tools"
local Lib = assert(loadfile(toolsDir .. "/packlib.lua"))()
local ST = { OPEN_MIN = 0.75, OPEN_KEEP = 2 / 3, ROOF_KEEP = 3, ROOF_OPEN = 0.95, OUT = "packs-src/spottours/tours.lua", QUEST_MOBS = "AllinOneGuide/Data/QuestMobs.lua" }
ST.Lib = Lib
local sqrt = math.sqrt

local function Num(v) return type(v) == "number" and v == v end

-- The spot data as the addon sees it: packs-src\spots\*.lua in tools\build.lua's order, a later file wins a target.
function ST.LoadSpots(dir)
    dir = dir or "packs-src/spots"
    local files = {}
    for _, f in ipairs(Lib.ListDir(dir, "lua")) do files[#files + 1] = dir .. "/" .. f end
    table.sort(files)
    local data, maps = {}, {}
    for _, path in ipairs(files) do
        local d = assert(Lib.LoadData(path))
        for k, list in pairs(d.targets or {}) do
            local pts = {}
            -- as compiled (0.1 %)
            for i, s in ipairs(list) do pts[i] = { math.floor(s[1] * 10 + 0.5) / 10, math.floor(s[2] * 10 + 0.5) / 10 } end
            data[k] = pts
            local id, m = k:match("^(%d+)@(%d+)$")
            id, m = tonumber(id), tonumber(m)
            maps[id] = maps[id] or {}
            maps[id][m] = true
        end
    end
    return data, maps
end

-- The step's mobs as Engine\Spots.lua's Mobs(): targetNpc, npc, else the quest's mobs; no repeats.
function ST.Mobs(s, questMobs)
    if s.type ~= "objective" then return nil end
    local ids, seen = {}, {}
    local function Add(id) if Num(id) and id > 0 and not seen[id] then seen[id] = true ids[#ids + 1] = id end end
    Add(s.targetNpc)
    Add(s.npc)
    if #ids == 0 and Num(s.quest) then for _, id in ipairs(questMobs[s.quest] or {}) do Add(id) end end
    return #ids > 0 and ids or nil
end

-- Every spot list key ("npc|npc@map") of every pack's objective steps, with its spots { short, map, x, y } in the
-- addon's list order. Returns { [key] = list }, sorted keys, entries { [key] = { { map, x, y } ... } }: where a kill
-- step with no place of its own ("as you go": the arrow's stand-in target, Engine\Spots.lua SP.Stand) is started
-- from (the step before it with a place on that map; smart walk 2026-12-03).
local WL
function ST.Lists(data, maps, questMobs, packFiles)
    WL = WL or assert(loadfile(toolsDir .. "/walklegs.lua"))()
    local lists, keys, entries = {}, {}, {}
    for _, f in ipairs(packFiles) do
        local pack = Lib.LoadData(f)
        local routes = type(pack) == "table" and type(pack.routes) == "table" and Lib.Expand(pack) or {}
        for _, r in ipairs(routes) do
            local prev
            for _, s in ipairs(r.steps) do
                local ids = ST.Mobs(s, questMobs)
                if ids and not Num(s.map) and prev then
                    for _, id in ipairs(ids) do for m in pairs(maps[id] or {}) do
                        if m == prev.map then
                            local key = table.concat(ids, "|") .. "@" .. m
                            entries[key] = entries[key] or {}
                            local dup = false
                            for _, e in ipairs(entries[key]) do if e.x == prev.x and e.y == prev.y then dup = true end end
                            if not dup then entries[key][#entries[key] + 1] = { map = m, x = prev.x, y = prev.y } end
                        end
                    end end
                end
                if Num(s.map) and Num(s.x) and Num(s.y) and not WL.Side(s) and s.type ~= "fly" and s.type ~= "hearth" then
                    prev = { map = s.map, x = s.x, y = s.y }
                end
                if ids then
                    local on = {}
                    if Num(s.map) then on[1] = s.map else
                        local seen = {}
                        for _, id in ipairs(ids) do for m in pairs(maps[id] or {}) do
                            if not seen[m] then seen[m] = true on[#on + 1] = m end
                        end end
                        table.sort(on)
                    end
                    for _, m in ipairs(on) do
                        local key = table.concat(ids, "|") .. "@" .. m
                        if lists[key] == nil then
                            local list = {}
                            for _, id in ipairs(ids) do
                                for i, p in ipairs(data[id .. "@" .. m] or {}) do
                                    list[#list + 1] = { short = id .. "#" .. i, map = m, x = p[1], y = p[2] }
                                end
                            end
                            lists[key] = #list > 0 and list or false
                            if #list > 0 then keys[#keys + 1] = key end
                        end
                    end
                end
            end
        end
    end
    table.sort(keys)
    return lists, keys, entries
end

-- The addon's own SmartRoute with the built connector rooms (as tools\import\walkbake.lua): a start inside a building
-- leaves it by its connectors first. W = an open spfwalk handle.
function ST.Rooms(W)
    local repo = toolsDir .. "/.."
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
    local ok = pcall(function()
        assert(loadfile(repo .. "/AllinOneGuide/Engine/SmartRoute.lua"))("AllinOneGuide", sns)
        local conn = loadfile(repo .. "/AllinOneGuide/Routes/Connectors.lua")
        if conn then conn("AllinOneGuide", sns) end
        sns.SmartRoute.Build()
    end)
    return ok and sns.SmartRoute or nil
end

-- Entry walks (smart walk, 2026-12-03): from where an "as you go" kill step starts (from = { map, x, y }, the step
-- before it) to the spot of the round the walk reaches best: the ENTRY_TRY nearest spots are walked (W:Leg, roads
-- only where they lead the same way) and the one with the lowest length - ROAD_BONUS x yards on road wins (a road
-- yard is easier to follow). A start in a building walks from its way out (the connectors lead there).
-- Returns "x,y>npc#i>x,y[,HINT];..." (the walk's first point is where it starts: the way out, else nothing), or nil.
ST.ENTRY_TRY, ST.ROAD_BONUS = 4, 0.5
function ST.Entry(W, SR, from, round, memo)
    local m = from.map
    local start, anchor = { map = m, x = from.x, y = from.y, type = "accept" }, false
    local room = SR and SR.RoomAt(m, from.x / 100, from.y / 100, nil)
    if room then
        local R = SR.rooms[room]
        if not R or R.grid then room = nil
        elseif not R.indoor then return nil end   -- a hand-made outdoor area: the connectors' job
    end
    local Fmt = ST.Fmt
    local fwx, fwy = W:ToWorld(m, from.x, from.y)
    if not fwx then return nil end
    local cands = {}
    for _, p in ipairs(round) do
        cands[#cands + 1] = { p = p, d = p.wx and sqrt((p.wx - fwx) ^ 2 + (p.wy - fwy) ^ 2) or 1e9 }
    end
    table.sort(cands, function(a, b) if a.d ~= b.d then return a.d < b.d end return a.p.short < b.p.short end)
    if room then
        local tgt = cands[1] and cands[1].p
        if not tgt then return nil end
        local ids = SR.Dijkstra({ map = m, x = from.x / 100, y = from.y / 100 }, { map = m, x = tgt.x / 100, y = tgt.y / 100 }, room, nil)
        local k = 1
        while ids and ids[k] and SR.nodes[ids[k]].inside == room do k = k + 1 end
        if not (ids and ids[k]) then return nil end
        local c = SR.nodes[ids[k]].src
        if SR.RoomAt(c.map, c.x / 100, c.y / 100, nil) then return nil end
        start, anchor = { map = c.map, x = c.x, y = c.y, type = "objective" }, true
    end
    local best
    for i = 1, math.min(ST.ENTRY_TRY, #cands) do
        local p = cands[i].p
        local lk = "e" .. m .. ":" .. start.x .. ":" .. start.y .. ">" .. p.x .. ":" .. p.y
        local r = memo.legs[lk]
        if not r then
            r = W:Leg(start, p)
            local on = 0
            if r.walk then on = W:ChainRoad(r.st, r.walk, 1, #r.walk)
            elseif r.a and r.b then
                local ax, ay = W:NodeWorld(r.st, r.a.k, r.a.n)
                local bx, by = W:NodeWorld(r.st, r.b.k, r.b.n)
                on = W:LineRoad(r.st, ax, ay, bx, by)
            end
            r = { status = r.status, points = r.points, len = r.len or r.yards, on = on, onRoad = r.onRoad }
            memo.legs[lk] = r
        end
        if (r.status == "open" or r.status == "walk") and r.len then
            local score = r.len - ST.ROAD_BONUS * (r.on or 0)
            if not best or score < best.score then best = { score = score, p = p, r = r } end
        end
    end
    if not best then return nil end
    local parts, hint = {}, "VIA_WALK_AROUND"
    if anchor then parts[1] = Fmt(start.x) .. "," .. Fmt(start.y) end
    if best.r.status == "walk" then
        if not anchor then parts[1] = Fmt(start.x) .. "," .. Fmt(start.y) end
        for _, q in ipairs(best.r.points or {}) do
            local s = Fmt(q[2]) .. "," .. Fmt(q[3])
            if q[4] and q[4] ~= hint then s, hint = s .. "," .. q[4], q[4] end
            if q[5] then s = s .. ",f" .. q[5] end
            if q[1] ~= m then s = s .. ",m" .. q[1] end
            parts[#parts + 1] = s
        end
    end
    memo.entryRoad = (memo.entryRoad or 0) + (best.r.onRoad and 1 or 0)
    return ("%s,%s>%s>%s"):format(Fmt(from.x), Fmt(from.y), best.p.short, table.concat(parts, ";"))
end

-- Nearest neighbour from the first spot, then 2-opt (deterministic). pts have wx / wy. Returns indexes.
function ST.Round(pts)
    local n = #pts
    local order = {}
    for i = 1, n do order[i] = i end
    if n < 4 then return order end
    local function D(a, b) return sqrt((pts[a].wx - pts[b].wx) ^ 2 + (pts[a].wy - pts[b].wy) ^ 2) end
    order = { 1 }
    local used = { [1] = true }
    for _ = 2, n do
        local last, best, bd = order[#order], nil, nil
        for j = 1, n do
            if not used[j] then
                local d = D(last, j)
                if not bd or d < bd then best, bd = j, d end
            end
        end
        order[#order + 1], used[best] = best, true
    end
    local improved, passes = true, 0
    while improved and passes < 50 do
        improved, passes = false, passes + 1
        for i = 1, n - 2 do
            for k = i + 1, n - 1 do
                local a, b, c, e = order[i], order[i + 1], order[k], order[k + 1]
                if D(a, b) + D(c, e) > D(a, c) + D(b, e) + 0.01 then
                    local lo, hi = i + 1, k
                    while lo < hi do order[lo], order[hi] = order[hi], order[lo] lo, hi = lo + 1, hi - 1 end
                    improved = true
                end
            end
        end
    end
    return order
end

local function Fmt(v) return (("%.2f"):format(v):gsub("0+$", ""):gsub("%.$", "")) end
ST.Fmt = Fmt

-- One list: { o, d, w, e }, notes. W = an open spfwalk handle; starts = the list's entries (ST.Lists), SR = ST.Rooms.
function ST.Tour(W, key, list, memo, starts, SR)
    local notes = {}
    local m = list[1].map
    local pts = {}
    for _, s in ipairs(list) do
        local wx, wy, c = W:ToWorld(m, s.x, s.y)
        if not wx then return nil, { key .. ": no zone box for map " .. m } end
        local p = { short = s.short, map = m, x = s.x, y = s.y, wx = wx, wy = wy, c = c, type = "objective" }
        local mk = m .. ":" .. s.x .. ":" .. s.y
        local ok = memo.open[mk]
        if ok == nil then
            local st = W:State(c)
            local share, node = W:Openness(st, wx, wy, nil)
            ok = share or false
            memo.open[mk] = ok
            local roofed, gap = false, nil
            if node then roofed, gap = W:Roofed(st, node.k, node.n) end
            memo.roof[mk] = roofed and (gap or 0) or false
        end
        p.open, p.roof = ok, memo.roof[mk]
        pts[#pts + 1] = p
    end
    -- rule 2a (v0.3.1 fix 2): spots under a building's roof (SPF's ceiling data: inside a house, a crypt) are left
    -- out when the camp keeps at least ROOF_KEEP spots and half of them outdoors; a camp that is mostly indoors keeps all
    local outdoors = {}
    -- (a roof over a spot that is open all round is a pavilion or a bridge, not a house: that one stays)
    for _, p in ipairs(pts) do
        if p.roof and type(p.open) == "number" and p.open >= ST.ROOF_OPEN then p.roof = false end
        if not p.roof then outdoors[#outdoors + 1] = p end
    end
    local dropped = {}
    if #outdoors < #pts and #outdoors >= ST.ROOF_KEEP and #outdoors >= #pts / 2 then
        for _, p in ipairs(pts) do
            if p.roof then
                dropped[#dropped + 1] = p.short
                memo.roofed = (memo.roofed or 0) + 1
                notes[#notes + 1] = ("  left out %s %s (%.1f, %.1f): under a roof %.0f yd up (open %.2f)"):format(key,
                    p.short, p.x, p.y, p.roof, type(p.open) == "number" and p.open or -1)
            end
        end
        pts = outdoors
    end
    -- rule 2: boxed-in spots left out when the camp is mostly open
    local open = 0
    for _, p in ipairs(pts) do if p.open == false or p.open >= ST.OPEN_MIN then open = open + 1 end end
    local keep = {}
    if open >= 3 and open >= #pts * ST.OPEN_KEEP and open < #pts then
        for _, p in ipairs(pts) do
            if p.open == false or p.open >= ST.OPEN_MIN then keep[#keep + 1] = p
            else
                dropped[#dropped + 1] = p.short
                notes[#notes + 1] = ("  left out %s %s (%.1f, %.1f): open %.2f"):format(key, p.short, p.x, p.y, p.open)
            end
        end
    else
        keep = pts
    end
    local order = ST.Round(keep)
    local round = {}
    for k, i in ipairs(order) do round[k] = keep[i] end
    local w = {}
    if #round > 1 then
        for k, b in ipairs(round) do
            local a = round[k - 1] or round[#round]
            local lk = a.map .. ":" .. a.x .. ":" .. a.y .. ">" .. b.x .. ":" .. b.y
            local r = memo.legs[lk]
            if not r then
                r = W:Leg(a, b)
                r = { status = r.status, why = r.why, points = r.points }
                memo.legs[lk] = r
            end
            memo.count[r.status] = (memo.count[r.status] or 0) + 1
            if r.status == "walk" then
                -- "x,y[,HINT][,f<floor>][,m<map>]": the hint where it changes, a floor on a walk over / under itself,
                -- the map where it isn't the list's own (a walk that crosses a zone border)
                local parts, hint = {}, "VIA_WALK_AROUND"
                for _, q in ipairs(r.points or {}) do
                    local s = Fmt(q[2]) .. "," .. Fmt(q[3])
                    if q[4] and q[4] ~= hint then s, hint = s .. "," .. q[4], q[4] end
                    if q[5] then s = s .. ",f" .. q[5] end
                    if q[1] ~= m then s = s .. ",m" .. q[1] end
                    parts[#parts + 1] = s
                end
                if #parts > 0 then
                    w[b.short] = table.concat(parts, ";")
                else
                    notes[#notes + 1] = ("  no walk kept %s %s -> %s: no points"):format(key, a.short, b.short)
                end
            elseif r.status == "nowalk" then
                notes[#notes + 1] = ("  nowalk %s %s (%.1f, %.1f) -> %s (%.1f, %.1f): %s"):format(key, a.short, a.x, a.y,
                    b.short, b.x, b.y, tostring(r.why))
            end
        end
    end
    local o = {}
    for k, p in ipairs(round) do o[k] = p.short end
    -- entry walks (smart walk): one per place an "as you go" step of this list starts from
    local e = {}
    for _, from in ipairs(starts or {}) do
        local text = ST.Entry(W, SR, from, round, memo)
        if text then e[#e + 1] = text
        else notes[#notes + 1] = ("  no entry walk %s from %.2f, %.2f"):format(key, from.x, from.y) end
    end
    memo.entries = (memo.entries or 0) + #e
    return { o = table.concat(o, " "), d = #dropped > 0 and table.concat(dropped, " ") or nil, w = w,
        e = #e > 0 and table.concat(e, "|") or nil }, notes
end

function ST.Text(tours, keys, version)
    local L = {
        "-- SPDX-License-Identifier: GPL-3.0-or-later",
        "-- Copyright (C) 2026 gettic",
        "-- Spawn spot rounds (packs-src\\FORMAT.md \"Spawn spot rounds\"), per spot list (npc|npc@uiMapID as the addon",
        "-- builds it): o = the round (npc#i = the i-th spot of that npc in packs-src\\spots), d = spots left out (boxed in",
        "-- by walls), w = the walk to a spot from the one before it in the round (map %, a hint key where it changes),",
        "-- e = entry walks \"from x,y>first spot>walk|...\" (where an \"as you go\" step starts -> the spot it joins at).",
        "-- Generated by tools\\import\\spottour.lua on Shortest Path Forever's walking grid (GPL-3.0-or-later, by Cillian",
        "-- Berragan; credited). Never edit by hand.",
        "return {",
        ("    formatVersion = 1, license = \"GPL-3.0-or-later\", spf = %q,"):format(tostring(version)),
        "    tours = {",
    }
    for _, k in ipairs(keys) do
        local t = tours[k]
        local wk = {}
        for s in pairs(t.w) do wk[#wk + 1] = s end
        table.sort(wk)
        local wp = {}
        for _, s in ipairs(wk) do wp[#wp + 1] = ("[%q] = %q"):format(s, t.w[s]) end
        L[#L + 1] = ("        [%q] = { o = %q,%s w = { %s }%s },"):format(k, t.o, t.d and (" d = %q,"):format(t.d) or "",
            table.concat(wp, ", "), t.e and (", e = %q"):format(t.e) or "")
    end
    L[#L + 1] = "    },"
    L[#L + 1] = "}"
    return table.concat(L, "\n") .. "\n"
end

-- Checks a tours table: shape, every round / left-out spot exists in the spot data, no spot twice. Returns problems.
function ST.Check(d, data, name)
    local errs = {}
    local function E(msg) errs[#errs + 1] = name .. ": " .. msg end
    if type(d) ~= "table" or type(d.tours) ~= "table" then E("not a tours table") return errs end
    for k, t in pairs(d.tours) do
        local ids, m = tostring(k):match("^([%d|]+)@(%d+)$")
        if not ids or type(t) ~= "table" or type(t.o) ~= "string" then E("bad entry " .. tostring(k))
        else
            local seen = {}
            local function Spot(tok)
                local id, i = tok:match("^(%d+)#(%d+)$")
                local list = id and data and data[id .. "@" .. m]
                if not id then E(k .. ": bad spot " .. tok)
                elseif data and not (list and list[tonumber(i)]) then E(k .. ": no spot " .. tok)
                elseif seen[tok] then E(k .. ": spot twice " .. tok) end
                seen[tok] = true
            end
            for tok in t.o:gmatch("%S+") do Spot(tok) end
            for tok in (t.d or ""):gmatch("%S+") do Spot(tok) end
            for s, text in pairs(t.w or {}) do
                if not seen[s] or type(text) ~= "string" or not text:match("^[%d%.]+,[%d%.]+") then E(k .. ": bad walk " .. tostring(s)) end
            end
            if t.e ~= nil then
                local inRound = {}
                for tok in t.o:gmatch("%S+") do inRound[tok] = true end
                for part in tostring(t.e):gmatch("[^|]+") do
                    local s, walk = part:match("^[%d%.]+,[%d%.]+>(%d+#%d+)>(.*)$")
                    if not s or not inRound[s] or not (walk == "" or walk:match("^[%d%.]+,[%d%.]+")) then
                        E(k .. ": bad entry " .. part)
                    end
                end
            end
        end
    end
    return errs
end

function ST.Main(argv)
    local opts = { out = ST.OUT }
    local i = 1
    while i <= #argv do
        local a = argv[i]
        if a == "--spf" or a == "--cache" or a == "--sql" or a == "--out" or a == "--report" then
            opts[a:sub(3)] = argv[i + 1]
            i = i + 2
        elseif a == "--check" then opts.check = true i = i + 1
        else print("unknown argument " .. a) return false end
    end
    if not opts.spf or not opts.cache then
        print("usage: luajit tools/import/spottour.lua --spf <SPF dir> --cache <cache dir> [--sql <ClassicDB.sql>]"
            .. " [--report file] [--check]")
        return false
    end
    local SW = assert(loadfile(toolsDir .. "/import/spfwalk.lua"))()
    local W = assert(SW.Open({ spf = opts.spf, cache = opts.cache, sql = opts.sql }))
    W.strict = true   -- a leg is open only when its straight line is walkable (no wall, no house on it)
    W.roads = true    -- (smart walk) a walk round something follows a road where the road leads the same way
    if not W.roadCells then print("note: SPF copy has no Data/RoadCells.lua: no road facts") end
    local SR = ST.Rooms(W)
    if not SR then print("note: connector rooms not loaded: entry walks start where the step before is") end
    W:SetRooms(SR)
    if not W.roofs then print("note: SPF copy has no Routing/PathCeiling.lua: no roof facts (spots in houses stay)") end
    local version
    do
        local fh = io.open(opts.spf .. "/ShortestPathForever.toc", "rb")
        version = fh and fh:read("*a"):match("## Version:%s*(%S+)")
        if fh then fh:close() end
    end
    local data, maps = ST.LoadSpots()
    local questMobs = {}
    do
        local f = loadfile(ST.QUEST_MOBS)
        local ns = {}
        if f and pcall(f, "AllinOneGuide", ns) and type(ns.QuestMobs) == "table" then questMobs = ns.QuestMobs end
    end
    local packFiles = {}
    for _, f in ipairs(Lib.ListDir("packs-src", "lua")) do packFiles[#packFiles + 1] = "packs-src/" .. f end
    table.sort(packFiles)
    local lists, keys, entries = ST.Lists(data, maps, questMobs, packFiles)
    local tours, out, report = {}, {}, {}
    local memo = { open = {}, roof = {}, legs = {}, count = {} }
    local left, walks = 0, 0
    local t0 = os.clock()
    for _, k in ipairs(keys) do
        local t, notes = ST.Tour(W, k, lists[k], memo, entries[k], SR)
        for _, n in ipairs(notes) do report[#report + 1] = n end
        if t then
            tours[k] = t
            out[#out + 1] = k
            for _ in (t.d or ""):gmatch("%S+") do left = left + 1 end
            for _ in pairs(t.w) do walks = walks + 1 end
        end
    end
    local summary = ("spot rounds: %d lists, %d spots left out (%d under a roof), legs open %d / walk %d / nowalk %d / skip %d, %d walks kept, %d entry walks (%d on a road) (SPF %s, %.0f s)")
        :format(#out, left, memo.roofed or 0, memo.count.open or 0, memo.count.walk or 0, memo.count.nowalk or 0, memo.count.skip or 0,
            walks, memo.entries or 0, memo.entryRoad or 0, tostring(version), os.clock() - t0)
    print(summary)
    local errs = ST.Check({ tours = tours }, data, "tours")
    for _, e in ipairs(errs) do print("ERROR " .. e) end
    if #errs > 0 then return false end
    if opts.report then
        local fh = assert(io.open(opts.report, "wb"))
        fh:write(summary .. "\n" .. table.concat(report, "\n") .. "\n")
        fh:close()
        print("report " .. opts.report)
    end
    local text = ST.Text(tours, out, version)
    local old = Lib.ReadFile(opts.out)
    if old == text then print("unchanged " .. opts.out) return true end
    if opts.check then print("DIFFERS " .. opts.out) return false end
    local fh = io.open(opts.out, "wb")
    if not fh then
        os.execute('mkdir "' .. opts.out:gsub("/[^/]*$", ""):gsub("/", "\\") .. '"')
        fh = assert(io.open(opts.out, "wb"))
    end
    fh:write(text)
    fh:close()
    print("wrote " .. opts.out)
    return true
end

if args[1] == "--lib" then return ST end
if not ST.Main(args) then os.exit(1) end
