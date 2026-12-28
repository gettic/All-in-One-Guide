-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The data guide: every player can help. It leads them to quests our data still has a gap for (Data\Gaps.lua),
-- sees when they found the answer, and reminds them to send it. Its page: UI\HubHelp.lua.
-- Rules:
--   * on by default (setting dataGuide); "Stop helping" ends it at any time and it stays off, updates too.
--   * it says once that it is on. After that few and calm hints, never in a fight, and none while the recording is off:
--     one quest near you per login, each quest once ever; the reminder to send once a day, REMIND days at most.
--   * the arrow goes to a quest only when the player presses "Show me".
--   * it records nothing of its own kind: the answers are in the game data recording (Data\Gather.lua) like always, and
--     go with its pages. Kept here for the page and the copied text: the quest, what was found, the person's or
--     object's number and the spot in whole map percent. No character, realm, level or time.
--   * an answer counts only while the recording is on, so "Don't record" stops this too.
--   * the addon can't send anything and can't see whether the Addon Manager did: the player says "I sent them".
--   ns.DataGuide.On(), .Set(on), .List() (quests to do now), .Next() (the level the next one opens at), .Finds(),
--   .Waiting(), .Sent(), .Show(q), .Pointing(q), .Text(), .Clear()        bus: DataGuideChanged
local _, ns = ...
local Co, U, GS = ns.Compat, ns.U, ns.GameState
local D = { NEAR = 150, POLL = 5, REMIND = 3, KEEP = 500, TEXT = 1900, LINGER = 60, have = {} }
ns.DataGuide = D
local FEATURE = "dataguide"

