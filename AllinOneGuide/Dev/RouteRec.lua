-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The route recorder: writes down the way you level, in the order you do it, so our own guide routes can be made
-- from real play. "/aog route on" once; from then on it runs by itself on every character until "/aog route off".
-- tools\routebuild.lua turns what it kept into a guide.
-- Rules:
--   * off until the player turns it on: no event, no timer and nothing saved before that.
--   * it stays on this PC. It has its own saved table (AllinOneGuideRouteDB), and is in no page, report or export.
--   * no player names: names are read only from units whose GUID is a creature or an object (Compat.UnitNpcId), and
--     a character is just a run number. No times of day: seconds since the login only.
--   * a secret or missing value leaves its field empty; it is never worked around.
--   * read only: it does nothing for the player.
-- One run per character: run.log is a list of lines "<kind>|<seconds>|...", fields escaped like pack rows.
--   s day|version|level         a login            log ids                      quests already in the log then
--   a / t  quest|title|quest level|who|place|level|xp|money     accepted / handed in    x quest   left the log
--   o quest|objective|have|need|type|text|who|place             an objective went up
--   f node|name|place   flight path learned        fly from|to|place            f+ place     landed
--   b inn|who|place     hearthstone set            h place       hearthstone used, h+ place  arrived
--   tr who|place|bought trainer    v who|place     vendor        l level|place  level up     d place  died
--   m map|name|width|height (yards)   a map seen the first time    in id / out place    dungeon entered / left
-- The ways walked are not kept here: the arrow remembers those (GGA\Paths.lua, GGAPaths).
-- who = "npc:<id>:<name>", "object:<id>:<name>" or "item:<id>:" (the item that starts a quest); place = "<map>:<x>:<y>:<subzone>" (x, y in percent)
local _, ns = ...
local Co, U, L = ns.Compat, ns.U, ns.L
local R = { on = false, TALK_AGE = 30, MOB_AGE = 90, MAX = 8000000, CLEAR_WAIT = 10,
    HEARTH = 8690 }
ns.RouteRec = R
local FEATURE = "routerec"

-- ------------------------------------------------------------------ the saved table
function R.Open(create)
    local t = rawget(_G, "AllinOneGuideRouteDB")
    if type(t) ~= "table" then
        if not create then return nil end
        t = { v = 1, _bad = t }
        AllinOneGuideRouteDB = t
    end
    if type(t.runs) ~= "table" then
        if t.runs ~= nil then t._bad = { runs = t.runs, old = t._bad } end
        t.runs = {}
    end
    t.size = tonumber(t.size) or 0
    t.next = tonumber(t.next) or (#t.runs + 1)
    R.db = t
    return t
end

-- This character's run (the number is kept in the character's own save).
local function Run()
    if ns.safeMode or not ns.DB.char or (ns.DB.readOnly and ns.DB.readOnly.char) then return nil end
    local m = ns.DB.Module("route", "char", 1)
    local run = m.run and R.db.runs[m.run]
    if type(run) ~= "table" or type(run.log) ~= "table" then
        local p = Co.Player()
        run = { class = p.class, race = p.race, faction = p.faction, log = {}, maps = {} }
        m.run = R.db.next
        R.db.next = m.run + 1
        R.db.runs[m.run] = run
    end
    run.maps = type(run.maps) == "table" and run.maps or {}
    return run
end

-- ------------------------------------------------------------------ writing
local function Esc(v)
    if v == nil then return "" end
    return (tostring(v):gsub("[%c]", " "):gsub("%%", "%%25"):gsub("|", "%%7C"))
end

