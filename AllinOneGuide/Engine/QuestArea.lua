-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Our places against the game's own quest area. The game can say whether you stand inside the area it marks for a quest
-- you have (C_Minimap.IsInsideQuestBlob). Asked quietly in normal play, and only noted:
--   * "goal": where a goal went up, so the answer should be yes. This shows whether the game answers at all.
--   * "spot": at a place the guide leads to on a kill or collect step. No there, with yes at "goal" = a place to check.
-- Nothing shows and nothing changes because of it. Noted in the game data (Data\Gather.lua) as kind "qpoi" with `why`
-- and `on` (1 yes, 0 no, 2 no answer); with "Don't record" nothing is asked. Whole map percent, like every spot there.
--   ns.QuestArea.Ask(quest, goal, why, step) -> 1 | 0 | 2 | nil (not asked)     .counts[why][answer]
local _, ns = ...
local Co, GS = ns.Compat, ns.GameState
local QA = { POLL = 1, NEAR = 8, counts = { goal = {}, spot = {} }, seen = {}, have = {} }
ns.QuestArea = QA
local FEATURE = "questarea"

local function Recording() return ns.Gather ~= nil and ns.Gather.On() == true end

function QA.Ask(q, goal, why, step)
    if not Recording() then return nil end
    local map, x, y = ns.Gather.Where()
    if not (map and x) then return nil end
    local inside = Co.InQuestArea(q)
    local answer = inside == nil and 2 or inside and 1 or 0
    x, y = math.floor(x), math.floor(y)
    QA.counts[why][answer] = (QA.counts[why][answer] or 0) + 1
    local key = table.concat({ "qpoi", q, goal or 0, why, answer, map, x, y }, ":")
    local r = ns.Gather.Add(key, { k = "qpoi", q = q, oi = goal, m = map, why = why, on = answer, s = step })
    if r then r.x, r.y = x, y end
    return answer
end

-- At one of the step's places (each once per login).
function QA.Check()
    if ns.safeMode or not Recording() then return end
    local A = ns.Arrow
    local t = A.source == "step" and A.target
    if not (t and t.type == "objective" and type(t.quest) == "number" and GS.InLog(t.quest)) then return end
    local yards, key = ns.Spots.Nearest(t)
    if not yards and not t.standIn then
        yards, key = ns.Geo.PlayerDistance(t.map, t.x, t.y), t.map .. ":" .. t.x .. ":" .. t.y
    end
    if not yards or yards > QA.NEAR then return end
    key = t.quest .. ":" .. tostring(key)
    if QA.seen[key] then return end
    local counter = ns.Spots.Counter(t)
    if not counter or counter.full then return end   -- (a goal that is done has no area any more)
    QA.seen[key] = true
    QA.Ask(t.quest, counter.obj > 0 and counter.obj or nil, "spot", t.id)
end

-- A goal went up just now: you stand about where it is done.
function QA.Progress(changed)
    for q in pairs(changed) do
        local e = type(q) == "number" and GS.Quest(q)
        local old = QA.have[q]
        QA.have[q] = e and { unpack(e.have) } or nil
        if e and old then
            for i, n in ipairs(e.have) do
                -- (not the last one: its area goes with it)
                if old[i] and n > old[i] and n < (e.need[i] or 0) then QA.Ask(q, i, "goal") end
            end
        end
    end
end

ns.Bus.On("QuestsChanged", QA, function(_, changed)
    if type(changed) == "table" then ns.Errors.Call(FEATURE, QA.Progress, changed) end
end, FEATURE, 90)
ns.Bus.On("Login", QA, function()
    QA.ticker = Co.Ticker(QA.POLL, function() ns.Errors.Call(FEATURE, QA.Check) end)
end, FEATURE, 96)

ns.SelfChecks[#ns.SelfChecks + 1] = { label = "quest area", fn = function(h)
    h.Count()
    local function Line(c) return ("%d yes, %d no, %d no answer"):format(c[1] or 0, c[0] or 0, c[2] or 0) end
    h.Info(("quest area: where a goal went up %s; at our places %s"):format(Line(QA.counts.goal), Line(QA.counts.spot)))
end }
