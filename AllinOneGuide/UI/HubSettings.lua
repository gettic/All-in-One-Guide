-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The main window's Settings pages (2026-11-25; they replace the settings in Blizzard's Options > AddOns, which
-- keeps one button that opens them: UI\Settings.lua). One page per ns.Settings.PAGES entry ("set.<page>",
-- in the "settings" group), built from the schema: a tick box, slider or drop-down per setting with its name,
-- a dim help line (SETTIP_*) and the default in the tooltip; "Reset this page" at the end; Advanced also
-- "Reset window positions" (asks first). All our own plain controls (UI\Kit.lua; tos: no Blizzard templates).
--   ns.HubSettings.Set(d, v), .Refresh(page), .Build(page, parent, width), .controls[key], .resets[page]
local _, ns = ...
local Th, K = ns.Theme, ns.UIKit
local HS = { controls = {}, resets = {}, ORDER = 21 }
ns.HubSettings = HS

local function L() return ns.L end

-- A value from a control: sliders round to their step, the language goes through /aog lang (asks to reload).
function HS.Set(d, v)
    ns.SettingsUI.SetFromPanel(d, v)
    HS.Show(d)
end

-- One control shows the saved value (on its Settings page and, when it's there, on the search page).
function HS.Show(d)
    -- (a change waiting for the end of combat shows its new value, not the old one)
    local c = HS.controls[d.key]
    if c then c.ctl:Set(ns.Settings.Shown(d.key)) end
    local HSe = ns.HubSearch
    local s = HSe and HSe.controls and HSe.controls[d.key]
    if s and s.ctl then s.ctl:Set(ns.Settings.Shown(d.key)) end
end

local function HelpLine(parent, width, text)
    local fs = K.Text(parent, "goal", "text.dim")
    fs:SetWordWrap(true)
    fs:SetWidth(width)
    fs:SetText(text or "")
    return fs
end

-- One setting's row; returns its height (and the row's parts). `store` = where the control is kept (default
-- HS.controls; the search page keeps its own, HubSearch.controls).
local function Row(parent, width, y, d, store)
    local tip = ns.SettingsUI.Tooltip(d)
    local c = { kind = d.kind, d = d }
    local labelText = L()[d.label] or d.key
    -- (ui look check, target moon: drop-down / slider rows line up their label and help with the checkbox rows'
    -- text, and keep HS.HELP_GAP between the control and the help)
    local helpX, gap = Th.Size("box") + 8, 0
    if d.kind == "bool" then
        c.ctl = K.Choice(parent, labelText, function(self) HS.Set(d, not self.on) end, false, "hub")
        c.ctl:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -y)
        c.ctl:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
    else
        gap = HS.HELP_GAP
        c.label = K.Text(parent, "step", "text")
        c.label:SetPoint("TOPLEFT", parent, "TOPLEFT", helpX, -(y + 4))
        c.label:SetText(labelText)
        if d.kind == "number" then
            c.ctl = K.Slider(parent, d, function(v) HS.Set(d, v) end, "hub")
        else
            c.ctl = K.Dropdown(parent, d, function(v) HS.Set(d, v) end, "hub")
        end
        c.ctl:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, -y)
        c.label:SetPoint("RIGHT", c.ctl, "LEFT", -8, 0)
    end
    -- sliders: a dim hint that the wheel works only after a click (missing key: no hint)
    local lines = { tip }
    if d.kind == "number" and L().SET_SLIDER_WHEEL then lines[2] = L().SET_SLIDER_WHEEL end
    c.ctl:HookScript("OnEnter", function(self) K.Tooltip(self, labelText, lines) end)
    c.ctl:HookScript("OnLeave", K.HideTooltip)
    local rowH = math.max(c.ctl:GetHeight() or 0, Th.LineHeight("step") + 4)
    c.help = HelpLine(parent, width - helpX, L()[d.tip] or "")
    c.help:SetPoint("TOPLEFT", parent, "TOPLEFT", helpX, -(y + rowH + gap))
    local helpH = math.max(Th.LineHeight("goal"), c.help:GetStringHeight() or 0)
    store = store or HS.controls
    store[d.key] = c
    c.ctl:Set(ns.Settings.Shown(d.key))
    return rowH + gap + helpH + 10, c
end
HS.HELP_GAP = 4
HS.Row = Row   -- (basics batch: the settings search page shows the real controls)

local function ResetRow(parent, y, label, fn, button)
    local t = K.Text(parent, "step", "text")
    t:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(y + 6))
    t:SetText(label)
    local b = K.Button(parent, button or L().SET_RESET_BUTTON, fn, { feature = "hub" })
    b:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, -y)
    t:SetPoint("RIGHT", b, "LEFT", -8, 0)
    return b, (b:GetHeight() or 24) + 8
end

