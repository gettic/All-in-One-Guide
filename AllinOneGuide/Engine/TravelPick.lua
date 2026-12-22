-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Choose the way (v0.3.1 P3): for a far step target, is a flight, a boat / zeppelin / tram, the hearthstone or a class
-- teleport faster than walking? Display only (tos P3): the arrow then leads to the flight master or dock with a hint
-- line, or says the hearth / teleport is faster and the step button offers it for the player to press. Nothing here
-- opens the taxi map, picks a node, casts, uses an item or moves.
-- Inputs: the travel table (Routes\Travel.lua), the player's known flight paths (ns.Taxi), the bind innkeeper
-- (GameState), the player's own spells, cooldowns, bags and run speed (Compat; a secret / unknown read = nil = that
-- way is not offered, never guessed round). Teleport landing spots: Shortest Path Forever Data\Teleports.lua
-- (https://github.com/cjber/shortest-path-forever, GPL-3.0-or-later; bare coordinates, turned into map percent).
-- The maths (TP.Best) takes an `env` table, so the build tools (tools\travelsweep.lua, tools\packcheck.lua) run the
-- same rule on routes offline.
--   ns.TravelPick.Pick(t, map, x, y) -> pick | nil   .Best(p, g, env) -> best, walkS   .Button() -> kind, id
--   .Hint() -> text | nil   .AimFor(t) -> point | nil   .Land(map, x, y)   .Clear()   bus: TravelPicked(pick)
--   pick = { kind = fly | boat | zeppelin | tram | hearth | spell | gossip, aim = map point | nil, hint, save (s),
--            cost, walk (s), node, to, leg, spell, item, gossip (id), npc, target, fromYards }
-- Class-only gossip flights (T.Gossip, the druid flights out of Moonglade): only for that class and side, only from a
-- point on the NPC's map (the player there, or a teleport landing there: "spell" + gossip is one pick). The arrow
-- leads to the NPC; talking and picking the flight stay the player's (no gossip API is called anywhere).
local _, ns = ...
local TP = {
    MIN_SAVE = 60, MIN_PCT = 0.2,   -- a way is shown when it saves at least this many seconds and this share
    FAR_S = 180,                    -- below this walk (seconds, same land) nothing is worked out
    HOLD_S = 30,                    -- a shown pick only changes for one better by this much
    LOCK_YARDS = 150,               -- this near the flight master / dock the pick holds
    EVERY = 10, MOVE_YARDS = 100, IDLE_EVERY = 30,   -- re-check: moved this far after EVERY s, else after IDLE_EVERY
    WALK_F = 1.15, NOWALK_F = 1.3,  -- a walk is this much longer than the straight line
    TAKEOFF = 20, LANDING = 5,      -- talk to the flight master + take off; get off
    CAST = 10, LOAD = 15,           -- hearth / teleport cast and the loading screen
    NEAR = 4,                       -- flight nodes tried at each end
    SPEED_FOOT = 7, SPEED_MOUNT = 11.2, MOUNT_LEVEL = 40,
    HEARTH = 6948, RUNE = 17031,
    HEARTH_CD = 3600, RESERVE_PAD = 900, RESERVE_STEPS = 300,   -- the route's own hearth step keeps the stone
    AIM_R = 8,
    LANDED = 100,                   -- this near the place a boat / zeppelin / tram takes you: you are there already
    -- the steps that ARE a flight, a ride or the hearthstone lead themselves. (2026-12-22, dsw-bind from inside Ironforge:
    -- "set the inn" and "learn the flight point" stood here too, 95 steps of the routes: no tram was ever offered, the
    -- arrow pointed 4,780 yd straight over the mountains) those two are people somewhere, reached like any other goal
    NO_PICK_TYPES = { fly = true, hearth = true, ride = true },
    state = { pick = nil, target = nil }, picks = 0, works = 0, version = 0, taxiVersion = 0,
}
ns.TravelPick = TP

-- Class travel (the user's pick 2026-12-03: Teleport: Moonglade, Astral Recall and the mage city teleports).
-- to = { uiMapID, x %, y % } (SPF Data\Teleports.lua); bind = lands at the bind spot; rune = needs a Rune of Teleportation.
TP.TELEPORTS = {
    [18960] = { class = "DRUID", to = { 1450, 56.25, 32.48 } },                         -- Teleport: Moonglade
    [556] = { class = "SHAMAN", bind = true },                                           -- Astral Recall
    [3561] = { class = "MAGE", faction = "Alliance", rune = true, to = { 1453, 49.08, 87.00 } },   -- Stormwind
    [3562] = { class = "MAGE", faction = "Alliance", rune = true, to = { 1455, 25.49, 8.45 } },    -- Ironforge
    [3565] = { class = "MAGE", faction = "Alliance", rune = true, to = { 1457, 38.91, 81.40 } },   -- Darnassus
    [3567] = { class = "MAGE", faction = "Horde", rune = true, to = { 1454, 38.55, 85.91 } },      -- Orgrimmar
    [3563] = { class = "MAGE", faction = "Horde", rune = true, to = { 1458, 84.66, 16.33 } },      -- Undercity
    [3566] = { class = "MAGE", faction = "Horde", rune = true, to = { 1456, 22.37, 16.52 } },      -- Thunder Bluff
}
TP.SPELLS = {}
for id in pairs(TP.TELEPORTS) do TP.SPELLS[id] = true end

-- Islands you can't walk (or swim) to or from (our own areas from the map; checked against the baked walks by
-- tools\travelsweep.lua: no baked walk may join two lands). Everything else on a continent is one land. An entry
-- is { land, maps = { [uiMapID] = true } } or { land, map, x0, x1, y0, y1 } (0-1). Sardor Isle (Feathermoon) is
-- not one: the walking grid swims there.
TP.ISLANDS = {
    { land = "teldrassil", maps = { [1438] = true, [1457] = true } },          -- Teldrassil, Darnassus, Rut'theran
}
-- The capitals: a boat / zeppelin / tram leg that starts or ends in the other side's capital is never offered.
TP.CAPITALS = { [1453] = "Alliance", [1455] = "Alliance", [1457] = "Alliance",
    [1454] = "Horde", [1456] = "Horde", [1458] = "Horde" }

local huge, sqrt, floor = math.huge, math.sqrt, math.floor
local function Geo() return ns.Geo end

-- The land a map point is on (an island name, else the continent), or nil.
function TP.Land(map, x, y)
    for _, i in ipairs(TP.ISLANDS) do
        if i.maps and i.maps[map] then return i.land end
        if i.map == map and x >= i.x0 and x <= i.x1 and y >= i.y0 and y <= i.y1 then return i.land end
    end
    local c = Geo().World(map, x, y)
    return c
end

-- A point { map, x, y (0-1) } with its world spot and land filled in once (nil fields = unknown map).
local function Fill(p)
    if p.filled then return p end
    p.filled = true
    p.c, p.wx, p.wy = Geo().World(p.map, p.x, p.y)
    if p.c then p.land = TP.Land(p.map, p.x, p.y) end
    return p
end
TP.Fill = Fill

-- Straight yards between two filled points on one land, else huge.
local function Yards(a, b)
    if not (a.c and b.c) or a.land ~= b.land or a.c ~= b.c then return huge end
    local dx, dy = a.wx - b.wx, a.wy - b.wy
    return sqrt(dx * dx + dy * dy)
end
TP.Yards = Yards

-- ------------------------------------------------------------------ the travel table as points (built once)
local nodes, docks
local function Pt(map, x, y, r) return { map = map, x = x / 100, y = y / 100, r = r or TP.AIM_R } end
local function Nodes()
    if nodes then return nodes end
    nodes = {}
    local T = ns.Travel
    for id, f in pairs(T and T.FP or {}) do
        local p = Pt(f[1], f[2], f[3])
        p.node, p.side, p.npc = id, f[4], f[5] or nil
        -- (round 25) the walking map pins "fp:<node>" to the flight master's own surface (Orgrimmar's tower top, not
        -- the ground 52 yd under it; tools\import\walkmap.lua); no pin in the map = the walk as before
        p.pin = "fp:" .. id
        nodes[id] = p
    end
    return nodes
