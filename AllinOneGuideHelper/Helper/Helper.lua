-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Start-up and the status line of the All-in-One Guide Data Helper.
--   ADDON_LOADED: version (the `v` of every page; the page header's ad=h tells our pages apart), the save
--   PLAYER_LOGIN: does All-in-One Guide record? Then this helper stays idle: no event, no timer, nothing recorded
--                 (exactly one records; tos C2). Else the shared recorder starts like in the guide (bus "Login").
-- Read only towards the guide: it never loads, enables or disables it and never writes its save.
-- /aogdata: one status line; /aogdata on | off = "Don't record" (off here also stops the guide's recording);
-- /aogdata clear (twice) deletes the facts this helper recorded.
local _, ns = ...
local Co = ns.Compat
local H = { state = nil, MIN_GUIDE = { 0, 2, 10, 3 }, GUIDE = "AllinOneGuide" }
ns.Helper = H

-- "0.3.1-beta.4" -> { 0, 3, 1, 4 }; a release has no beta number and counts above all its betas (4th = math.huge);
-- nil when it isn't a version
local function Version(s)
    if type(s) ~= "string" then return nil end
    local a, b, c, rest = s:match("^v?(%d+)%.(%d+)%.(%d+)(.*)$")
    if not a then return nil end
    local beta = rest:match("^%-beta%.(%d+)")
    return { tonumber(a), tonumber(b), tonumber(c), beta and tonumber(beta) or math.huge }
end
local function AtLeast(v, min)
    for i = 1, 4 do
        if v[i] ~= min[i] then return v[i] > min[i] end
    end
    return true
end
H.Version, H.AtLeast = Version, AtLeast

-- Does All-in-One Guide record in this session? Decided at PLAYER_LOGIN (every addon that isn't load-on-demand is
-- loaded by then). Nothing secret is ever compared: the guide's own flag first (Data\Gather.lua sets it), then its
-- .toc version (Co.AddOnMeta gives nil for a secret), then whether its save already has a recorder part.
function H.GuideRecords()
    local g = rawget(_G, H.GUIDE)
    if type(g) == "table" and rawget(g, "records") == 1 then return true end
    -- is the guide loaded at all? (without the add-on API: its code global says so)
    local f = Co.fn.IsAddOnLoaded or Co.fn.IsAddOnLoadedOld
    local loaded
    if f then
        local ok, v = pcall(f, H.GUIDE)
        loaded = ok and Co.IsTrue(v)
    else
        loaded = type(g) == "table"
    end
    if not loaded then return false end
    local v = Version(Co.AddOnMeta(H.GUIDE, "Version"))
    -- 0.2.10-beta.3 and later has the recorder switched on; an older, missing or secret version: ask the save
    if v and AtLeast(v, H.MIN_GUIDE) then return true end
    local db = rawget(_G, "AllinOneGuideDB")
    local mods = type(db) == "table" and rawget(db, "modules")
    return type(mods) == "table" and type(rawget(mods, "gather")) == "table"
end

function H.AddonLoaded(_, name)
    if name ~= ns.ADDON then return end
    ns.Events.Off("ADDON_LOADED", H)
    ns.version = Co.AddOnMeta(ns.ADDON, "Version") or "?"
    ns.DB.Init()
end

function H.Login()
    ns.Events.Off("PLAYER_LOGIN", H)
    if H.GuideRecords() then
        H.state = "guide"
        return
    end
    H.state = ns.DB.readOnly.account and "newer" or "recording"
    if H.state ~= "recording" then return end
    ns.charKey = Co.CharacterKey()       -- in memory only: takes your name out of error lines (Core\Util.lua)
    ns.GameState.Start()
    ns.Bus.Fire("Login")                 -- Data\Gather.lua starts the recorder 3 s later (if not "Don't record")
end

ns.Events.On("ADDON_LOADED", H, H.AddonLoaded, "core")
ns.Events.On("PLAYER_LOGIN", H, H.Login, "core")

-- ------------------------------------------------------------------ the status line
-- The recorder's own self-check (Data\Gather.lua): its problems only, as one short text (nil when all is well)
function H.Check()
    local problems = {}
    local h = { Count = function() end, Info = function() end, Skip = function() end,
        Problem = function(...) problems[#problems + 1] = table.concat({ ... }, " ") end }
    for _, c in ipairs(ns.SelfChecks) do
        local ok, err = pcall(c.fn, h)
        if not ok then problems[#problems + 1] = c.label .. " " .. tostring(err) end
    end
    return #problems > 0 and table.concat(problems, "; ") or nil
end

-- facts recorded (live + sealed) and sealed pages waiting for the Addon Manager; 0, 0 without a recorder part
function H.Counts()
    local G = ns.Gather
    local sv = ns.DB.account
    if not (G and type(sv) == "table" and type(sv.modules) == "table" and type(sv.modules.gather) == "table") then
        return 0, 0
    end
    local _, total = G.Counts()
    return total or 0, #G.Pages()
end

function H.StatusLine()
    local on = ns.Settings.Get("gatherData")
    local facts, pages = H.Counts()
    local kept = ("%d facts recorded, %d pages ready for the Addon Manager."):format(facts, pages)
    local line
    if H.state == "guide" then
        line = on and "All-in-One Guide records the game facts for you, so this helper stays idle. Type /aogdata off to stop all recording."
            or "Don't record is on, so All-in-One Guide doesn't record either (from the next /reload). Type /aogdata on to record again."
    elseif H.state == "newer" then
        line = "these facts were saved by a newer version of this helper, so nothing is recorded or changed. " .. kept
    elseif not H.state then
        line = "starting."
    elseif on then
        line = "recording. " .. kept .. " Type /aogdata off to stop."
    else
        line = "Don't record is on: nothing is recorded. " .. kept .. " Type /aogdata on to record again."
    end
    local problem = H.Check()
    if problem then line = line .. " (check: " .. problem .. ")" end
    return line
end

function H.Command(msg)
    local word = tostring(msg or ""):lower():match("^%s*(%S*)") or ""
    -- /aogdata clear: two steps (the shared G.Clear: a second call within G.CLEAR_WAIT s deletes). Only this
    -- helper's own save (its copy of the recorder never touches the guide's); a newer save is never changed.
    if word == "clear" then
        local G = ns.Gather
        if H.state == "newer" or ns.DB.readOnly.account then
            ns.Print(H.StatusLine())
        elseif G.Clear() then
            ns.Print("deleted the facts this helper recorded (All-in-One Guide's own are not touched).")
        else
            ns.Print(("type /aogdata clear again within %d seconds to delete the facts this helper recorded."):format(G.CLEAR_WAIT))
        end
        return
    end
    if word == "on" or word == "off" then
        local want = word == "on"
        if ns.Settings.Get("gatherData") ~= want and not ns.Settings.Set("gatherData", want) then
            ns.Print(H.StatusLine())
            return
        end
    end
    ns.Print(H.StatusLine())
end

SLASH_AOGDATA1 = "/aogdata"
SlashCmdList.AOGDATA = function(msg) ns.Errors.Call("slash", H.Command, msg) end