-- The Automation page's first lines: the rules for everything on it, and another addon that does the same.
local function AutoTop(parent, width)
    local rules = HelpLine(parent, width, L().AUTO_RULES)
    rules:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    local y = math.max(Th.LineHeight("goal"), rules:GetStringHeight() or 0) + 10
    local text = ns.AutoQuest and ns.AutoQuest.OtherText()
    if not text then return y end
    local other = HelpLine(parent, width, text)
    K.Color(other, "accentText")
    other:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -y)
    return y + math.max(Th.LineHeight("goal"), other:GetStringHeight() or 0) + 10
end

function HS.Build(page, parent, width)
    local y = 0
    if page == "automation" then y = AutoTop(parent, width) end
    for _, d in ipairs(ns.Settings.Page(page)) do y = y + Row(parent, width, y, d) end
    -- a hair line, then the reset row(s)
    local line = K.Fill(parent, "ARTWORK", "divider")
    line:SetHeight(K.Hair(1))
    line:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -y)
    line:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, -y)
    y = y + 8
    local resets = {}
    -- (every automatic thing is off by default, so that page's reset is its one "all off" switch)
    local auto = page == "automation"
    local b, h = ResetRow(parent, y, auto and L().AUTO_ALL_OFF or L().SET_RESET_PAGE, function()
        ns.Settings.ResetPage(page)
        HS.Refresh(page)
    end, auto and L().AUTO_ALL_OFF_BUTTON or nil)
    resets[1] = b
    y = y + h
    if page == "advanced" then
        b, h = ResetRow(parent, y, L().SET_RESETPOS, function()
            ns.Popups.Confirm({ kind = "resetpos", text = L().DIALOG_RESETPOS, accept = function() ns.UI.ResetPos() end })
        end)
        resets[2] = b
        y = y + h
    end
    if page == "general" and ns.Welcome then
        b, h = ResetRow(parent, y, L().WELCOME_ROW, function()
            ns.Hub.Close()
            ns.Welcome.Open()
        end, L().WELCOME_OPEN)
        resets[2] = b
        y = y + h
    end
    HS.resets[page] = resets
    return y + 4
end

-- A page whose lines changed (not only its values) is made again.
function HS.Remake(page)
    local Hub = ns.Hub
    local p = Hub.pages["set." .. page]
    if not (p and p.child) then return end
    p.child:Hide()
    p.child, p.height = nil, nil
    if Hub.frame:IsShown() and Hub.current == "set." .. page then Hub.Show(Hub.current, true) end
end

-- Every control on a page shows its saved value again.
function HS.Refresh(page)
    for _, d in ipairs(ns.Settings.Page(page)) do HS.Show(d) end
end

for i, page in ipairs(ns.Settings.PAGES) do
    ns.Hub.AddPage("set." .. page, { title = "PAGE_" .. page:upper(), group = "settings", order = HS.ORDER + i,
        build = function(parent, width) return HS.Build(page, parent, width) end,
        refresh = function() HS.Refresh(page) end })
end

-- A value changed somewhere else (title menu, a key, a reset): the open page shows it.
ns.Bus.On("SettingsChanged", HS, function(_, key)
    local d = ns.Settings.byKey[key]
    if d then HS.Show(d) end
end, "hub", 90)
-- a rebuilt page (look change) makes new controls; while a slider is dragged the page waits for the
-- release (Hub.Rebuild), and so do these
ns.Bus.On("LookChanged", HS, function()
    if ns.Hub.Dragging() then return end
    HS.controls, HS.resets = {}, {}
end, "hub", 79)
-- Self-test (font size fix): sliders snap and clamp to their schema bounds, a value they already show sends
-- nothing, and the smallest text size still gives readable step text.
ns.SelfChecks[#ns.SelfChecks + 1] = { label = "sliders", fn = function(h)
    h.Count()
    for _, d in ipairs(ns.Settings.schema) do
        if d.kind == "number" and d.page then
            if K.SnapValue(d, d.min - 10) ~= d.min or K.SnapValue(d, d.max + 10) ~= d.max then
                h.Problem("slider " .. d.key .. ": doesn't clamp to " .. d.min .. ".." .. d.max)
            end
        end
    end
    local fd = ns.Settings.byKey.fontSize
    local base = Th.Raw("font.step")
    local smallest = math.floor(((type(base) == "table" and base.size) or 12) + fd.min)
    if smallest < Th.MIN_FONT then h.Problem("text size " .. fd.min .. ": step text " .. smallest .. " pt, under " .. Th.MIN_FONT) end
    if K.dragging then h.Info("sliders: one is being dragged") end
end }

ns.Bus.On("SliderReleased", HS, function()
    if ns.Hub.rebuildLater then HS.controls, HS.resets = {}, {} end
end, "hub", 79)