end
local function Legs()
    if docks then return docks end
    docks = {}
    local T = ns.Travel
    for key, l in pairs(T and T.Leg or {}) do
        if type(l.dock) == "table" and type(l.to) == "table" then
            local d = Pt(l.dock[1], l.dock[2], l.dock[3], math.min(l.dock[4] or 25, 25))
            -- (round 12) a dock on a tower: the walking map pins "dock:<leg>" to its platform (the walk ends on top)
            if type(l.dock[5]) == "number" then d.pin = "dock:" .. key end
            local t = Pt(l.to[1], l.to[2], l.to[3])
            docks[#docks + 1] = { key = key, kind = l.kind or "boat", faction = l.faction or "both", dock = d, to = t,
                s = (tonumber(l.every) or 5) * 30 + (tonumber(l.rideMin) or 2) * 60 }
        end
    end
    table.sort(docks, function(a, b) return a.key < b.key end)
    return docks
end
local teleportPts = {}
local function TeleportPt(id)
    local t = TP.TELEPORTS[id]
    if not (t and t.to) then return nil end
    teleportPts[id] = teleportPts[id] or Pt(t.to[1], t.to[2], t.to[3])
    return teleportPts[id]
end
-- the class-only gossip flights for one class and side: { { id, npc, aim = NPC point, to = node, s }, ... }
local gossipFor = {}
local EMPTY = {}
function TP.GossipFor(class, side)
    if type(class) ~= "string" or type(side) ~= "string" then return EMPTY end
    local key = class .. ":" .. side
    if gossipFor[key] then return gossipFor[key] end
    local list = {}
    local T = ns.Travel
    for id, g in pairs(T and T.Gossip or EMPTY) do
        if g[1] == class and g[2] == side and type(g[7]) == "number" and type(g[8]) == "number" then
            local p = Pt(g[4], g[5], g[6])
            p.npc = g[3]
            list[#list + 1] = { id = id, npc = g[3], aim = p, to = g[7], s = g[8] }
        end
    end
    table.sort(list, function(a, b) return a.id < b.id end)
    gossipFor[key] = list
    return list
end

-- Forget the point lists made from the travel table (tests swap the table; nothing else needs it).
function TP.ResetData()
    nodes, docks, teleportPts, gossipFor = nil, nil, {}, {}
    TP.version = TP.version + 1
    TP.taxiVersion = TP.taxiVersion + 1
end

-- ------------------------------------------------------------------ flights over the known nodes
-- env.known(node) -> true when the player has it; env.side "A" / "H". The graph is kept per env.graphKey.
local graphs = setmetatable({}, { __mode = "k" })
local function Graph(env)
    local g = graphs[env]
    if g and g.key == env.graphKey then return g end
    g = { key = env.graphKey, ids = {}, dist = {} }
    local T = ns.Travel
    for id, p in pairs(Nodes()) do
        if (p.side == env.side or p.side == "N") and env.known(id) == true and T.Flight[id] then
            Fill(p)
            if p.c then g.ids[#g.ids + 1] = id end
        end
    end
    table.sort(g.ids)
    graphs[env] = g
    return g
end
-- seconds from node s to every known node (Dijkstra; hops only over known nodes), cached per graph
local function From(g, s)
    if g.dist[s] then return g.dist[s] end
    local F, d, done = ns.Travel.Flight, { [s] = 0 }, {}
    while true do
        local u, best = nil, huge
        for _, id in ipairs(g.ids) do
            local v = d[id]
            if v and not done[id] and v < best then u, best = id, v end
        end
        if not u then break end
        done[u] = true
        local edges = F[u]
        if edges then
            for _, id in ipairs(g.ids) do
                local e = edges[id]
                if e and not done[id] and best + e < (d[id] or huge) then d[id] = best + e end
            end
        end
    end
    g.dist[s] = d
    return d
end
-- the NEAR known nodes nearest to p on its land: { node ids }
local function Nearest(g, p)
    local list = {}
    for _, id in ipairs(g.ids) do
        local n = Nodes()[id]
        local y = Yards(p, n)
        if y < huge then list[#list + 1] = { id = id, y = y } end
    end
    table.sort(list, function(a, b) if a.y ~= b.y then return a.y < b.y end return a.id < b.id end)
    for k = TP.NEAR + 1, #list do list[k] = nil end
    return list
end
-- best flight from p to q: seconds, start node, end node (nil when none)
local function Fly(p, q, env)
    local g = Graph(env)
    if #g.ids < 2 then return nil end
    local starts, ends = Nearest(g, p), Nearest(g, q)
    local best, bs, be = huge, nil, nil
    for _, s in ipairs(starts) do
        local d = From(g, s.id)
        for _, e in ipairs(ends) do
            local f = e.id ~= s.id and d[e.id]
            if f then
                local t = s.y * TP.WALK_F / env.speed + TP.TAKEOFF + f + TP.LANDING + e.y * TP.WALK_F / env.speed
                if t < best then best, bs, be = t, s.id, e.id end
            end
        end
    end
    if bs then return best, bs, be end
    return nil
end
local function WalkOrFly(p, q, env)
    local w = Yards(p, q) * TP.WALK_F / env.speed
    local f, s, e = Fly(p, q, env)
    if f and f < w then return f, s, e end
    return w
end
-- the best class gossip flight from p (a point on the NPC's map) to q: seconds, entry (nil when none). One gossip
-- per chain: the rest after landing is a walk or a known-node flight, never another gossip.
local function GossipFrom(p, q, env)
    local best, be = huge, nil
    for _, e in ipairs(env.gossip or EMPTY) do
        if p.map == e.aim.map then
            Fill(e.aim)
            local a = Yards(p, e.aim)
            local land = Nodes()[e.to]
            if a < huge and land then
                local rest = WalkOrFly(Fill(land), q, env)
                local c = a * TP.WALK_F / env.speed + TP.TAKEOFF + e.s + TP.LANDING + rest
                if c < best then best, be = c, e end
            end
        end
    end
    return best, be
end
TP.GossipFrom = GossipFrom

-- (2026-12-22, the boat Auberdine > Rut'theran: at sea the only way was that same boat again, so its dock was picked
-- afresh all the way over, and held after landing) does ride l end where p stands? Then it is no way on from here.
local function EndsHere(l, p)
    Fill(p)
    Fill(l.to)
    if not (p.c and l.to.c) or p.c ~= l.to.c then return false end
    local dx, dy = p.wx - l.to.wx, p.wy - l.to.wy   -- (the lands don't matter: it can be an island's own pier)
    return dx * dx + dy * dy <= TP.LANDED * TP.LANDED
end
local function LegOf(key)
    for _, l in ipairs(Legs()) do if l.key == key then return l end end
end

-- ------------------------------------------------------------------ the rule
-- p = from, g = goal (map points, 0-1); env = { side, faction, class, speed, known(node), graphKey, walkYards?,
-- noWalk?, bind = point | nil (hearth ready, bind known, not kept for the route), spells = { [id] = true } (known,
-- ready, rune in the bags; bind spells need env.recall = bind point), gossip = TP.GossipFor(class, side) | nil }.
-- Returns best = { kind, cost, aim, node, to, leg, spell, item } | nil (walking is best), and the walk seconds.
function TP.Best(p, g, env)
    Fill(p)
    Fill(g)
    if not (p.c and g.c) then return nil end
    local straight = Yards(p, g)
    local walkY = env.walkYards or (straight < huge and straight * (env.noWalk and TP.NOWALK_F or TP.WALK_F)) or huge
    local walk = walkY / env.speed
    if walk < TP.FAR_S then return nil, walk end
    local best = { kind = "walk", cost = walk }
    local function Try(kind, cost, fields)
        if cost < best.cost then
            fields.kind, fields.cost = kind, cost
            best = fields
        end
    end
    local f, s, e = Fly(p, g, env)
    if f then Try("fly", f, { aim = Nodes()[s], node = s, to = e }) end
    local gc, ge = GossipFrom(p, g, env)
    if ge then Try("gossip", gc, { aim = ge.aim, gossip = ge.id, npc = ge.npc, to = ge.to }) end
    for _, l in ipairs(Legs()) do
        local cd, ct = TP.CAPITALS[l.dock.map], TP.CAPITALS[l.to.map]
        if (l.faction == "both" or l.faction == env.faction) and (not cd or cd == env.faction)
            and (not ct or ct == env.faction) and not EndsHere(l, p) then
            Fill(l.dock)
            Fill(l.to)
            local a = Yards(p, l.dock)
            if a < huge then
                local rest = WalkOrFly(l.to, g, env)
                if rest < huge then Try(l.kind, a * TP.WALK_F / env.speed + l.s + rest, { aim = l.dock, leg = l.key }) end
            end
        end
    end
    if env.bind then
        local rest = WalkOrFly(Fill(env.bind), g, env)
        if rest < huge then Try("hearth", TP.CAST + TP.LOAD + rest, { item = TP.HEARTH }) end
    end
    -- (2026-12-07) in spell id order: two spells of the same cost always give the same pick (pairs() order differs
    -- between sessions)
    local spellIds = {}
    for id in pairs(env.spells or {}) do spellIds[#spellIds + 1] = id end
    table.sort(spellIds)
    for _, id in ipairs(spellIds) do
        local t = TP.TELEPORTS[id]
        local land = t and (t.bind and env.recall or TeleportPt(id))
        if land then
            local rest = WalkOrFly(Fill(land), g, env)
            -- a teleport landing on a class flight NPC's map: teleport + gossip flight is one pick
            local gr, lg = GossipFrom(land, g, env)
            if lg and gr < rest then
                Try("spell", TP.CAST + TP.LOAD + gr, { spell = id, gossip = lg.id, npc = lg.npc, to = lg.to })
            elseif rest < huge then
                Try("spell", TP.CAST + TP.LOAD + rest, { spell = id })
            end
        end
    end
    if best.kind == "walk" then return nil, walk end
    local save = walk - best.cost
    if walk < huge and (save < TP.MIN_SAVE or save < TP.MIN_PCT * walk) then return nil, walk end
    best.save = save
    return best, walk
end

-- ------------------------------------------------------------------ the player's side of it
local function Co() return ns.Compat end
local function Ready(s, d)
    if s == nil or d == nil then return false end   -- secret / unknown: not offered (tos)
    return d <= 1.5 or s + d <= Co().Now()
end

local function Speed(level)
    local guess = (level or 1) >= TP.MOUNT_LEVEL and TP.SPEED_MOUNT or TP.SPEED_FOOT
    local rs = Co().RunSpeed and Co().RunSpeed() or nil
    if type(rs) == "number" and rs > guess and rs < 60 then return rs end
    return guess
end

-- route look-ups around the current step, cached per guide position
local routeCache = { top = nil, pos = nil }
local function StepSpot(s)
    if s and s.map and s.x and s.y then return { map = s.map, x = s.x, y = s.y } end
    return nil
end
local function StepSeconds(s)
    if s.type == "accept" or s.type == "turnin" then return 15 end
    if s.type == "objective" or s.type == "grind" or s.type == "useitem" then return 150 end
    return 10
end
-- Does the route's own hearth step come within the stone's cooldown (+ a pad)? Then the stone is kept for it.
local function Reserved(top)
    if not (top and top.Step and top.pos) then return false end
    if routeCache.top == top and routeCache.pos == top.pos and routeCache.reserved ~= nil then return routeCache.reserved end
    local n = top.Count and top:Count() or top.pos
    local t, last, reserved = 0, nil, false
    -- the route's scan (Engine\Guide.lua Scan) answers this without decoding rows (and without emptying the step cache)
    local a = top.Scan and top:Scan()
    local probe = {}
    for i = top.pos, math.min(n, top.pos + TP.RESERVE_STEPS) do
        local s
        if a then
            if a.has[i] then
                s = top:Probe(a, i, probe)
                probe.id, probe.type, probe.map, probe.x, probe.y = a.id[i] or nil, a.type[i], a.map[i] or nil, a.x[i] or nil, a.y[i] or nil
            end
        else
            s = top:Step(i)
        end
        if s and (not top.Applicable or top:Applicable(s)) and not (top.Skipped and top:Skipped(s)) then
            if s.type == "hearth" and i > top.pos then reserved = true break end
            t = t + StepSeconds(s)
            local sp = StepSpot(s)
            if sp then
                if last then
                    local d = Geo().Distance(last.map, last.x, last.y, sp.map, sp.x, sp.y)
                    if d then t = t + d / TP.SPEED_FOOT end
                end
                last = sp
            end
            if s.type == "fly" or s.type == "ride" then t = t + 180 end
            if t > TP.HEARTH_CD + TP.RESERVE_PAD then break end
        end
    end
    routeCache.top, routeCache.pos, routeCache.reserved = top, top.pos, reserved
    return reserved
end
-- The bind spot: the innkeeper seen at the bind (GameState), else the route's last sethearth step for the same inn.
local function BindPoint(top)
    local GS, T = ns.GameState, ns.Travel
    local npc = GS and GS.BindNpc and GS.BindNpc()
    local inn = npc and T and T.Inn and T.Inn[npc]
    if inn then return Pt(inn[1], inn[2], inn[3]) end
    local bind = GS and GS.bind
    if type(bind) ~= "string" or not (top and top.Step and top.pos) then return nil end
    local a = top.Scan and top:Scan()
    for i = top.pos, math.max(1, top.pos - 400), -1 do
        -- only the sethearth rows are decoded (the scan knows each row's type)
        local s = (not a or a.type[i] == "sethearth") and top:Step(i) or nil
        if s and s.type == "sethearth" and s.inn == bind then
            local spawn = s.npc and T and T.Inn and T.Inn[s.npc]
            if spawn then return Pt(spawn[1], spawn[2], spawn[3]) end
            local sp = StepSpot(s)
            if sp then return sp end
            return nil
        end
    end
    return nil
end

local envLive = { graphKey = 0 }
-- The live env for the player (nil when the feature can't work: no faction, no travel table).
local function LiveEnv(top)
    local E = ns.Engine
    local ctx = E and E.ctx or {}
    local faction = ctx.faction
    if faction ~= "Alliance" and faction ~= "Horde" then return nil end
    local env = envLive
    env.faction, env.side, env.class = faction, faction == "Alliance" and "A" or "H", ctx.class
    env.speed = Speed(ctx.level)
    env.known = function(node) return ns.Taxi and ns.Taxi.Known(node) == true end
    env.graphKey = TP.taxiVersion
    local C = Co()
    -- hearth: in the bags, cooldown read and ready, bind spot known, not kept for the route's own hearth step
    env.bind = nil
    if (C.ItemCount(TP.HEARTH) or 0) > 0 and Ready(C.ItemCooldown(TP.HEARTH)) and not Reserved(top) then
        env.bind = BindPoint(top)
    end
    env.recall = nil
    env.spells = {}
    for id, t in pairs(TP.TELEPORTS) do
        if t.class == env.class and (not t.faction or t.faction == faction) and C.IsPlayerSpell
            and C.IsPlayerSpell(id) == true and C.SpellCooldown and Ready(C.SpellCooldown(id))
            and (not t.rune or (C.ItemCount(TP.RUNE) or 0) > 0) then
            if t.bind then
                local b = BindPoint(top)
                if b then env.spells[id], env.recall = true, b end
            else
                env.spells[id] = true
            end
        end
    end
    -- class-only gossip flights: this class and side only (everyone else gets an empty list)
    env.gossip = TP.GossipFor(env.class, env.side)
    env.walkYards, env.noWalk = nil, nil
    return env
end
TP.LiveEnv = LiveEnv

local function L() return ns.L end
local function Minutes(s) return math.max(1, floor(s / 60 + 0.5)) end
local function NodeName(id)
    local n = ns.Taxi and ns.Taxi.Name(id)
    if type(n) == "string" and n ~= "" then return n end
    local p = Nodes()[id]
    return (p and Co().MapName(p.map)) or L().VIA_TRAVEL_FM
end
-- a gossip flight's landing: the flight point's name up to its comma ("Rut'theran Village"), else the map name,
-- never empty
local function LandingName(id)
    local n = ns.Taxi and ns.Taxi.Name(id)
    if type(n) == "string" and n ~= "" then
        n = n:match("^([^,]+)") or n
        if n ~= "" then return n end
    end
    local p = Nodes()[id]
    local m = p and Co().MapName(p.map)
    if type(m) == "string" and m ~= "" then return m end
    return L().VIA_TRAVEL_THERE
end
-- the class flight NPC's name (enUS keys NPC_<id>; English until v1.0), else "the flight master"
local function NpcName(id)
    local n = id and L()["NPC_" .. tostring(id)]
    if type(n) == "string" and n ~= "" then return n end
    return L().VIA_TRAVEL_FM
end
TP.NpcName = NpcName

-- a place name put inside a sentence: "The Barrens" -> "the Barrens" (SmartRoute.InSentence, the one helper)
local function Mid(s)
    local SR = ns.SmartRoute
    return (SR and SR.InSentence) and SR.InSentence(s) or s
end

-- The hint line of a pick (enUS keys VIA_TRAVEL_*; names read in game).
function TP.HintOf(b)
    local Lx, U = L(), ns.U
    local text
    if b.kind == "gossip" then
        text = U.Fill(Lx.VIA_TRAVEL_GOSSIP, { npc = NpcName(b.npc), to = Mid(LandingName(b.to)) })
    elseif b.kind == "spell" and b.gossip then
        text = U.Fill(Lx.VIA_TRAVEL_SPELL_GOSSIP, { spell = Co().SpellName and Co().SpellName(b.spell) or Lx.VIA_TRAVEL_TELEPORT,
            npc = NpcName(b.npc), to = Mid(LandingName(b.to)) })
    elseif b.kind == "fly" then
        text = U.Fill(Lx.VIA_TRAVEL_FLY, { from = Mid(NodeName(b.node)), to = Mid(NodeName(b.to)) })
    elseif b.kind == "boat" or b.kind == "zeppelin" or b.kind == "tram" then
        local l = ns.Travel.Leg[b.leg]
        local to = l and l.to and Co().MapName(l.to[1]) or Lx.VIA_TRAVEL_THERE
        text = U.Fill(Lx["VIA_TRAVEL_" .. b.kind:upper()], { to = Mid(to) })
    elseif b.kind == "hearth" then
        local inn = ns.GameState and ns.GameState.bind
        text = U.Fill(Lx.VIA_TRAVEL_HEARTH, { inn = (type(inn) == "string" and inn ~= "") and Mid(inn) or Lx.REMIND_INN })
    elseif b.kind == "spell" then
        text = U.Fill(Lx.VIA_TRAVEL_SPELL, { spell = Co().SpellName and Co().SpellName(b.spell) or Lx.VIA_TRAVEL_TELEPORT })
    end
    if not text then return nil end
    if b.save and b.save < huge then text = text .. U.Fill(Lx.VIA_TRAVEL_SAVES, { n = Minutes(b.save) }) end
    return text
end

local function On()
    return ns.Settings and ns.Settings.Get("smartTravel") ~= false and ns.Feature.IsOn("smartarrow") ~= false
end

local function Set(pick)
    local st = TP.state
    if st.pick == pick then return end
    st.pick = pick
    TP.picks = TP.picks + 1
    local kind, id = TP.Button()
    TP.lastButton = tostring(kind) .. ":" .. tostring(id)
    ns.Bus.Fire("TravelPicked", pick)
end

function TP.Clear()
    local st = TP.state
    st.target, st.at, st.map, st.x, st.y, st.version = nil, nil, nil, nil, nil, nil
    Set(nil)
end

-- Is this pick still possible (a cooldown started, the spell / stone is gone, left the gossip NPC's map)?
local function HasGossip(env, id)
    for _, e in ipairs(env.gossip or EMPTY) do if e.id == id then return e end end
    return nil
end
local function StillOk(pick, env, map)
    if pick.kind == "hearth" then return env.bind ~= nil end
    if pick.kind == "spell" then return env.spells[pick.spell] == true and (not pick.gossip or HasGossip(env, pick.gossip) ~= nil) end
    if pick.kind == "fly" then return env.known(pick.node) and env.known(pick.to) end
    if pick.kind == "gossip" then
        local e = HasGossip(env, pick.gossip)
        return e ~= nil and e.aim.map == map
    end
    return true
end
local function Same(a, b)
    return a.kind == b.kind and a.node == b.node and a.leg == b.leg and a.spell == b.spell and a.gossip == b.gossip
end
-- (2026-12-11, routing F, keeper J3) TP.FOLLOW: a held pick is judged by the arrow's own walk to its aim (yards still
-- to go along the planned walk, SmartRoute.RouteLeft) and by its cost from where you stand now
TP.FOLLOW = true
-- yards still to go along the arrow's walk to aim from map / x / y (nil: the arrow isn't leading there)
local function FollowLeft(aim, map, x, y)
    -- (2026-12-19) along the new arrow's way when it leads (Engine\LeadRide.lua)
    local LRd = ns.LeadRide
    if LRd and LRd.Leads() then return LRd.Left(aim, map, x, y) end
    local SR = ns.SmartRoute
    local st = SR and SR.state
    local tg = st and st.target
    if not (tg and st.route and st.i and SR.RouteLeft) then return nil end
    if tg ~= aim and not (tg.map == aim.map and tg.x == aim.x and tg.y == aim.y) then return nil end
    local ok, v = pcall(SR.RouteLeft, st.route, st.i, { map = map, x = x, y = y })
    return ok and v or nil
end
-- the held pick's cost from p (to goal g): a flight's walk to its start node + the flight + the walk on; other kinds
-- keep the cost they were picked with
local function CostNow(pick, p, g, env)
    if not (pick and pick.kind == "fly" and pick.node and pick.to and env) then return pick and pick.cost end
    local s, e = Nodes()[pick.node], Nodes()[pick.to]
    if not (s and e) then return pick.cost end
    Fill(p) Fill(g) Fill(s) Fill(e)
    local f = From(Graph(env), pick.node)[pick.to]
    local a, b = Yards(p, s), Yards(e, g)
    if not f or a == huge or b == huge then return pick.cost end
    return a * TP.WALK_F / env.speed + TP.TAKEOFF + f + TP.LANDING + b * TP.WALK_F / env.speed
end

-- Per arrow poll (4 / s): the pick for target t with the player at map / x / y, or nil. Cheap between re-checks.
function TP.Pick(t, map, x, y)
    local st = TP.state
    if not (t and map and On()) then
        if st.pick or st.target then TP.Clear() end
        return nil
    end
    -- the route's own travel step, a spot-less step, or "point straight" for this target: nothing
    local SR = ns.SmartRoute
    if TP.NO_PICK_TYPES[t.type] or not (t.map and t.x and t.y) or (SR and SR.straightFor == t) then
        if st.target ~= t then TP.Clear() st.target = t end
        return nil
    end
    local C = Co()
    -- no new work on a flight, while dead or in combat (tos: no new behaviour in combat): keep what there is
    local frozen = (C.OnTaxi and C.OnTaxi()) or (ns.GameState and (ns.GameState.dead or ns.GameState.ghost))
        or (C.InCombat and C.InCombat())
    if frozen then return st.target == t and st.pick or nil end
    local now = C.Now()
    -- (off the boat / zeppelin / tram on the far side: the ride is over, look again at once)
    local rode = st.target == t and st.pick and st.pick.leg and LegOf(st.pick.leg)
    local over = rode and EndsHere(rode, { map = map, x = x, y = y }) or false
    -- (2026-12-22, rutheran>auberdine: 60 s out at sea the boat you sit on counted as "left behind", was worked out again
    -- from the water, and the arrow turned back to the dock) the ride that carries you right now is kept
    local A = ns.Arrow
    if rode and not over and A and A.Carried and A.Carried(st.pick.leg, now) then return st.pick end
    if not over and st.target == t and st.version == TP.version and st.at then
        local moved = (st.map == map) and Geo().Distance(map, x, y, st.map, st.x, st.y) or huge
        local wait = (moved or huge) >= TP.MOVE_YARDS and TP.EVERY or TP.IDLE_EVERY
        if now - st.at < wait then return st.pick end
    end
    TP.works = TP.works + 1
    local _, top = ns.Engine.Current()
    local env = LiveEnv(top)
    local old = st.target == t and st.pick or nil
    st.target, st.at, st.map, st.x, st.y, st.version = t, now, map, x, y, TP.version
    if not env then Set(nil) return nil end
    -- a step with a baked walk from where the route comes from: its real length when the player is near its start
    local best = TP.Best({ map = map, x = x, y = y }, { map = t.map, x = t.x, y = t.y }, env)
    if old and StillOk(old, env, map) then
        -- hold: near the flight master / dock, or the new way isn't clearly better. Never a pick the player has
        -- left behind (flown / sailed on, or walked well away from its start): that one is worked out again.
        local near = old.aim and Geo().Distance(map, x, y, old.aim.map, old.aim.x, old.aim.y)
        local stale = old.aim and (not near or near > (old.fromYards or huge) + TP.LOCK_YARDS)
        -- a spell / hearth pick has no aim to hold near: once walking is best (the player got there another way,
        -- or the walk is now shorter than FAR_S) it is dropped, never kept as a stale "Cast ..." line + button
        if not old.aim and not best then stale = true end
        if over then stale = true end
        -- (2026-12-11, routing F, keeper J3: Razor Hill -> Ratchet's flight master over Durotar's ridge, the pick
        -- flipped to the Crossroads 350 reads on) the arrow's walk to the aim, followed: the straight line to it grows
        -- on a walk round a ridge, so a pick is left behind only when the walk still to go grew too
        local left = TP.FOLLOW and old.aim and FollowLeft(old.aim, map, x, y)
        if left then
            -- (2026-12-22, dsw-go-goldshire: the tram picked 45 yd from its dock and ridden before the next look: the first
            -- walk ever read was the one back from Stormwind, 3961 yd, so it was "the least so far" and the arrow held
            -- on to the Ironforge dock for 2.5 minutes) only a walk read before can say you are still on your way there
            local least = old.leftMin
            if stale and not over and least and left <= least + TP.LOCK_YARDS then stale = false end
            if not least or left < least then old.leftMin = left end
        end
        -- (and the held pick's own cost from here, not from where it was picked: a pick half walked looked dearer
        -- than it is, so a late, slightly better one took over)
        local oldCost = TP.FOLLOW and CostNow(old, { map = map, x = x, y = y }, { map = t.map, x = t.x, y = t.y }, env) or old.cost
        if not stale and ((near and near <= TP.LOCK_YARDS) or not best or Same(best, old)
            or best.cost > (oldCost or huge) - TP.HOLD_S) then
            if best and Same(best, old) then
                old.cost, old.save = best.cost, best.save
                old.hint = TP.HintOf(old)
            end
            return old
        end
    end
    if best then
        best.target = t
        best.hint = TP.HintOf(best)
        best.fromYards = best.aim and Geo().Distance(map, x, y, best.aim.map, best.aim.x, best.aim.y) or nil
    end
    Set(best)
    return best
end

-- The point the arrow / path line lead to for target t (the flight master / dock), or nil.
function TP.AimFor(t)
    local p = TP.state.pick
    if p and TP.state.target == t then return p.aim end
    return nil
end

-- The hint of the current pick, or nil.
function TP.Hint()
    local p = TP.state.pick
    return p and p.hint or nil
end

-- What the step button should offer (p3-interface.md): "item", 6948 | "spell", id | nil.
function TP.Button()
    local p = TP.state.pick
    if not p or not On() then return nil end
    local A = ns.Arrow
    if A and (A.source ~= "step" or A.target ~= TP.state.target) then return nil end
    if p.kind == "hearth" then return "item", TP.HEARTH end
    if p.kind == "spell" and TP.SPELLS[p.spell] then return "spell", p.spell end
    return nil
end

-- addon-dev question 1: the button's answer also hangs on the arrow's source / target; when only those change,
-- fire TravelPicked too so the step button never lags (called by Arrow.SetTarget and after every pick change).
TP.lastButton = ""
function TP.CheckButton()
    local kind, id = TP.Button()
    local key = tostring(kind) .. ":" .. tostring(id)
    if key ~= TP.lastButton then
        TP.lastButton = key
        ns.Bus.Fire("TravelPicked", TP.state.pick)
    end
end

local function Bump()
    TP.version = TP.version + 1
    routeCache.top, routeCache.pos, routeCache.reserved = nil, nil, nil
end
TP.Bump = Bump

ns.Bus.On("Login", TP, function()
    -- ZoneChanged: after a teleport (Moonglade) the teleport + gossip pick becomes the gossip pick at once
    for _, ev in ipairs({ "BindChanged", "ItemsChanged", "StepChanged", "LevelChanged", "ZoneChanged" }) do
        ns.Bus.On(ev, TP, Bump, "travelpick")
    end
    -- the flight graph depends on the known flight paths only: it is rebuilt after a TaxiChanged, not on every Bump
    ns.Bus.On("TaxiChanged", TP, function() TP.taxiVersion = TP.taxiVersion + 1 Bump() end, "travelpick")
    ns.Bus.On("SettingsChanged", TP, function(_, key)
        if key == "smartTravel" or key == "smartArrow" or key == "arrowMode" then
            Bump()
            if not On() then TP.Clear() end
        end
    end, "travelpick")
end, "travelpick", 46)

-- Self-test: the rule on made-up points (no player position needed).
ns.SelfChecks[#ns.SelfChecks + 1] = { label = "travelpick", fn = function(h)
    h.Count()
    for id in pairs(TP.TELEPORTS) do
        if not TP.SPELLS[id] then h.Problem("travelpick: spell list out of step") end
    end
    for _, k in ipairs({ "VIA_TRAVEL_FLY", "VIA_TRAVEL_BOAT", "VIA_TRAVEL_ZEPPELIN", "VIA_TRAVEL_TRAM", "VIA_TRAVEL_HEARTH",
        "VIA_TRAVEL_SPELL", "VIA_TRAVEL_SAVES", "VIA_TRAVEL_GOSSIP", "VIA_TRAVEL_SPELL_GOSSIP" }) do
        if not ns.L[k] then h.Problem("travelpick: no text " .. k) end
    end
    if TP.Land(1457, 0.5, 0.5) ~= "teldrassil" then h.Problem("travelpick: Darnassus isn't on Teldrassil") end
    local p = TP.state.pick
    if p then h.Info("travelpick: " .. tostring(p.kind) .. " saves " .. tostring(p.save and floor(p.save) or "?") .. " s") end
end }
