-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- v0.3 game data recording, rev 8 (the 42 data gaps and their tos check): the world and movement
-- kinds, hung on Data\Gather.lua's points like Data\GatherMore.lua (loads after it; also ships unchanged in the
-- All-in-One Guide Data Helper). Same hard rules: own character only, NPC / object ids only from Creature / Vehicle /
-- GameObject GUIDs, no names, no other players, gains only, a secret or nil value skips the record, "Don't record"
-- stops everything (G.Stop fires "stop": the move ticker ends, no event stays).
-- Kinds: walk (A1 edges + A4 height bands), ind (A2 indoors cells), door (A3), wat (A5 swim / breath / fatigue cells),
-- ledge (A6), stuck (A7), ride (A8 boats / zeppelins / trams), tele (A9), fcost (A10), hcd (A11), gwp (A12),
-- aggro (A13), chase (A14), pack (A16), mspd (V5), vig (C9), apoi + hday (C10); death cause band dc (C4, on GatherMore's
-- death record); the reset hours (C8) are in the page header (Gather.lua).
-- Movement kinds (G.SORTED) are written sorted by key with no time, step or order field (tos A1 fix). The sampler runs
-- only between PLAYER_STARTED_MOVING and PLAYER_STOPPED_MOVING: one 1 s ticker that only checks IsFalling, with one
-- position sample every 5th tick; it stops when not moving, on a taxi, at logout, when recording is off and when the
-- position is secret / nil (instances). Cells: 0.5 % squares, cell number = x index * 1000 + y index (index = coord %
-- * 2, 0-199). Heights: the player's own height (Co.UnitZ) in 5-yard bands (never the raw value).
local _, ns = ...
local G = ns.Gather
if not G then return end
local Co = ns.Compat
local Bump = G.Bump
local W = { TICK = 1, EVERY = 5, JUMP = 20, FALL_MIN = 5, ZB = 5, STILL = 3, SPELL_AGE = 15, RIDE_AGE = 600,
    LOAD_AGE = 120, RIDE_MIN = 20, HEARTH = 6948, HEARTH_SPELL = 8690, RIDING = 762, IND_KEEP = 2000, DEDUPE = 400 }
G.World = W

-- kinds written sorted by key (no walking order on the page) and the per-batch caps (pages hold 3000 characters)
for _, k in ipairs({ "walk", "ind", "wat", "door", "ledge", "stuck", "chase", "tele", "ride" }) do G.SORTED[k] = true end
for k, n in pairs({ walk = 8, ind = 4, wat = 4, door = 30, ledge = 20, stuck = 30, chase = 30, ride = 10, tele = 20,
    fcost = 60, gwp = 40, aggro = 40, pack = 40, mspd = 20, vig = 40, apoi = 30, hday = 10 }) do G.KCAP[k] = n end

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

-- ------------------------------------------------------------------ where (0.5 % cells, height bands)
local function Read()
    local m = Co.PlayerMap()
    if not m then return nil end
    local x, y = Co.PlayerPos(m)
    if not x then return nil end
    local xi, yi = math.min(199, math.floor(x * 200)), math.min(199, math.floor(y * 200))
    local z = Co.UnitZ()
    return { m = m, x = x, y = y, xi = xi, yi = yi, pc = xi * 1000 + yi, z = z and math.floor(z / W.ZB) or nil, zr = z }
