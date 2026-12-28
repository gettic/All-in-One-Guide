-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- A place for every step, so the arrow always has somewhere to lead. A step without a place of its own is led to, in
-- this order:
--   1. where the game shows its quest on the map now (the hand-in, the area of a goal, a quest you can take)
--   2. where the game showed it last
--   3. the step's `try` ("map/x/y"): where to look. The arrow then says that the exact place is not known
--   4. the game's own next waypoint for the quest
-- When the game's place lies near `try`, `try` is used: its way in is known (Data\WaysIn.lua). Display only.
--   ns.QuestPlace.Stand(step) -> the step, a stand-in with a place, or the step unchanged      .Guess(t) -> true for 3
local _, ns = ...
local Co = ns.Compat
local P = {
    POLL = 2,    -- seconds
    R = 15,      -- yards that count as there
    GOAL_R = 30, -- the same for the middle of a goal's area
    NEAR = 40,   -- yards between the game's place and `try` that make them the same
    seen = {}, stand = {}, tries = {},
}
ns.QuestPlace = P

local KINDS = { accept = true, turnin = true, objective = true, useitem = true }

function P.Guess(t) return type(t) == "table" and t.placeFrom == "try" end

local function Try(step)
    local text = step.try
    if type(text) ~= "string" then return nil end
    local p = P.tries[text]
    if p == nil then
        local map, x, y = text:match("^(%d+)/([%d%.]+)/([%d%.]+)$")
        x, y = tonumber(x), tonumber(y)
        p = map and x and y and { map = tonumber(map), x = x / 100, y = y / 100 } or false
        P.tries[text] = p
    end
    return p or nil
end

-- Which part of the quest the step is about: the game shows one place per quest, for what comes next.
local function Fits(step, q)
    if step.type == "accept" then return not Co.OnQuest(q) end
    if not Co.OnQuest(q) then return false end
    local ready = (Co.QuestReady(q) or Co.QuestComplete(q)) == true
    return (step.type == "turnin") == ready
end

local function OnMap(q, map, accept)
    for _, info in ipairs(map and Co.TableOf("QuestsOnMap", map) or {}) do
        if type(info) == "table" and Co.Num(info.questID) == q and (not accept or Co.IsTrue(info.isQuestStart)) then
            local x, y = Co.Num(info.x), Co.Num(info.y)
            if x and y and x > 0 and y > 0 and x < 1 and y < 1 then return { map = map, x = x, y = y } end
        end
    end
    return nil
end

-- The game's place for the step's quest, from the map you are on, the maps it is part of and the map of `try`.
local function Shown(step, q, try)
    local accept = step.type == "accept"
    local map = ns.Geo.Player()
    for _ = 1, 3 do
        if not map then break end
        local p = OnMap(q, map, accept)
        if p then return p end
        map = Co.MapParent(map)
    end
    return try and OnMap(q, try.map, accept) or nil
end

local function Next(q)
    local f = Co.fn.NextWaypoint
    if not f then return nil end
    local ok, map, x, y = pcall(f, q)
    map, x, y = ok and Co.Num(map), Co.Num(x), Co.Num(y)
    if map and x and y and x > 0 and y > 0 and x < 1 and y < 1 then return { map = map, x = x, y = y } end
    return nil
end

local function Find(step)
    local try = Try(step)
    local q = KINDS[step.type] and tonumber(step.quest) or nil
    if q and Fits(step, q) then
        local key = q .. step.type
        local p = Shown(step, q, try)
        if p then P.seen[key] = p else p = P.seen[key] end
        if p then
            local yards = try and ns.Geo.Distance(p.map, p.x, p.y, try.map, try.x, try.y)
            if yards and yards <= P.NEAR then return try, "game" end
            return p, "game"
        end
        if try then return try, "try" end
        p = Next(q)
        if p then return p, "game" end
    end
    if try then return try, "try" end
    return nil
end

function P.Stand(step)
    if type(step) ~= "table" or (step.map and step.x and step.y) then return step end
    local p, from = Find(step)
    if not p then return step end
    local key = tostring(step.id or step)
    local s = P.stand[key]
    if s and s.base == step and s.map == p.map and s.x == p.x and s.y == p.y and s.placeFrom == from then return s end
    s = setmetatable({ map = p.map, x = p.x, y = p.y, r = step.r or step.type == "objective" and P.GOAL_R or P.R,
        standIn = true, placeFrom = from, base = step }, { __index = step })
    P.stand[key] = s
    return s
end

-- The game gives its places late (after login, a new map, a goal done): look again while a step without a place is up.
function P.Check()
    local cur = ns.Engine and ns.Engine.Current and ns.Engine.Current()
    if not cur or cur.map and cur.x and cur.y then return end
    local before = P.stand[tostring(cur.id or cur)]
    if P.Stand(cur) ~= before then ns.Waypoint.Set("step", cur) end
end

ns.Bus.On("Login", P, function()
    P.ticker = Co.Ticker(P.POLL, function() ns.Errors.Call("waypoint", P.Check) end)
end, "waypoint", 72)
