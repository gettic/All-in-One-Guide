-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- v0.3 C8 lost quests: a route quest that left the log (abandoned, vanished) or failed (escort, timer). The guide
-- decides by itself (the end-goal rule) and says so in one line with Undo:
--   * abandoned by the player (not failed)      -> left out at once ("not doing"), Undo brings it back
--   * no accept step / an item start that can't come again -> skipped
--   * its quest giver is near (Guide:NearRoute)  -> back for it (current step: the accept step; else a goal)
--   * far and little XP (chain < SMALL of the level, no must-do quest on it) -> skipped
--   * far and a lot of XP                        -> asks "Go back / Skip it"; the route goes on meanwhile and it
--     skips by itself after ASK_STEPS more steps or in another zone
-- A quest taken again anyway brings its steps back. Route logic only: it never calls a quest-log function (it
-- only hooks C_QuestLog.SetAbandonQuest to tell "you abandoned it" from "it vanished"; tos).
--   ns.Lost.On() / Held(q) / Decide(top, q, why) / OnMissing(top, q) (from Guide:CheckQuest) / GoBack(q) / SkipIt(q)
--   saved: char module "lost" { held = { [q] = { why, at, key, pos, map } }, auto = { [q] = guide key } }
--   why: "a" abandoned by hand, "v" vanished, "f" failed (escort / event), "t" timed out
local _, ns = ...
local Co, GS = ns.Compat, ns.GameState
local FEATURE = "lostquest"

local LQ = { CONFIRM = 1, ABANDON_GAP = 10, NEAR = 200, SMALL = 0.08, SMALL_SPEED = 0.15, ASK_STEPS = 15, CAP = 50,
    any = false, abandonAt = {}, removedAt = {}, failed = {}, keep = {}, mem = { held = {}, auto = {}, log = {}, failed = {} },
    stats = { lost = 0, back = 0, skip = 0, ask = 0, left = 0, undo = 0 } }
ns.Lost = LQ
LQ.ST = { back = 1, skip = 2, ask = 3 }   -- the recorder's numbers

function LQ.On()
    return ns.Settings.Get("lostQuest") == true and ns.Feature.IsOn(FEATURE) and not ns.safeMode
end

-- ------------------------------------------------------------------ saved state
local function Saved(create)
    local root = ns.DB.char
    if not root or type(root.modules) ~= "table" or ns.DB.readOnly.char or ns.safeMode then return LQ.mem end
    local m = root.modules.lost
    if type(m) ~= "table" then
        if not create then return nil end
        m = ns.DB.Module("lost", "char", 1)
    end
    if type(m.held) ~= "table" then m.held = {} end
    if type(m.auto) ~= "table" then m.auto = {} end
    if type(m.log) ~= "table" then m.log = {} end
    if type(m.failed) ~= "table" then m.failed = {} end   -- failed quests already handled (kept over /reload)
    return m
end
LQ.Saved = Saved

