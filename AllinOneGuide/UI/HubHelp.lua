-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The Hub's "Data guide" page (/aog dataguide): what it is and what is sent (until there is an answer), "Stop
-- helping" / "Start helping", then the quests that need them (Show me = the arrow), what they found, and how to send it.
-- The work is in Engine\DataGuide.lua.
--   ns.HubHelp.Refresh(), .Copy(), .page
local _, ns = ...
local Th, K = ns.Theme, ns.UIKit
local HH = { ROWS = 6 }
ns.HubHelp = HH

-- the channel in the addon's Discord (README, "Help on Discord")
HH.CHANNEL = "#gettics-guide-support-desk"

local function L() return ns.L end

-- What we ask for, in one line: "Unknown: who takes it back".
function HH.Ask(r)
    local _, hand, goals = ns.DataGuide.Asks(r.q)
    if r.log then
        if goals and not r.ready then return L().DG_DO_GOAL end
        if hand then return r.ready and L().DG_DO_HAND or L().DG_DO_BOTH end
        return L().DG_DO_GOAL
    end
    return hand and goals and L().DG_ASK_BOTH or hand and L().DG_ASK_HAND or L().DG_ASK_GOAL
end

local function Where(r)
    if r.log then return L().DG_IN_LOG end
    local zone = ns.Compat.MapName(r.map)
    local far = r.yards and ns.Locale.Distance(r.yards)
    return zone and far and zone .. ", " .. far or zone or far or ""
end

function HH.Copy()
    local text, n = ns.DataGuide.Text()
    if not text then return nil end
    ns.Popups.Copy(ns.Locale.Plural(n, "DG_COPY_TITLE"), text, ns.U.Fill(L().DG_COPY_NOTE, { channel = HH.CHANNEL }))
    return text
end

-- ------------------------------------------------------------------ building
local function Row(i)
    local p = HH.page
    local r = p.rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, p.parent)
    r.button = K.Button(r, L().DG_SHOW, function()
        if ns.DataGuide.Pointing(r.q) then ns.DataGuide.Unpoint(r.q) else ns.DataGuide.Show(r.q) end
        HH.Refresh()
    end, { feature = "hub" })
    r.button:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, 0)
    r.name = K.Text(r, "step", "quest")
    r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 0, 0)
    r.ask = K.Text(r, "goal", "text")
    r.ask:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -2)
    r.where = K.Text(r, "goal", "text.dim")
    r.where:SetPoint("TOPLEFT", r.ask, "BOTTOMLEFT", 0, -2)
    p.rows[i] = r
    return r
end

-- Puts a part at the page's running height and shows it.
local function At(o, y, x)
    o:ClearAllPoints()
    o:SetPoint("TOPLEFT", HH.page.parent, "TOPLEFT", x or 0, -y)
    o:Show()
end
local function Line(o, y, text, gap)
    At(o, y)
    o:SetText(text)
    return y + math.max(Th.LineHeight("goal"), o:GetStringHeight() or 0) + (gap or 8)
end

