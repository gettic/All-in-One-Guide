-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The play recorder (2026-12-20: close the gap between our offline tests and the real game; "if you're
-- not sure then get better testing"). Our own code. It writes down what the arrow saw and did at every read, so a real
-- walk can be played again in the offline test world and every place where the
-- test world thinks differently shows up.
-- OFF unless the account's save file holds AllinOneGuidePlayDB = { on = true } (set by hand while the game is closed;
-- there is no command, button, window, chat line or network use). Off = one look at login, then no listener, no
-- wrapper, nothing saved: the global stays nil and the game writes nothing for it.
-- On: SmartRoute.Aim (asked by UI\Arrow.lua once a read, 0.25 s, only while the arrow shows) is wrapped here; its
-- answer is handed back unchanged. Each read adds one line to a ring of the last MIN minutes (db.min, at most CAP_MIN):
--   t|g|map|x|y|in|rest|cur|run|flags|face|amap|ax|ay|kind|idx|hint|spot|nfl|sure|there|how|log|c|wx|wy
--   t      GetTime, s            g     the goal's number (db.g[g], below)      map x y   where you are (0-1)
--   in     indoors 1 / 0 / ""    rest  resting 1 / 0 / ""                      cur run   speed now / run speed, yd/s
--   flags  c combat, d dead, h ghost, x taxi, f the first way is still being found, o direction only (no way)
--   face   facing, rad           amap ax ay   the point the arrow aims at      kind idx hint   the way point's kind,
--          its number on the way, its text key   spot nfl sure   the floor the arrow takes you to be on (Footing.list[1]),
--          how many floors are possible, sure 1 / 0   there   "You're there" was shown at the last draw (1 / 0)
--   how    Lead's way: "live" / "direction" / ""   log   the arrow's reasons since the last read (Lead.log), "why:what+..."
--   c wx wy   the game's own continent and world yards of where you are (Geo.World), to check the test world's maths
-- A line equal to the one before but for t is written "~t" (standing still costs 6 bytes a read).
-- A login / reload adds "#t|unix time|version|map". The goals: db.g[n] = "id|type|map|x|y|r|quest|npc|pin|trainer|room|who"
-- (who = Walk.Who, the people the arrow looks for). The height can't be read on 16001 (Compat.lua UnitXY), so it is not here.
-- The addons loaded (2026-12-20: another walking arrow may run next to ours): "@t|name,name,..." at login and again
-- when one loads later (every loaded addon's folder name, so our code names none; our replay test knows
-- which ones draw an arrow). Whether another addon's arrow is SHOWN can't be read without naming its frame in our code:
-- the replay check flags instead when the walk keeps leaving our arrow's direction while such an addon is loaded.
-- The 3D viewer (B21, the viewer keeps the last step's NPC): a ring of its own, db.m (MODEL lines), written only on a step
-- change and on the viewer's own model events:
--   t|ev|step|snpc|sdisp|stage|tnpc|tdisp|arg|file|combat|result
--   ev  "step" (the step changed: snpc / sdisp = what the viewer wants for it), "call:SetCreature" / "call:SetDisplayInfo" /
--       ... (arg = what was asked), "check:loaded" (OnModelLoaded) / "check:timer", "shown" (after a check: result, tnpc)
--   stage tnpc tdisp = the viewer's own stage and target   file = GetModelFileID now   combat 1 / 0
--   ns.PlayRec.Start(db)   (also for tests)    .Lines() -> the lines oldest first    .Stop()
local _, ns = ...
local PR = { MIN = 20, CAP_MIN = 60, PER_MIN = 240, GAP = 0.05, GOALS = 300, MODEL = 400, on = false, errors = 0 }
ns.PlayRec = PR

local Co = ns.Compat
local fmt, concat, tostring = string.format, table.concat, tostring

local function B(v) if v == true then return "1" elseif v == false then return "0" end return "" end
local function N5(v) return type(v) == "number" and fmt("%.5f", v) or "" end
local function N2(v) return type(v) == "number" and fmt("%.2f", v) or "" end
local function S(v) if v == nil then return "" end return (tostring(v):gsub("[|~#\n]", "_")) end

-- ------------------------------------------------------------------ the ring
local function Put(line)
    local db = PR.db
    db.n = (db.n or 0) + 1
    db.s[(db.n - 1) % PR.cap + 1] = line
end

function PR.Lines()
    local db, out = PR.db, {}
    if not db or type(db.s) ~= "table" then return out end
    local n, cap = db.n or 0, db.cap or PR.cap or 0
    for i = math.max(1, n - cap + 1), n do out[#out + 1] = db.s[(i - 1) % cap + 1] end
    return out
end

local function Goal(t)
    local db = PR.db
    db.gn = (db.gn or 0) + 1
    local who = ""
    if ns.Walk and ns.Walk.Who then
        local ok, w = pcall(ns.Walk.Who, t)
        if ok and type(w) == "table" then
            local o = {}
            for i, id in ipairs(w) do o[i] = S(id) end
            who = concat(o, ",")
        end
    end
    db.g[db.gn] = concat({ S(t.id), S(t.type), type(t.map) == "number" and tostring(t.map) or "", N5(t.x), N5(t.y), S(t.r), S(t.quest),
        S(t.npc), S(t.pin), S(t.trainer), S(t.room), who }, "|")
    db.g[db.gn - PR.GOALS] = nil
    PR.lastT, PR.gi = t, db.gn
end

-- the arrow's reasons written since the last read (Lead.log is a ring of tables: walk back to the last one seen)
local function NewLog()
    local L = ns.Lead
    local l = L and L.log
    if type(l) ~= "table" or #l == 0 then return "" end
    local top = l[#l]
    if top == PR.lastLog then return "" end
    local from = 1
    for i = #l, 1, -1 do if l[i] == PR.lastLog then from = i + 1 break end end
    local o = {}
    for i = from, #l do o[#o + 1] = S(l[i].why) .. ":" .. S(l[i].what) end
    PR.lastLog = top
    return concat(o, "+")
end

function PR.Note(t, map, x, y, a, v)
    local now = Co.Now and Co.Now() or 0
    if PR.at and now - PR.at < PR.GAP then return end
    PR.at = now
    if type(t) ~= "table" then return end
    if t ~= PR.lastT then Goal(t) end
    local run, cur
    if Co.RunSpeed then run, cur = Co.RunSpeed() end
    local flags = (Co.InCombat and Co.InCombat() and "c" or "") .. (Co.Dead and Co.Dead() and "d" or "")
        .. (Co.Ghost and Co.Ghost() and "h" or "") .. (Co.OnTaxi and Co.OnTaxi() and "x" or "")
    local st = ns.Lead and ns.Lead.state and ns.Lead.state()
    if st and st.finding then flags = flags .. "f" end
    if st and st.only then flags = flags .. "o" end
    local F = ns.Footing
    local list = F and type(F.list) == "table" and F.list or {}
    local arrow = ns.Arrow
    local there = arrow and arrow.target == t and arrow.hereFor == t
    local p = type(a) == "table" and a or nil
    local c, wx, wy
    if ns.Geo and ns.Geo.World then c, wx, wy = ns.Geo.World(map, x, y) end
    if type(wx) ~= "number" or type(wy) ~= "number" then c = nil end
    local body = concat({ tostring(PR.gi), tostring(map), N5(x), N5(y), B(Co.Indoors and Co.Indoors()), B(Co.Resting and Co.Resting()),
        N2(cur), N2(run), flags, N2(Co.Facing and Co.Facing()), p and tostring(p.map) or "", p and N5(p.x) or "", p and N5(p.y) or "",
        v and S(v.kind) or "", v and S(v.index) or "", v and S(v.hint) or "", S(list[1]), tostring(#list), B(F and F.sure),
        B(there), st and S(st.how) or "", NewLog(), c and tostring(c) or "", c and fmt("%.1f", wx) or "", c and fmt("%.1f", wy) or "" }, "|")
    if body == PR.last then
        Put("~" .. N2(now))
    else
        PR.last = body
        Put(N2(now) .. "|" .. body)
    end
end

-- ------------------------------------------------------------------ the addons loaded
function PR.AddOns()
    if not (PR.on and Co.LoadedAddOns) then return end
    local list = Co.LoadedAddOns()
    if type(list) ~= "table" then return end
    local o = {}
    for i, name in ipairs(list) do o[i] = S(name):gsub(",", "_") end
    local line = concat(o, ",")
    if line == PR.addons then return end
    PR.addons = line
    Put("@" .. N2(Co.Now and Co.Now() or 0) .. "|" .. line)
end

-- ------------------------------------------------------------------ the 3D viewer (B21)
local function MPut(line)
    local db = PR.db
    db.mn = (db.mn or 0) + 1
    db.m[(db.mn - 1) % PR.MODEL + 1] = line
end

function PR.ModelLine(ev, arg)
    local MV = ns.ModelView
    if not (PR.on and MV) then return end
    local snpc, sdisp, stepId = "", "", ""
    local E = ns.Engine
    local step = E and E.Current and E.Current()
    if type(step) == "table" then
        stepId = S(step.id)
        if ev == "step" and MV.TargetFor then
            local ok, want = pcall(MV.TargetFor, step)
            if ok and type(want) == "table" then snpc, sdisp = S(want.npc), S(want.display) end
        end
    end
    local t, m, file = MV.target, MV.frame and MV.frame.model, ""
    if m and m.GetModelFileID then
        local ok, id = pcall(m.GetModelFileID, m)
        if ok and type(id) == "number" then file = tostring(id) end
    end
    MPut(concat({ N2(Co.Now and Co.Now() or 0), S(ev), stepId, snpc, sdisp, S(MV.stage), t and S(t.npc) or "", t and S(t.display) or "",
        S(arg), file, B(Co.InCombat and Co.InCombat() == true), S(MV.result) }, "|"))
end

local CALLS = { "SetCreature", "SetDisplayInfo", "SetUnit", "SetItem", "SetModel" }
-- the model frame's own calls: wrapped on the one frame instance, once it exists (each answer handed back unchanged)
local function WrapModel()
    local MV = ns.ModelView
    local m = MV and MV.frame and MV.frame.model
    if not m or PR.model == m then return end
    PR.model, PR.modelOrig = m, {}
    for _, name in ipairs(CALLS) do
        local f = m[name]
        if type(f) == "function" then
            PR.modelOrig[name] = rawget(m, name) or false
            m[name] = function(self, a, ...)
                if PR.on then pcall(PR.ModelLine, "call:" .. name, a) end
                return f(self, a, ...)
            end
        end
    end
end

local function WrapViewer()
    local MV = ns.ModelView
    if not MV or PR.mvOrig then return end
    PR.mvOrig = { Update = MV.Update, Check = MV.Check }
    local upd, chk = MV.Update, MV.Check
    if type(upd) == "function" then
        MV.Update = function(...)
            if PR.on then pcall(WrapModel) end
            local r = { upd(...) }
            if PR.on then pcall(WrapModel) end
            return unpack(r)
        end
    end
    if type(chk) == "function" then
        MV.Check = function(why, ...)
            if PR.on then pcall(PR.ModelLine, "check:" .. tostring(why), nil) end
            local r = { chk(why, ...) }
            if PR.on then pcall(PR.ModelLine, "shown", nil) end
            return unpack(r)
        end
    end
end

-- ------------------------------------------------------------------ on / off
function PR.Start(db)
    if PR.on or type(db) ~= "table" then return false end
    local SR = ns.SmartRoute
    if not (SR and type(SR.Aim) == "function") then return false end
    local min = tonumber(db.min) or PR.MIN
    min = math.max(1, math.min(PR.CAP_MIN, min))
    PR.cap = math.floor(min * PR.PER_MIN)
    if type(db.s) ~= "table" or db.cap ~= PR.cap then db.s, db.n = {}, 0 end   -- (a new size starts a new ring)
    db.cap, db.v = PR.cap, 1
    if type(db.g) ~= "table" then db.g, db.gn = {}, 0 end
    if type(db.m) ~= "table" then db.m, db.mn = {}, 0 end
    PR.db, PR.on, PR.last, PR.lastT, PR.at, PR.addons = db, true, nil, nil, nil, nil
    PR.lastLog = ns.Lead and type(ns.Lead.log) == "table" and ns.Lead.log[#ns.Lead.log] or nil
    local map = Co.PlayerMap and Co.PlayerMap()
    Put(concat({ "#" .. N2(Co.Now and Co.Now() or 0), tostring(Co.ServerTime and Co.ServerTime() or ""), S(ns.version), tostring(map or "") }, "|"))
    pcall(PR.AddOns)
    local orig = SR.Aim
    PR.orig = orig
    SR.Aim = function(t, m, px, py)
        local a, v = orig(t, m, px, py)
        if PR.on then
            local ok = pcall(PR.Note, t, m, px, py, a, v)
            if not ok then PR.errors = PR.errors + 1 if PR.errors >= 20 then PR.Stop() end end
        end
        return a, v
    end
    if ns.Events and ns.Events.On then ns.Events.On("ADDON_LOADED", PR, function() if PR.on then pcall(PR.AddOns) end end, "core") end
    if ns.Bus and ns.Bus.On then ns.Bus.On("StepChanged", PR, function() if PR.on then pcall(PR.ModelLine, "step", nil) end end, "core") end
    pcall(WrapViewer)
    pcall(WrapModel)
    return true
end

function PR.Stop()
    if PR.orig and ns.SmartRoute then ns.SmartRoute.Aim = PR.orig end
    local MV = ns.ModelView
    if PR.mvOrig and MV then MV.Update, MV.Check = PR.mvOrig.Update, PR.mvOrig.Check end
    if PR.model and PR.modelOrig then
        for name, f in pairs(PR.modelOrig) do PR.model[name] = f or nil end
    end
    -- no Events.Off / Bus.Off here: Stop can run inside a dispatch, and removing a listener there
    -- shifts the list so the next listener is skipped. The listeners stay and do nothing once off.
    PR.on, PR.orig, PR.mvOrig, PR.model, PR.modelOrig = false, nil, nil, nil, nil
end

function PR.ModelLines()
    local db, out = PR.db, {}
    if not db or type(db.m) ~= "table" then return out end
    local n = db.mn or 0
    for i = math.max(1, n - PR.MODEL + 1), n do out[#out + 1] = db.m[(i - 1) % PR.MODEL + 1] end
    return out
end

-- PLAYER_LOGIN: never Events.Off inside this handler. Off removes the entry during the dispatch, the
-- list shifts down and the listener after ours (the addon's own boot) is skipped. Run once by a flag.
function PR.Login()
    if PR.loggedIn then return end
    PR.loggedIn = true
    local db = rawget(_G, "AllinOneGuidePlayDB")
    if type(db) == "table" and db.on == true then PR.Start(db) end
end
ns.Events.On("PLAYER_LOGIN", PR, PR.Login, "core")
