-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Step-type registry. Each type: the bus events that can complete it (only the visible steps listen),
-- its done test, its default text key and the route-test driver name. All state comes from the shared
-- game-state reader and the geo service, never from the game directly.
--   ns.StepTypes.Get(type) -> def;  def.Done(step, guide) -> true / false
local _, ns = ...
local ST = { types = {} }
ns.StepTypes = ST

local GS, Geo = ns.GameState, ns.Geo

function ST.Register(name, def)
    assert(not ST.types[name], "step type registered twice: " .. name)
    def.name = name
    ST.types[name] = def
end

function ST.Get(name) return ST.types[name] or ST.types.manual end

-- Objective step: the listed objectives (or all), "any N", or an item count.
local function ObjectivesDone(step)
    if step.item then
        if GS.ItemCount(step.item) >= (step.count or 1) then return true end
        -- used up or handed in: the step stays done once its quest is complete
        local iq = step.quest
        if not iq then return false end
        if GS.IsDone(iq) then return true end
        local iqs = GS.Quest(iq)
        return iqs ~= nil and iqs.complete == true
    end
    local q = step.quest
    if not q then return false end
    if GS.IsDone(q) then return true end
    local qs = GS.Quest(q)
    if not qs then return false end
    if qs.complete then return true end
    local list = step.obj
    local done, total = 0, 0
    if ns.Packs.Len(list) > 0 then
        for _, i in ns.Packs.Each(list) do   -- step lists are frozen proxies (no # / ipairs)
            total = total + 1
            local need = qs.need[i]
            if need and qs.have[i] >= need then done = done + 1 end
        end
    else
        for i, need in ipairs(qs.need) do
            total = total + 1
            if qs.have[i] >= need then done = done + 1 end
        end
    end
    if step.any then return done >= step.any end
    return total > 0 and done == total
end
ST.ObjectivesDone = ObjectivesDone

ST.Register("accept", {
    events = { "QuestsChanged", "QuestTurnedIn" }, text = "STEP_ACCEPT", driver = "accept", needsQuest = true,
    Done = function(step) return GS.InLog(step.quest) or GS.IsDone(step.quest) end,
})
ST.Register("turnin", {
    events = { "QuestsChanged", "QuestTurnedIn" }, text = "STEP_TURNIN", driver = "turnin", needsQuest = true,
    Done = function(step) return GS.IsDone(step.quest) end,
})
ST.Register("objective", {
    events = { "QuestsChanged", "QuestTurnedIn", "ItemsChanged" }, text = "STEP_OBJECTIVE", driver = "objective",
    needsQuest = true,
    Done = function(step) return ObjectivesDone(step) end,
})
-- Travel arrival: within r yards of the spot (or outside it with leaveArea); latched once reached.
-- While dead / a ghost nothing arrives (v0.2: running back as a ghost doesn't tick goto steps).
-- (2026-12-06, the user: "for the arrow you need to walk way to cluse before it change to the next step fix that")
-- the arrival radius is never below ARRIVE_FOOT yd on foot, ARRIVE_MOUNT mounted (run speed >= MOUNT_SPEED) and
-- ARRIVE_FAST faster still; a step's own bigger r stays. Its own small r is kept where it matters: a spot in one of
-- the smart arrow's rooms (a building, cave, tower, crypt: never from the floor below or the other side of a wall),
-- a step led through connector points (`via`), the player indoors, and leaveArea steps.
ST.ARRIVE_FOOT, ST.ARRIVE_MOUNT, ST.ARRIVE_FAST = 15, 25, 40
ST.MOUNT_SPEED, ST.FAST_SPEED = 9, 14
-- (2026-12-22, the arrow keeps pointing until you're about 8 yards from someone you must talk to)
-- TALK_FOOT for a person you must talk to, outdoors and on foot. Places keep the 15 above; people in
-- houses, riding, a thing (a poster, a chest) and a giver we don't know: as before. Only when "You're there" shows: a
-- talk step still moves on only when you have talked.
ST.TALK_FOOT = 8
local TALK = { train = true, getfp = true, sethearth = true }
local function Person(step)
    if TALK[step.type] then return true end
    local side = step.type == "accept" and 1 or step.type == "turnin" and 2 or nil
    if not side then return false end
    local id = step.npc
    if id == nil then
        local g = ns.QuestGivers and ns.QuestGivers[step.quest or 0]
        id = type(g) == "table" and g[side] or nil
    end
    return type(id) == "number" and id > 0   -- (below 0: a thing)
end
function ST.ArriveRadius(step, defaultR)
    local r = step.r or defaultR or ns.Format.DEFAULT_RADIUS
    if r <= 0 or step.room or step.via or (step.flags and step.flags.leaveArea) then return r end
    local Co = ns.Compat
    if Co.Indoors and Co.Indoors() == true then return r end
    -- (2026-12-11, arrival plan part 2) a goto whose spot is in one of our rooms (not a whole city) or roofed on the
    -- walking map, while you are not in that room: its own r (8 yd without one) - never through the wall
    -- (landings - fly / hearth with their wide default - stay as they are)
    local AR = ns.Arrival
    if defaultR == nil and AR and AR.TightGoal and AR.TightGoal(step) then return step.r or AR.STUCK_TIGHT end
    local least = ST.ARRIVE_FOOT
    local run = Co.RunSpeed and Co.RunSpeed()
    if type(run) == "number" then
        if run >= ST.FAST_SPEED then least = ST.ARRIVE_FAST elseif run >= ST.MOUNT_SPEED then least = ST.ARRIVE_MOUNT end
    end
    if least == ST.ARRIVE_FOOT and defaultR == nil and Person(step) then return math.max(step.r or 0, ST.TALK_FOOT) end
    return math.max(r, least)
end
local function Arrived(step, guide, defaultR)
    if guide and guide.reached[step.id] then return true end
    local r = ST.ArriveRadius(step, defaultR)
    -- no spot (or r = 0): the player moves past it by hand
    if r <= 0 or not step.map or not step.x or not step.y then return false end
    if GS.dead then return false end
    local d = Geo.PlayerDistance(step.map, step.x, step.y)
    if not d then return false end
    local ok
    if step.flags.leaveArea then ok = d > r else ok = d <= r end
    -- (2026-12-11, arrival plan part 1) stuck next to the goal = arrived: the arrow's current target only (a goto, not
    -- a landing), Engine\Arrival.lua's guards; latched like any arrival
    if not ok and not step.flags.leaveArea and defaultR == nil and ns.Arrival then ok = ns.Arrival.Stuck(step) end
    -- over or under the place, with the stairs still ahead: not there yet
    if ok and defaultR == nil and ns.WayIn and ns.WayIn.OtherFloor(step) then ok = false end
    if ok and guide then guide.reached[step.id] = true end
    return ok
end
ST.Arrived = Arrived

-- Ticked by the player (the window's "next" on these types marks them done, not skipped).
local function ByHand(step, guide)
    return guide ~= nil and type(guide.save.done) == "table" and guide.save.done[step.id] == true
end
ST.ByHand = ByHand

ST.Register("goto", {
    events = { "Position", "ZoneChanged", "DeadChanged" }, text = "STEP_GOTO", driver = "goto", travel = true,
    position = true,
    Done = function(step, guide) return Arrived(step, guide) end,
})
ST.Register("level", {
    events = { "LevelChanged" }, text = "STEP_LEVEL", driver = "level",
    Done = function(step)
        local lv = GS.level or ns.Compat.Player().level or 0
        return lv >= (step.level or 0)
    end,
})
-- ------------------------------------------------------------------ format 2 (v0.2)
-- Steps the game can't confirm: the player ticks them ("Done").
ST.Register("learn", { events = {}, text = "STEP_LEARN", driver = "byhand", manualDone = true, Done = ByHand })
-- (live brain S2, 2026-12-12) a class train step is done once nothing your money pays for is waiting (Engine\Training.lua:
-- trained, elsewhere too; the route's train stops are chances); unknown (no spell book / data, weapon master, First
-- Aid): by hand as before. Position: the walk-away check (Q5) follows you while it shows.
ST.Register("train", { events = { "TrainChanged", "Position" }, text = "STEP_TRAIN", driver = "byhand", manualDone = true,
    Done = function(step, guide)
        if ByHand(step, guide) then return true end
        local T = ns.Training
        return T ~= nil and T.StepDone(step) == true
    end })
ST.Register("note", { events = {}, text = "STEP_NOTE", driver = "byhand", manualDone = true, Done = ByHand })
-- Use a quest item: done by its quest objective when it has one, else by the player.
ST.Register("useitem", {
    events = { "QuestsChanged", "QuestTurnedIn", "ItemsChanged" }, text = "STEP_USEITEM", driver = "useitem",
    manualDone = true,
    Done = function(step, guide)
        if step.quest and ObjectivesDone(step) then return true end
        return ByHand(step, guide)
    end,
})
-- A grind step (last resort, needs a why): a level, shown with a live XP bar.
ST.Register("grind", {
    events = { "LevelChanged", "XPChanged" }, text = "STEP_GRIND", driver = "grind",
    Done = function(step)
        local lv = GS.level or ns.Compat.Player().level or 0
        return lv >= (step.level or 0)
    end,
})
-- Flights and the hearthstone: arrival at the spot (bigger default radius), never while on the taxi.
ST.Register("fly", {
    events = { "Position", "ZoneChanged", "PauseChanged", "DeadChanged" }, text = "STEP_FLY", driver = "fly",
    travel = true, position = true, manualDone = true,
    Done = function(step, guide)
        if ByHand(step, guide) then return true end
        if GS.taxi then return false end
        return Arrived(step, guide, 80)
    end,
})
ST.Register("hearth", {
    events = { "Position", "ZoneChanged", "PauseChanged", "DeadChanged" }, text = "STEP_HEARTH", driver = "hearth",
    travel = true, position = true, manualDone = true,
    Done = function(step, guide) return ByHand(step, guide) or Arrived(step, guide, 100) end,
})
-- Learn a flight path: known from the taxi reader (v0.2 M2), else by the player.
ST.Register("getfp", {
    events = { "TaxiChanged" }, text = "STEP_GETFP", driver = "getfp", manualDone = true,
    Done = function(step, guide)
        if ByHand(step, guide) then return true end
        local T = ns.Taxi
        return T ~= nil and step.node ~= nil and T.Known(step.node) == true
    end,
})
-- Set the hearthstone: the bind location is the route's inn, or it changed while this step was up
-- (names come in the client's language, so the change counts too); else by the player.
ST.Register("sethearth", {
    events = { "BindChanged" }, text = "STEP_SETHEARTH", driver = "sethearth", manualDone = true,
    Done = function(step, guide)
        if ByHand(step, guide) then return true end
        local bind = GS.bind
        -- B3 (user's answer 1): the innkeeper's NPC id remembered at the bind (GameState, CONFIRM_BINDER) is the
        -- step's innkeeper, or stands at the step's spot; the `inn` text stays the fallback
        if GS.BindNpcHere and GS.BindNpcHere(step) then return true end
        if step.inn and bind == step.inn then return true end
        if not guide then return false end
        guide.marks = guide.marks or {}
        local seen = guide.marks[step.id]
        if seen == nil then
            guide.marks[step.id] = bind or false
            return false
        end
        return bind ~= nil and bind ~= seen
    end,
})

-- ------------------------------------------------------------------ format 3 (B2)
-- A boat / zeppelin / tram leg (`leg` = a ns.Travel.Leg id). The row's spot is the dock (the arrow leads there);
-- the step is done on arrival within the leg's `to` radius by any way (the ride, a flight, a portal, the
-- hearthstone), latched like goto; never while dead or on a flight; Next ticks it too. No leg: by hand only.
-- The phase (to the dock / waiting / on board) is Engine\Ride.lua's, display only.
ST.Register("ride", {
    events = { "Position", "ZoneChanged", "PauseChanged", "DeadChanged" }, text = "STEP_RIDE", driver = "ride",
    travel = true, position = true, manualDone = true,
    Done = function(step, guide)
        if ByHand(step, guide) then return true end
        if guide and guide.reached[step.id] then return true end
        local to = ns.Ride and ns.Ride.To(step)
        if not to or GS.dead or GS.taxi then return false end
        local d = Geo.PlayerDistance(to.map, to.x, to.y)
        if not (d and d <= to.r) then return false end
        if guide then guide.reached[step.id] = true end
        return true
    end,
})

-- Unknown types from newer packs: shown as a plain step the player moves past by hand.
ST.Register("manual", {
    events = {}, text = "STEP_MANUAL", driver = "manual",
    Done = function() return false end,
})
