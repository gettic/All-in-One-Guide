-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The welcome page (0.3.12): one page beside the guide window, shown by itself once per account, at the first login.
-- It says which guide is ready and offers the automation switches and a few good game settings. Nothing is turned
-- on before the player ticks it; a tick shows what is on now and works at once, like on the Settings pages. Again
-- later: Settings > General, or /aog welcome.
-- It counts as seen when the player closes it (Start, the X, Esc). A fight puts it away until the fight is over.
--   ns.Welcome.Open(), .Close(), .IsShown(), .Check(), .frame, .rows[id] (the tick rows)
local _, ns = ...
local Th, K, Co = ns.Theme, ns.UIKit, ns.Compat
local W = { rows = {}, WIDTH = 340, PAD = 16 }
ns.Welcome = W

local function L() return ns.L end

-- our own switches (Engine\AutoQuest.lua; their settings: DB\Settings.lua)
W.AUTO = {
    { key = "autoAccept", tip = "WELCOME_ACCEPT_TIP" },
    { key = "autoTurnin", tip = "WELCOME_TURNIN_TIP" },
}
-- the game's settings: cvars = { name, value when ticked, value when unticked (nil = left alone) }. A tick is set when
-- every cvar has at least the ticked value; "default" = the game's own default. A setting this game doesn't have
-- gets no row.
W.GAME = {
    { id = "loot", label = "WELCOME_LOOT", tip = "WELCOME_LOOT_TIP", cvars = { { "autoLootDefault", 1, 0 } } },
    { id = "bars", label = "WELCOME_BARS", tip = "WELCOME_BARS_TIP",
        cvars = { { "nameplateShowEnemies", 1 }, { "nameplateShowAll", 1, 0 } } },
    { id = "tot", label = "WELCOME_TOT", tip = "WELCOME_TOT_TIP", cvars = { { "showTargetOfTarget", 1, 0 } } },
    { id = "camera", label = "WELCOME_CAMERA", tip = "WELCOME_CAMERA_TIP",
        cvars = { { "cameraDistanceMaxZoomFactor", 2.6, "default" } } },
}

function W.Has(g)
    for _, c in ipairs(g.cvars) do if Co.CVar(c[1]) == nil then return false end end
    return true
end

function W.IsOn(g)
    for _, c in ipairs(g.cvars) do
        local v = tonumber(Co.CVar(c[1]))
        if not v or v < c[2] - 0.001 then return false end
    end
    return true
end

function W.SetGame(g, on)
    ns.CombatQueue.Run("welcome." .. g.id, function()
        for _, c in ipairs(g.cvars) do
            local v = c[2]
            if not on then v = c[3] end
            if v == "default" then v = Co.CVarDefault(c[1]) end
            if v ~= nil then Co.SetCVar(c[1], v) end
        end
        W.Refresh()
    end)
end

-- Every tick shows what is on now.
function W.Refresh()
    for _, r in pairs(W.rows) do r.ctl:Set(r.get()) end
end

-- ------------------------------------------------------------------ building
local function Text(p, text, font, color, indent, gap)
    local fs = K.Text(p, font, color)
    fs:SetWordWrap(true)
    fs:SetWidth(W.WIDTH - 2 * W.PAD - indent)
    fs:SetPoint("TOPLEFT", p, "TOPLEFT", W.PAD + indent, -p.y)
    fs:SetText(text)
    p.y = p.y + math.max(Th.LineHeight(font) * math.max(1, fs:GetNumLines() or 1), fs:GetStringHeight() or 0) + gap
    return fs
end

local function Line(p)
    p.y = p.y + 4
    local l = K.Fill(p, "ARTWORK", "divider")
    l:SetHeight(K.Hair(1))
    l:SetPoint("TOPLEFT", p, "TOPLEFT", W.PAD, -p.y)
    l:SetPoint("TOPRIGHT", p, "TOPRIGHT", -W.PAD, -p.y)
    p.y = p.y + 12
end

local function Row(p, id, label, tip, get, set)
    local c = K.Choice(p, label, function(self)
        set(not self.on)
        W.Refresh()
    end, false, "ui")
    c:SetPoint("TOPLEFT", p, "TOPLEFT", W.PAD - 2, -p.y)
    c:SetWidth(W.WIDTH - 2 * W.PAD)
    p.y = p.y + c:GetHeight() + 1
    Text(p, tip, "goal", "text.dim", Th.Size("box") + 6, 7)
    W.rows[id] = { ctl = c, get = get }
end

