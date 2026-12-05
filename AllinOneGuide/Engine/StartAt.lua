-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- v0.3 B1 "Start at my level" (checked against Blizzard's add-on rules before it was built). A character past the start of its route
-- (it leveled without the guide) gets ONE offer on the window's notice line: "Level 27: start at Duskwood?" with a
-- "Start here" button. Nothing opens or moves before the click (the user's choice: ask first). The offer comes once
-- per character, only when no guide is open or the open guide is untouched; a guide with progress is never moved by
-- itself (it only gets the Guides page card and /aog start). Combat: the offer and the move wait.
-- The spot: the character's own chain of packs (its start pack, then `joins`, each entered at its join step): where
-- a player following the guide from level 1 reaches L by the route's own hand-in XP (ByXp), the first accept after
-- that at full XP, moved back within its section over steps at that level or with no quest. Packs without `xp` (or
-- a level past the chain's end): the first link the level fits (L < levels[2]), its first accept at quest level >=
-- L - CUT (RUN in a row). Tuned with an offline sweep over the shipped routes.
-- tos: local chat only (ns.Print), no quest-log calls (the quests left out are only marked: Guide:BeforeStart),
-- the confirm dialog (our own, UI\Popups.lua) only from a click, never in combat; no ticker, no polling.
--   ns.StartAt.Compute(level) -> spot | nil, why;  .Check(why);  .Click(confirmed);  .Apply(spot);  .Undo(u)
local _, ns = ...
local P, Co = ns.Packs, ns.Compat
local SA = { CUT = 0, CUT_MAX = 4, SLACK = 0, MIN_LEVEL = 6, RUN = 3, CHAIN_MAX = 10, probes = {}, questsV = 0, shown = false,
    stats = { computes = 0, checks = 0, offers = 0, applied = 0 } }
ns.StartAt = SA
local FEATURE = "startat"

local function E() return ns.Engine end
local function L() return ns.L end
local function Known()
    local k = ns.KnownPacks
    return type(k) == "table" and type(k.packs) == "table" and k.packs or {}
end
local function HeaderOf(id) return P.Header(id) or Known()[id] end
local function IsDemo(id) return type(id) == "string" and id:match("^demo%-") ~= nil end
local function Flags()
    local c = ns.DB and ns.DB.char
    local f = type(c) == "table" and c.flags
    return type(f) == "table" and f or nil
end

-- A route pack's header fits this character (conditions; with needEntry also its start `entry`). No level test.
local function Fits(h, needEntry)
    if type(h) ~= "table" or (h.kind ~= nil and h.kind ~= "route") then return false end
    local Cd, ctx = ns.Conditions, ns.Engine.ctx
    if type(h.conditions) == "string" and h.conditions ~= "" and not Cd.Check(Cd.Get(h.conditions), ctx) then return false end
    if needEntry then
        if type(h.entry) ~= "string" or h.entry == "" or ctx.race == nil then return false end
        if not Cd.Check(Cd.Get(h.entry), ctx) then return false end
    end
    return true
end

local function Levels(h)
    local lv = type(h) == "table" and type(h.levels) == "table" and h.levels or {}
    return tonumber(lv[1]), tonumber(lv[2])
end

-- The character's chain: { { pack, step (join step id or nil = from step 1), route, a, b, noStart } }, and the start
-- pack's id (nil: no start pack fits, e.g. an unknown race; then the faction's packs without an `entry`).
function SA.Chain()
    -- (E.JoinOf reads the context again: Compute takes the chain before it sets the level it judges at)
    local ids, seenId = {}, {}
    for id in pairs(Known()) do ids[#ids + 1], seenId[id] = id, true end
    for _, id in ipairs(P.List()) do if not seenId[id] then ids[#ids + 1] = id end end
    table.sort(ids)
    local start
    for _, id in ipairs(ids) do
        if not IsDemo(id) and Fits(HeaderOf(id), true) then start = id break end
    end
    local chain = {}
    if start then
        chain[1] = { pack = start }
        local seen, cur = { [start] = true }, start
        for _ = 1, SA.CHAIN_MAX do
            local j = E().JoinOf(cur)
            if not j or seen[j.pack] or IsDemo(j.pack) or not Fits(HeaderOf(j.pack)) then break end
            seen[j.pack] = true
            chain[#chain + 1] = { pack = j.pack, step = j.step, route = j.route }
            cur = j.pack
        end
    else
        for _, id in ipairs(ids) do
            local h = HeaderOf(id)
            if not IsDemo(id) and Fits(h) and (type(h.entry) ~= "string" or h.entry == "") then
                chain[#chain + 1] = { pack = id, noStart = true }
            end
        end
        table.sort(chain, function(x, y)
            local ax, ay = Levels(HeaderOf(x.pack)), Levels(HeaderOf(y.pack))
            if (ax or 0) ~= (ay or 0) then return (ax or 0) < (ay or 0) end
            return x.pack < y.pack
        end)
    end
    for _, link in ipairs(chain) do link.a, link.b = Levels(HeaderOf(link.pack)) end
    return chain, start
end

-- A Guide object to judge steps with: the open guide of that route (its own skips / not doing count), else a
-- throw-away one on an empty save (nothing is written to the character's saves).
local function ProbeGuide(key, route)
    local g = E().guides[key]
    if g then return g end
    local p = SA.probes[key]
    if not (p and p.route == route) then
        p = ns.Guide.New(key, route, {})
        SA.probes[key] = p
    end
    return p
end

-- The quest's level: the step's `level=`, else Data\QuestLevels.lua; a quest with neither (Forever-only quests)
-- gets its minimum level (Data\QuestReq.lua) + REQ_GAP, the usual gap in the data (median 4-5 levels).
SA.REQ_GAP = 4
local function QuestLevel(s)
    local QG = ns.QuestGiver
    local v
    if QG and QG.QuestLevel then
        v = QG.QuestLevel(s)
    else
        v = type(ns.QuestLevels) == "table" and ns.QuestLevels[s.quest] or nil
    end
    if type(v) == "number" then return v end
    local r = type(ns.QuestReq) == "table" and ns.QuestReq[s.quest]
    if type(r) == "table" and type(r.lv) == "number" then return r.lv + SA.REQ_GAP end
    return nil
end
SA.QuestLevel = QuestLevel

-- A pre-quest of q that a start at step i would pass over (never taken, accepted only before i, or after such a
-- quest; the same rule as Guide:BeforeStart): such a quest can't be taken there, so it is no start spot.
local Blocked
local function Passed(g, p, i, depth)
    local GS = ns.GameState
    if GS.InLog(p) or GS.IsDone(p) then return false end
    local list = g:AcceptsOf()[p]
    if list and #list > 0 and list[#list] < i then return true end
    -- a pre-quest the route never takes, not done (when the game can tell)
    if not (list and #list > 0) and Co.CanQuestFlagged() then return true end
    return Blocked(g, p, i, depth + 1)
end
Blocked = function(g, q, i, depth)
    if depth > 10 then return false end
    for _, p in ipairs(g:PreMap()[q] or {}) do
        if Passed(g, p, i, depth) then return true end
    end
    local r = type(ns.QuestReq) == "table" and ns.QuestReq[q]
    if type(r) ~= "table" then return false end
    for _, p in ipairs(type(r.pre) == "table" and r.pre or {}) do
        if Passed(g, p, i, depth) then return true end
    end
    if type(r.any) == "table" and #r.any > 0 then
        for _, p in ipairs(r.any) do
            if not Passed(g, p, i, depth) then return false end
        end
        return true
    end
    return false
end

-- true = an accept the player can take now at the level, false = one below the cut, nil = not judged
-- (not an accept, not for this character, taken / done already, after a passed-over pre-quest, level unknown).
local function Judge(g, s, cut, i)
    if s.type ~= "accept" or type(s.quest) ~= "number" then return nil end
    if not g:Applicable(s) or g:Skipped(s) or g:Done(s) then return nil end
    if Blocked(g, s.quest, i, 0) then return nil end
    local ql = QuestLevel(s)
    if not ql then return nil end
    return ql >= cut
end

-- (perf, 2026-12-04) Each step's type read straight from the packed row (its 2nd field), no decode: ByXp, Find and
-- XpShare decode only the accepts / hand-ins they judge (a full decode of a 60-level chain took 20+ ms). Only a
-- filter: the decoded step is still checked as before (a bad row decodes to "manual"). Cached per route table (weak),
-- built again when the step count changes. ACCEPT / TURNIN = the codes in it, false = any other type.
local ACCEPT, TURNIN = 1, 2
local KIND = { accept = ACCEPT, turnin = TURNIN }
local kinds = setmetatable({}, { __mode = "k" })
local function Kinds(route)
    local n = P.Count(route)
    local k = kinds[route]
    if k and k.n == n then return k end
    k = { n = n }
    local rows = not route.steps and route.rows
    for i = 1, n do
        if rows then
            local row = rows[i]
            k[i] = type(row) == "string" and KIND[row:match("^[^|]*|([^|]*)") or ""] or false
        else
            local s = P.GetStep(route, i)
            k[i] = s and KIND[s.type] or false
        end
    end
    kinds[route] = k
    return k
end
SA.Kinds = Kinds

local function Find(g, from, cut)
    local n = g:Count()
    local kind = Kinds(g.route)
    for i = from, n do
        local s = kind[i] == ACCEPT and g:Step(i)
        if s and Judge(g, s, cut, i) then
            -- a stray higher quest early in the route doesn't count: the next judged accepts must pass too (SLACK
            -- levels lower allowed; the sweep found 0 closest to the model, 1-3 put the spot earlier)
            local ok, seen, k = true, 1, i + 1
            while seen < SA.RUN and k <= n do
                local t = kind[k] == ACCEPT and g:Step(k) or nil   -- (nil, never false: false means "below the cut")
                local j = t and Judge(g, t, cut - SA.SLACK, i)
                if j == false then ok = false break end
                if j then seen = seen + 1 end
                k = k + 1
            end
            if ok then return i end
        end
    end
    return nil
end

-- Back within the section (never before `from`) over steps that still give full XP or have no quest, so the
-- player gets the hub's pick-ups and the walk there.
local function BackUp(g, i, from, cut)
    local sec = P.Section(g.route, i)
    local first = math.max(from, sec and sec.first or from)
    local j = i
    while j > first do
        local s = g:Step(j - 1)
        if not s then break end
        local ql = type(s.quest) == "number" and QuestLevel(s)
        if ql and ql < cut then break end
        -- a hand-in / objective of a quest taken before it would be a step for a quest not in the log
        if type(s.quest) == "number" and s.type ~= "accept" and not (ns.GameState.InLog(s.quest) or ns.GameState.IsDone(s.quest)) then break end
        j = j - 1
    end
    -- never start on a step that doesn't apply to this character (another class's step, a passed-over or done one,
    -- an accept after a passed-over pre-quest)
    while j < i do
        local s = g:Step(j)
        if s and g:Applicable(s) and not g:Skipped(s) and not g:Done(s)
            and not (s.type == "accept" and type(s.quest) == "number" and Blocked(g, s.quest, j, 0)) then break end
        j = j + 1
    end
    return j
end

-- The spot table for step j (the hit: the accept it is about) of a chain link.
local function Spot(g, route, link, k, j, hit, level)
    local s, h = g:Step(j), g:Step(hit)
    local sec = P.Section(route, hit)
    local place = sec and ((ns.Locale.code == "daDK" and sec.da) or sec.title) or nil
    if place == "" then place = nil end
    local zone = Co.MapName(h and h.map) or Co.MapName(s and s.map) or place or E().GuideTitle(link.pack)
    return { pack = link.pack, route = route.id, key = E().Key(link.pack, route.id), step = s.id, index = j, hit = h and h.id,
        level = level, zone = zone, place = place or zone, guide = E().GuideTitle(link.pack), link = k }
end

-- Opens a chain link's route: route, probe guide, first index (the join step) | nil, why, pack.
local function OpenLink(link)
    if not P.packs[link.pack] then return nil, "notloaded", link.pack end
    local route = P.Open(link.pack, link.route)
    if not route then return nil, "missing", link.pack end
    local g = ProbeGuide(E().Key(link.pack, route.id), route)
    local from = link.step and P.IndexOf(route, g:Resolve(link.step)) or 1
    return route, g, from or 1
end

-- ------------------------------------------------------------------ the route's own XP (first choice)
-- Where a player who follows the guide from level 1 reaches the level: the chain's hand-ins in route order (start
-- pack from step 1, each joined pack from its join step), each the pack's `xp` (FORMAT.md) for steps that apply to
-- this character, plus kill XP on the way as a share of it (KILL; the route tests' model, killFactor 1.0), less for
-- quests far below the level (Classic: 80 / 60 / 40 / 20 % at 6-9 below, then 10 %). The spot is the first accept
-- after that hand-in the character can take at full XP. 2026-11-30: closer to the route sweep's modelled player than
-- the quest-level cut, which put spots 3-6 levels off where routes do quests above or below the player.
-- XP to the next level (Classic 1.12 table, warcraft.wiki.gg Experience_to_level; Forever may differ a little).
SA.XP = { 400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600,
    8800, 10100, 11400, 12900, 14400, 16000, 17700, 19400, 21300, 23200,
    25200, 27300, 29400, 31700, 34000, 36400, 38900, 41400, 44300, 47400,
    50800, 54500, 58600, 62800, 67100, 71600, 76100, 80800, 85700, 90700,
    95800, 101000, 106300, 111800, 117500, 123200, 129100, 135100, 141200, 147500,
    153900, 160400, 167100, 173900, 180800, 187900, 195000, 202300, 209800 }
SA.KILL = 1.0
SA.XP_SHARE = 0.75    -- a route needs `xp` on this share of its hand-ins, else the quest-level cut is used
local GREY_XP = { [6] = 0.8, [7] = 0.6, [8] = 0.4, [9] = 0.2 }

-- Share of the route's hand-ins with an `xp` value (cached per route table).
local xpShare = setmetatable({}, { __mode = "k" })
local function XpShare(g, route)
    local v = xpShare[route]
    if v then return v end
    local n, with = 0, 0
    local kind = Kinds(g.route)
    for i = 1, g:Count() do
        local s = kind[i] == TURNIN and g:Step(i)
        if s and s.type == "turnin" then
            n = n + 1
            if type(s.xp) == "number" then with = with + 1 end
        end
    end
    v = n > 0 and with / n or 0
    xpShare[route] = v
    return v
end

local function ByXp(chain, level, cut)
    if chain[1].noStart then return nil, "none" end
    local lv, xp, reached = 1, 0, false
    for k, link in ipairs(chain) do
        local route, g, from = OpenLink(link)
        -- (a link not loaded: the cut below loads only the pack the level is in, never the earlier ones)
        if not route or XpShare(g, route) < SA.XP_SHARE then return nil, "none" end
        local n, i = g:Count(), from
        local kind = Kinds(g.route)
        if not reached then
            i = nil
            for j = from, n do
                local s = kind[j] == TURNIN and g:Step(j)
                if s and s.type == "turnin" and type(s.xp) == "number" and not (s.flags and s.flags.optional)
                    and g:Applicable(s, true) then
                    local ql, d = QuestLevel(s), 0
                    if ql then d = lv - ql end
                    xp = xp + s.xp * (d > 5 and (GREY_XP[d] or 0.1) or 1) * (1 + SA.KILL)
                    while SA.XP[lv] and xp >= SA.XP[lv] do
                        xp = xp - SA.XP[lv]
                        lv = lv + 1
                    end
                    if lv >= level then
                        i, reached = j + 1, true
                        break
                    end
                end
            end
        end
        if i then
            for j = i, n do
                local s = kind[j] == ACCEPT and g:Step(j)
                if s and Judge(g, s, cut, j) then
                    local b = BackUp(g, j, from, cut)
                    if k == 1 and not link.noStart and b <= from then return nil, "atstart" end
                    return Spot(g, route, link, k, b, j, level)
                end
            end
        end
    end
    return nil, "none"
end

-- The spot for a level (default: the character's): { pack, route, key, step, index, hit, level, zone, place,
-- guide } or nil, why ("level" / "low" (under MIN_LEVEL) / "nochain" / "notloaded" (+ pack id) / "missing" / "atstart" / "none").
local Walk
function SA.Compute(level)
    SA.stats.computes = SA.stats.computes + 1
    E().UpdateCtx()
    local ctx = E().ctx
    local own = ctx.level
    level = level or own
    if type(level) ~= "number" then return nil, "level" end
    if level < SA.MIN_LEVEL then return nil, "low" end
    -- (the chain first: E.JoinOf reads the context again, which put the level back to the character's own)
    local chain = SA.Chain()
    if #chain == 0 then return nil, "nochain" end
    -- (steps are judged at that level: minLevel / level conditions; the context is put back right after)
    ctx.level = level
    local ok, res, why, pack = pcall(function()
        -- 1. the route's own XP; any accept still at full XP (CUT_MAX below) after the level is reached
        local grey = ns.BagQuests and ns.BagQuests.GreyLevel and ns.BagQuests.GreyLevel(level) or 0
        local r, w, p = ByXp(chain, level, math.max(level - SA.CUT_MAX, grey + 1))
        if r or w ~= "none" then return r, w, p end
        -- 2. no XP in the packs (or the level lies past the chain's end): the quest-level cut; no spot at the level
        -- (the last levels of a route have few quests that high): down a level at a time, at most CUT_MAX below
        for cut = SA.CUT, math.max(SA.CUT, SA.CUT_MAX) do
            r, w, p = Walk(chain, level, cut)
            if r or w ~= "none" then break end
        end
        return r, w, p
    end)
    ctx.level = own
    if not ok then error(res, 0) end
    return res, why, pack
end

-- The quest-level cut (fallback): the first link the level fits (L < levels[2]), its first accept at quest level
-- >= L - below (RUN in a row).
Walk = function(chain, level, below)
    local grey = ns.BagQuests and ns.BagQuests.GreyLevel and ns.BagQuests.GreyLevel(level) or 0
    local cut = math.max(level - below, grey + 1)
    local using = false
    for k, link in ipairs(chain) do
        if not using then
            if link.noStart and link.a and level < link.a then return nil, "none" end
            using = link.b == nil or level < link.b
        end
        if using then
            local route, g, from = OpenLink(link)
            if not route then return nil, g, from end
            local hit = Find(g, from, cut)
            if hit then
                local j = BackUp(g, hit, from, cut)
                if k == 1 and not link.noStart and j <= from then return nil, "atstart" end
                return Spot(g, route, link, k, j, hit, level)
            end
        end
    end
    return nil, "none"
end

-- One answer per (level, focused guide + its step, quest log changes, packs): the offer and the Guides card ask
-- often (redraws), the walk runs once.
local function CacheKey()
    local g = E().Focused()
    local top = g and g:Top()
    return table.concat({ tostring(E().ctx.level), tostring(g and g.key), tostring(top and top.pos),
        tostring(SA.questsV), tostring(#P.List()) }, "|")
end
function SA.Get()
    E().UpdateCtx()
    local key = CacheKey()
    if SA.cache and SA.cache.key == key then return SA.cache.res, SA.cache.why, SA.cache.pack end
    local res, why, pack = SA.Compute()
    SA.cache = { key = key, res = res, why = why, pack = pack }
    return res, why, pack
end
function SA.Invalidate() SA.cache = nil end

-- The open guide is untouched: no detour, nothing skipped / done / not doing, no start spot yet, and its current
-- step is its first step that applies (the same test as Engine.FixWrongStart).
function SA.Untouched(g)
    if not g or g:Top() ~= g then return false end
    local save = g.save or {}
    if save.startAt or save.finished then return false end
    for _, t in ipairs({ save.skips, save.done, save.notDoing }) do
        if type(t) == "table" and next(t) ~= nil then return false end
    end
    local cur = g:Current()
    if not cur then return false end
    for i = 1, g:Count() do
        local s = g:Step(i)
        if s and g:Applicable(s, true) then return s.id == cur.id end
    end
    return false
end

-- Is the spot ahead of where the player is? (No guide; another pack earlier in the chain or not in it; the same
-- route at a later step.)
function SA.Ahead(res)
    if not res then return false end
    local g = E().Focused()
    if not g then return true end
    if g.key == res.key then
        if g:Finished() then return false end
        return res.index > g.pos
    end
    local pack = g.key:match("^([^/]+)/")
    E().UpdateCtx()
    local chain = SA.Chain()
    local mine
    for k, link in ipairs(chain) do if link.pack == pack then mine = k end end
    return mine == nil or mine < (res.link or 1)
end

-- ------------------------------------------------------------------ the offer (notice line)
local function Answered()
    local f = Flags()
    if not f then return true end
    if f.startAtOffered then return true end
    local c = ns.DB.char.modules
    local m = type(c) == "table" and c.notice
    return type(m) == "table" and type(m.hidden) == "table" and m.hidden.startat == true
end

function SA.Drop()
    if SA.shown then
        SA.shown = false
        if ns.Notice then ns.Notice.Remove("startat") end
    end
end

-- Remembered for good: the click, "Don't ask again", or the guide got progress.
local function Done()
    local f = Flags()
    if f and not ns.DB.readOnly.char then f.startAtOffered = true end
    SA.Drop()
end
SA.Done = Done

-- Pushes / updates / removes the offer. Returns true while the offer stands. why: login / firstpick / packs /
-- level / combat / step (for the self-test line only).
function SA.Check(why)
    SA.stats.checks = SA.stats.checks + 1
    SA.lastWhy = why
    if ns.Test and ns.Test.quietFirstRun then return false end
    if ns.safeMode or ns.DB.readOnly.char or not ns.Settings.Get("useOnChar") then return false end
    if Answered() then SA.Drop() return false end
    if Co.InCombat() then
        SA.waitCombat = true   -- (tos 3: the offer waits; the notice queue hides it in combat anyway)
        return SA.shown
    end
    SA.waitCombat = nil
    local g = E().Focused()
    if g and not SA.Untouched(g) then
        -- tos 5: a guide with progress is never moved or offered by itself; the Guides page card stays
        Done()
        return false
    end
    local res = SA.Get()
    if not (res and SA.Ahead(res)) then
        SA.Drop()
        return false
    end
    local Lx, U = L(), ns.U
    SA.shown = true
    SA.stats.offers = SA.stats.offers + 1
    ns.Notice.Push({ id = "startat", kind = "tip", priority = 50, icon = "notice.tip", source = "startat",
        text = U.Fill(Lx.STARTAT_OFFER, { level = res.level, zone = res.zone }),
        why = U.Fill(Lx.STARTAT_OFFER_WHY, { guide = res.guide, place = res.place }),
        button = { text = Lx.STARTAT_BUTTON, fn = function() ns.Errors.Call(FEATURE, SA.Click, false, "offer") end },
        menu = { { text = Lx.STARTAT_NO, fn = function() Done() end } } })
    local f = Flags()
    if f and not f.startAtSaid then
        f.startAtSaid = true
        ns.Print(U.Fill(Lx.STARTAT_OFFER_CHAT, { level = res.level, zone = res.zone }))
    end
    return true
end

-- ------------------------------------------------------------------ the click
-- "Start here" (the offer, the Guides card, /aog start). confirmed: the player said yes in the dialog. Returns the
-- guide, or nil + why ("readonly" / "combat" / "queued" / "none" / "asked" ...).
function SA.Click(confirmed, source)
    SA.lastSource = source
    if ns.safeMode or ns.DB.readOnly.char then return nil, "readonly" end
    local Lx = L()
    if Co.InCombat() then
        ns.Print(Lx.STARTAT_COMBAT)
        return nil, "combat"
    end
    SA.Invalidate()
    local res, why, pack = SA.Compute()
    if not res and why == "notloaded" and ns.PackLoader then
        local r = ns.PackLoader.EnsurePack(pack)
        if r == "queued" then
            ns.Print(Lx.STARTAT_COMBAT)
            return nil, "queued"
        end
        res, why = SA.Compute()
    end
    if not res then
        ns.Print(ns.U.Fill(Lx.STARTAT_NONE, { level = E().ctx.level or "?" }))
        SA.Drop()
        return nil, why
    end
    local g = E().Focused()
    if g and not SA.Untouched(g) and not confirmed then
        -- a guide with progress: our own dialog asks first (only ever from a click, never in combat: tos 3)
        local oldPack = g.key:match("^([^/]+)/") or ""
        local old = E().GuideTitle(oldPack)
        local dkey = (oldPack == res.pack) and Lx.DIALOG_STARTAT_SAME or Lx.DIALOG_STARTAT
        ns.Popups.Confirm({ kind = "startat", text = ns.U.Fill(dkey, { guide = res.guide, zone = res.zone, old = old }),
            accept = function()
                if Co.InCombat() then ns.Print(Lx.STARTAT_COMBAT) return end
                ns.Errors.Call(FEATURE, SA.Click, true, source)
            end })
        return nil, "asked"
    end
    return SA.Apply(res)
end

-- Opens the spot's route there (or moves the open one). A save made fresh for it gets `current` + `startAt`; a save
-- with progress keeps its progress (snapshot for Undo) and only moves. The old guide closes; its save stays.
function SA.Apply(res)
    local En = E()
    local old = En.Focused()
    local oldKey = old and old.key
    local key = res.key
    local wasOpen = En.guides[key] ~= nil
    local save = ns.DB.Guide(key)
    local fresh = not wasOpen and save.current == nil and not save.finished and not save.startAt
        and next(save.skips or {}) == nil and next(save.done or {}) == nil and next(save.notDoing or {}) == nil
    local spot = { step = res.step, level = res.level }
    if fresh then
        save.current = res.step
        save.startAt = spot
    end
    if oldKey and oldKey ~= key then En.Close(oldKey) end
    local g = En.Open(res.pack, res.route)
    if not g then return nil, "missing" end
    local snap
    if not fresh then
        snap = g:Snapshot()
        g:SetCurrent(res.step)
        g.save.startAt = spot
        -- (stays pinned like any picked step: the spot the offer named shows, also inside an any-order group)
        g:StartBack()
        g:Store()
    end
    SA.probes[key] = nil
    En.SaveActive()
    local f = Flags()
    if f then f.startAtOffered, f.guidePicked, f.startChecked = true, true, true end
    SA.Drop()
    SA.Invalidate()
    SA.stats.applied = SA.stats.applied + 1
    En.UndoLine(ns.U.Fill(L().STARTAT_UNDO, { zone = res.zone }),
        { kind = "startat", from = oldKey, to = key, fresh = fresh, wasOpen = wasOpen, snap = snap },
        { source = "startat", quiet = true })
    En.RefreshAll()
    ns.Bus.Fire("StepChanged", g)
    ns.Print(ns.U.Fill(L().STARTAT_CHAT, { guide = res.guide, zone = res.zone, level = res.level }))
    if ns.UI and ns.UI.IsShown and not ns.UI.IsShown() then ns.UI.Show() end
    return g
end

-- Undo (button, /aog undo): the guide / step from before the click. A save made fresh for it is emptied again.
function SA.Undo(u)
    local En = E()
    local g = En.guides[u.to]
    if u.fresh then
        if g then En.Close(u.to) end
        local guides = ns.DB.char and ns.DB.char.guides
        local save = type(guides) == "table" and guides[u.to]
        if type(save) == "table" then
            save.current, save.startAt, save.pin, save.levelWait, save.finished = nil, nil, nil, nil, nil
        end
    elseif g and u.snap then
        g:Restore(u.snap)
        if not u.wasOpen and u.from ~= u.to then En.Close(u.to) end
    end
    if u.from and u.from ~= u.to then
        local p, r = u.from:match("^([^/]+)/(.+)$")
        if p then En.Open(p, r) end
    end
    En.SaveActive()
    SA.Invalidate()
    En.RefreshAll()
    local f = En.Focused()
    if f then ns.Bus.Fire("StepChanged", f) end
    if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
    return true
end

-- The Guides page card: the spot, when it lies ahead of where the player is (else nil). Cheap: cached.
function SA.CardSpot()
    if ns.safeMode then return nil end
    local res = SA.Get()
    if res and SA.Ahead(res) then return res end
    return nil
end

-- ------------------------------------------------------------------ listeners (each returns at once once answered)
ns.Bus.On("QuestsChanged", SA, function() SA.questsV = SA.questsV + 1 end, FEATURE)
ns.Bus.On("QuestTurnedIn", SA, function() SA.questsV = SA.questsV + 1 end, FEATURE)
ns.Bus.On("PackLoaded", SA, function() SA.probes = {} SA.Invalidate() end, FEATURE)
ns.Bus.On("LevelChanged", SA, function()
    if not ns.Engine.restored or Answered() then return end
    SA.Check("level")
end, FEATURE, 90)
ns.Bus.On("CombatEnded", SA, function()
    if not SA.waitCombat or Answered() then return end
    SA.Check("combat")
end, FEATURE, 90)
ns.Bus.On("StepChanged", SA, function()
    -- only while the offer stands: a guide that got progress ends it, a guide the player opened moves it
    if not SA.shown then return end
    SA.Check("step")
end, FEATURE, 90)

ns.Slash.Add("start", function() ns.Errors.Call(FEATURE, SA.Click, false, "slash") end, "HELP_START", { main = true })

-- Self-test line: the spot for this character, and that it is a step the guide would stop at.
ns.SelfChecks[#ns.SelfChecks + 1] = { label = "startat", fn = function(h)
    h.Count()
    local ok, res, why = pcall(SA.Compute)
    if not ok then h.Problem("startat: " .. tostring(res)) return end
    if not res then
        h.Info(("startat: no spot (%s), offer %s"):format(tostring(why), SA.shown and "shown" or "not shown"))
        return
    end
    local route = P.Open(res.pack, res.route)
    local g = route and ProbeGuide(res.key, route)
    local s = g and g:Step(res.index)
    if not (s and s.id == res.step and g:Applicable(s)) then h.Problem("startat: the spot isn't a step that applies: " .. tostring(res.step)) end
    h.Info(("startat: level %d -> %s at %s (%s), offer %s"):format(res.level, res.pack, res.step, tostring(res.zone),
        SA.shown and "shown" or "not shown"))
end }