end
W.Read = Read
local function CellZ(p) return p.z and (p.pc .. ":" .. p.z) or tostring(p.pc) end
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
    if q and q.m == p.m then
        if math.max(math.abs(p.xi - q.xi), math.abs(p.yi - q.yi)) > W.JUMP then
            local sp = RecentSpell()
            if sp then Teleport(q, p, sp) end
            S.still = 1
        else
            -- A1 + A4: a step from cell to cell (or up / down a lift), counted per mode
            local dz = p.z and q.z and math.abs(p.z - q.z) or 0
            if p.pc ~= q.pc or dz >= 2 then
                local e = q.pc .. "_" .. p.pc
                if q.z and p.z then e = e .. ":" .. q.z .. (p.z ~= q.z and (":" .. p.z) or "") end
                G.Pack("walk", p.m, { k = "walk", m = p.m }, "ed", e, mode)
            end
            -- A3: indoors flipped between two samples (pa = the outside cell, pb = the inside one)
            if ind ~= nil and q.ind ~= nil and ind ~= q.ind then
                local out, inn = ind and q or p, ind and p or q
                G.Add(table.concat({ "door", p.m, out.pc, inn.pc, inn.z or "" }, ":"), { k = "door", m = p.m, pa = out.pc,
                    pb = inn.pc, zb = inn.z })
            end
            -- A7: moving (speed above 0), the same cell for W.STILL samples, out of combat
            local _, cur = Co.RunSpeed()
            if not still and p.pc == q.pc and cur and cur > 0 and not Co.InCombat() then
                S.still = (S.still or 1) + 1
                if S.still == W.STILL then
                    G.Add(table.concat({ "stuck", p.m, p.pc, p.z or "" }, ":"), { k = "stuck", m = p.m, pa = p.pc, zb = p.z })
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
        G.Pack("ind", p.m, { k = "ind", m = p.m }, "cs", CellZ(p), "i")
        if not S.ind[p.pc] and S.indN < W.IND_KEEP then S.ind[p.pc], S.indN = true, S.indN + 1 end
    elseif ind == false and S.ind[p.pc] then
        G.Pack("ind", p.m, { k = "ind", m = p.m }, "cs", CellZ(p), "o")
    end
    -- A5: swimming / under water
    if swim == true then G.Pack("wat", p.m, { k = "wat", m = p.m }, "cs", CellZ(p), "s") end
    if Co.FlagOf("Submerged", "player") == true then G.Pack("wat", p.m, { k = "wat", m = p.m }, "cs", CellZ(p), "u") end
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
end

-- A6: the 1 s check (only IsFalling; a position only where a fall starts and lands)
function W.Fall()
    local f = Co.FlagOf("Falling", "player")
    if f == nil or f == "?" then return end
    if f and not S.fall then
        local p = Read()
        if p and p.zr then S.fall = { m = p.m, pc = p.pc, zr = p.zr, z = p.z } end
    elseif not f and S.fall then
        local a = S.fall
        S.fall = nil
        local p = Read()
        if not (p and p.zr and p.m == a.m) then return end
        local drop = a.zr - p.zr
        if drop < W.FALL_MIN then return end
        S.landed = { t = Now() }
        local dz = math.floor(drop / 5) * 5
        G.Add(table.concat({ "ledge", a.m, a.pc, p.pc, dz }, ":"), { k = "ledge", m = a.m, pa = a.pc, pb = p.pc, dz = dz, zb = a.z })
    end
end

function W.Stop(final)
    local t = W.ticker
    W.ticker = nil
    if t and t.Cancel then t:Cancel() end
    if final and t and G.on then
        W.Fall()
        local p = Read()
        if p then W.Sample(p, true) end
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
    if p then G.Pack("wat", p.m, { k = "wat", m = p.m }, "cs", CellZ(p), MIRROR[name]) end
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
G.On_("logout", function() W.Stop() end)

-- self-test probe lines (never the player's task): the height read, the interact distance check in combat (the first
-- real use answers it), the reset hour reads
ns.SelfChecks = ns.SelfChecks or {}
ns.SelfChecks[#ns.SelfChecks + 1] = { label = "gather probes", fn = function(h)
    h.Count()
    local z, why = Co.UnitZ()
    local d, w = Co.ResetHours()
    local cid = G.db and type(G.db.probe) == "table" and G.db.probe.cid or "not tried yet"
    h.Info(("gather probes: height %s, reset daily %s weekly %s, interact distance in combat %s, sampler %s"):format(
        z and "ok" or (why == "missing" and "missing" or "unknown here"), tostring(d or "unknown"), tostring(w or "unknown"),
        cid, W.ticker and "running" or "idle"))
end }