local function BuildFrame()
    -- named only for Blizzard's Esc list (UISpecialFrames)
    local f = CreateFrame("Frame", "AllinOneGuideWelcome", Co.UIParent())
    W.frame = f
    f:Hide()
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetWidth(W.WIDTH)
    K.Panel(f)
    f.titleBar = K.TitleBar(f, { drag = true, close = function() W.Close() end })
    f.titleBar.title:SetText(ns.TITLE)
    K.CloseOnEsc("AllinOneGuideWelcome")
    -- (hidden with the whole screen, in a cutscene for example, it is still "shown": the player didn't close it)
    f:SetScript("OnHide", function(self)
        if not self:IsShown() and not W.away then W.Seen() end
    end)
end

-- The guide's short title in its colour, or nil without a guide.
local function GuideName()
    local g = ns.Engine.Focused()
    local packId = g and g.key:match("^([^/]+)/")
    local h = packId and ns.Packs.Header(packId)
    return h and Th.Wrap("quest", ns.UI.ShortTitle(h.title)) or nil
end

local function Build()
    if not W.frame then BuildFrame() end
    local f = W.frame
    -- the texts and rows sit in a page of their own: a new one on each open (another guide or text size)
    if f.page then f.page:Hide() end
    local p = CreateFrame("Frame", nil, f)
    f.page, W.rows = p, {}
    p:SetAllPoints(f)
    p.y = Th.Size("title") + 12
    local name = GuideName()
    W.name = name
    Text(p, L().WELCOME_HEAD, "header", "zone", 0, 4)
    p.ready = Text(p, name and ns.U.Fill(L().WELCOME_READY, { guide = name }) or L().WELCOME_NONE, "step", "text", 0, 14)
    Line(p)
    Text(p, L().WELCOME_AUTO, "step", "zone", 0, 8)
    for _, a in ipairs(W.AUTO) do
        local d, tip = ns.Settings.byKey[a.key], L()[a.tip]
        -- (opened again with "Quests outside your guide too" on: then it isn't only your guide's)
        if a.key == "autoAccept" and ns.Settings.Get("autoAllQuests") then tip = L()[ns.Settings.byKey.autoAllQuests.label] end
        Row(p, a.key, L()[d.label], tip, function() return ns.Settings.Shown(a.key) end,
            function(on) ns.Settings.Set(a.key, on) end)
    end
    local head
    for _, s in ipairs(W.GAME) do
        if W.Has(s) then
            if not head then
                head = true
                Line(p)
                Text(p, L().WELCOME_GAME, "step", "zone", 0, 8)
            end
            Row(p, s.id, L()[s.label], L()[s.tip], function() return W.IsOn(s) end, function(on) W.SetGame(s, on) end)
        end
    end
    p.y = p.y + 6
    p.start = K.Button(p, W.WasSeen() and L().WELCOME_DONE or L().WELCOME_START, function() W.Close() end, { primary = true })
    p.start:SetPoint("TOPRIGHT", p, "TOPRIGHT", -W.PAD, -p.y)
    p.later = K.Text(p, "goal", "text.dim")
    p.later:SetPoint("LEFT", p, "TOPLEFT", W.PAD, -(p.y + p.start:GetHeight() / 2))
    p.later:SetPoint("RIGHT", p.start, "LEFT", -8, 0)
    p.later:SetText(L().WELCOME_LATER)
    f:SetHeight(p.y + p.start:GetHeight() + W.PAD)
    W.Refresh()
end

-- Beside the guide window, on the side with room, tops level; the middle of the screen without it. On a small
-- screen, or with big text, the page shrinks to fit.
local function Place()
    local f, p, gw = W.frame, Co.UIParent(), ns.UI.frame
    local s = math.min(1, (p:GetHeight() - 40) / f:GetHeight())
    f:SetScale(s)
    f:ClearAllPoints()
    local left = gw and gw:IsShown() and gw:GetLeft()
    if not left then
        f:SetPoint("CENTER", p, "CENTER", 0, 20)
    elseif left * gw:GetEffectiveScale() / p:GetEffectiveScale() >= W.WIDTH * s + 20 then
        f:SetPoint("TOPRIGHT", gw, "TOPLEFT", -16, 0)
    else
        f:SetPoint("TOPLEFT", gw, "TOPRIGHT", 16, 0)
    end
end

-- ------------------------------------------------------------------ seen, open, close
local function Save()
    if ns.safeMode or not ns.DB.account or ns.DB.readOnly.account then return nil end
    return (ns.DB.Module("welcome", "account", 1))
end

-- (a save that can't be written counts as seen: else the page would come back at every login)
function W.WasSeen()
    local m = Save()
    return m == nil or m.seen == true
end

function W.Seen()
    local m = Save()
    if m then m.seen = true end
end

function W.Open()
    if ns.safeMode then return false end
    if Co.InCombat() then
        W.away = true   -- opens when the fight is over
        return false
    end
    W.away = nil
    Build()
    W.frame:Show()
    Place()
    return true
end

function W.Close() if W.frame then W.frame:Hide() end end
function W.IsShown() return W.frame ~= nil and W.frame:IsShown() end

-- The first login: opens it once, when nothing is in the way (a fight, an instance, a question on the screen).
function W.Check()
    if W.IsShown() or W.WasSeen() or ns.Test.quietFirstRun or not ns.Settings.Get("useOnChar") then return false end
    if Co.InCombat() or Co.InInstance() then return false end   -- (looked at again: CombatEnded, the next zone)
    if ns.Popups.Current() then
        Co.After(2, function() ns.Errors.Call("ui", W.Check) end)
        return false
    end
    return W.Open()
end

ns.Bus.On("Login", W, function()
    -- (a moment later, so the first guide is open: Engine.Restore)
    ns.Events.On("PLAYER_ENTERING_WORLD", W, function()
        Co.After(3, function() ns.Errors.Call("ui", W.Check) end)
    end, "ui")
end, "ui", 95)
ns.Bus.On("CombatStarted", W, function()
    if not W.IsShown() then return end
    W.away = true
    W.frame:Hide()
end, "ui", 95)
ns.Bus.On("CombatEnded", W, function()
    if W.away then W.Open() else W.Check() end
end, "ui", 95)
-- (the guide opened or changed while the page is up: it names the right one)
ns.Bus.On("StepChanged", W, function() if W.IsShown() and GuideName() ~= W.name then W.Open() end end, "ui", 95)
ns.Bus.On("LookChanged", W, function() if W.IsShown() then W.Open() end end, "ui", 95)
ns.Bus.On("SettingsChanged", W, function(_, key) if W.IsShown() and W.rows[key] then W.Refresh() end end, "ui", 95)

ns.Slash.Add("welcome", function() W.Open() end, "HELP_WELCOME")
