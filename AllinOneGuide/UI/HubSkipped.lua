-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Basics batch P11 (2026-12-10): the Hub page "Skipped steps" (SKIPPED_PAGE), from the Guides page's active card
-- and /aog skipped: every skipped step of the open guide (its current detour when one is open) and the quests marked
-- "Not doing" or not offered by their quest giver, each with why and [Bring back] (undo-able, Engine E.BringBack).
-- Reads save.skips / save.notDoing only (through E.SkippedList); nothing new is saved. P12: the "Start over" and
-- "Bring back my old progress" buttons sit at the page's top (E.AskRestart / E.RestoreBackup).
--   ns.HubSkipped.Open(), .Rows() -> { { text, why, id } }, .page
local _, ns = ...
local Th, K = ns.Theme, ns.UIKit
local HK = ns.HubSkipped or {}
ns.HubSkipped = HK

local function L() return ns.L end
HK.MAX = 40   -- rows shown (a longer list ends with "+N more")

HK.WHY = { skip = "SKIPPED_WHY_SKIP", notdoing = "SKIPPED_WHY_NOTDOING", notoffered = "SKIPPED_WHY_GIVER" }

-- The page's rows for the focused guide: { text (plain step text), why (shown text), id (step id) }.
function HK.Rows()
    local out = {}
    local g = ns.Engine.Focused()
    if not g then return out end
    local top = g:Top()
    for _, e in ipairs(ns.Engine.SkippedList(top)) do
        local s = e.step
        local text = ns.UI and ns.UI.PlainText and ns.UI.PlainText(top:Text(s)) or tostring(top:Text(s))
        out[#out + 1] = { text = text, why = L()[HK.WHY[e.why]] or e.why, id = s.id, kind = e.why }
    end
    return out
end

local function Row(i)
    local p = HK.page
    local r = p.rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, p.parent)
    r.text = K.Text(r, "goal", "text")
    r.text:SetPoint("TOPLEFT", r, "TOPLEFT", 0, 0)
    r.text:SetWordWrap(true)
    r.why = K.Text(r, "small", "text.dim")
    r.why:SetPoint("TOPLEFT", r.text, "BOTTOMLEFT", 0, -2)
    r.button = K.Button(r, L().SKIPPED_BRING, function()
        if r.id ~= nil and ns.Engine.BringBack(r.id) then HK.Refresh() end
    end, { feature = "hub" })
    r.button:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, 0)
    p.rows[i] = r
    return r
end

function HK.Refresh()
    local p = HK.page
    if not p then return end
    local width = p.width
    local y = p.top
    local rows = HK.Rows()
    local backup = ns.Engine.RestartBackup and ns.Engine.RestartBackup()
    p.restore:SetShown(backup ~= nil)
    p.restart:SetShown(ns.Engine.Focused() ~= nil)
    p.none:SetShown(#rows == 0)
    if #rows == 0 then
        p.none:SetText(ns.Engine.Focused() and L().SKIPPED_NONE or L().STATE_NONE:match("^[^\n]*"))
        y = y + Th.LineHeight("goal") + 8
    end
    local shown = math.min(#rows, HK.MAX)
    for i = 1, shown do
        local d, r = rows[i], Row(i)
        r.id = d.id
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", p.parent, "TOPLEFT", 0, -y)
        r:SetWidth(width)
        local bw = r.button:GetWidth() or 80
        r.text:SetWidth(math.max(40, width - bw - 10))
        r.text:SetText(d.text)
        r.why:SetText(d.why)
        local h = math.max(r.button:GetHeight() or 20, (r.text:GetStringHeight() or 0) + 2 + Th.LineHeight("small"))
        r:SetHeight(h)
        r:Show()
        y = y + h + 8
    end
    for i = shown + 1, #p.rows do p.rows[i]:Hide() end
    p.more:SetShown(#rows > shown)
    if #rows > shown then
        p.more:ClearAllPoints()
        p.more:SetPoint("TOPLEFT", p.parent, "TOPLEFT", 0, -y)
        p.more:SetText(ns.U.Fill(L().MOB_MORE, { n = #rows - shown }))
        y = y + Th.LineHeight("small") + 8
    end
    ns.Hub.SetHeight("skipped", y + 8)
end

local function Build(parent, width)
    local p = { rows = {}, parent = parent, width = width }
    HK.page = p
    p.restart = K.Button(parent, L().CARD_RESTART, function() ns.Engine.AskRestart() end, { feature = "hub" })
    p.restart:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    p.restore = K.Button(parent, L().RESTART_BACKUP, function()
        if ns.Engine.RestoreBackup() then HK.Refresh() end
    end, { feature = "hub" })
    p.restore:SetPoint("LEFT", p.restart, "RIGHT", 10, 0)
    p.top = (p.restart:GetHeight() or Th.LineHeight("step")) + 12
    p.none = K.Text(parent, "goal", "text.dim")
    p.none:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -p.top)
    p.more = K.Text(parent, "small", "text.dim")
    return p.top + 40
end

function HK.Open()
    return ns.Hub and ns.Hub.Available() and ns.Hub.Open("skipped")
end

-- (no nav row: the plan's sub-page, reached from /aog skipped and the Guides page's active card)
ns.Hub.AddPage("skipped", { title = "SKIPPED_PAGE", icon = "badge.manual", order = 6, hidden = true, build = Build,
    refresh = function() HK.Refresh() end })

-- the page follows the guide while it's open (an Undo, a skip from the window)
ns.Bus.On("StepChanged", HK, function()
    if HK.page and ns.Hub.IsShown() and ns.Hub.current == "skipped" then ns.Errors.Call("hub", HK.Refresh) end
end, "hub", 80)

ns.Slash.Add("skipped", function()
    if not HK.Open() then ns.Print(L().SKIPPED_NONE) end
end, "HELP_SKIPPED")

-- Self-test line (part D adds it to MainParts): the page's rows match the engine's list.
ns.SelfChecks[#ns.SelfChecks + 1] = { label = "skipped page", fn = function(h)
    h.Count()
    local rows = HK.Rows()
    h.Info(("skipped page: %d rows, backup %s"):format(#rows,
        tostring(ns.Engine.RestartBackup and ns.Engine.RestartBackup() ~= nil)))
    for _, r in ipairs(rows) do
        if type(r.text) ~= "string" or r.text == "" or r.text:find("|c", 1, true) then
            h.Problem("skipped page: a row has no plain text (" .. tostring(r.id) .. ")")
        end
    end
end }
