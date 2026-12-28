-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Automatic quest accept and hand-in (0.3.5, Settings > Automation). Off until the player ticks it, per character.
-- The only file that may call the game's quest functions (AQ.CALLS below).
--   * works only in a quest window the player opened at an NPC or object, never talks to or targets anyone, never
--     picks a talk option; from a quest list it opens the guide's quests one by one
--   * never in a fight; Shift held when the window opens (or when it acts) leaves that window to the player
--   * leaves to the player: a choice of rewards, a hand-in that costs money, a full quest log, quests shared by
--     others, quests started by an item, escort and timed quests, steps marked deadly or noAutoAccept, optional steps
--   * the game's "do you want to help with this escort?" question (QUEST_ACCEPT_CONFIRM) is never answered
--   * anything the game doesn't tell clearly (missing, secret, odd) counts as "leave it to the player"
-- It acts DELAY seconds after the window opened: the quest giver check (Engine\QuestGiver.lua) reads the list twice
-- first, and another addon that does the same has already acted by then (its window is gone, so ours does nothing).
--   Another addon that takes or hands in quests by itself: seen by its call right after the window opened (never by
--   a player's click, which comes from the game's own files); one notice and a line on the Automation page.
--   ns.AutoQuest.On(kind) kind "accept" / "turnin", .May(kind, quest) -> true or false, reason, .OtherText()
local _, ns = ...
local Co, GS = ns.Compat, ns.GameState
local FEATURE = "autoquest"

local AQ = { DELAY = 0.2, AGAIN = 10, SPARE = 3, OTHER_GAP = 0.3, OTHER_SEEN = 2, token = 0, tried = {}, seen = {},
    stats = { opened = 0, accepted = 0, handed = 0, left = 0 } }
ns.AutoQuest = AQ

AQ.SETTING = { accept = "autoAccept", turnin = "autoTurnin" }
-- Looked up when called, not when the file loads: other parts (and other addons) hook these with hooksecurefunc.
AQ.CALLS = { gossipAccept = "C_GossipInfo.SelectAvailableQuest", gossipTurnin = "C_GossipInfo.SelectActiveQuest",
    greetAccept = "SelectAvailableQuest", greetTurnin = "SelectActiveQuest",
    accept = "AcceptQuest", continue = "CompleteQuest", finish = "GetQuestReward" }

local function Call(what, ...)
    local f = Co.Resolve(AQ.CALLS[what])
    if type(f) ~= "function" then return false end
    AQ.mine = true
    local ok, err = pcall(f, ...)
    AQ.mine = nil
    if not ok then error(err, 0) end
    return true
end

function AQ.On(kind)
    return not ns.safeMode and ns.Feature.IsOn(FEATURE) and ns.Settings.Get("useOnChar")
        and ns.Settings.Get(AQ.SETTING[kind]) == true
end
local function AnyOn() return AQ.On("accept") or AQ.On("turnin") end

-- ------------------------------------------------------------------ may this quest be done by itself?
-- The player has to be there for it: an escort or a timer starts, or the step says so.
local function NeedsPlayer(q)
    local g = ns.Engine.Focused and ns.Engine.Focused()
    while g do
        for i = 1, g:Count() do
            local s = g:Step(i)
            if s and s.quest == q then
                if s.waits == "escort" or s.waits == "timed" then return s.waits end
                if s.type == "accept" and (s.flags.deadly or s.flags.noAutoAccept) then return "flag" end
            end
        end
        g = g.child
    end
    return nil
end

local function LogRoom()
    local n, max = Co.Num(GS.LogCount()), Co.Num(GS.LogMax())
    return n and max and max - n or 0
end

-- kind "accept" / "turnin". Returns true, or false and why the player does it.
function AQ.May(kind, q)
    if type(q) ~= "number" then return false, "unknown" end
    local a = ns.NpcHelper.Answer(q, kind == "turnin" and "active" or "available")
    local route = a ~= nil and (a.state == "route" or a.state == "turnin")
    if not route then
        if not ns.Settings.Get("autoAllQuests") then return false, "notroute" end
        if a and a.why == "notdoing" then return false, "notdoing" end
        -- (one that can be done again and again would never stop)
        if not Co.fn.QuestRepeatable or Co.fn.QuestRepeatable(q) ~= false then return false, "repeatable" end
    end
    if kind == "turnin" then return GS.InLog(q), "notinlog" end
    if GS.InLog(q) then return false, "inlog" end
    if LogRoom() <= (route and 0 or AQ.SPARE) then return false, "logfull" end
    if route and a.optional and not ns.Settings.Get("autoAllQuests") then return false, "optional" end
    local why = NeedsPlayer(q)
    if why then return false, why end
    return true
end

