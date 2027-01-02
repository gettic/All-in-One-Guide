-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Error safety: every call into a feature runs in xpcall; an error is shown once as one chat line
-- and kept for the copy box (with the stored self-test line). A feature that errors 3 times turns
-- itself off (reason in /aog status), except E.NEVER_OFF; the player's own clicks (E.Click) still run.
-- Debug log: a ring buffer, off by default (/aog debug on).
-- Safe mode core: after two loads in a row that never finished, the next load runs on defaults in
-- memory, touches no saves (except the small boot record) and loads nothing on demand.
local _, ns = ...
local U = ns.U
local E = { list = {}, counts = {}, shown = {}, log = {}, logSize = 200, logPos = 0, debug = false, last = nil }
ns.Errors = E

local MAX_ERRORS = 3
local MAX_KEPT = 20
-- Features that never switch themselves off after errors (2026-12-06 user bug: "players can't click anything when
-- they want to report a mistake"): the Report page is how players tell us about errors, so three errors anywhere under
-- "report" (the step history on every step change, a bad read while building the line) left every click on the page
-- doing nothing, silently. The main window's pages ("hub") only run on the player's clicks too. Their errors are still
-- kept and shown once.
-- "ui" (2026-12-06, after beta.7: "When I click the menu, I still can't choose any guides" / "players can't report
-- problems"): the guide window is the addon. Three window errors in play (a real-client-only error in a refresh, the
-- arrow's ticker, a hook) switched it off: the window stopped following the guide, and every click wrapped in "ui" (the
-- title menu button, its rows, the dialogs' buttons) was dropped without a word.
-- The guide and the arrow (the user, 2026-12-06: "Never switch off guide + arrow"): everything that moves the guide on
-- (steps, quest log / bag / XP / level reads, waits, rides, pack loading, quest giver and lost-quest checks, start at
-- my level, flight paths, hearth) and everything that points the way (arrow routing, hunt path, travel pick, spots,
-- position / facing reads, waypoint, map and minimap pins, the path line, the item and target buttons) keeps running
-- after errors; each error is still kept and shown once.
E.NEVER_OFF = { report = true, hub = true, ui = true,
    -- the guide moving on
    engine = true, packs = true, waits = true, ride = true, startat = true, lostquest = true, questgiver = true,
    questlog = true, gamestate = true, questdata = true, questitems = true, questlimit = true, names = true,
    bags = true, xp = true, hearth = true, taxi = true, player = true, reminders = true, firstaid = true,
    -- the arrow and the way
    smartarrow = true, huntpath = true, travelpick = true, spots = true, waypoint = true, arrow = true,
    position = true, worldpos = true, facing = true, pins = true, mappins = true, minimappins = true,
    pathline = true, targetbutton = true, stepbutton = true, itemicons = true }

-- Repeats (2026-12-07, the tos agent after beta.8): a NEVER_OFF part that errs on every tick never switches off, so
-- the same error could run the whole path (stack, Debug, the recorder) many times a second. After QUIET_AFTER repeats
-- of one error (feature + its first line) it is only counted: no stack, no Debug, no recorder, no chat line. A part
-- whose message changes each time is quiet after FEATURE_QUIET errors in all. E.repeats holds at most MAX_KEYS keys
-- (never grows past that), and /aog error shows the count of the last error.
local QUIET_AFTER = 50
local FEATURE_QUIET = 500
local MAX_KEYS = 256
E.repeats, E.repeatKeys, E.quieted = {}, 0, 0
local cur   -- the feature whose E.Call / E.Click is running (innermost), for Handler

local function FirstLine(s)
    return s:match("^[^\n]*") or s
end

local function IsQuiet(feature, key)
    return (E.repeats[key] or 0) >= QUIET_AFTER or (E.counts[feature] or 0) >= FEATURE_QUIET
end

local function Handler(msg)
    local f = cur
    if f then
        local s = tostring(msg)
        if IsQuiet(f, f .. "\1" .. FirstLine(s)) then return s end
    end
    local stack = _G.debugstack and _G.debugstack(2, 6, 0) or ""
    return tostring(msg) .. "\n" .. tostring(stack)
end
E.Handler = Handler

-- The chat line names the part in plain words (ui-text review); the internal name stays in /aog error.
local PLAIN = { ui = "WINDOW", notice = "WINDOW", theme = "WINDOW", engine = "STEPS", slash = "COMMAND",
    arrow = "ARROW", position = "ARROW", worldpos = "ARROW", facing = "ARROW",
    questlog = "QUESTS", gamestate = "QUESTS", questdata = "QUESTS", names = "QUESTS", questlimit = "QUESTS",
    bags = "BAGS", selftest = "SELFTEST", api = "LINK", gearset = "LINK",
    pins = "MAP", mappins = "MAP", minimappins = "MAP", pathline = "MAP", waypoint = "ARROW", smartarrow = "ARROW", hooks = "WINDOW", conflicts = "LINK",
    huntpath = "ARROW",
    settings = "WINDOW", minimap = "WINDOW", hub = "WINDOW", report = "WINDOW", recorder = "OTHER",
    nowwin = "WINDOW", npchelper = "NPC", tooltipstep = "TOOLTIP", model = "MODEL", questgiver = "NPC", autoquest = "AUTO", lostquest = "LOSTQUEST", spots = "ARROW", stuck = "STUCK",
    pace = "WINDOW", targetbutton = "WINDOW", gather = "GATHER", startat = "STEPS",
    ride = "RIDE" }
E.PLAIN = PLAIN
function E.PlainName(feature)
    local L = ns.L
    local key = "FEAT_" .. (PLAIN[feature] or "OTHER")
    return (L and L[key]) or (L and L.FEAT_OTHER) or "the addon"
end

function E.Record(feature, msg)
    feature = feature or "core"
    local key = feature .. "\1" .. FirstLine(tostring(msg))
    local quiet = IsQuiet(feature, key)
    E.counts[feature] = (E.counts[feature] or 0) + 1
    local n = E.repeats[key]
    if n then E.repeats[key] = n + 1
    elseif E.repeatKeys < MAX_KEYS then E.repeats[key] = 1 E.repeatKeys = E.repeatKeys + 1 end
    if quiet then E.quieted = E.quieted + 1 return end
    local text = U.Plain(msg)
    if #E.list < MAX_KEPT then E.list[#E.list + 1] = { feature = feature, msg = text } end
    E.last = { feature = feature, msg = text, key = key }
    E.Debug("error in %s: %s", feature, text)
    -- v0.3 game data recording (Data\GatherMore.lua): our own errors only (this path; never the global handler)
    if E.onRecord then pcall(E.onRecord, feature, text) end
    if not E.shown[feature] then
        E.shown[feature] = true
        local L = ns.L
        local line = L and L.ERROR_LINE or "something went wrong ({feature}). Type /aog error for details."
        ns.Print(U.Fill(line, { feature = E.PlainName(feature) }))
    end
    if E.counts[feature] >= MAX_ERRORS and ns.Feature and feature ~= "core" and not E.NEVER_OFF[feature] then
        ns.Feature.Set(feature, "errors", "3 errors")
    end
end

-- Runs fn(...) safely for a feature. Returns ok, results...
function E.Call(feature, fn, ...)
    if ns.Feature and feature and not ns.Feature.IsOn(feature) then return false end
    local prev = cur
    cur = feature
    local ok, a, b, c, d = xpcall(fn, Handler, ...)
    cur = prev
    if not ok then
        E.Record(feature, a)
        return false
    end
    return true, a, b, c, d
end

-- Runs a player's own action (a click, a key binding, a typed text, a dialog answer) safely for a feature. Unlike
-- E.Call it is never dropped because the feature switched itself off after errors ("errors"): the switch-off is
-- there to stop automatic code (tickers, events) from erring over and over, never to make the player's clicks dead
-- (2026-12-06, the beta.7 menu / report bug). Turned off by the player, a missing API or safe mode: not run.
function E.Click(feature, fn, ...)
    if ns.Feature and feature then
        local st = ns.Feature.Get(feature)
        if st ~= "on" and st ~= "errors" then return false end
    end
    local prev = cur
    cur = feature
    local ok, a, b, c, d = xpcall(fn, Handler, ...)
    cur = prev
    if not ok then
        E.Record(feature, a)
        return false
    end
    return true, a, b, c, d
end

-- The text for the copy box: version, client, the stored self-test line, then the last error.
function E.CopyText()
    local parts = { "AOG " .. tostring(ns.version) }
    if ns.Compat and ns.Compat.ClientLine then parts[#parts + 1] = ns.Compat.ClientLine() end
    parts[#parts + 1] = "selftest=" .. tostring(ns.DB and ns.DB.SelfTestLine and ns.DB.SelfTestLine() or "not run")
    if E.last then
        local n = E.last.key and E.repeats[E.last.key] or 1
        parts[#parts + 1] = "error=" .. E.last.feature .. ": " .. E.last.msg .. (n > 1 and (" (x" .. n .. ")") or "")
    end
    return table.concat(parts, " | ")
end

-- ------------------------------------------------------------------ debug ring buffer
function E.Debug(fmt, ...)
    if not E.debug then return end
    local ok, line = pcall(string.format, fmt, ...)
    if not ok then line = tostring(fmt) end
    E.logPos = E.logPos % E.logSize + 1
    E.log[E.logPos] = U.StripNames(U.Plain(line))   -- v0.2 M5: never a name in the log (reports read it)
end

function E.DebugLines(n)
    local out, count = {}, 0
    local pos = E.logPos
    while count < (n or 20) and E.log[pos] do
        out[#out + 1] = E.log[pos]
        count = count + 1
        pos = pos - 1
        if pos < 1 then pos = E.logSize end
        if pos == E.logPos then break end
    end
    return out
end

-- ------------------------------------------------------------------ crash-during-load / safe mode
-- boot = account save's small boot record { pending = true while loading, crashes = n }.
function E.BootStart(boot)
    if type(boot) ~= "table" then return false end
    if boot.pending then boot.crashes = (tonumber(boot.crashes) or 0) + 1 else boot.crashes = 0 end
    boot.pending = true
    ns.safeMode = (boot.crashes or 0) >= 2
    return ns.safeMode
end

function E.BootDone(boot)
    if type(boot) ~= "table" then return end
    boot.pending = nil
    if ns.safeMode then boot.crashes = 0 end   -- one safe session, then the next load tries normally
end
