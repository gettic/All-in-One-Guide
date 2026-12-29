-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- One Guide object per active guide (and one per detour on its stack).
-- Progress comes from the game; the save holds only the current step id, a pin, manual skips and the
-- detour stack. Rules:
--   * a step is a stop when it applies (condition), isn't skipped, isn't done, and isn't a travel step
--     whose target is already done (leadsTo auto-skip)
--   * whileUntil steps are background goals: passed over, shown next to the current step, and they
--     become the current step when their target step is reached and they're still not done
--   * a quest needed by the current step that is gone from the log (abandoned) sends the guide back to
--     its accept step; a full quest log is reported as the status "logfull"
--   * Set current / Back pin a step (it stays even when done) until Next, Skip or it gets done
local _, ns = ...
local P, ST, Cd, GS = ns.Packs, ns.StepTypes, ns.Conditions, ns.GameState

local Guide = {}
Guide.__index = Guide
ns.Guide = Guide

-- save = { current, pin, skips, keeps, mode, stack } (DB.Guide, or a stack entry for a detour)
function Guide.New(key, route, save)
    local g = setmetatable({ key = key, route = route, save = save, header = route.header or {},
        pos = 1, bg = {}, reached = {}, static = {}, pinned = false, pinDone = false, status = nil,
        child = nil, needsLoad = true }, Guide)
    save.skips = type(save.skips) == "table" and save.skips or {}
    save.stack = type(save.stack) == "table" and save.stack or {}
    -- v0.2: steps ticked by hand, quests the player isn't doing (only written when used)
    if type(save.done) ~= "table" then save.done = nil end
    if type(save.notDoing) ~= "table" then save.notDoing = nil end
    -- level fix: ids of `level>=N` steps passed over while the player was short (they come back when near)
    if type(save.levelWait) ~= "table" then save.levelWait = nil end
    return g
end

function Guide:Count() return P.Count(self.route) end
function Guide:Step(i) return P.GetStep(self.route, i) end
function Guide:IndexOf(id) return P.IndexOf(self.route, id) end

