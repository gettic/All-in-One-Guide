-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The live brain, slice 1 (2026-12-12): the one place that decides what the guide shows
-- next. This slice adds no behaviour: it reads the player's state once per evaluation round, makes today's decision
-- with today's rules (Guide:DoneAhead, Guide:PassedIt, Guide:CheckQuest, Guide:Advance, in the order Guide:Refresh
-- always used), and keeps a short decision log (what changed, why, in which state). Later slices add their rules here.
--   Brain.Read(cause)       once per round (Engine.RefreshAll): the state table, Brain.state
--   Brain.Decide(g)         the "what's next" part of Guide:Refresh; returns the reason code of the move, or nil
--   Brain.Note(g, from, to, why)   one decision log line (memory only, the last LOG_MAX; never saved)
--   Brain.Where() / Brain.Money()  read on first ask in a round only (nothing extra is read when no rule asks)
-- Rules kept on purpose: no clock reads (debugprofilestop) unless Brain.timing is on (a test or /aog debug turns it
-- on), and no extra step lookups while deciding (a step table's identity is compared elsewhere), so a round does
-- exactly the work it did before this file.
local _, ns = ...
local GS, Co = ns.GameState, ns.Compat

local Brain = { log = {}, LOG_MAX = 30, round = 0, timing = false,
    stats = { rounds = 0, decides = 0, moves = 0, ms = 0, maxMs = 0, over2 = 0 } }
ns.Brain = Brain

-- The state of this round (one reused table). Eager fields are already-read values (no game calls but the combat
-- flag); `where` and `money` are filled only when asked (Brain.Where / Brain.Money).
local state = {}
Brain.state = state

function Brain.Read(cause)
    Brain.round = Brain.round + 1
    Brain.stats.rounds = Brain.stats.rounds + 1
    local ctx = ns.Engine and ns.Engine.ctx or {}
    state.round, state.cause = Brain.round, cause or "other"
    state.level, state.class, state.race, state.faction = ctx.level, ctx.class, ctx.race, ctx.faction
    state.ready = GS.ready == true
    state.logCount = GS.count
    state.dead, state.ghost = GS.dead == true, GS.ghost == true
    state.taxi = GS.taxi == true
    state.combat = Co.InCombat()
    state.whereRound, state.moneyRound = nil, nil
    return state
end

-- The player's map, x, y this round (nil when unknown), read on the first ask.
function Brain.Where()
    if state.whereRound ~= Brain.round then
        state.whereRound = Brain.round
        state.map, state.x, state.y = nil, nil, nil
        local Geo = ns.Geo
        if Geo then state.map, state.x, state.y = Geo.Player() end
    end
    return state.map, state.x, state.y
end

-- The player's money in copper this round (nil when unknown), read on the first ask.
function Brain.Money()
    if state.moneyRound ~= Brain.round then
        state.moneyRound = Brain.round
        state.money = Co.Money()
    end
    return state.money
end

-- ------------------------------------------------------------------ deciding
-- Today's rules, unchanged (they were the end of Guide:Refresh up to 2026-12-12). Only positions (numbers) are
-- compared to tell which rule moved the guide: the reason code of the first move, or nil.
--   ahead   a step ahead was done while the guide waited on the way there (Guide:DoneAhead)
--   passed  a plain goto left behind on the way to the next place (Guide:PassedIt)
--   quest   the step's quest is gone or held (Guide:CheckQuest)
--   advance the step is done / no longer applies: on to the next stop (Guide:Advance)
--   ahead2  a step ahead turned done, seen from the new position (Guide:DoneAhead again)
function Brain.Decide(g)
    local t0 = Brain.timing and Co.Ms() or nil
    local why
    local pos = g.pos
    local ahead = g:DoneAhead()
    if ahead then
        g.pos, g.pinned = ahead, false
        g:ScanLevel(pos, ahead - 1)   -- a quest in between the player is too low for waits, with its goals and hand-in
    end
    if g.pos ~= pos then why = "ahead" end
    pos = g.pos
    local passed = g:PassedIt()
    if not g.pinned then
        g:CheckQuest()
        if not why and g.pos ~= pos then why = "quest" end
        pos = g.pos
        g:Advance()
        if not why and g.pos ~= pos then why = passed and "passed" or "advance" end
        pos = g.pos
        g:CheckQuest()
        if not why and g.pos ~= pos then why = "quest" end
        if g.levelBack then g:LevelLeave() end   -- Advance may have moved far away: drop it at once
    end
    local again = g:DoneAhead()
    if again then
        g:ScanLevel(g.pos, again - 1)
        g.pos, g.pinned = again, false
        g:Advance()
        why = why or "ahead2"
    end
    local st = Brain.stats
    st.decides = st.decides + 1
    if t0 then
        local ms = Co.Ms() - t0
        st.ms = st.ms + ms
        if ms > st.maxMs then st.maxMs = ms end
        if ms > 2 then st.over2 = st.over2 + 1 end
    end
    return why
end

-- Slice 2 (live training, Engine\Training.lua): after every round, whether your class trainer comes in first (or a
-- train step you walked away from steps back). True when the focused guide's shown step changed.
function Brain.Train(cause)
    local T = ns.Training
    if not T then return false end
    return T.Decide(cause) == true
end

-- ------------------------------------------------------------------ the decision log
-- One line: the round, the time, the guide, the step it was on and the one it is on now (ids), why, and the state
-- it was decided in. Kept in memory only (a /reload starts a new log); the oldest line drops out after LOG_MAX.
function Brain.Note(g, from, to, why)
    if g then g.brainShown = to end   -- (the step the log last ended at, per guide: Guide:Refresh compares it)
    if from == to then return end
    local st = Brain.stats
    st.moves = st.moves + 1
    local log = Brain.log
    why = why or "other"
    local own = why == "undo" or why:find("^player:") or why:find("^auto:")
    log[#log + 1] = { round = Brain.round, t = Co.Now(), key = g and g.key, from = from, to = to, why = why,
        cause = own and "action" or state.cause, level = state.level, combat = state.combat, taxi = state.taxi, dead = state.dead }
    if #log > Brain.LOG_MAX then table.remove(log, 1) end
end

-- The log as plain lines, newest last (tests, /aog debug output).
function Brain.Lines()
    local out = {}
    for i, e in ipairs(Brain.log) do
        out[i] = ("#%d %s %s: %s -> %s (%s, lv %s%s%s%s)"):format(e.round or 0, tostring(e.key), tostring(e.why),
            tostring(e.from), tostring(e.to), tostring(e.cause), tostring(e.level),
            e.combat and ", combat" or "", e.taxi and ", taxi" or "", e.dead and ", dead" or "")
    end
    return out
end

-- self-test: the log stays short and every line says what and why
ns.SelfChecks[#ns.SelfChecks + 1] = { label = "brain log", fn = function(h)
    h.Count()
    if #Brain.log > Brain.LOG_MAX then
        h.Problem(("brain: the decision log holds %d lines (at most %d)"):format(#Brain.log, Brain.LOG_MAX))
        return
    end
    for _, e in ipairs(Brain.log) do
        if type(e.why) ~= "string" or e.from == e.to then
            h.Problem("brain: a decision log line without a reason or a change")
            return
        end
    end
end }
