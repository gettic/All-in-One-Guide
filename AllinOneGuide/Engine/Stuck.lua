-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Help when nothing happens at a place. You are where the arrow led you, and for a while there is no progress, no fight
-- with what the step wants and nobody you talked to: one notice line ("Nothing here?" or "Can't find <who>?") with
-- "Next spot" (only when there is another one) and "Report wrong place" (opens the report page filled in; the player
-- sends it). Display only: nothing moves, targets, skips or sends by itself.
-- The clock runs only while you are there, moving about now and then (not while you drink, are away or talk), out of
-- fights. Progress, the right target or the person found sets it back; leaving the place stops it.
--   ns.Stuck.Check() (every POLL s)   .Next()   .Report()   .state { id, clock, asked, done }
local _, ns = ...
local Co = ns.Compat
local S = {
    POLL = 1,        -- seconds
    GOAL_S = 75,     -- this long at a place to kill or collect
    PERSON_S = 25,   -- ... at the place of someone to talk to
    NEAR = 30,       -- yards that count as there
    FIGHT_S = 30,    -- a fight takes this much off the clock
    MOVED = 3,       -- yards ...
    IDLE_S = 15,     -- ... within so many seconds: you are looking
    AWAY_S = 10,     -- away this long: the line goes
    MAX = 3,         -- times a step asks at most
}
ns.Stuck = S
local ID = "stuck"
local PERSON = { accept = true, turnin = true }

local function Hide()
    if S.shown then
        S.shown = nil
        ns.Notice.Remove(ID)
    end
end

local function Fresh(id) return { id = id, clock = 0, asked = 0, away = 0, movedAt = Co.Now() } end

-- The arrow's target while it leads to the current step itself, or nil.
local function Target()
    local A = ns.Arrow
    local cur = ns.Engine.Current()
    local t = A and A.source == "step" and A.target
    if not (t and cur and t.id == cur.id and (PERSON[t.type] or t.type == "objective")) then return nil end
    return t
end

-- Led from one place to the next (a round of spots, or the track of someone who walks)?
local function There(t)
    if ns.WayIn.OtherFloor(t) then return false end
    local yards
    if ns.Hunt.Active(t) then
        if ns.Spots.Active(t) then yards = ns.Spots.Nearest(t) else yards = ns.Arrow.yards end
        return yards ~= nil and yards <= S.NEAR * 2
    end
    yards = ns.Geo.PlayerDistance(t.map, t.x, t.y)
    return yards ~= nil and yards <= math.max(S.NEAR, t.r or 0)
end

-- The one the step is about is your target: nothing is wrong with the place.
local function RightTarget(t)
    local id = Co.UnitNpcId("target")
    if not id then return false end
    if id == t.npc or id == t.targetNpc then return true end
    if t.type ~= "objective" then return false end
    for _, mob in ipairs(ns.Spots.Ids(t) or {}) do if mob == id then return true end end
    return false
end

local function Moved(st)
    local map, x, y = ns.Geo.Player()
    if not map then return false end
    local yards = st.map == map and ns.Geo.Distance(map, x, y, map, st.x, st.y)
    if not yards or yards >= S.MOVED then st.map, st.x, st.y, st.movedAt = map, x, y, Co.Now() end
    return Co.Now() - st.movedAt <= S.IDLE_S
end

function S.CanNext(t)
    return ns.Spots.CanNext(t) or ns.Hunt.CanNext(t)
end

local function Ask(st, t)
    local L = ns.L
    local who = PERSON[t.type] and ns.Arrow.Who(t)
    local report = { text = L.STUCK_REPORT, fn = function() S.Report() end }
    local nxt = S.CanNext(t) and { text = L.STUCK_NEXT, fn = function() S.Next() end } or nil
    st.asked, st.clock, S.shown = st.asked + 1, 0, true
    ns.Notice.Push({ id = ID, kind = ID, priority = 20, icon = "report.coords", row = true,
        text = who and ns.U.Fill(L.STUCK_PERSON, { who = who }) or L.STUCK_GOAL,
        button = nxt or report, button2 = nxt and report or nil, menu = nxt and { report } or nil })
end

function S.Next()
    local t = Target()
    Hide()
    if S.state then S.state.clock = 0 end
    if not t then return false end
    return ns.Spots.Next(t) or ns.Hunt.Next(t)
end

function S.Report()
    Hide()
    if S.state then S.state.done = true end
    return ns.HubReport.Prefill({ about = "coords", note = ns.L.STUCK_NOTE })
end

function S.Check()
    local t = not ns.safeMode and Target()
    local now = Co.Now()
    local dt = S.at and math.min(now - S.at, S.POLL * 2) or 0
    S.at = now
    if not t then
        Hide()
        -- (the corpse arrow or a spot you picked for a while: the step keeps its clock)
        local cur = ns.Engine.Current()
        if not cur or S.state and S.state.id ~= cur.id then S.state = nil end
        return
    end
    local st = S.state
    if not st or st.id ~= t.id then
        Hide()
        st = Fresh(t.id)
        S.state = st
    end
    if st.done then return end
    if Co.InCombat() then return end
    if Co.Dead() or Co.OnTaxi() or ns.Arrow.HiddenWhy() or S.talking then return end
    if not There(t) then
        st.away = st.away + dt
        if st.away >= S.AWAY_S then
            st.clock = 0
            Hide()
        end
        return
    end
    st.away = 0
    if RightTarget(t) then
        st.clock = 0
        return Hide()
    end
    -- (a wait the window already counts down)
    if ns.UI.waitShape or not Moved(st) then return end
    if S.shown or st.asked >= S.MAX then return end
    st.clock = st.clock + dt
    -- someone who walks about, or whose exact place we don't know, takes longer to find
    local quick = PERSON[t.type] and not ns.Hunt.Active(t) and not ns.QuestPlace.Guess(t)
    if st.clock >= (quick and S.PERSON_S or S.GOAL_S) then Ask(st, t) end
end

-- ------------------------------------------------------------------ what sets the clock back
local function Talk()
    S.talking = true
    local t, st = Target(), S.state
    if not (t and st and st.id == t.id) then return end
    st.clock = 0
    -- the person is found: should the quest be missing, Engine\QuestGiver.lua says so
    if PERSON[t.type] and (not t.npc or Co.UnitNpcId("npc") == t.npc) then
        st.done = true
        Hide()
    end
end
for _, event in ipairs({ "GOSSIP_SHOW", "QUEST_GREETING", "QUEST_DETAIL", "QUEST_PROGRESS", "MERCHANT_SHOW" }) do
    ns.Events.On(event, S, function() ns.Errors.Call(ID, Talk) end, ID)
end
for _, event in ipairs({ "GOSSIP_CLOSED", "QUEST_FINISHED", "MERCHANT_CLOSED" }) do
    ns.Events.On(event, S, function() S.talking = nil end, ID)
end
ns.Bus.On("QuestsChanged", S, function(_, changed)
    local t = Target()
    if t and S.state and type(changed) == "table" and changed[t.quest] then
        S.state.clock = 0
        Hide()
    end
end, ID, 90)
ns.Bus.On("CombatEnded", S, function()
    if S.state then S.state.clock = math.max(0, S.state.clock - S.FIGHT_S) end
end, ID)
ns.Bus.On("Login", S, function()
    S.ticker = Co.Ticker(S.POLL, function() ns.Errors.Call(ID, S.Check) end)
end, ID, 96)
