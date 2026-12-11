-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Basics batch settings search (2026-12-11): the first page of the Settings group, "Find a setting" (SEARCH_PAGE).
-- A search box (K.SearchBox: never takes the keyboard by itself) matches every setting on a Settings page by its
-- name, its help line and its choice names (plain find, any case). The results are the real controls (HubSettings'
-- row builder HS.Row: changing one changes the setting, its own page shows the same value) with a dim
-- "On the Arrow page" under each. Empty box: a hint; no match: "No setting matches ...". No reset rows here.
--   ns.HubSearch.Matches(word) -> list of schema entries, .Layout(), .Build(parent, width), .controls[key],
--   .shown (how many results show), .query
local _, ns = ...
local Th, K = ns.Theme, ns.UIKit
local HSe = ns.HubSearch or {}
ns.HubSearch = HSe
HSe.controls, HSe.rows, HSe.query = {}, {}, ""

local function L() return ns.L end

-- Every text of a setting the search looks in (lower case, one string).
function HSe.Haystack(d)
    local Lc = L()
    local parts = { tostring(Lc[d.label] or d.key), tostring(Lc[d.tip] or "") }
    for _, k in pairs(d.choiceLabels or {}) do parts[#parts + 1] = tostring(Lc[k] or "") end
    return table.concat(parts, "\n"):lower()
end

-- The settings that match `word` (trimmed, any case), in Settings page order then schema order. "" = none.
function HSe.Matches(word)
    word = tostring(word or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
    local out = {}
    if word == "" then return out end
    for _, page in ipairs(ns.Settings.PAGES) do
        for _, d in ipairs(ns.Settings.Page(page)) do
            if HSe.Haystack(d):find(word, 1, true) then out[#out + 1] = d end
        end
    end
    return out
end

-- One result: a holder with the real control (built once per setting) and "On the <page> page" under it.
local function Result(d)
    local r = HSe.rows[d.key]
    if r then return r end
    local page = HSe.page
    r = CreateFrame("Frame", nil, page)
    r:SetWidth(HSe.width)
    local h = ns.HubSettings.Row(r, HSe.width, 0, d, HSe.controls)
    r.where = K.Text(r, "small", "text.dim")
    r.where:SetPoint("TOPLEFT", r, "TOPLEFT", Th.Size("box") + 8, -(h - 6))
    local title = L()["PAGE_" .. tostring(d.page):upper()] or d.page
    r.where:SetText(ns.U.Fill(L().SEARCH_ON_PAGE, { page = title }))
    r.h = h + Th.LineHeight("small") + 4
    r:SetHeight(r.h)
    HSe.rows[d.key] = r
    return r
end

-- Shows the results for the box's word under it; the page's height follows (scroll range).
function HSe.Layout()
    local page = HSe.page
    if not page then return 0 end
    local list = HSe.Matches(HSe.query)
    local want = {}
    for _, d in ipairs(list) do want[d.key] = true end
    for key, r in pairs(HSe.rows) do if not want[key] then r:Hide() end end
    local y = HSe.top
    for _, d in ipairs(list) do
        local r = Result(d)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -y)
        r:SetPoint("TOPRIGHT", page, "TOPRIGHT", -4, -y)
        r:Show()
        -- (the control shows the value saved now: it may have changed on its own page)
        local c = HSe.controls[d.key]
        if c and c.ctl then c.ctl:Set(ns.Settings.Shown(d.key)) end
        y = y + r.h
    end
    HSe.shown = #list
    local word = tostring(HSe.query or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if word == "" then
        HSe.note:SetText(L().SEARCH_HINT)
    elseif #list == 0 then
        HSe.note:SetText(ns.U.Fill(L().SEARCH_NONE, { word = word }))
    end
    HSe.note:SetShown(#list == 0)
    HSe.note:ClearAllPoints()
    HSe.note:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -y)
    if #list == 0 then y = y + math.max(Th.LineHeight("step"), HSe.note:GetStringHeight() or 0) + 6 end
    local h = y + 4
    if ns.Hub.current == "set.search" then ns.Hub.SetHeight("set.search", h) end
    return h
end

function HSe.Build(parent, width)
    -- (a rebuilt page, look change: new controls; HSe.page is set last, so the box's first change waits for it)
    HSe.page, HSe.rows, HSe.controls = nil, {}, {}
    HSe.width = width - 4
    HSe.search = K.SearchBox(parent, L().SEARCH_PAGE, function(text)
        HSe.query = text or ""
        if HSe.page == parent then HSe.Layout() end
    end, "hub")
    HSe.search:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    HSe.search:SetText(HSe.query)
    HSe.top = HSe.search:GetHeight() + 12
    HSe.note = K.Text(parent, "step", "text.dim")
    HSe.note:SetWordWrap(true)
    HSe.note:SetWidth(width - 4)
    HSe.page = parent
    return HSe.Layout()
end

-- (order HS.ORDER: before every Settings page, so the Settings group opens on it)
ns.Hub.AddPage("set.search", { title = "SEARCH_PAGE", group = "settings", order = ns.HubSettings.ORDER,
    build = function(parent, width) return HSe.Build(parent, width) end,
    refresh = function() HSe.Layout() end })

-- a look change rebuilds the page: the old controls go (as on the Settings pages)
ns.Bus.On("LookChanged", HSe, function()
    if ns.Hub.Dragging() then return end
    HSe.controls, HSe.rows = {}, {}
end, "hub", 79)
