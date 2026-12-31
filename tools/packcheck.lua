-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Pack checker (packs-src\FORMAT.md section 6). Uses the addon's own Packs\Format.lua and
-- Packs\Conditions.lua, so it reads packs exactly like the addon.
-- Run (from the repository folder):
--   luajit tools/packcheck.lua [--addon AllinOneGuide] [--exploits packs-src/known-exploits.lua]
--                              [--words <file with one never-use word per line>] [packs-src/x.lua ...]
--                              [--previous <folder with the last release's compiled Routes\*.lua>] [--verbose]
--                              [--spawns <local spawn file>]   (or the AOG_SPAWNS environment variable)
--   WARN lines are route lint (v0.2): they never fail the run. Prints every ERROR, one line per kind of warning
--   (count + first one), and last "packcheck: <P> packs, <S> steps, <E> errors, <W> warnings"; --verbose prints
--   every WARN and each pack's stats line (grind, zone changes, returns, backtracks, travel per map) instead.
--   NPC check (PC.NpcCheck): talk steps (PC.TALK) more than 50 yd from the NPC's nearest spawn on that map are
-- errors, more than 15 yd or no spawn data are warnings. Spawns: the local spawn data (local only; rerun
--   a local tool); map sizes: tools\data\mapsizes.lua (estimates).
--   Smart arrow step rules (tools\connectors.lua CC.StepCheck, with packs-src\connectors\): a `via` names real
--   connectors; a spot inside a connector room needs a room with an exit; a via detour > 1.5 x without why warns.
--   Hunt path rules (tools\pathcheck.lua): the `path` loops of kill / collect steps (count, range, distances,
--   rooms, known-exploit places); a loop over 600 yd warns.
--   no pack files given: every pack in packs-src\. Exit code 1 when there is an error.
-- As a library: local PC = assert(loadfile("tools/packcheck.lua"))("--lib", "<tools folder>")
local args = { ... }
local toolsDir = (args[1] == "--lib" and args[2]) or (arg and arg[0] and arg[0]:match("^(.*)[/\\][^/\\]+$")) or "tools"
local PC = {}

local function Here(rel) return toolsDir .. "/" .. rel end

local Lib
function PC.Lib()
    if not Lib then Lib = assert(loadfile(Here("packlib.lua")))() end
    return Lib
end

-- The hunt path checker (tools\pathcheck.lua).
local PHmod
function PC.PH()
    if not PHmod then PHmod = assert(loadfile(Here("pathcheck.lua")))("--lib", toolsDir) end
    return PHmod
end

local SOURCE_KEYS = { id = true, type = true, quest = true, npc = true, map = true, x = true, y = true, r = true,
    text = true, da = true, flags = true, cond = true, src = true }
local HEADER_NEEDS = { "id", "title", "faction", "levels", "formatVersion", "minFormat", "version", "license" }
local FACTIONS = { Alliance = true, Horde = true, Neutral = true }
-- step texts start with one of these verbs (others are counted in the report as "style")
local VERBS = {}
for w in ([[Accept Hand Turn Kill Loot Pick Collect Gather Go Follow Leave Cross Enter Reach Talk Speak Use Deliver
    Look Find Get Take Fly Ride Travel Run Walk Grind Buy Sell Learn Train Set Open Click Escort Defend Wait Equip
    Bind Fish Cook Mine Skin Craft Repair Swim Climb Jump Search Read Destroy Save Free Kneel Protect Return Head]]):gmatch("%a+") do
    VERBS[w] = true
end

local function Placeholders(s)
    local t, list = {}, {}
    for k in (s or ""):gmatch("{([%w_]+)}") do
        if not t[k] then t[k] = true list[#list + 1] = k end
    end
    -- beta.9 item pictures: {item:<id>} tokens count too (Danish must name the same items)
    for k in (s or ""):gmatch("{(item:%d+)}") do
        if not t[k] then t[k] = true list[#list + 1] = k end
    end
    table.sort(list)
    return table.concat(list, ",")
end

-- {item:<id>} tokens (packs-src\FORMAT.md "Item tokens"): problems, or nil. Every "{item" must be {item:<id>}, id > 0.
local function ItemTokenProblem(s)
    for tok in (s or ""):gmatch("{item[^}]*}?") do
        local id = tonumber(tok:match("^{item:(%d+)}$"))
        if not id or id <= 0 then return "bad item token " .. tok .. " (use {item:<id>})" end
    end
    return nil
end

-- The 90-character rule counts a token as the item's name (Data\Own.lua when found, else 12 characters).
local itemNames
local function TokenText(s)
    if not s:find("{item:", 1, true) then return s end
    if itemNames == nil then
        itemNames = false
        local f = loadfile("AllinOneGuide/Data/ItemNames.lua")
        if f then
            local fake = {}
            if pcall(f, "AllinOneGuide", fake) and type(fake.ItemNames) == "table" then itemNames = fake.ItemNames end
        end
    end
    return (s:gsub("{item:(%d+)}", function(id) return (itemNames and itemNames[tonumber(id)]) or ("x"):rep(12) end))
end

local function Decimals(n)
    local s = string.format("%.6f", n):gsub("0+$", "")
    local d = s:match("%.(%d*)$") or ""
    return #d
end

-- A long run of letters / digits / +/= with no spaces looks encoded (packs are plain text).
local function Encoded(s)
    return type(s) == "string" and (s:find("[%w%+/=_]" .. ("[%w%+/=_]"):rep(39)) ~= nil)
end

-- UTF-8 length (the addon's U.Utf8Len isn't loaded in the tools).
local function Utf8Len(s)
    local _, n = s:gsub("[^\128-\191]", "")
    return n
end

local function Dist(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end

-- A source via / walk list against its decoded row (points are written with 2 decimals)
local function SameVia(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    if #a ~= #b then return false end
    for i, p in ipairs(a) do
        local q = b[i]
        if type(p) ~= "table" then
            if tostring(p) ~= q then return false end
        elseif type(q) ~= "table" or tonumber(p.map) ~= q.map or math.abs(p.x - q.x) > 0.0051
            or math.abs(p.y - q.y) > 0.0051 or (p.hint and tostring(p.hint)) ~= q.hint
            or tonumber(p.floor) ~= q.floor then
            return false
        end
    end
    return true
end

-- Checks one loaded source pack. opts: { ns, exploits, words, name }
-- Returns errors (list of strings), report (table).
-- ------------------------------------------------------------------ v0.2.5 waits (FORMAT.md section 2)
-- `waits` = escort | timed | event | respawn; `waitMin` 1-60 (escort / event / respawn), `timeLimit` 1-180 (timed);
-- only on accept / objective steps. Returns a list of problems (errors).
PC.WAIT_MIN_MAX, PC.TIME_LIMIT_MAX = 60, 180
PC.WAIT_TYPES = { accept = true, objective = true }
function PC.WaitsProblems(s, Fm)
    local out = {}
    local w = s.waits
    if w == nil then
        if s.waitMin ~= nil or s.timeLimit ~= nil then out[#out + 1] = "waitMin / timeLimit without waits" end
        return out
    end
    if type(w) ~= "string" or not Fm.WAITS[w] then
        out[#out + 1] = "waits must be escort, timed, event or respawn"
        return out
    end
    if not PC.WAIT_TYPES[s.type] then out[#out + 1] = "waits only on accept or objective steps" end
    local function Whole(v, max) return type(v) == "number" and v >= 1 and v <= max and v == math.floor(v) end
    if w == "timed" then
        if s.timeLimit == nil then out[#out + 1] = "waits = timed needs timeLimit (the quest's timer in minutes)"
        elseif not Whole(s.timeLimit, PC.TIME_LIMIT_MAX) then out[#out + 1] = "timeLimit must be 1-" .. PC.TIME_LIMIT_MAX .. " minutes" end
        if s.waitMin ~= nil and not Whole(s.waitMin, PC.WAIT_MIN_MAX) then out[#out + 1] = "waitMin must be 1-" .. PC.WAIT_MIN_MAX .. " minutes" end
    else
        if s.waitMin == nil then out[#out + 1] = "waits = " .. w .. " needs waitMin (wait up to N minutes)"
        elseif not Whole(s.waitMin, PC.WAIT_MIN_MAX) then out[#out + 1] = "waitMin must be 1-" .. PC.WAIT_MIN_MAX .. " minutes" end
        if s.timeLimit ~= nil then out[#out + 1] = "timeLimit only with waits = timed" end
    end
    return out
end

-- Known timed / escort quests (tools\data\quest-waits.lua) and the must-do list (tools\data\must-do.lua).
local QuestWaits, MustDo
function PC.QuestWaits()
    if QuestWaits == nil then
        local f = loadfile(Here("data/quest-waits.lua"))
        QuestWaits = f and f() or false
    end
    return QuestWaits or {}
end
function PC.MustDo()
    if MustDo == nil then
        local f = loadfile(Here("data/must-do.lua"))
        MustDo = f and f() or false
    end
    return MustDo or {}
end

-- WARN lines for timed / escort quests in one route: a known one without the flag (or another kind), a hearth /
-- fly / ride leg while a timer runs, and the estimated minutes from accept to turn-in over the timer.
function PC.WaitsLint(r, known, W)
    local acc = {}
    for i, s in ipairs(r.steps) do
        local where = r.id .. " #" .. i .. " " .. tostring(s.id)
        if s.type == "accept" and s.quest then
            local k = known[s.quest]
            if k and s.waits == nil then
                W(where, ("quest %d is a known %s quest: add waits = \"%s\" (or leave the quest out)"):format(s.quest, k.kind, k.kind))
            elseif k and s.waits ~= k.kind then
                W(where, ("quest %d is known as %s, the step says %s"):format(s.quest, k.kind, tostring(s.waits)))
            elseif k and k.timeLimit and s.timeLimit and s.timeLimit ~= k.timeLimit then
                W(where, ("quest %d's timer is %d min, the step says %d"):format(s.quest, k.timeLimit, s.timeLimit))
            end
            if s.waits == "timed" and s.timeLimit then acc[s.quest] = { i = i, limit = s.timeLimit, est = 0 } end
        end
        for q, a in pairs(acc) do
            if i > a.i then
                if s.type == "hearth" or s.type == "fly" or s.type == "ride" then
                    W(where, ("a %s leg while timed quest %d runs (%d min)"):format(s.type, q, a.limit))
                end
                if type(s.estMin) == "number" then a.est = a.est + s.estMin end
                if s.type == "turnin" and s.quest == q then
                    if a.est > a.limit then
                        W(where, ("timed quest %d: about %d min from accept to turn-in, the timer is %d"):format(q, a.est, a.limit))
                    end
                    acc[q] = nil
                end
            end
        end
    end
end

-- Must-do quests (tools\data\must-do.lua) of this pack's faction whose level range overlaps the pack's levels and
-- that have no accept + turn-in in it (and no `mustDoSkip` entry). Returns a list of { quest, why }.
function PC.MustDoMissing(pack, routes, list)
    local lv = type(pack.levels) == "table" and pack.levels or {}
    local a, b = tonumber(lv[1]), tonumber(lv[2])
    local skip = type(pack.mustDoSkip) == "table" and pack.mustDoSkip or {}
    local has = {}
    for _, r in ipairs(routes) do
        for _, s in ipairs(r.steps) do
            if s.quest then
                has[s.quest] = has[s.quest] or {}
                has[s.quest][s.type] = true
            end
        end
    end
    local out = {}
    for _, m in ipairs(list or {}) do
        local fits = m.faction == nil or pack.faction == nil or pack.faction == "Neutral" or m.faction == pack.faction
        local ml = type(m.levels) == "table" and m.levels or {}
        local overlap = a and b and tonumber(ml[1]) and tonumber(ml[2]) and ml[1] <= b and ml[2] >= a
        if fits and overlap and not skip[m.quest] then
            local h = has[m.quest]
            if not (h and h.accept and h.turnin) then out[#out + 1] = m end
        end
    end
    return out
end

-- The `joins` header (FORMAT.md section 1): one { pack, step, route?, cond? } or a list of them. Returns a list.
function PC.JoinsList(j)
    if type(j) ~= "table" then return {} end
    if j.pack ~= nil or j.step ~= nil then return { j } end
    local out = {}
    for _, e in ipairs(j) do out[#out + 1] = e end
    return out
end

-- The chain check of the build, over every pack built together: entries = { { id, header, routes } }.
-- Errors: a `joins` target pack that isn't built, of another faction, a step that isn't in its route (or is
-- retired), a `cond` that doesn't parse; a must-do quest of a faction that no built pack of it has while its levels
-- overlap one of them. Returns errs, warns.
function PC.ChainCheck(entries, opts)
    opts = opts or {}
    local errs, warns = {}, {}
    local by = {}
    for _, e in ipairs(entries) do by[e.id] = e end
    local Cd = opts.Conditions or PC.Lib().AddonParts(opts.addon or "AllinOneGuide").Conditions
    for _, e in ipairs(entries) do
        local h = e.header
        for n, j in ipairs(PC.JoinsList(h.joins)) do
            local where = e.id .. " joins #" .. n
            local t = type(j.pack) == "string" and by[j.pack]
            if type(j.pack) ~= "string" or type(j.step) ~= "string" then
                errs[#errs + 1] = where .. ": needs pack and step"
            elseif not t then
                errs[#errs + 1] = where .. ": pack '" .. j.pack .. "' isn't built (add it to tools\\data\\pack-folders.lua)"
            else
                if t.header.faction ~= h.faction and t.header.faction ~= "Neutral" then
                    errs[#errs + 1] = where .. ": pack '" .. j.pack .. "' is " .. tostring(t.header.faction)
                end
                local route
                for _, r in ipairs(t.routes or {}) do
                    if (j.route == nil and route == nil) or r.id == j.route then route = r end
                end
                local found
                for _, s in ipairs(route and route.steps or {}) do if s.id == j.step then found = s end end
                for _, id in ipairs(t.header.retiredSteps or {}) do
                    if id == j.step then errs[#errs + 1] = where .. ": step '" .. j.step .. "' is retired" end
                end
                if not route then
                    errs[#errs + 1] = where .. ": no route '" .. tostring(j.route) .. "' in " .. j.pack
                elseif not found then
                    errs[#errs + 1] = where .. ": step '" .. j.step .. "' isn't in " .. j.pack .. "/" .. route.id
                end
                local a, b = type(t.header.levels) == "table" and t.header.levels[1], type(h.levels) == "table" and h.levels[2]
                if type(a) == "number" and type(b) == "number" and a > b + 2 then
                    warns[#warns + 1] = where .. (": %s starts at %d, %s ends at %d"):format(j.pack, a, e.id, b)
                end
            end
            if j.cond ~= nil and not (type(j.cond) == "string" and Cd.Parse(j.cond)) then
                errs[#errs + 1] = where .. ": cond doesn't parse"
            end
        end
    end
    -- must-do per faction
    for _, m in ipairs(opts.mustDo or PC.MustDo()) do
        local ml = type(m.levels) == "table" and m.levels or {}
        local relevant, has = false, false
        for _, e in ipairs(entries) do
            local h = e.header
            local fits = m.faction == nil or h.faction == m.faction or h.faction == "Neutral"
            local lv = type(h.levels) == "table" and h.levels or {}
            if fits and tonumber(lv[1]) and tonumber(lv[2]) and tonumber(ml[1]) and tonumber(ml[2])
                and ml[1] <= lv[2] and ml[2] >= lv[1] then
                relevant = true
            end
            if fits then
                -- any pack of the faction (also outside the range: a must-do may sit a stretch later) with an
                -- accept and a turn-in of it; a mustDoSkip never counts as having it
                local acc, ti = false, false
                for _, r in ipairs(e.routes or {}) do
                    for _, s in ipairs(r.steps) do
                        if s.quest == m.quest then
                            if s.type == "accept" then acc = true elseif s.type == "turnin" then ti = true end
                        end
                    end
                end
                if acc and ti then has = true end
            end
        end
        if relevant and not has then
            errs[#errs + 1] = ("must-do quest %s (%s): no %s pack has it"):format(tostring(m.quest), tostring(m.why or "?"),
                tostring(m.faction or "built"))
        end
    end
    return errs, warns
end

function PC.Check(pack, opts)
    local ns, L = opts.ns, PC.Lib()
    local Fm, Cd = ns.Format, ns.Conditions
    local errs = {}
    local report = { steps = 0, grind = 0, zoneChanges = 0, returns = 0, backtracks = 0, travel = {}, long = 0, style = 0 }
    local function Err(where, msg) errs[#errs + 1] = (opts.name or "?") .. ": " .. where .. ": " .. msg end

    -- header
    for _, k in ipairs(HEADER_NEEDS) do
        if pack[k] == nil then Err("header", "missing " .. k) end
    end
    if type(pack.id) == "string" and not pack.id:match("^[a-z0-9][a-z0-9%-]*$") then Err("header", "bad pack id") end
    if pack.faction and not FACTIONS[pack.faction] then Err("header", "faction must be Alliance, Horde or Neutral") end
    if pack.conditions and not Cd.Parse(pack.conditions) then Err("header", "conditions don't parse") end
    if type(pack.formatVersion) == "number" and type(pack.minFormat) == "number" and pack.minFormat > pack.formatVersion then
        Err("header", "minFormat newer than formatVersion")
    end
    for k, v in pairs(pack) do
        if Encoded(v) then Err("header", "encoded-looking string in " .. tostring(k)) end
    end

    local routes, expandErrs = L.Expand(pack)
    for _, e in ipairs(expandErrs) do Err("include", e) end

    local allIds = {}
    for _, r in ipairs(routes) do
        local seen = {}
        local lastMap, mapsLeft, lastPos = nil, {}, {}
        local history = {}
        for i, s in ipairs(r.steps) do
            report.steps = report.steps + 1
            local where = r.id .. " #" .. i .. " " .. tostring(s.id)
            -- id
            if type(s.id) ~= "string" or not s.id:match("^[a-z0-9][a-z0-9%.%-]*$") then
                Err(where, "bad id (a-z 0-9 . -)")
            elseif seen[s.id] then
                Err(where, "duplicate id (also step " .. seen[s.id] .. ")")
            else
                seen[s.id] = i
                allIds[s.id] = true
            end
            -- fields
            for k in pairs(s) do
                if not SOURCE_KEYS[k] and not Fm.EXTRA[k] then Err(where, "unknown field '" .. tostring(k) .. "'") end
            end
            if not Fm.TYPES[s.type] then Err(where, "unknown type '" .. tostring(s.type) .. "'") end
            if (s.type == "accept" or s.type == "turnin") and not s.quest then Err(where, "needs quest") end
            if s.type == "objective" and not s.quest and not s.item then Err(where, "needs quest or item") end
            -- capped item farm: an optional item objective without a
            -- quest keeps you killing on the route until a quest-starting drop is in your bags. It ends on loot,
            -- needs a why (what the item starts and its XP) and a cap of a few minutes (estMin, which marks the step as a farm), never a grind gap.
            if s.type == "objective" and not s.quest and s.item and s.estMin ~= nil then
                local opt = false
                for _, f in ipairs(s.flags or {}) do if f == "optional" then opt = true end end
                if not opt then Err(where, "item farm must be optional (skippable)") end
                if not s.why then Err(where, "item farm without why") end
                if type(s.estMin) ~= "number" or s.estMin > 5 then Err(where, "item farm needs a cap: estMin of 5 minutes or less") end
            end
            if s.type == "goto" and not (s.map and s.x and s.y) then Err(where, "needs map, x, y") end
            if s.type == "level" and not s.level then Err(where, "needs level") end
            -- format 2 types
            if s.type == "grind" and not s.level then Err(where, "needs level") end
            if s.type == "grind" and not s.why then Err(where, "grind step without why") end
            if s.type == "fly" and not (s.map and s.x and s.y) then Err(where, "needs map, x, y") end
            -- format 3 (B2): a ride names its leg (the build fills the dock spot from it)
            if s.type == "ride" and type(s.leg) ~= "string" then Err(where, "needs leg") end
            if s.type == "ride" and (tonumber(pack.formatVersion) or 1) < 3 then Err(where, "ride needs formatVersion = 3") end
            if s.minLevel ~= nil and (type(s.minLevel) ~= "number" or s.minLevel < 1) then Err(where, "bad minLevel") end
            -- v0.2.5 waits: escort / event / respawn need "wait up to" minutes, timed needs the quest's timer
            for _, e in ipairs(PC.WaitsProblems(s, Fm)) do Err(where, e) end
            if (s.x == nil) ~= (s.y == nil) then Err(where, "x and y go together") end
            if (s.x or s.y) and not s.map then Err(where, "coordinates need a map") end
            for _, c in ipairs({ "x", "y" }) do
                local v = s[c]
                if v ~= nil then
                    if type(v) ~= "number" or v < 0 or v > 100 then Err(where, c .. " outside 0-100")
                    elseif Decimals(v) > 2 then Err(where, c .. " has more than 2 decimals") end
                end
            end
            if s.r ~= nil and (type(s.r) ~= "number" or s.r < 0) then Err(where, "bad radius") end
            -- 3D viewer (v0.3): `model` is a creature display id only (NPC ids go in npc / targetNpc)
            if s.model ~= nil and (type(s.model) ~= "number" or s.model < 1 or s.model ~= math.floor(s.model)) then
                Err(where, "model must be a display id (a whole number above 0)")
            end
            -- target button only (2026-12-06): 1-8 creature ids, one button each
            if s.buttonNpc ~= nil then
                local okB = type(s.buttonNpc) == "table" and #s.buttonNpc >= 1 and #s.buttonNpc <= 8
                for _, v in ipairs(type(s.buttonNpc) == "table" and s.buttonNpc or {}) do
                    if type(v) ~= "number" or v < 1 or v ~= math.floor(v) then okB = false end
                end
                if not okB then Err(where, "buttonNpc must be a list of 1-8 creature ids") end
            end
            for k in pairs(s.flags or {}) do
                if type(k) ~= "number" then Err(where, "stray field '" .. tostring(k) .. "' inside flags") end
            end
            for _, f in ipairs(s.flags or {}) do
                if not Fm.FLAGS[f] then Err(where, "unknown flag '" .. tostring(f) .. "'") end
            end
            -- source tag
            if not s.src then Err(where, "missing src")
            elseif not Fm.SOURCES[s.src] then Err(where, "unknown src '" .. tostring(s.src) .. "'") end
            if s.src == "wiki" and not s.seen then Err(where, "wiki fact without seen") end
            if s.src == "wiki" and s.confirmed == nil then Err(where, "wiki fact without confirmed (false until checked)") end
            if s.seen and not tostring(s.seen):match("^%d%d%d%d%-%d%d$") then Err(where, "seen must be YYYY-MM") end
            -- conditions
            if s.cond then
                local ast, e = Cd.Parse(s.cond)
                if not ast then Err(where, "cond: " .. e)
                elseif #ast.info.unknown > 0 then Err(where, "cond: unknown word " .. ast.info.unknown[1])
                elseif next(Cd.Items(ast)) then
                    -- item=<id>[:<count>]: only on optional steps (shown while the item is in the bags)
                    local optional = false
                    for _, f in ipairs(s.flags or {}) do if f == "optional" then optional = true end end
                    if not optional then Err(where, "cond item= needs the optional flag") end
                    for id in pairs(Cd.Items(ast)) do
                        if id <= 0 then Err(where, "cond item= needs an item id above 0") end
                    end
                end
            end
            if s.override then
                local ast, e = Cd.Parse(s.override, true)
                if not ast then Err(where, "override: " .. e)
                elseif #ast.info.unknown > 0 then Err(where, "override: unknown word " .. ast.info.unknown[1]) end
            end
            -- texts
            for _, k in ipairs({ "text", "da", "why", "qname" }) do
                local v = s[k]
                if v ~= nil then
                    if type(v) ~= "string" then Err(where, k .. " must be text")
                    else
                        if v:find("[|\r\n]") then Err(where, "'|' or a line break in " .. k) end
                        local bad = ItemTokenProblem(v)
                        if bad then Err(where, bad .. " in " .. k) end
                        if Utf8Len(TokenText(v)) > 90 then report.long = report.long + 1 end
                    end
                end
            end
            -- text style: starts with a verb (verb + target + count + place); others are reported, not errors
            if type(s.text) == "string" then
                if not s.text:match("^%u") then
                    Err(where, "text must start with a capital letter (a verb)")
                elseif not VERBS[s.text:match("^(%a+)")] then
                    report.style = report.style + 1
                end
            end
            if s.text and s.da and Placeholders(s.text) ~= Placeholders(s.da) then
                Err(where, "da has other {placeholders} than text")
            end
            for k, v in pairs(s) do
                if Encoded(v) then Err(where, "encoded-looking string in " .. tostring(k)) end
            end
            -- words: exploits and never-use
            local lower = ((s.text or "") .. " " .. (s.da or "") .. " " .. (s.why or "")):lower()
            for _, x in ipairs(opts.exploits or {}) do
                for _, w in ipairs(x.words or {}) do
                    if lower:find(w) then Err(where, "known exploit '" .. x.id .. "'") end
                end
                for _, key in ipairs({ "quest", "npc", "item" }) do
                    for _, id in ipairs(x[key .. "s"] or {}) do
                        if s[key] == id then Err(where, "known exploit '" .. x.id .. "' (" .. key .. " " .. id .. ")") end
                    end
                end
            end
            for _, w in ipairs(opts.words or {}) do
                if lower:find(w, 1, true) then Err(where, "never-use word '" .. w .. "'") end
            end
            -- grind
            local grind = false
            for _, f in ipairs(s.flags or {}) do if f == "grind" then grind = true end end
            if grind then
                report.grind = report.grind + 1
                if not s.why then Err(where, "grind step without why") end
            end
            -- travel, zone returns, backtracking
            if s.map and s.x and s.y then
                if lastMap and s.map ~= lastMap then
                    report.zoneChanges = report.zoneChanges + 1
                    mapsLeft[lastMap] = true
                    if mapsLeft[s.map] then
                        report.returns = report.returns + 1
                        if not s.why then Err(where, "returns to map " .. s.map .. " without why") end
                    end
                end
                local prev = lastPos[s.map]
                if prev and s.map == lastMap then
                    report.travel[s.map] = (report.travel[s.map] or 0) + Dist(prev, s)
                end
                -- backtrack: back within 3 % of a spot from 3+ steps ago after being 15 % away from it
                for h = #history - 3, 1, -1 do
                    local old = history[h]
                    if old.map == s.map and Dist(old, s) < 3 then
                        local away = false
                        for m = h + 1, #history do
                            if history[m].map == s.map and Dist(old, history[m]) > 15 then away = true break end
                        end
                        if away then report.backtracks = report.backtracks + 1 end
                        break
                    end
                end
                history[#history + 1] = { map = s.map, x = s.x, y = s.y }
                lastPos[s.map], lastMap = s, s.map
            end
            -- the row must come back unchanged through the addon's decoder
            local ok, row = pcall(Fm.EncodeRow, s)
            if not ok then Err(where, "can't encode: " .. tostring(row))
            else
                local d = Fm.DecodeRow(row)
                if not d or d.id ~= s.id or d.type ~= s.type or d.quest ~= s.quest or d.text ~= s.text
                    or d.da ~= s.da or d.cond ~= s.cond or d.why ~= s.why
                    or (s.x and s.y and (not d.x or math.abs(d.x * 100 - s.x) > 1e-9)) then
                    Err(where, "row doesn't decode back to the same step")
                elseif not SameVia(s.via, d.via) then
                    Err(where, "via doesn't decode back to the same points")
                end
            end
        end
        -- travel side goals (onWay rows): the quest must be accepted earlier in the route (quest drops only
        -- fall for players on the quest), and the step it rides on must not be a fly / hearth step
        local acceptedAt = {}
        for i, s in ipairs(r.steps) do
            if s.type == "accept" and s.quest and not acceptedAt[s.quest] then acceptedAt[s.quest] = i end
        end
        for i, s in ipairs(r.steps) do
            if s.onWay ~= nil then
                local where = r.id .. " #" .. i .. " " .. tostring(s.id)
                if type(s.onWay) ~= "string" or not seen[s.onWay] then
                    Err(where, "onWay '" .. tostring(s.onWay) .. "' is not a step")
                elseif L.ONWAY_NO[r.steps[seen[s.onWay]].type] then
                    Err(where, "onWay on a " .. r.steps[seen[s.onWay]].type .. " step")
                end
                if s.quest and not (acceptedAt[s.quest] and acceptedAt[s.quest] < i) then
                    Err(where, "onWay goal for quest " .. s.quest .. " with no accept step before it")
                end
                if not s.whileUntil then Err(where, "onWay goal without whileUntil") end
            end
        end
        -- targets of whileUntil / leadsTo: a later step in the same route
        for i, s in ipairs(r.steps) do
            for _, k in ipairs({ "whileUntil", "leadsTo" }) do
                local t = s[k]
                if t ~= nil and not (seen[t] and seen[t] > i) then
                    Err(r.id .. " #" .. i .. " " .. tostring(s.id), k .. " '" .. tostring(t) .. "' is not a later step")
                end
            end
        end
    end
    -- renames and retired ids
    for old, new in pairs(pack.renamedSteps or {}) do
        if allIds[old] then Err("renamedSteps", "'" .. old .. "' still exists") end
        if not allIds[new] then Err("renamedSteps", "target '" .. tostring(new) .. "' doesn't exist") end
    end
    for _, id in ipairs(pack.retiredSteps or {}) do
        if allIds[id] then Err("retiredSteps", "retired id '" .. id .. "' is used again") end
    end
    -- smart arrow (opts.connectors = PC.Connectors() index): `via` names real connectors, a spot inside a room
    -- has a way in, a via detour over 1.5 x without why is a warning (report.connectors)
    report.connectors = {}
    if opts.connectors then
        local cerr, cwarn = PC.CC().StepCheck(routes, opts.connectors)
        for _, e in ipairs(cerr) do errs[#errs + 1] = (opts.name or "?") .. ": " .. e end
        report.connectors = cwarn
    end
    -- hunt paths (tools\pathcheck.lua): the `path` loops of kill / collect steps (errors), long loops (report.paths)
    local perr, pwarn = PC.PH().Check(routes, { connectors = opts.connectors, CC = opts.connectors and PC.CC() or nil,
        exploits = opts.exploits })
    for _, e in ipairs(perr) do errs[#errs + 1] = (opts.name or "?") .. ": " .. e end
    report.paths = pwarn
    -- B3 / B2: a `ride` step names a known leg, stands at its dock, and fits the pack's side
    if opts.travel ~= false then
        for _, e in ipairs(PC.RideCheck(routes, opts.travel or PC.Travel(), pack.faction, opts.mapSizes)) do
            errs[#errs + 1] = (opts.name or "?") .. ": " .. e
        end
    end
    -- v0.3.1 P3: `lands` (where a teleport step takes you)
    for _, r in ipairs(routes) do PC.LandsCheck(r, Err) end
    report.lint = PC.Lint(pack, routes, opts)
    -- NPC points against the NPC's real spawns (far off = error, a bit off or no data = warning)
    report.npc = {}
    if opts.spawns ~= false then
        local nerr, nwarn = PC.NpcCheck(routes, opts)
        for _, e in ipairs(nerr) do errs[#errs + 1] = (opts.name or "?") .. ": " .. e end
        report.npc = nwarn
    end
    return errs, report, routes
end

-- ------------------------------------------------------------------ travel table (B3) and the `ride` step (B2)
-- packs-src\travel\travel.lua (made by tools\import\travel.lua); false when it is missing (rules skipped).
local TravelData
PC.TRAVEL_FILE = "packs-src/travel/travel.lua"
function PC.Travel()
    if TravelData == nil then
        TravelData = PC.Lib().LoadData(PC.TRAVEL_FILE) or false
    end
    return TravelData
end
-- Errors for `ride` steps: `leg` must be a leg of the travel table, the step's map / x / y within the leg's dock
-- radius (when the step has a spot), and the leg's faction "both" or the pack's.
function PC.RideCheck(routes, travel, faction, sizes)
    local errs = {}
    if not travel then return errs end
    sizes = sizes or PC.MapSizes()
    local legs = {}
    for _, l in ipairs(travel.legs or {}) do legs[l.id] = l end
    for _, r in ipairs(routes) do
        for i, s in ipairs(r.steps) do
            if s.type == "ride" then
                local where = r.id .. " #" .. i .. " " .. tostring(s.id) .. ": "
                local l = s.leg and legs[s.leg]
                -- B2: a ride is one fixed leg in the route's order, never one of an any-order group
                if s.anyOrder then errs[#errs + 1] = where .. "ride: not inside an anyOrder group" end
                if not l then
                    errs[#errs + 1] = where .. "ride: leg '" .. tostring(s.leg) .. "' is not in packs-src\\travel\\travel.lua"
                else
                    if l.faction ~= "both" and faction ~= "Neutral" and l.faction ~= faction then
                        errs[#errs + 1] = where .. "ride: leg " .. l.id .. " is " .. l.faction .. " only"
                    end
                    if s.map and s.x and s.y then
                        local d, size = l.dock, sizes[s.map]
                        if s.map ~= d[1] then
                            errs[#errs + 1] = where .. ("ride: the step is on map %d, the dock of %s on %d"):format(s.map, l.id, d[1])
                        elseif size then
                            local dx, dy = (s.x - d[2]) * size[1] / 100, (s.y - d[3]) * size[2] / 100
                            local yd = math.sqrt(dx * dx + dy * dy)
                            if yd > (d[4] or 25) then
                                errs[#errs + 1] = where .. ("ride: %d yd from the dock of %s (at most %d)"):format(math.floor(yd), l.id, d[4] or 25)
                            end
                        end
                    end
                end
            end
        end
    end
    return errs
end

-- B2 migration help (WARN): a note / goto whose text says boat / zeppelin / tram / ferry is a leg the `ride` step
-- does better (arrow to the dock, wait line, ticks on arrival).
PC.RIDE_WORDS = { "boat", "zeppelin", "tram", "ferry" }
function PC.RideLint(r, W)
    for i, s in ipairs(r.steps) do
        if (s.type == "note" or s.type == "goto") and type(s.text) == "string" then
            local t = s.text:lower()
            for _, w in ipairs(PC.RIDE_WORDS) do
                if t:find("take the [%a' ]-" .. w .. "%f[%A]") then
                    W(r.id .. " #" .. i .. " " .. tostring(s.id), ("a %s leg as a %s step: use type = \"ride\", leg = \"<from>><to>\"")
                        :format(w, s.type))
                    break
                end
            end
        end
    end
end

-- v0.3.1 P3 migration help (WARN): a note / goto that says "fly from / to" or "hearth to / back" is a leg the `fly`
-- / `hearth` step does better (landing spot, the arrow's travel pick knows it is the route's own travel).
PC.TRAVEL_NOTES = {
    { pat = "^fly from ", what = "a flight", use = "type = \"fly\", node = <taxi node>" },
    { pat = "^fly to ", what = "a flight", use = "type = \"fly\", node = <taxi node>" },
    { pat = "^use your hearthstone", what = "a hearth", use = "type = \"hearth\" with the landing spot" },
    { pat = "^hearth ", what = "a hearth", use = "type = \"hearth\" with the landing spot" },
}
function PC.TravelNoteLint(r, W)
    for i, s in ipairs(r.steps) do
        if (s.type == "note" or s.type == "goto") and type(s.text) == "string" then
            local t = s.text:lower()
            for _, n in ipairs(PC.TRAVEL_NOTES) do
                if t:find(n.pat) then
                    W(r.id .. " #" .. i .. " " .. tostring(s.id), ("%s as a %s step: use %s"):format(n.what, s.type, n.use))
                    break
                end
            end
        end
    end
end
-- `lands` (v0.3.1 P3): "map/x/y" in percent
function PC.LandsCheck(r, Err)
    for i, s in ipairs(r.steps) do
        if s.lands ~= nil then
            local m, x, y = tostring(s.lands):match("^(%d+)/([%d%.]+)/([%d%.]+)$")
            x, y = tonumber(x), tonumber(y)
            if not m or not (x and y and x >= 0 and x <= 100 and y >= 0 and y <= 100) then
                Err(r.id .. " #" .. i .. " " .. tostring(s.id), "lands must be \"map/x/y\" (x / y in percent)")
            elseif s.map or s.x or s.y then
                Err(r.id .. " #" .. i .. " " .. tostring(s.id), "a step with lands has no spot of its own")
            end
        end
    end
end

-- v0.3.1 P3 (WARN, for the route-writer): legs the route walks where the arrow's travel pick (tools\travellib.lua,
-- tools\lib\TravelPick.lua) finds a known flight / hearth / boat / class teleport clearly faster, or no
-- walking way at all. Only the pack's own flight paths count (getfp / fly steps, knownNodes); nil = skipped quietly
-- (no tools\data\zoneregions.lua or no Data\Own.lua).
local TLmod
function PC.TL()
    if TLmod == nil then
        local ok, t = pcall(function() return assert(loadfile(Here("travellib.lua")))(toolsDir) end)
        TLmod = ok and t and t.ok and t or false
    end
    return TLmod or nil
end
PC.TRAVEL_WARN_S = 120   -- only legs where the pick saves at least this much (smaller ones are the arrow's job)
function PC.TravelLint(pack, routes, W)
    local TL = PC.TL()
    if not TL or (pack.faction ~= "Alliance" and pack.faction ~= "Horde") then return end
    local walks = (PC.Lib().LoadWalks(pack.id) or {}).steps or {}
    for _, r in ipairs(routes) do
        local st = TL.NewState(pack.faction, pack.knownNodes)
        st.levels = type(pack.levels) == "table" and pack.levels or nil
        for _, leg in ipairs(TL.Route(r.steps, true, st, walks)) do
            local b = leg.best
            local where = r.id .. " #" .. leg.i .. " " .. tostring(leg.id)
            if b and leg.walkS == math.huge then
                W(where, ("no walking way from %s: the arrow picks %s; a fly / ride step (or `lands`) makes it the route's own")
                    :format(tostring(leg.from), b.kind))
            elseif b and b.save >= PC.TRAVEL_WARN_S then
                W(where, ("walks ~%d min from %s; %s saves ~%d min (travel pick)"):format(math.floor(leg.walkS / 60 + 0.5),
                    tostring(leg.from), b.kind == "fly" and ("a flight " .. b.node .. ">" .. b.to) or b.kind,
                    math.floor(b.save / 60 + 0.5)))
            end
        end
    end
end

-- v0.3.1 class flights (WARN): a `fly` step whose landing node can't be reached over the flight paths the route has
-- learnt by then (pack.knownNodes + getfp / fly steps, every hop known, as the taxi needs), from the known flight
-- masters nearest to where the player is (the last spot before it, a `lands` teleport). A step that is a class gossip
-- flight (a VIA_KIND_GOSSIP via, or its text says "druid flight" / names the NPC) is not a taxi flight: skipped.
PC.GOSSIP_WORDS = { "druid flight", "silva fil'naveth", "bunthen plainswind" }
PC.FLY_START_F, PC.FLY_START_YARDS = 1.5, 500   -- start flight masters: up to 1.5 x the nearest's yards, or +500 yd
local function IsGossipStep(s)
    local via = s.via
    if type(via) == "table" then
        for _, v in ipairs(via) do
            local h = type(v) == "table" and v.hint or v
            if type(h) == "string" and h:find("VIA_KIND_GOSSIP", 1, true) then return true end
        end
    elseif type(via) == "string" and via:find("VIA_KIND_GOSSIP", 1, true) then
        return true
    end
    local t = type(s.text) == "string" and s.text:lower() or ""
    for _, w in ipairs(PC.GOSSIP_WORDS) do if t:find(w, 1, true) then return true end end
    return false
end
function PC.FlyReach(pack, routes, W)
    local TL = PC.TL()
    if not TL or (pack.faction ~= "Alliance" and pack.faction ~= "Horde") then return 0 end
    local TP, T = TL.TP, TL.ns.Travel
    local side = pack.faction == "Alliance" and "A" or "H"
    local count = 0
    local function NodePt(id)
        local f = T.FP[id]
        return f and TP.Fill({ map = f[1], x = f[2] / 100, y = f[3] / 100 }) or nil
    end
    -- the step's node: its own, else (as the build fills it, tools\import\travel.lua FillNodes) the flight master
    -- it names, the nearest one of its side within 80 yd, or a fly step's only one of its side on that map
    local function NodeOf(s)
        if s.node then return s.node end
        local best, bd, only, onMap = nil, 80, nil, 0
        local p = s.map and s.x and s.y and TP.Fill({ map = s.map, x = s.x / 100, y = s.y / 100 })
        for id, f in pairs(T.FP) do
            if f[4] == side or f[4] == "N" then
                if s.type == "getfp" and s.npc and f[5] == s.npc then return id end
                if f[1] == s.map then onMap, only = onMap + 1, id end
                local d = p and TP.Yards(p, NodePt(id)) or math.huge
                if d < bd then best, bd = id, d end
            end
        end
        if not best and s.type == "fly" and onMap == 1 then best = only end
        return best
    end
    for _, r in ipairs(routes) do
        local known = {}
        for _, n in ipairs(pack.knownNodes or {}) do known[n] = true end
        local last
        for i, s in ipairs(r.steps) do
            local node = (s.type == "fly" or s.type == "getfp") and NodeOf(s) or nil
            -- (a landing node the pack never learns is skipped: packs don't carry the chain's nodes yet)
            if s.type == "fly" and node and known[node] and last and not IsGossipStep(s) then
                local from = TP.Fill({ map = last[1], x = last[2] / 100, y = last[3] / 100 })
                -- the NEAR known flight masters on the player's land
                local starts = {}
                for id in pairs(known) do
                    local f = T.FP[id]
                    local p = f and (f[4] == side or f[4] == "N") and NodePt(id)
                    local y = p and TP.Yards(from, p) or math.huge
                    if y < math.huge then starts[#starts + 1] = { id = id, y = y } end
                end
                table.sort(starts, function(a, b) if a.y ~= b.y then return a.y < b.y end return a.id < b.id end)
                -- the flight masters the player would walk to: the nearest, and others not much farther
                local reach = starts[1] and math.max(starts[1].y * PC.FLY_START_F, starts[1].y + PC.FLY_START_YARDS) or 0
                for k = #starts, 1, -1 do
                    if k > TP.NEAR or starts[k].y > reach then table.remove(starts, k) end
                end
                local seen, queue, ok = {}, {}, false
                for _, st in ipairs(starts) do
                    if st.id == node then ok = true end
                    seen[st.id] = true
                    queue[#queue + 1] = st.id
                end
                local qi = 1
                while not ok and qi <= #queue do
                    local u = queue[qi]
                    qi = qi + 1
                    for v in pairs(T.Flight[u] or {}) do
                        if known[v] and not seen[v] then
                            if v == node then ok = true break end
                            seen[v] = true
                            queue[#queue + 1] = v
                        end
                    end
                end
                if not ok then
                    count = count + 1
                    local near = {}
                    for _, st in ipairs(starts) do near[#near + 1] = tostring(st.id) end
                    W(r.id .. " #" .. i .. " " .. tostring(s.id), ("fly to node %d can't be reached over the flight paths known here "
                        .. "(nearest known: %s): add the missing getfp, or use the class flight (VIA_KIND_GOSSIP)")
                          :format(node, #near > 0 and table.concat(near, ", ") or "none on this land"))
                end
            end
            if node then known[node] = true end
            if s.lands then
                local m, x, y = tostring(s.lands):match("^(%d+)/([%d%.]+)/([%d%.]+)$")
                if m then last = { tonumber(m), tonumber(x), tonumber(y) } end
            elseif s.map and s.x and s.y then
                last = { s.map, s.x, s.y }
            end
        end
    end
    return count
end

-- ------------------------------------------------------------------ NPC distance check
-- Steps where the player talks to an NPC standing at the step's point (format 1 + 2 types).
PC.TALK = { accept = true, turnin = true, train = true, learn = true, sethearth = true, getfp = true }
PC.NPC_WARN, PC.NPC_FAIL = 15, 50   -- yards

local Spawns, MapSizes
-- The spawn data made by tools\import\questie-spawns.lua: a local copy only (never published), named by
-- `--spawns <file>` or the AOG_SPAWNS environment variable (PC.SpawnFile; a path relative to the project root, or a
-- full path), else tools\data\npc-spawns.lua; false when neither is there (then the check is skipped quietly).
PC.SPAWN_FILES = { "data/npc-spawns.lua" }
PC.SpawnFile = os.getenv("AOG_SPAWNS")
function PC.Spawns()
    if Spawns == nil then
        local chunk = PC.SpawnFile and PC.SpawnFile ~= "" and loadfile(PC.SpawnFile) or nil
        for _, rel in ipairs(PC.SPAWN_FILES) do
            if chunk then break end
            chunk = loadfile(Here(rel))
        end
        Spawns = false
        if chunk then
            setfenv(chunk, {})
            local ok, t = pcall(chunk)
            if ok and type(t) == "table" then Spawns = t end
        end
    end
    return Spawns
end
-- tools\data\mapsizes.lua: Classic map sizes in yards (estimates).
function PC.MapSizes()
    if not MapSizes then MapSizes = assert(loadfile(Here("data/mapsizes.lua")))() end
    return MapSizes
end

-- opts.spawns = a spawns table ({ questie = { [npc] = { map, x, y, ... } }, missing = { ids } }) or nil for the
-- default file; opts.mapSizes likewise. Returns errors, warnings (lists of "route #i id: message").
function PC.NpcCheck(routes, opts)
    opts = opts or {}
    local data = opts.spawns
    if data == nil then data = PC.Spawns() end
    local sizes = opts.mapSizes or PC.MapSizes()
    local errs, warns = {}, {}
    if not data then return errs, warns end   -- no local spawn data (CI, another PC): skipped quietly
    local missing = {}
    for _, id in ipairs(data.missing or {}) do missing[id] = true end
    -- every source table in the file (questie, own, ...) counts
    local function Points(npc)
        local all
        for k, src in pairs(data) do
            if k ~= "missing" and type(src) == "table" and type(src[npc]) == "table" then
                all = all or {}
                local f = src[npc]
                for i = 1, #f - 2, 3 do all[#all + 1] = { f[i], f[i + 1], f[i + 2] } end
            end
        end
        return all
    end
    for _, r in ipairs(routes) do
        for i, s in ipairs(r.steps) do
            if PC.TALK[s.type] and type(s.npc) == "number" and s.map and s.x and s.y then
                local where = r.id .. " #" .. i .. " " .. tostring(s.id)
                local pts = Points(s.npc)
                local size = sizes[s.map]
                if not pts then
                    warns[#warns + 1] = where .. (": npc %d has no spawn data%s"):format(s.npc,
                        missing[s.npc] and " (none in Questie)" or " (not in npc-spawns.lua: rerun the import)")
                elseif not size then
                    warns[#warns + 1] = where .. (": map %d has no size in mapsizes.lua; npc %d not checked"):format(s.map, s.npc)
                else
                    local best, bx, by
                    local other = {}
                    for _, p in ipairs(pts) do
                        if p[1] == s.map then
                            local d = math.sqrt(((s.x - p[2]) / 100 * size[1]) ^ 2 + ((s.y - p[3]) / 100 * size[2]) ^ 2)
                            if not best or d < best then best, bx, by = d, p[2], p[3] end
                        else
                            other[p[1]] = true
                        end
                    end
                    if not best then
                        local ml = {}
                        for m in pairs(other) do ml[#ml + 1] = m end
                        table.sort(ml)
                        warns[#warns + 1] = where .. (": npc %d has no spawn on map %d (spawns on map %s)")
                            :format(s.npc, s.map, table.concat(ml, ", "))
                    elseif best > PC.NPC_FAIL then
                        errs[#errs + 1] = where .. (": npc %d is %.0f yd from its nearest spawn %.2f,%.2f (over %d yd; map size estimated)")
                            :format(s.npc, best, bx, by, PC.NPC_FAIL)
                    elseif best > PC.NPC_WARN then
                        warns[#warns + 1] = where .. (": npc %d is %.0f yd from its nearest spawn %.2f,%.2f (over %d yd; map size estimated)")
                            :format(s.npc, best, bx, by, PC.NPC_WARN)
                    end
                end
            end
        end
    end
    return errs, warns
end

-- ------------------------------------------------------------------ route lint (v0.2, warnings only)
local Facts, Maps
function PC.Facts()
    if not Facts then Facts = (loadfile(Here("data/forever-facts.lua")) or function() return {} end)() end
    return Facts
end
function PC.Maps()
    if not Maps then Maps = assert(loadfile(Here("data/maps.lua")))() end
    return Maps
end

local function HasFlag(s, f)
    for _, x in ipairs(s.flags or {}) do if x == f then return true end end
    return false
end

-- Things a route shouldn't do but that aren't always wrong. opts.previous = { [id] = true } of the step ids
-- in the last release (for "an id went away without retiredSteps / renamedSteps"); opts.extraMaps = more
-- known map ids (tests). Returns a list of "route #i id: message".
-- Travel side goals (onWay rows), WARN only: more than 3 on one step (the window shows 3 + "more"); an
-- explicit whileUntil on an objective step of the same quest that doesn't cover the goal's objectives (then it is
-- due there instead of handed over); a quest already riding along as another background goal at that point
-- (double lines); a side goal with its own spot (side goals have no arrow: put the spot on a real step).
PC.ONWAY_MAX = 3
local function OnWayLint(r, W)
    local per, idx = {}, {}
    for i, s in ipairs(r.steps) do idx[s.id or ""] = i end
    for i, s in ipairs(r.steps) do
        if s.onWay then
            local where = r.id .. " #" .. i .. " " .. tostring(s.id)
            per[s.onWay] = (per[s.onWay] or 0) + 1
            if per[s.onWay] == PC.ONWAY_MAX + 1 then
                W(where, "more than " .. PC.ONWAY_MAX .. " onWay goals on '" .. s.onWay .. "' (the window shows " .. PC.ONWAY_MAX .. ")")
            end
            local t = s.whileUntil and idx[s.whileUntil] and r.steps[idx[s.whileUntil]]
            if t and t.type == "objective" and t.quest == s.quest and not PC.Lib().Covers(t, s) then
                W(where, "whileUntil '" .. t.id .. "' doesn't cover these objectives: due there, not handed over")
            end
            if s.map or s.x or s.y then W(where, "an onWay goal has no arrow: put its spot on a real step") end
            for j = 1, i - 1 do
                local b = r.steps[j]
                if b.whileUntil and b.quest == s.quest and not b.onWay and idx[b.whileUntil] and idx[b.whileUntil] > i then
                    W(where, "quest " .. tostring(s.quest) .. " already rides along as '" .. b.id .. "' (double lines)")
                    break
                end
            end
        end
    end
end

-- Basics P1 (WARN, for the route-writer): a kill step (objective / grind / kill) whose enemy is elite, rare elite or
-- a boss in Data\Own.lua (tools\mob_levels.lua), or whose quest has a suggested group size there, but whose row
-- has no `elite` / `group` flag. The window works it out anyway; the flag makes the Hardcore filter see it too. The
-- enemies are the window's (UI.StepMobs): the step's npc, its targetNpc, else the quest's Data\Own.lua list.
local MobData
function PC.MobData(addon)
    if MobData == nil then
        local t = {}
        for _, f in ipairs({ "MobLevels", "QuestMobs" }) do
            local fn = loadfile((addon or "AllinOneGuide") .. "/Data/" .. f .. ".lua")
            if fn then pcall(fn, "x", t) end
        end
        MobData = t.MobLevels and t or false
    end
    return MobData or nil
end

local function EliteLint(r, W, data)
    for i, s in ipairs(r.steps) do
        if s.type == "objective" or s.type == "grind" or s.type == "kill" then
            local mobs = {}
            local function Add(v) if type(v) == "number" then mobs[#mobs + 1] = v end end
            Add(s.npc)
            if type(s.targetNpc) == "table" then for _, v in ipairs(s.targetNpc) do Add(v) end else Add(s.targetNpc) end
            if #mobs == 0 and s.quest and type((data.QuestMobs or {})[s.quest]) == "table" then
                for _, v in ipairs(data.QuestMobs[s.quest]) do Add(v) end
            end
            local where = r.id .. " #" .. i .. " " .. tostring(s.id)
            if not HasFlag(s, "elite") then
                for _, id in ipairs(mobs) do
                    local ml = data.MobLevels[id]
                    local rank = type(ml) == "table" and ml[3] or 0
                    if rank == 1 or rank == 2 or rank == 3 then
                        W(where, ("kill step's enemy %d is %s in the mob data but the row has no elite flag")
                            :format(id, rank == 1 and "elite" or rank == 2 and "rare elite" or "a boss"))
                        break
                    end
                end
            end
            local n = s.quest and (data.QuestGroup or {})[s.quest]
            if n and n >= 2 and not HasFlag(s, "group") then
                W(where, ("quest %d suggests %d players in the quest data but the row has no group flag"):format(s.quest, n))
            end
        end
    end
end

function PC.Lint(pack, routes, opts)
    opts = opts or {}
    local mobData = opts.mobData == nil and PC.MobData(opts.addon) or opts.mobData or nil
    local F, maps = PC.Facts(), PC.Maps()
    local out = {}
    local function W(where, msg) out[#out + 1] = where .. ": " .. msg end
    local logMax = F.logMax.value
    local jump = F.levelJumpWarn.value
    local repeats = F.dungeonRepeatsWarn.value
    local lv = pack.levels
    local startLevel = tonumber(type(lv) == "table" and lv[1] or type(lv) == "string" and lv:match("^(%d+)") or nil) or 1
    local known = {}
    for _, n in ipairs(pack.knownNodes or {}) do known[n] = true end
    local allIds = {}
    local knownWaits = opts.questWaits or PC.QuestWaits()
    for _, m in ipairs(PC.MustDoMissing(pack, routes, opts.mustDo or PC.MustDo())) do
        W("must-do", ("quest %s (%s) is on the must-do list for levels %s-%s: add it, or mustDoSkip = { [%s] = \"why\" }")
            :format(tostring(m.quest), tostring(m.why or "?"), tostring(m.levels[1]), tostring(m.levels[2]), tostring(m.quest)))
    end
    for _, r in ipairs(routes) do
        OnWayLint(r, W)
        PC.WaitsLint(r, knownWaits, W)
        PC.RideLint(r, W)
        PC.TravelNoteLint(r, W)
        if mobData then EliteLint(r, W, mobData) end
        local accepted, inLog, logN = {}, {}, 0
        local level, bound = startLevel, pack.startInn ~= nil
        local nodes = {}
        for k in pairs(known) do nodes[k] = true end
        local visits = {}
        local lastDungeon
        local xpLevel, xpHave = startLevel, 0
        local turnins = 0
        for i, s in ipairs(r.steps) do
            allIds[s.id or ""] = true
            local where = r.id .. " #" .. i .. " " .. tostring(s.id)
            local q = s.quest
            if s.type == "accept" and q then
                accepted[q] = true
                if not inLog[q] then
                    inLog[q] = true
                    logN = logN + 1
                    if logN > logMax - 2 then W(where, ("quest log at %d of %d (keep 2 free)"):format(logN, logMax)) end
                end
                if s.xp == 0 and not s.why then W(where, "a quest with no XP needs a why") end
            elseif s.type == "turnin" and q then
                if not accepted[q] and not s.from and not s.why then W(where, "turn-in before its accept (add the accept, or from= / why)") end
                if inLog[q] then inLog[q], logN = nil, logN - 1 end
                turnins = turnins + 1
                -- the XP model: quest XP (where known) moves the modelled level on
                if type(s.xp) == "number" then
                    xpHave = xpHave + s.xp
                    while F.xpToNext.value[xpLevel] and xpHave >= F.xpToNext.value[xpLevel] do
                        xpHave = xpHave - F.xpToNext.value[xpLevel]
                        xpLevel = xpLevel + 1
                    end
                end
            end
            -- level steps: no jump of more than `jump` levels at once
            local need = (s.type == "level" or s.type == "grind") and s.level or s.minLevel
            if type(need) == "number" then
                -- more than `jump` levels with few hand-ins since the last level step: likely a grind gap
                if need - level > jump and turnins < (need - level) * 2 then
                    W(where, ("asks for level %d after %d with only %d hand-ins between"):format(need, level, turnins))
                end
                if s.minLevel and pack.xpModel and xpLevel < s.minLevel then
                    W(where, ("the XP model reaches only level %d here, the step needs %d"):format(xpLevel, s.minLevel))
                end
                if need > level then level, turnins = need, 0 end
            end
            if (s.type == "grind" or HasFlag(s, "grind")) and not s.why then W(where, "grind without why") end
            -- hearth and flights
            if s.type == "sethearth" then bound = true end
            if s.type == "hearth" and not bound then W(where, "hearthstone used before any sethearth step (or startInn)") end
            if s.type == "getfp" and s.node then nodes[s.node] = true end
            if s.type == "fly" and s.node and not nodes[s.node] then W(where, "flies to node " .. s.node .. " before a getfp step for it") end
            -- maps
            if s.map and not maps[s.map] and not (opts.extraMaps and opts.extraMaps[s.map]) then
                W(where, "unknown map id " .. tostring(s.map))
            end
            -- R4: the same dungeon more than `repeats` visits in a row, or two dungeons taking turns (A-B-A-B).
            -- A note step inside a run (no dungeon of its own) belongs to that run: it is not a new visit.
            local dg = s.dungeon
            if dg == nil and s.type == "note" then dg = lastDungeon end
            if dg and dg ~= lastDungeon then
                visits[#visits + 1] = dg
                local n, k = 0, #visits
                while k >= 1 and visits[k] == dg do n, k = n + 1, k - 1 end
                if n > repeats then
                    W(where, ("dungeon '%s' %d times in a row (at most %d: the instance limit is a limit, not a target)"):format(dg, n, repeats))
                end
                -- length of the alternating tail (A-B-A-B...): warn from 4 entries on
                k = #visits
                local m = 1
                if k >= 2 and visits[k - 1] ~= dg then
                    m = 2
                    while k - m >= 1 and visits[k - m] == visits[k - m + 2] do m = m + 1 end
                end
                if m >= 4 then
                    W(where, ("dungeons '%s' and '%s' take turns: %d entries in a row (the instance limit is a limit, not a target)")
                        :format(visits[k - 1], dg, m))
                end
            end
            lastDungeon = dg
        end
    end
    -- ids from the last release that went away without retiredSteps / renamedSteps
    if opts.previous then
        local retired = {}
        for _, id in ipairs(pack.retiredSteps or {}) do retired[id] = true end
        for id in pairs(opts.previous) do
            if not allIds[id] and not retired[id] and not (pack.renamedSteps or {})[id] then
                W("ids", "'" .. id .. "' was in the last release; add it to retiredSteps or renamedSteps")
            end
        end
    end
    -- v0.3.1 P3: legs where the travel pick beats walking (opts.travelLint = false skips it)
    if opts.travelLint ~= false then
        PC.TravelLint(pack, routes, W)
        PC.FlyReach(pack, routes, W)
    end
    table.sort(out)
    return out
end

-- Step ids of a compiled route file from an earlier release (the rows' first field).
function PC.PreviousIds(path)
    local fh = io.open(path, "rb")
    if not fh then return nil end
    local text = fh:read("*a")
    fh:close()
    local ids = {}
    for row in text:gmatch('"([^"\n]-)"') do
        local id = row:match("^([a-z0-9][a-z0-9%.%-]*)|%a+|")
        if id then ids[id] = true end
    end
    return ids
end

function PC.LoadWords(path)
    local out = {}
    local fh = path and io.open(path, "r")
    if not fh then return out end
    for line in fh:lines() do
        line = line:gsub("#.*$", ""):match("^%s*(.-)%s*$")
        if line ~= "" then out[#out + 1] = line:lower() end
    end
    fh:close()
    return out
end

function PC.Main(argv)
    local opts = { addon = "AllinOneGuide", exploits = "packs-src/known-exploits.lua", files = {} }
    local i = 1
    while i <= #argv do
        local a = argv[i]
        if a == "--addon" or a == "--exploits" or a == "--words" or a == "--previous" then
            opts[a:sub(3)] = argv[i + 1]
            i = i + 2
        elseif a == "--spawns" then
            PC.SpawnFile = argv[i + 1]
            i = i + 2
        elseif a == "--verbose" then
            opts.verbose = true
            i = i + 1
        else
            opts.files[#opts.files + 1] = a
            i = i + 1
        end
    end
    local L = PC.Lib()
    local ns = L.AddonParts(opts.addon)
    local exploits = assert(L.LoadData(opts.exploits))
    local words = PC.LoadWords(opts.words)
    if #opts.files == 0 then
        for _, f in ipairs(L.ListDir("packs-src", "lua")) do opts.files[#opts.files + 1] = "packs-src/" .. f end
    end
    local total, packs, steps, warns = 0, 0, 0, {}
    local travelTable = PC.Travel()
    local all = {}
    for _, f in ipairs(opts.files) do
        local t, err = L.LoadData(f)
        if not t then
            print("ERROR " .. f .. ": " .. tostring(err))
            total = total + 1
        elseif L.IsPack(t) then
            packs = packs + 1
            all[#all + 1] = t
            local prev = opts.previous and PC.PreviousIds(opts.previous .. "/" .. L.OutName(t)) or nil
            local errs, rep, routes = PC.Check(t, { ns = ns, exploits = exploits, words = words, name = f, previous = prev })
            -- v0.3.1 baked walks (packs-src\walks\): an entry whose step moved or whose leg changed is a warning
            -- (the step just gets no walk until tools\import\walkbake.lua runs again)
            local walksStale = select(2, L.FillWalks(t, routes, travelTable))
            for _, id in ipairs(walksStale) do
                rep.walks = rep.walks or {}
                rep.walks[#rep.walks + 1] = "baked walk no longer fits its leg (step " .. id .. "): run tools\\import\\walkbake.lua"
            end
            -- v0.3.1: every baked walk must read back the same through the addon's decoder (short form)
            for _, r in ipairs(routes or {}) do
                for _, s in ipairs(r.steps) do
                    if s.walk ~= nil then
                        local ok, row = pcall(ns.Format.EncodeRow, s)
                        local d = ok and ns.Format.DecodeRow(row)
                        if not (d and SameVia(s.walk, d.walk)) then
                            errs[#errs + 1] = f .. ": " .. r.id .. " " .. tostring(s.id) .. ": walk doesn't decode back to the same points"
                        end
                    end
                end
            end
            -- (tos B9) baked walk / via points never at a known exploit place
            for _, e in ipairs(PC.PH().WalkCheck(routes, exploits)) do errs[#errs + 1] = f .. ": " .. e end
            for _, e in ipairs(errs) do print("ERROR " .. e) end
            total = total + #errs
            steps = steps + rep.steps
            local travel = {}
            for map, d in pairs(rep.travel) do travel[#travel + 1] = map .. "=" .. string.format("%.0f", d) end
            table.sort(travel)
            for _, list in ipairs({ rep.lint or {}, rep.npc or {}, rep.connectors or {}, rep.paths or {}, rep.walks or {} }) do
                for _, w in ipairs(list) do
                    warns[#warns + 1] = f .. ": " .. w
                    if opts.verbose then print("WARN " .. f .. ": " .. w) end
                end
            end
            if opts.verbose then print(string.format("%s: %d steps, grind %d, zone changes %d, returns %d, backtracks %d, long texts %d, texts not starting with a verb %d, route warnings %d, npc warnings %d, travel %%: %s",
                f, rep.steps, rep.grind, rep.zoneChanges, rep.returns, rep.backtracks, rep.long, rep.style, #(rep.lint or {}), #(rep.npc or {}), table.concat(travel, " "))) end
        end
    end
    if not opts.verbose then
        local TL = assert(loadfile(Here("textlint.lua")))("--lib", toolsDir)
        for _, l in ipairs(TL.WarnSummary(warns)) do print(l) end
    end
    if not PC.Spawns() then print("NOTE NPC distance check skipped: no spawn file (--spawns <file> or AOG_SPAWNS=<file>)") end
    local bare, count = PC.NoPlaces(all)
    for _, e in ipairs(bare) do print("ERROR " .. e) end
    total = total + #bare
    print(("NOTE %d goal steps with a circle have no list of places: the arrow keeps to one spot there"):format(count))
    print(string.format("packcheck: %d packs, %d steps, %d errors, %d warnings", packs, steps, total, #warns))
    return total == 0
end

-- A goal step with a circle (things to pick, mobs to kill) needs a list of places, else the arrow stands at one spot while the
-- things lie all round (Dry Branches, beta 42). An error in the parts gone over step by step (GONE_OVER: pack = its last step),
-- elsewhere only counted. ONE_SPOT: looked at by hand, one thing at one spot, or a crypt where the step's own spot is right.
PC.GONE_OVER = { ["horde-undead"] = "ud-lvl10" }
PC.ONE_SPOT = { ["ud-obj-357"] = true, ["ud-obj-408"] = true }
function PC.NoPlaces(packs)
    local spots = {}
    local none = setmetatable({}, { __index = function() return function() end end })
    local ns = setmetatable({ Spots = { Register = function(_, t) for k in pairs(t) do spots[k] = true end end } }, { __index = none })
    for _, f in ipairs({ "Own", "Quests", "MobPlaces", "PickPlaces" }) do
        assert(loadfile("AllinOneGuide/Data/" .. f .. ".lua"))("AllinOneGuide", ns)
    end
    local errs, count = {}, 0
    for _, t in ipairs(packs) do
        local last, over = PC.GONE_OVER[t.id], false
        for _, r in ipairs(t.routes) do
            for _, sec in ipairs(r.sections) do
                for _, s in ipairs(sec.steps) do
                    if s.type == "objective" and s.r and s.quest and not (s.npc or s.targetNpc or s.path) then
                        local found = false
                        for _, id in ipairs(ns.QuestMobs[s.quest] or ns.QuestPeople[s.quest] or {}) do found = found or spots[id .. "@" .. s.map] end
                        for _, id in ipairs(ns.QuestObjects[s.quest] or {}) do found = found or spots[-id .. "@" .. s.map] end
                        if not found and not PC.ONE_SPOT[s.id] then
                            if last and not over then errs[#errs + 1] = t.id .. " " .. s.id .. ": no places known for what this step collects" end
                            count = count + 1
                        end
                    end
                    if s.id == last then over = true end
                end
            end
        end
    end
    return errs, count
end

if args[1] == "--lib" then return PC end
if not PC.Main(args) then os.exit(1) end