function R.Add(kind, ...)
    local run = R.run
    if not (R.on and run) then return end
    local t = { kind, string.format("%d", math.max(0, Co.Now() - R.t0)) }
    for i = 1, select("#", ...) do t[#t + 1] = Esc((select(i, ...))) end
    local line = table.concat(t, "|")
    if R.db.size + #line > R.MAX then
        if not R.fullSaid then
            R.fullSaid = true
            ns.Print(L.ROUTE_FULL)
        end
        return
    end
    R.db.size = R.db.size + #line
    run.log[#run.log + 1] = line
end

-- ------------------------------------------------------------------ where and who
local function Pct(v) return string.format("%.2f", v * 100) end

local function SeenMap(map)
    if map and R.run and not R.run.maps[map] then
        R.run.maps[map] = true
        -- its size in yards goes along, so the build tool can measure without the game
        R.Add("m", map, Co.MapName(map), U.Whole(ns.Geo.Distance(map, 0, 0, map, 1, 0) or 0),
            U.Whole(ns.Geo.Distance(map, 0, 0, map, 0, 1) or 0))
    end
end

local function Place()
    local map = Co.PlayerMap()
    if not map then return "" end
    SeenMap(map)
    local x, y = Co.PlayerPos(map)
    local f = Co.fn.SubZone
    local sub = f and f()
    if type(sub) ~= "string" or Co.IsSecret(sub) then sub = "" end
    return map .. ":" .. (x and Pct(x) or "") .. ":" .. (x and Pct(y) or "") .. ":" .. sub:gsub(":", " ")
end

-- A creature's or object's game name. Only asked for after its GUID said it is one: never a player's.
local function Who(unit)
    local id, kind = Co.UnitNpcId(unit)
    if not id then return nil end
    local f = Co.fn.UnitName
    local name = f and f(unit)
    if type(name) ~= "string" or Co.IsSecret(name) then name = "" end
    return kind .. ":" .. id .. ":" .. name
end

local function Talk() R.talk = { who = Who("npc"), t = Co.Now() } end
local function Giver()
    local k = R.talk
    return k and Co.Now() - k.t <= R.TALK_AGE and k.who or nil
end
local function Mob()
    local k = R.mob
    return k and Co.Now() - k.t <= R.MOB_AGE and k.who or nil
end

-- ------------------------------------------------------------------ objectives
-- Compares the quest log with what was there before; `quiet` only remembers it.
function R.Objectives(changed, quiet)
    for id in pairs(changed) do
        local q = ns.GameState.Quest(id)
        if not q then
            R.have[id] = nil
        else
            -- (what a quest shows the first time it is seen was not done here: an item you already had)
            local old = R.have[id]
            local first = quiet or not old
            old = old or {}
            for i, have in ipairs(q.have) do
                if have > (old[i] or 0) and not first then
                    -- (the text without its count, in front of it or behind it)
                    local text = tostring(q.text[i] or ""):gsub("^%s*%d+%s*/%s*%d+%s*", "")
                    R.Add("o", id, i, have, q.need[i], q.kind[i], text, Mob(), Place())
                end
                old[i] = have
            end
            R.have[id] = old
        end
    end
end

-- ------------------------------------------------------------------ the end of a flight or a hearthstone
-- Its place is known a moment later, once the loading screen is gone.
function R.Landed()
    local l = R.landing
    if not l or ns.GameState.loading or Co.OnTaxi() or Co.Now() < l.t then return end
    R.landing = nil
    R.Add(l.kind, Place())
end

-- ------------------------------------------------------------------ events
local function Quest(kind, id, xp, money)
    if type(id) ~= "number" or Co.IsSecret(id) then return end
    R.Add(kind, id, Co.QuestTitle(id), Co.QuestLevel(id) or R.qlevel[id], Giver(), Place(),
        ns.GameState.level or Co.Player().level, Co.Num(xp), Co.Num(money))
end

local function Loot(_, _, fromItem)
    if fromItem == true then return end
    for _, e in ipairs(Co.LootSources() or {}) do
        local s = e.sources[1]
        if s then
            -- the loot window has ids only; the name is there when it is what we just had targeted
            local who = s[2] .. ":" .. s[1] .. ":"
            if R.mob and R.mob.who and R.mob.who:sub(1, #who) == who then who = R.mob.who end
            R.mob = { who = who, t = Co.Now() }
            return
        end
    end
end

local function TrainerClosed()
    local tr = R.trainer
    R.trainer = nil
    if not tr then return end
    local now = Co.Money()
    R.Add("tr", tr.who, tr.place, tr.money and now and now < tr.money and 1 or 0)
end

R.EVENTS = {
    QUEST_DETAIL = function(_, item)
        Talk()
        item = Co.Num(item)
        if item and item > 0 then R.talk.who = "item:" .. item .. ":" end
    end,
    QUEST_PROGRESS = Talk, QUEST_COMPLETE = Talk, GOSSIP_SHOW = Talk, QUEST_GREETING = Talk,
    QUEST_ACCEPTED = function(_, id)
        if type(id) == "number" and not Co.IsSecret(id) then R.qlevel[id] = Co.QuestLevel(id) end
        Quest("a", id)
    end,
    QUEST_TURNED_IN = function(_, id, xp, money) Quest("t", id, xp, money) end,
    QUEST_REMOVED = function(_, id)
        if type(id) == "number" and not Co.IsSecret(id) then R.Add("x", id) end
    end,
    PLAYER_TARGET_CHANGED = function()
        local who = Who("target")
        if who then R.mob = { who = who, t = Co.Now() } end
    end,
    LOOT_OPENED = Loot,
    MERCHANT_SHOW = function() R.Add("v", Who("npc"), Place()) end,
    TRAINER_SHOW = function() R.trainer = { who = Who("npc"), place = Place(), money = Co.Money() } end,
    TRAINER_CLOSED = TrainerClosed,
    PLAYER_LEVEL_UP = function(_, level) R.Add("l", Co.Num(level), Place()) end,
    PLAYER_DEAD = function() R.Add("d", Place()) end,
    CONFIRM_BINDER = function() R.binder = { who = Who("npc"), t = Co.Now() } end,
    HEARTHSTONE_BOUND = function()
        local b = R.binder
        R.binder = nil
        R.Add("b", Co.BindLocation(), b and Co.Now() - b.t <= 120 and b.who or nil, Place())
    end,
    PLAYER_CONTROL_GAINED = function()
        if R.flying and not Co.OnTaxi() then
            R.flying = nil
            R.landing = { kind = "f+", t = Co.Now() }
        end
    end,
    PLAYER_ENTERING_WORLD = function()
        local ins = Co.InstanceId()
        if ins ~= R.instance then
            if ins then R.Add("in", ins) else R.Add("out", Place()) end
            R.instance = ins
        end
    end,
}

local function Known()
    local n = {}
    for _, map in ipairs(ns.Taxi.CONTINENTS) do
        for _, t in ipairs(Co.TaxiNodesForMap(map)) do
            if ns.Taxi.Known(t.id) then n[t.id] = true end
        end
        for _, t in ipairs(Co.TaxiOpenNodes(map)) do n[t.id] = true end
    end
    return n
end

R.BUS = {
    QuestsChanged = function(_, changed) R.Objectives(changed) end,
    -- the flight master's window: the node we stand at, and whether it is new
    TaxiOpened = function()
        R.slots, R.origin = {}, nil
        for _, map in ipairs(ns.Taxi.CONTINENTS) do
            for _, n in ipairs(Co.TaxiOpenNodes(map)) do
                if n.slot then R.slots[n.slot] = n.id end
                if n.state == 0 then R.origin = n.id end
            end
        end
        if R.origin and not R.nodes[R.origin] then R.Add("f", R.origin, ns.Taxi.Name(R.origin), Place()) end
        for id in pairs(Known()) do R.nodes[id] = true end
    end,
}

function R.OnTakeTaxi(slot)
    if not R.on or type(slot) ~= "number" or Co.IsSecret(slot) then return end
    local to = R.slots and R.slots[slot]
    if not (to and R.origin) or to == R.origin then return end
    R.flying = true
    R.Add("fly", R.origin, to, ns.Taxi.Name(to), Place())
end

local function OnCast(_, _, unit, _, spell)
    if unit ~= "player" or Co.Num(spell) ~= R.HEARTH then return end
    R.Add("h", Place())
    R.landing = { kind = "h+", t = Co.Now() + 3 }
end

-- ------------------------------------------------------------------ on and off
local function Begin()
    if not R.on or R.run then return end
    R.run = Run()
    if not R.run then return end
    R.t0 = Co.Now()
    R.have, R.qlevel, R.instance = {}, {}, Co.InstanceId()
    R.nodes = Known()
    R.Add("s", Co.UTCDay(), ns.version, Co.Player().level)
    local ids = {}
    for id in pairs(ns.GameState.quests) do
        ids[#ids + 1] = id
        R.qlevel[id] = Co.QuestLevel(id)
    end
    table.sort(ids)
    if #ids > 0 then R.Add("log", table.concat(ids, ",")) end
    R.Objectives(ns.GameState.quests, true)
    for ev, fn in pairs(R.EVENTS) do
        if Co.EventOk(ev) then ns.Events.On(ev, R, fn, FEATURE) end
    end
    for name, fn in pairs(R.BUS) do ns.Bus.On(name, R, fn, FEATURE) end
    R.frame = R.frame or CreateFrame("Frame")
    R.frame:SetScript("OnEvent", function(...) ns.Errors.Call(FEATURE, OnCast, ...) end)
    if R.frame.RegisterUnitEvent then R.frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player") end
    -- (a hook can't be taken off again, so it is set once and asks R.on)
    if not R.hooked and type(rawget(_G, "TakeTaxiNode")) == "function" and type(rawget(_G, "hooksecurefunc")) == "function" then
        R.hooked = true
        hooksecurefunc("TakeTaxiNode", function(slot) ns.Errors.Call(FEATURE, R.OnTakeTaxi, slot) end)
    end
    R.ticker = Co.Ticker(1, function() ns.Errors.Call(FEATURE, R.Landed) end)
end

function R.Start()
    if R.on then return end
    R.Open(true).on = true
    R.on = true
    if ns.GameState.ready then
        Begin()
    else
        ns.Bus.On("Ready", R, Begin, FEATURE)   -- the quest log is read by then
    end
end

function R.Stop()
    R.on, R.run, R.landing, R.flying, R.trainer = false, nil, nil, nil, nil
    if R.db then R.db.on = false end
    for ev in pairs(R.EVENTS) do ns.Events.Off(ev, R) end
    for name in pairs(R.BUS) do ns.Bus.Off(name, R) end
    ns.Bus.Off("Ready", R)
    if R.frame then R.frame:UnregisterEvent("UNIT_SPELLCAST_SUCCEEDED") end
    if R.ticker then R.ticker:Cancel() R.ticker = nil end
end

-- ------------------------------------------------------------------ /aog route
function R.Counts()
    local runs, lines = 0, 0
    for _, run in pairs(R.db and R.db.runs or {}) do
        runs = runs + 1
        lines = lines + (type(run) == "table" and type(run.log) == "table" and #run.log or 0)
    end
    return runs, lines
end

local function Status()
    local runs, lines = R.Counts()
    ns.Print(U.Fill(L.ROUTE_STATUS, { state = R.on and L.SET_ON or L.SET_OFF, n = lines, runs = runs }))
end

function R.Command(arg)
    arg = strtrim(tostring(arg or "")):lower()
    if arg == "on" then
        R.Start()
        ns.Print(L.ROUTE_ON)
    elseif arg == "off" then
        R.Stop()
        ns.Print(L.ROUTE_OFF)
    elseif arg == "clear" then
        local now = Co.Now()
        if not (R.clearAsked and now - R.clearAsked <= R.CLEAR_WAIT) then
            R.clearAsked = now
            ns.Print(L.ROUTE_CLEAR_ASK)
            return
        end
        R.clearAsked, R.fullSaid = nil, nil
        local on = R.on
        R.Stop()
        if R.db then R.db.runs, R.db.size = {}, 0 end
        if on then R.Start() end
        ns.Print(L.ROUTE_CLEARED)
    elseif arg == "" or arg == "status" then
        Status()
    else
        ns.Print(L.ROUTE_USAGE)
    end
end

ns.Slash.Add("route", R.Command, "HELP_ROUTE")

ns.Bus.On("Login", R, function()
    local db = R.Open(false)
    if db and db.on == true then R.Start() end
end, FEATURE, 60)

ns.SelfChecks[#ns.SelfChecks + 1] = { label = "route recorder", fn = function(h)
    h.Count()
    if not R.on and R.ticker then h.Problem("route recorder: runs while off") end
    local runs, lines = R.Counts()
    h.Info(("route recorder: %s, %d lines, %d characters"):format(R.on and "on" or "off", lines, runs))
end }