function HH.Refresh()
    local p, D = HH.page, ns.DataGuide
    if not p then return end
    local on, rec = D.On(), D.Recording()
    for _, o in ipairs(p.parts) do o:Hide() end
    for _, r in ipairs(p.rows) do r:Hide() end
    local bh = p.toggle:GetHeight()
    local y = p.top
    local all, wait = #D.Finds(), #D.Waiting()
    if not on or all == 0 then
        y = Line(p.intro, y, L().DG_INTRO)
        y = Line(p.what, y, L().DG_WHAT, 10)
    end
    p.toggle:SetLabel(on and L().DG_STOP or L().DG_START)
    p.toggle:SetPrimary(not on)
    At(p.toggle, y)
    p.data:ClearAllPoints()
    p.data:SetPoint("LEFT", p.toggle, "RIGHT", 10, 0)
    p.data:Show()
    y = y + bh + 14
    if on and not rec then
        y = Line(p.off, y, L().DG_REC_OFF)
        -- (switched off in the Data Helper: only its own command turns that on again)
        if ns.Gather.HelperOff() then
            y = Line(p.helper, y, L().DG_REC_HELPER, 14)
        else
            At(p.record, y)
            y = y + bh + 14
        end
    end
    -- (the answers first: sending them is what gets forgotten)
    if on or wait > 0 then
        At(p.found, y)
        y = y + Th.LineHeight("header") + 6
        if all == 0 then
            y = Line(p.count, y, L().DG_FOUND_NONE)
        else
            y = Line(p.count, y, ns.Locale.Plural(all, "DG_FOUND") .. " " .. (wait > 0 and ns.U.Fill(L().DG_WAIT, { n = wait }) or L().DG_ALL_SENT))
        end
        if wait > 0 then
            y = Line(p.how, y, L().DG_HOW)
            y = Line(p.how2, y, L().DG_HOW2, 10)
            At(p.sent, y)
            p.copy:ClearAllPoints()
            p.copy:SetPoint("LEFT", p.sent, "RIGHT", 10, 0)
            p.copy:Show()
            y = y + bh
        end
        y = y + 14
    end
    if on then
        local list = D.List()
        At(p.todo, y)
        y = y + Th.LineHeight("header") + 6
        if #list == 0 then
            local at = D.Next()
            y = Line(p.none, y, at and ns.U.Fill(L().DG_NONE_NEXT, { level = at }) or L().DG_NONE, 14)
        end
        for i = 1, math.min(#list, HH.ROWS) do
            local d, r = list[i], Row(i)
            r.q = d.q
            local pointing = D.Pointing(d.q)
            r.button:SetLabel(pointing and L().DG_HIDE or L().DG_SHOW)
            r.button:SetShown(pointing or D.Target(d.q) ~= nil)
            local w = p.width - (r.button:GetWidth() or 80) - 10
            r.name:SetText(D.Name(d.q))
            r.ask:SetText(HH.Ask(d))
            r.where:SetText(Where(d))
            for _, t in ipairs({ r.name, r.ask, r.where }) do t:SetWidth(w) end
            local h = math.max(r.button:GetHeight(), r.name:GetStringHeight() + r.ask:GetStringHeight() + r.where:GetStringHeight() + 4)
            r:SetSize(p.width, h)
            At(r, y)
            y = y + h + 12
        end
        if #list > HH.ROWS then y = Line(p.more, y, ns.U.Fill(L().MOB_MORE, { n = #list - HH.ROWS })) end
        y = y + 6
    end
    ns.Hub.SetHeight("dataguide", y + 8)
    return y + 8
end

local function Build(parent, width)
    local p = { parent = parent, width = width, rows = {}, parts = {}, top = Th.LineHeight("header") + 6 }
    local function Part(key, o)
        p[key], p.parts[#p.parts + 1] = o, o
        return o
    end
    local function Text(key, font, color)
        local fs = Part(key, K.Text(parent, font, color))
        fs:SetWordWrap(true)
        fs:SetWidth(width)
        return fs
    end
    local function Button(key, text, fn, primary)
        return Part(key, K.Button(parent, text, function() fn() HH.Refresh() end, { feature = "hub", primary = primary }))
    end
    local title = K.Text(parent, "header", "zone")
    title:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    title:SetText(L().DG_TITLE)
    Text("intro", "goal", "text")
    Text("what", "goal", "text.dim")
    Button("toggle", L().DG_START, function() ns.DataGuide.Set(not ns.DataGuide.On()) end, true)
    Button("data", L().DG_DATA, function() ns.HubData.Open() end)
    Text("off", "goal", "notice.danger")
    Text("helper", "goal", "text")
    Button("record", L().DG_REC_ON, function() ns.Settings.Set("gatherData", true) end, true)
    Text("todo", "header", "zone"):SetText(L().DG_TODO)
    Text("none", "goal", "text")
    Text("more", "goal", "text.dim")
    Text("found", "header", "zone"):SetText(L().DG_YOURS)
    Text("count", "goal", "text")
    Text("how", "goal", "text")
    Text("how2", "goal", "text.dim")
    Button("sent", L().DG_SENT, function() ns.DataGuide.Sent() end, true)
    Button("copy", L().DG_COPY, HH.Copy)
    HH.page = p
    return HH.Refresh()
end

ns.Hub.AddPage("dataguide", { title = "HUB_DATAGUIDE", icon = "badge.accept", order = 56, build = Build,
    refresh = function() HH.Refresh() end })

ns.Bus.On("DataGuideChanged", HH, function()
    if HH.page and ns.Hub.IsShown() and ns.Hub.current == "dataguide" then HH.Refresh() end
end, "hub")

ns.Slash.Add("dataguide", function() ns.Hub.Open("dataguide") end, "HELP_DATAGUIDE")
