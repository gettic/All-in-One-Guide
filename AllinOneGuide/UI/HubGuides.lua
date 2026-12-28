-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The main window's Guides page (2026-11-25): every installed guide pack as a card
-- (shield, title, faction tag, levels and steps, how far this character got, Active / Switch) plus the guides
-- we plan (ns.PlannedGuides, dimmed, "Coming in vX": text only, no links, tos). Search box, filter chips
-- (All / Alliance / Horde / Coming soon) and the order: guides that fit this character first, then by title.
-- Progress is read from the save without creating entries (DB.Guide would make one per card).
-- Switching away from a guide that's past its first step asks first ("Your place ... is kept").
--   ns.HubGuides.List(), .Progress(id), .Switch(id), .Layout(), .filter, .query, .cards
local _, ns = ...
local Th, K = ns.Theme, ns.UIKit
local HG = { filter = "all", query = "", cards = {}, chips = {} }
ns.HubGuides = HG

local function L() return ns.L end
local P, E = ns.Packs, ns.Engine

-- How far this character got in a guide: step number, step count (nil, count when never opened).
-- routeId = nil: the pack's first route (the one OpenGuide opens).
-- The open guide counts like its window: only the steps for this character.
function HG.Progress(id, routeId)
    local g = not routeId and E.Focused()
    if g and g.key:match("^([^/]+)") == id and ns.UI and ns.UI.Numbers then
        local numbers, n = ns.UI.Numbers(g)
        return numbers[g.pos or 1] or 1, n, true
    end
    local route = P.Open(id, routeId)
    if not route then return nil, 0 end
    local count = P.Count(route)
    local guides = ns.DB.char and ns.DB.char.guides
    local save = type(guides) == "table" and guides[E.Key(id, route.id)]
    local cur = type(save) == "table" and save.current
    local i = cur and P.IndexOf(route, cur)
    return i, count
end

local function FocusPack()
    local g = E.Focused()
    return g and g.key:match("^([^/]+)")
end

-- One installed route pack's card data (2026-12-06 "can't see any guides": each card is read on its own, so one
-- pack that can't be read leaves a plain card instead of an empty page).
local function InstalledCard(id, h, focus)
    local i, count, mine = HG.Progress(id)
    local lv = type(h.levels) == "table" and h.levels or {}
    return { id = id, title = E.GuideTitle(id), faction = h.faction, a = lv[1], b = lv[2],
        steps = count, at = i, mine = mine, fits = E.Fits(id, false), active = id == focus,
        blurb = type(h.blurb) == "string" and h.blurb or nil }
end

-- A pack in a guide pack addon that isn't loaded (installed: loads on Switch; else one neutral status line).
local function KnownCard(id, k)
    local PL = ns.PackLoader
    local st, folder = PL.PackState(id)
    local lv = type(k.levels) == "table" and k.levels or {}
    local title = (ns.Locale.code == "daDK" and k.da) or k.title or id
    local faction = E.ctx and E.ctx.faction
    return { id = id, title = title, faction = k.faction, a = lv[1], b = lv[2],
        fits = k.faction == nil or k.faction == "Neutral" or k.faction == faction,
        pack = st, folder = folder,
        blurb = st ~= "ready" and folder and ns.U.Fill(L().PACKS_IN, { title = PL.Title(folder) }) or nil }
end

-- Runs fn(...) for one card; an error is kept (feature "hub", never switched off) and nil comes back.
local function Safe(fn, ...)
    local ok, c = ns.Errors.Call("hub", fn, ...)
    if ok and type(c) == "table" then return c end
    return nil
end

local function KnownList()
    return type(ns.KnownPacks) == "table" and type(ns.KnownPacks.packs) == "table" and ns.KnownPacks.packs or {}
end

