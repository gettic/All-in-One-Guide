-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Key bindings (Bindings.xml): the names Blizzard's key binding page shows come from BINDING_HEADER_* /
-- BINDING_NAME_* globals (the binding format: Blizzard_Commentator\Bindings.xml and the BINDING_HEADER_
-- globals in the 1.60.1 UI source). The addon never sets a key itself; the player picks them.
-- The XML bodies call AllinOneGuide.Binding("<action>"); the step item key clicks the secure step button
-- directly (CLICK AllinOneGuideStepButton:LeftButton), so it works in combat.
local _, ns = ...
local Ky = {}
ns.Keys = Ky

Ky.ACTIONS = {
    toggle = function() ns.UI.Toggle() end,
    next = function() ns.Engine.Next() end,
    back = function() ns.Engine.Back() end,
    skip = function() ns.Engine.Skip() end,
    arrow = function() ns.Settings.Set("arrow", not ns.Settings.Get("arrow")) end,
    menu = function()
        if not ns.UI.IsShown() then ns.UI.Show() end
        local tb = ns.UI.title
        -- (part D, messy play: a window kept hidden by "Hide during fights" / in a dungeon / not on this character
        -- doesn't come up, and a drop-down hung on its hidden button has no place on screen: then the key does nothing)
        if ns.Menu.IsOpen() then
            ns.Menu.Close()
        elseif tb and tb.menu and tb.menu:IsVisible() then
            ns.Menu.Open(tb.menu, ns.UI.MenuItems(), { right = true })
        end
    end,
    -- basics batch P21 (tos 2026-12-10 item 3: one press = one plain action, nothing secure, no keys set by us)
    undo = function()
        if not ns.Engine.Undo() then ns.Print(ns.L.UNDO_NONE) end
    end,
    small = function() ns.Settings.Set("small", not ns.Settings.Get("small")) end,
    -- the arrow at the next step; pressed again: back to the current step. Also brings back an arrow hidden
    -- "until the next step" (Q3, the arrow's A.ShowAgain when the arrow part has it).
    arrownext = function() Ky.ArrowNext() end,
    guides = function()
        if ns.Hub and ns.Hub.Available() and ns.Hub.IsShown() then ns.Hub.Close() return end
        ns.UI.OpenGuides()
    end,
}

-- P21 "point the arrow at the next step": the same as the arrow menu's "Point at the next step" (a manual "show"
-- waypoint at the model's next row); a second press clears it (back to the current step).
function Ky.ArrowNext()
    local A, WP = ns.Arrow, ns.Waypoint
    if A and A.ShowAgain and A.hiddenFor and A.target == A.hiddenFor then A.ShowAgain() return "again" end
    if not WP then return nil end
    if Ky.nextShown and WP.targets.show == Ky.nextShown then
        Ky.nextShown = nil
        WP.ClearManual()
        return "back"
    end
    local m = ns.UI.model
    local row = m and m.state == "guide" and m.rows and m.rows[2]
    local s = row and row.step
    if not (s and s.map and s.x and s.y) then return nil end
    local g = ns.Engine.Focused()
    local t = { map = s.map, x = s.x, y = s.y, r = s.r, title = g and g:Top():Text(s) }
    WP.Set("show", t)
    Ky.nextShown = WP.targets.show
    return "next"
end

-- binding name (without BINDING_NAME_) -> locale key
Ky.NAMES = {
    ALLINONEGUIDE_TOGGLE = "KEY_TOGGLE",
    ALLINONEGUIDE_NEXT = "KEY_NEXT",
    ALLINONEGUIDE_BACK = "KEY_BACK",
    ALLINONEGUIDE_SKIP = "KEY_SKIP",
    ALLINONEGUIDE_ARROW = "KEY_ARROW",
    ALLINONEGUIDE_MENU = "KEY_MENU",
    ALLINONEGUIDE_UNDO = "KEY_UNDO",
    ALLINONEGUIDE_SMALL = "KEY_SMALL",
    ALLINONEGUIDE_ARROWNEXT = "KEY_ARROWNEXT",
    ALLINONEGUIDE_GUIDES = "KEY_GUIDES",
    ["CLICK AllinOneGuideStepButton:LeftButton"] = "KEY_ITEM",
    ["CLICK AllinOneGuideTargetButton:LeftButton"] = "KEY_TARGET",
}
-- (2026-12-06) the more target buttons 2-8: one key each (the player's choice; never one key that steps through them)
Ky.NUMBERED = {}
for i = 2, 8 do Ky.NUMBERED["CLICK AllinOneGuideTargetButton" .. i .. ":LeftButton"] = i end

function Ky.Run(action)
    local fn = Ky.ACTIONS[action]
    if not fn or ns.safeMode then return false end
    ns.Errors.Click("ui", fn)   -- (the player's key: never dropped after "ui" errors)
    return true
end

-- The binding globals (in the chosen language). Set at load, before Blizzard's key binding page reads them.
function Ky.SetNames()
    _G.BINDING_HEADER_ALLINONEGUIDE = ns.TITLE
    for name, key in pairs(Ky.NAMES) do _G["BINDING_NAME_" .. name] = ns.L[key] end
    for name, n in pairs(Ky.NUMBERED) do
        _G["BINDING_NAME_" .. name] = (tostring(ns.L.KEY_TARGET_N or "Target button {n}"):gsub("{n}", tostring(n)))
    end
end
Ky.SetNames()
ns.Bus.On("Login", Ky, Ky.SetNames, "ui", 10)

AllinOneGuide.Binding = Ky.Run
