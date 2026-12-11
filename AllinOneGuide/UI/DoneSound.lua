-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Basics batch P8 (2026-12-11): a game sound when a goal or the step is done (setting doneSound: off / step /
-- goals; off by default). Sounds by name through Co.SoundKit: IG_QUEST_LIST_COMPLETE (step),
-- IG_MAINMENU_OPTION_CHECKBOX_ON (goal) (Blizzard_SharedXML\Mainline\SoundKitConstants.lua).
--   Step done: the step we leave was NOT done when it became the current step and is done now (so Back, Undo,
--   picking a step, Next on a step you went back to and a /reload never play).
--   Goal done: the current step's count of finished goals goes up (same step id; the first look after a step change
--   or a reload only takes the count). At most one sound per DS.GAP seconds; quiet mode doesn't change it.
--   ns.DoneSound.Check(kind), .StepChanged(), .GoalsChanged(), .Play(kind), .played (count, tests), .last (kind),
--   .sounded (steps that already had their step sound this session)
local _, ns = ...
local Co = ns.Compat
local DS = ns.DoneSound or {}
ns.DoneSound = DS
DS.GAP = 0.5
DS.KIT = { step = "IG_QUEST_LIST_COMPLETE", goal = "IG_MAINMENU_OPTION_CHECKBOX_ON" }
DS.played = 0
DS.sounded = {}   -- route key .. "\1" .. step id -> true: steps that played their done sound this session

local function Mode() return ns.Settings.Get("doneSound") end

-- The current step and its guide's top route (nil when no guide step is open).
local function Current()
    local E = ns.Engine
    if not (E and E.Current) then return nil end
    local cur, top = E.Current()
    if not (cur and top) then return nil end
    return cur, top
end

-- How many of the step's goals are done (the window's goal lines), or nil when it has none.
local function GoalsDone(top, step)
    local UI = ns.UI
    if not (UI and UI.Goals) then return nil end
    local list = UI.Goals(top, step)
    if #list == 0 then return nil end
    local n = 0
    for _, g in ipairs(list) do if g.done then n = n + 1 end end
    return n
end

-- Plays the sound of `kind` ("step" / "goal") when the setting allows it; true when it played.
function DS.Play(kind)
    local mode = Mode()
    if mode ~= "step" and mode ~= "goals" then return false end
    if kind == "goal" and mode ~= "goals" then return false end
    local now = Co.Now() or 0
    if DS.at and now - DS.at < DS.GAP then return false end
    local kit = Co.SoundKit(DS.KIT[kind] or "")
    if not kit then return false end
    DS.at = now
    DS.played = DS.played + 1
    DS.last = kind
    return Co.PlaySound(kit)
end

-- StepChanged: the step we left, done now but not when it came up, plays the step sound. Then the new step's
-- state is taken (done when it came up? its goal count).
function DS.StepChanged()
    local cur, top = Current()
    local was, wasTop, wasDone = DS.step, DS.top, DS.doneAtStart
    -- (no step after it: the guide's last step was done)
    local moved = was and wasTop and ((not cur and ns.Engine.Focused() ~= nil) or (wasTop == top and was.id ~= cur.id))
    -- (a step sounds once per session: going Back to it un-ticks it (Guide:Rewind un-skip), so a later Next would
    -- tick it again; that is not a new finish)
    local key = was and (tostring(wasTop and wasTop.key or "") .. "\001" .. tostring(was.id))
    if moved and not wasDone and not DS.sounded[key] and ns.UI and ns.UI.ShownDone and ns.UI.ShownDone(wasTop, was) then
        DS.sounded[key] = true
        DS.Play("step")
    end
    DS.step, DS.top = cur, top
    DS.doneAtStart = cur and ns.UI and ns.UI.ShownDone and ns.UI.ShownDone(top, cur) or false
    DS.goals = cur and GoalsDone(top, cur) or nil
end

-- QuestsChanged / ItemsChanged: a goal of the current step finished.
function DS.GoalsChanged()
    local cur, top = Current()
    if not cur then return end
    if not DS.step then
        -- (no step seen yet, e.g. right after a reload: only take its state)
        DS.step, DS.top = cur, top
        DS.doneAtStart = ns.UI and ns.UI.ShownDone and ns.UI.ShownDone(top, cur) or false
        DS.goals = GoalsDone(top, cur)
        return
    end
    -- (the engine already moved on: its StepChanged comes next and judges the step we left)
    if DS.step.id ~= cur.id or DS.top ~= top then return end
    local n = GoalsDone(top, cur)
    if n and DS.goals and n > DS.goals then DS.Play("goal") end
    DS.goals = n
end

-- (order 75: after the engine's own handlers have moved the step on; each listener runs isolated)
ns.Bus.On("StepChanged", DS, function() DS.StepChanged() end, "ui", 75)
ns.Bus.On("QuestsChanged", DS, function() DS.GoalsChanged() end, "ui", 75)
ns.Bus.On("ItemsChanged", DS, function() DS.GoalsChanged() end, "ui", 75)