-- The same quest in the same kind of window at most once in AGAIN seconds: no loops, and a player who closes the
-- window and opens it again gets it to themselves.
local function Fresh(key)
    local now = Co.Now()
    local t = AQ.tried[key]
    if not now or (t and now - t < AQ.AGAIN) then return false end
    AQ.tried[key] = now
    return true
end

-- ------------------------------------------------------------------ quest lists
local function Ready(q, row)
    return Co.IsTrue(row) or Co.QuestReady(q) or Co.QuestComplete(q)
end

-- The open NPC's quests in the game's order: { q, kind, at (what the game's select call wants), ready }.
function AQ.List(gossip)
    local F, out = Co.fn, {}
    -- (nil when anything is unknown or secret: then nothing is picked)
    if not Co.NpcQuestLists(gossip and "gossip" or "greeting") then return out end
    if gossip then
        for _, info in ipairs(F.GossipActive()) do
            out[#out + 1] = { q = info.questID, kind = "turnin", at = info.questID, ready = Ready(info.questID, info.isComplete) }
        end
        for _, info in ipairs(F.GossipAvail()) do
            out[#out + 1] = { q = info.questID, kind = "accept", at = info.questID, ready = true }
        end
        return out
    end
    for i = 1, F.GreetNumActive() do
        local q = F.ActiveQuestID(i)
        local done = F.ActiveTitle and select(2, F.ActiveTitle(i))
        out[#out + 1] = { q = q, kind = "turnin", at = i, ready = Ready(q, done) }
    end
    for i = 1, F.GreetNumAvail() do
        out[#out + 1] = { q = select(5, F.AvailQuestInfo(i)), kind = "accept", at = i, ready = true }
    end
    return out
end

local function DoList(gossip)
    for _, e in ipairs(AQ.List(gossip)) do
        if e.ready and AQ.On(e.kind) and AQ.May(e.kind, e.q) and Fresh("open" .. e.kind .. e.q) then
            AQ.stats.opened = AQ.stats.opened + 1
            return Call((gossip and "gossip" or "greet") .. (e.kind == "accept" and "Accept" or "Turnin"), e.at)
        end
    end
end

-- ------------------------------------------------------------------ one quest's window
local function Free() return Co.fn.QuestMoney ~= nil and Co.Num(Co.fn.QuestMoney()) == 0 end

local DO = {
    GOSSIP_SHOW = function() DoList(true) end,
    QUEST_GREETING = function() DoList(false) end,
    QUEST_DETAIL = function(q)
        -- the game took this one by itself already: its window only tells
        if Co.fn.QuestAutoTaken and Co.fn.QuestAutoTaken() ~= false then return end
        if AQ.May("accept", q) and Fresh("accept" .. q) and Call("accept") then
            AQ.stats.accepted = AQ.stats.accepted + 1
        end
    end,
    QUEST_PROGRESS = function(q)
        if not (Co.fn.QuestCompletable and Co.IsTrue(Co.fn.QuestCompletable())) then return end
        if Free() and AQ.May("turnin", q) and Fresh("continue" .. q) then Call("continue") end
    end,
    QUEST_COMPLETE = function(q)
        local n = Co.fn.NumChoices and Co.Num(Co.fn.NumChoices())
        if not n or n > 1 or not Free() then return end   -- a choice of rewards is the player's
        if AQ.May("turnin", q) and Fresh("finish" .. q) and Call("finish", n) then
            AQ.stats.handed = AQ.stats.handed + 1
        end
    end,
}
AQ.DO = DO
local KIND = { QUEST_DETAIL = "accept", QUEST_PROGRESS = "turnin", QUEST_COMPLETE = "turnin" }

local function OnWindow(event, item)
    AQ.token = AQ.token + 1       -- a newer window: what waited for the last one is off
    AQ.event, AQ.at = event, Co.Now()
    if not AnyOn() or (KIND[event] and not AQ.On(KIND[event])) then return end
    if Co.InCombat() or Co.Modifier("shift") then AQ.stats.left = AQ.stats.left + 1 return end
    if event == "QUEST_DETAIL" and item ~= nil and Co.Num(item) ~= 0 then return end   -- started by an item
    local npc = Co.UnitNpcId("npc")
    if not npc then return end    -- a player shares it, or nobody is there
    local q = KIND[event] and Co.OfferQuestID() or nil
    if KIND[event] and not q then return end
    local token = AQ.token
    Co.After(AQ.DELAY, function()
        ns.Errors.Call(FEATURE, function()
            if AQ.token ~= token or not AnyOn() or (KIND[event] and not AQ.On(KIND[event])) then return end
            if Co.InCombat() or Co.Modifier("shift") or Co.UnitNpcId("npc") ~= npc then return end
            if q and Co.OfferQuestID() ~= q then return end
            DO[event](q)
        end)
    end)
end

-- A closed window: nothing waits for it any more. (Opening a quest from a gossip list closes the list, sometimes after
-- the quest's window opened, so the list's closing only stops the list.)
local function OnClosed(event)
    if (event == "GOSSIP_CLOSED") == (AQ.event == "GOSSIP_SHOW") then AQ.token = AQ.token + 1 end
end

-- ------------------------------------------------------------------ another addon that does the same
-- Free addons by their folder name; any other one is only "another addon".
AQ.NAMES = { Questie = "Questie", Guidelime = "Guidelime", AutoTurnIn = "AutoTurnIn", Leatrix_Plus = "Leatrix Plus",
    ForeverAutoQuest = "ForeverAutoQuest" }

-- The addon folder a call came from; nil for the game's own files and ours.
function AQ.Folder(stack)
    if Co.IsSecret(stack) or type(stack) ~= "string" then return nil end
    for name in stack:gmatch("[Aa][Dd][Dd][Oo][Nn][Ss][/\\]([^/\\%]\"]+)[/\\]") do
        if name ~= ns.ADDON and not name:find("^Blizzard_") then return name end
    end
    return nil
end

function AQ.OtherText()
    local o = AQ.other
    if not o or not AQ.On(o.kind) then return nil end
    return ns.U.Fill(ns.L.AUTO_OTHER, { addon = AQ.NAMES[o.name] or ns.L.AUTO_OTHER_ADDON })
end

local function TellOther()
    local id, text = "autoquest:other", AQ.OtherText()
    if ns.HubSettings then ns.HubSettings.Remake("automation") end
    if not text or AQ.told then ns.Notice.Remove(id) return end
    AQ.told = true
    ns.Notice.Push({ id = id, kind = "conflicts", source = "conflicts", text = text,
        button = { text = ns.L.AUTO_OTHER_BUTTON, fn = function()
            ns.Notice.Remove(id)
            ns.SettingsUI.Open("automation")
        end } })
end

function AQ.Watch(kind)
    if AQ.mine or AQ.other or not AQ.On(kind) then return end
    local now = Co.Now()
    -- a player needs longer than this to read and click
    if not (now and AQ.at and now - AQ.at <= AQ.OTHER_GAP) or KIND[AQ.event] ~= kind then return end
    local name = AQ.Folder(Co.fn.DebugStack and Co.fn.DebugStack(2, 20, 20))
    if not name then return end
    AQ.seen[name] = (AQ.seen[name] or 0) + 1
    if AQ.seen[name] < AQ.OTHER_SEEN then return end
    AQ.other = { name = name, kind = kind }
    TellOther()
end

-- ------------------------------------------------------------------ wiring
local EVENTS = { "GOSSIP_SHOW", "QUEST_GREETING", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE" }

-- Nothing listens and nothing is hooked until the player turns something on (a hook stays until /reload).
function AQ.Wire()
    local on = AnyOn()
    if on == AQ.wired then return end
    AQ.wired = on
    AQ.token = AQ.token + 1
    local Ev = ns.Events
    for _, e in ipairs(EVENTS) do if on then Ev.On(e, AQ, OnWindow, FEATURE) else Ev.Off(e, AQ) end end
    for _, e in ipairs({ "GOSSIP_CLOSED", "QUEST_FINISHED" }) do
        if on then Ev.On(e, AQ, OnClosed, FEATURE) else Ev.Off(e, AQ) end
    end
    if on then   -- (hooked once: ns.Hooks)
        for what, kind in pairs({ accept = "accept", continue = "turnin", finish = "turnin" }) do
            ns.Hooks.Func(nil, AQ.CALLS[what], function() AQ.Watch(kind) end, FEATURE)
        end
    end
end

ns.Bus.On("Login", AQ, AQ.Wire, FEATURE, 60)
ns.Bus.On("FeatureChanged", AQ, function(_, name) if name == FEATURE then AQ.Wire() end end, "ui", 60)
ns.Bus.On("SettingsChanged", AQ, function(_, key)
    if key ~= "autoAccept" and key ~= "autoTurnin" and key ~= "useOnChar" then return end
    AQ.Wire()
    if AQ.other then TellOther() end
end, FEATURE, 60)

ns.SelfChecks[#ns.SelfChecks + 1] = { label = "autoquest", fn = function(h)
    h.Count()
    local st = AQ.stats
    if AQ.wired and not AnyOn() then h.Problem("autoquest: listens while it is off") end
    h.Info(("autoquest accept %s, hand in %s, opened %d, accepted %d, handed in %d, left %d"):format(
        AQ.On("accept") and "on" or "off", AQ.On("turnin") and "on" or "off", st.opened, st.accepted, st.handed, st.left))
end }
