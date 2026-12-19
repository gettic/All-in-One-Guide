-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- v0.3 game data recording, rev 8 (the 42 data gaps and their tos check): the world and movement
-- kinds, hung on Data\Gather.lua's points like Data\GatherMore.lua (loads after it; also ships unchanged in the
-- All-in-One Guide Data Helper). Same hard rules: own character only, NPC / object ids only from Creature / Vehicle /
-- GameObject GUIDs, no names, no other players, gains only, a secret or nil value skips the record, "Don't record"
-- stops everything (G.Stop fires "stop": the move ticker ends, no event stays).
-- Kinds: walk (A1 edges), ind (A2 indoors cells), door (A3), wat (A5 swim / breath / fatigue cells),
-- ledge (A6 falls), stuck (A7), ride (A8 boats / zeppelins / trams), tele (A9), fcost (A10), hcd (A11), gwp (A12),
-- aggro (A13), chase (A14), pack (A16), mspd (V5), vig (C9), apoi + hday (C10); death cause band dc (C4, on GatherMore's
-- death record); the reset hours (C8) are in the page header (Gather.lua); real-player arrow checks (2026-12-07):
-- reach (N1), walk letters a / n (N2), alost (N3).
-- Movement kinds (G.SORTED) are written sorted by key with no time, step or order field (tos A1 fix). The sampler runs
-- only between PLAYER_STARTED_MOVING and PLAYER_STOPPED_MOVING: one 1 s ticker that only checks IsFalling, with one
-- position sample every 5th tick; it stops when not moving, on a taxi, at logout, when recording is off and when the
-- position is secret / nil (instances). Cells: 0.5 % squares, cell number = x index * 1000 + y index (index = coord %
-- * 2, 0-199).
-- Rev 9 (2026-12-11, recorder floor plan, tos ok with conditions): no height at all. The game's own position read
-- gives 0 for the height on 16001 (warcraft.wiki.gg, the unit position API page: "Always 0"), so the old 5-yard bands (zb, the ":z" edge part, A4's lift
-- edges) were dead and are gone. Instead: a fall is timed with IsFalling (a 0.2 s ticker only while falling) and its
-- drop worked out from the fall time (ledge dz); a floor tag ("f<n>", 0 = the ground, 1 = an open top over a roofed
-- ground) rides inside walk edge / ind cell entries, only where there is evidence (the walking map's surfaces with the
-- indoors flag, an NPC / flight master pinned on the walking map, a fall from a known floor). Guide only: the Data
-- Helper has no walking map, so it writes falls and indoors flips but no floor tag.
local _, ns = ...
local G = ns.Gather
if not G then return end
local Co = ns.Compat
local Bump = G.Bump
local W = { TICK = 1, EVERY = 5, JUMP = 20, STILL = 3, SPELL_AGE = 15, RIDE_AGE = 600,
    LOAD_AGE = 120, RIDE_MIN = 20, HEARTH = 6948, HEARTH_SPELL = 8690, RIDING = 762, IND_KEEP = 2000, DEDUPE = 400 }
G.World = W

