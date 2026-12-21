-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Spawn spot generator (v0.3): writes packs-src\spots\<pack id>.lua, the spawn spots the
-- arrow leads round on kill / collect steps (Engine\Spots.lua; the round itself: tools\import\spottour.lua). Our own spots,
-- made from bare spawn position and respawn time FACTS of a LOCAL CMaNGOS classic-db SQL dump
-- (https://github.com/cmangos/classic-db, GPL-3.0), read as text by tools\import\cmangos.lua. Creatures only (no
-- game objects). Never used: waypoint / movement tables, other addons' or guides' points, the reference guides.
--   1. every objective step with an npc / targetNpc: that creature's spawns on the step's map within NEAR yd of the
--      step spot, in the step spot's connector room, outside known-exploit places (per-map fit from cmangos.lua)
--   2. spawns within LINK yd of a camp's first spawn = one spot (a camp); the spot = the camp's middle snapped to a SNAP yd
--      grid (no single spawn coordinate is copied); respawn = the camp's median spawntimesecsmin, clamped
--      MIN_RESP..MAX_RESP (DEFAULT_RESP when the dump has none)
--   3. per target (npc @ map) at most MAX spots, nearest to the step spot first; a target with fewer than MIN spots
--      gets no entry (a lone quest NPC is no hunt)
-- Run (from the repository folder; the dump path is an argument, never stored):
--   luajit tools/import/spots.lua --sql <ClassicDB.sql> [--out packs-src/spots] [--questiedb <dir>|none]
-- [--report <file>] [--check] packs-src/elwynn.lua...
--   --check: write nothing, fail when a spots file would change
-- As a library: local SP = assert(loadfile("tools/import/spots.lua"))("--lib", "<tools folder>")
local args = { ... }
local toolsDir = (args[1] == "--lib" and args[2])
    or (arg and arg[0] and arg[0]:match("^(.*)[/\\]import[/\\][^/\\]+$")) or "tools"
local SP = { NEAR = 400, LINK = 20, SNAP = 5, MAX = 40, MIN = 2, MAX_FIT = 15, MIN_RESP = 120, MAX_RESP = 900,
    KEEP_MIN = 1, DEFAULT_RESP = 300, AREA = 90, QUEST_MOBS = "AllinOneGuide/Data/QuestMobs.lua" }
--   4. huge spawn areas: only the area nearest the step spot is kept (spots chained within AREA yd of a kept spot,
--      starting at the nearest one), so a step never sends you across the zone
--   5. a step that names no mob uses its quest's mobs from Data\QuestMobs.lua (quest id -> creature ids, also cmangos)
--   6. a step with no map / spot borrows them from the nearest placed step of its section (SP.Anchored)
--   7. maps our own packs can't calibrate get their cmangos -> uiMap fit from a LOCAL QuestieDB copy
--      (--questiedb <dir>, default ../.addons/QuestieDB, "none" = off; SP.QuestieFits). Only the fit is used.
--   8. a mob cmangos has no spawns of on the step's map (maps with no fit, e.g. the Forever zone 2548, and
--      Forever-only mobs anywhere) uses its QuestieDB spawn positions with the same rules 1-4 (respawn
--      DEFAULT_RESP); such targets are listed in the file header

local Lib = assert(loadfile(toolsDir .. "/packlib.lua"))()
local CM = assert(loadfile(toolsDir .. "/import/cmangos.lua"))()
local CC = assert(loadfile(toolsDir .. "/connectors.lua"))("--lib", toolsDir)
local HP = assert(loadfile(toolsDir .. "/import/huntpath.lua"))("--lib", toolsDir)
local sizes = assert(loadfile(toolsDir .. "/data/mapsizes.lua"))()
SP.Lib, SP.CM, SP.CC, SP.sizes = Lib, CM, CC, sizes

local sqrt, floor = math.sqrt, math.floor
local function ToYd(size, p) return { p[1] / 100 * size[1], p[2] / 100 * size[2] } end
local function ToPct(size, p) return { p[1] * 100 / size[1], p[2] * 100 / size[2] } end
local function D(a, b) return sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2) end
local function R1(v) return floor(v * 10 + 0.5) / 10 end