-- The cards' data: installed route packs, then planned ones that aren't installed.
function HG.List()
    ns.Errors.Call("hub", E.UpdateCtx)
    local out, have = {}, {}
    local okF, focus = ns.Errors.Call("hub", FocusPack)
    focus = okF and focus or nil
    for _, id in ipairs(P.List()) do
        local h = P.Header(id)
        if type(h) == "table" and h.kind == "route" then
            have[id] = true
            -- (a pack that can't be read still gets a card that opens it)
            out[#out + 1] = Safe(InstalledCard, id, h, focus)
                or { id = id, title = type(h.title) == "string" and h.title or id, faction = h.faction, fits = true,
                     active = id == focus }
        end
    end
    -- v0.2.5: packs in a guide pack addon that isn't loaded: installed (loads on Switch), or one neutral status line
    -- (not installed / turned off / out of date; tos T28: no pop-ups, no repeats)
    local known = KnownList()
    local PL = ns.PackLoader
    for id, k in pairs(known) do
        if not have[id] and PL and type(k) == "table" and (k.kind == nil or k.kind == "route") then
            have[id] = true
            out[#out + 1] = Safe(KnownCard, id, k) or { id = id, title = k.title or id, faction = k.faction, pack = "unknown" }
        end
    end
    for _, g in ipairs(ns.PlannedGuides or {}) do
        if not have[g.id] then
            local lv = g.levels or {}
            out[#out + 1] = { id = g.id, title = g.title, faction = g.faction, a = lv[1], b = lv[2], planned = true,
                version = g.version, blurb = g.area }
        end
    end
    -- v0.2.5 C1: the "Play next" card: the focused guide is finished and its pack joins another one (on top)
    local okN, nx = ns.Errors.Call("hub", function()
        local g = E.Focused()
        return g and g:Finished() and E.NextOf(g) or nil
    end)
    nx = okN and type(nx) == "table" and nx or nil
    if nx then
        local found
        for _, c in ipairs(out) do if c.id == nx.pack then found = c end end
        if not found then
            found = { id = nx.pack, title = nx.title, pack = nx.state }
            out[#out + 1] = found
        end
        found.playNext, found.planned, found.active = true, nil, false
    end
    -- v0.3 B1: the "Start at my level" card (Engine\StartAt.lua): a better spot for this level ahead of where you are
    local SA = ns.StartAt
    local okSa, sa = true, nil
    if SA then okSa, sa = ns.Errors.Call("startat", SA.CardSpot) end
    if okSa and type(sa) == "table" and sa.key ~= nil then
        local h = P.Header(sa.pack) or {}
        out[#out + 1] = { id = "startat:" .. sa.key, startAt = true, title = L().STARTAT_CARD, faction = h.faction, guide = sa.guide,
            line = ns.U.Fill(L().STARTAT_CARD_LINE, { level = sa.level, zone = sa.zone, guide = sa.guide }),
            blurb = L().STARTAT_BLURB }
    end
    table.sort(out, function(x, y)
        if (x.playNext or false) ~= (y.playNext or false) then return x.playNext == true end
        if (x.startAt or false) ~= (y.startAt or false) then return x.startAt == true end
        if (x.planned or false) ~= (y.planned or false) then return not x.planned end
        if (x.fits or false) ~= (y.fits or false) then return x.fits == true end
        return tostring(x.title) < tostring(y.title)
    end)
    return out
end

local function Side(c)
    if c.faction == "Alliance" then return "alliance" elseif c.faction == "Horde" then return "horde" end
    return "both"
end

-- The filter and search on one card.
local function Shown(c)
    local f = HG.filter
    if f == "soon" and not c.planned then return false end
    if (f == "alliance" or f == "horde") and Side(c) ~= f and Side(c) ~= "both" then return false end
    local q = HG.query
    if q ~= "" then
        local hay = (tostring(c.title) .. " " .. tostring(c.blurb or "") .. " " .. tostring(c.guide or "")):lower()
        if not hay:find(q, 1, true) then return false end
    end
    return true
end

-- Switching: asks first when the open guide is past its first step.
function HG.Switch(id)
    -- the open guide's own route (beta.3 fix: not always the pack's first one)
    local g = E.Focused()
    local pack, routeId = tostring(g and g.key or ""):match("^([^/]+)/(.+)$")
    local i = pack and HG.Progress(pack, routeId)
    local function Go()
        E.OpenGuide(id)
        HG.Layout()
    end
    if i and i > 1 then
        ns.Popups.Confirm({ kind = "switch", text = ns.U.Fill(L().DIALOG_SWITCH, { guide = E.GuideTitle(id) }),
            accept = Go })
    else
        Go()
    end
end

-- "Play next" (v0.2.5 C1; a click only, tos T34)
function HG.PlayNext()
    local g, why = E.Chain()
    if not g and why == "queued" then ns.Print(L().PLAY_NEXT_COMBAT) end
    HG.Layout()
end

-- "Start here" on the "Start at my level" card (v0.3 B1; a click only: asks first when the open guide has progress)
function HG.StartHere()
    if ns.StartAt then ns.Errors.Call("startat", ns.StartAt.Click, false, "card") end
    HG.Layout()
end

-- "Turn on" on a turned-off pack addon (v0.2.5; a click only, tos T27): enable for this character and load it.
function HG.TurnOn(folder)
    local PL = ns.PackLoader
    if not PL then return end
    local r = PL.Enable(folder)
    if r == "reload" then ns.Print(ns.U.Fill(L().PACKS_RELOAD, { title = PL.Title(folder) })) end
    HG.Layout()
end

-- ------------------------------------------------------------------ cards
local function MakeCard(parent)
    local c = CreateFrame("Frame", nil, parent)
    c:SetHeight(Th.Size("card"))
    c.bg = K.Fill(c, "BACKGROUND", "cardBg")
    c.bg:SetAllPoints()
    c.edges = {}
    for i, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local t = K.Fill(c, "BORDER", "cardBorder")
        if i <= 2 then
            t:SetPoint(side .. "LEFT", c, side .. "LEFT", 0, 0)
            t:SetPoint(side .. "RIGHT", c, side .. "RIGHT", 0, 0)
            t:SetHeight(K.Hair(1))
        else
            t:SetPoint("TOP" .. side, c, "TOP" .. side, 0, 0)
            t:SetPoint("BOTTOM" .. side, c, "BOTTOM" .. side, 0, 0)
            t:SetWidth(K.Hair(1))
        end
        c.edges[i] = t
    end
    local es = Th.Size("cardEmblem")
    -- full-colour shield (our own art, emblems.tga): no tint
    c.emblem = K.Glyph(c, "emblem.neutral", es)
    c.emblem:SetPoint("LEFT", c, "LEFT", 8, 0)
    c.title = K.Text(c, "step", "text")
    c.title:SetPoint("TOPLEFT", c, "TOPLEFT", 8 + es + 10, -9)
    c.tag = K.Text(c, "small", "tagBoth")
    c.tag:SetPoint("LEFT", c.title, "RIGHT", 8, 0)
    c.line = K.Text(c, "goal", "text.dim")
    c.line:SetPoint("TOPLEFT", c.title, "BOTTOMLEFT", 0, -3)
    c.blurb = K.Text(c, "goal", "text.dim")
    c.blurb:SetPoint("TOPLEFT", c.line, "BOTTOMLEFT", 0, -2)
    c.button = K.Button(c, "", function(self)
        if self.show then ns.UI.Show()
        elseif self.startAt then HG.StartHere()
        elseif self.chain then HG.PlayNext()
        elseif self.id then HG.Switch(self.id)
        elseif self.folder then HG.TurnOn(self.folder) end
    end, { feature = "hub" })
    c.button:SetPoint("RIGHT", c, "RIGHT", -10, 0)
    -- basics batch P11 / P12 / Q1: the active card's "..." menu (skipped steps, start over, old progress, show)
    c.more = K.Button(c, "...", function(self) HG.CardMenu(self) end, { feature = "hub" })
    c.more:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -8, 6)
    c.more:Hide()
    c.state = K.Text(c, "goal", "accent", "RIGHT")
    c.state:SetPoint("RIGHT", c, "RIGHT", -12, 0)
    c.title:SetPoint("RIGHT", c, "RIGHT", -110, 0)
    c.line:SetPoint("RIGHT", c, "RIGHT", -12, 0)
    c.blurb:SetPoint("RIGHT", c, "RIGHT", -200, 0)
    return c
end

-- P11: how many steps of the open guide are skipped (the Skipped page's rows).
function HG.SkippedCount()
    local g = E.Focused()
    if not (g and E.SkippedList) then return 0 end
    return #E.SkippedList(g:Top())
end

-- The active card's "..." menu: Skipped (n) (the Skipped page), Start over (asks first), Bring back my old progress
-- (only while a restart backup is saved), Show the guide (only while the window is hidden).
function HG.CardItems()
    local items = {}
    local n = HG.SkippedCount()
    items[#items + 1] = { text = ns.U.Fill(L().CARD_SKIPPED, { n = n }), disabled = n == 0, fn = function()
        if ns.HubSkipped then ns.HubSkipped.Open() end
    end }
    if E.AskRestart then items[#items + 1] = { text = L().CARD_RESTART, fn = function() E.AskRestart() end } end
    if E.RestartBackup and E.RestartBackup() then
        items[#items + 1] = { text = L().RESTART_BACKUP, fn = function() E.RestoreBackup() end }
    end
    if ns.UI and not ns.UI.IsShown() then
        items[#items + 1] = { text = L().CARD_SHOW, fn = function() ns.UI.Show() end }
    end
    return items
end
function HG.CardMenu(btn)
    if ns.Menu.IsOpen() then ns.Menu.Close() else ns.Menu.Open(btn, HG.CardItems(), { right = true }) end
end

-- Where the button and the state text sit, under the title's row (the whole name fits): left of the "..." button when it shows, else at the card's right.
local function PlaceRight(card)
    local more = card.more:IsShown()
    card.button:ClearAllPoints()
    card.state:ClearAllPoints()
    if more then
        card.button:SetPoint("RIGHT", card.more, "LEFT", -6, 0)
        card.state:SetPoint("RIGHT", card.more, "LEFT", -8, 0)
    else
        card.button:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -8, 6)
        card.state:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -12, 10)
    end
end
HG.PlaceRight = PlaceRight

local function Fill(card, c)
    card.data = c
    card.button.folder, card.button.chain, card.button.startAt, card.button.show = nil, nil, nil, nil
    card.more:Hide()
    local side = Side(c)
    Th.Glyph(card.emblem, c.planned and "emblem.soon" or ("emblem." .. (side == "both" and "neutral" or side)))
    card.title:SetText(c.title or c.id)
    card.tag:SetText(L()["FACTION_" .. side:upper()] or "")
    K.Color(card.tag, side == "alliance" and "tagAlliance" or side == "horde" and "tagHorde" or "tagBoth")
    card.title:SetPoint("RIGHT", card, "RIGHT", -(18 + (card.tag:GetStringWidth() or 0)), 0)
    local lv = c.a and c.b
    if c.planned then
        card.line:SetText(lv and ns.U.Fill(L().GUIDES_LEVELS_SOON, { a = c.a, b = c.b }) or L().GUIDES_NOT_WRITTEN)
        card.button:Hide()
        card.button.id = nil
        card.state:SetText(ns.U.Fill(L().GUIDES_COMING, { v = c.version or "?" }))
        K.Color(card.state, "text.dim")
        card.state:Show()
        card:SetAlpha(0.6)
    elseif c.pack and c.pack ~= "ready" then
        -- a pack whose addon isn't usable now: one neutral line; "Turn on" only for a turned-off folder (a click)
        card.line:SetText(lv and ns.U.Fill(L().GUIDES_LEVELS_SOON, { a = c.a, b = c.b }) or "")
        card.state:Hide()
        if c.pack == "disabled" then
            card.button.id = nil
            card.button.folder = c.folder
            card.button:SetLabel(L().PACKS_TURN_ON)
            card.button:SetPrimary(false)
            card.button:Show()
        else
            card.button:Hide()
            card.button.id = nil
            card.state:SetText(L()["PACKS_STATE_" .. c.pack:upper()] or L().PACKS_STATE_UNKNOWN)
            K.Color(card.state, "text.dim")
            card.state:Show()
        end
        card:SetAlpha(0.75)
    else
        local done = (c.at and c.steps > 0) and math.floor((c.at - 1) * 100 / c.steps + 0.5) or nil
        local where = done and ns.U.Fill(L().GUIDES_DONE, { n = done }) or L().GUIDES_NOT_STARTED
        -- (another guide's row count has the steps of every class in it, so only the open guide shows a count)
        local levels = c.mine and ns.U.Fill(L().GUIDES_LEVELS, { a = c.a or "?", b = c.b or "?", n = c.steps })
            or ns.U.Fill(L().GUIDES_LEVELS_SOON, { a = c.a or "?", b = c.b or "?" })
        card.line:SetText(levels .. " - " .. where)
        card:SetAlpha(1)
        if c.active then
            card.button:Hide()
            card.button.id = nil
            card.state:SetText(L().GUIDES_ACTIVE)
            K.Color(card.state, "accent")
            card.state:Show()
            -- basics batch: the "..." menu; Q1 "Show the guide" while the window is hidden; P11 "Skipped (n)"
            card.more:Show()
            if ns.UI and ns.UI.frame and not ns.UI.IsShown() then
                card.state:Hide()
                card.button.show = true
                card.button:SetLabel(L().CARD_SHOW)
                card.button:SetPrimary(true)
                card.button:Show()
            end
            local n = HG.SkippedCount()
            if n > 0 then card.line:SetText(card.line:GetText() .. " · " .. ns.U.Fill(L().CARD_SKIPPED, { n = n })) end
        else
            card.state:Hide()
            card.button.id = c.id
            card.button:SetLabel(L().GUIDES_SWITCH)
            card.button:SetPrimary(c.fits)
            card.button:Show()
        end
    end
    -- v0.2.5 C1: the "Play next" card (the focused guide is finished): one button, a click opens it at the join step
    if c.playNext and (c.pack == nil or c.pack == "loaded" or c.pack == "ready") then
        card.state:Hide()
        card.button.id, card.button.folder, card.button.chain, card.button.show = nil, nil, true, nil
        card.button:SetLabel(L().PLAY_NEXT)
        card.button:SetPrimary(true)
        card.button:Show()
        card:SetAlpha(1)
    end
    -- v0.3 B1: the "Start at my level" card: its own line and blurb, one primary button
    if c.startAt then
        card.line:SetText(c.line or "")
        card.state:Hide()
        card.tag:SetText(c.guide or "")
        card.title:SetPoint("RIGHT", card, "RIGHT", -(18 + (card.tag:GetStringWidth() or 0)), 0)
        card.button.id, card.button.folder, card.button.chain, card.button.startAt = nil, nil, nil, true
        card.button.show = nil
        card.more:Hide()
        card.button:SetLabel(L().STARTAT_BUTTON)
        card.button:SetPrimary(true)
        card.button:Show()
        card:SetAlpha(1)
    end
    PlaceRight(card)
    card.blurb:SetText(c.playNext and L().PLAY_NEXT_BLURB or c.blurb or "")
    for _, t in ipairs(card.edges) do
        t:SetColorTexture(Th.Color(c.active and "cardEdge" or "cardBorder"))
    end
end

-- A card that couldn't be filled the normal way: its title and one button that still works (open / turn on).
local function FillPlain(card, c)
    card.data = c
    card.title:SetText(tostring(c.title or c.id or "?"))
    card.tag:SetText("")
    card.line:SetText("")
    card.blurb:SetText("")
    card.state:Hide()
    card:SetAlpha(1)
    card.more:Hide()
    PlaceRight(card)
    card.button.id, card.button.folder, card.button.chain, card.button.startAt, card.button.show = nil, nil, nil, nil, nil
    if c.startAt then card.button.startAt = true
    elseif c.playNext then card.button.chain = true
    elseif c.pack == "disabled" then card.button.folder = c.folder
    elseif not c.planned and (c.pack == nil or c.pack == "ready" or c.pack == "loaded") then card.button.id = c.id end
    local any = card.button.id or card.button.folder or card.button.chain or card.button.startAt
    card.button:SetLabel(card.button.folder and L().PACKS_TURN_ON or L().GUIDES_SWITCH)
    card.button:SetShown(any and true or false)
end

-- The list even when HG.List itself fails: every installed and known route pack by its title.
function HG.SafeList()
    local ok, list = ns.Errors.Call("hub", HG.List)
    if ok and type(list) == "table" then return list end
    local out, have = {}, {}
    for _, id in ipairs(P.List()) do
        local h = P.Header(id)
        if type(h) == "table" and h.kind == "route" then
            have[id] = true
            out[#out + 1] = { id = id, title = type(h.title) == "string" and h.title or id, faction = h.faction, fits = true }
        end
    end
    for id, k in pairs(KnownList()) do
        if not have[id] and type(k) == "table" and (k.kind == nil or k.kind == "route") then
            local st, folder = "unknown", nil
            if ns.PackLoader then pcall(function() st, folder = ns.PackLoader.PackState(id) end) end
            out[#out + 1] = { id = id, title = k.title or id, faction = k.faction, pack = st, folder = folder }
        end
    end
    table.sort(out, function(x, y) return tostring(x.title) < tostring(y.title) end)
    return out
end

-- The window opened on the Guides page by a player's pick ("Click to choose a guide", "Choose a guide", /aog):
-- every guide shows, so an old search or filter can't leave the page looking empty.
function HG.OnOpen()
    HG.query, HG.filter = "", "all"
    if HG.search and HG.search.Get and HG.search.Get() ~= "" then HG.search:SetText("") end
end

-- Puts the shown cards under the controls; the page's height follows (scroll range).
function HG.Layout()
    local page = HG.page
    if not page then return 0 end
    local list = HG.SafeList()
    local counts = { all = 0, alliance = 0, horde = 0, soon = 0 }
    local installed, planned = 0, 0
    for _, c in ipairs(list) do
        local s = Side(c)
        if c.startAt then
            s = nil   -- (the "Start at my level" card isn't a guide of its own: not counted)
        else
            counts.all = counts.all + 1
            if c.planned then counts.soon = counts.soon + 1 planned = planned + 1 else installed = installed + 1 end
        end
        if s == "alliance" or s == "both" then counts.alliance = counts.alliance + 1 end
        if s == "horde" or s == "both" then counts.horde = counts.horde + 1 end
    end
    -- v0.2.5: nothing planned any more (every route ships) = no "Coming soon" chip and no "coming" count
    HG.soonShown = planned > 0
    if not HG.soonShown and HG.filter == "soon" then HG.filter = "all" end
    for key, chip in pairs(HG.chips) do
        chip:SetLabel(ns.U.Fill(L()["GUIDES_" .. key:upper()], { n = counts[key] }))
        chip:SetOn(HG.filter == key)
        if key == "soon" then chip:SetShown(HG.soonShown) end
    end
    local y, n = HG.top, 0
    local gap = 6
    for _, c in ipairs(list) do
        if Shown(c) then
            n = n + 1
            local card = HG.cards[n]
            if not card then
                card = MakeCard(page)
                HG.cards[n] = card
            end
            if not ns.Errors.Call("hub", Fill, card, c) then FillPlain(card, c) end
            card:ClearAllPoints()
            card:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -y)
            card:SetPoint("TOPRIGHT", page, "TOPRIGHT", -4, -y)
            card:Show()
            y = y + Th.Size("card") + gap
        end
    end
    for i = n + 1, #HG.cards do HG.cards[i]:Hide() end
    -- nothing at all to list (no guide pack addon and no index): say where the guides come from, not "no match"
    local noneText = L().GUIDES_NONE_MATCH
    if counts.all == 0 and ns.PackLoader then
        local folder = ns.PackLoader.FolderForFaction(E.ctx and E.ctx.faction)
        noneText = ns.U.Fill(L().PACKS_NONE, { title = folder and ns.PackLoader.Title(folder) or ns.TITLE or "" })
        noneText = noneText:gsub("^%l", string.upper)
    end
    HG.none:SetText(noneText)
    HG.none:SetShown(n == 0)
    HG.none:ClearAllPoints()
    HG.none:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -y)
    if n == 0 then y = y + math.max(Th.LineHeight("step"), HG.none:GetStringHeight() or 0) + 6 end
    HG.count:ClearAllPoints()
    HG.count:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -(y + 4))
    HG.count:SetText(ns.Locale.Plural(installed, "GUIDES_COUNT")
        .. (planned > 0 and ns.U.Fill(L().GUIDES_COUNT_COMING, { m = planned }) or "") .. L().GUIDES_COUNT_NEW)
    HG.shown = n
    local h = y + 4 + math.max(Th.LineHeight("goal"), HG.count:GetStringHeight() or 0) + 6
    if ns.Hub.current == "guides" then ns.Hub.SetHeight("guides", h) end
    return h
end

local FILTERS = { "all", "alliance", "horde", "soon" }

function HG.Build(parent, width)
    -- (HG.page is set last: the search box's first text change must not lay out a half-built page)
    HG.page, HG.cards, HG.chips = nil, {}, {}
    HG.search = K.SearchBox(parent, L().GUIDES_SEARCH, function(text)
        HG.query = strtrim(text):lower()
        if HG.page == parent then HG.Layout() end
    end, "hub")
    HG.search:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    HG.search:SetText(HG.query)
    HG.sort = K.Text(parent, "goal", "text.dim", "RIGHT")
    HG.sort:SetPoint("RIGHT", parent, "TOPRIGHT", -4, -(HG.search:GetHeight() / 2))
    HG.sort:SetText(L().GUIDES_SORT)
    local y = HG.search:GetHeight() + 8
    local x = 0
    for _, key in ipairs(FILTERS) do
        local chip = K.Chip(parent, "", function()
            HG.filter = key
            HG.Layout()
        end, "hub")
        chip:SetLabel(ns.U.Fill(L()["GUIDES_" .. key:upper()], { n = 99 }))
        chip:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
        x = x + chip:GetWidth() + 6
        HG.chips[key] = chip
    end
    HG.top = y + Th.LineHeight("step") + 6 + 10
    HG.none = K.Text(parent, "step", "text.dim")
    HG.none:SetText(L().GUIDES_NONE_MATCH)
    HG.none:SetWordWrap(true)
    HG.none:SetWidth(width - 4)
    HG.count = K.Text(parent, "goal", "text.dim")
    HG.count:SetWordWrap(true)
    HG.count:SetWidth(width - 4)
    HG.width = width
    HG.page = parent
    return HG.Layout()
end

ns.Hub.AddPage("guides", { title = "HUB_GUIDES", icon = "badge.goto", order = 5,
    build = function(parent, width) return HG.Build(parent, width) end,
    refresh = function() HG.Layout() end,
    onOpen = function() HG.OnOpen() end })

ns.Slash.Add("guides", function()
    if not ns.Hub.Open("guides") then ns.Print(ns.U.Fill(L().GUIDE_LIST, { list = (E.GuideList()) })) end
end, "HELP_GUIDES", { main = true })

local function RelayoutIfOpen()
    if ns.Hub.IsShown() and ns.Hub.current == "guides" and HG.page then HG.Layout() end
end
-- the open guide changed somewhere else (title menu, /aog guide): the Active card follows
ns.Bus.On("StepChanged", HG, RelayoutIfOpen, "hub", 90)
-- v0.2.9: a guide pack addon loaded (or failed) while the Guides page is open: the cards follow at once
ns.Bus.On("PacksChanged", HG, RelayoutIfOpen, "hub", 90)
-- the "Start at my level" card follows the quest log and the level (Engine\StartAt.lua CacheKey; messy-play fix:
-- an abandoned quest dropped the card while the page still showed it). Order 90: after StartAt's own listeners.
ns.Bus.On("QuestsChanged", HG, RelayoutIfOpen, "hub", 90)
ns.Bus.On("QuestTurnedIn", HG, RelayoutIfOpen, "hub", 90)
ns.Bus.On("LevelChanged", HG, RelayoutIfOpen, "hub", 90)
-- (basics batch Q1: the active card's "Show the guide" follows the window being shown / hidden)
ns.Bus.On("WindowToggled", HG, RelayoutIfOpen, "hub", 90)

-- Self-test: every installed route pack has a card on the list, at most one is Active, planned ones aren't
-- installed, and a shown page has its cards laid out.
ns.SelfChecks[#ns.SelfChecks + 1] = { label = "guides", fn = function(h)
    h.Count()
    local list = HG.SafeList()
    local active, installed, listed = 0, 0, 0
    for _, c in ipairs(list) do
        if c.active then active = active + 1 end
        if not c.startAt then listed = listed + 1 end
        if not c.planned and not c.pack and not c.startAt then installed = installed + 1 end   -- (c.pack: an unloaded pack addon's pack; c.startAt: the level card)
        if c.planned and P.Header(c.id) then h.Problem("guides: " .. c.id .. " is installed and planned") end
    end
    local packs = 0
    for _, id in ipairs(P.List()) do
        local hd = P.Header(id)
        if hd and hd.kind == "route" then packs = packs + 1 end
    end
    if installed ~= packs then h.Problem(("guides: %d cards for %d guides"):format(installed, packs)) end
    if active > 1 then h.Problem("guides: " .. active .. " cards say Active") end
    if HG.page and ns.Hub.current == "guides" and ns.Hub.IsShown() then
        local want = 0
        for _, c in ipairs(list) do if Shown(c) then want = want + 1 end end
        if HG.shown ~= want then h.Problem(("guides: %d cards shown, %d expected"):format(HG.shown or 0, want)) end
    end
    h.Info(("guides: %d installed, %d planned"):format(installed, #list - installed))
    -- v0.3.1-beta.3: the guides the Guides page lists (installed, known pack addons, planned); 0 = the page is empty
    h.Count()
    h.Info(("guides listed: %d"):format(listed))
    if listed == 0 then h.Problem("guides listed: 0 (the Guides page shows no guide)") end
    -- the main window opened without a page lands on Guides (Hub.Open: never a page used last)
    h.Count()
    if ns.Hub.FIRST ~= "guides" or not ns.Hub.pages.guides then h.Problem("guides: the main window doesn't open on Guides") end
    -- 2026-12-06 ("can't see any guides when I click on 'Click to choose a guide'"): the main window can be opened
    -- (not switched off), the open Guides page shows a card when there is a guide and nothing hides them all,
    -- and the page isn't left half built
    h.Count()
    if not ns.Hub.Available() and not ns.safeMode then h.Problem("guides: the main window is switched off (" .. tostring(select(2, ns.Feature.Get("hub"))) .. ")") end
    -- (2026-12-06, after beta.7) the ways into the Guides page: the guide window ("ui": its title menu button, the
    -- menu's rows, the dialogs) must not be switched off by errors (Core\Errors.lua NEVER_OFF), and player clicks run
    -- through Errors.Click; the full run also clicks the title menu button itself (SelfTest StepFull2)
    -- (beta.8: the guide and the arrow too, every E.NEVER_OFF part) none of them may be switched off by errors
    for feat in pairs(ns.Errors.NEVER_OFF or {}) do
        local st, why = ns.Feature.Get(feat)
        if st == "errors" then h.Problem("guides: " .. feat .. " switched itself off (" .. tostring(why) .. ")") end
    end
    if type(ns.Errors.Click) ~= "function" then h.Problem("guides: player clicks have no safe runner (Errors.Click)") end
    -- (the guide window's "Click to choose a guide" chip and the title menu's "Choose a guide" run under "hub" since
    -- 2026-12-06, so errors elsewhere in the guide window can't switch them off; the check above covers them)
    if HG.page and ns.Hub.current == "guides" and ns.Hub.IsShown() and listed > 0 and HG.query == "" and HG.filter == "all"
        and (HG.shown or 0) == 0 then
        h.Problem("guides: the Guides page is open with " .. listed .. " guides and shows none")
    end
    local gp = ns.Hub.pages.guides
    if gp and gp.child and gp.broken then h.Problem("guides: the Guides page didn't build") end
end }
