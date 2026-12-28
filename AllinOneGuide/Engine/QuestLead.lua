-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Without a guide open, the arrow leads to the quests you have: the nearest place the game itself shows for them on the
-- map you are on, and for a quest on another map the game's own next waypoint. All places come from the game while you
-- play; none are shipped. Setting questArrow. Display only.
-- The game gives one point per quest, often the middle of an area, so "You're here" means: look around here.
--   ns.QuestLead.Pick(map, x, y) -> { map, x, y, r, title, quest } | nil     .Check()
local _, ns = ...
local Co = ns.Compat
local Q = {
    POLL = 2,         -- seconds
    R = 15,           -- yards that count as there
    SWITCH = 0.75,    -- another quest is led to only when it is this much nearer
    target = nil,
}
ns.QuestLead = Q

local function Title(id, start)
    local name = Co.QuestTitle(id) or ns.L.QUEST_ARROW_QUEST
    local text = start and ns.L.QUEST_ARROW_NEW or (Co.QuestReady(id) or Co.QuestComplete(id)) and ns.L.QUEST_ARROW_DONE
        or ns.L.QUEST_ARROW_DO
    return ns.U.Fill(text, { quest = name })
end

local function Yards(map, x, y, p) return ns.Geo.Distance(map, x, y, p.map, p.x, p.y) end

-- The places the game gives, each with its yards from here.
local function Places(map, x, y)
    local list, here = {}, {}
    local function Add(id, m, px, py, start)
        if not (id and m and px and py) or px <= 0 or py <= 0 or px > 1 or py > 1 then return end
        local p = { quest = id, map = m, x = px, y = py, r = Q.R, start = start }
        p.yards = Yards(map, x, y, p)
        if p.yards then list[#list + 1] = p end
    end
    for _, info in ipairs(Co.TableOf("QuestsOnMap", map) or {}) do
        local id = type(info) == "table" and Co.Num(info.questID)
        if id then
            local on = Co.OnQuest(id)
            -- a quest you can take, when the game shows where it starts
            local start = not on and Co.IsTrue(info.isQuestStart) and not Co.QuestFlagged(id)
            if on or start then
                here[id] = true
                Add(id, map, Co.Num(info.x), Co.Num(info.y), start)
            end
        end
    end
    local waypoint = Co.fn.NextWaypoint
    if waypoint then
        for i = 1, math.min(Co.NumQuestEntries(), 40) do
            local id, header = Co.QuestAt(i)
            id = Co.Num(id)
            if id and id > 0 and not header and not here[id] then
                local ok, m, px, py = pcall(waypoint, id)
                if ok then Add(id, Co.Num(m), Co.Num(px), Co.Num(py)) end
            end
        end
    end
    return list
end

function Q.Pick(map, x, y)
    local best, now
    for _, p in ipairs(Places(map, x, y)) do
        if not best or p.yards < best.yards then best = p end
        if Q.target and p.quest == Q.target.quest then now = p end
    end
    -- keep to the quest you are on the way to, unless another one is clearly nearer
    if now and best.yards > now.yards * Q.SWITCH then best = now end
    if best then best.title = Title(best.quest, best.start) end
    return best
end

-- No route is open, or the open one is finished: the arrow goes on with your own quests.
local function Wanted()
    if not ns.Settings.Get("questArrow") or ns.safeMode then return false end
    local g = ns.Engine and ns.Engine.Focused()
    return not g or g:Finished()
end

function Q.Check()
    local WP = ns.Waypoint
    local t
    if Wanted() then
        local map, x, y = ns.Geo.Player()
        -- one missing reading keeps the place
        if not map then return end
        t = Q.Pick(map, x, y)
    end
    local was = Q.target
    Q.target = t
    if not t then
        if was then WP.Clear("quest") end
    elseif not was or was.quest ~= t.quest or was.map ~= t.map or was.x ~= t.x or was.y ~= t.y or was.title ~= t.title then
        WP.Set("quest", t)
    end
end

local function Soon() ns.Errors.Call("waypoint", Q.Check) end

ns.Bus.On("Login", Q, function()
    Q.ticker = Co.Ticker(Q.POLL, Soon)
    Soon()
end, "waypoint", 70)
for _, event in ipairs({ "StepChanged", "QuestsChanged" }) do ns.Bus.On(event, Q, Soon, "waypoint", 80) end
ns.Bus.On("SettingsChanged", Q, function(_, key) if key == "questArrow" then Soon() end end, "waypoint", 80)