-- kinds written sorted by key (no walking order on the page) and the per-batch caps (pages hold 3000 characters)
-- (2026-12-07, real-player arrow checks N1 / N3: reach, alost; checked against Blizzard's rules)
for _, k in ipairs({ "walk", "ind", "wat", "door", "ledge", "stuck", "chase", "tele", "ride", "reach", "alost" }) do
    G.SORTED[k] = true
end
for k, n in pairs({ walk = 8, ind = 4, wat = 4, door = 30, ledge = 20, stuck = 30, chase = 30, ride = 10, tele = 20,
    fcost = 60, gwp = 40, aggro = 40, pack = 40, mspd = 20, vig = 40, apoi = 30, hday = 10, reach = 40, alost = 30 }) do
    G.KCAP[k] = n
end

local S = {}             -- this session's in-memory state (fresh at every start)
W.S = function() return S end
local function Now() return Co.Now() end

-- G.Handle(event, fn): adds fn to the recorder's handler for `event` (registered with the others while recording,
-- none while off); an event the client doesn't know is left out (C_EventUtils.IsEventValid)
function G.Handle(ev, fn)
    if not Co.EventOk(ev) then return false end
    local old = G.HANDLERS[ev]
    if old then
        G.HANDLERS[ev] = function(...) old(...) fn(...) end
    else
        G.HANDLERS[ev] = fn
        G.EVENTS[#G.EVENTS + 1] = ev
    end
    return true
end
local Handle = G.Handle

-- ------------------------------------------------------------------ where (0.5 % cells)
local function Read()
    local m = Co.PlayerMap()
    if not m then return nil end
    local x, y = Co.PlayerPos(m)
    if not x then return nil end
    local xi, yi = math.min(199, math.floor(x * 200)), math.min(199, math.floor(y * 200))
    return { m = m, x = x, y = y, xi = xi, yi = yi, pc = xi * 1000 + yi }
end
W.Read = Read
-- an ind cell entry: the cell, with its floor tag when known (rev 9)
local function CellF(p) return p.fl and (p.pc .. ":f" .. p.fl) or tostring(p.pc) end
local function Whole(v) return math.floor(v * 100) end
local function Cell5(p) return G.Cell(p.x * 100, p.y * 100, G.CELL) end
local function Seen(set, key, cap)
    if set[key] then return true end
    if (set.n or 0) >= (cap or W.DEDUPE) then return true end
    set[key] = true
    set.n = (set.n or 0) + 1
    return false
end
W.Seen = Seen
local function RecentSpell()
    local sp = S.spell
    if sp and Now() - sp.t <= W.SPELL_AGE then return sp.id end
    return nil
end
-- the instance / continent map id (GetInstanceInfo's 8th; 0 = Eastern Kingdoms), nil when unknown
local function InstMap()
    local f = Co.fn.InstanceInfo
    if not f then return nil end
    local ok, v = pcall(function() return select(8, f()) end)
    v = ok and Co.Num(v) or nil
    return v and v >= 0 and v or nil
end

-- ------------------------------------------------------------------ floors (rev 9, guide only)
-- The floor tag of where you stand, only from evidence (never a guess; unknown = nil = left off the entry):
--   * the walking map (AllinOneGuide_WalkMap, read only and only when the arrow already loaded it) has one surface
--     at your spot and the indoors flag fits it (roofed / open): 0;
--   * of the spot's surfaces exactly one fits the game's indoors flag (roofed / open): 0 for the land's own surface,
--     1 for an open top over a roofed ground (a tower's top, a roof terrace); anything else unknown (an inn's two
--     roofed floors, a cave under a hill);
--   * a mark on this 0.5 % cell from the last W.FL_AGE s: the floor of the NPC / flight master you just talked to
--     (its pin on the walking map, within W.PIN_NEAR cells of you), or one floor under the one a fall started on.
-- Own player only; no range or distance to any unit is read (tos part 3).
W.ROOF = 4             -- the walking map's kind of a roofed surface (Engine\Ground.lua: GROUND 1, ROAD 2, WATER 3, ROOF 4)
W.FL_AGE = 60
W.PIN_NEAR = 3
W.NPC_YD = 20
-- the walking map at the spot p: the map (ns.Ground), the cell; nil when not loaded / not this continent / Helper
local function Walkmap(p)
    if ns.HELPER or not p then return nil end
    local GR, Geo = ns.Ground, ns.Geo
    if not (GR and Geo and Geo.World) then return nil end
    local cont, wx, wy = Geo.World(p.m, p.x, p.y)
    if not (cont and GR.raw[cont] and type(wx) == "number" and type(wy) == "number") then return nil end
    local M = GR.Open(cont)
    if not M then return nil end
    local gx, gy = GR.Cell(M, wx, wy)
    return M, gx, gy, cont, wx, wy
end
local function KindAt(M, gx, gy, l)
    local GR = ns.Ground
    return GR.Kind(M, GR.Spot(M, gx, gy, l))
end
-- the floor of surface l of a cell: 0 = the land's own surface (or the only one), 1 = the cell's only open surface
-- over a roofed ground; nil = can't say
local function FloorOf(M, gx, gy, l)
    local GR = ns.Ground
    local n = GR.Count(M, gx, gy)
    if n == 1 then return 0 end
    if n < 2 or not l then return nil end
    local g = GR.Main(M, gx, gy)
    if l == g then return 0 end
    if KindAt(M, gx, gy, g) ~= W.ROOF or KindAt(M, gx, gy, l) == W.ROOF then return nil end
    for o = 0, n - 1 do
        if o ~= l and KindAt(M, gx, gy, o) ~= W.ROOF then return nil end
    end
    return 1
end
W.FloorOf = FloorOf
local function FloorAt(p, ind)
    local M, gx, gy = Walkmap(p)
    if M then
        local n = ns.Ground.Count(M, gx, gy)
        -- one surface: 0, but only when the indoors flag fits it (outdoors on a spot whose only surface is roofed - a
        -- tower top the map lacks - is no evidence: unknown)
        if n == 1 then
            if ind ~= nil and (KindAt(M, gx, gy, 0) == W.ROOF) == ind then return 0 end
        elseif n >= 2 and ind ~= nil then
            local fit, cnt = nil, 0
            for l = 0, n - 1 do
                if (KindAt(M, gx, gy, l) == W.ROOF) == ind then fit, cnt = l, cnt + 1 end
            end
            local f = cnt == 1 and FloorOf(M, gx, gy, fit) or nil
            if f then return f end
        end
    end
    local k = S.flMark
    if k and p and k.m == p.m and k.pc == p.pc and Now() - k.t <= W.FL_AGE then return k.fl end
    return nil
end
-- p's floor tag (nil = unknown); a broken read never stops the sampler
function W.Floor(p, ind)
    if ns.HELPER or not p then return nil end
    local ok, f = pcall(FloorAt, p, ind)
    if ok and type(f) == "number" and f >= 0 and f == math.floor(f) then return f end
    return nil
end
-- an anchor: the NPC (id) or flight master (taxi node) you talk to is pinned on the walking map near you -> its floor
-- is yours, marked on your cell
local function AnchorAt(npc, node)
    local p = Read()
    local M, gx, gy, _, wx, wy = Walkmap(p)
    if not M then return end
    local GR = ns.Ground
    local pin = npc and GR.Pin(M, "npc:" .. tostring(npc)) or nil
    -- (an NPC's pin counts only within W.NPC_YD of you: the same NPC id can stand elsewhere too)
    if pin then
        local mx, my = GR.Mid(M, pin)
        if (mx - wx) ^ 2 + (my - wy) ^ 2 > W.NPC_YD ^ 2 then pin = nil end
    end
    if not pin and node then pin = GR.Pin(M, "fp:" .. node) end
    if not pin then return end
    local px, py, l = GR.Split(M, pin)
    if math.max(math.abs(px - gx), math.abs(py - gy)) > W.PIN_NEAR then return end
    local fl = FloorOf(M, px, py, l)
    if fl then S.flMark = { m = p.m, pc = p.pc, fl = fl, t = Now() } end
end
function W.Anchor(npc, node)
    if ns.HELPER or not G.on then return end
    pcall(AnchorAt, npc, node)
end

-- ------------------------------------------------------------------ real-player arrow checks (N1-N3, 2026-12-07)
-- Same hard rules as above; every line sorted (G.SORTED), capped (G.KCAP), with
-- no time, step, target, quest or order on it. In-memory times below only throttle; they are never saved.
--   reach (N1): where an NPC is really reached: npc, m, pa (0.5 % cell), inb (1 indoors / 0 outdoors), counted
--     (rev 9: no height band; the talk also anchors the floor tag, W.Anchor). From the talk / vendor / trainer windows already handled (read only); the NPC id only
--     from Co.UnitNpcId("npc") (Creature / Vehicle GUIDs: never a player, pet or object); any secret / nil part = skip.
--     (2026-12-11) inb stays off the pages while it is in G.HOLD (the Addon Manager doesn't take it yet).
--   walk letters a / n (N2): G.ArrowShown() = our own arrow frame shown (true / false), nil = unknown (Data Helper).
--   alost (N3): where the arrow got lost: m, pa, why (w = no way found, r = planned again and again, t = the
--     player kept walking away from where it pointed). G.ArrowLost(why) is the one way in.
W.REACH_AGE, W.LOST_GAP, W.LOST_KEEP = 60, 30, 200
W.LOST_RB, W.LOST_WIN = 8, 30                       -- r: this many re-plans for one target within LOST_WIN s
W.AWAY, W.AWAY_N, W.AWAY_YD = math.rad(120), 2, 20  -- t: facing this far off the arrow, AWAY_N samples running
W.LOST_WHY = { w = true, r = true, t = true }

function G.ArrowShown()
    if ns.HELPER then return nil end
    local A = ns.Arrow
    local f = A and A.frame
    local read = f and (f.IsVisible or f.IsShown)
    if not read then return nil end
    local ok, v = pcall(read, f)
    if not ok or type(v) ~= "boolean" then return nil end
    return v
end

function G.ArrowLost(why)
    if not (G.on and W.LOST_WHY[why]) then return nil end
    local p = Read()
    if not p then return nil end                    -- no / secret position (instances): nothing
    local key = table.concat({ "alost", p.m, p.pc, why }, ":")
    local seen, t = S.lostAt, Now()
    if type(seen) ~= "table" or (S.lostN or 0) >= W.LOST_KEEP then seen = {} S.lostAt, S.lostN = seen, 0 end
    if seen[key] and t - seen[key] < W.LOST_GAP then return nil end
    if not seen[key] then S.lostN = (S.lostN or 0) + 1 end
    seen[key] = t
    return G.Add(key, { k = "alost", m = p.m, pa = p.pc, why = why })
end

local function Norm(a)
    a = a % (2 * math.pi)
    if a > math.pi then a = a - 2 * math.pi end
    return a
end
-- t: called from W.Sample (every 5th tick while moving). Out of combat, arrow shown, not aboard, the target farther
-- than W.AWAY_YD; the facing secret / nil = no answer (the count starts again)
function W.Away(p, still)
    local A = ns.Arrow
    if still or not p or Co.InCombat() or G.ArrowShown() ~= true or not A or A.aboard ~= nil
        or type(A.bearing) ~= "number" or type(A.yards) ~= "number" or A.yards <= W.AWAY_YD then
        S.away = 0
        return
    end
    local facing = Co.Facing()
    if type(facing) ~= "number" then S.away = 0 return end
    if math.abs(Norm(A.bearing - facing)) < W.AWAY then S.away = 0 return end
    S.away = (S.away or 0) + 1
    if S.away == W.AWAY_N then G.ArrowLost("t") end
end

local function Reach()
    local id, what = Co.UnitNpcId("npc")
    if not (id and what == "npc") then return end
    local last, t = S.reach, Now()
    if last and last.id == id and t - last.t < W.REACH_AGE then return end   -- gossip, then its quest: once
    W.Anchor(id)
    local p = Read()
    local ind = Co.Indoors()
    if not p or ind == nil then return end
    S.reach = { id = id, t = t }
    local inb = ind and 1 or 0
    G.Add(table.concat({ "reach", id, p.m, p.pc, inb }, ":"), { k = "reach", npc = id, m = p.m, pa = p.pc, inb = inb })
end
W.Reach = Reach
for _, ev in ipairs({ "GOSSIP_SHOW", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "MERCHANT_SHOW", "TRAINER_SHOW" }) do
    Handle(ev, Reach)
end

-- r: the smart arrow planned again (not for a new target or the "point straight" switch) W.LOST_RB times for one
-- target within W.LOST_WIN s while shown. The bus event comes from the arrow's own update (Engine\SmartRoute.lua).
G.BUS.SmartRouteChanged = function(_, why)
    if why == "target" or why == "straight" or G.ArrowShown() ~= true then return end
    local SR = ns.SmartRoute
    local target = SR and SR.state and SR.state.target
    local rb, t = S.rb, Now()
    if not rb or rb.target ~= target or t - rb.at > W.LOST_WIN then
        rb = { target = target, at = t, n = 0 }
        S.rb = rb
    end
    rb.n = rb.n + 1
    if rb.n >= W.LOST_RB then
        S.rb = nil
        G.ArrowLost("r")
    end
end

-- ------------------------------------------------------------------ the move-gated sampler
local function Mode()
    local mounted, swim = Co.FlagOf("Mounted"), Co.FlagOf("Swimming")
    if swim == true then return "s", mounted, swim end
    if mounted == true then return "r", mounted, swim end
    if mounted == false and swim == false then return "f", mounted, swim end
    return "u", mounted, swim                     -- unknown (missing or secret): still an edge, no mode
end

-- a jump of more than W.JUMP cells on the same map right after a spell: a teleport / portal (A9)
local function Teleport(from, to, sp)
    G.Add(table.concat({ "tele", sp, to.m, Cell5(to) or "" }, ":"), { k = "tele", sp = sp, ma = from and from.m, mb = to.m },
        { to.x * 100, to.y * 100 })
end

function W.Sample(p, still)
    if not (G.on and p) then return end
    local mode, mounted, swim = Mode()
    local ind = Co.Indoors()
    local q = S.last
    S.last = p
    p.ind = ind
    p.fl = W.Floor(p, ind)
    if q and q.m == p.m then
        if math.max(math.abs(p.xi - q.xi), math.abs(p.yi - q.yi)) > W.JUMP then
            local sp = RecentSpell()
            if sp then Teleport(q, p, sp) end
            S.still = 1
        else
            -- A1: a step from cell to cell, counted per mode; rev 9: with the floor tags when both ends have one
            -- ("a_b:f0" same floor, "a_b:f0:f1" up a floor; a floor change inside one cell = "a_a:f0:f1")
            local both = p.fl ~= nil and q.fl ~= nil
            if p.pc ~= q.pc or (both and p.fl ~= q.fl) then
                local e = q.pc .. "_" .. p.pc
                if both then e = e .. ":f" .. q.fl .. (p.fl ~= q.fl and (":f" .. p.fl) or "") end
                local r = G.Pack("walk", p.m, { k = "walk", m = p.m }, "ed", e, mode)
                -- N2: one more letter per sample, a = our arrow was shown / n = it wasn't; none = unknown (the Data
                -- Helper has no arrow). Never a step, target or waypoint on the edge (tos N2)
                local shown = G.ArrowShown()
                local x = r and shown ~= nil and type(r.ed) == "table" and r.ed[e]
                if x then
                    local l = shown and "a" or "n"
                    x[l] = (x[l] or 0) + 1
                end
            end
            -- A3: indoors flipped between two samples (pa = the outside cell, pb = the inside one)
            if ind ~= nil and q.ind ~= nil and ind ~= q.ind then
                local out, inn = ind and q or p, ind and p or q
                G.Add(table.concat({ "door", p.m, out.pc, inn.pc }, ":"), { k = "door", m = p.m, pa = out.pc, pb = inn.pc })
            end
            -- A7: moving (speed above 0), the same cell for W.STILL samples, out of combat
            local _, cur = Co.RunSpeed()
            if not still and p.pc == q.pc and cur and cur > 0 and not Co.InCombat() then
                S.still = (S.still or 1) + 1
                if S.still == W.STILL then
                    G.Add(table.concat({ "stuck", p.m, p.pc }, ":"), { k = "stuck", m = p.m, pa = p.pc })
                end
            elseif p.pc ~= q.pc then
                S.still = 1
            end
        end
    else
        S.still = 1
    end
    -- A2: indoors cells (outdoors only where indoors was seen too)
    if ind == true then
        G.Pack("ind", p.m, { k = "ind", m = p.m }, "cs", CellF(p), "i")
        if not S.ind[p.pc] and S.indN < W.IND_KEEP then S.ind[p.pc], S.indN = true, S.indN + 1 end
    elseif ind == false and S.ind[p.pc] then
        G.Pack("ind", p.m, { k = "ind", m = p.m }, "cs", CellF(p), "o")
    end
    -- A5: swimming / under water
    if swim == true then G.Pack("wat", p.m, { k = "wat", m = p.m }, "cs", tostring(p.pc), "s") end
    if Co.FlagOf("Submerged", "player") == true then G.Pack("wat", p.m, { k = "wat", m = p.m }, "cs", tostring(p.pc), "u") end
    -- V5: mount speed band (% of the base run speed 7 yd/s, steps of 10) per riding skill
    if mounted == true and swim ~= true and not S.fall and not still then
        local _, cur = Co.RunSpeed()
        if cur and cur > 0 then
            if S.rd == nil then
                local rd = Co.SkillRank(W.RIDING)
                S.rd = type(rd) == "number" and rd or 0
            end
            local sb = math.floor(cur / 7 * 10 + 0.5) * 10
            G.Add("mspd:" .. S.rd .. ":" .. sb, { k = "mspd", rd = S.rd, sb = sb })
        end
    end
    -- N3: walking away from where the arrow points (this move-gated sample, no OnUpdate of its own)
    W.Away(p, still)
end

-- A6 (rev 9): falls timed with IsFalling. The 1 s move ticker sees a fall start; from then a 0.2 s ticker runs ONLY
-- while IsFalling stays true and stops on landing, reload, death, a loading screen, a taxi, "Don't record". The time
-- counts from the first tick that saw it, so the drop is a lower bound (never more than the real one): drop =
-- 0.5 * W.GRAV * t^2 yd, at most W.TERM yd/s. A record only for a fall of W.FALL_S s or more (a jump on flat ground
-- or down stairs falls about 0.65 s: nothing), out of combat at both ends (a knockback), never with a slow fall /
-- levitate / parachute buff on (W.SLOW, own auras only) and never when one of those reads is missing or secret
-- (unknown = skipped, tos 2b). No hook on the jump key. dz = the drop in W.FALL_STEP yd steps.
W.FALL_TICK, W.FALL_S, W.FALL_MAX, W.FALL_STEP = 0.2, 0.9, 8, 5
W.GRAV, W.TERM = 19.29, 60.15
-- 130 Slow Fall (mage), 1706 Levitate (priest): the classic ids (warcraft.wiki.gg); 12438 Slow Fall (Parachute Cloak)
-- and 16593 (Noggenfogger Elixir's slow fall) not checked on Forever
W.SLOW = { 130, 1706, 12438, 16593 }
function W.Drop(sec)
    local tt = W.TERM / W.GRAV
    if sec <= tt then return 0.5 * W.GRAV * sec * sec end
    return 0.5 * W.GRAV * tt * tt + W.TERM * (sec - tt)
end
-- true = this fall can't be judged: a fight, dead, a slow fall buff, or any of those reads missing / secret
local function Unsafe()
    if Co.FlagOf("InCombatLockdown") ~= false then return true end
    if Co.FlagOf("DeadOrGhost", "player") ~= false then return true end
    local f = Co.fn.PlayerAura
    if not f then return true end
    for _, id in ipairs(W.SLOW) do
        local ok, a = pcall(f, id)
        if not ok or a ~= nil then return true end      -- the buff (or a secret / odd answer): no record
    end
    return false
end
function W.FallEnd()
    local t = W.fallTicker
    W.fallTicker = nil
    if t and t.Cancel then t:Cancel() end
    S.fall = nil
end
local function Land()
    local a = S.fall
    W.FallEnd()
    local now = Now()
    S.landed = { t = now }
    if not a or a.bad or Unsafe() then return end
    local sec = now - a.t
    if sec < W.FALL_S or sec > W.FALL_MAX then return end
    local p = Read()
    if not (p and p.m == a.m) then return end
    local dz = math.floor(W.Drop(sec) / W.FALL_STEP) * W.FALL_STEP
    G.Add(table.concat({ "ledge", a.m, a.pc, p.pc, dz }, ":"), { k = "ledge", m = a.m, pa = a.pc, pb = p.pc, dz = dz })
    -- the floor: one under the one the fall started on (a known upper floor only); else unknown here
    if a.fl and a.fl >= 1 then S.flMark = { m = p.m, pc = p.pc, fl = a.fl - 1, t = now } else S.flMark = nil end
end
function W.FallTick()
    local a = S.fall
    if not (G.on and a) then return W.FallEnd() end
    local f = Co.FlagOf("Falling", "player")
    if f == true then
        -- far too long (levitating, a stuck read): no record; the ticker ends, and this fall isn't seen again
        if Now() - a.t > W.FALL_MAX then S.fallSkip = true W.FallEnd() end
        return
    end
    if f ~= false then return W.FallEnd() end            -- missing / secret: unknown, skipped
    Land()
end
-- the 1 s check (only IsFalling; a position only where a fall starts and lands)
function W.Fall()
    local f = Co.FlagOf("Falling", "player")
    if f == nil or f == "?" then return end
    if not f then S.fallSkip = nil return end
    if S.fall or S.fallSkip or W.fallTicker then return end
    local p = Read()
    if not p then return end                       -- no / secret position (instances): no fall
    S.fall = { m = p.m, pc = p.pc, t = Now(), fl = W.Floor(p, Co.Indoors()), bad = Unsafe() }
    W.fallTicker = Co.Ticker(W.FALL_TICK, function() ns.Errors.Call("gather", W.FallTick) end)
end

-- final = the player stopped moving: a fall in the air goes on to its landing; anything else (a taxi, a loading
-- screen, logout, "Don't record", no position) ends the fall unrecorded and forgets the floor mark
function W.Stop(final)
    local t = W.ticker
    W.ticker = nil
    if t and t.Cancel then t:Cancel() end
    if final and t and G.on then
        W.Fall()
        local p = Read()
        if p then W.Sample(p, true) end
    elseif not final then
        W.FallEnd()
        S.flMark = nil
    end
end

function W.Tick()
    if not G.on or Co.OnTaxi() then return W.Stop() end
    S.tick = (S.tick or 0) + 1
    W.Fall()
    if S.tick % W.EVERY == 0 then
        local p = Read()
        if not p then return W.Stop() end
        W.Sample(p)
    end
end

function W.Start()
    if not G.on or W.ticker or Co.OnTaxi() then return end
    local p = Read()
    if not p then return end                       -- no / secret position (instances): no sampler
    S.tick = 0
    W.Sample(p)
    W.ticker = Co.Ticker(W.TICK, function() ns.Errors.Call("gather", W.Tick) end)
end

Handle("PLAYER_STARTED_MOVING", function()
    S.stillSince = nil
    if S.ride then W.RideEnd() end
    W.Start()
end)
Handle("PLAYER_STOPPED_MOVING", function()
    S.stillSince = Now()
    W.Stop(true)
end)
Handle("PLAYER_CONTROL_LOST", function() W.Stop() end)          -- a flight starts (UnitOnTaxi follows)

-- A5 / C4: breath and fatigue timers (own player; the label text is never read)
local MIRROR = { BREATH = "b", EXHAUSTION = "x" }
Handle("MIRROR_TIMER_START", function(_, name)
    if type(name) ~= "string" or Co.IsSecret(name) or not MIRROR[name] then return end
    S.mirror[name] = true
    local p = Read()
    if p then G.Pack("wat", p.m, { k = "wat", m = p.m }, "cs", tostring(p.pc), MIRROR[name]) end
end)
Handle("MIRROR_TIMER_STOP", function(_, name)
    if type(name) ~= "string" or Co.IsSecret(name) or not MIRROR[name] then return end
    S.mirror[name] = nil
    S.mirrorEnd[name] = Now()
end)

-- C4: the cause band of a death (GatherMore's death record): w drowned, x fatigue, f fell, m a mob, o other
function G.DeathCause(foe)
    local t = Now()
    local function Timer(name) return S.mirror and (S.mirror[name] or (S.mirrorEnd[name] and t - S.mirrorEnd[name] <= 2)) end
    if Timer("BREATH") then return "w" end
    if Timer("EXHAUSTION") then return "x" end
    if S.fall or (S.landed and t - S.landed.t <= 3) or Co.FlagOf("Falling", "player") == true then return "f" end
    if foe or Co.InCombat() then return "m" end
    return "o"
end

-- ------------------------------------------------------------------ rides and teleports (A8, A9)
G.On_("spell", function(spell)
    S.spell = { id = spell, t = Now() }
    if spell == W.HEARTH_SPELL and not S.hcd then
        S.hcd = true
        Co.After(2, function()
            ns.Errors.Call("gather", function()
                local _, d = Co.ItemCooldown(W.HEARTH)
                if not (G.on and d and d > 0) then S.hcd = nil return end
                local sec = math.floor(d / 60 + 0.5) * 60
                G.Add("hcd:" .. sec, { k = "hcd", it = W.HEARTH, sec = sec })          -- A11
            end)
        end)
    end
end)

Handle("LOADING_SCREEN_ENABLED", function()
    local p = Read()
    S.load = { p = p, t = Now(), sp = RecentSpell(), still = S.stillSince, taxi = Co.OnTaxi(), ins = Co.InInstance(),
        im = InstMap() }
    W.Stop()
end)
Handle("PLAYER_ENTERING_WORLD", function()
    local L = S.load
    S.load = nil
    if not (L and L.p and Now() - L.t <= W.LOAD_AGE) or L.taxi then return end
    local p = Read()
    if not p then return end
    local moved = p.m ~= L.p.m or math.max(math.abs(p.xi - L.p.xi), math.abs(p.yi - L.p.yi)) > W.JUMP
    if not moved then return end                     -- a /reload or a loading screen in place
    if L.sp then return Teleport(L.p, p, L.sp) end
    if L.ins or Co.InstanceType() ~= "none" or not L.still then return end
    -- standing still on a boat / zeppelin / tram: the ride ends when you walk off
    S.ride = { from = L.p, to = p, ia = L.im, ib = InstMap(), wt = math.floor((L.t - L.still) / 5 + 0.5) * 5, t = Now() }
end)
function W.RideEnd()
    local R = S.ride
    S.ride = nil
    if not R or Now() - R.t > W.RIDE_AGE then return end
    local sec = math.floor((Now() - R.t) / 5 + 0.5) * 5
    if R.wt + sec < W.RIDE_MIN then return end
    local r = G.Add(table.concat({ "ride", R.from.m, R.to.m, R.from.pc, R.to.pc }, ":"), { k = "ride", ma = R.from.m, mb = R.to.m,
        pa = R.from.pc, pb = R.to.pc, ia = R.ia, ib = R.ib, wt = 0, sec = 0 })
    Bump(r, "wt", R.wt)
    Bump(r, "sec", sec)
end

-- ------------------------------------------------------------------ flights: cost and hops (A10, open map only)
G.On_("taxiOpen", function()
    local from = G.origin
    if not from then return end
    -- (rev 9) the flight master's floor anchors yours (its NPC pin, else the node's "fp:" pin on the walking map)
    local id, what = Co.UnitNpcId("npc")
    W.Anchor(what == "npc" and id or nil, from)
    local n = 0
    for slot, to in pairs(G.slots or {}) do
        if to ~= from and n < 40 and not Seen(S.fcost, from .. ":" .. to) then
            n = n + 1
            local cu, hp = Co.NumOf("TaxiCost", slot), Co.NumOf("TaxiRoutes", slot)
            if cu or hp then G.Add("fcost:" .. from .. ":" .. to, { k = "fcost", fn = from, tn = to, cu = cu, hp = hp }) end
        end
    end
end)

-- ------------------------------------------------------------------ the game's own next waypoint (A12)
local function Waypoints()
    if not G.on then return end
    local m = Co.PlayerMap()
    local f = Co.fn.NextWaypoint
    if not (m and f) then return end
    for i = 1, math.min(Co.NumQuestEntries(), 40) do
        local q, header = Co.QuestAt(i)
        q = Co.Num(q)
        if q and q > 0 and not header and not Seen(S.gwp, q .. ":" .. m, 120) then
            local ok, wm, x, y = pcall(f, q)
            wm, x, y = ok and Co.Num(wm), ok and Co.Num(x), ok and Co.Num(y)
            if wm and x and y and x > 0 and y > 0 then
                local r = G.Add(table.concat({ "gwp", q, m, wm }, ":"), { k = "gwp", q = q, m = m, mb = wm })
                if r then r.x, r.y = Whole(x), Whole(y) end
            end
        end
    end
end
W.Waypoints = Waypoints

-- ------------------------------------------------------------------ area POIs (C10, per map once a session)
local function AreaPois()
    if not G.on then return end
    local m = Co.PlayerMap()
    if not m or Seen(S.apoiMap, m, 200) then return end
    local ids = Co.TableOf("AreaPOIs", m)
    for i, id in ipairs(ids or {}) do
        if i > 20 then break end
        id = Co.Num(id)
        local info = id and Co.TableOf("AreaPOIInfo", m, id)
        local pos = info and info.position
        if pos and not Co.IsSecret(pos) and type(pos) == "table" and pos.GetXY then
            local ok, x, y = pcall(pos.GetXY, pos)
            x, y = ok and Co.Num(x), ok and Co.Num(y)
            if x and y then
                local r = G.Add("apoi:" .. id .. ":" .. m, { k = "apoi", ap = id, m = m })
                if r then r.x, r.y = Whole(x), Whole(y) end
            end
        end
    end
end
local function NewArea() ns.Events.Debounce("gather.area", 2, function() ns.Errors.Call("gather", function() Waypoints() AreaPois() end) end, "gather") end
Handle("ZONE_CHANGED_NEW_AREA", NewArea)
G.On_("accept", function() ns.Events.Debounce("gather.wp", 2, function() ns.Errors.Call("gather", Waypoints) end, "gather") end)

-- ------------------------------------------------------------------ holidays on the day (C10: holidays only)
-- C_Calendar.OpenCalendar at most once a session; only the calendarType and the eventID of a HOLIDAY entry are read
-- (never player, guild or invite events)
local CAL = {}
function W.Holidays()
    ns.Events.Off("CALENDAR_UPDATE_EVENT_LIST", CAL)
    if not G.on or S.holidays then return end
    S.holidays = true
    local ct = Co.TableOf("CalendarTime")
    local day = ct and Co.Num(ct.monthDay)
    local n = day and Co.NumOf("CalNumDay", 0, day)
    for i = 1, math.min(n or 0, 20) do
        local e = Co.TableOf("CalDayEvent", 0, day, i)
        local kind = e and e.calendarType
        if type(kind) == "string" and not Co.IsSecret(kind) and kind == "HOLIDAY" then
            local ev = Co.Num(e.eventID)
            if ev and ev > 0 then G.Add("hday:" .. ev, { k = "hday", ev = ev }) end
        end
    end
end
function W.OpenCalendar()
    if not G.on or S.calOpened or not Co.fn.CalOpen then return end
    S.calOpened = true
    if Co.EventOk("CALENDAR_UPDATE_EVENT_LIST") then
        ns.Events.On("CALENDAR_UPDATE_EVENT_LIST", CAL, function() ns.Errors.Call("gather", W.Holidays) end, "gather")
    end
    pcall(Co.fn.CalOpen)
end

-- ------------------------------------------------------------------ rares and treasures (C9: events only)
-- vignetteID + the NPC / object id from its GUID + the whole-% spot; no time, no respawn, never an alert
Handle("VIGNETTE_MINIMAP_UPDATED", function(_, guid, onMinimap)
    if not Co.IsTrue(onMinimap) or type(guid) ~= "string" or Co.IsSecret(guid) or Seen(S.vig, guid) then return end
    local info = Co.TableOf("VignetteInfo", guid)
    local vi = info and Co.Num(info.vignetteID)
    local m = Co.PlayerMap()
    if not (vi and m and Co.fn.VignettePos) then return end
    local id, kind = Co.GuidNpcId(info.objectGUID)
    local ok, pos = pcall(Co.fn.VignettePos, guid, m)
    if not ok or pos == nil or Co.IsSecret(pos) or type(pos) ~= "table" or not pos.GetXY then return end
    local x, y = pos:GetXY()
    x, y = Co.Num(x), Co.Num(y)
    if not (x and y) then return end
    local r = G.Add(table.concat({ "vig", vi, id or "", m, Whole(x), Whole(y) }, ":"), { k = "vig", vi = vi, m = m,
        npc = kind == "npc" and id or nil, obj = kind == "object" and id or nil, vt = Co.Num(info.type) })
    if r then r.x, r.y = Whole(x), Whole(y) end
end)

-- ------------------------------------------------------------------ fights: aggro, chase, pack (A13, A14, A16)
local function Blocked() return G.db and G.db.probe and G.db.probe.cid == "blocked" end
-- distance band to a hostile NPC: 1 = within 10 yd (duel range), 2 = within 28 yd (follow range), 3 = farther;
-- nil when blocked, secret or missing (then the level is kept alone, tos A13)
function W.Band(unit)
    if Blocked() or not Co.fn.CheckInteract then return nil end
    if Co.FlagOf("CanAttack", "player", unit) ~= true then return nil end       -- hostile NPCs only (never friendly)
    local near = Co.FlagOf("CheckInteract", unit, 3)
    local probe = G.db.probe
    if near == "?" then probe.cid = probe.cid or "secret" return nil end
    if near == nil then probe.cid = probe.cid or "error" return nil end
    probe.cid = "ok"
    if near then return 1 end
    local mid = Co.FlagOf("CheckInteract", unit, 4)
    if mid == true then return 2 elseif mid == false then return 3 end
    return nil
end
Handle("ADDON_ACTION_BLOCKED", function(_, addon, fn)
    if fn == "CheckInteractDistance" and type(addon) == "string" and not Co.IsSecret(addon) and addon:find("^AllinOneGuide")
        and G.db then G.db.probe.cid = "blocked" end
end)

local XY = Co.UnitXY

local function PackSize(npc)
    if not (G.on and Co.InCombat()) then return end
    local plates = Co.TableOf("NamePlates")
    if not plates then return end
    local n, first = 0, nil
    for i, plate in ipairs(plates) do
        if i > 40 then break end
        local u = type(plate) == "table" and plate.namePlateUnitToken
        if type(u) == "string" and not Co.IsSecret(u) and Co.FlagOf("IsPlayer", u) == false
            and Co.FlagOf("CanAttack", "player", u) == true then
            local id, kind = Co.UnitNpcId(u)
            local f = Co.fn.ThreatSit
            local ok, t = false, nil
            if f then ok, t = pcall(f, "player", u) end
            if id and kind == "npc" and ok and t ~= nil and not Co.IsSecret(t) and type(t) == "number" then
                n = n + 1
                first = first or id
            end
        end
    end
    npc = npc or first
    local m = Co.PlayerMap()
    if n == 0 or not (npc and m) then return end
    local ps = math.min(n, 3)
    G.Add(table.concat({ "pack", npc, m, ps }, ":"), { k = "pack", npc = npc, m = m, ps = ps })
end

G.On_("combat", function(on)
    if on then
        local id, kind = Co.UnitNpcId("target")
        local npc = id and kind == "npc" and Co.FlagOf("CanAttack", "player", "target") == true and id or nil
        local x, y = XY()
        S.fight = { npc = npc, x = x, y = y, t = Now() }
        -- A13: "it attacked you first" (the rule of kind react: solo, no cast / swing of yours just before, its
        -- target is you)
        local MS = G.More and G.More.S and G.More.S() or {}
        local t, gap = Now(), G.More and G.More.FIRST_GAP or 3
        if npc and not ((MS.castAt and t - MS.castAt <= gap) or (MS.meleeAt and t - MS.meleeAt <= gap))
            and (Co.GroupSize() or 1) <= 1 and Co.FlagOf("IsUnit", "targettarget", "player") == true then
            local pl = G.Level()
            if pl then
                local db = W.Band("target")
                G.Add(table.concat({ "aggro", npc, pl, db or "" }, ":"), { k = "aggro", npc = npc, pl = pl, db = db,
                    ml = Co.UnitLevelOf("target") })
            end
        end
        -- A16: the pack, counted once a second after the pull (threat tables fill in first)
        Co.After(1, function() ns.Errors.Call("gather", PackSize, npc) end)
        return
    end
    local f = S.fight
    S.fight = nil
    if not (f and f.npc) then return end
    -- A14: a fight that ended without its kill: how far you got from where it started (band)
    local id = Co.UnitNpcId("target")
    if id == f.npc and Co.UnitDead("target") then return end
    local x, y = XY()
    if not (x and f.x) then return end
    local d = math.sqrt((x - f.x) ^ 2 + (y - f.y) ^ 2)
    local db = d < 10 and 1 or (d < 30 and 2 or (d < 60 and 3 or 4))
    G.Add("chase:" .. f.npc .. ":" .. db, { k = "chase", npc = f.npc, db = db })
end)

-- ------------------------------------------------------------------ start, stop, logout, self-test probes
G.On_("start", function()
    S = { mirror = {}, mirrorEnd = {}, ind = {}, indN = 0, fcost = {}, gwp = {}, apoiMap = {}, vig = {}, t0 = Now() }
    local db = G.db
    if type(db.probe) ~= "table" then db.probe = {} end
    if type(db.wide) ~= "table" then db.wide = {} end
end)
-- once a session, outside the login time (the first stop after W.LATER s; no waiting timer): the holidays (C10) and
-- the area POIs of where you are
W.LATER = 45
Handle("PLAYER_STOPPED_MOVING", function()
    if S.later or not S.t0 or Now() - S.t0 < W.LATER then return end
    S.later = true
    W.OpenCalendar()
    AreaPois()
end)
G.On_("stop", function()
    W.Stop()
    ns.Events.Off("CALENDAR_UPDATE_EVENT_LIST", CAL)
    S.ride, S.load, S.fall = nil, nil, nil
end)
-- (rev 9) a death: the fall in progress is dropped (after GatherMore's death record read its cause) and the floor
-- mark forgotten (a ghost runs back from the graveyard)
G.On_("dead", function()
    W.FallEnd()
    S.flMark = nil
end)
G.On_("logout", function() W.Stop() end)

-- self-test probe lines (never the player's task): the fall read, the floor tag here, the interact distance check in
-- combat (the first real use answers it), the reset hour reads
ns.SelfChecks = ns.SelfChecks or {}
ns.SelfChecks[#ns.SelfChecks + 1] = { label = "gather probes", fn = function(h)
    h.Count()
    local fall = Co.FlagOf("Falling", "player")
    local d, w = Co.ResetHours()
    local cid = G.db and type(G.db.probe) == "table" and G.db.probe.cid or "not tried yet"
    -- (N1-N3) the facing read (turned-away check) and the arrow-shown flag (nil = unknown, the Data Helper)
    local shown = G.ArrowShown()
    -- (rev 9) the floor tag where you stand (unknown without the walking map, in the Data Helper, or with no evidence)
    local fl = W.Floor(Read(), Co.Indoors())
    h.Info(("gather probes: falls %s, floor %s, reset daily %s weekly %s, interact distance in combat %s, sampler %s, facing %s, arrow flag %s"):format(
        fall == nil and "missing" or (fall == "?" and "secret here" or "ok"), fl and tostring(fl) or "unknown here",
        tostring(d or "unknown"), tostring(w or "unknown"),
        cid, W.ticker and "running" or "idle", Co.Facing() and "ok" or "unknown here",
        shown == nil and "unknown" or (shown and "shown" or "hidden")))
end }
