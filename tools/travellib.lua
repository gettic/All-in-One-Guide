-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The v0.3.1 P3 travel pick on routes, offline (tools\travelsweep.lua, packcheck's travel WARN): runs the addon's own
-- Engine\TravelPick.lua (TP.Best) over every walking leg (tools\walklegs.lua) with what the route itself has done so
-- far: flight paths learnt (getfp / fly steps, the pack's knownNodes), the inn bound (sethearth), the hearthstone
-- used (hearth steps, with a rough clock), Teleport: Moonglade on druid steps. World positions come from
-- tools\data\zoneregions.lua (zone map regions, from Shortest Path Forever's Data\Zones.lua, GPL-3.0-or-later).
-- Rough by design: speeds by level, 15 s per accept / turn-in, 150 s per objective. Use:
--   local TL = assert(loadfile(toolsDir .. "/travellib.lua"))(toolsDir)
--   local state = TL.NewState(faction, knownNodes, startBind)    -- carried from pack to pack of one chain
--   for _, r in ipairs(TL.Route(steps, pct, state, packId)) do ... end   -- r = { i, id, from, walkS, best, says }
local toolsDir = ...
toolsDir = toolsDir or "tools"
local repo = toolsDir .. "/.."
local WL = assert(loadfile(toolsDir .. "/walklegs.lua"))()
local huge = math.huge
local TL = { CLASS_LEVEL = 10, MOUNT_LEVEL = 40, HEARTH_CD = 3600, MIN_REPORT = 60 }

local function LoadData(path)
    local chunk = loadfile(path)
    if not chunk then return nil end
    setfenv(chunk, {})
    local ok, t = pcall(chunk)
    return ok and t or nil
end
TL.regions = LoadData(toolsDir .. "/data/zoneregions.lua")

-- uiMapID + x / y (0-1) -> continent, world x, world y (the game's way: x north, y west)
local function World(map, x, y)
    local Z = TL.regions and TL.regions[map]
    if not Z or type(x) ~= "number" or type(y) ~= "number" then return nil end
    return Z.c, Z.maxX - y * (Z.maxX - Z.minX), Z.maxY - x * (Z.maxY - Z.minY)
end
TL.World = World

-- the addon's TravelPick and travel table in a small sandbox namespace
local ns = {
    Bus = { On = function() end, Fire = function() end },
    SelfChecks = {},
    Geo = { World = World },
    Compat = { Now = function() return 0 end },
    L = setmetatable({}, { __index = function(_, k) return k end }),
}
do
    assert(loadfile(repo .. "/AllinOneGuide/Engine/TravelPick.lua"))("AllinOneGuide", ns)
    local tchunk = loadfile(repo .. "/AllinOneGuide/Routes/Travel.lua")
    if tchunk then tchunk("AllinOneGuide", ns) end
end
local TP = ns.TravelPick
TL.TP, TL.ns = TP, ns
TL.ok = TL.regions ~= nil and ns.Travel ~= nil

local function Pt(map, x, y) return { map = map, x = x, y = y } end
local function FillP(p) return TP.Fill(p) end
local function D(a, b) return TP.Yards(FillP(a), FillP(b)) end

local function StepSeconds(s)
    if s.type == "accept" or s.type == "turnin" then return 15 end
    if s.type == "objective" or s.type == "grind" or s.type == "useitem" then return 150 end
    return 10
end
local TRAVEL_WORDS = { "^fly ", " fly ", "flight", "hearth", "boat", "zeppelin", "tram", "portal", "teleport" }
local function SaysTravel(s)
    local t = type(s.text) == "string" and s.text:lower() or ""
    for _, w in ipairs(TRAVEL_WORDS) do if t:find(w) then return true end end
    return false
end
local function Cond(s) return type(s.cond) == "string" and s.cond or "" end

function TL.NewState(faction, knownNodes, startBind)
    local st = { faction = faction, side = faction == "Alliance" and "A" or "H", known = {}, bind = startBind,
        lastHearth = -huge, clock = 0, version = 0 }
    for _, n in ipairs(knownNodes or {}) do st.known[n] = true end
    return st
end

-- the node a getfp / fly step learns (node, else the flight master npc, else a node within 80 yd of its spot)
local function NodeOf(s, pct, side)
    if s.node then return s.node end
    local FP = ns.Travel.FP
    if s.npc then for id, f in pairs(FP) do if f[5] == s.npc then return id end end end
    if s.map and s.x and s.y then
        local k = pct and 100 or 1
        local p, best, bd = Pt(s.map, s.x / k, s.y / k), nil, 80
        for id, f in pairs(FP) do
            if f[4] == side or f[4] == "N" then
                local d = D(p, Pt(f[1], f[2] / 100, f[3] / 100))
                if d < bd then best, bd = id, d end
            end
        end
        return best
    end
    return nil
end
local function BindOf(s, pct, prev)
    local Inn = ns.Travel.Inn
    local spawn = s.npc and Inn[s.npc]
    if spawn then return Pt(spawn[1], spawn[2] / 100, spawn[3] / 100) end
    local k = pct and 100 or 1
    if s.map and s.x and s.y then return Pt(s.map, s.x / k, s.y / k) end
    if prev then
        local best, bd = nil, 400
        for _, t in pairs(Inn) do
            local p = Pt(t[1], t[2] / 100, t[3] / 100)
            local d = D(prev, p)
            if d < bd then best, bd = p, d end
        end
        return best
    end
    return nil
end

-- Every walking leg of one route with the travel pick: { i, id, from, walkS, best (TP.Best result | nil),
-- covered (the route's own fly / hearth / ride step lies between), says (a note between says fly / boat / ...) }.
function TL.Route(steps, pct, st, walks)
    local out = {}
    if not TL.ok then return out end
    local k = pct and 100 or 1
    local legAt = {}
    for _, leg in ipairs(WL.Legs(steps, pct)) do legAt[leg.to] = leg end
    -- seconds from each step to the route's next hearth step
    local nh = { [#steps + 1] = huge }
    for i = #steps, 1, -1 do
        local s = steps[i]
        if s.type == "hearth" then nh[i] = 0
        else
            local c = StepSeconds(s)
            local leg = legAt[i]
            if leg then
                local d = D(Pt(leg.a[1], leg.a[2] / 100, leg.a[3] / 100), Pt(leg.b[1], leg.b[2] / 100, leg.b[3] / 100))
                if d < huge then c = c + d / 7 end
            end
            nh[i] = c + nh[i + 1]
        end
    end
    local lastSpot
    local env = { side = st.side, faction = st.faction, graphKey = 0 }
    env.known = function(n) return st.known[n] == true end
    local levels = st.levels or { 1, 60 }
    for i, s in ipairs(steps) do
        local level = levels[1] + (levels[2] - levels[1]) * (i - 1) / math.max(1, #steps - 1)
        local leg = legAt[i]
        if leg then
            local a = Pt(leg.a[1], leg.a[2] / 100, leg.a[3] / 100)
            local b = Pt(leg.b[1], leg.b[2] / 100, leg.b[3] / 100)
            local covered = false
            for j = leg.from + 1, i - 1 do
                local t = steps[j].type
                if t == "fly" or t == "hearth" or t == "ride" then covered = true end
            end
            local says = false
            for j = leg.from + 1, i do if SaysTravel(steps[j]) then says = true end end
            env.speed = level >= TL.MOUNT_LEVEL and TP.SPEED_MOUNT or TP.SPEED_FOOT
            env.graphKey = st.version
            local w = walks and walks[s.id]
            env.walkYards = nil
            if w and w.from == (steps[leg.from] and steps[leg.from].id) and type(w.points) == "table" then
                local len, prev = 0, a
                for _, p in ipairs(w.points) do
                    -- (a connector id in a city walk: no length known, the straight line is used)
                    if type(p) ~= "table" or type(p[2]) ~= "number" then len = nil break end
                    local q = Pt(p[1], p[2] / 100, p[3] / 100)
                    local d = D(prev, q)
                    if d == huge then len = nil break end
                    len, prev = len + d, q
                end
                if len then
                    local d = D(prev, b)
                    if d < huge then env.walkYards = len + d end
                end
            end
            env.bind = nil
            if st.bind and st.clock - st.lastHearth >= TL.HEARTH_CD and nh[i] >= TL.HEARTH_CD + TP.RESERVE_PAD then
                env.bind = st.bind
            end
            env.spells = {}
            env.gossip = nil
            if Cond(s):find("class=DRUID", 1, true) then
                if level >= TL.CLASS_LEVEL then env.spells[18960] = true end
                env.gossip = TP.GossipFor("DRUID", st.side)   -- the druid flights out of Moonglade
            end
            local best, walkS = nil, nil
            if s.type ~= "ride" and not covered then best, walkS = TP.Best(a, b, env) end
            if walkS == nil then
                local d = D(a, b)
                walkS = d < huge and d * TP.WALK_F / env.speed or huge
            end
            out[#out + 1] = { i = i, id = s.id, from = steps[leg.from] and steps[leg.from].id, walkS = walkS,
                best = best, covered = covered, says = says, level = level }
            if best then
                if best.kind == "hearth" then st.lastHearth = st.clock end
                st.clock = st.clock + best.cost
            elseif walkS < huge then
                st.clock = st.clock + walkS
            end
        end
        st.clock = st.clock + StepSeconds(s)
        if s.type == "getfp" or s.type == "fly" then
            local node = NodeOf(s, pct, st.side)
            if node and not st.known[node] then st.known[node], st.version = true, st.version + 1 end
            if s.type == "fly" then st.clock = st.clock + 120 end
        elseif s.type == "sethearth" then
            st.bind = BindOf(s, pct, lastSpot) or st.bind
        elseif s.type == "hearth" then
            st.lastHearth = st.clock
        elseif s.type == "ride" then
            st.clock = st.clock + 300
        end
        if s.map and s.x and s.y then lastSpot = Pt(s.map, s.x / k, s.y / k) end
    end
    return out
end

return TL
