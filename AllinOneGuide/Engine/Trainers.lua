-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The class trainer of a train step, worked out live (2026-12-06, the user: "Yes, the nearest trainer for your class"):
-- a train step that names no trainer gets the one for your class and faction (Data\ClassTrainers.lua, every class
-- trainer incl. Forever's own), in this order:
--   1. one on the map you are on (a city or zone with your trainer: the nearest there)
--   2. the step's own city: Data\ServiceNpcs.lua's trainer for your class (nearest to where the step happens), else
--      the nearest on the step's own map
--   3. a druid who knows Teleport: Moonglade: the Moonglade trainer (one cast away)
--   4. the nearest on your continent (world yards)
--   5. your faction's capitals in order, else the first
-- The target button targets it and the arrow points at it (Engine\Waypoint.lua: a stand-in target with the trainer's
-- spot; the step's own walk / way / room are left out when it is another place). Never talks to the trainer, opens
-- the trainer window or learns anything (the Blizzard rules check of the more-buttons plan, part 2): data and arrow only.
--   ns.Trainers.List(class, faction) -> { { id, map, x, y (0-1) }, ... }   .For(step [, player]) -> entry or nil
--   ns.Trainers.Stand(step) -> the step, or a stand-in at the trainer
local _, ns = ...
local Co = ns.Compat
local TR = { TYPES = { train = true }, MOONGLADE = 1450, TELEPORT_MOONGLADE = 18960, SAME_SPOT = 0.012, R = 8,
    lists = {}, stand = {}, last = {} }
ns.Trainers = TR
TR.CAPITALS = { Horde = { 1454, 1458, 1456 }, Alliance = { 1453, 1455, 1457 } }
TR.SIDE = { Alliance = 1, Horde = 2 }

-- The trainers of a class friendly to a faction (cached), one entry per spawn spot.
function TR.List(class, faction)
    local key = tostring(class) .. "|" .. tostring(faction)
    if TR.lists[key] then return TR.lists[key] end
    local out = {}
    local flat = type(ns.ClassTrainers) == "table" and ns.ClassTrainers[class]
    local side = TR.SIDE[faction]
    if type(flat) == "table" then
        local k = 1
        while type(flat[k]) == "number" do
            local id, s, n = flat[k], flat[k + 1], flat[k + 2] or 0
            for j = 0, n - 1 do
                local b = k + 3 + j * 3
                local m, x, y = flat[b], flat[b + 1], flat[b + 2]
                if (not side or s == 3 or s == side) and m and x and y then
                    out[#out + 1] = { id = id, map = m, x = x / 100, y = y / 100 }
                end
            end
            k = k + 3 + n * 3
        end
    end
    TR.lists[key] = out
    return out
end

local function NearestOnMap(list, map, x, y)
    local best, bd
    for _, e in ipairs(list) do
        if e.map == map then
            local d = (x and y) and ((e.x - x) ^ 2 + (e.y - y) ^ 2) or 0
            if not bd or d < bd then best, bd = e, d end
        end
    end
    return best
end

-- The one class a step's cond names ("class=WARLOCK", "(level>=14) and (class=WARLOCK)"), or nil for none / several.
-- A step for one class is about that class's trainer, also when a player of another class has it open (picked by hand).
function TR.StepClass(step)
    local cond = type(step) == "table" and step.cond
    if type(cond) ~= "string" then return nil end
    local list = cond:match("class=([%u,]+)")
    local _, n = cond:gsub("class=", "")
    if not list or list:find(",", 1, true) or n ~= 1 or cond:find(" or ", 1, true) or cond:find("not", 1, true) then return nil end
    return list
end

-- The step's trainer for the player (p = { class, faction, map, x, y }; default: the real player), or nil.
function TR.For(step, p)
    if type(step) ~= "table" or not TR.TYPES[step.type] then return nil end
    if tonumber(step.npc) or tonumber(step.targetNpc) then return nil end   -- the step names its trainer
    if not p then
        local pl = Co.Player and Co.Player() or {}
        p = { class = TR.StepClass(step) or pl.class, faction = pl.faction }
        if ns.Geo and ns.Geo.Player then p.map, p.x, p.y = ns.Geo.Player() end
        -- live: keep the trainer picked for this step while you stay on its map (no flip-flop between two trainers
        -- of the same city as you walk), else pick again
        local key = tostring(step.id or step) .. "|" .. tostring(p.class) .. "|" .. tostring(p.faction)
        -- (kept until you change zone, ZoneChanged below: on a map with no trainer the nearest one would change with
        -- every step you take, and the 3D view, the target buttons and the arrow would disagree; messy play 2026-12-06)
        local last = TR.last[key]
        if last then return last.e end
        local e = TR.For(step, p)
        if p.map then TR.last[key] = { e = e } end   -- (no position yet: not kept)
        return e

    end
    if not p.class then return nil end
    local list = TR.List(p.class, p.faction)
    if #list == 0 then return nil end
    -- 1. where you are
    local e = p.map and NearestOnMap(list, p.map, p.x, p.y)
    if e then return e end
    -- 2. the step's own city
    local sv = ns.ServiceNpcs and step.id and ns.ServiceNpcs[step.id]
    local sid = type(sv) == "table" and tonumber(sv[p.class]) or nil
    if sid then
        local sm, sx, sy = tonumber(step.map), tonumber(step.x), tonumber(step.y)
        local best, bd
        for _, c in ipairs(list) do
            if c.id == sid then
                local d = (sm == c.map and sx and sy) and ((c.x - sx) ^ 2 + (c.y - sy) ^ 2) or 1
                if not bd or d < bd then best, bd = c, d end
            end
        end
        if best then return best end
    end
    if tonumber(step.map) then
        e = NearestOnMap(list, tonumber(step.map), tonumber(step.x), tonumber(step.y))
        if e then return e end
    end
    -- 3. a druid's Moonglade teleport
    if p.class == "DRUID" and Co.IsPlayerSpell and Co.IsPlayerSpell(TR.TELEPORT_MOONGLADE) then
        e = NearestOnMap(list, TR.MOONGLADE)
        if e then return e end
    end
    -- 4. the nearest on your continent
    if p.map and p.x and ns.Geo and ns.Geo.Distance then
        local best, bd
        for _, c in ipairs(list) do
            local d = ns.Geo.Distance(p.map, p.x, p.y, c.map, c.x, c.y)
            if d and (not bd or d < bd) then best, bd = c, d end
        end
        if best then return best end
    end
    -- 5. your capitals, else the first
    for _, m in ipairs(TR.CAPITALS[p.faction] or {}) do
        e = NearestOnMap(list, m)
        if e then return e end
    end
    return list[1]
end

-- Keys a stand-in hides from the step (they belong to the step's own place, not the trainer's).
TR.HIDE = { via = true, walk = true, room = true, entry = true, huntPath = true }

-- The arrow's target for a step: the step itself, or (a train step whose trainer is somewhere else) a stand-in with
-- the trainer's spot. One stand-in per step and trainer spot, so the arrow sees a steady target.
function TR.Stand(step)
    local e = TR.For(step)
    if not e then return step end
    local sm, sx, sy = tonumber(step.map), tonumber(step.x), tonumber(step.y)
    if sm == e.map and sx and sy and math.abs(sx - e.x) <= TR.SAME_SPOT and math.abs(sy - e.y) <= TR.SAME_SPOT then
        return step
    end
    local key = tostring(step.id or step) .. "|" .. e.id .. "|" .. e.map .. "|" .. e.x .. "|" .. e.y
    local p = TR.stand[key]
    if p and p.base == step then return p end
    -- (x, y 0-1 like a parsed step's)
    p = setmetatable({ map = e.map, x = e.x, y = e.y, r = TR.R, trainer = e.id, standIn = true, base = step },
        { __index = function(_, k) if TR.HIDE[k] then return nil end return step[k] end })
    TR.stand[key] = p
    return p
end

-- The trainer of a step changed: the 3D view, the target buttons and the arrow (when it is the current step) follow,
-- once, on the next frame.
function TR.Changed(step)
    if TR.pending then return end
    TR.pending = true
    Co.After(0, function()
        TR.pending = nil
        ns.Errors.Call("arrow", function()
            local cur = ns.Engine and ns.Engine.Current and ns.Engine.Current()
            if cur and type(step) == "table" and cur.id == step.id and ns.Waypoint then ns.Waypoint.Set("step", cur) end
        end)
        if ns.ModelView and ns.ModelView.Update then ns.Errors.Call("model", ns.ModelView.Update) end
        if ns.TargetButton and ns.TargetButton.Update then ns.Errors.Call("targetbutton", ns.TargetButton.Update) end
    end)
end

-- Another zone: every step's trainer is picked again; the current step's new one (if it differs) is followed by the
-- 3D view, the target buttons and the arrow.
ns.Bus.On("ZoneChanged", TR, function()
    ns.Errors.Call("arrow", function()
        local cur = ns.Engine and ns.Engine.Current and ns.Engine.Current()
        local before = cur and TR.TYPES[cur.type] and TR.For(cur)
        TR.last = {}
        local after = before and TR.For(cur)
        if before and after and before.id ~= after.id then TR.Changed(cur) end
    end)
end, "arrow")