-- beta.5 (perf, long routes): one pass over every step keeps only what whole-route walks read (Guide:Applicable's
-- fields and the time-left chip's), one array per field (false = none), so Pace and the step numbers never decode
-- the whole route again (GetStep's cache holds 64 steps). Built again when the step count changes.
local SCAN = { "has", "id", "bg", "bad", "minLevel", "quest", "cond", "condAst", "type", "estMin", "map", "x", "y" }
function Guide:Scan()
    local count = self:Count()
    local a = self.scan
    if a and a.count == count then return a end
    a = { count = count }
    for _, f in ipairs(SCAN) do a[f] = {} end
    for j = 1, count do
        local s = self:Step(j)
        a.has[j] = s ~= nil
        if s then
            a.id[j] = s.id or false
            a.bg[j] = (s.whileUntil or (s.flags and s.flags.optional)) and true or false
            a.bad[j], a.minLevel[j], a.quest[j] = s.bad or false, s.minLevel or false, s.quest or false
            a.cond[j], a.condAst[j] = s.cond or false, s.condAst or false
            a.type[j], a.estMin[j] = s.type or false, s.estMin or false
            a.map[j], a.x[j], a.y[j] = s.map or false, s.x or false, s.y or false
        else
            for k = 2, #SCAN do a[SCAN[k]][j] = false end
        end
    end
    self.scan = a
    return a
end

-- Fills `probe` with step j's fields that Guide:Applicable reads (from a = self:Scan()) and returns it.
function Guide:Probe(a, j, probe)
    probe.bad, probe.minLevel, probe.cond, probe.condAst = a.bad[j], a.minLevel[j], a.cond[j], a.condAst[j]
    probe.quest = a.quest[j]
    return probe
end

-- v0.2: the item ids this route's conditions ask about (cond item=<id>), found once per route: only rows
-- with "item=" in them are decoded. The engine watches these so such a step shows / hides on bag changes.
function Guide:CondItems()
    local r = self.route
    if r.condItems then return r.condItems end
    local set = {}
    if r.steps then
        for _, s in ipairs(r.steps) do
            if s.cond then Cd.Items(Cd.Get(s.cond), set) end
        end
    else
        for _, row in ipairs(r.rows or {}) do
            if type(row) == "string" and row:find("item=", 1, true) then
                local s = ns.Format.DecodeRow(row)
                if s and s.cond then Cd.Items(Cd.Get(s.cond), set) end
            end
        end
    end
    r.condItems = set
    return set
end

-- Follows renamedSteps (old id -> new id), at most 10 hops.
function Guide:Resolve(id)
    local ren = self.header.renamedSteps
    if type(ren) ~= "table" then return id end
    for _ = 1, 10 do
        local nxt = ren[id]
        if not nxt then break end
        id = nxt
    end
    return id
end

-- ------------------------------------------------------------------ step tests
function Guide:Applicable(step, ignoreLevel)
    if step.bad then return false end
    -- v0.2: a minimum level (checked live, never cached; ignoreLevel = would it fit once the level is there)
    if step.minLevel and not ignoreLevel then
        local lv = ns.Engine.ctx.level
        if type(lv) == "number" and lv < step.minLevel then return false end
    end
    -- v0.3 C3: a quest our data says isn't for this race / class, or one a done quest closed for good
    -- (Engine\QuestGiver.lua NotForYou; both data sources agree; never one in the log)
    local QG = step.quest and ns.QuestGiver
    if QG and QG.NotForYou(step.quest) then return false end
    if not step.cond then return true end
    local ast = step.condAst
    if not ast then return false end
    if ast.info.dynamic then return Cd.Check(ast, ns.Engine.ctx) end
    local v = self.static[step.cond]
    if v == nil then
        v = Cd.Check(ast, ns.Engine.ctx)
        self.static[step.cond] = v
    end
    return v
end

-- Shown ahead as "not yet possible" (future flag, condition false).
function Guide:IsFuture(step)
    return step.flags.future == true and not self:Applicable(step)
end

-- Skipped by the player, or its quest is "not doing" (with its follow-ups), or not on this server.
function Guide:Skipped(step)
    if self.save.skips[step.id] == true then return true end
    local q = step.quest
    if q then
        if self:AnyDropped() and self:Dropped(q) then return true end
        if ns.QuestData and ns.QuestData.NotAvailable(q) then return true end
        if self:Held(q) then return true end
        -- v0.3 C8: a lost quest waiting for the player's "Go back / Skip it" (Engine\LostQuest.lua)
        if self:Lost(q) then return true end
        -- v0.3 B1: a quest from before the "start at my level" spot that was never taken (and its follow-ups)
        if self.save.startAt and self:BeforeStart(q) then return true end
        if self:MissedBefore(q) then return true end
    end
    return false
end

Guide.CHAIN = 30   -- the longest chain of quests that is looked back along (Duskwood has one of 15)

-- Does this part take (kind = "accept") or hand in ("turnin") quest q with this character? A step for another race or
-- class doesn't count.
function Guide:Has(q, kind)
    local steps = self:QuestSteps()[q]
    for _, i in ipairs(steps and steps[kind] or {}) do
        if self:Applicable(self:Step(i), true) then return true end
    end
    return false
end

-- A quest that follows one from an earlier part of the way (its pack takes it, this one doesn't) that the player
-- gave up or passed over there: nobody offers it. Each part keeps its own skips, so Dropped doesn't know about it.
-- It comes back by itself once the quest before it is done. (Outside: does q or a quest before it need one from
-- outside this route at all? Built once per quest, so most quests cost one look.)
function Guide:Outside(q, depth)
    self.outside = self.outside or {}
    local o = self.outside[q]
    if o ~= nil then return o end
    o = false
    if (depth or 0) <= Guide.CHAIN then
        for _, p in ipairs(self:PreMap()[q] or {}) do
            if not self:Has(p, "accept") or self:Outside(p, (depth or 0) + 1) then o = true break end
        end
    end
    self.outside[q] = o
    return o
end

function Guide:MissedBefore(q, depth)
    if type(q) ~= "number" or (depth or 0) > Guide.CHAIN or not self:Outside(q) then return false end
    if GS.InLog(q) or GS.IsDone(q) or not ns.Compat.CanQuestFlagged() then return false end
    for _, p in ipairs(self:PreMap()[q] or {}) do
        if self:Has(p, "accept") then
            if self:MissedBefore(p, (depth or 0) + 1) then return true end
        elseif not GS.IsDone(p) and not (GS.InLog(p) and self:Has(p, "turnin")) then
            -- (in the log, but this part has no hand-in for it: passed over in the part before)
            return true
        end
    end
    return false
end

-- v0.3 B1 "Start at my level" (Engine\StartAt.lua): save.startAt = { step = id, level = n }. The step's index
-- (renames followed), cached per save entry and step count.
function Guide:StartIndex()
    local st = self.save.startAt
    if type(st) ~= "table" or type(st.step) ~= "string" then return nil end
    local n = self:Count()
    if self.startFor ~= st or self.startCount ~= n then
        self.startFor, self.startCount = st, n
        self.startIdx = self:IndexOf(self:Resolve(st.step))
    end
    return self.startIdx
end

-- A quest the player skipped by starting at their level: every accept step of it lies before the start spot, and
-- it isn't in the log or done; or it follows (through `pre`) such a quest. Its steps are passed over, so a hand-in
-- ahead of the spot never sends the guide back to an accept far behind it (the CheckQuest walk back).
function Guide:BeforeStart(q, depth)
    local si = self:StartIndex()
    if not si or type(q) ~= "number" then return false end
    if GS.InLog(q) or GS.IsDone(q) then return false end
    local list = self:AcceptsOf()[q]
    if list and #list > 0 and list[#list] < si then return true end
    depth = depth or 0
    -- a quest this route never takes (taken in an earlier pack of the chain) that isn't in the log: its hand-in
    -- can't be done (comes back once it is in the log)
    if depth == 0 and not (list and #list > 0) then return true end
    if depth > Guide.CHAIN then return false end
    for _, p in ipairs(self:PreMap()[q] or {}) do
        if self:BeforeStart(p, depth + 1) then return true end
    end
    -- the game's own pre-quests (Data\Own.lua): one of `pre` passed over, or every one of `any`. A pre-quest
    -- this route never takes counts as passed over when the game says it isn't done (Co.CanQuestFlagged).
    local r = type(ns.QuestReq) == "table" and ns.QuestReq[q]
    if type(r) == "table" then
        local function Gone(p)
            if self:BeforeStart(p, depth + 1) then return true end
            local acc = self:AcceptsOf()[p]
            return not (acc and #acc > 0) and ns.Compat.CanQuestFlagged() and not GS.InLog(p) and not GS.IsDone(p)
        end
        for _, p in ipairs(type(r.pre) == "table" and r.pre or {}) do
            if Gone(p) then return true end
        end
        if type(r.any) == "table" and #r.any > 0 then
            for _, p in ipairs(r.any) do
                if not Gone(p) then return false end
            end
            return true
        end
    end
    return false
end

-- Route quests in the log when the guide starts at the player's level: their steps behind the start spot ride
-- along as background goals (backQuests; rebuilt on Load, since backQuests isn't saved).
function Guide:StartBack()
    if not self:StartIndex() then return end
    local set = self:RouteQuests()
    for q in pairs(GS.quests or {}) do
        if set[q] then
            self.backQuests = self.backQuests or {}
            self.backQuests[q] = true
        end
    end
end

-- Why a step is passed over: "skip", "notdoing", "na", "notoffered", "lost", "start" or nil.
function Guide:SkipReason(step)
    if self.save.skips[step.id] == true then return "skip" end
    local q = step.quest
    if q and self:AnyDropped() and self:Dropped(q) then return "notdoing" end
    if q and ns.QuestData and ns.QuestData.NotAvailable(q) then return "na" end
    if q and self:Held(q) then return "notoffered" end
    if q and self:Lost(q) then return "lost" end
    if q and self.save.startAt and self:BeforeStart(q) then return "start" end
    return nil
end

-- Quest giver check (Engine\QuestGiver.lua): the quest's NPC didn't offer it, or it follows (through `pre`)
-- a quest that wasn't offered. Its steps wait until the mark is cleared.
function Guide:Held(q, depth)
    local QG = ns.QuestGiver
    if not (QG and QG.any) then return false end
    if QG.Marked(q) then return true end
    depth = depth or 0
    if depth > Guide.CHAIN then return false end
    return self:FollowsOne(q, function(p) return not GS.IsDone(p) and self:Held(p, depth + 1) end)
end

-- A lost quest waiting for the player's "Go back / Skip it" (Engine\LostQuest.lua), or one that follows it: that one
-- can't be taken before the player goes back.
function Guide:Lost(q, depth)
    if not (ns.Lost and ns.Lost.any) then return false end
    if ns.Lost.Held(q) then return true end
    depth = depth or 0
    if depth > Guide.CHAIN then return false end
    return self:FollowsOne(q, function(p) return not GS.IsDone(p) and self:Lost(p, depth + 1) end)
end

-- Quest giver check: quest q may be offered again. Its accept step ahead of the current step needs nothing
-- (the route gets there); one behind comes back as a background goal only when near(step) says so (least
-- travel: never sends the player back). Once accepted, its later steps behind come back too (Refresh).
function Guide:BringBack(q, near)
    local list = self:AcceptsOf()[q]
    if not list then return false end
    for _, i in ipairs(list) do
        local s = self:Step(i)
        if s and i < self.pos and self:IsStop(s, i) and near(s) then
            for _, b in ipairs(self.bg) do if b == i then return true end end
            self.bg[#self.bg + 1] = i
            self.backQuests = self.backQuests or {}
            self.backQuests[q] = true
            return true
        end
    end
    return false
end

-- ------------------------------------------------------------------ not doing a quest (v0.2)
-- quest -> its pre-quests, from the steps' `pre` lists, else the game's own (Data\Quests.lua): without them a quest
-- left out took only itself along, and the guide went on to ask for the ones that follow it (built once, on first use)
function Guide:PreMap()
    if self.preOf then return self.preOf end
    local map = {}
    for i = 1, self:Count() do
        local s = self:Step(i)
        if s and s.quest and P.Len(s.pre) > 0 then
            local list = map[s.quest] or {}
            for _, p in P.Each(s.pre) do list[#list + 1] = p end
            map[s.quest] = list
        end
    end
    for q in pairs(self:RouteQuests()) do
        local r = not map[q] and type(ns.QuestReq) == "table" and ns.QuestReq[q]
        if type(r) == "table" and type(r.pre) == "table" and #r.pre > 0 then map[q] = r.pre end
    end
    self.preOf = map
    return map
end

-- True when test(p) holds for a quest in `pre` of q, or for every one of its `any` that this character can still take
-- on this route (the others are another race's or class's).
function Guide:FollowsOne(q, test)
    for _, p in ipairs(self:PreMap()[q] or {}) do
        if test(p) then return true end
    end
    local r = type(ns.QuestReq) == "table" and ns.QuestReq[q]
    local hit = false
    for _, p in ipairs(type(r) == "table" and type(r.any) == "table" and r.any or {}) do
        if GS.IsDone(p) or GS.InLog(p) then return false end
        for _, i in ipairs(self:AcceptsOf()[p] or {}) do
            local a = self:Step(i)
            if a and self:Applicable(a, true) then
                if not test(p) then return false end
                hit = true
                break
            end
        end
    end
    return hit
end

-- Anything dropped or skipped by hand at all (cheap; asked before Dropped, which walks the follow-ups).
function Guide:AnyDropped()
    return next(self.save.skips) ~= nil or (self.save.notDoing ~= nil and next(self.save.notDoing) ~= nil)
end

-- Next pressed on every step here (`kind`: accept / turnin) that takes or hands in quest q: the player doesn't want
-- it. Nothing is saved for this: taking the quest after all, or bringing the step back, ends it.
function Guide:PassedByHand(q, kind)
    local steps = self:QuestSteps()[q]
    local skips, any = self.save.skips, false
    for _, i in ipairs(steps and steps[kind] or {}) do
        local s = self:Step(i)
        if skips[s.id] == true then any = true
        elseif self:Applicable(s, true) then return false end
    end
    return any
end

-- A quest is dropped when the player isn't doing it, never took it (Next on its accept step), or it follows
-- (through `pre`) one that is dropped or was never handed in (Next on the hand-in).
function Guide:Dropped(q, depth)
    local nd = self.save.notDoing
    if nd and nd[q] then return true end
    local open = not GS.InLog(q) and not GS.IsDone(q)
    if open and self:PassedByHand(q, "accept") then return true end
    depth = depth or 0
    if depth > Guide.CHAIN then return false end
    if not open and not (nd and next(nd)) then return false end
    return self:FollowsOne(q, function(p)
        return self:Dropped(p, depth + 1) or (open and not GS.IsDone(p) and self:PassedByHand(p, "turnin"))
    end)
end

function Guide:NotDoing(q, on)
    if type(q) ~= "number" then return false end
    if on == false then
        if self.save.notDoing then self.save.notDoing[q] = nil end
        -- (dropped by Next on its accept step: that step comes back too)
        for _, i in ipairs(self:AcceptsOf()[q] or {}) do self.save.skips[self:Step(i).id] = nil end
    else
        self.save.notDoing = self.save.notDoing or {}
        self.save.notDoing[q] = true
    end
    self.pinned = false
    self:Advance()
    self:Store()
    return true
end

-- Undo support: what the player's actions change, as a copy; Restore puts it back.
function Guide:Snapshot()
    local U = ns.U
    return { pos = self.pos, pinned = self.pinned, pinDone = self.pinDone, skips = U.Copy(self.save.skips),
        notDoing = self.save.notDoing and U.Copy(self.save.notDoing) or nil,
        done = self.save.done and U.Copy(self.save.done) or nil,
        startAt = self.save.startAt and U.Copy(self.save.startAt) or nil,   -- v0.3 B1
        away = self.save.away and U.Copy(self.save.away) or nil }   -- (2026-12-11 arrival: been away from a goal)
end

function Guide:Restore(snap)
    local from = self.pos
    self.pos, self.pinned, self.pinDone = snap.pos, snap.pinned, snap.pinDone
    self.save.skips, self.save.notDoing, self.save.done = snap.skips, snap.notDoing, snap.done
    self.save.startAt = snap.startAt
    -- (an Undo keeps the away flags it had: you really were away; only ones it lacks are added back)
    if snap.away then
        self.save.away = self.save.away or {}
        for id in pairs(snap.away) do self.save.away[id] = true end
    end
    self:Rewind(from)   -- an Undo back to an earlier step: the goals of that step (beta.11 fix)
    -- (2026-12-06, the optional box's Skip): an Undo on the same step or forward (a "Not doing" taken back) gets the
    -- background goals and optional steps that ride along back too (they left the list when they stopped counting)
    if type(from) == "number" and self.pos >= from then self:ScanBehind(self.pos) end
    if type(from) == "number" and self.pos > from then self:ScanLevel(from, self.pos - 1) end   -- level fix
    self:Store()
end

-- ------------------------------------------------------------------ levels and the quest log (v0.2)
-- For a step that waits for a level: levels to go, XP now, XP needed for the next level (or nil).
function Guide:UnderLevel(step)
    local need = step.minLevel or ((step.type == "grind" or step.type == "level") and step.level) or nil
    local lv = ns.Engine.ctx.level
    if not need or type(lv) ~= "number" or lv >= need then return nil end
    local GS2 = ns.GameState
    return need - lv, GS2.xp, GS2.xpMax
end

-- Level fix (level audit cause 5): a quest step with a `level>=N` condition (no minLevel) that doesn't apply now
-- only because the player is under N: the level it needs, else nil. Only quest steps (accept / turn-in /
-- objective): a walk or note gated by level is a route choice for the other level, never brought back.
function Guide:CondLevelNeed(step)
    if step.bad or step.minLevel or not step.condAst or not step.quest then return nil end
    local t = step.type
    if t ~= "accept" and t ~= "turnin" and t ~= "objective" then return nil end
    return Cd.LevelNeed(step.condAst, ns.Engine.ctx)
end

-- Such a step comes back only where the player is (least travel, never a line for another zone): within `yards`
-- of the player or of the current step (LEVEL_AHEAD stops from it); without positions (no map data), on the map of
-- those stops.
Guide.LEVEL_NEAR, Guide.LEVEL_LEAVE, Guide.LEVEL_AHEAD = 200, 400, 1
function Guide:NearRoute(s, yards)
    if not s.map then return false end
    local Geo = ns.Geo
    if s.x and s.y then
        local d = Geo.PlayerDistance(s.map, s.x, s.y)
        if d and d <= yards then return true end
    end
    local seen, i, n = 0, self.pos, self:Count()
    while i <= n and seen < Guide.LEVEL_AHEAD do
        local t = self:Step(i)
        if t and t.map and self:IsStop(t, i) then
            seen = seen + 1
            local dd = s.x and s.y and t.x and t.y and Geo.Distance(s.map, s.x, s.y, t.map, t.x, t.y)
            if dd then
                if dd <= yards then return true end
            elseif t.map == s.map then
                return true
            end
        end
        i = i + 1
    end
    return false
end

-- Marks step i (a `level>=N` step passed over) as waiting for its level; kept in the save for a /reload.
function Guide:LevelWait(i, s)
    self.levelWait = self.levelWait or {}
    if self.levelWait[i] then return end
    self.levelWait[i] = "near"
    self.save.levelWait = self.save.levelWait or {}
    self.save.levelWait[s.id] = true
end

-- Brings the waiting `level>=N` step i back as a background goal; once its quest is accepted, the quest's later
-- steps behind the current step come back too (backQuests, as for the quest giver check).
function Guide:LevelBack(i, s)
    for _, b in ipairs(self.bg) do if b == i then return end end
    self.bg[#self.bg + 1] = i
    self.levelBack = self.levelBack or {}
    self.levelBack[i] = true
    if s.type == "accept" and s.quest then
        self.backQuests = self.backQuests or {}
        self.backQuests[s.quest] = true
    end
end

-- A brought-back step the player has left far behind (more than LEVEL_LEAVE yards from them and the next stops)
-- stops riding along and waits again, so it shows when the route comes near it once more. One that dropped out of
-- the goals (going back past it) waits again too while it isn't done.
function Guide:LevelLeave()
    for i in pairs(self.levelBack) do
        local s = self:Step(i)
        local k
        for n, b in ipairs(self.bg) do if b == i then k = n break end end
        if not s then
            self.levelBack[i] = nil
        elseif not k then
            self.levelBack[i] = nil
            if self:IsStop(s, i) or self:CondLevelNeed(s) then self:LevelWait(i, s) end
        elseif not self:NearRoute(s, Guide.LEVEL_LEAVE) then
            table.remove(self.bg, k)
            self.levelBack[i] = nil
            self:LevelWait(i, s)
        end
    end
    if not next(self.levelBack) then self.levelBack = nil end
end

-- A quest passed over for its level isn't taken yet, so nothing of it can be done: its goals and hand-in, and the
-- quests that follow it, are passed over too. When the level is there and the giver is near, the route goes back to it
-- (Refresh) and walks on from there: what is done already is passed.
function Guide:WaitsForLevel(q, depth)
    if not self.levelWait or GS.InLog(q) or GS.IsDone(q) then return false end
    for _, i in ipairs(self:AcceptsOf()[q] or {}) do
        if self.levelWait[i] then return true end
    end
    depth = depth or 0
    if depth > Guide.CHAIN then return false end
    local req = ns.QuestReq and ns.QuestReq[q]
    for _, p in ipairs(self:PreMap()[q] or type(req) == "table" and req.pre or {}) do
        if self:WaitsForLevel(p, depth + 1) then return true end
    end
    return false
end

-- An accept step only its minimum level keeps back.
local function LowForAccept(self, s)
    return s.type == "accept" and s.minLevel ~= nil and s.quest ~= nil and not s.flags.optional
        and not self:Applicable(s) and self:Applicable(s, true) and not self:Skipped(s) and not self:Done(s)
end

local function Unwait(self, i)
    local v = self.levelWait[i]
    self.levelWait[i] = nil
    if v == "near" and self.save.levelWait then
        local s = self:Step(i)
        if s then self.save.levelWait[s.id] = nil end
        if not next(self.save.levelWait) then self.save.levelWait = nil end
    end
end

-- The quest ids this route uses (built once).
function Guide:RouteQuests()
    if self.routeQuests then return self.routeQuests end
    local set = {}
    for i = 1, self:Count() do
        local s = self:Step(i)
        if s and s.quest then set[s.quest] = true end
    end
    self.routeQuests = set
    return set
end

-- quest -> the indexes of its accept steps, in route order (built once; optimizer #1: CheckQuest no longer
-- walks back to step 1 on every refresh while a quest is missing)
function Guide:AcceptsOf()
    if self.acceptsOf then return self.acceptsOf end
    local map = {}
    for i = 1, self:Count() do
        local a = self:Step(i)
        if a and a.type == "accept" and a.quest then
            local l = map[a.quest] or {}
            l[#l + 1] = i
            map[a.quest] = l
        end
    end
    self.acceptsOf = map
    return map
end

-- NPC talk helper: quest -> { accept = {indexes}, turnin = {indexes} }, in route order (built once, like
-- AcceptsOf). Read only by UI\NpcHelper.lua.
function Guide:QuestSteps()
    if self.questSteps then return self.questSteps end
    local map = {}
    for i = 1, self:Count() do
        local s = self:Step(i)
        if s and s.quest and (s.type == "accept" or s.type == "turnin") then
            local e = map[s.quest] or { accept = {}, turnin = {} }
            local l = e[s.type]
            l[#l + 1] = i
            map[s.quest] = e
        end
    end
    self.questSteps = map
    return map
end

-- Quests in the log the route never uses (for the "quest log full" hint), sorted.
function Guide:UnneededLogQuests()
    local set, out = self:RouteQuests(), {}
    for id in pairs(GS.quests) do
        if not set[id] then out[#out + 1] = id end
    end
    table.sort(out)
    return out
end

function Guide:Done(step)
    local d = ST.Get(step.type).Done(step, self)
    if not d and step.overrideAst then d = Cd.Check(step.overrideAst, ns.Engine.ctx) end
    return d == true
end

-- The furthest step the guide has shown (0: not known yet).
function Guide:Far()
    local id = self.save.far
    return type(id) == "string" and self:IndexOf(self:Resolve(id)) or 0
end

-- The next stop after i that is still to do, up to the furthest step (that one when there is none).
function Guide:NextOpen(i, far)
    local a, c = self:Scan(), self.farSeen   -- (farSeen: only while Advance walks on, the next stop found)
    if c and c.from and i >= c.from and i < c.to then return c.to end
    local stop = far
    for j = i + 1, far - 1 do
        if a.has[j] and not a.bg[j] and not ST.Get(a.type[j]).travel then
            local s = self:Step(j)
            if self:Applicable(s) and not self:Skipped(s) and not self:Done(s) then stop = j break end
        end
    end
    if c then c.from, c.to = i, stop end
    return stop
end

-- A ship already taken, but the guide went back over the sea since: the next stop lies on the other side again.
function Guide:RideAgain(step, i)
    if step.type ~= "ride" or not self.reached[step.id] or not ns.Ride then return false end
    local far = self:Far()
    if i >= far then return false end
    local a, stop = self:Scan(), self:NextOpen(i, far)
    local dock, to, Geo = ns.Ride.Dock(step), ns.Ride.To(step), ns.Geo
    if not (dock and to and a.map[stop] and a.x[stop]) then return false end
    if Geo.PlayerDistance(a.map[stop], a.x[stop], a.y[stop]) or not Geo.PlayerDistance(dock.map, dock.x, dock.y)
        or not Geo.Distance(to.map, to.x, to.y, a.map[stop], a.x[stop], a.y[stop]) then return false end
    self.reached[step.id] = nil
    return true
end

-- Travel from before, after the guide went back for one quest: up to the furthest step it had reached, a walk or
-- flight only shows when something is still to do after it before that step. And a flight or hearthstone further on
-- that takes the player there from where they are now makes the ones before it needless.
local LONG = { fly = true, hearth = true, ride = true }
function Guide:OldTravel(i)
    local far = self:Far()
    if i >= far then return false end
    local a, stop = self:Scan(), self:NextOpen(i, far)
    if stop == far then
        -- nothing left before it: only a player on another continent still needs the way there
        if not (a.map[far] and a.x[far]) or ns.Geo.PlayerDistance(a.map[far], a.x[far], a.y[far]) ~= nil then return true end
    end
    local between = false
    for j = i + 1, stop - 1 do
        if a.has[j] and not a.bg[j] then
            if not ST.Get(a.type[j]).travel then
                between = true
            elseif between and LONG[a.type[j]] then
                local s = self:Step(j)
                if self:Applicable(s) and not self:Skipped(s) and (a.type[j] == "hearth"
                    or (a.map[j] and ns.Geo.PlayerDistance(a.map[j], a.x[j], a.y[j]) ~= nil)) then return true end
            end
        end
    end
    return false
end

-- A travel step whose target (leadsTo, or the next non-travel step) is already done.
function Guide:TravelDone(step, i)
    if not ST.Get(step.type).travel then return false end
    if self:OldTravel(i) then return true end
    local target
    if step.leadsTo then
        local j = self:IndexOf(step.leadsTo)
        target = j and self:Step(j)
    else
        local n = self:Count()
        -- background goals (whileUntil) and optional steps ride along: they are never what a walk leads to
        -- (fix: a walk followed by an already-done "as you go" goal skipped itself)
        for j = i + 1, n do
            local s = self:Step(j)
            if s and not ST.Get(s.type).travel and not s.whileUntil and not s.flags.optional then
                target = s
                break
            end
        end
    end
    if not target or not self:Applicable(target) then return false end
    return self:Done(target) and not (LONG[step.type] and not step.leadsTo and self:StillOver(i))
end

-- The quest behind a flight or ship is done already (taken on an earlier visit), but the next thing to do lies on
-- another continent: the way there is still needed. (A hearthstone before it works from anywhere.)
function Guide:StillOver(i)
    local a = self:Scan()
    for j = i + 1, self:Count() do
        if a.type[j] == "hearth" and not a.bg[j] then return false end
        if a.has[j] and not a.bg[j] and not ST.Get(a.type[j]).travel then
            local s = self:Step(j)
            if self:Applicable(s) and not self:Skipped(s) and not self:Done(s) then
                return a.map[j] and a.x[j] and ns.Geo.PlayerDistance(a.map[j], a.x[j], a.y[j]) == nil or false
            end
        end
    end
    return false
end

function Guide:IsStop(step, i)
    if not self:Applicable(step) or self:Skipped(step) then return false end
    if self:Done(step) and not self:RideAgain(step, i) then return false end
    return not self:TravelDone(step, i)
end

-- Travel side goals (hand-over): a background goal whose target is an objective step of the same quest isn't
-- due there; that step shows the same objectives at the right spot, so the goal just stops riding along.
-- Only when that step covers the goal's objectives (its obj list is empty = all, or holds each of the goal's;
-- the same rule as tools\packlib.lua Lib.Covers). Returns the target's index for such a goal, else nil.
local function Covers(t, s)
    local Pk = ns.Packs
    if Pk.Len(t.obj) == 0 then return true end
    if Pk.Len(s.obj) == 0 then return false end
    local have = {}
    for _, i in Pk.Each(t.obj) do have[i] = true end
    for _, i in Pk.Each(s.obj) do if not have[i] then return false end end
    return true
end

function Guide:HandOverAt(step)
    local u = step.whileUntil and step.quest and self:IndexOf(step.whileUntil)
    if not u then return nil end
    local t = self:Step(u)
    if t and t.type == "objective" and t.quest == step.quest and not t.whileUntil and Covers(t, step) then return u end
    return nil
end

-- True when a hand-over goal's target has been reached (it no longer shows).
function Guide:HandedOver(step)
    local u = self:HandOverAt(step)
    return u ~= nil and self.pos >= u
end

-- A background step waiting for the step `id` (it must be done there), or nil.
function Guide:WaitingFor(id)
    for _, b in ipairs(self.bg) do
        local s = self:Step(b)
        if s and s.whileUntil == id and self:IsStop(s, b) and not self:HandOverAt(s) then return b end
    end
end

-- ------------------------------------------------------------------ done ahead (2026-12-06 bug fix)
-- Players don't walk to the exact spot of every "go to" step or click every step the game can't confirm: they take
-- the next quest, learn the flight path, and expect the guide to follow. Steps "on the way" are passable: travel
-- (goto / fly / hearth / ride) and the ones the player ticks (getfp, sethearth, train, learn, note, useitem).
-- While the guide waits on a passable step (or on a picked step that was already done), the steps ahead up to and
-- including the first quest step not done yet are watched; when one of them turns done (the quest taken, handed in,
-- objectives done, the flight path learned ...) the guide moves on to it (and past it). Only a change seen while waiting counts,
-- so a step whose next quest was taken long before still shows once (reaching a "go to" spot ahead, the far end of a
-- boat ride ... counts too: the player went on). A level / grind step ahead ends the watch (TravelDone covers those).
Guide.AHEAD = 25        -- steps that apply looked at ahead of the current one, at most
Guide.AHEAD_RAW = 200   -- (other classes' / races' steps in between don't count, up to this many route steps)

local function Passable(s)
    local d = ST.Get(s.type)
    return d.travel == true or d.manualDone == true
end
Guide.Passable = Passable

local function QuestStep(s)
    local t = s.type
    return s.quest ~= nil and (t == "accept" or t == "turnin" or t == "objective" or t == "useitem")
end

-- An innkeeper, trainer or flight master you're standing close to, not done yet: a quest taken or handed in first at
-- the same place doesn't move the guide past it (it never came back, and every later hearthstone step was wrong).
Guide.HERE_NEAR = 150
local HERE = { sethearth = true, learn = true, train = true, getfp = true }
function Guide:HereFirst(s)
    if not (HERE[s.type] and s.map and s.x and s.y) or s.flags.optional or self:Done(s) then return false end
    local d = ns.Geo.PlayerDistance(s.map, s.x, s.y)
    return d ~= nil and d <= Guide.HERE_NEAR
end

-- Is the guide waiting on a step a later done step may move it past? (also used for the engine's event wiring)
function Guide:WatchesAhead()
    if self:Finished() then return false end
    local s = self:Step(self.pos)
    if not s or s.anyOrder then return false end
    if not self.pinned and self:HereFirst(s) then return false end
    if self.pinned then return self.pinDone or Passable(s) end
    return Passable(s)
end

-- The index of the step ahead the player has just done (the furthest one), or nil. Keeps what it saw in self.ahead.
function Guide:DoneAhead()
    if not self:WatchesAhead() then
        self.ahead = nil
        return nil
    end
    local i = self.pos
    local s = self:Step(i)
    local a = self.ahead
    if not (a and a.pos == i and a.id == s.id) then
        a = { pos = i, id = s.id, seen = {}, items = {} }   -- items: counted item ids ahead (the engine watches them)
        self.ahead = a
    end
    -- arrived at this step's own place: a later flight or hearthstone to the same place is done by it too,
    -- but the stops in between (a trainer, a shop) are still to do. The guide goes on to the next one as always.
    local landed = not QuestStep(s) and self:Done(s)
    -- a trainer, innkeeper or flight master still to do: walking over a later "go to" spot on the way there
    -- (the same street) doesn't move the guide past it, only a quest, a flight or a hearthstone does
    local stop = HERE[s.type] and not s.flags.optional and not self:Done(s)
    -- the person of the last quest step before this one: a quest they give right after a hand-in (often taken by itself)
    -- says nothing about the trainer or flight master the guide sends the player to in between
    local before
    if stop then
        for j = i - 1, math.max(1, i - Guide.AHEAD_RAW), -1 do
            local t = self:Step(j)
            if t and t.quest and t.npc and self:Applicable(t, true) then before = t.npc break end
        end
    end
    local hit, looked = nil, 0
    for j = i + 1, math.min(self:Count(), i + Guide.AHEAD_RAW) do
        local t = self:Step(j)
        if t and not t.flags.optional and not t.whileUntil and self:Applicable(t) and not self:Skipped(t) then
            looked = looked + 1
            if looked > Guide.AHEAD then break end
            local quest = QuestStep(t)
            if not quest and not Passable(t) then break end   -- level / grind / unknown: the watch ends
            if self:HereFirst(t) then break end
            if t.item then a.items[t.item] = true end
            -- (a set-hearth step ahead is never asked: "the bind changed while it showed" starts when it shows)
            if t.type ~= "sethearth" then
                local d = self:Done(t)
                if a.seen[j] == false and d and (quest or not landed)
                    and not (stop and (t.type == "goto" or t.type == "ride"
                        or t.type == "accept" and before ~= nil and t.npc == before)) then hit = j end
                a.seen[j] = d
                stop = stop or (HERE[t.type] and not d)
                if quest and not d then break end   -- (a quest step done already is passed by Advance anyway)
            end
        end
    end
    if hit then self.ahead = nil end
    return hit
end

-- ------------------------------------------------------------------ passed it (2026-12-11, arrival plan part 3)
-- The current step is a plain "go to" (no room / via / leaveArea, no quest) and you are already well on your way to
-- the next place: the next step that applies is a goto / ride (its spot is where you walk to; a flight's / hearth's
-- spot is the landing, never used) on the same continent and you are PASSED_GAIN yd nearer to it than this spot is.
-- Then this goto counts as reached (latched like an arrival). Never on a taxi, aboard or dead; never while picked.
Guide.PASSED_GAIN = 20
function Guide:PassedIt()
    if self.pinned or self:Finished() then return false end
    local s = self:Step(self.pos)
    -- (an any-order group picks its nearest step itself: never passed over here)
    if not (s and s.type == "goto" and not s.anyOrder and not s.room and not s.via and not s.flags.leaveArea
        and not s.quest and s.map and s.x and s.y) then return false end
    if self.reached[s.id] or GS.dead or GS.taxi or ns.Compat.OnTaxi() then return false end
    if ns.Ride and ns.Ride.OnBoard and ns.Ride.OnBoard(s) then return false end
    local n
    for j = self.pos + 1, math.min(self:Count(), self.pos + Guide.AHEAD_RAW) do
        local t = self:Step(j)
        if t and not t.flags.optional and not t.whileUntil and self:Applicable(t) and not self:Skipped(t) then
            n = t
            break
        end
    end
    if not (n and (n.type == "goto" or n.type == "ride") and not n.anyOrder and n.map and n.x and n.y) then return false end
    local Geo = ns.Geo
    local here = Geo.PlayerDistance(n.map, n.x, n.y)
    local this = Geo.Distance(s.map, s.x, s.y, n.map, n.x, n.y)
    if not (here and this) or here + Guide.PASSED_GAIN > this then return false end
    self.reached[s.id] = true
    return true
end

-- ------------------------------------------------------------------ moving
local AddOptional

local function AddBg(self, i)
    for _, b in ipairs(self.bg) do if b == i then return end end
    self.bg[#self.bg + 1] = i
end

-- Optional steps ride along as background goals; at most this many at once (the oldest drop out).
local MAX_OPTIONAL = 3
Guide.ITEM_BACK = 15   -- an optional item step this many steps back still comes back when the item shows up

-- An optional turn-in / objective step whose quest isn't in the log and isn't done (beta.8 fix: the book turn-ins
-- showed as "Optional:" lines to players who never got the book). It waits in the background list unseen and shows
-- once the quest is in the log; optional accept steps never wait like this. Same quest rule as CheckQuest.
function Guide:WaitsForQuest(s)
    local q = s and s.flags.optional and (s.type == "turnin" or s.type == "objective") and not s.item and s.quest
    return q and not GS.InLog(q) and not GS.IsDone(q) or false
end

function AddOptional(self, i)
    for _, b in ipairs(self.bg) do if b == i then return end end
    -- the cap counts only the optional goals that show (one waiting for its quest takes no place)
    local n = 0
    for _, b in ipairs(self.bg) do
        local s = self:Step(b)
        if s and s.flags.optional and not self:WaitsForQuest(s) then n = n + 1 end
    end
    if n >= MAX_OPTIONAL then
        for k, b in ipairs(self.bg) do
            local s = self:Step(b)
            if s and s.flags.optional and not self:WaitsForQuest(s) then table.remove(self.bg, k) break end
        end
    end
    self.bg[#self.bg + 1] = i
end

-- Any-order group (`anyOrder`): the first index of the run of steps sharing s.anyOrder around i.
function Guide:GroupStart(i)
    local s = self:Step(i)
    local g = s and s.anyOrder
    if not g then return i end
    while i > 1 do
        local p = self:Step(i - 1)
        if not p or p.anyOrder ~= g then break end
        i = i - 1
    end
    return i
end

-- Among the stops of the any-order run starting at i: the nearest one (route order without a position).
function Guide:PickInGroup(i)
    local first = self:Step(i)
    local g = first.anyOrder
    local n = self:Count()
    local best, bestD
    local j = i
    while j <= n do
        local s = self:Step(j)
        if not s or s.anyOrder ~= g then break end
        if self:IsStop(s, j) and not s.flags.optional then
            local d = (s.map and s.x and s.y) and ns.Geo.PlayerDistance(s.map, s.x, s.y) or nil
            if not best then
                best, bestD = j, d
            elseif d and (not bestD or d < bestD) then
                best, bestD = j, d
            end
        end
        j = j + 1
    end
    return best
end

function Guide:Advance()
    self.farSeen = {}
    self:WalkOn()
    self.farSeen = nil
end

function Guide:WalkOn()
    local n = self:Count()
    local i = self:GroupStart(self.pos)
    while i <= n do
        local s = self:Step(i)
        -- a step passed over only for its level comes back once the level is there (see Refresh)
        if s and LowForAccept(self, s) then
            self:LevelWait(i, s)
        elseif s and s.minLevel and not self:Applicable(s) and self:UnderLevel(s) and self:Applicable(s, true) then
            self.levelWait = self.levelWait or {}
            self.levelWait[i] = true
        elseif s and s.condAst and self:CondLevelNeed(s) and not self:Skipped(s) then
            self:LevelWait(i, s)   -- a `level>=N` step: back once the level is there and the route is near it
        end
        -- v0.2: an optional step for an item not in the bags yet (cond item=) comes back when it is
        if s and s.flags.optional and s.condAst and next(Cd.Items(s.condAst)) and not self:Applicable(s) then
            self.itemWait = self.itemWait or {}
            self.itemWait[i] = true
        end
        if s then
            if self:WaitingFor(s.id) then
                self.pos = i
                return
            end
            if self:IsStop(s, i) and not (s.quest and self:WaitsForLevel(s.quest)) then
                local untilIndex = s.whileUntil and self:IndexOf(s.whileUntil)
                if untilIndex and untilIndex > i then
                    AddBg(self, i)
                elseif s.flags.optional then
                    AddOptional(self, i)   -- never blocks the route
                elseif s.anyOrder then
                    self.pos = self:PickInGroup(i) or i
                    return
                else
                    self.pos = i
                    return
                end
            end
        end
        i = i + 1
    end
    self.pos = n + 1
end

function Guide:Finished() return self.pos > self:Count() end

-- The step to show now (a waiting background step first), or nil when the route is finished.
function Guide:Current()
    if self:Finished() then return nil end
    local s = self:Step(self.pos)
    if not s then return nil end
    if not self.pinned then
        local w = self:WaitingFor(s.id)
        if w then return self:Step(w) end
    end
    return s
end

function Guide:CurrentId()
    local s = self:Current()
    return s and s.id or nil
end

-- A background goal at index b is ahead of the position: at or after it, outside its any-order group. Such a goal
-- was picked up further ahead and never rides along (beta.11 fix: after going back, later steps' optional lines showed).
function Guide:Ahead(b)
    if b < self.pos then return false end
    local s, p = self:Step(b), self:Step(self.pos)
    return not (s and p and s.anyOrder and s.anyOrder == p.anyOrder)
end

-- Background goals shown next to the current step.
function Guide:Background()
    local out = {}
    for _, b in ipairs(self.bg) do
        local s = self:Step(b)
        if s and not self:Ahead(b) and self:IsStop(s, b) and not self:HandedOver(s) and not self:WaitsForQuest(s) then
            out[#out + 1] = s
        end
    end
    return out
end

-- The goals a walk to step i leaves behind (Load after a /reload, Rewind after going back): background goals whose
-- target is still ahead, optional steps not done from the last 15 steps, item and level waits.
function Guide:ScanBehind(i)
    for j = 1, i - 1 do
        local s = self:Step(j)
        local u = s and s.whileUntil and self:IndexOf(s.whileUntil)
        if u and u >= i and self:IsStop(s, j) and not self:HandedOver(s) then AddBg(self, j) end
        -- optional steps not done yet, from the last 15 steps
        if s and s.flags.optional and j >= i - 15 and self:IsStop(s, j) then AddOptional(self, j) end
        if s and s.flags.optional and j >= i - Guide.ITEM_BACK and s.condAst and next(Cd.Items(s.condAst))
            and not self:Applicable(s) then
            self.itemWait = self.itemWait or {}
            self.itemWait[j] = true
        end
        -- steps passed over for their level
        if s and LowForAccept(self, s) then
            self:LevelWait(j, s)
        elseif s and s.minLevel and not self:Applicable(s) and self:Applicable(s, true) then
            self.levelWait = self.levelWait or {}
            self.levelWait[j] = true
        elseif s and s.condAst and self:CondLevelNeed(s) and not self:Skipped(s) then
            self:LevelWait(j, s)
        end
    end
end

-- Level fix: the `level>=N` steps and the quests from index a to b the player is still short for wait for their level, as if the
-- walk had passed them (an Undo forward, a jump ahead by picking a step: the same as after a /reload).
function Guide:ScanLevel(a, b)
    for j = math.max(a, 1), math.min(b, self:Count()) do
        local s = self:Step(j)
        if s and (LowForAccept(self, s) or s.condAst and self:CondLevelNeed(s) and not self:Skipped(s)) then self:LevelWait(j, s) end
    end
end

-- Level fix: the waits kept in the save (a /reload): back in place by step id (renames followed).
function Guide:LoadLevelWaits()
    local ids = self.save.levelWait
    if not ids then return end
    local renamed
    for id in pairs(ids) do
        local new = type(id) == "string" and self:Resolve(id)
        local j = new and self:IndexOf(new)
        if j and new ~= id then
            renamed = renamed or {}
            renamed[new] = true
            ids[id] = nil
        end
        if j then
            self.levelWait = self.levelWait or {}
            if not self.levelWait[j] then self.levelWait[j] = "near" end
        else
            ids[id] = nil   -- a step gone from the route
        end
    end
    for id in pairs(renamed or {}) do ids[id] = true end
    if not next(ids) then self.save.levelWait = nil end
end

-- Going back (Back, picking an earlier step, Undo, an abandoned quest's accept step): the guide shows itself as it
-- would be at the new position. Goals picked up at or after it drop out and the ones a walk there leaves behind come
-- back. unskip: the steps this session's Next / Skip passed over from the new position up to the old one (from) are
-- un-skipped, so Next walks through them again; skips from earlier sessions and "not doing" stay.
function Guide:Rewind(from, unskip)
    local i = self.pos
    if type(from) ~= "number" or i >= from then return end
    for k = #self.bg, 1, -1 do
        if self:Ahead(self.bg[k]) then table.remove(self.bg, k) end
    end
    if unskip and self.passed then
        for j = i, math.min(from - 1, self:Count()) do
            local s = self:Step(j)
            if s and self.passed[s.id] then
                self.passed[s.id] = nil
                self.save.skips[s.id] = nil
                if self.save.done then self.save.done[s.id] = nil end
            end
        end
    end
    self:ScanBehind(i)
end

-- Next / Skip passed over step s this session (Rewind may un-skip it).
local function Passed(self, s)
    self.passed = self.passed or {}
    self.passed[s.id] = true
end

function Guide:Store()
    local id = self:CurrentId()
    self.save.current = id
    self.save.pin = self.pinned and id or nil
    if id and self.pos > self:Far() then self.save.far = id end
    -- (the last step of the route as it is now: a later version can be longer)
    local last = self:Finished() and self:Step(self:Count())
    self.save.finished = last and last.id or nil
end

-- First refresh after opening: restore the saved position (following renames).
function Guide:Load()
    self.needsLoad = false
    self:LoadLevelWaits()
    local ren = self.header.renamedSteps
    if type(ren) == "table" then
        for old in pairs(ren) do
            if self.save.skips[old] then self.save.skips[self:Resolve(old)] = true end
        end
    end
    local cur = self.save.current and self:Resolve(self.save.current)
    local i = cur and self:IndexOf(cur)
    if i then
        self.pos = i
        if self.save.pin and self:Resolve(self.save.pin) == cur then
            self.pinned = true
            self.pinDone = self:Done(self:Step(i))
        end
        -- background goals left behind before the saved position
        self:ScanBehind(i)
        -- v0.3 B1: started at the player's level: route quests in the log come along from behind the start spot
        if self.save.startAt then self:StartBack() end
    elseif self.save.finished then
        -- a finished route stays finished after /reload, also when it was finished by picking the
        -- last step and pressing Next (no current step is saved then)
        -- and one that has become longer since goes on after its old end (older saves hold only `true`: then the
        -- pack's `oldEnd` names it)
        local last = self.save.finished
        if type(last) ~= "string" then last = self.header.oldEnd end
        self.pos = (last and self:IndexOf(self:Resolve(last)) or self:Count()) + 1
    else
        self.pos = 1
    end
end

-- What is still to do, behind the current step, for quest q: in the log its first open goal, or its hand-in once the
-- game calls it ready; not taken, what must come before it, else its accept step. Never an optional or handed over
-- step: those don't hold the route. -> index or nil
function Guide:OpenBehind(q, depth)
    if GS.IsDone(q) then return nil end
    depth = depth or 0
    local e, want = GS.Quest(q), "accept"
    if e then
        want = e.complete and "turnin" or "objective"
    else
        for _, p in ipairs(depth < 10 and self:PreMap()[q] or {}) do
            local j = self:OpenBehind(p, depth + 1)
            if j then return j end
        end
    end
    local a = self:Scan()
    for i = 1, math.min(self.pos - 1, a.count) do
        if a.quest[i] == q and a.type[i] == want then
            local s = self:Step(i)
            if s and not s.flags.optional and self:IsStop(s, i) and not self:HandedOver(s) then return i end
        end
    end
end

-- The current step can't be done before something behind it: a hand-in with its goal still open, or a quest that
-- follows one not handed in yet. That happens when a quest is given up and taken again further on. -> index or nil
function Guide:NeedsBehind(s)
    local q = s.quest
    if not q or s.index ~= self.pos then return nil end
    if s.type == "turnin" then
        local e = GS.Quest(q)
        return e and not e.complete and self:OpenBehind(q) or nil
    elseif s.type == "accept" and not GS.InLog(q) then
        for _, p in ipairs(self:PreMap()[q] or {}) do
            local j = self:OpenBehind(p)
            if j then return j end
        end
    end
end

-- The quest the current step needs is gone (abandoned): back to its accept step, if there is one.
function Guide:CheckQuest(depth)
    self.status = nil
    local s = self:Current()
    if not s then return end
    local behind = self:NeedsBehind(s)
    if behind then
        local from = self.pos
        self.pos, self.pinned = behind, false
        self:Rewind(from)
        return
    end
    local q = s.quest
    if q and (s.type == "objective" or s.type == "turnin") and not s.item and not GS.InLog(q) and not GS.IsDone(q) then
        -- v0.3 C8 lost quests (Engine\LostQuest.lua): "back" = the jump below (its quest giver is near), "held" =
        -- left out or asked (passed over: move on), "wait" = a hand-in may still come; nil = as before
        local how = ns.Lost and ns.Lost.OnMissing(self, q)
        if how == "wait" then return end
        if how == "held" then
            self:Advance()
            return
        end
        -- the nearest usable accept step before this one (same answer and order as walking back)
        local list = self:AcceptsOf()[q]
        for k = list and #list or 0, 1, -1 do
            local j = list[k]
            if j < s.index then
                local a = self:Step(j)
                if a and self:Applicable(a) and not self:Skipped(a) then
                    local from = self.pos
                    self.pos, self.pinned = j, false
                    self:Rewind(from)
                    -- (that quest may need one before it: look once more from there)
                    if (depth or 0) < 1 then self:CheckQuest(1) end
                    return
                end
            end
        end
        self.status = "missing"
    elseif s.type == "accept" and not GS.InLog(s.quest or 0) then
        local max = GS.LogMax()
        if max and GS.LogCount() >= max then self.status = "logfull" end
    end
end

-- Re-evaluates; returns true when the current step changed. The bookkeeping (goals, level / item waits) is here; what
-- comes next is decided by the live brain (Engine\Brain.lua Brain.Decide, today's rules unchanged).
function Guide:Refresh()
    local loaded = self.needsLoad
    if loaded then self:Load() end
    local before = self:CurrentId()
    local Brain = ns.Brain
    if loaded then
        if before then Brain.Note(self, nil, before, "load") end
    elseif self.brainShown ~= before then
        -- (decision log) the shown step changed since the last note without a move: Current() is live, so a
        -- background goal done or come due shows another step at once
        Brain.Note(self, self.brainShown, before, "goal")
    end
    -- drop finished background goals
    for k = #self.bg, 1, -1 do
        local s = self:Step(self.bg[k])
        if not s or not self:IsStop(s, self.bg[k]) or self:HandedOver(s)
            or (self:WaitsForQuest(s) and self.bg[k] < self.pos - Guide.ITEM_BACK) then   -- waited too far back
            table.remove(self.bg, k)
        end
    end
    -- v0.2: steps passed over for their level: once the level is there they are background goals
    -- (or the current step when the route had run out)
    if self.levelBack then self:LevelLeave() end
    if self.levelWait then
        for i, how in pairs(self.levelWait) do
            local s = self:Step(i)
            if not s then
                Unwait(self, i)
            elseif how == "near" then
                -- level fix: a `level>=N` step behind comes back once it applies and the route is near it (kept
                -- while it is ahead again after going back: the walk meets it, an Undo forward keeps it)
                if i < self.pos and self:Applicable(s) then
                    if not self:IsStop(s, i) then
                        Unwait(self, i)
                    elseif (s.type == "accept" or GS.InLog(s.quest)) and self:NearRoute(s, Guide.LEVEL_NEAR) then
                        Unwait(self, i)
                        if self.pos > self:Count() or s.minLevel then
                            self.pos, self.pinned = math.min(i, self.pos), false
                        else
                            self:LevelBack(i, s)
                        end
                    end
                elseif i < self.pos and not s.minLevel and not self:CondLevelNeed(s) then
                    Unwait(self, i)   -- not doing it any more, or a higher level doesn't help now
                end
            elseif i >= self.pos then
                self.levelWait[i] = nil
            elseif self:Applicable(s) then
                self.levelWait[i] = nil
                if self:IsStop(s, i) then
                    if self.pos > self:Count() then self.pos = i else AddBg(self, i) end
                end
            end
        end
    end
    -- v0.2: optional item steps passed over (cond item=): once the item is in the bags they ride along
    -- as background goals; only the last ITEM_BACK steps are kept waiting
    if self.itemWait then
        for i in pairs(self.itemWait) do
            local s = self:Step(i)
            if not s or i >= self.pos or i < self.pos - Guide.ITEM_BACK then
                self.itemWait[i] = nil
            elseif self:Applicable(s) then
                self.itemWait[i] = nil
                if self:IsStop(s, i) then AddOptional(self, i) end
            end
        end
        if not next(self.itemWait) then self.itemWait = nil end
    end
    -- quest giver check: a quest brought back (BringBack) and now accepted: its objective / turn-in steps behind
    -- the current step ride along as background goals
    if self.backQuests then
        local a
        for q in pairs(self.backQuests) do
            if GS.InLog(q) then
                self.backQuests[q] = nil
                -- (v0.3 B1: from the Scan arrays, so a start far into a route doesn't decode every step behind it)
                a = a or self:Scan()
                for i = 1, math.min(self.pos - 1, a.count) do
                    if a.quest[i] == q and a.type[i] ~= "accept" then
                        local s = self:Step(i)
                        if s and self:IsStop(s, i) then AddBg(self, i) end
                    end
                end
            elseif GS.IsDone(q) then
                self.backQuests[q] = nil
            end
        end
        if not next(self.backQuests) then self.backQuests = nil end
    end
    local wasPinned = self.pinned
    if self.pinned then
        local s = self:Step(self.pos)
        if not s or (not self.pinDone and self:Done(s)) then self.pinned = false end
    end
    -- what's next (the live brain; until 2026-12-12 these rules were written out here, in the same order):
    -- a step ahead done while waiting on the way there (DoneAhead), a goto passed on the way (PassedIt), the quest
    -- gone (CheckQuest), on to the next stop (Advance), a step ahead done seen from the new position (DoneAhead again)
    local why = Brain.Decide(self)
    self:Store()
    local after = self:CurrentId()
    if before ~= after then
        Brain.Note(self, before, after, why or (wasPinned and not self.pinned and "unpin") or "goal")
    end
    self.brainShown = after
    return before ~= after
end

-- ------------------------------------------------------------------ the player's actions
function Guide:Skip(id)
    local s
    if id ~= nil then
        local i = self:IndexOf(self:Resolve(id))
        if not i then return false end   -- unknown id: nothing changes
        s = self:Step(i)
    else
        s = self:Current()
    end
    if not s then return false end
    self.save.skips[s.id] = true
    Passed(self, s)
    if self.pinned and s.index == self.pos then self.pinned = false end
    self:Advance()
    self:Store()
    return true
end

-- keep (E.Auto: the guide itself goes back for a lost quest): what was done or skipped by hand since then stays so.
function Guide:SetCurrent(id, keep)
    local i = self:IndexOf(self:Resolve(id))
    if not i then return false end
    local s = self:Step(i)
    self.save.skips[s.id] = nil
    if self.save.done then self.save.done[s.id] = nil end
    local from = self.pos
    self.pos, self.pinned, self.pinDone = i, true, self:Done(s)
    self:Rewind(from, not keep)   -- picked (or Back to) an earlier step: the guide as it is there (beta.11 fix)
    if i > from then self:ScanLevel(from, i - 1) end   -- level fix: a jump ahead, as a /reload would see it
    self:Store()
    return true
end

-- Back to the step before the current one (done or not); it stays pinned until Next.
function Guide:Back()
    local cur = self:Current()
    local from = cur and cur.index or (self:Count() + 1)
    for j = from - 1, 1, -1 do
        local s = self:Step(j)
        if s and self:Applicable(s) then return self:SetCurrent(s.id) end
    end
    return false
end

-- Moves on from the current step: a step that isn't done is marked skipped.
function Guide:Next()
    local cur = self:Current()
    if not cur then return false end
    if not self:Done(cur) then
        if ST.Get(cur.type).manualDone then
            -- steps the game can't confirm: "next" means the player did it
            self.save.done = self.save.done or {}
            self.save.done[cur.id] = true
        else
            self.save.skips[cur.id] = true
        end
        Passed(self, cur)
    end
    if cur.index == self.pos then self.pos = self.pos + 1 end
    self.pinned = false
    self:Advance()
    self:Store()
    return true
end

-- ------------------------------------------------------------------ detours (guide stack)
-- steps: plain step tables; their ids become "<kind>:<id>:<n>" so they never clash with route ids.
function Guide:PushDetour(kind, id, steps, entry)
    local list = {}
    for n, s in ipairs(steps) do
        local c = {}
        for k, v in pairs(s) do c[k] = v end
        c.id = kind .. ":" .. id .. ":" .. n
        list[n] = c
    end
    local route = P.MakeRoute(kind .. ":" .. id, list)
    if not entry then
        entry = { kind = kind, id = id, skips = {} }
        self.save.stack[#self.save.stack + 1] = entry
    end
    local child = Guide.New(self.key .. ">" .. kind .. ":" .. id, route, entry)
    child.parent = self
    self.child = child
    return child
end

function Guide:PopDetour()
    local stack = self.save.stack
    if self.child then
        for k = #stack, 1, -1 do
            if stack[k] == self.child.save then table.remove(stack, k) break end
        end
    end
    self.child = nil
end

-- The guide whose step is shown (the deepest detour).
function Guide:Top()
    local g = self
    while g.child do g = g.child end
    return g
end

-- Refreshes the detour chain; a finished detour pops back to its parent.
function Guide:RefreshTree()
    local changed = false
    if self.child then
        if self.child:RefreshTree() then changed = true end
        if self.child:Finished() then
            self:PopDetour()
            changed = true
        end
    end
    if not self.child then
        if self:Refresh() then changed = true end
    end
    return changed
end

-- ------------------------------------------------------------------ text
-- The step's text in the chosen language with {quest} etc. filled in. wrap(field, value) may decorate
-- the filled values (the window colours quest names); plain text without it.
function Guide:Text(step, wrap)
    local L = ns.L
    -- (live brain S2) a class train step names what is waiting and what the money pays for, live
    if step.type == "train" and ns.Training then
        local live = ns.Training.Text(step)
        if live then return live end
    end
    local text = (ns.Locale.code == "daDK" and step.da) or step.text
    if not text then text = L[ST.Get(step.type).text] end
    if text:find("{", 1, true) then
        local qname = step.quest and ns.Names.Quest(step.quest, step.qname) or nil
        local fields = { quest = qname, level = step.level, count = step.count }
        if wrap then
            for k, v in pairs(fields) do fields[k] = wrap(k, v) end
        end
        text = ns.U.Fill(text, fields)
        -- {item:<id>} (beta.9 item pictures): the item's name; the window's wrap turns it into its icon + link
        if text:find("{item:", 1, true) then
            text = text:gsub("{item:(%d+)}", function(id)
                id = tonumber(id)
                local II = ns.ItemIcons
                local name = II and II.Token(id) or ns.L.ITEM_FALLBACK
                if wrap then return wrap("item", name, id) or name end
                return name
            end)
        end
    end
    return text
end
