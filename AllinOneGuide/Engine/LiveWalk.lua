-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Live walk (smart walk live, 2026-12-04): the smart arrow plans the walk from where you stand NOW to the goal on a
-- small walking map of each continent (houses, walls, cliffs, water, roads), every time you move, instead of a fixed
-- walk baked from the step before. The map comes from the data addon AllinOneGuide_WalkMap (LoadOnDemand, loaded
-- while the loading screen is up; made by tools\import\walkmap.lua from Shortest Path Forever's walking grid, GPL,
-- credited). Only the continent you are on is used, and only the parts a walk touches are unpacked (a few KB each).
-- Several levels (round 2): a cell can have up to 4 surfaces (layer 0 = the open-air one; a road under a bridge, a
-- cave under a hill, a wall walk, a city's rings). The game gives no height, so LW.Here follows the surfaces you may
-- be on as you move (a surface stays possible while the map has a step from it to each new cell you reach; indoors /
-- outdoors picks among them) and a walk starts from all of them and keeps the cheapest.
-- A* on 8.33-yd cells with the bake's cost rule: a road counts 1 per yard, other ground OFF_ROAD (so a road wins only
-- when it leads the same way: the user's "only when it makes sens"), water x WATER, a house x ROOF (never through a
-- building you aren't going to; free near a roofed start / goal: you are in it or going in), a cell beside a house
-- x EDGE (fences and walls the grid can miss). The work is cut into slices (SLICE cells, BUDGET_MS) run one per
-- frame, so a long walk never stalls the game; a walk that isn't found in MAX_NODES cells leads as far as it got.
-- Inputs are only the player's own map position, the indoors flag and our data (tos: no unit or combat data).
-- This file is the part loaded at login (settings, the map's state, Register); the search itself (tiles, tracker,
-- A*, straightening, frame driver) is AllinOneGuide_WalkMap\LiveSearch.lua, loaded with the map (LW.UseSearch).
--   ns.LiveWalk.Register(continent, data)          (AllinOneGuide.RegisterWalkMap from the data addon)
--   ns.LiveWalk.Ready(continent) -> bool           (loads the data addon on first ask)
--   ns.LiveWalk.Here(cont, wx, wy, indoors) -> { node, ... }   the surfaces you may stand on (followed as you move)
--   ns.LiveWalk.Start(cont, ax, ay, bx, by[, starts]) -> job  ns.LiveWalk.Run(job[, slices]) -> done
--   job.points = { { wx, wy, hint, road, wet }, ... } (the goal itself not included), job.partial, job.found
local _, ns = ...
local LW = {
    raw = {}, tiles = {}, used = {}, tileCount = 0, useClock = 0, tried = false,
    ADDON = "AllinOneGuide_WalkMap",
    FORMAT = 3,          -- the data format read (tools\import\walkmap.lua WM.FORMAT)
    TILE_MAX = 160,      -- unpacked tiles kept (4 KB each)
    -- a yard off the road (2026-12-11, the user's pick "Road if only a bit longer (Recommended)": the road when it is at
    -- most about 15 % longer than the open-field way - safer, fewer mobs; the open field when clearly shorter; was 1.25)
    OFF_ROAD = 1.15,
    WATER = 3.75,        -- a yard swum (round 12: 3 x OFF_ROAD, so water is 3 x dearer than the land beside it, as the
                         -- walking grid's own rule; at 3 the walk swam along a Silverpine shore past a dry strip)
    ROOF = 6,            -- a yard under a roof (inside a house; not the building you start in or go into)
    MARGIN = 0.3,        -- cells: a straightened piece keeps this far off walls and houses on both sides (spot hunts)
    MARGIN_TRAVEL = 0.5, -- (round 4, the user: "Try mixed first") the same on every walk that isn't a spot hunt's
                         -- (SmartRoute SR.Margin); A/B: AOG_LWSET=MARGIN_TRAVEL=0.3 = one gap for all as before
    EDGE = 1.5,          -- a yard beside a house, off the road
    SNAP = 4,            -- cells searched round a start / goal that falls on a blocked cell
    SLICE = 500,         -- cells per slice ...
    BUDGET_MS = 2,       -- ... or this many ms, whichever comes first
    CHECK = 20,          -- the clock is read every this many cells (and after every tile unpacked)
    MAX_NODES = 60000,   -- give up (best part so far) after this many cells
    PIECE_MAX = 70,      -- yards: the longest straight piece the arrow is given
    ROAD_KEEP = 0.75,    -- a straightened piece keeps this share of the road the walk ran on
    ROAD_HINT = 0.6,     -- "Follow the road": a piece this much on road ...
    ROAD_HINT_MIN = 25,  -- ... and at least this long
    START_OTHER = 30,    -- yards: a walk from a surface you may be on that isn't the lowest one starts this much dearer
    GOAL_IN = 2,         -- cells: a goal inside a building: from that building's cells this near it ...
    GOAL_JUMP = 8,       -- ... on to the goal through the building, this much dearer a yard than a walk the map has
    START_UNSURE = false, -- yards: ... and one of your cell's surfaces the tracker ruled out this much dearer (off:
                         -- 80 made Thousand Needles 33.49,35.86 worse, round 4)
    NEAR_CELLS = 3,      -- cells: a goal a full search couldn't reach but got this near to: walked to that cell next time
    near = {},           -- "cont:goal cell" -> the nearest node an earlier full search reached
    REACH = 6,           -- cells: a move farther than this between two reads (a hearth, a flight) forgets the surface
    stats = { jobs = 0, slices = 0, expanded = 0, worstMs = 0, decoded = 0, found = 0, partial = 0, heavy = 0, dropped = 0 },
}
ns.LiveWalk = LW

local function Num(v) return type(v) == "number" and v == v end

function LW.Register(cont, data)
    if not Num(cont) or type(data) ~= "table" or type(data.tiles) ~= "table" then return false end
    for _, f in ipairs({ "x0", "y0", "cs", "C", "ny", "GX", "GY" }) do
        if not Num(data[f]) then return false end
    end
    if data.layers ~= nil and type(data.layers) ~= "table" then return false end
    -- (only the format this code reads: an older or newer data addon is left unused, the arrow works as before)
    if data.v ~= LW.FORMAT then LW.oldFormat = tostring(data.v) return false end
    LW.raw[cont] = data
    LW.tiles, LW.used, LW.tileCount, LW.readers, LW.here = {}, {}, 0, {}, nil
    return true
end

-- The data addon: loaded once (LoadOnDemand). Not in combat (a big file: no hitch in a fight).
-- LW.status: nil (not tried yet), "loaded", "missing", "disabled", "old" (another data format / interface) or
-- "failed"; anything but "loaded" is said once a session in chat (LW.Tell, from LW.Ready when the arrow wants the map,
-- TELL_AFTER s after the try) and shown by the self-test.
LW.TELL_AFTER = 30
local TELL = { missing = "WALKMAP_MISSING", disabled = "WALKMAP_DISABLED", old = "WALKMAP_OLD", failed = "WALKMAP_FAILED" }
-- (once a LOGIN, the user 2026-12-05: "Once per login (Recommended)") said this login already, kept over a /reload in
-- the character's save (module "walkmap", told = true; cleared on a real login). Told() reads, Told(true / false) sets.
local function Told(set)
    local DB = ns.DB
    if ns.safeMode or not (DB and type(DB.char) == "table" and DB.Module) or (DB.readOnly and DB.readOnly.char) then return nil end
    local mods = DB.char.modules
    local m = type(mods) == "table" and type(mods.walkmap) == "table" and mods.walkmap or nil
    if set == nil then return m ~= nil and m.told == true end
    if set == false then
        if m then m.told = nil end
        return
    end
    local mod, ro = DB.Module("walkmap", "char", 1)
    if mod and not ro then mod.told = true end
end
LW.Told = Told

function LW.Tell()
    if LW.told or not TELL[LW.status or ""] then return end
    LW.told = true
    Told(true)
    local text = ns.L and ns.L[TELL[LW.status]]
    if text and ns.Print then ns.Print(text) end
end

-- (speed fix 2026-12-05) no usable walking map: nothing reads LW.seen (only its search does), so the nameplate /
-- target events below are let go
local function Quiet()
    local Ev = ns.Events
    if not (Ev and Ev.Off) then return end
    Ev.Off("NAME_PLATE_UNIT_ADDED", LW)
    Ev.Off("PLAYER_TARGET_CHANGED", LW)
end

function LW.Load()
    if LW.tried then return next(LW.raw) ~= nil end
    local Co = ns.Compat
    if not (Co and Co.LoadAddOn) then return false end
    if Co.InCombat and Co.InCombat() then return false end
    LW.tried = true
    LW.triedAt = Co.Now and Co.Now() or 0
    -- not installed or turned off in the addon list: the arrow points straight as before (said once in chat);
    -- (the client answers "not loadable, DEMAND_LOADED" for every load-on-demand addon not loaded yet: that one is
    -- loaded, as the pack loader does)
    local PL = ns.PackLoader
    if PL and PL.State then
        local ok, state = pcall(PL.State, LW.ADDON)
        state = ok and state or nil
        if state == "missing" or state == "disabled" or state == "old" or state == "broken" then
            LW.status = state == "broken" and "failed" or state
            Quiet()
            return false
        end
    end
    local _, _, reason = pcall(Co.LoadAddOn, LW.ADDON)
    -- (a walking-map addon without the search code (an older one) is left unused: "old")
    if next(LW.raw) ~= nil and not LW.Start then
        LW.raw, LW.oldFormat = {}, LW.oldFormat or "no search"
    end
    if next(LW.raw) ~= nil then
        LW.status = "loaded"
        return true
    end
    if LW.oldFormat or reason == "INTERFACE_VERSION" then LW.status = "old"
    elseif reason == "MISSING" then LW.status = "missing"
    elseif reason == "DISABLED" then LW.status = "disabled"
    else LW.status = "failed" end
    Quiet()
    return false
end

-- Self-test: the walking map's state (loaded with its data format and version, or why not).
ns.SelfChecks = ns.SelfChecks or {}
ns.SelfChecks[#ns.SelfChecks + 1] = { label = "walkmap", fn = function(h)
    h.Count()
    local Co = ns.Compat
    local version = Co and Co.AddOnMeta and Co.AddOnMeta(LW.ADDON, "Version") or nil
    local conts = {}
    for c in pairs(LW.raw) do conts[#conts + 1] = tostring(c) end
    table.sort(conts)
    local s = LW.status or (LW.tried and "failed" or "not loaded yet")
    if s == "loaded" then
        h.Info(("walkmap: loaded, format %d, version %s, continents %s"):format(LW.FORMAT, tostring(version),
            table.concat(conts, ",")))
    else
        local extra = LW.oldFormat and (", data format " .. LW.oldFormat .. " (this guide reads " .. LW.FORMAT .. ")") or ""
        h.Info(("walkmap: %s%s, version %s - the arrow points straight"):format(s, extra, tostring(version)))
        -- (not installed / turned off is the player's choice: told, not a fault)
        if s == "old" or s == "failed" then
            h.Problem("walkmap: " .. s .. extra .. " (arrow falls back to the straight line)")
        end
    end
end }

function LW.On()
    local S = ns.Settings
    -- (2026-12-07) off only with the straight arrow (Settings S.ArrowMode; an old save's smart arrow off = straight)
    if S and S.ArrowMode then return S.ArrowMode() ~= "straight" end
    if S and S.Get and S.Get("smartArrow") == false then return false end
    return true
end

function LW.Ready(cont)
    if not LW.On() then return false end
    if LW.raw[cont] then return true end
    LW.Load()
    -- (said when the arrow wants the map, TELL_AFTER s after the load was tried: never among the login lines)
    if LW.status and LW.status ~= "loaded" and not LW.told then
        local Co = ns.Compat
        local now = Co and Co.Now and Co.Now()
        if type(now) == "number" and LW.triedAt and now - LW.triedAt >= LW.TELL_AFTER then LW.Tell() end
    end
    return LW.raw[cont] ~= nil
end


function LW.Forget() LW.here = nil end

-- Pending walk searches (the frame driver in LiveSearch.lua gives each one slice a frame).
LW.pending = {}
function LW.Drop(job)
    if job then LW.pending[job] = nil end
end
-- (2026-12-10, Azshara hang) only the searches the arrow still holds stay queued (a, b: those jobs; nil = none). A
-- chain built again while its search ran (stuck / floor / reached, the old chain kept) left the new search queued
-- with no owner; the frame driver runs the oldest first, so hundreds piled up (Ashenvale 54.9,53.0: 484 waiting)
-- and the one the arrow waited for never got a slice - the arrow never got its walk, the searching never stopped.
LW.KEEP_ONLY = true
function LW.KeepOnly(a, b)
    if not LW.KEEP_ONLY then return end
    for job in pairs(LW.pending) do
        if job ~= a and job ~= b then LW.pending[job] = nil end
    end
end

-- The search code ships in the walking-map addon (AllinOneGuide_WalkMap\LiveSearch.lua, loaded first there): it
-- fills LW with Start / Run / Here / Sees / Queue ... when the map loads. Only the guide's own table is handed over.
function LW.UseSearch(fn)
    if type(fn) ~= "function" or LW.Start then return end
    local ok = pcall(fn, LW, ns)
    if not ok then LW.Start = nil end
end
if type(AllinOneGuide) == "table" then AllinOneGuide.RegisterWalkSearch = LW.UseSearch end

-- Load the data while the loading screen is up (no hitch later).
if ns.Events and ns.Events.On then
    ns.Events.On("PLAYER_ENTERING_WORLD", LW, function(_, isInitialLogin)
        -- (the user, 2026-12-05: "Once per login (Recommended)") the map note is said once a LOGIN: the first
        -- PLAYER_ENTERING_WORLD of a /reload (isInitialLogin false, or unknown / a secret value) keeps it quiet
        if not LW.pewSeen then
            LW.pewSeen = true
            local Co = ns.Compat
            local secret = Co and Co.IsSecret and Co.IsSecret(isInitialLogin)
            if not secret and isInitialLogin == true then Told(false)
            elseif Told() then LW.told = true end
        end
        LW.Forget()
        if LW.On() and not LW.tried then LW.Load() end
    end, "smartarrow")
end

-- (round 13, danger: the user's "Yes, with the danger work (Recommended)", 2026-12-04) how creatures really react to
-- you, read from new nameplates and your target: LW.seen[npc id] = true (attacks you on sight) / false. It comes
-- before the baked data (Danger.lua) when the walk prices a creature's reach: a guard you made friendly, a Forever
-- change. Read-only (tos R1 / R3 / R9): secret values skipped before any compare, dedupe before any read, paused in
-- combat and in arenas, players / pets / charmed units skipped, never an alert, nothing saved.
LW.seen = {}
local CONTROLLED = { "IsPlayer", "PlayerControlled", "OtherPet", "IsCharmed", "IsPossessed" }
function LW.See(unit)
    local Co = ns.Compat
    if type(unit) ~= "string" or not (Co and Co.UnitNpcId and Co.ReactionOnce) or not LW.On() then return end
    if Co.IsSecret and Co.IsSecret(unit) then return end
    if Co.InCombat and Co.InCombat() then return end
    if Co.InstanceType and Co.InstanceType() == "arena" then return end
    local id, kind = Co.UnitNpcId(unit)
    if not (id and kind == "npc") or LW.seen[id] ~= nil then return end
    for _, k in ipairs(CONTROLLED) do
        local f = Co.fn and Co.fn[k]
        if f then
            local v = f(unit)
            if Co.IsSecret and Co.IsSecret(v) then return end
            if v == true then return end
        end
    end
    -- (round 20) the one shared read a creature (Co.ReactionOnce: the recorder reads through it too; with recording
    -- off this is the only reader)
    local re = Co.ReactionOnce(unit, id)
    if not re then return end
    LW.seen[id] = re == 1
end
if ns.Events and ns.Events.On then
    ns.Events.On("NAME_PLATE_UNIT_ADDED", LW, function(_, unit) LW.See(unit) end, "smartarrow")
    ns.Events.On("PLAYER_TARGET_CHANGED", LW, function() LW.See("target") end, "smartarrow")
end