-- Only a quest that really was in the log can be lost (never one the route just hasn't taken yet): seen in the log
-- this session, or saved as in the log last session (module "lost".log: route quests only).
function LQ.WasInLog(q)
    if LQ.seen and LQ.seen[q] then return true end
    local m = Saved(false)
    return m ~= nil and m.log[q] == true
end

local function Recount()
    local m = Saved(false)
    LQ.any = m ~= nil and next(m.held) ~= nil
end

-- Waiting for the player's pick (ask): its steps are passed over meanwhile (Guide:Skipped, reason "lost").
function LQ.Held(q)
    if not LQ.any then return false end
    local m = Saved(false)
    return m ~= nil and type(m.held[q]) == "table"
end

local function Guides()
    local out = {}
    for _, g in pairs(ns.Engine.guides or {}) do out[#out + 1] = g:Top() end
    return out
end

local function GuideByKey(key)
    for _, top in ipairs(Guides()) do if top.key == key then return top end end
end

local function Name(top, q)
    local list = top and top:AcceptsOf()[q]
    local s = list and top:Step(list[1])
    return ns.Names.Quest(q, (s and ns.U.Plain(top:Text(s))) or ("#" .. q))
end

-- ------------------------------------------------------------------ deciding
-- The XP of q and every route quest that follows it (through `pre`), from the turn-in steps' `xp`, and whether a
-- must-do quest (ns.MustDo, none yet) is in that chain.
function LQ.ChainXP(top, q)
    local seen, total, must = {}, 0, false
    local pm = top:PreMap()
    local function Add(x, d)
        if seen[x] or d > 10 then return end
        seen[x] = true
        if type(ns.MustDo) == "table" and ns.MustDo[x] then must = true end
        local e = top:QuestSteps()[x]
        for _, i in ipairs(e and e.turnin or {}) do
            local s = top:Step(i)
            if s and type(s.xp) == "number" then total = total + s.xp break end
        end
        for f, list in pairs(pm) do
            for _, p in ipairs(list) do
                if p == x and not GS.IsDone(f) then Add(f, d + 1) end
            end
        end
    end
    Add(q, 0)
    return total, must
end

-- The accept step to take q again: the latest usable one behind the current step, else the first one ahead.
function LQ.AcceptFor(top, q)
    local list = top:AcceptsOf()[q]
    local ahead
    for k = list and #list or 0, 1, -1 do
        local j = list[k]
        local a = top:Step(j)
        if a and top:Applicable(a) and not top.save.skips[a.id] then
            if j < top.pos then return j, a end
            ahead = ahead or j
        end
    end
    if ahead then return ahead, top:Step(ahead) end
end

local function ItemOf(a)
    if a.item then return a.item end
    if a.from == "item" and a.condAst then
        local set = {}
        ns.Conditions.Items(a.condAst, set)
        return (next(set))
    end
end

-- What to do about lost quest q on guide top: { dec = "back" / "skip" / "ask" / "none", reason, index, step,
-- yards, xp, item }. Pure: changes nothing.
function LQ.Decide(top, q, why)
    local d = { q = q, why = why, xp = 0 }
    if why == "a" then d.dec, d.reason = "skip", "LEFT" return d end
    local j, a = LQ.AcceptFor(top, q)
    if not j then d.dec, d.reason = "skip", "NOWAY" return d end
    d.index, d.step = j, a
    if j >= top.pos then d.dec = "none" return d end   -- the route still gets there: nothing to do
    d.xp = LQ.ChainXP(top, q)
    if a.map and a.x and a.y then d.yards = ns.Geo.PlayerDistance(a.map, a.x, a.y) end
    if LQ.keep[q] then d.dec, d.reason = "back", "BACK" return d end   -- the player undid a skip of it
    local item = ItemOf(a)
    if item then
        if (Co.ItemCount(item) or 0) > 0 then d.dec, d.reason, d.item = "back", "BACK", item return d end
        local qi = type(ns.QuestItems) == "table" and ns.QuestItems[item]
        if not (type(qi) == "table" and qi.again) then d.dec, d.reason = "skip", "NOWAY" return d end
    elseif top:NearRoute(a, LQ.NEAR) or (a.map and a.x and a.y and d.yards == nil) then
        -- near, or where you are isn't known (no map position): back for it, as the guide always did
        d.dec, d.reason = "back", "BACK"
        return d
    end
    local _, must = LQ.ChainXP(top, q)
    local max = GS.xpMax
    local small = (top.header and top.header.mode == "speedrun") and LQ.SMALL_SPEED or LQ.SMALL
    if d.xp > 0 and type(max) == "number" and max > 0 and d.xp < small * max and not must then
        d.dec, d.reason = "skip", "SKIP"
    else
        d.dec, d.reason = "ask", "ASK"
    end
    return d
end

-- ------------------------------------------------------------------ lines
local function Fire(...)
    local G = ns.Gather
    if G and G.Fire then ns.Errors.Call("gather", G.Fire, ...) end
end

local function Why(reason)
    local L = ns.L
    return ({ BACK = L.LOST_WHY_BACK, SKIP = L.LOST_WHY_SKIP, LEFT = L.LOST_WHY_LEFT, ASK = L.LOST_WHY_ASK,
        NOWAY = L.LOST_WHY_NOWAY })[reason]
end

local function Text(top, d, failedInLog)
    local L, U = ns.L, ns.U
    local name = Name(top, d.q)
    if d.dec == "back" then
        if failedInLog then return U.Fill(L.LOST_BACK_FAILED, { quest = name }) end
        if d.item then
            local iname = ns.ItemIcons and ns.ItemIcons.Name and ns.ItemIcons.Name(d.item) or ("#" .. d.item)
            return U.Fill(L.LOST_USE_ITEM, { item = iname })
        end
        local dist = d.yards and (" (" .. ns.Locale.Distance(d.yards) .. ")") or ""
        return U.Fill(L.LOST_BACK, { quest = name, dist = dist })
    end
    if d.reason == "LEFT" then return U.Fill(L.LOST_LEFT_OUT, { quest = name }) end
    return U.Fill(L.LOST_SKIPPED, { quest = name })
end

-- Undo of a skip = go back for it after all (the decider then keeps "back" for this quest this session).
local function AfterSkipUndo(q, why)
    return function(g)
        LQ.keep[q] = true
        LQ.stats.undo = LQ.stats.undo + 1
        local m = Saved(false)
        if m then m.auto[q] = nil end
        Fire("lostUndo", q, why)
        if not g or GS.InLog(q) then return end
        local j, a = LQ.AcceptFor(g, q)
        if not (j and a and j < g.pos) then return end
        local cur = g:Current()
        if cur and cur.quest == q then
            g:SetCurrent(a.id)   -- on its step: back to the accept step at once
        else
            g:BringBack(q, function() return true end)
        end
    end
end
-- Undo of a back = leave it out instead.
local function AfterBackUndo(q, why)
    return function(g)
        LQ.stats.undo = LQ.stats.undo + 1
        Fire("lostUndo", q, why)
        if g then
            g.save.notDoing = g.save.notDoing or {}
            g.save.notDoing[q] = true
            g:Advance()
            g:Store()
        end
    end
end

local function AskNotice(top, q, d)
    local Nt, L = ns.Notice, ns.L
    if not Nt then return end
    Nt.Push({ id = "lost:" .. q, kind = "tip", source = "lostquest", priority = 50, icon = "notice.tip",
        text = ns.U.Fill(L.LOST_ASK, { quest = Name(top, q), xp = ns.Locale.BigNumber(d.xp or 0) }),
        why = Why("ASK"),
        button = { text = L.LOST_GO_BACK, fn = function() ns.Errors.Call(FEATURE, LQ.GoBack, q) end },
        menu = { { text = L.LOST_SKIP_IT, fn = function() ns.Errors.Call(FEATURE, LQ.SkipIt, q) end } } })
end

local function Hold(top, q, d)
    local m = Saved(true)
    local n = 0
    for _ in pairs(m.held) do n = n + 1 end
    if n >= LQ.CAP then return false end
    m.held[q] = { why = d.why, at = Co.ServerTime() or 0, key = top.key, pos = top.pos, map = Co.PlayerMap() }
    LQ.any = true
    Co.After(0, function() ns.Errors.Call(FEATURE, AskNotice, top, q, d) end)   -- (may be inside a refresh)
    return true
end

local function Count(d)
    LQ.stats[d.reason == "LEFT" and "left" or d.dec] = (LQ.stats[d.reason == "LEFT" and "left" or d.dec] or 0) + 1
    Fire("lost", d.q, d.why, LQ.ST[d.dec], d.xp, d.yards)
end

-- ------------------------------------------------------------------ applying
-- From Guide:CheckQuest (inside a refresh: only direct state changes, the line comes a frame later). The current
-- step's quest q is gone. Returns "back" (CheckQuest jumps to the accept step), "held" (left out / asked: advance),
-- "wait" (a hand-in may still come) or nil (not ours: CheckQuest does what it did before).
function LQ.OnMissing(top, q)
    if not LQ.On() then return nil end
    local t = LQ.removedAt[q]
    local now = Co.Now()
    if t and now and now - t <= LQ.CONFIRM + 0.5 then return "wait" end
    if LQ.Held(q) then return "held" end
    if not LQ.WasInLog(q) then return nil end   -- never taken: not lost (the old "missing" case)
    local why = LQ.failed[q] and "f" or "v"
    local d = LQ.Decide(top, q, why)
    if d.dec == "none" then return nil end
    Count(d)
    local snap = top:Snapshot()
    if d.dec == "back" then
        local text = Text(top, d)
        Co.After(0, function()
            ns.Errors.Call(FEATURE, ns.Engine.UndoLine, text, { guide = top, snap = snap, after = AfterBackUndo(q, why) },
                { source = "lostquest", why = Why(d.reason) })
        end)
        return "back"
    end
    if d.dec == "skip" then
        top.save.notDoing = top.save.notDoing or {}
        top.save.notDoing[q] = true
        Saved(true).auto[q] = top.key
        local text = Text(top, d)
        Co.After(0, function()
            ns.Errors.Call(FEATURE, ns.Engine.UndoLine, text, { guide = top, snap = snap, after = AfterSkipUndo(q, why) },
                { source = "lostquest", why = Why(d.reason) })
        end)
        return "held"
    end
    if Hold(top, q, d) then return "held" end
    return nil
end

-- Is q still something this guide expects (a route quest it isn't leaving out already)?
local function Relevant(top, q)
    if not top:RouteQuests()[q] or GS.IsDone(q) then return false end
    if top.save.notDoing and top:Dropped(q) then return false end
    return not LQ.Held(q)
end

-- After an event (outside a refresh): decide and apply on every open guide that has q.
function LQ.Lost(q, why)
    if not LQ.On() then return false end
    local changed = false
    local failedInLog = GS.InLog(q)
    for _, top in ipairs(Guides()) do
        if Relevant(top, q) then
            local d = LQ.Decide(top, q, why)
            local cur = top:Current()
            if d.dec ~= "none" then
                Count(d)
                local E = ns.Engine
                if d.dec == "skip" then
                    if E.Auto(top, "NotDoing", q, Text(top, d), { source = "lostquest", why = Why(d.reason),
                        after = AfterSkipUndo(q, why) }) then
                        Saved(true).auto[q] = top.key
                        changed = true
                    end
                elseif d.dec == "back" then
                    local text = Text(top, d, failedInLog)
                    local opts = { source = "lostquest", why = Why(d.reason), after = AfterBackUndo(q, why) }
                    if not failedInLog and cur and cur.quest == q and d.step then
                        if E.Auto(top, "SetCurrent", d.step.id, text, opts) then changed = true end
                    else
                        local snap = top:Snapshot()
                        if not failedInLog then top:BringBack(q, function() return true end) end
                        E.UndoLine(text, { guide = top, snap = snap, after = opts.after }, opts)
                        changed = true
                    end
                elseif d.dec == "ask" then
                    if Hold(top, q, d) then
                        -- a picked (pinned) step of it doesn't hold the route while asking
                        if top.pinned and cur and cur.quest == q then top.pinned = false end
                        changed = true
                    end
                end
            end
        end
    end
    if changed then
        Recount()
        ns.Engine.RefreshAll()
        local g = ns.Engine.Focused()
        if g then ns.Bus.Fire("StepChanged", g) end
    end
    return changed
end

-- The player's picks on the ask line.
local function Unhold(q)
    local m = Saved(false)
    local e = m and m.held[q]
    if m then m.held[q] = nil end
    if ns.Notice then ns.Notice.Remove("lost:" .. q) end
    Recount()
    return e
end

function LQ.GoBack(q)
    local e = Unhold(q)
    local top = e and GuideByKey(e.key)
    if not top then return false end
    Fire("lost", q, e.why, LQ.ST.back)
    local j, a = LQ.AcceptFor(top, q)
    if j and a and j < top.pos and not GS.InLog(q) then
        return ns.Engine.Auto(top, "SetCurrent", a.id, nil)
    end
    ns.Engine.RefreshAll()
    return true
end

function LQ.SkipIt(q, auto)
    local e = Unhold(q)
    local top = e and GuideByKey(e.key)
    if not top then return false end
    Fire("lost", q, e.why, LQ.ST.skip)
    if auto then LQ.stats.skip = LQ.stats.skip + 1 end
    local d = { q = q, dec = "skip", reason = "SKIP" }
    local ok = ns.Engine.Auto(top, "NotDoing", q, Text(top, d), { source = "lostquest", why = Why("SKIP"),
        after = AfterSkipUndo(q, e.why) })
    if ok then Saved(true).auto[q] = top.key end
    return ok
end

-- An unanswered ask decides by itself: ASK_STEPS steps further on, or in another zone.
local function CheckAsks()
    local m = Saved(false)
    if not (m and next(m.held)) then return end
    -- the player went to one of its steps themselves (Back, picked it): that's their "Go back"
    local chosen = {}
    for _, top in ipairs(Guides()) do
        local s = top:Current()
        local q = s and s.quest
        if q and m.held[q] and not chosen[q] then
            chosen[q] = true
            Co.After(0, function()
                ns.Errors.Call(FEATURE, function() if LQ.Held(q) then LQ.GoBack(q) end end)
            end)
        end
    end
    local map = Co.PlayerMap()
    local list = {}
    for q, e in pairs(m.held) do
        local top = GuideByKey(e.key)
        if not chosen[q] and (not top or (type(e.pos) == "number" and top.pos - e.pos >= LQ.ASK_STEPS)
            or (map and e.map and map ~= e.map)) then
            list[#list + 1] = q
        end
    end
    table.sort(list)
    for _, q in ipairs(list) do LQ.SkipIt(q, true) end
end
LQ.CheckAsks = CheckAsks

-- ------------------------------------------------------------------ events
local function TimedQuest(q)
    for _, top in ipairs(Guides()) do
        local e = top:QuestSteps()[q]
        for _, i in ipairs(e and e.accept or {}) do
            local s = top:Step(i)
            if s and s.timeLimit then return true end
        end
    end
    return ns.Waits and ns.Waits.Running and ns.Waits.Running()[q] ~= nil or false
end

function LQ.OnRemoved(q)
    q = Co.Num(q)
    if not q or not LQ.On() then return end
    local now = Co.Now()
    LQ.removedAt[q] = now
    local t = LQ.abandonAt[q]
    local byHand = t and now and now - t <= LQ.ABANDON_GAP
    LQ.abandonAt[q] = nil
    Co.After(LQ.CONFIRM, function()
        ns.Errors.Call(FEATURE, function()
            LQ.removedAt[q] = nil
            if GS.InLog(q) then return end   -- back already
            local m = Saved(false)
            if m then m.log[q], m.failed[q] = nil, nil end
            if GS.IsDone(q) then return end   -- handed in
            local why = LQ.failed[q] and "f" or (byHand and "a") or "v"
            LQ.Lost(q, why)
        end)
    end)
end

local function OnQuests(_, diff)
    if type(diff) ~= "table" or not LQ.On() then return end
    local m = Saved(false)
    local any = false
    LQ.seen = LQ.seen or {}
    for q in pairs(diff) do
        local back = false
        if type(q) == "number" then
            local s = GS.Quest(q)
            if s then
                LQ.seen[q] = true
                if not (m and m.log[q]) then
                    for _, top in ipairs(Guides()) do
                        if top:RouteQuests()[q] then Saved(true).log[q] = true m = Saved(false) break end
                    end
                end
            elseif m and m.log[q] and not LQ.removedAt[q] then
                m.log[q] = nil   -- (left the log without QUEST_REMOVED: handed in, or seen again at the next login)
                m.failed[q] = nil
            end
            if s and s.failed and not LQ.failed[q] then
                LQ.failed[q] = true
                -- (messy-play fix) a quest that failed before a /reload was handled then: not lost again at login
                -- (that asked again and unpinned the step the player had picked, jumping to the end card)
                if not (m and m.failed[q]) then
                    if m then m.failed[q] = true end
                    ns.Errors.Call(FEATURE, LQ.Lost, q, TimedQuest(q) and "t" or "f")
                end
            elseif s and not s.failed and m then
                m.failed[q] = nil
                -- taken again: whatever we decided is off, its steps behind come back
                if m.held[q] then Unhold(q) back = true end
                local key = m.auto[q]
                if key then
                    m.auto[q] = nil
                    local top = GuideByKey(key)
                    if top and top.save.notDoing and top.save.notDoing[q] then
                        top.save.notDoing[q] = nil
                        top:Store()
                    end
                    back = true
                end
                if back then
                    any = true
                    for _, top in ipairs(Guides()) do
                        top.backQuests = top.backQuests or {}
                        top.backQuests[q] = true
                    end
                end
                LQ.failed[q] = nil
            end
        end
    end
    if any then ns.Engine.RefreshAll() end
end

-- the game's own quest log picks the quest to abandon first (QuestMapFrame / QuestLogFrame): remember which
local function OnSetAbandon()
    local q = Co.AbandonQuestId()
    if q then LQ.abandonAt[q] = Co.Now() end
end

local function Tidy()
    local m = Saved(false)
    if not m then return end
    for q in pairs(m.held) do
        if type(q) ~= "number" or GS.IsDone(q) then m.held[q] = nil end
    end
    for q, key in pairs(m.auto) do
        if type(q) ~= "number" or type(key) ~= "string" or GS.IsDone(q) then m.auto[q] = nil end
    end
    for q in pairs(m.log) do
        if type(q) ~= "number" or GS.IsDone(q) then m.log[q] = nil end
    end
    for q in pairs(m.failed) do
        if type(q) ~= "number" or GS.IsDone(q) then m.failed[q] = nil end
    end
    Recount()
end
LQ.Tidy = Tidy

-- ------------------------------------------------------------------ self-check
function LQ.Problem()
    local m = Saved(false)
    if not m then return nil end
    local n = 0
    for q, e in pairs(m.held) do
        n = n + 1
        if type(q) ~= "number" or type(e) ~= "table" or type(e.key) ~= "string" then return "a held quest has the wrong shape" end
    end
    if n > LQ.CAP then return ("%d held (cap %d)"):format(n, LQ.CAP) end
    -- the current step never belongs to a quest that is held
    for _, top in ipairs(Guides()) do
        local s = top:Current()
        if s and s.quest and m.held[s.quest] then return "the current step's quest is held: " .. s.quest end
    end
    return nil
end

ns.SelfChecks[#ns.SelfChecks + 1] = { label = "lostquest", fn = function(h)
    h.Count()
    local p = LQ.Problem()
    if p then h.Problem("lostquest: " .. p) end
    local st = LQ.stats
    h.Info(("lostquest %s, lost %d, back %d, skip %d, ask %d, left out %d, undone %d"):format(LQ.On() and "on" or "off",
        st.lost, st.back, st.skip, st.ask, st.left, st.undo))
end }

-- ------------------------------------------------------------------ wiring
ns.Bus.On("Login", LQ, function()
    Tidy()
    ns.Events.On("QUEST_REMOVED", LQ, function(_, q) LQ.stats.lost = LQ.stats.lost + 1 LQ.OnRemoved(q) end, FEATURE)
    local H = ns.Hooks
    if H and H.Func then
        local CQ = rawget(_G, "C_QuestLog")
        if type(CQ) == "table" then H.Func(CQ, "SetAbandonQuest", OnSetAbandon, FEATURE) end
        H.Func(nil, "SetAbandonQuest", OnSetAbandon, FEATURE)
    end
end, FEATURE, 46)
ns.Bus.On("Ready", LQ, Tidy, FEATURE, 41)
ns.Bus.On("QuestsChanged", LQ, OnQuests, FEATURE, 41)
ns.Bus.On("StepChanged", LQ, function() if LQ.any then CheckAsks() end end, FEATURE, 90)
ns.Bus.On("ZoneChanged", LQ, function() if LQ.any then CheckAsks() end end, FEATURE, 90)