-- ------------------------------------------------------------------ the saved answers (account)
-- list = { { q = quest, k = "in" (who takes it back) or a goal's number, who = "n<id>" / "o<id>", m, x, y, sent } }
-- told = it said that it is on; near = { [quest] = true }: hinted at; reminded, day = reminders for these answers, the
-- last one's day; onByDefault = seen by a version in which it is on by default
local function Save()
    if ns.safeMode or not ns.DB.account or ns.DB.readOnly.account then return nil end
    local t = ns.DB.Module("dataguide", "account", 1)
    if type(t.list) ~= "table" then t.list = {} end
    if type(t.near) ~= "table" then t.near = {} end
    return t
end

function D.On() return ns.Settings.Get("dataGuide") == true and not ns.safeMode end
function D.Recording() return ns.Gather.On() end
function D.Set(on) return ns.Settings.Set("dataGuide", on == true) end

function D.Finds()
    local t = Save()
    return t and t.list or {}
end

-- The answers not sent yet.
function D.Waiting()
    local out = {}
    for _, f in ipairs(D.Finds()) do if type(f) == "table" and not f.sent then out[#out + 1] = f end end
    return out
end

local function Changed() ns.Bus.Fire("DataGuideChanged") end

function D.Sent()
    for _, f in ipairs(D.Waiting()) do f.sent = true end
    local t = Save()
    if t then t.reminded = nil end
    ns.Notice.Remove("dataguide.send")
    Changed()
end

-- With "Delete recorded data" (UI\HubData.lua).
function D.Clear()
    local t = Save()
    if t then t.list, t.reminded = {}, nil end
    ns.Notice.Remove("dataguide.send")
    Changed()
end

local function Known(q, k)
    for _, f in ipairs(D.Finds()) do if f.q == q and f.k == k then return true end end
    return false
end

-- ------------------------------------------------------------------ which quests
-- What is still asked of quest q: true, hand-in (or nil), goals (a list or nil); false when nothing is left to find.
function D.Asks(q)
    local e = ns.QuestGaps[q]
    if not e then return false end
    local hand, goals = e.h and not Known(q, "in") or nil, nil
    for _, g in ipairs(e.g or {}) do
        if not Known(q, g) then goals = goals or {} goals[#goals + 1] = g end
    end
    return hand ~= nil or goals ~= nil, hand, goals
end

-- Can this character take it at all (any level)?
local function ForMe(e)
    local c = ns.Engine.ctx
    if e.f and e.f ~= (c.faction == "Horde" and "H" or c.faction == "Alliance" and "A") then return false end
    local race, class = ns.QuestGiver.RACE_BIT[c.race or ""], ns.QuestGiver.CLASS_BIT[c.class or ""]
    -- (the game's own name for the Skyborne isn't known: a race without a bit)
    if race and e.r and bit.band(e.r, race) == 0 then return false end
    if not race and e.r and not e.sky then return false end
    return not (e.c and (not class or bit.band(e.c, class) == 0))
end

local function Before(e)
    for _, p in ipairs(e.pre or {}) do if not GS.IsDone(p) then return false end end
    if not e.any then return true end
    for _, p in ipairs(e.any) do if GS.IsDone(p) then return true end end
    return false
end

-- The quests to do now, those in the quest log first, then the nearest: { q, e, log, ready, yards, map }.
function D.List()
    local out = {}
    if not GS.ready then return out end
    local level = GS.level or Co.Player().level
    if type(level) ~= "number" then return out end
    local pm, px, py = ns.Geo.Player()
    local pc, wx, wy
    if pm then pc, wx, wy = Co.WorldPos(pm, px, py) end
    for q, e in pairs(ns.QuestGaps) do
        local log = GS.InLog(q)
        if D.Asks(q) and (log or (e.lv or 1) <= level and not GS.IsDone(q) and ForMe(e) and Before(e)
            and not ns.QuestData.NotAvailable(q)) then
            local r = { q = q, e = e, log = log, ready = log and GS.Quest(q).complete == true, map = e[1] }
            -- (not through Geo's cache: it is small, and these would push the route's points out)
            local c, x, y = Co.WorldPos(e[1], e[2] / 100, e[3] / 100)
            if c and c == pc then r.yards = math.sqrt((x - wx) ^ 2 + (y - wy) ^ 2) end
            out[#out + 1] = r
        end
    end
    table.sort(out, function(a, b)
        if a.log ~= b.log then return a.log end
        local ya, yb = a.yards or math.huge, b.yards or math.huge
        if ya ~= yb then return ya < yb end
        return a.q < b.q
    end)
    return out
end

-- The lowest level above yours at which a quest for you opens, or nil.
function D.Next()
    local level, best = GS.level or 1, nil
    for q, e in pairs(ns.QuestGaps) do
        if e.lv and e.lv > level and (not best or e.lv < best) and ForMe(e) and D.Asks(q) then best = e.lv end
    end
    return best
end

function D.Name(q) return (ns.Names.Quest(q, ns.QuestGaps[q] and ns.QuestGaps[q].n or "#" .. q)) end

-- ------------------------------------------------------------------ the arrow
-- To the giver; with the quest in the log to where the game shows it, if it does.
function D.Target(q)
    local e = ns.QuestGaps[q]
    if not e then return nil end
    if not GS.InLog(q) then return { map = e[1], x = e[2] / 100, y = e[3] / 100 } end
    local kind = GS.Quest(q).complete and "turnin" or "objective"
    local s = ns.QuestPlace.Stand({ id = "dataguide." .. kind .. q, type = kind, quest = q })
    return s.map and s.x and s.y and s or nil
end

function D.Pointing(q)
    local t = ns.Waypoint.targets.show
    return t ~= nil and t.owner == "dataguide" .. q
end

function D.Unpoint(q)
    if D.Pointing(q) then ns.Waypoint.Clear("show") end
end

function D.Show(q)
    local t = D.Target(q)
    if not t then return false end
    return ns.Waypoint.Set("show", { map = t.map, x = t.x, y = t.y, r = t.r, title = D.Name(q), owner = "dataguide" .. q })
end

-- ------------------------------------------------------------------ the answers
local function Find(q, k, who)
    if not (D.On() and ns.Gather.on) or Known(q, k) then return end
    local t = Save()
    if not t or #t.list >= D.KEEP then return end
    local m, x, y = ns.Gather.Where()
    t.list[#t.list + 1] = { q = q, k = k, who = who, m = m, x = x and math.floor(x), y = y and math.floor(y) }
    t.reminded = nil
    D.fresh = true
    ns.Notice.Push({ id = "dataguide.found", kind = "dataguide", source = "dataguide", priority = 15, icon = "badge.turnin",
        text = U.Fill(ns.L.DG_FOUND, { quest = D.Name(q) }), button = { text = ns.L.DG_NOTICE_SEND, fn = D.Open } })
    Co.After(20, function() ns.Errors.Call(FEATURE, ns.Notice.Remove, "dataguide.found") end)
    Changed()
end

function D.Open()
    for _, id in ipairs({ "found", "send", "on" }) do ns.Notice.Remove("dataguide." .. id) end
    ns.Hub.Open("dataguide")
end

-- (Data\Gather.lua calls this after it wrote the hand-in down; only while it records)
ns.Gather.On_("turnin", function(q)
    D.Unpoint(q)
    local e, talk = ns.QuestGaps[q], ns.Gather.talk
    if not (e and e.h and talk and talk.id) or Co.Now() - talk.t > ns.Gather.NPC_AGE then return end
    Find(q, "in", (talk.kind == "object" and "o" or "n") .. talk.id)
end)

-- Writes a page at logout even when little was recorded, so an answer doesn't wait for a longer session.
ns.Gather.On_("logout", function()
    if D.fresh then ns.Gather.Seal() end
end)

-- A goal counts when it is finished while we look, never for what was finished before.
local function Goals(changed, quiet)
    for q in pairs(changed) do
        local e = ns.QuestGaps[q]
        if e and e.g then
            local now, old, state = {}, D.have[q], GS.Quest(q)
            for _, g in ipairs(e.g) do
                local need = state and state.need[g] or 0
                now[g] = need > 0 and state.have[g] >= need
                if not quiet and old and now[g] and not old[g] then Find(q, g) end
            end
            D.have[q] = state and now or nil
        end
    end
end

-- ------------------------------------------------------------------ the text to copy (for players without the Addon Manager)
-- One line, short enough for one chat message: "AOGF1 v=<version> <quest>:<in or goal>:<who>:<map>:<x>:<y> ... ck=<sum>".
-- Only what is in the list above. Returns the text and how many answers are in it.
function D.Text()
    local out, len, n = { "AOGF1 v=" .. tostring(ns.version) }, 40, 0
    for _, f in ipairs(D.Waiting()) do
        local s = table.concat({ f.q, f.k, f.who or "", f.m or "", f.x or "", f.y or "" }, ":")
        if len + #s + 1 > D.TEXT then break end
        out[#out + 1], len, n = s, len + #s + 1, n + 1
    end
    if n == 0 then return nil, 0 end
    local core = table.concat(out, " ")
    return core .. " ck=" .. ns.Format.Adler32(core), n
end

-- ------------------------------------------------------------------ hints
-- Shows a hint for LINGER seconds.
local function Hint(n)
    n.kind, n.source = "dataguide", "dataguide"
    ns.Notice.Push(n)
    Co.After(D.LINGER, function() ns.Errors.Call(FEATURE, ns.Notice.Remove, n.id) end)
    return true
end

-- Can a hint be seen now, and is it wanted?
local function Quiet()
    return not (D.On() and D.Recording() and ns.UI.IsShown()) or ns.Welcome.IsShown() or Co.InCombat()
end

-- That it is on and how to stop it: once per account, before any other hint.
function D.Tell()
    local t = Save()
    if not t or t.told or Quiet() then return false end
    t.told = true
    D.toldNow = true
    return Hint({ id = "dataguide.on", priority = 12, icon = "badge.accept", text = ns.L.DG_ON,
        button = { text = ns.L.DG_ON_OPEN, fn = D.Open } })
end

-- Once a day, on at most REMIND days; a new answer starts the count again.
function D.Remind()
    local t, n = Save(), #D.Waiting()
    if not (t and t.told) or D.toldNow or n == 0 or (t.reminded or 0) >= D.REMIND or Quiet() then return false end
    local day = math.floor((Co.ServerTime() or 0) / 86400)
    if t.day == day then return false end
    t.reminded, t.day = (t.reminded or 0) + 1, day
    return Hint({ id = "dataguide.send", priority = 12, icon = "badge.note",
        text = ns.Locale.Plural(n, "DG_REMIND"), button = { text = ns.L.DG_NOTICE_SEND, fn = D.Open } })
end

-- "A quest that needs help is near": one per login, each quest once ever.
function D.Look()
    if GS.Paused() or Co.InInstance() or D.Tell() then return end
    local t = Save()
    if not (t and t.told) or (D.said and not D.near) then return end
    local best
    for _, r in ipairs(D.List()) do
        if not r.log and r.yards then best = r break end
    end
    if D.near and not (best and best.q == D.near and best.yards <= 2 * D.NEAR) then
        ns.Notice.Remove("dataguide.near")
        D.near = nil
    end
    if D.said or not best or best.yards > D.NEAR or t.near[best.q] or D.Pointing(best.q) or Quiet() then return end
    local q = best.q
    t.near[q], D.said, D.near = true, true, q
    Hint({ id = "dataguide.near", priority = 8, icon = "badge.accept",
        text = U.Fill(ns.L.DG_NEAR, { quest = D.Name(q) }), button = { text = ns.L.DG_SHOW, fn = function()
            ns.Notice.Remove("dataguide.near")
            D.Show(q)
        end } })
end

-- ------------------------------------------------------------------ on and off
local function Start()
    if D.ticker or not D.On() or not GS.ready then return end
    D.have = {}
    Goals(GS.quests, true)
    ns.Bus.On("QuestsChanged", D, function(_, changed)
        for q in pairs(changed) do
            -- (picked up: the arrow's work is done)
            local t = ns.Waypoint.targets.show
            if ns.QuestGaps[q] and GS.InLog(q) and D.Pointing(q) and t.map == ns.QuestGaps[q][1]
                and math.abs(t.x * 100 - ns.QuestGaps[q][2]) < 0.01 then D.Unpoint(q) end
        end
        Goals(changed)
        Changed()
    end, FEATURE)
    D.ticker = Co.Ticker(D.POLL, function() ns.Errors.Call(FEATURE, D.Look) end)
end

local function Stop()
    if D.ticker then D.ticker:Cancel() D.ticker = nil end
    ns.Bus.Off("QuestsChanged", D)
    for _, id in ipairs({ "near", "send", "found", "on" }) do ns.Notice.Remove("dataguide." .. id) end
    local t = ns.Waypoint.targets.show
    if t and type(t.owner) == "string" and t.owner:find("^dataguide") then ns.Waypoint.Clear("show") end
    D.near = nil
end

-- In beta 38 it was off by default, so "Stop helping" left no mark there. Who has answers but no saved "on" had stopped.
local function Stopped38()
    local t = Save()
    if not t or t.onByDefault then return end
    t.onByDefault = true
    if #t.list > 0 and rawget(ns.DB.account.settings, "dataGuide") == nil then D.Set(false) end
end

ns.Bus.On("Ready", D, function()
    Stopped38()
    Start()
    Co.After(12, function() ns.Errors.Call(FEATURE, D.Remind) end)
end, FEATURE, 90)
ns.Bus.On("SettingsChanged", D, function(_, key)
    if key == "dataGuide" then
        if D.On() then Start() else Stop() end
        Changed()
    elseif key == "gatherData" then
        Changed()
    end
end, FEATURE)

ns.SelfChecks[#ns.SelfChecks + 1] = { label = "data guide", fn = function(h)
    h.Count()
    if not D.On() and D.ticker then h.Problem("data guide: runs while off") end
    local n = 0
    for _ in pairs(ns.QuestGaps) do n = n + 1 end
    h.Info(("data guide: %s, %d quests, %d answers, %d to send"):format(D.On() and "on" or "off", n, #D.Finds(), #D.Waiting()))
end }
