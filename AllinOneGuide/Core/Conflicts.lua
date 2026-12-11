-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Other addons that do some of the same work (by folder name, from the data list below). Nothing is shown
-- in the steps window for them (the user, 2026-12-06: hide the "also running" line from the start). When an
-- addon that draws quest pins on the maps is first found (at login or loaded later) and our pins are on, our
-- map + minimap pins are turned off once, silently (`pinsOffOnce`); if the player turns them back on they
-- stay on. Taint watch: ADDON_ACTION_BLOCKED / ADDON_ACTION_FORBIDDEN naming us go to the debug log and the
-- self-test (the events and their payload: RestrictedActionsDocumentation.lua in the 1.60.1 UI source).
--   ns.Conflicts.Scan() -> { names }, pins    .Check()    .taint (list of "EVENT: function")
-- The list holds free addons only (the project's rule: no paid guide addons are named anywhere).
local _, ns = ...
local Cf = { taint = {}, MAX_TAINT = 10 }
ns.Conflicts = Cf

-- pins = it draws quest pins on the maps too
Cf.LIST = {
    { name = "Questie", pins = true },
    { name = "pfQuest", pins = true },
    { name = "ClassicCodex", pins = true },
    { name = "TomTom" },
    { name = "Guidelime" },
    { name = "Mapster" },
}

function Cf.Scan()
    local found, pins = {}, false
    for _, a in ipairs(Cf.LIST) do
        if ns.Compat.IsAddOnLoaded(a.name) then
            found[#found + 1] = a.name
            pins = pins or a.pins == true
        end
    end
    return found, pins
end

local function PinsOff()
    ns.Settings.Set("mapPins", false)
    ns.Settings.Set("minimapPins", false)
end
Cf.PinsOff = PinsOff

-- Once per account ever: a pins addon found while our pins are on turns ours off, without a word.
-- Returns true when it turned them off.
-- (2026-12-10, the user: "Yes, once for them too") the flag is now `pinsOffOnce`: players who already had the old
-- `pinsOffered` (from the version that only offered it) get our pins off once more too. `pinsOffered` is still
-- written so an older version reading this save doesn't do it again.
function Cf.Check()
    if ns.safeMode or ns.DB.readOnly.account then return false end
    local found, pins = Cf.Scan()
    if #found == 0 then return false end
    local saved = ns.DB.Module("conflicts", "account", 1)
    if not saved then return false end
    saved.seen = table.concat(found, ",")
    if not pins or saved.pinsOffOnce then return false end
    saved.pinsOffOnce = true
    saved.pinsOffered = true
    if not (ns.Settings.Get("mapPins") or ns.Settings.Get("minimapPins")) then return false end
    PinsOff()
    ns.Errors.Debug("conflicts: pins off (%s)", saved.seen)
    return true
end

function Cf.OnBlocked(event, who, fn)
    if who ~= ns.ADDON then return end
    local line = tostring(event) .. ": " .. tostring(fn)
    if #Cf.taint < Cf.MAX_TAINT then Cf.taint[#Cf.taint + 1] = line end
    ns.Errors.Debug("taint %s", line)
end

-- A pins addon loaded after login (load on demand, or enabled later): check again.
function Cf.OnAddonLoaded(_, name)
    for _, a in ipairs(Cf.LIST) do
        if a.pins and a.name == name then
            ns.Errors.Call("conflicts", Cf.Check)
            return
        end
    end
end

ns.Bus.On("Login", Cf, function()
    ns.Events.On("ADDON_ACTION_BLOCKED", Cf, Cf.OnBlocked, "conflicts")
    ns.Events.On("ADDON_ACTION_FORBIDDEN", Cf, Cf.OnBlocked, "conflicts")
    ns.Events.On("ADDON_LOADED", Cf, Cf.OnAddonLoaded, "conflicts")
    if not ns.Test.quietFirstRun then
        ns.Compat.After(5, function() ns.Errors.Call("conflicts", Cf.Check) end)
    end
end, "conflicts", 90)

ns.SelfChecks[#ns.SelfChecks + 1] = { label = "taint", fn = function(h)
    h.Count()
    for _, line in ipairs(Cf.taint) do h.Problem("blocked action: " .. line) end
    local found = Cf.Scan()
    h.Info("other addons: " .. (#found > 0 and table.concat(found, ", ") or "none"))
end }