-- Camps: spawns taken nearest-to-home first; each joins the first camp whose first spawn is within `link` yd, else
-- starts a new one (so a camp is never wider than 2 x link, even where spawns form a long chain). Returns
-- { points } lists, deterministic for the same input order.
function SP.Groups(pts, link, home)
    local order = {}
    for i = 1, #pts do order[i] = i end
    table.sort(order, function(a, b)
        local da, db = D(pts[a], home), D(pts[b], home)
        if da ~= db then return da < db end
        if pts[a][1] ~= pts[b][1] then return pts[a][1] < pts[b][1] end
        return pts[a][2] < pts[b][2]
    end)
    local out = {}
    for _, i in ipairs(order) do
        local p, joined = pts[i], false
        for _, g in ipairs(out) do
            if D(g[1], p) <= link then
                g[#g + 1] = p
                joined = true
                break
            end
        end
        if not joined then out[#out + 1] = { p } end
    end
    return out
end

local function Median(list)
    if #list == 0 then return nil end
    table.sort(list)
    return list[floor((#list + 1) / 2)]
end

function SP.Respawn(group)
    local times = {}
    for _, p in ipairs(group) do if type(p.resp) == "number" and p.resp > 0 then times[#times + 1] = p.resp end end
    local m = Median(times) or SP.DEFAULT_RESP
    m = math.max(SP.MIN_RESP, math.min(SP.MAX_RESP, m))
    return floor(m / 10 + 0.5) * 10
end

local function InExploit(exploits, map, pct, size)
    for _, x in ipairs(exploits or {}) do
        for _, pl in ipairs(x.places or {}) do
            if pl[1] == map then
                local d = D(ToYd(size, { pl[2], pl[3] }), ToYd(size, pct))
                if d <= (pl[4] or 0) then return true end
            end
        end
    end
    return false
end

-- Rule 4: the spots chained to the one nearest the step spot (each within AREA yd of an already kept spot).
function SP.Area(list)
    if #list == 0 then return list end
    local start = 1
    for i, s in ipairs(list) do if s.d < list[start].d then start = i end end
    local keep, kept, grew = { [start] = true }, { list[start] }, true
    while grew do
        grew = false
        for i, s in ipairs(list) do
            if not keep[i] then
                for _, k in ipairs(kept) do
                    if D(s.yd, k.yd) <= SP.AREA then
                        keep[i], kept[#kept + 1], grew = true, s, true
                        break
                    end
                end
            end
        end
    end
    local out = {}
    for i, s in ipairs(list) do if keep[i] then out[#out + 1] = s end end
    return out
end

-- Rule 5: Data\QuestMobs.lua as a table (quest id -> creature ids), or {}.
function SP.QuestMobs(path)
    local f = loadfile(path or SP.QUEST_MOBS)
    if not f then return {} end
    local ns = {}
    local ok = pcall(f, "AllinOneGuide", ns)
    return ok and ns.QuestMobs or {}
end

-- Rule 8: a creature's spawns from QuestieDB on uiMap m ({ x%, y% }, no respawn: DEFAULT_RESP), only for maps
-- cmangos can't place (no fit). qpts = { [npc] = { { map, x, y }, ... } } from SP.QuestieFits.
local function QuestiePoints(qpts, id, m)
    local out = {}
    for _, p in ipairs(qpts and qpts[id] or {}) do
        if p[1] == m then out[#out + 1] = { p[2], p[3] } end
    end
    return out
end

-- The spots of one creature for one step: list of { x%, y%, respawn, d (yd from the step spot) } or nil, why,
-- src ("cmangos" / "questie").
function SP.ForStep(step, id, db, fits, idx, exploits, qpts)
    local size = sizes[step.map]
    if not size then return nil, "map " .. tostring(step.map) .. " has no size" end
    local raw, src
    if fits[step.map] then
        raw, src = CM.ZonePoints(db, fits, id, step.map), "cmangos"
        -- a mob cmangos has no spawn of on this map (Forever-only mobs): its QuestieDB spawns (rule 8)
        if #raw == 0 then
            local q = QuestiePoints(qpts, id, step.map)
            if #q > 0 then raw, src = q, "questie" end
        end
    else
        raw, src = QuestiePoints(qpts, id, step.map), "questie"
        if #raw == 0 then return nil, "no spawn fit for map " .. tostring(step.map) .. " and no QuestieDB spawns" end
    end
    local home = ToYd(size, { step.x, step.y })
    -- a borrowed spot (rule 6) is often an NPC indoors; "as you go" kills are outside, so it counts as outdoors
    local homeRoom = idx and not step.anchoredBy and CC.RoomAt(idx, step.map, step.x, step.y) or nil
    local pts = {}
    for _, p in ipairs(raw) do
        local y = ToYd(size, p)
        if D(y, home) <= SP.NEAR and (not idx or CC.RoomAt(idx, step.map, p[1], p[2]) == homeRoom)
            and not InExploit(exploits, step.map, p, size) then
            pts[#pts + 1] = { y[1], y[2], resp = p[3] }
        end
    end
    if #pts == 0 then return nil, "no spawns within " .. SP.NEAR .. " yd in the step's room" end
    local out = {}
    for _, g in ipairs(SP.Groups(pts, SP.LINK, home)) do
        local sx, sy = 0, 0
        for _, p in ipairs(g) do sx, sy = sx + p[1], sy + p[2] end
        local c = { (floor(sx / #g / SP.SNAP) + 0.5) * SP.SNAP, (floor(sy / #g / SP.SNAP) + 0.5) * SP.SNAP }
        local pc = ToPct(size, c)
        if (not idx or CC.RoomAt(idx, step.map, pc[1], pc[2]) == homeRoom) and not InExploit(exploits, step.map, pc, size) then
            out[#out + 1] = { R1(pc[1]), R1(pc[2]), SP.Respawn(g), d = D(c, home), yd = c }
        end
    end
    out = SP.Area(out)
    return out, ("%d spawns, %d spots%s"):format(#pts, #out, src == "questie" and " (questie)" or ""), src
end

-- Merges a step's spots into a target's list (same rounded spot once; nearest to any step spot kept).
local function Merge(list, spots)
    local at = {}
    for k, s in ipairs(list) do at[s[1] .. ":" .. s[2]] = k end
    for _, s in ipairs(spots) do
        local key = s[1] .. ":" .. s[2]
        local k = at[key]
        if not k then
            list[#list + 1] = s
            at[key] = #list
        elseif s.d < list[k].d then
            list[k].d = s.d
        end
    end
end

-- Rule 6: an objective step with no map / spot ("as you go") borrows the map and spot of the nearest earlier step
-- in the same section that has one, else the next later one (the spot anchors NEAR and the AREA cap). Returns the
-- step (or a copy with map / x / y filled), or nil when it isn't an objective step or nothing has a place.
local function Placed(s) return type(s.map) == "number" and type(s.x) == "number" and type(s.y) == "number" end
function SP.Anchored(steps, i)
    local s = steps[i]
    if not s or s.type ~= "objective" then return nil end
    if Placed(s) then return s end
    local a
    for j = i - 1, 1, -1 do if Placed(steps[j]) then a = steps[j] break end end
    if not a then for j = i + 1, #steps do if Placed(steps[j]) then a = steps[j] break end end end
    if not a then return nil end
    local c = {}
    for k, v in pairs(s) do c[k] = v end
    c.map, c.x, c.y, c.anchoredBy = a.map, a.x, a.y, a.id
    return c
end

-- All targets of a pack's routes: { ["npc@map"] = { spots } }, plus a log.
function SP.Pack(pack, db, fits, idx, exploits, questMobs, qpts)
    local routes = Lib.Expand(pack)
    local targets, log, steps, srcOf = {}, {}, {}, {}
    questMobs = questMobs or {}
    for _, r in ipairs(routes) do
        for si in ipairs(r.steps) do
            local s = SP.Anchored(r.steps, si)
            if s and s.spots ~= false then
                local rec = { id = s.id, quest = s.quest, map = s.map, from = s.anchoredBy, keys = {}, why = {} }
                steps[#steps + 1] = rec
                local ids = {}
                if type(s.npc) == "number" then ids[#ids + 1] = s.npc end
                if type(s.targetNpc) == "number" and s.targetNpc ~= s.npc then ids[#ids + 1] = s.targetNpc end
                if #ids == 0 and type(s.quest) == "number" then
                    for _, id in ipairs(questMobs[s.quest] or {}) do ids[#ids + 1] = id end
                    if #ids == 0 then
                        log[#log + 1] = ("%s %s q%d: NOMOB"):format(pack.id, s.id, s.quest)
                        rec.why[#rec.why + 1] = ("q%d NOMOB"):format(s.quest)
                    end
                end
                for _, id in ipairs(ids) do
                    local spots, why, src = SP.ForStep(s, id, db, fits, idx, exploits, qpts)
                    local key = id .. "@" .. s.map
                    if spots and #spots > 0 then
                        if src == "questie" then srcOf[key] = src end
                        targets[key] = targets[key] or {}
                        Merge(targets[key], spots)
                    end
                    log[#log + 1] = ("%s %s %s: %s"):format(pack.id, s.id, key, why)
                    rec.keys[#rec.keys + 1] = key
                    rec.why[#rec.why + 1] = key .. " " .. tostring(why)
                end
            end
        end
    end
    local keep = {}
    for key, list in pairs(targets) do
        table.sort(list, function(a, b)
            if a.d ~= b.d then return a.d < b.d end
            if a[1] ~= b[1] then return a[1] < b[1] end
            return a[2] < b[2]
        end)
        while #list > SP.MAX do table.remove(list) end
        if #list >= SP.MIN then keep[key] = list else log[#log + 1] = key .. ": fewer than " .. SP.MIN .. " spots, left out" end
    end
    local fromQuestie = {}
    for key in pairs(keep) do if srcOf[key] == "questie" then fromQuestie[key] = true end end
    return keep, log, steps, fromQuestie
end

-- The missing-spots report part of one pack: a head line with the counts, then one
-- line per objective step that got no spots. Returns text, steps, covered.
function SP.Report(name, packId, targets, steps)
    local miss = {}
    for _, r in ipairs(steps) do
        local hit = false
        for _, k in ipairs(r.keys) do if targets[k] then hit = true end end
        if not hit then
            miss[#miss + 1] = ("  %s q%s map %s%s: %s"):format(r.id, tostring(r.quest), tostring(r.map),
                r.from and (" (no own map, from " .. r.from .. ")") or "", table.concat(r.why, "; "))
        end
    end
    local head = ("%s (%s): %d objective steps, %d with spots, %d missing"):format(name, packId, #steps,
        #steps - #miss, #miss)
    return head .. "\n" .. table.concat(miss, "\n") .. (#miss > 0 and "\n" or ""), #steps, #steps - #miss
end

-- The spots file text (deterministic: targets sorted by key, spots nearest first).
function SP.Text(packId, targets, fromQuestie)
    local keys, qkeys = {}, {}
    for k in pairs(targets) do
        keys[#keys + 1] = k
        if fromQuestie and fromQuestie[k] then qkeys[#qkeys + 1] = k end
    end
    table.sort(keys)
    table.sort(qkeys)
    local L = {
        "-- SPDX-License-Identifier: GPL-3.0-or-later",
        "-- Copyright (C) 2026 gettic",
        "-- Spawn spots of pack " .. packId .. " (packs-src\\FORMAT.md \"Spawn spots\"): { x %, y %, respawn s } per",
        "-- target (npc @ uiMapID), nearest to the step spot first. Generated from CMaNGOS classic-db spawn position and",
        "-- respawn time facts (GPL-3.0), camps grid-snapped by tools\\import\\spots.lua. Never edit by hand.",
        "-- Map fit: our packs' NPC spots; maps they can't calibrate use QuestieDB NPC positions (GPL-3.0, credited).",
        "-- Converted and changed by gettic.",
    }
    if #qkeys > 0 then
        L[#L + 1] = "-- Source questie (mobs / maps cmangos lacks): these targets are camps made from QuestieDB spawn positions (GPL-3.0,"
        L[#L + 1] = "-- credited), same grouping rules, respawn " .. SP.DEFAULT_RESP .. " s (QuestieDB has none): "
            .. table.concat(qkeys, ", ")
    end
    L[#L + 1] = "return {"
    L[#L + 1] = ("    pack = %q, formatVersion = 1, license = \"GPL-3.0-or-later\","):format(packId)
    L[#L + 1] = "    targets = {"
    for _, k in ipairs(keys) do
        local parts = {}
        for i, s in ipairs(targets[k]) do parts[i] = ("{ %.1f, %.1f, %d }"):format(s[1], s[2], s[3]) end
        L[#L + 1] = ("        [%q] = { %s },"):format(k, table.concat(parts, ", "))
    end
    L[#L + 1] = "    },"
    L[#L + 1] = "}"
    return table.concat(L, "\n") .. "\n"
end

-- The compiled addon file (Routes\Spots.lua) from every packs-src\spots\*.lua: one Register call per pack,
-- each target one string "x,y,r;..." (x / y in 0.1 %, r = respawn in 10 s). tours (optional, v0.3.1): the spot
-- rounds table of packs-src\spottours\tours.lua (tools\import\spottour.lua), one RegisterTours call at the end.
-- (login speed fix 2026-12-05) one packed text for ns.Spots.Later, unpacked on the first spot lookup (Engine\Spots.lua
-- SP.Unpack) into the same Register / RegisterTours calls, not at login (the Lua file of strings cost about 1.5 ms of
-- every login). One record a line, fields split by a tab:
--   P pack                    the targets of pack `pack` follow (one Register call per pack, in this order)
--   npc@map  x,y,r;...        a target (the line starts with its key)
--   T key  o  d  e            a spot round (RegisterTours, after every pack); empty d / e = not set
--   W npc#i  walk             a walk of the round above (its w table)
local function Field(v, what)
    if type(v) ~= "string" or v == "" or v:find("[\t\r\n]") then
        error("spots: can't pack " .. what .. " " .. tostring(v))
    end
    return v
end
function SP.Compile(files, tours)
    local L = {}
    table.sort(files)
    for _, f in ipairs(files) do
        local d = assert(Lib.LoadData(f))
        local keys = {}
        for k in pairs(d.targets or {}) do keys[#keys + 1] = k end
        table.sort(keys)
        L[#L + 1] = "P\t" .. Field(d.pack, "pack")
        for _, k in ipairs(keys) do
            local parts = {}
            for i, s in ipairs(d.targets[k]) do
                parts[i] = ("%d,%d,%d"):format(floor(s[1] * 10 + 0.5), floor(s[2] * 10 + 0.5), floor(s[3] / 10 + 0.5))
            end
            if not k:match("^%-?%d+@%d+$") then error("spots: can't pack target key " .. tostring(k)) end
            L[#L + 1] = k .. "\t" .. table.concat(parts, ";")
        end
    end
    if type(tours) == "table" and type(tours.tours) == "table" then
        local keys = {}
        for k in pairs(tours.tours) do keys[#keys + 1] = k end
        table.sort(keys)
        for _, k in ipairs(keys) do
            local t = tours.tours[k]
            L[#L + 1] = table.concat({ "T", Field(k, "tour key"), Field(t.o, "round"),
                t.d and Field(t.d, "left out") or "", t.e and Field(t.e, "entries") or "" }, "\t")
            local wk = {}
            for s in pairs(t.w or {}) do wk[#wk + 1] = s end
            table.sort(wk)
            for _, s in ipairs(wk) do L[#L + 1] = "W\t" .. Field(s, "walk key") .. "\t" .. Field(t.w[s], "walk") end
        end
    end
    local body = table.concat(L, "\n")
    local eq = ""
    while body:find("]" .. eq .. "]", 1, true) do eq = eq .. "=" end
    return table.concat({
        "-- SPDX-License-Identifier: GPL-3.0-or-later",
        "-- Copyright (C) 2026 gettic",
        "-- Generated by tools\\build.lua from packs-src\\spots\\*.lua (tools\\import\\spots.lua). Never edit by hand.",
        "-- Spawn spots per target (npc @ uiMapID): \"x,y,r;...\" with x / y in 0.1 % and r = respawn in 10 s, and the spawn",
        "-- spot rounds (packs-src\\spottours\\tours.lua; walks from Shortest Path Forever's walking grid, GPL-3.0-or-later).",
        "-- One packed text (format: tools\\import\\spots.lua SP.Compile), unpacked on the first spot lookup, not at login.",
        "local _, ns = ...",
        "if not (ns.Spots and ns.Spots.Later) then return end",
        "ns.Spots.Later([" .. eq .. "[",
        body,
        "]" .. eq .. "], \"Spots\")",
    }, "\n") .. "\n"
end

-- Checks a spots source table: shape, ranges, spot counts. Returns a list of problems.
function SP.Check(d, name)
    local errs = {}
    local function E(msg) errs[#errs + 1] = name .. ": " .. msg end
    if type(d) ~= "table" or type(d.pack) ~= "string" or type(d.targets) ~= "table" then E("not a spots table") return errs end
    for k, list in pairs(d.targets) do
        if type(k) ~= "string" or not k:match("^%-?%d+@%d+$") then E("bad target key " .. tostring(k)) end
        if type(list) ~= "table" or #list < SP.KEEP_MIN or #list > SP.MAX then E(tostring(k) .. ": spot count out of range")
        else
            for _, s in ipairs(list) do
                if type(s[1]) ~= "number" or type(s[2]) ~= "number" or s[1] < 0 or s[1] > 100 or s[2] < 0 or s[2] > 100 then
                    E(k .. ": spot outside 0-100")
                elseif type(s[3]) ~= "number" or s[3] < SP.MIN_RESP or s[3] > SP.MAX_RESP then
                    E(k .. ": respawn outside " .. SP.MIN_RESP .. "-" .. SP.MAX_RESP)
                end
            end
        end
    end
    return errs
end

-- Rule 7: fits from a LOCAL QuestieDB copy (tools\import\questie-spawns.lua reader; numbers only): every NPC with
-- exactly one Questie spawn and one cmangos spawn pairs up; seeded per map size (CM.Calibrate). nil when no copy.
function SP.QuestieFits(dir, db)
    if dir == "none" then return nil end
    dir = dir or SP.QUESTIEDB
    local QS = assert(loadfile(toolsDir .. "/import/questie-spawns.lua"))("--lib", toolsDir)
    local areaMaps = QS.AreaMaps(dir .. "/support/Forever/Zones/areaIdToUiMapId.lua")
    if not areaMaps then print("no QuestieDB at " .. dir .. ": only our own calibration") return nil end
    local all = setmetatable({}, { __index = function() return true end })
    QS.MAX_SPAWNS = math.huge   -- rule 8 needs every spawn of a mob (the 40 cap is for packcheck's NPC file)
    local spawns = QS.ReadToc(dir .. "/QuestieDB_Forever.toc", all, areaMaps)
    if not spawns then return nil end
    local q = {}
    for id, f in pairs(spawns) do
        local l = {}
        for k = 1, #f, 3 do l[#l + 1] = { f[k], f[k + 1], f[k + 2] } end
        q[id] = l
    end
    -- second value: every NPC's Questie spawns (rule 8, maps with no fit)
    return CM.Calibrate(q, db.creatures, sizes), q
end
SP.QUESTIEDB = "../.addons/QuestieDB"

function SP.Main(argv)
    local opts = { out = "packs-src/spots", files = {} }
    local i = 1
    while i <= #argv do
        local a = argv[i]
        if a == "--sql" or a == "--out" or a == "--questiedb" or a == "--report" then
            opts[a:sub(3)] = argv[i + 1]
            i = i + 2
        elseif a == "--check" then
            opts.check = true
            i = i + 1
        else
            opts.files[#opts.files + 1] = a
            i = i + 1
        end
    end
    if not opts.sql or #opts.files == 0 then
        print("usage: luajit tools/import/spots.lua --sql <ClassicDB.sql> [--out dir] [--questiedb dir|none]"
            .. " [--report file] [--check] pack ...")
        return false
    end
    local calibrate = {}
    for _, f in ipairs(Lib.ListDir("packs-src", "lua")) do calibrate[#calibrate + 1] = "packs-src/" .. f end
    local db = assert(CM.Read(opts.sql))
    local function Trim(fits, src)
        for m, f in pairs(fits) do
            local size = sizes[m]
            local yd = size and f.rms / 100 * math.max(size[1], size[2]) or math.huge
            if yd > SP.MAX_FIT then
                print(("map %d: %s fit %.1f yd (over %d), skipped"):format(m, src, yd, SP.MAX_FIT))
                fits[m] = nil
            end
        end
        return fits
    end
    local fits = Trim(CM.Calibrate(HP.Ours(calibrate), db.creatures), "own")
    -- rule 7: a map our packs can't calibrate (fewer than 5 NPCs in both sources) is calibrated from QuestieDB's
    -- single-spawn NPCs (GPL, credited; read locally, only the 4 fit numbers are used, no Questie point is copied)
    local qfits, qpts = SP.QuestieFits(opts.questiedb, db)
    if qfits then
        for m, f in pairs(Trim(qfits, "questie")) do
            if not fits[m] then
                fits[m] = f
                local size = sizes[m]
                print(("map %d: calibrated from QuestieDB, %d NPCs, %.1f yd%s"):format(m, f.n,
                    size and f.rms / 100 * math.max(size[1], size[2]) or -1, f.seeded and " (seeded)" or ""))
            end
        end
    end
    local list = CC.LoadAll("packs-src/connectors")
    local idx = #list > 0 and CC.Index(list) or nil
    local exploits = Lib.LoadData("packs-src/known-exploits.lua") or {}
    local questMobs = SP.QuestMobs()
    local ok = true
    local report = { "Objective steps without spawn spots, per pack (" .. os.date("%Y-%m-%d")
        .. ", tools\\import\\spots.lua + CMaNGOS classic-db; maps our packs can't calibrate use a QuestieDB fit).",
        "NOMOB = step names no mob and Data\\QuestMobs.lua has no entry (mostly Forever-only quests, ids 9xxxx).",
        "no spawn fit = no cmangos -> uiMap calibration within " .. SP.MAX_FIT .. " yd (e.g. Forever-only zones such as 2548).",
        "" }
    for _, f in ipairs(opts.files) do
        local pack = assert(Lib.LoadData(f))
        local targets, log, steps, fromQuestie = SP.Pack(pack, db, fits, idx, exploits, questMobs, qpts)
        for _, l in ipairs(log) do print(l) end
        local name = f:match("([^/\\]+)%.lua$") or f
        report[#report + 1] = SP.Report(name, pack.id, targets, steps)
        if next(targets) then
            local path = opts.out .. "/" .. pack.id .. ".lua"
            local text = SP.Text(pack.id, targets, fromQuestie)
            local old = Lib.ReadFile(path)
            if old == text then
                print("unchanged " .. path)
            elseif opts.check then
                print("DIFFERS " .. path)
                ok = false
            else
                local fh = io.open(path, "wb")
                if not fh then
                    os.execute('mkdir "' .. opts.out:gsub("/", "\\") .. '"')
                    fh = assert(io.open(path, "wb"))
                end
                fh:write(text)
                fh:close()
                print("wrote " .. path)
            end
        end
    end
    if opts.report then
        local fh = assert(io.open(opts.report, "wb"))
        fh:write(table.concat(report, "\n"))
        fh:close()
        print("report " .. opts.report)
    end
    return ok
end

if args[1] == "--lib" then return SP end
if not SP.Main(args) then os.exit(1) end
