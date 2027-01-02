-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The guide window = the one window (2026-11-26, mock-up 4f). From the top:
-- title bar (logo, zone, menu / lock / small / close; rounded, soft shadow), the step block (3D view top-left, the
-- step text with its coloured verb, "for <quest>" and the place line right of it, the goal lines under it at full
-- width, the goal to do now tinted), the optional boxes under it (UI\OptionalBox.lua), the info chips (route,
-- level / XP, time left) and the row with back / progress bar ("step i / n · p %") / next. Since 2026-12-06 no next
-- steps are drawn (the bottom arrows move between steps); a notice takes the line(s) under the step block. The item /
-- target buttons sit in a row above the window's top-left (UI\StepButton.lua,
-- UI\TargetButton.lua). Every step stays shown in combat.
-- Anchored by its bottom-left: the step area fits the current step (a tall step grows the window UP, a short one
-- shrinks it; the bottom stays); never past the screen top; in combat it only grows as far as the step's smallest
-- form + a notice need (the secure buttons above it move only out of combat) and a too tall step is cut to what fits.
-- Small mode keeps the same width: title bar, the current step, its goals and the compact optional boxes that fit
-- (a notice takes the last line).
-- States: none / finished / error / safe. Clamped to the screen; the position is saved per character only after the
-- player moves it. Opacity changes the panel alpha only (text stays at full alpha and gets a shadow under 0.5).
-- Esc never closes it (it isn't a UI panel).
--   ns.UI.Show(), Hide(), Toggle(), Refresh(), ResetPos(), IsShown(); ns.UI.frame and its parts
local _, ns = ...
local Th, K, Co = ns.Theme, ns.UIKit, ns.Compat
local UI = { rows = {}, built = false, refreshes = 0 }
ns.UI = UI

-- the default spot: bottom right, above the action bars (anchored by the bottom: the window grows up)
local DEFAULT_POINT = { "BOTTOMRIGHT", "BOTTOMRIGHT", -90, 240 }
local CHIP_MAX = 10

local function LH() return Th.LineHeight("step") end
local function LG() return Th.LineHeight("goal") end
local function Pad() return Th.Size("pad") end
local function TitleH() return Th.Size("title") end
local function L() return ns.L end

-- ------------------------------------------------------------------ sizes
function UI.Small() return ns.Settings.Get("small") end
-- The window width (v0.2 M3: the grip changes it; the step area's height never changes with it).
-- UI.liveWidth / UI.liveLines: the size while a grip is being dragged (nil otherwise; saved on release).
function UI.Width() return UI.liveWidth or ns.Settings.Get("width") end
-- The old next steps' room in step-font lines (setting "lines"). 2026-12-06: no next steps are drawn and the setting
-- is off the Settings page; kept only so old saves and the old size maths still read it.
-- Capped at UI.LinesFit() (a save from a bigger screen or a UI scale change could make the window taller than the
-- screen). The saved value is kept as it is, so a bigger screen / smaller scale gets it back. While a grip drags,
-- its own limit (UI.LinesMax) applies.
local fitting = false
function UI.Lines()
    local n = UI.liveLines or ns.Settings.Get("lines")
    if fitting or UI.liveLines then return n end
    return math.min(n, UI.LinesFit())
end
-- The most next-step lines with which the whole window (and the button row above it) fits the screen's height.
function UI.LinesFit()
    local d = ns.Settings.byKey.lines
    local f, p = UI.frame, Co.UIParent()
    if not (f and p and f.GetEffectiveScale and p.GetEffectiveScale) then return d.max end
    local fs, ps, ph = f:GetEffectiveScale(), p:GetEffectiveScale(), p:GetHeight()
    if not (fs and ps and ph) or fs <= 0 or ps <= 0 or ph <= 0 then return d.max end
    local avail = ph * ps / fs - UI.TopRoom() - Th.Size("shadow")   -- the screen's height in the window's units
    fitting = true
    local ok, base = pcall(function() return UI.Height(false) - UI.Grow() - UI.Lines() * LH() end)
    fitting = false
    if not ok or type(base) ~= "number" then return d.max end
    return math.max(d.min, math.min(d.max, math.floor((avail - base) / LH())))
end
-- The room above the window's top kept for the item / target buttons (their frame sticks out 8 more).
function UI.ButtonRow()
    if not ns.Feature.IsOn("stepbutton") then return 0 end
    local SB = ns.StepButton
    return (SB and SB.SIZE or 36) + Th.Size("buttonRowGap") + 8
end
-- The room kept free above the window: the button row, at least the soft shadow.
function UI.TopRoom() return math.max(UI.ButtonRow(), Th.Size("shadow")) end
-- The step block's room without growing: the 3D view's square (or a text line and two sub lines) plus
-- size.blockGoals goal lines. A taller current step grows the window up by the difference.
function UI.BlockBase()
    local MV = ns.ModelView
    -- (the 3D view's height: a 3:4 portrait since 2026-11-28, so the block is 16 taller than the old 80 square)
    local slot = 0
    if MV and MV.InsideSize then
        local w, h = MV.InsideSize()
        slot = h or w or 0
    end
    local pad = Th.Size("blockPad")
    return pad + math.max(slot > 0 and slot + pad or 0, LH() + 2 * LG()) + Th.Size("blockGoals") * LG()
end
-- The NEXT section's top gap (the divider sits in it).
function UI.NextChrome() return Th.Size("sectionGap") * 2 end
function UI.ChipH() return Th.LineHeight("small") + 4 end
-- The step area before it fits the step: full mode = the step block's room; small mode = its fixed lines.
-- (2026-12-06: no next steps under the block any more; the area then fits the current step, UI.Grow)
function UI.AreaHeight(small)
    if small then return Th.Size("smallLines") * LH() end
    return UI.BlockBase()
end
-- What the area changes by to fit the current step (set by Refresh): more for a tall step, less (negative) for a short
-- one, so there is no empty gap under it.
function UI.Grow() return UI.grow or 0 end
-- The least the area may change by: it keeps a step line, its pads and the notice lines.
function UI.MinGrow(small, reserve)
    local pad = Th.Size("blockPad")
    return math.ceil(2 * pad + LH() + (reserve or 0) - UI.AreaHeight(small))
end
-- The step area as shown: its fixed lines plus the grow.
function UI.ShownAreaHeight(small) return UI.AreaHeight(small) + UI.Grow() end
-- Under the step area (full mode): the chips row and the back / bar / next row.
function UI.BottomH() return 4 + UI.ChipH() + 2 + Th.Size("navH") + 5 end
function UI.Height(small)
    if small then return TitleH() + UI.ShownAreaHeight(true) + Pad() end
    return TitleH() + UI.ShownAreaHeight(false) + UI.BottomH()
end
-- Where the 3D view's square sits (window units from the top-left), and its size this step (nil = none).
function UI.SlotSpot() return Pad(), TitleH() + Th.Size("blockPad") end

-- ------------------------------------------------------------------ position (saved only when moved)
local function CanSave() return not ns.safeMode and not ns.DB.readOnly.char end

-- UI.sessionPos: the spot this session when it can't be written (read-only save, safe mode).
-- The one window's spot lives in modules.window.pos (bottom-left anchored); the old point / rel / x / y of the
-- two-window versions stay untouched in the save (an older version still finds its own spot). Before the one-time
-- move (UI.Migrate, flag oneWin) the old spot is used as it is.
local function Valid(m)
    return type(m) == "table" and type(m.point) == "string" and type(m.x) == "number" and type(m.y) == "number"
end
local function WinModule()
    local mods = ns.DB.char and type(ns.DB.char.modules) == "table" and ns.DB.char.modules
    local m = mods and mods.window
    return type(m) == "table" and m or nil
end
local function SavedPos()
    if UI.sessionPos then return UI.sessionPos end
    local m = WinModule()
    if not m then return nil end
    if Valid(m.pos) then return m.pos end
    if m.oneWin then return nil end
    return Valid(m) and m or nil
end
UI.SavedPos = SavedPos

-- The window on its spot (saved or default), anchored to the screen.
function UI.ApplyPos()
    local f, parent = UI.frame, Co.UIParent()
    f:ClearAllPoints()
    local m = SavedPos()
    if m then
        f:SetPoint(m.point, parent, m.rel or m.point, m.x, m.y)
    else
        f:SetPoint(DEFAULT_POINT[1], parent, DEFAULT_POINT[2], DEFAULT_POINT[3], DEFAULT_POINT[4])
    end
    if UI.FitShadow then UI.FitShadow() end
end
UI.ApplyGuidePos = UI.ApplyPos

local function StorePos(point, rel, x, y)
    UI.sessionPos = nil
    local p = { point = point, rel = rel or point, x = math.floor(x + 0.5), y = math.floor(y + 0.5) }
    if CanSave() then
        local m = ns.DB.Module("window", "char", 1)
        m.pos = p
        m.oneWin = 1
    else
        UI.sessionPos = p
    end
end

-- Re-anchors the window by its bottom-left where it stands now (so a taller step grows it up) and saves that.
local function AnchorBottom(save)
    local f = UI.frame
    local l, b = f:GetLeft(), f:GetBottom()
    if not (l and b) then return false end
    f:ClearAllPoints()
    f:SetPoint("BOTTOMLEFT", Co.UIParent(), "BOTTOMLEFT", l, b)
    if save then StorePos("BOTTOMLEFT", "BOTTOMLEFT", l, b) end
    return true
end

-- Saves the spot (when the save may be written) and always tells the others the window moved (the item / target
-- buttons follow it, also with a read-only save or in safe mode).
function UI.SavePos()
    AnchorBottom(true)
    UI.FitShadow()
    ns.Bus.Fire("WindowMoved")
end

-- beta.13: the window may sit flush at a screen edge; the soft shadow's pieces that would hang past that edge are
-- hidden (nothing of them would show there anyway), the others shown. Cheap (8 textures); on every place / layout.
function UI.FitShadow()
    local f, p = UI.frame, Co.UIParent()
    local rp = f and f.round
    local sh = rp and rp.shadow
    if not (sh and sh.pieces and p and p.GetEffectiveScale) then return end
    local ps = p:GetEffectiveScale()
    local pw, ph = p:GetWidth(), p:GetHeight()
    if not (ps and ps > 0 and pw and ph) then return end
    local hidden = 0
    for _, tex in pairs(sh.pieces) do
        local l, b, r, t = tex:GetLeft(), tex:GetBottom(), tex:GetRight(), tex:GetTop()
        local on = sh.shown ~= false
        if on and l and b and r and t then
            local k = tex:GetEffectiveScale() / ps
            on = l * k >= -0.5 and b * k >= -0.5 and r * k <= pw + 0.5 and t * k <= ph + 0.5
        end
        tex:SetShown(on)
        if not on then hidden = hidden + 1 end
    end
    UI.shadowHidden = hidden
end

function UI.ResetPos()
    -- it moves the window the secure item button docks to: after combat (beta.3 fix), like scale
    if Co.InCombat() and ns.CombatQueue then
        ns.CombatQueue.Run("resetpos", UI.ResetPos)
        ns.Settings.TellWaits()
        return false
    end
    UI.sessionPos = nil
    local m = WinModule()
    if m and CanSave() then
        m.pos = nil
        -- (the default spot from now on, not the old two-window spot)
        if Valid(m) then m.oneWin = 1 end
    end
    if UI.frame then
        UI.ApplyPos()
        ns.Bus.Fire("WindowMoved")
    end
end

-- One-time move from the two windows (NOW window + guide window) to the one window, per character (flag
-- modules.window.oneWin; nothing old is deleted or changed). The old spot's top-left and bottom are worked out
-- from the saved spots and the old heights; a window in the lower half of the screen keeps its bottom, one in the
-- upper half its top. A save without an old spot gets nothing written. Read-only save / safe mode: a session spot.
function UI.Migrate()
    local char = ns.DB.char
    local mods = char and type(char.modules) == "table" and char.modules
    if not mods then return false end
    local w = type(mods.window) == "table" and mods.window or nil
    if w and (w.oneWin or Valid(w.pos)) then return false end
    local guide = Valid(w) and w or nil
    local nw = type(mods.nowwin) == "table" and mods.nowwin or nil
    local pair = nw and Valid(nw.pair) and nw.pair or nil
    local raw = type(char.settings) == "table" and char.settings or {}
    local nowOn = rawget(raw, "nowWindow") ~= false
    local attached = rawget(raw, "nowAttached") ~= false
    if not nowOn or not attached then pair = nil end
    if not guide and not pair then return false end
    local f, p = UI.frame, Co.UIParent()
    local lh = LH()
    local lines = tonumber(rawget(raw, "lines")) or 10
    local oldGuideH = 22 + lh * 3 + lines * lh + 4 + Th.LineHeight("sectionHead") + 22 + 8
    if not nowOn then oldGuideH = oldGuideH + 4 + Th.LineHeight("sectionHead") + 4 end
    local oldNowH = 22 + 4 + math.max(3 * lh, 88) + 4
    local h = f:GetHeight()
    local function Probe(pt, height)
        f:SetHeight(height)
        f:ClearAllPoints()
        f:SetPoint(pt.point, p, pt.rel or pt.point, pt.x, pt.y)
        return f:GetLeft(), f:GetTop()
    end
    local left, top, bottom
    if pair then
        -- attached: the guide window hung under the NOW window (its own saved spot wasn't used)
        local pl, pt = Probe(pair, oldNowH)
        if pl and pt then left, top, bottom = pl, pt, pt - oldNowH - 4 - oldGuideH end
    elseif guide then
        local gl, gt = Probe(guide, oldGuideH)
        if gl and gt then left, top, bottom = gl, gt, gt - oldGuideH end
    end
    f:SetHeight(h)
    if not (left and top and bottom) then
        UI.ApplyPos()
        return false
    end
    local ps, fs = p:GetEffectiveScale(), f:GetEffectiveScale()
    local screenH = (p:GetHeight() or 768) * ((ps and fs and fs > 0) and ps / fs or 1)
    if (top + bottom) / 2 >= screenH / 2 then bottom = top - h end   -- upper half: the top stays
    StorePos("BOTTOMLEFT", "BOTTOMLEFT", left, bottom)
    UI.ApplyPos()
    ns.Overlay.KeepOnScreen(f)
    UI.FitShadow()
    return true
end
-- ------------------------------------------------------------------ building
-- the shared title bar (UIKit, look review #5; rounded here) + the window's own buttons on soft squares
local function TitleBar(f)
    local tb = K.TitleBar(f, {
        drag = true, round = true,
        canDrag = function() return not ns.Settings.Get("locked") end,
        altDrag = true,   -- (Q7: Alt+drag still moves the locked window, as the arrow)
        dragStop = function() ns.Overlay.KeepOnScreen(UI.frame) UI.SavePos() end,   -- (beta.13: room for the button row)
        close = function() UI.Hide() end,
        -- (Q6: "Key: X" under the tips of buttons that have a key)
        closeTip = function() return UI.KeyTip(L().TIP_CLOSE, "ALLINONEGUIDE_TOGGLE") end,
    })
    tb:SetScript("OnMouseUp", function(self, button)
        if button == "RightButton" then ns.Menu.Open(self, UI.MenuItems()) end
    end)
    local s = Th.Size("button")
    tb.lock = K.GlyphButton(tb, "btn.unlock", s, function()
        return ns.Settings.Get("locked") and L().TIP_UNLOCK or L().TIP_LOCK
    end, function()
        ns.Settings.Set("locked", not ns.Settings.Get("locked"))
    end)
    tb.lock:SetPoint("RIGHT", tb.close, "LEFT", -3, 0)
    tb.small = K.GlyphButton(tb, "btn.small", s, function()
        return UI.KeyTip(UI.Small() and L().TIP_EXPAND or L().TIP_SMALL, "ALLINONEGUIDE_SMALL")
    end, function()
        ns.Settings.Set("small", not UI.Small())
    end)
    tb.small:SetPoint("RIGHT", tb.lock, "LEFT", -3, 0)
    -- beta.11: left-click opens the guide menu (the main window) directly, right-click the drop-down
    -- (the drop-down on both clicks when the guide menu can't be used: safe mode, feature off)
    tb.menu = K.GlyphButton(tb, "btn.menu", s, function()
        if ns.Hub and ns.Hub.Available() then return L().TIP_MENU, { L().TIP_MENU_LEFT, L().TIP_MENU_RIGHT } end
        return L().TIP_MENU
    end, function(self, button) UI.MenuClick(self, button) end)
    tb.menu:SetPoint("RIGHT", tb.small, "LEFT", -3, 0)
    for _, b in ipairs({ tb.menu, tb.small, tb.lock, tb.close }) do K.SoftSquare(b) end
    tb.title:ClearAllPoints()
    tb.title:SetPoint("LEFT", tb.logo, "RIGHT", 5, 0)
    tb.title:SetPoint("RIGHT", tb.menu, "LEFT", -4, 0)
    if tb.title.SetWordWrap then tb.title:SetWordWrap(false) end
    K.Color(tb.title, "zone")
    -- beta.14: the step's distance at the title's right (UI.DrawTitle; the arrow's ticker keeps it fresh)
    tb.dist = K.Text(tb, "title", "titleCoords", "RIGHT")   -- (the coordinates' font; a fixed width, UI.DrawTitle)
    tb.dist:SetPoint("RIGHT", tb.menu, "LEFT", -6, 0)
    if tb.dist.SetWordWrap then tb.dist:SetWordWrap(false) end
    tb.dist:Hide()
    return tb
end

UI.NOTICE_GAP = 6
local function NoticeLine(f)
    local n = CreateFrame("Button", nil, f)
    n:SetHeight(LH())
    n.icon = n:CreateTexture(nil, "ARTWORK")
    n.icon:SetSize(Th.Size("badge"), Th.Size("badge"))
    n.icon:SetPoint("LEFT", n, "LEFT", 0, 0)
    n.text = K.Text(n, "goal", "notice")
    n.text:SetPoint("LEFT", n.icon, "RIGHT", 5, 0)
    n.btn = CreateFrame("Button", nil, n)
    n.btn:SetHeight(LH() - 2)
    n.btn:SetPoint("RIGHT", n, "RIGHT", 0, 0)
    K.Fill(n.btn, "BACKGROUND", "barTrack"):SetAllPoints()
    n.btn.text = K.Text(n.btn, "small", "accentText", "CENTER")
    n.btn.text:SetPoint("CENTER")
    n.btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    n.btn:SetScript("OnClick", function(_, button)
        local cur = UI.notice
        if not cur then return end
        if button == "RightButton" then ns.Menu.Open(n, ns.Notice.MenuItems(cur))
        elseif cur.button and cur.button.fn then ns.Errors.Click("ui", cur.button.fn) end
    end)
    n.btn:SetScript("OnEnter", function() local h = n:GetScript("OnEnter") if h then h(n) end end)
    n.btn:SetScript("OnLeave", K.HideTooltip)
    -- a second button, for a notice whose buttons have a line of their own
    n.btn2 = CreateFrame("Button", nil, n)
    n.btn2:SetHeight(LH() - 2)
    n.btn2:SetPoint("LEFT", n.btn, "RIGHT", UI.NOTICE_GAP, 0)
    K.Fill(n.btn2, "BACKGROUND", "barTrack"):SetAllPoints()
    n.btn2.text = K.Text(n.btn2, "small", "accentText", "CENTER")
    n.btn2.text:SetPoint("CENTER")
    n.btn2:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    n.btn2:SetScript("OnClick", function(_, button)
        local cur = UI.notice
        if not cur then return end
        if button == "RightButton" then ns.Menu.Open(n, ns.Notice.MenuItems(cur))
        elseif cur.button2 and cur.button2.fn then ns.Errors.Click("ui", cur.button2.fn) end
    end)
    n.btn2:SetScript("OnEnter", n.btn:GetScript("OnEnter"))
    n.btn2:SetScript("OnLeave", K.HideTooltip)
    n.btn2:Hide()
    n.text:SetPoint("RIGHT", n.btn, "LEFT", -UI.NOTICE_GAP, 0)   -- (a fixed gap: long names never touch the button)
    n:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    n:SetScript("OnClick", function(self, button)
        if button == "RightButton" and UI.notice then ns.Menu.Open(self, ns.Notice.MenuItems(UI.notice)) end
    end)
    -- hover: the full text, then "Why am I seeing this?" (which part sent it and how to turn it off)
    n:SetScript("OnEnter", function(self)
        if UI.notice then K.Tooltip(self, UI.notice.text, ns.Notice.Why(UI.notice)) end
    end)
    n:SetScript("OnLeave", K.HideTooltip)
    return n
end

-- The info chips: route, level / XP, time left (rounded, white 5.5 %, small grey text); hover = more.
UI.CHIPS = { "range", "level", "time" }
UI.FADE = { 1, 0.82, 0.64 }   -- the next steps' alpha by place (mock-up 4h)
local function Chips(f)
    local row = CreateFrame("Frame", nil, f)
    row:SetHeight(UI.ChipH())
    row.list = {}
    for _, key in ipairs(UI.CHIPS) do
        local c = CreateFrame("Button", nil, row)
        c.key = key
        c:SetHeight(UI.ChipH())
        c.bg = K.Slice(c, "round", Th.Size("cornerChip"), "chipBg", { sub = 1 })
        if not c.bg then
            c.flat = K.Fill(c, "BACKGROUND", "chipBg")
            c.flat:SetAllPoints()
        end
        c.text = K.Text(c, "small", "chipText", "CENTER")
        c.text:SetPoint("LEFT", c, "LEFT", 4, 0)
        c.text:SetPoint("RIGHT", c, "RIGHT", -4, 0)
        c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        c:SetScript("OnClick", function(self) ns.Errors.Click("hub", UI.ChipClick, self) end)
        c:SetScript("OnEnter", function(self) if self.tip then K.Tooltip(self, self.tip, self.tipLines) end end)
        c:SetScript("OnLeave", K.HideTooltip)
        row.list[#row.list + 1] = c
        row[key] = c
    end
    return row
end

-- (2026-12-06, the empty guide list) the Guides page, else (safe mode: no main window) the list in chat
function UI.OpenGuides()
    if ns.Hub and ns.Hub.Available() and ns.Hub.Open("guides") then return true end
    ns.Print(ns.U.Fill(L().GUIDE_LIST, { list = (ns.Engine.GuideList()) }))
end

-- Q6 (basics batch): a button's tip with "Key: X" after it when the player bound a key to `binding`.
function UI.KeyTip(text, binding)
    local key = binding and Co.BindingKey and Co.BindingKey(binding)
    if type(key) == "string" and key ~= "" then
        return tostring(text) .. "\n" .. ns.U.Fill(L().TIP_KEY, { key = key })
    end
    return text
end

-- Q6 / Q10: the Next button's tip. A done step you went back to: "Next: back to step N" (the step you came from);
-- a quest step that isn't done: Next skips it (Undo shows); else the plain "Next step".
function UI.NextTip()
    local m = UI.model
    if not (m and m.state == "guide" and m.cur) then return L().TIP_NEXT end
    local top, cur = m.top, m.cur
    local back = UI.LookBack(top, cur)
    if back then return ns.U.Fill(L().TIP_NEXT_BACKTO, { n = back }) end
    if cur.quest and not UI.ShownDone(top, cur) and not ns.StepTypes.Get(cur.type).manualDone then
        return L().TIP_NEXT .. "\n" .. L().TIP_NEXT_SKIPQ
    end
    return L().TIP_NEXT
end

-- Q10: the current step is a done step the player went back to (pinned): the step number Next goes back to (the
-- first not-done applicable step after it), else nil.
function UI.LookBack(top, cur)
    if not (top and cur and top.pinned and UI.ShownDone(top, cur)) then return nil end
    local nx = UI.Upcoming(top, cur, 1)[1]
    if not nx then return nil end
    local numbers = UI.Numbers(top)
    return numbers[nx.index]
end

function UI.ChipClick(c)
    if c.key ~= "range" then return end
    UI.OpenGuides()
end

-- The back / progress bar / next row. The bar: a rounded track with a rim, the fill, "step i / n · p %" on it;
-- click = the list of done steps (go back to one).
local function Footer(f)
    local ft = CreateFrame("Frame", nil, f)
    ft:SetHeight(Th.Size("navH"))
    local s = Th.Size("navButton")
    ft.prev = K.GlyphButton(ft, "btn.prev", s, function() return UI.KeyTip(L().TIP_BACK, "ALLINONEGUIDE_BACK") end,
        function() ns.Engine.Back() end)
    ft.prev:SetPoint("LEFT", ft, "LEFT", 0, 0)
    ft.next = K.GlyphButton(ft, "btn.next", s, function() return UI.KeyTip(UI.NextTip(), "ALLINONEGUIDE_NEXT") end,
        function() ns.Engine.Next() end)
    ft.next:SetPoint("RIGHT", ft, "RIGHT", 0, 0)
    local bar = CreateFrame("Button", nil, ft)
    bar:SetHeight(Th.Size("barH"))
    bar:SetPoint("LEFT", ft.prev, "RIGHT", 4, 0)
    bar:SetPoint("RIGHT", ft.next, "LEFT", -4, 0)
    ft.bar = bar
    local c = Th.Size("cornerBar")
    ft.track = CreateFrame("Frame", nil, bar)
    ft.track:SetPoint("TOPLEFT", bar, "TOPLEFT", 1, -1)
    ft.track:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -1, 1)
    ft.rim = K.Slice(bar, "round", c, "barRim", { sub = 0 })
    ft.trackSlice = K.Slice(bar, "round", c - 1, "barTrack", { sub = 1, rel = ft.track })
    if not ft.rim then
        local t = K.Fill(bar, "BACKGROUND", "barTrack")
        t:SetAllPoints(ft.track)
    end
    -- the fill: a frame as wide as the progress, the rounded slice on it (flat colour), or a gradient without art
    ft.fillFrame = CreateFrame("Frame", nil, bar)
    ft.fillFrame:SetPoint("TOPLEFT", ft.track, "TOPLEFT", 0, 0)
    ft.fillFrame:SetPoint("BOTTOMLEFT", ft.track, "BOTTOMLEFT", 0, 0)
    ft.fillFrame:SetWidth(1)
    ft.fillSlice = K.Slice(bar, "round", c - 1, "barFill", { sub = 2, rel = ft.fillFrame })
    ft.fill = ft.fillFrame
    if not ft.fillSlice then
        local t = bar:CreateTexture(nil, "ARTWORK", nil, 2)
        t:SetAllPoints(ft.fillFrame)
        K.Gradient(t, "VERTICAL", "barTo", "barFrom")
    end
    ft.text = K.Text(bar, Th.Has("font.bar") and "bar" or "small", "barText", "CENTER")
    ft.text:SetPoint("CENTER", bar, "CENTER", 0, 0)
    ft.pct = ft.text
    bar:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    bar:SetScript("OnClick", function(self)
        if ns.Menu.IsOpen() and ns.Menu.anchor == self then ns.Menu.Close() return end
        local items = UI.ChipItems()
        if #items > 0 then ns.Menu.Open(self, items) end
    end)
    bar:SetScript("OnEnter", function(self) K.Tooltip(self, L().TIP_BAR) end)
    bar:SetScript("OnLeave", K.HideTooltip)
    return ft
end

-- Sets the progress (0..1): the fill is at least its two corners wide (a thinner one hides).
function UI.SetProgress(frac)
    local ft = UI.footer
    local w = (ft.track:GetWidth() or 0)
    local c = Th.Size("cornerBar") - 1
    local fw = w * frac
    local shown = frac > 0 and w > 0
    if ft.fillSlice then
        if fw < 2 * c + 1 then fw = 2 * c + 1 end
        K.SliceShown(ft.fillSlice, shown)
    end
    ft.fillFrame:SetWidth(math.max(1, math.min(w, fw)))
    ft.fillFrame:SetShown(shown)
    UI.progress = frac
end

-- ------------------------------------------------------------------ width grip (v0.2 M3)
-- Drag the window's right edge: only the width changes (the step area keeps its height). The window
-- is pinned by its top-left corner while dragging, so the left edge stays put; saved on release.
local GRIP_W = 6
function UI.SetWidthLive(w)
    local d = ns.Settings.byKey.width
    w = math.floor(ns.U.Clamp(w, d.min, d.max) + 0.5)
    UI.frame:SetWidth(w)
    return w
end

-- ------------------------------------------------------------------ height + corner grips (beta.4)
-- Drag the bottom edge: the step area gets taller or shorter in whole step lines (the current step stays
-- at the top, more or fewer coming steps under it). The bottom-right corner does width and height in one
-- drag. Full mode only (small mode has its fixed lines). Same rules as the width grip: hidden while
-- locked, never starts in combat, pinned by the top-left, OnUpdate only while dragging, saved on release.
local CORNER = 10

-- The most lines that fit: the setting's max, and the window's bottom stays on the screen (its top stays).
function UI.LinesMax()
    local d = ns.Settings.byKey.lines
    local top = UI.frame and UI.frame:GetTop()
    if not top then return d.max end
    local lh = LH()
    local base = UI.Height(false) - UI.Lines() * lh
    return math.max(d.min, math.min(d.max, math.floor((top - base - Th.Size("shadow")) / lh)))
end

-- Only while a grip is dragged (UI.liveLines is cleared on release): lays out again when the line count
-- changes, never on a mere mouse move.
function UI.SetLinesLive(n)
    local d = ns.Settings.byKey.lines
    n = math.floor(ns.U.Clamp(n, d.min, UI.LinesMax()) + 0.5)
    if n ~= UI.Lines() then
        UI.liveLines = n
        UI.Layout()
        UI.Refresh()
    end
    return n
end

local function GripUpdate(self)
    -- (combat started mid-drag: the window holds still; the release still saves)
    if not self.startX or Co.InCombat() then return end
    local x = Co.Cursor(UI.frame)
    if not x then return end
    local kind = self.kind or "width"
    -- (2026-12-06: only the width; the height follows the current step)
    if kind ~= "height" then
        UI.liveWidth = nil
        self.width = UI.SetWidthLive(self.startW + (x - self.startX))
        UI.liveWidth = self.width
    end
end

function UI.GripStart(self)
    local f = UI.frame
    if ns.Settings.Get("locked") or Co.InCombat() then return false end
    local kind = self.kind or "width"
    if kind ~= "width" and UI.Small() then return false end
    local left, top = f:GetLeft(), f:GetTop()
    local x, y = Co.Cursor(f)
    if not (left and top and x and y) then return false end
    -- pinned by the top-left while dragging (the release anchors it by the bottom again and saves)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", Co.UIParent(), "BOTTOMLEFT", left, top)
    self.startX, self.startY = x, y
    self.startW, self.width = f:GetWidth(), f:GetWidth()
    self.startLines, self.lines = UI.Lines(), UI.Lines()
    self:SetScript("OnUpdate", GripUpdate)
    return true
end

function UI.GripStop(self)
    if not self.startX then return end
    self:SetScript("OnUpdate", nil)
    self.startX = nil
    UI.SavePos()
    local kind = self.kind or "width"
    -- the width first (its layout still uses the dragged lines), then the lines
    UI.liveWidth = nil
    if kind ~= "height" then ns.Settings.Set("width", math.floor((self.width or UI.Width()) + 0.5)) end
    UI.liveLines = nil
end

local GRIP_TIP = { width = "TIP_GRIP", height = "TIP_GRIP_HEIGHT", corner = "TIP_GRIP" }

-- kind "width" (right edge), "height" (bottom edge) or "corner" (bottom-right). The look comes from the
-- theme: an accent line on the edge (the corner: the theme's resize glyph), shown on hover and while dragged.
local function Grip(f, kind)
    local g = CreateFrame("Button", nil, f)
    g.kind = kind
    -- above the step rows (the corner above both edges)
    g:SetFrameLevel((f:GetFrameLevel() or 0) + (kind == "corner" and 21 or 20))
    if kind == "width" then
        g:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -TitleH())
        g:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
        g:SetWidth(GRIP_W)
        g.line = K.Fill(g, "OVERLAY", "accent")
        g.line:SetWidth(2)
        g.line:SetPoint("TOPRIGHT", g, "TOPRIGHT", -1, 0)
        g.line:SetPoint("BOTTOMRIGHT", g, "BOTTOMRIGHT", -1, 0)
    elseif kind == "height" then
        g:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
        g:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
        g:SetHeight(GRIP_W)
        g.line = K.Fill(g, "OVERLAY", "accent")
        g.line:SetHeight(2)
        g.line:SetPoint("BOTTOMLEFT", g, "BOTTOMLEFT", 0, 1)
        g.line:SetPoint("BOTTOMRIGHT", g, "BOTTOMRIGHT", 0, 1)
    else
        g:SetSize(CORNER, CORNER)
        g:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
        g.line = K.Glyph(g, "btn.resize", CORNER, "accent", "OVERLAY")
        g.line:SetPoint("BOTTOMRIGHT", g, "BOTTOMRIGHT", 0, 0)
        g.icon = g.line
    end
    g.line:Hide()
    g:SetScript("OnEnter", function(self)
        if ns.Settings.Get("locked") then return end
        self.line:Show()
        K.Tooltip(self, L()[GRIP_TIP[self.kind]])
    end)
    g:SetScript("OnLeave", function(self)
        if not self.startX then self.line:Hide() end
        K.HideTooltip()
    end)
    g:SetScript("OnMouseDown", function(self, button)
        if button == "LeftButton" then ns.Errors.Click("ui", UI.GripStart, self) end
    end)
    g:SetScript("OnMouseUp", function(self)
        ns.Errors.Click("ui", UI.GripStop, self)
        self.line:Hide()
    end)
    -- hidden mid-drag (window closed, locked by a key): the drag ends and what was dragged is kept
    g:SetScript("OnHide", function(self)
        if self.startX then ns.Errors.Call("ui", UI.GripStop, self) end
        self.line:Hide()
    end)
    return g
end

function UI.Build()
    if UI.built then return end
    UI.built = true
    local f = CreateFrame("Frame", nil, Co.UIParent())
    UI.frame = f
    f:SetFrameStrata("MEDIUM")
    f:SetWidth(UI.Width())
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    -- Overlay.KeepOnScreen: anchored by the bottom-left. beta.13: no room kept on any side, the window's
    -- visible edge may touch every screen edge (the soft shadow just goes off screen; the item / target button row
    -- moves under the window when there is no room above it, StepButton.Spot). Only a window too tall for the row to
    -- fit under it keeps the row's room above its top.
    f.keepBottom = true
    f.keepRoom = function()
        local row, b = UI.ButtonRow(), f:GetBottom()
        if row > 0 and b and b < row then return { 0, 0, row, 0 } end
        return { 0, 0, 0, 0 }
    end
    UI.panel = K.RoundPanel(f)
    UI.title = TitleBar(f)
    UI.noticeLine = NoticeLine(f)
    UI.area = CreateFrame("Frame", nil, f)
    UI.area:SetPoint("LEFT", f, "LEFT", 1, 0)
    UI.area:SetPoint("RIGHT", f, "RIGHT", -1, 0)
    UI.nextLine = K.Text(UI.area, "goal", "upcoming")
    UI.nextLine:SetPoint("BOTTOMLEFT", UI.area, "BOTTOMLEFT", Pad(), 2)
    UI.nextLine:SetPoint("BOTTOMRIGHT", UI.area, "BOTTOMRIGHT", -Pad(), 2)
    -- the hairline between the step block and the next steps
    UI.divider = K.Fill(UI.area, "ARTWORK", "divider")
    UI.divider:SetHeight(K.Hair(1))
    UI.divider:Hide()
    -- P5 (basics batch): the dim "COMING UP" caption over the peek rows
    UI.peekHead = K.Text(UI.area, "small", "text.dim")
    UI.peekHead:Hide()
    UI.stateIcon = UI.area:CreateTexture(nil, "ARTWORK")
    UI.stateIcon:SetSize(32, 32)
    UI.stateIcon:SetPoint("TOP", UI.area, "TOP", 0, -LH())
    UI.stateText = K.Text(UI.area, "step", "text.dim", "CENTER")
    UI.stateText:SetWordWrap(true)
    UI.stateText:SetPoint("TOP", UI.stateIcon, "BOTTOM", 0, -6)
    UI.stateText:SetPoint("LEFT", UI.area, "LEFT", Pad() * 2, 0)
    UI.stateText:SetPoint("RIGHT", UI.area, "RIGHT", -Pad() * 2, 0)
    -- v0.2.5 end card / missing pack: a dim line under the state text, and one button under it
    UI.endLine = K.Text(UI.area, "goal", "text.dim", "CENTER")
    UI.endLine:SetWordWrap(true)
    UI.endLine:SetPoint("TOP", UI.stateText, "BOTTOM", 0, -6)
    UI.endLine:SetPoint("LEFT", UI.area, "LEFT", Pad() * 2, 0)
    UI.endLine:SetPoint("RIGHT", UI.area, "RIGHT", -Pad() * 2, 0)
    UI.endLine:Hide()
    UI.endButton = K.Button(UI.area, "", function(self) UI.EndClick(self.action) end, { feature = "ui" })
    -- (ui review #1) a 1 px edge so it reads as a button: color.endButtonEdge, the accent under the mouse
    local eb = UI.endButton
    eb.edges = {}
    for i, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local t = K.Fill(eb, "BORDER", "endButtonEdge")
        if i <= 2 then
            t:SetPoint(side .. "LEFT", eb, side .. "LEFT", 0, 0)
            t:SetPoint(side .. "RIGHT", eb, side .. "RIGHT", 0, 0)
            t:SetHeight(K.Hair(1))
        else
            t:SetPoint("TOP" .. side, eb, "TOP" .. side, 0, 0)
            t:SetPoint("BOTTOM" .. side, eb, "BOTTOM" .. side, 0, 0)
            t:SetWidth(K.Hair(1))
        end
        eb.edges[i] = t
    end
    local function EdgeColor(key) for _, t in ipairs(eb.edges) do t:SetColorTexture(Th.Color(key)) end end
    eb:HookScript("OnEnter", function() EdgeColor("accent") end)
    eb:HookScript("OnLeave", function() EdgeColor("endButtonEdge") end)
    eb:Hide()
    UI.chips = Chips(f)
    UI.footer = Footer(f)
    UI.grip = Grip(f, "width")
    UI.gripH = Grip(f, "height")
    UI.gripC = Grip(f, "corner")
    -- on its spot first; Layout sets the scale and size; then the one-time move from the two old windows
    UI.ApplyPos()
    UI.Layout()
    ns.Errors.Call("ui", UI.Migrate)
    UI.ApplyOpacity()
    f:Hide()
end

-- ------------------------------------------------------------------ layout (fixed heights)
function UI.Layout()
    local f, small = UI.frame, UI.Small()
    f:SetScale(ns.Overlay.WindowScale())
    f:SetHeight(UI.Height(small))
    f:SetWidth(UI.Width())
    local free = not ns.Settings.Get("locked")
    UI.grip:SetShown(free)
    -- (2026-12-06: the window fits the current step, so its height can't be dragged any more; the corner sets the width)
    UI.gripH:SetShown(false)
    UI.gripC:SetShown(free and not small)
    UI.noticeLine:SetHeight(LH() * (UI.noticeLines or 1))
    -- (small fonts: the notice icon never gets taller than its line)
    local bs = math.max(8, math.min(Th.Size("badge"), LH()))
    UI.noticeLine.icon:SetSize(bs, bs)
    UI.chips:SetShown(not small)
    UI.footer:SetShown(not small)
    UI.noticeLine:ClearAllPoints()
    UI.area:ClearAllPoints()
    UI.area:SetPoint("LEFT", f, "LEFT", 1, 0)
    UI.area:SetPoint("RIGHT", f, "RIGHT", -1, 0)
    UI.area:SetPoint("TOP", f, "TOP", 0, -TitleH())
    UI.area:SetHeight(UI.ShownAreaHeight(small))
    -- the notice takes the last line of the step area (small: the "Next:" line's place)
    UI.noticeLine:SetPoint("BOTTOMLEFT", UI.area, "BOTTOMLEFT", Pad(), small and 0 or 1)
    UI.noticeLine:SetPoint("BOTTOMRIGHT", UI.area, "BOTTOMRIGHT", -Pad(), small and 0 or 1)
    if not small then
        local below = TitleH() + UI.ShownAreaHeight(false) + 4
        UI.chips:ClearAllPoints()
        UI.chips:SetPoint("TOPLEFT", f, "TOPLEFT", Pad() - 2, -below)
        UI.chips:SetPoint("TOPRIGHT", f, "TOPRIGHT", -(Pad() - 2), -below)
        UI.chips:SetHeight(UI.ChipH())
        for _, c in ipairs(UI.chips.list) do c:SetHeight(UI.ChipH()) end
        UI.footer:ClearAllPoints()
        UI.footer:SetPoint("TOPLEFT", f, "TOPLEFT", 4, -(below + UI.ChipH() + 2))
        UI.footer:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -(below + UI.ChipH() + 2))
    end
    Th.Glyph(UI.title.small.icon, small and "btn.expand" or "btn.small")
    Th.Glyph(UI.title.lock.icon, ns.Settings.Get("locked") and "btn.lock" or "btn.unlock")
    -- beta.13: the clamp is the window's own edge on all four sides (warcraft.wiki.gg API_Frame_SetClampRectInsets;
    -- before, the shadow and the button row above it kept the window up to 52 px from the edges). Still clamped,
    -- so it can never be lost off screen; the button row flips under the window at the screen top (StepButton.Spot).
    if f.SetClampRectInsets then f:SetClampRectInsets(0, 0, 0, 0) end
    -- the 3D view in the step block follows the window's size
    if ns.ModelView and ns.ModelView.frame then ns.Errors.Call("model", ns.ModelView.Place) end
    -- the item / target buttons re-place themselves (height, width or scale may have moved the window's top-left)
    UI.FitShadow()
    ns.Bus.Fire("WindowLayout")
end

-- Panel alpha = the opacity setting (v0.2 fix: no combat fade any more, the window looks the same in
-- combat); texts get a shadow when the panel is very see-through.
function UI.ApplyOpacity()
    local a = ns.Overlay.Opacity(ns.Settings.Get("opacity"))
    K.SetPanelAlpha(a)
    local shadow = a < 0.5
    if shadow ~= UI.shadow then
        UI.shadow = shadow
        K.RefreshFonts(shadow)
    end
end

-- ------------------------------------------------------------------ data for the rows
-- Travel side goals ("on the way"): at most this many lines under a step, then one "+n more" line.
UI.SIDE_MAX = 3
-- objective kind (C_QuestLog.GetQuestObjectives `type`) -> the side line's icon
UI.SIDE_KIND = { monster = "kill", item = "loot", object = "use" }

-- The side lines of one background goal, appended to `out`: one per objective (its `obj` list or all) with
-- the game's objective text and live count, read only from the GameState quest snapshot (never the API
-- here, never on the position ticker); a bag count for an item goal; our step text when the snapshot has
-- no usable text. Nothing while the quest isn't in the log (it comes back when it is).
function UI.SideLines(top, b, out)
    local GS = ns.GameState
    local useKind = b.type == "useitem" and "use" or nil
    if b.item and not b.quest then
        local need = b.count or 1
        local have = GS.ItemCount(b.item)
        out[#out + 1] = { text = top:Text(b), have = math.min(have, need), need = need, done = have >= need,
            kind = useKind or "loot", side = b }
        return out
    end
    if not b.quest then
        out[#out + 1] = { text = top:Text(b), done = false, kind = useKind, side = b }
        return out
    end
    if not GS.InLog(b.quest) then return out end
    local qs = GS.Quest(b.quest)
    local idx = {}
    if qs and ns.Packs.Len(b.obj) > 0 then
        for _, i in ns.Packs.Each(b.obj) do if qs.need[i] then idx[#idx + 1] = i end end
    elseif qs then
        for i = 1, #qs.need do idx[#idx + 1] = i end
    end
    local n0 = #out
    for _, i in ipairs(idx) do
        local need, have = qs.need[i], qs.have[i] or 0
        local text = qs.text and qs.text[i]
        if type(text) ~= "string" or text == "" then text = top:Text(b) end
        if need and need > 0 then
            out[#out + 1] = { text = text, have = math.min(have, need), need = need, done = have >= need,
                kind = useKind or UI.SIDE_KIND[qs.kind and qs.kind[i] or ""], side = b }
        end
    end
    -- no objective data yet (just logged in, or unknown / secret values): one line with our own text
    if #out == n0 then out[#out + 1] = { text = top:Text(b), done = false, kind = useKind, side = b } end
    return out
end

local function Goals(top, step)
    local out = {}
    local GS = ns.GameState
    if step.type == "objective" then
        if step.item then
            local need = step.count or 1
            local have = GS.ItemCount(step.item)
            -- the item's own name ("Scavenged Goods"); "Items" only while the game doesn't know the name yet
            local iname = ns.Compat.ItemName(step.item) or (ns.ItemNames and ns.ItemNames[step.item])
            out[1] = { text = type(iname) == "string" and iname ~= "" and iname or L().GOAL_ITEMS, have = math.min(have, need), need = need, done = have >= need, kind = "loot" }
        else
            local qs = step.quest and GS.Quest(step.quest)
            if qs then
                local function Add(i)
                    local need = qs.need[i]
                    if not need then return end
                    local have = qs.have[i] or 0
                    out[#out + 1] = { text = qs.text and qs.text[i] or "", have = have, need = need, done = have >= need,
                        kind = UI.SIDE_KIND[qs.kind and qs.kind[i] or ""] }
                end
                if ns.Packs.Len(step.obj) > 0 then
                    for _, i in ns.Packs.Each(step.obj) do Add(i) end
                else
                    for i = 1, #qs.need do Add(i) end
                end
            end
        end
    end
    -- v0.2: a level / grind step shows the XP bar as a goal line ("450/1000 XP")
    if step.type == "grind" or step.type == "level" then
        local GS2 = ns.GameState
        if GS2.xp and GS2.xpMax and GS2.xpMax > 0 then
            out[#out + 1] = { text = ns.U.Fill(L().GOAL_XP, { level = (ns.Engine.ctx.level or 0) + 1 }),
                have = GS2.xp, need = GS2.xpMax, done = false }
        end
    end
    -- (2026-12-06: background goals, optional steps and the First Aid tips are no goal lines any more: each gets its
    -- own optional box under the step, UI\OptionalBox.lua)
    return out
end
UI.Goals = Goals   -- (P8: UI\DoneSound.lua counts the finished ones)

-- "in 2 levels" / "at 450/1000 XP" for a step waiting for a level (v0.2), or nil.
function UI.UnderLevelText(top, step)
    local levels, xp, max = top:UnderLevel(step)
    if not levels then return nil end
    if levels == 1 and xp and max and max > 0 then
        return ns.U.Fill(L().UNDER_XP, { have = xp, need = max })
    end
    return ns.Locale.Plural(levels, "UNDER_LEVEL")
end

local function Coord(step)
    if not (step.map and step.x and step.y) then return nil end
    return { text = ("%.1f, %.1f"):format(step.x * 100, step.y * 100), dist = UI.DistText(step) }
end

function UI.DistText(step)
    if not (step and step.map and step.x and step.y) then return nil end
    local d = ns.Geo.PlayerDistance(step.map, step.x, step.y)
    if not d then return nil end
    return ns.Locale.Distance(d)
end

local function Wrap(field, v, id)
    if field == "quest" and v then return Th.Wrap("quest", v) end
    -- an {item:<id>} token: its icon + item link (item pictures on), else the plain name
    if field == "item" and v and id and ns.ItemIcons and ns.ItemIcons.On() then return ns.ItemIcons.Link(id, v) end
    return v
end

-- "Done?" for display only: a travel step's Done() latches "reached" (it would finish a step the
-- player hasn't walked to yet), so the window only reads that latch.
local function ShownDone(top, s)
    if ns.StepTypes.Get(s.type).travel then return top.reached[s.id] == true end
    return top:Done(s)
end
UI.ShownDone = ShownDone

-- The upcoming steps after the current one (as many as could fit), in route order.
local function Upcoming(top, cur, max)
    local out = {}
    local n = top:Count()
    local j = top.pos
    while j <= n and #out < max do
        local s = top:Step(j)
        -- (v0.2: a future step waiting for a level shows too, with "in 2 levels"; optional steps sit
        -- with the background goals instead)
        local fits = s and (top:Applicable(s) or (s.minLevel and top:UnderLevel(s) ~= nil and top:Applicable(s, true)))
        if s and s ~= cur and s.index ~= cur.index and fits and not top:Skipped(s)
            and not ShownDone(top, s) and not s.whileUntil and not s.flags.optional then
            out[#out + 1] = s
        end
        j = j + 1
    end
    return out
end
UI.Upcoming = Upcoming

-- P5 (basics batch): the peek setting as a number (0, 1 or 3).
function UI.PeekSetting()
    local n = tonumber(ns.Settings.Get("peek")) or 0
    return math.max(0, math.min(3, math.floor(n)))
end

-- How many peek rows this refresh may show: none in the small window or when the setting is off; in a fight no
-- more than were already shown (the window never grows in combat: the secure item button docks to it).
function UI.PeekWanted(m)
    if UI.Small() or not (m and m.state == "guide") then return 0 end
    local n = math.min(UI.PeekSetting(), math.max(0, #(m.rows or {}) - 1))
    if Co.InCombat() then n = math.min(n, UI.peekShown or 0) end
    return n
end

-- The peek block's height for n rows: a gap with the hairline, the caption, n one-line rows.
function UI.PeekHeight(n)
    if not n or n <= 0 then return 0 end
    return UI.NextChrome() + Th.LineHeight("small") + 2 + n * LH()
end


-- What the window shows now: { state = "guide" | "none" | "finished" | "error" | "safe", ... }.
function UI.Model()
    if ns.safeMode then return { state = "safe" } end
    local g = ns.Engine.Focused()
    if not g then return UI.MissingModel() or { state = "none" } end
    local cur, top = ns.Engine.Current()
    if not cur then
        -- v0.2.5 end card: where the route goes on (E.NextOf), and the level reached
        local ok, nx = ns.Errors.Call("chain", ns.Engine.NextOf, g)
        local h = g.header or {}
        return { state = "finished", guide = g, next = ok and nx or nil, level = ns.Engine.ctx and ns.Engine.ctx.level,
            title = (ns.Locale.code == "daDK" and h.da) or h.title or g.key }
    end
    local m = { state = "guide", guide = g, top = top, cur = cur }
    local route = top.route
    local sec = ns.Packs.Section(route, cur.index or top.pos)
    local secTitle = sec and ((ns.Locale.code == "daDK" and sec.da) or sec.title)
    -- the guide's name (pack header), not the route's mode name ("Normal")
    local h = route.header or g.header or {}
    m.title = (ns.Locale.code == "daDK" and h.da) or h.title or route.title or route.id
    m.section = secTitle or m.title
    -- numbers count only the steps for this character (rows for other classes / races don't count)
    m.pos = cur.index or top.pos
    -- (a training trip has a small route of its own: the guide's own step and count stay on screen meanwhile)
    local numbers, count = UI.Numbers(g)
    m.index, m.count = numbers[top == g and m.pos or g.pos or 1] or 1, count
    -- the distance shows once: on the coordinate line (the arrow keeps it fresh); only a step
    -- without a coordinate line could carry it on the right, and that one has no spot anyway
    local coord = Coord(cur)
    local text, kind = UI.Verb(cur, top:Text(cur, Wrap))
    text = UI.TagQuestName(cur, text)   -- P7: "[11] Wanted: Hogger"
    m.zone = (cur.map and Co.MapName(cur.map)) or m.section
    local goals = Goals(top, cur)
    local focus
    for i, gl in ipairs(goals) do
        if not gl.done and not gl.more then focus = i break end
    end
    -- beta.9 item pictures: the icon before the item's first mention, item icons on goal lines
    -- beta.11: also items the step only names (route item names) and the note line under the step; beta.12: the
    -- names are hover links, and the line's first item is a tile at its left (textItem / noteItem), never inline
    local II = ns.ItemIcons
    local note = UI.NoteText(cur)
    local textItem, noteItem
    if II and II.On() then
        text = II.Decorate(cur, text, top)
        textItem = II.FirstIn(text)
        if note then
            note = II.Decorate(cur, note, top, "note")
            noteItem = II.FirstIn(note)
        end
        for _, gl in ipairs(goals) do gl.item = II.GoalItem(cur, gl) end
        -- beta.13: the 3D view's big picture already shows this item, so the
        -- text / note gets no small tile for that same item (the name stays a hover link)
        local MV = ns.ModelView
        local pt = MV and MV.InsideSlot and MV.InsideSlot(cur) and MV.TargetFor(cur)
        local big = pt and (pt.picture or pt.itemModel) and pt.item
        if big then
            if textItem == big then textItem = nil end
            if noteItem == big then noteItem = nil end
        end
    end
    -- beta.14: the step's coordinates and distance sit in the title bar (UI.DrawTitle), no place line
    m.place = coord and { zone = cur.map and Co.MapName(cur.map) or nil, coords = coord.text, dist = coord.dist } or nil
    m.rows = { { step = cur, number = m.index, badge = K.BadgeKind(cur), tile = kind, text = text, state = "current",
        right = not coord and UI.DistText(cur) or nil, goals = goals, sub = UI.SubLines(top, cur), focus = focus,
        note = note, textItem = textItem, noteItem = noteItem } }
    -- the optional boxes under the step (background goals, optional steps, First Aid tips)
    if ns.OptBox then m.rows[1].boxes, m.rows[1].boxMore = ns.OptBox.Model(top, cur) end
    -- (every next row is one line: as many as the lines setting, one spare; perf: no rows that never show)
    -- (P5: at least as many as the peek rows)
    for _, s in ipairs(Upcoming(top, cur, math.max(UI.Lines() + 1, UI.PeekSetting()))) do
        local plain = top:Text(s)
        local t, k = UI.Verb(s, plain)
        local tag, target = UI.NextTag(s, plain)
        local where = s.map and s.x and s.y and ("%.0f, %.0f"):format(s.x * 100, s.y * 100) or nil
        m.rows[#m.rows + 1] = { step = s, number = numbers[s.index], badge = K.BadgeKind(s), tile = k, text = t,
            tag = tag, target = target, state = "upcoming", right = UI.UnderLevelText(top, s) or where,
            suffix = UI.DangerTag(s) }
    end
    m.done = math.max(0, m.index - 1)
    return m
end

-- The verb at the start of a step's text in its colour ("Kill" red-orange, "Turn in" yellow, "Go to" blue ...) and
-- the tile kind it stands for. The words come from the locale (VERB_<KIND> = "Turn in|Hand in"), longest first;
-- no verb found = the text as it is and the tile of the step's type.
UI.VERB_KINDS = { "turnin", "accept", "loot", "kill", "use", "goto", "note", "talk", "train", "fly", "hearth",
    "grind", "level", "boat", "zeppelin", "tram" }
-- (ui look check 2026-11-28) step types with their own tile whose text starts with a shared word ("Reach level" is
-- both a level and a grind step): the step's own kind wins, so the verb and tile follow tile.grind / tile.level
-- (B2: a ride step keeps its boat / zeppelin / tram tile whatever its text starts with)
UI.VERB_OWN_TYPE = { grind = true, level = true, boat = true, zeppelin = true, tram = true }
local function OwnKind(step, kind)
    local own = step and K.TileKind(step)
    if own and UI.VERB_OWN_TYPE[own] then return own end
    return kind
end
local verbCache = {}
function UI.VerbList()
    local Lc = L()
    -- (perf: built once per language table; the words only change with the language)
    local Lo = ns.Locale
    local id = Lo and (Lo.current or Lo.en)
    if id and verbCache.id == id and verbCache.code == Lo.code then return verbCache.list end
    local src = {}
    for i, kind in ipairs(UI.VERB_KINDS) do src[i] = tostring(Lc["VERB_" .. kind:upper()] or "") end
    local key = table.concat(src, "\1")
    if verbCache.key == key then verbCache.id, verbCache.code = id, Lo and Lo.code return verbCache.list end
    local c = {}
    for i, kind in ipairs(UI.VERB_KINDS) do
        for word in src[i]:gmatch("[^|]+") do c[#c + 1] = { word, kind } end
    end
    table.sort(c, function(a, b) return #a[1] > #b[1] end)
    verbCache.key, verbCache.list, verbCache.id, verbCache.code = key, c, id, Lo and Lo.code
    return c
end
-- The verb at the start of a text: word, the rest (no leading space), kind; nil when none.
function UI.VerbSplit(text)
    text = text or ""
    for _, v in ipairs(UI.VerbList()) do
        local w = v[1]
        if text:sub(1, #w) == w then
            local after = text:sub(#w + 1, #w + 1)
            if after == "" or after == " " then return w, text:sub(#w + 2), v[2] end
        end
    end
    return nil
end

function UI.Verb(step, text)
    text = text or ""
    local w, _, kind = UI.VerbSplit(text)
    if w then
        kind = OwnKind(step, kind)
        local key = "verb." .. kind
        if not Th.Has("color." .. key) then key = "text" end
        return Th.Wrap(key, w) .. text:sub(#w + 1), kind
    end
    return text, K.TileKind(step)
end

-- A next step as one line (mock-up 4h): the framed verb tag and the target. Accept / turn-in steps show the
-- quest's name as the target; the NPC and the place are in the line's hover tooltip (UI.StepTip). No verb at the
-- start: the tag is the step kind's first verb (TAG_NOTE for notes) and the target the whole text.
function UI.NextTag(step, plain)
    local w, rest, kind = UI.VerbSplit(plain)
    -- a note step ("Use your hearthstone only when ...", "Keep the ...") is a tip, not a USE task (step-text review)
    if w and kind == "use" and step.type == "note" then w = nil end
    if not w then
        kind = K.TileKind(step)
        rest = plain
        local words
        for _, k in ipairs(UI.VERB_KINDS) do
            if k == kind and k ~= "note" then words = L()["VERB_" .. k:upper()] end
        end
        w = (type(words) == "string" and words:match("^[^|]+")) or L().TAG_NOTE
    else
        kind = OwnKind(step, kind)
    end
    if step.quest and (step.type == "accept" or step.type == "turnin") and ns.Names then
        local q, real = ns.Names.Quest(step.quest, step.qname)
        if (real or step.qname) and type(q) == "string" and q ~= "" then rest = q end
    end
    return { kind = kind, word = w:upper() }, rest
end
-- beta.8 step notes: the current step's `why` (pack data, English until v1.0) for the dim
-- note line under its goals; nil when the step has none, the setting is off or the window is small.
function UI.NoteText(step)
    if type(step) ~= "table" or type(step.why) ~= "string" then return nil end
    if not ns.Settings.Get("noteLine") or UI.Small() then return nil end
    local t = step.why:gsub("^%s+", ""):gsub("%s+$", "")
    return t ~= "" and t or nil
end

-- The lines under the current step's text: "for <quest>" (when the text doesn't name the quest). (beta.14: the
-- place line "Elwynn Forest · 52.0, 36.0" moved up into the title bar, UI.DrawTitle.)
function UI.SubLines(top, step)
    local out = {}
    -- P1 (basics batch): the elite / group / dangerous warning first (never cut before the note and the boxes)
    UI.DangerLines(step, out)
    if step.quest and step.type ~= "accept" and step.type ~= "turnin" and ns.Names then
        local name = ns.Names.Quest(step.quest)
        local plain = top:Text(step) or ""
        if type(name) == "string" and name ~= "" and not plain:find(name, 1, true) then
            local tag = UI.QuestTag(step.quest)
            local q = Th.Wrap("quest", name)
            out[#out + 1] = { text = ns.U.Fill(L().FOR_QUEST, { quest = tag and (tag .. " " .. q) or q }) }
        end
    end
    -- P7 / P18: the turn-in's XP, the kill step's enemy levels
    local xp = UI.XPText(step)
    if xp then out[#out + 1] = { text = Th.Wrap("text.dim", xp) } end
    local mob = UI.MobLine(step)
    if mob then out[#out + 1] = { text = mob } end
    -- (B20) the step's NPC walks a track: say so (the arrow follows the track, Engine\Walkers.lua)
    local walker = ns.Walkers and ns.Walkers.Line(step)
    if walker then out[#out + 1] = { text = Th.Wrap("text.dim", walker) } end
    -- Q10: a done step the player went back to
    if UI.LookBack(top, step) then out[#out + 1] = { text = Th.Wrap("text.dim", L().TAG_LOOKBACK) } end
    -- the target button's "tagged by someone else" lines
    local TB = ns.TargetButton
    local tap = TB and TB.TapLines and TB.TapLines(step)
    for _, line in ipairs(tap or {}) do out[#out + 1] = line end
    return out
end

-- ------------------------------------------------------------------ basics batch P1 / P7 / P18 (display)
-- The player's level (the engine's live context).
UI.MAX_LEVEL = 60   -- (classic's top level: no quest XP there)
local function PlayerLevel()
    local lv = ns.Engine.ctx and ns.Engine.ctx.level
    return type(lv) == "number" and lv or nil
end

-- Classic's grey line: at or under it a quest / mob gives little or no XP (own maths after the classic rules).
function UI.GreyLevel(plevel)
    if plevel <= 5 then return 0 end
    if plevel <= 39 then return plevel - 5 - math.floor(plevel / 10) end
    return plevel - 1 - math.floor(plevel / 5)
end

-- The difficulty colour key of a level against the player's: red >= +5, orange +3/+4, yellow -2..+2, green down
-- to the grey line, grey under it.
function UI.DiffKey(level, plevel)
    plevel = plevel or PlayerLevel()
    if type(level) ~= "number" or type(plevel) ~= "number" then return "diff.yellow" end
    local d = level - plevel
    if d >= 5 then return "diff.red" end
    if d >= 3 then return "diff.orange" end
    if d >= -2 then return "diff.yellow" end
    if level > UI.GreyLevel(plevel) then return "diff.green" end
    return "diff.grey"
end

-- P7: "[11]" in the quest's difficulty colour; nil when the setting is off or the level is unknown.
function UI.QuestTag(q)
    if not ns.Settings.Get("questInfo") then return nil end
    local lv = type(q) == "number" and ns.QuestLevels and ns.QuestLevels[q]
    if type(lv) ~= "number" or lv <= 0 then return nil end
    return Th.Wrap(UI.DiffKey(lv), ns.U.Fill(L().QUEST_LEVEL, { level = lv }))
end

-- P7: an accept / turn-in step's text with the quest's level tag before the quest's name (before the name's own
-- colour code, so the codes never nest); the text as it is when the name isn't in it.
function UI.TagQuestName(step, text)
    if not (step and step.quest and (step.type == "accept" or step.type == "turnin")) then return text end
    local tag = UI.QuestTag(step.quest)
    if not tag or type(text) ~= "string" or not ns.Names then return text end
    local name = ns.Names.Quest(step.quest, step.qname)
    if type(name) ~= "string" or name == "" then return text end
    local at = text:find(name, 1, true)
    if not at then return text end
    if at > 10 and text:sub(at - 10, at - 1):match("^|c%x%x%x%x%x%x%x%x$") then at = at - 10 end
    return text:sub(1, at - 1) .. tag .. " " .. text:sub(at)
end

-- XP after classic's outlevel rule: +6 levels over the quest 80 %, +7 60 %, +8 40 %, +9 20 %, +10 and up 10 %.
-- Returns the XP and whether it was lowered.
function UI.QuestXP(xp, qlevel, plevel)
    if type(xp) ~= "number" or xp <= 0 then return nil end
    if type(qlevel) ~= "number" or type(plevel) ~= "number" then return xp, false end
    local d = plevel - qlevel
    if d <= 5 then return xp, false end
    local f = ({ [6] = 0.8, [7] = 0.6, [8] = 0.4, [9] = 0.2 })[d] or 0.1
    return math.floor(xp * f / 5 + 0.5) * 5, true
end

-- A number with thousands commas ("1,350").
local function Commas(n)
    local s = tostring(math.floor(n))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

-- P7: the turn-in step's "+1,350 XP" (about, when lowered); nil for other steps, max level, setting off.
function UI.XPText(step)
    if not (step and step.type == "turnin" and ns.Settings.Get("questInfo")) then return nil end
    local plevel = PlayerLevel()
    if plevel and plevel >= UI.MAX_LEVEL then return nil end
    local qlevel = step.quest and ns.QuestLevels and ns.QuestLevels[step.quest]
    local xp, lowered = UI.QuestXP(step.xp, qlevel, plevel)
    if not xp then return nil end
    return ns.U.Fill(lowered and L().TURNIN_XP_ABOUT or L().TURNIN_XP, { xp = Commas(xp) })
end

-- The enemies a kill step names: its npc / targetNpc, else its quest's mobs (QuestMobs). Ids only.
function UI.StepMobs(step)
    local out, seen = {}, {}
    local function Add(v)
        if type(v) == "number" and not seen[v] then seen[v] = true out[#out + 1] = v end
    end
    if not step then return out end
    local kill = step.type == "objective" or step.type == "grind" or step.type == "kill"
    if kill then Add(step.npc) end
    if type(step.targetNpc) == "table" then for _, v in ipairs(step.targetNpc) do Add(v) end else Add(step.targetNpc) end
    if kill and #out == 0 and step.quest and ns.QuestMobs and type(ns.QuestMobs[step.quest]) == "table" then
        for _, v in ipairs(ns.QuestMobs[step.quest]) do Add(v) end
    end
    return out
end

local function MobName(id)
    local n = ns.MobNames and ns.MobNames[id]
    if type(n) ~= "string" then
        local info = ns.QuestMobInfo and ns.QuestMobInfo[id]
        n = type(info) == "table" and info[2] or nil
    end
    return type(n) == "string" and n ~= "" and n or nil
end

-- One enemy's level text ("Hogger level 11 · elite", "level 1-2"), the level in its difficulty colour; nil when
-- its level isn't known.
function UI.MobText(id)
    local ml = ns.MobLevels and ns.MobLevels[id]
    local name = MobName(id)
    if type(ml) ~= "table" or not name then return nil end
    local lo, hi = tonumber(ml[1]), tonumber(ml[2] or ml[1])
    if not lo then return nil end
    hi = hi or lo
    local key = UI.DiffKey(hi)
    local t
    if hi > lo then
        t = ns.U.Fill(L().MOB_LEVEL_RANGE, { mob = name, min = Th.Wrap(key, lo), max = Th.Wrap(key, hi) })
    else
        t = ns.U.Fill(L().MOB_LEVEL, { mob = name, level = Th.Wrap(key, lo) })
    end
    local rank = tonumber(ml[3]) or 0
    if rank == 1 or rank == 2 or rank == 3 then t = t .. " · " .. Th.Wrap("tagDanger", L().MOB_ELITE) end
    return t
end

-- P18: the kill step's sub line: up to 2 enemies, then "+2 more" (dim); nil when none is known or the setting is off.
function UI.MobLine(step)
    if not ns.Settings.Get("questInfo") then return nil end
    local parts, more = {}, 0
    for _, id in ipairs(UI.StepMobs(step)) do
        local t = UI.MobText(id)
        if t then
            if #parts < 2 then parts[#parts + 1] = t else more = more + 1 end
        end
    end
    if #parts == 0 then return nil end
    local line = table.concat(parts, ", ")
    if more > 0 then line = line .. " " .. Th.Wrap("text.dim", ns.U.Fill(L().MOB_MORE, { n = more })) end
    return line
end

-- P1: the step's warnings, strongest first: "deadly", "elite", "group". Elite is also worked out from the step's
-- enemies' rank in the data (elite / rare elite / boss) when the route row lacks the flag.
function UI.Dangers(step)
    local out = {}
    if type(step) ~= "table" then return out end
    local f = step.flags or {}
    local elite = f.elite == true
    if not elite and ns.MobLevels then
        local kill = step.type == "objective" or step.type == "grind" or step.type == "kill"
        if kill then
            for _, id in ipairs(UI.StepMobs(step)) do
                local ml = ns.MobLevels[id]
                local rank = type(ml) == "table" and tonumber(ml[3]) or 0
                if rank == 1 or rank == 2 or rank == 3 then elite = true break end
            end
        end
    end
    if f.deadly == true then out[#out + 1] = "deadly" end
    if elite then out[#out + 1] = "elite" end
    local q = step.quest
    if f.group == true or (q and ns.QuestGroupType and ns.QuestGroupType[q]) or UI.GroupSize(step) then
        out[#out + 1] = "group"
    end
    return out
end

-- P1: the quest's suggested group size from the quest data (2 or more), or nil. A quest the data only marks as a
-- group quest without a size ("type 1" in the dump: ns.QuestGroupType, stored with a fallback 2 in ns.QuestGroup)
-- has no size: it shows the "Group quest" line alone, never "2 players suggested".
function UI.GroupSize(step)
    local q = type(step) == "table" and step.quest
    if not q or not ns.QuestGroup then return nil end
    if ns.QuestGroupType and ns.QuestGroupType[q] then return nil end
    local n = ns.QuestGroup[q]
    return type(n) == "number" and n >= 2 and n or nil
end

UI.DANGER_TEXT = { deadly = "STEP_DEADLY", elite = "STEP_ELITE", group = "STEP_GROUP" }
UI.DANGER_TAG = { deadly = "TAG_DEADLY", elite = "TAG_ELITE", group = "TAG_GROUP" }

-- P1: the warning sub line (danger colour, the strongest warning's text) and, for a group quest with a size, a
-- second dim line "3 players suggested". Added to `out`; returns `out`.
function UI.DangerLines(step, out)
    out = out or {}
    local list = UI.Dangers(step)
    local first = list[1]
    if not first then return out end
    out[#out + 1] = { text = Th.Wrap("tagDanger", L()[UI.DANGER_TEXT[first]]), danger = first }
    local n = UI.GroupSize(step)
    for _, k in ipairs(list) do
        if k == "group" and n then
            out[#out + 1] = { text = Th.Wrap("text.dim", ns.U.Fill(L().STEP_GROUP_N, { n = n })) }
        end
    end
    return out
end

-- The hover lines for P1 / P7 / P18 (added to `lines`): every warning, the group size's source, the quest's XP on
-- accept steps, every known enemy level.
function UI.InfoTip(step, lines)
    local list = UI.Dangers(step)
    for _, k in ipairs(list) do lines[#lines + 1] = Th.Wrap("tagDanger", L()[UI.DANGER_TEXT[k]]) end
    -- (only a real size from the quest data; a group quest without one names no size)
    if UI.GroupSize(step) then lines[#lines + 1] = L().TIP_GROUP_SRC end
    if not ns.Settings.Get("questInfo") then return lines end
    if step.type == "accept" and type(step.xp) == "number" then
        local qlevel = ns.QuestLevels and step.quest and ns.QuestLevels[step.quest]
        local xp, lowered = UI.QuestXP(step.xp, qlevel, PlayerLevel())
        if xp then lines[#lines + 1] = ns.U.Fill(lowered and L().TURNIN_XP_ABOUT or L().TURNIN_XP, { xp = Commas(xp) }) end
    end
    local mobs = UI.StepMobs(step)
    if #mobs > 2 then
        for _, id in ipairs(mobs) do
            local t = UI.MobText(id)
            if t then lines[#lines + 1] = t end
        end
    end
    return lines
end

-- P1 small mode / peek rows: " · Elite" (the strongest warning's tag, danger colour), or nil.
function UI.DangerTag(step)
    local first = UI.Dangers(step)[1]
    return first and Th.Wrap("tagDanger", L()[UI.DANGER_TAG[first]]) or nil
end

-- The title bar's text: the zone, then the step's coordinates in a quieter colour ("Elwynn Forest  42.1, 65.3").
-- A spot in another zone than the title's shows only the spot's zone ("Westfall  56.3, 47.5"). Fitted to width w (measured in fs): the zone is cut with "..." first, then the coordinates are dropped.
-- place = { zone, coords } or nil (no coordinates: the zone only).
UI.TITLE_GAP = "  "
function UI.TitleText(zone, place, fs, w)
    zone = zone or ""
    local coords = place and place.coords
    if not coords then return zone end
    -- a spot in another zone shows that zone only
    if place.zone and place.zone ~= "" and place.zone ~= zone then zone = place.zone end
    local tail = UI.TITLE_GAP .. Th.Wrap("titleCoords", coords)
    if not (fs and type(w) == "number" and w > 0) then return zone .. tail end
    fs:SetText(zone .. tail)
    if (fs:GetStringWidth() or 0) <= w then return zone .. tail end
    fs:SetText(tail)
    local tw = fs:GetStringWidth() or 0
    if zone == "" then return tw <= w and tail or "" end
    -- the zone needs room for a few letters and the dots, else the coordinates give way
    local R = ns.Rows
    if w - tw < 40 then return R.Cut(fs, zone, w) end
    return R.Cut(fs, zone, w - tw) .. tail
end

-- Draws the title bar's texts for model m (nil = no guide: the addon's name): zone + coordinates, the distance at
-- the right (quiet), the zone text ending before it. What gives way on a narrow title, in turn: the distance (the
-- arrow shows it too), then the zone's end ("..."), then the coordinates. UI.titleDist = the distance is shown.
-- (ui review of beta.15: the choice is made from a fixed distance width, the widest distance UI.DIST_SAMPLE yards
-- in the distance's own font, not the live text, so "95 yd" -> "105 yd" never flips it and the zone never jumps;
-- it is made again only when the zone, the spot, the window width or the font changes: UI.titleKey.)
UI.DIST_SAMPLE = 9999
local function AnchorTitle(tb, withDist)
    tb.dist:SetShown(withDist)
    tb.title:ClearAllPoints()
    tb.title:SetPoint("LEFT", tb.logo, "RIGHT", 5, 0)
    if withDist then
        tb.title:SetPoint("RIGHT", tb.dist, "LEFT", -6, 0)
    else
        tb.title:SetPoint("RIGHT", tb.menu, "LEFT", -4, 0)
    end
end

-- The fixed width kept for the distance (the widest one, in tb.dist's font).
function UI.DistWidth()
    local tb = UI.title
    local d = tb.dist
    local keep = d:GetText()
    -- (v0.2.9: the widest of the unit texts: "9999 yd", "999 m", "9.9 km")
    local w = 0
    for _, s in ipairs({ ns.U.Fill(L().YARDS, { n = UI.DIST_SAMPLE }), ns.U.Fill(L().METERS, { n = 999 }),
        ns.U.Fill(L().KILOMETERS, { n = ns.Locale.Number(99.9, 1) }) }) do
        d:SetText(s)
        w = math.max(w, math.ceil(d:GetStringWidth() or 0))
    end
    d:SetText(keep)
    return w
end

function UI.DrawTitle(m)
    local tb = UI.title
    if not tb then return end
    local p = m and m.place
    local dist = p and p.dist or ""
    if not m then
        tb.dist:SetText("")
        AnchorTitle(tb, false)
        tb.title:SetText(L().TITLE)
        UI.titleText, UI.titleDist, UI.titleKey = L().TITLE, false, nil
        return
    end
    local zone = m.zone or m.title or L().TITLE
    local fs = tb.title
    local dw = UI.DistWidth()
    local key = table.concat({ zone, p and p.coords or "", p and p.zone or "", dist ~= "" and "d" or "",
        tostring(UI.frame and UI.frame:GetWidth()), dw, tostring(select(2, fs:GetFont())) }, "\1")
    if key == UI.titleKey then
        tb.dist:SetText(UI.titleDist and dist or "")
        return
    end
    tb.dist:SetWidth(dw)
    local withDist = dist ~= ""
    AnchorTitle(tb, withDist)
    local w = fs:GetWidth()
    if withDist and type(w) == "number" and w > 0 then
        fs:SetText(UI.TitleText(zone, p))
        if (fs:GetStringWidth() or 0) > w then
            withDist = false
            AnchorTitle(tb, false)
            w = fs:GetWidth()
        end
    end
    local t = UI.TitleText(zone, p, fs, w)
    fs:SetText(t)
    tb.dist:SetText(withDist and dist or "")
    UI.titleText, UI.titleDist, UI.titleKey = t, withDist, key
end

-- The arrow's ticker: a fresh distance for the current step. Only the distance's text changes (the layout was
-- decided from the fixed width); a distance that appears or goes (no position before) decides the layout again.
function UI.SetDistance(text)
    local m = UI.model
    local p = m and m.state == "guide" and m.place
    if not p then return end
    text = text or ""
    if (p.dist or "") == text then return end
    local had = (p.dist or "") ~= ""
    p.dist = text
    if had == (text ~= "") then
        if UI.titleDist then UI.title.dist:SetText(text) end
        return
    end
    UI.DrawTitle(m)
end

-- Position -> shown number, over the steps that apply to this character; and how many apply.
-- Small mode: the current step must fit above the "Next:" / notice line. One text line, then as
-- many goal lines as fit (goals first, the coordinate line last). Returns a trimmed copy.
function UI.FitSmall(d, avail)
    local lh, lg = Th.LineHeight("step"), Th.LineHeight("goal")
    local room = math.max(0, math.floor((avail - lh) / lg))
    local out = {}
    for k, v in pairs(d) do out[k] = v end
    out.maxLines = 1
    out.sub = nil
    out.note = nil
    out.lean, out.leanX, out.leanH = nil, nil, nil
    -- P1: the warning as " · Elite" at the end of the one line (the step text is cut first, the word stays)
    out.suffix = d.step and UI.DangerTag(d.step) or nil
    local goals = {}
    for i = 1, math.min(#(d.goals or {}), room) do goals[i] = d.goals[i] end
    out.goals = goals
    if d.coord and #goals >= room then out.coord = nil end
    -- the optional boxes as one line each, as many as fit under the goals (the rest: "+n more optional")
    local left = avail - lh - #goals * lg - (out.coord and lg or 0)
    local boxes, OB = {}, ns.OptBox
    if OB then
        for i, b in ipairs(d.boxes or {}) do
            local need = OB.SmallHeight(i == 1)
            -- (the "+n more" line needs its room too when boxes are left out)
            if left < need then break end
            boxes[i] = b
            left = left - need
        end
    end
    local more = (d.boxMore or 0) + #(d.boxes or {}) - #boxes
    if more > 0 and #boxes > 0 and left < Th.LineHeight("small") + 2 then
        boxes[#boxes] = nil
        more = more + 1
    end
    out.boxes, out.boxMore, out.boxSmall = boxes, #boxes > 0 and more or 0, true
    return out
end

-- Worked out on each refresh (conditions may read the level or quest state); refreshes come from
-- events, never per frame.
-- v0.2 M6 (perf, long routes): whether a step applies only changes for steps with a minLevel or a dynamic
-- condition; every other answer is fixed for the guide's lifetime (static conditions are cached per guide
-- too). So the fixed answers are worked out once per guide (weak keys: nothing kept after the guide closes)
-- and only the live steps are checked on each refresh, instead of decoding every row of the route.
local numCache = setmetatable({}, { __mode = "k" })
local function NumInfo(top)
    local count = top:Count()
    local c = numCache[top]
    if c and c.count == count then return c end
    c = { count = count, fixed = {}, live = {}, probe = {} }
    -- beta.5 (perf): read from the guide's shared scan (Guide:Scan), never a decode per step
    local a, one = top:Scan(), {}
    for j = 1, count do
        local ast = a.condAst[j]
        if not a.has[j] then
            c.fixed[j] = 0
        elseif a.minLevel[j] or (a.cond[j] and ast and ast.info and ast.info.dynamic) then
            c.live[#c.live + 1] = j
            -- v0.2.5 C8 (perf, 1-60 routes: many `level>=N` steps): only what Guide:Applicable reads is kept, so a
            -- refresh never decodes the live steps again (GetStep's capped cache thrashed on long routes).
            -- The quest is kept apart (`q`, checked per step in UI.Numbers) so the memo by key stays shared.
            local p = top:Probe(a, j, {})
            p.q, p.quest = p.quest or nil, false
            p.key = tostring(a.minLevel[j] or "") .. "|" .. tostring(a.cond[j] or "") .. (a.bad[j] and "|bad" or "")
            c.probe[j] = p
        else
            c.fixed[j] = top:Applicable(top:Probe(a, j, one)) and 1 or 0
        end
    end
    numCache[top] = c
    return c
end

-- Optimizer #4: the numbers list is kept in the cache entry and reused while the live answers are the same
-- (the caller only reads it). Returns numbers, count.
function UI.Numbers(top)
    local c = NumInfo(top)
    local live = c.liveAns
    if not live then
        live = {}
        c.liveAns = live
    end
    local same = c.numbers ~= nil
    local memo = {}   -- one answer per (minLevel, condition) on this refresh: many steps share "level>=N"
    local QG = ns.QuestGiver
    for _, j in ipairs(c.live) do
        local p = c.probe[j]
        local v = memo[p.key]
        if v == nil then
            v = top:Applicable(p) and 1 or 0
            memo[p.key] = v
        end
        -- beta.5 (the user's choice): a step whose quest isn't for this race / class doesn't count, as in Pace
        if v == 1 and p.q and QG and QG.NotForYou(p.q) then v = 0 end
        if live[j] ~= v then
            live[j] = v
            same = false
        end
    end
    if same then return c.numbers, c.n end
    local numbers, n, fixed = c.numbers or {}, 0, c.fixed
    for j = 1, c.count do
        n = n + (fixed[j] or live[j] or 0)
        numbers[j] = math.max(n, 1)
    end
    c.numbers, c.n = numbers, n
    return numbers, n
end

-- ------------------------------------------------------------------ drawing
local function Row(i)
    local r = UI.rows[i]
    if not r then
        r = ns.Rows.New(UI.area)
        UI.rows[i] = r
        -- v0.2 M3: right-click a step for its menu (skip, set current, not doing, point here, copy /way)
        r:EnableMouse(true)
        r:SetScript("OnMouseUp", function(self, button)
            if not self.step then return end
            if button == "RightButton" then
                ns.Errors.Click("ui", function() ns.Menu.Open(self, UI.StepMenu(self.step)) end)
            elseif button == "LeftButton" then
                ns.Errors.Click("ui", UI.RowClick, self)
            end
        end)
        r:SetScript("OnEnter", function(self) if self.step then ns.Errors.Call("ui", UI.StepTip, self) end end)
        r:SetScript("OnLeave", K.HideTooltip)
        -- beta.9 item pictures: hovering an item's name / icon in the step text shows the game's item tooltip
        -- (our own item:<number> links only); a click on it does nothing (tos: no chat links, no item use)
        if r.SetHyperlinksEnabled then r:SetHyperlinksEnabled(true) end
        r:SetScript("OnHyperlinkEnter", function(self, link) ns.Errors.Call("itemicons", ns.ItemIcons.LinkEnter, self, link) end)
        r:SetScript("OnHyperlinkLeave", function(self) ns.Errors.Call("itemicons", ns.ItemIcons.LinkLeave, self) end)
        r:SetScript("OnHyperlinkClick", function() end)
    end
    return r
end

local STATE_TEXT = { none = "STATE_NONE", finished = "STATE_FINISHED", error = "STATE_ERROR", safe = "STATE_SAFE",
    missing = "STATE_MISSING" }
local STATE_GLYPH = { none = "state.none", finished = "state.finished", error = "state.error", safe = "state.error",
    missing = "state.none" }

-- v0.2.5: the focused guide's pack isn't loaded (its pack addon is missing, turned off, too old ...): the save is
-- kept, the window says where the route is. nil when there is no saved focus or its pack is loaded.
function UI.MissingModel()
    local key = ns.DB.char and ns.DB.char.focus
    local packId = type(key) == "string" and key:match("^([^/]+)/")
    if not packId or ns.Packs.packs[packId] or not ns.PackLoader then return nil end
    local st, folder = ns.PackLoader.PackState(packId)
    if st == "loaded" then return nil end
    local known = type(ns.KnownPacks) == "table" and type(ns.KnownPacks.packs) == "table" and ns.KnownPacks.packs[packId] or {}
    local title = (ns.Locale.code == "daDK" and known.da) or known.title or packId
    return { state = "missing", pack = packId, packState = st, folder = folder, title = title,
        folderTitle = folder and ns.PackLoader.Title(folder) or nil }
end

-- A pack addon's name for "in the {download} download": its title without the addon's own name in front
-- (ui review #5: "All-in-One Guide: Horde routes" -> "Horde routes").
function UI.DownloadName(folder)
    if not folder then return nil end
    local t = ns.PackLoader and ns.PackLoader.Title(folder) or folder
    return (tostring(t):gsub("^All%-in%-One Guide:%s*", ""))
end

-- After Turn on, when the game needs a /reload (ui review #6): the line says so and there is no button.
local function ReloadLine(folder)
    if folder and ns.PackLoader and ns.PackLoader.needsReload and ns.PackLoader.needsReload[folder]
        and ns.PackLoader.State(folder) ~= "loaded" then
        return ns.U.Fill(L().PACKS_RELOAD, { title = UI.DownloadName(folder) })
    end
    return nil
end

-- The end card's / missing card's dim line and button: (line, button label, action) from the model.
function UI.EndParts(m)
    local Lc = L()
    if m.state == "finished" then
        local nx = m.next
        if not nx then return Lc.END_NONE end
        local st = nx.state
        if st == "loaded" or st == "ready" then return ns.U.Fill(Lc.END_NEXT, { guide = nx.title }), Lc.PLAY_NEXT, "chain" end
        local folder = ns.PackLoader and ns.PackLoader.FolderOf(nx.pack)
        local where = UI.DownloadName(folder) or nx.pack
        local rl = ReloadLine(folder)
        if rl then return rl end
        if st == "disabled" and folder then
            return ns.U.Fill(Lc.END_NEXT_OFF, { guide = nx.title, download = where }), Lc.PACKS_TURN_ON, "enable:" .. folder
        end
        if st == "refused" or st == "old" then return ns.U.Fill(Lc.END_NEXT_OLD, { guide = nx.title }) end
        return ns.U.Fill(Lc.END_NEXT_MISSING, { guide = nx.title, download = where })
    elseif m.state == "missing" then
        local where = UI.DownloadName(m.folder) or m.pack
        local rl = ReloadLine(m.folder)
        if rl then return rl end
        if m.packState == "disabled" and m.folder then
            return ns.U.Fill(Lc.MISSING_OFF, { guide = m.title, download = where }), Lc.PACKS_TURN_ON, "enable:" .. m.folder
        end
        if m.packState == "refused" or m.packState == "old" then return ns.U.Fill(Lc.MISSING_OLD, { guide = m.title }) end
        if m.packState == "ready" then return ns.U.Fill(Lc.MISSING_LOADING, { guide = m.title }) end
        return ns.U.Fill(Lc.MISSING_NONE, { guide = m.title, download = where })
    elseif m.state == "none" and (#ns.Engine.Fitting(false) > 0 or #ns.PackLoader.Folders() > 0) and ns.Hub and ns.Hub.Available and ns.Hub.Available() then
        -- (step text polish 2 item 6, the user: "Yes, add the button"): the empty window's one button
        return nil, Lc.STATE_NONE_BUTTON, "guides"
    end
    return nil
end

-- No route starts where this character starts, or fits its level: the window says so instead of "pick one".
function UI.NoRoutes()
    return not ns.Engine.HasRouteForMe()
end

-- The end card button (a click only, tos T34 / T27).
function UI.EndClick(action)
    if action == "guides" then
        ns.Errors.Call("hub", UI.OpenGuides)
        return
    elseif action == "chain" then
        local g, why = ns.Engine.Chain()
        if not g and why == "queued" then ns.Print(L().PLAY_NEXT_COMBAT) end
    elseif type(action) == "string" and action:match("^enable:") then
        local folder = action:sub(8)
        local r = ns.PackLoader and ns.PackLoader.Enable(folder)
        if r == "reload" then ns.Print(ns.U.Fill(L().PACKS_RELOAD, { title = UI.DownloadName(folder) })) end
    end
    UI.Refresh()
end

local function DrawState(m)
    local state = m.state
    for _, r in ipairs(UI.rows) do r:Hide() end
    UI.divider:Hide()
    UI.peekHead:Hide()
    UI.peekShown = 0
    UI.nextLine:SetText("")
    UI.waitShape = nil
    UI.stateIcon:Show()
    Th.Glyph(UI.stateIcon, STATE_GLYPH[state] or "state.none")
    UI.stateIcon:SetVertexColor(Th.Color(state == "finished" and "accentText" or "text.dim"))
    UI.stateText:Show()
    local Lc = L()
    local text = Lc[STATE_TEXT[state] or "STATE_NONE"]
    if state == "finished" and m.title then
        text = ns.U.Fill(Lc.END_DONE, { guide = m.title })
        if type(m.level) == "number" then text = text .. "\n" .. ns.U.Fill(Lc.END_LEVEL, { level = m.level }) end
    elseif state == "missing" then
        text = Lc.STATE_MISSING
    elseif state == "none" and UI.NoRoutes() then
        text = Lc.STATE_NOROUTES
    end
    -- v0.2.5 end card / missing pack: the dim line and its one button. Small mode (ui review #4): no icon; the state
    -- text's first line, the dim line on one line (cut with "..."), the button; the block centred in the area
    local line, label, action = UI.EndParts(m)
    local small = UI.Small()
    UI.stateIcon:SetShown(not small)
    UI.stateText:ClearAllPoints()
    UI.stateText:SetWordWrap(not small)
    UI.endLine:SetWordWrap(not small)
    if small then
        text = text:match("^[^\n]*")
        local blockH = LH() + (line and LG() + 2 or 0) + (label and (UI.endButton:GetHeight() or LH()) + 3 or 0)
        -- (a notice takes the small window's last line)
        local room = (UI.area:GetHeight() or 0) - ((ns.Notice and ns.Notice.Top()) and LH() or 0)
        local top = math.max(2, math.floor((room - blockH) / 2))
        UI.stateText:SetPoint("TOP", UI.area, "TOP", 0, -top)
    else
        UI.stateText:SetPoint("TOP", UI.stateIcon, "BOTTOM", 0, -6)
    end
    UI.stateText:SetPoint("LEFT", UI.area, "LEFT", Pad() * 2, 0)
    UI.stateText:SetPoint("RIGHT", UI.area, "RIGHT", -Pad() * 2, 0)
    UI.stateText:SetText(text)
    UI.endLine:SetText(line or "")
    if not small then
        -- (messy-play fix: a notice takes the last line under the card; a low window moves the icon up, and drops it
        -- when even that doesn't fit, so the card never runs under the notice)
        local iconH = UI.stateIcon:GetHeight() or 32
        local rest = 6 + (UI.stateText:GetStringHeight() or LH()) + (line and 6 + (UI.endLine:GetStringHeight() or LG()) or 0)
            + (label and 8 + (UI.endButton:GetHeight() or LH()) or 0)
        local room = (UI.area:GetHeight() or 0) - ((ns.Notice and ns.Notice.Top()) and LH() + 2 or 0)
        -- (2026-12-06: the area may be shrunk to fit a short step; Refresh grows it to this for the card)
        UI.cardNeed = math.ceil(LH() + iconH + rest + ((ns.Notice and ns.Notice.Top()) and LH() + 2 or 0))
        local top = math.min(LH(), math.floor(room - iconH - rest))
        UI.stateIcon:ClearAllPoints()
        if top >= 2 then
            UI.stateIcon:SetPoint("TOP", UI.area, "TOP", 0, -top)
        else
            UI.stateIcon:Hide()
            UI.stateIcon:SetPoint("TOP", UI.area, "TOP", 0, -LH())
            UI.stateText:ClearAllPoints()
            UI.stateText:SetPoint("TOP", UI.area, "TOP", 0, -math.max(2, math.min(LH(), math.floor(room - rest + 6))))
            UI.stateText:SetPoint("LEFT", UI.area, "LEFT", Pad() * 2, 0)
            UI.stateText:SetPoint("RIGHT", UI.area, "RIGHT", -Pad() * 2, 0)
        end
    end
    UI.endLine:ClearAllPoints()
    UI.endLine:SetPoint("TOP", UI.stateText, "BOTTOM", 0, small and -2 or -6)
    UI.endLine:SetPoint("LEFT", UI.area, "LEFT", Pad() * 2, 0)
    UI.endLine:SetPoint("RIGHT", UI.area, "RIGHT", -Pad() * 2, 0)
    UI.endLine:SetShown(line ~= nil)
    UI.endButton.action = action
    if label then
        UI.endButton:SetLabel(label)
        UI.endButton:SetPrimary(true)
        UI.endButton:ClearAllPoints()
        UI.endButton:SetPoint("TOP", line and UI.endLine or UI.stateText, "BOTTOM", 0, small and -3 or -8)
        UI.endButton:Show()
    else
        UI.endButton:Hide()
    end
    UI.DrawTitle(nil)
    for _, c in ipairs(UI.chips.list) do c:Hide() end
    UI.SetProgress(state == "finished" and 1 or 0)
    UI.footer.text:SetText("")
    UI.footer.text:Hide()   -- (messy-play fix: an empty shown text was a 0x0 frame in the self-test)
    -- nothing to step through without a guide: no next; Back stays on the end card (back to the last step)
    UI.footer.prev:SetShown(state == "finished")
    UI.footer.next:Hide()
end

-- The notice line: full mode wraps to N.WRAP_MAX lines at the window width (the whole text stays readable: quest
-- names, the reason, the XP); small mode and `oneLine` notices keep the one-line character cut. Returns the lines
-- it takes (0 = none).
UI.noticeLines = 1
local function DrawNotice(forceOne)
    local n = ns.Notice.Top()
    UI.notice = n
    local line = UI.noticeLine
    if not n then
        line:Hide()
        UI.noticeLines = 1
        line:SetHeight(LH())
        return 0
    end
    line:Show()
    K.Color(line.text, n.kind == "danger" and "notice.danger" or "notice")
    local iconKey = n.icon or (n.kind == "danger" and "notice.danger" or "notice.tip")
    Th.Glyph(line.icon, iconKey)
    line.icon:SetVertexColor(Th.Color(n.kind == "danger" and "notice.danger" or n.iconColor or "accentText"))
    if n.button and n.button.text then
        line.btn:Show()
        line.btn.text:SetText(n.button.text)
        line.btn:SetWidth(math.max(40, (line.btn.text:GetStringWidth() or 30) + 12))
    else
        line.btn:Hide()
        line.btn:SetWidth(1)
    end
    local wrap = not forceOne and not UI.Small() and not n.oneLine
    local tx = line.text
    local lines = 1
    -- the buttons on a line of their own: the text keeps the whole width
    local own = wrap and n.row and n.button ~= nil
    line.btn2:SetShown(own and n.button2 ~= nil)
    if own and n.button2 then
        line.btn2.text:SetText(n.button2.text)
        line.btn2:SetWidth(math.max(40, (line.btn2.text:GetStringWidth() or 30) + 12))
    end
    line.btn:ClearAllPoints()
    line.icon:ClearAllPoints()
    tx:ClearAllPoints()
    tx:SetPoint("LEFT", line.icon, "RIGHT", 5, 0)
    if own then
        line.btn:SetPoint("BOTTOMLEFT", line, "BOTTOMLEFT", Th.Size("badge") + 5, 1)
        line.icon:SetPoint("LEFT", line, "LEFT", 0, LH() / 2)
        tx:SetPoint("RIGHT", line, "RIGHT", 0, LH() / 2)
    else
        line.btn:SetPoint("RIGHT", line, "RIGHT", 0, 0)
        line.icon:SetPoint("LEFT", line, "LEFT", 0, 0)
        tx:SetPoint("RIGHT", line.btn, "LEFT", -UI.NOTICE_GAP, 0)
    end
    if wrap then
        local max = ns.Notice.WRAP_MAX
        tx:SetText(n.text or "")
        if tx.SetWordWrap then tx:SetWordWrap(true) end
        if tx.SetMaxLines then tx:SetMaxLines(max) end
        tx:SetHeight(LH() * max)
        local sh = tx:GetStringHeight() or 0
        local fsz = Th.FontSize("goal")
        for k = 2, max do if sh > fsz * (k - 0.4) then lines = k end end
        -- (also from the one-line width against the real free width: a wrapped height can lag a frame; a text that
        -- fits on one line takes one row)
        local room = tx:GetWidth() or 0
        local one = tx.GetUnboundedStringWidth and tx:GetUnboundedStringWidth() or tx:GetStringWidth() or 0
        if room > 0 then lines = math.max(lines, math.min(max, math.ceil(one / room - 0.001))) end
        UI.noticeNeed = room > 0 and math.ceil(one / room - 0.001) or lines
    else
        if tx.SetWordWrap then tx:SetWordWrap(false) end
        if tx.SetMaxLines then tx:SetMaxLines(1) end
        tx:SetText(ns.Notice.Cut(n.text))
    end
    tx:SetHeight(LH() * lines)
    if own then lines = lines + 1 end
    line:SetHeight(LH() * lines)
    UI.noticeLines = lines
    return lines
end

-- "Undead 1-20" from a guide's whole title: no faction word, nothing after the levels.
function UI.ShortTitle(title)
    if type(title) ~= "string" then return title end
    local s = title:gsub("^" .. (L().FACTION_ALLIANCE or "Alliance") .. " ", "")
        :gsub("^" .. (L().FACTION_HORDE or "Horde") .. " ", "")
    return s:match("^(.-%d+%-%d+):") or s
end

-- The info chips (route, level / XP, time left) from the model; a chip that doesn't fit the row hides.
function UI.ChipTexts(m)
    local out = {}
    -- (the chip has the short title: the full one stays in the tooltip)
    out.range = { text = UI.ShortTitle(m.title), tip = m.title, lines = { L().TIP_RANGE } }
    local lv = ns.Engine.ctx and ns.Engine.ctx.level
    local GS = ns.GameState
    if type(lv) == "number" then
        local t
        if GS.xp and GS.xpMax and GS.xpMax > 0 then
            t = ns.U.Fill(L().CHIP_LEVEL_XP, { level = lv, pct = math.floor(GS.xp / GS.xpMax * 100) })
        else
            t = ns.U.Fill(L().CHIP_LEVEL, { level = lv })
        end
        local lines = GS.xp and GS.xpMax and GS.xpMax > 0 and { ns.U.Fill(L().UNDER_XP, { have = GS.xp, need = GS.xpMax }) } or nil
        -- P29 (basics batch): rested XP on the chip ("· rested 30 %"; none = left out); narrow: the short chip
        local rp = Co.RestedPct and Co.RestedPct()
        if type(rp) == "number" and rp >= 1 and lv < UI.MAX_LEVEL then
            local pct = math.floor(rp + 0.5)
            t = t .. ns.U.Fill(L().CHIP_RESTED, { pct = pct })
            lines = lines or {}
            lines[#lines + 1] = ns.U.Fill(L().TIP_RESTED, { pct = pct })
        end
        out.level = { text = t, tip = t, short = ns.U.Fill(L().CHIP_LEVEL, { level = lv }), lines = lines }
    end
    local ok, time = ns.Errors.Call("pace", function() return ns.Pace and ns.Pace.Text(m.guide or m.top) end)
    if ok and time then
        local r, n = ns.Pace.Ratio()
        -- Q12: the tooltip names the guide's end level when its title has one ("1-10")
        local endLv = tostring(m.title or ""):match("%d+%s*%-%s*(%d+)")
        local line
        if endLv then
            line = r and ns.U.Fill(L().TIP_TIME_PACE_TO, { level = endLv, n = n }) or ns.U.Fill(L().TIP_TIME_EST_TO, { level = endLv })
        else
            line = r and ns.U.Fill(L().TIP_TIME_PACE, { n = n }) or L().TIP_TIME_EST
        end
        out.time = { text = time, tip = time, lines = { line } }
    end
    return out
end

local function DrawChips(m)
    local data = UI.ChipTexts(m)
    local row = UI.chips
    local room = (row:GetWidth() or 0)
    if room <= 0 then room = UI.Width() - 2 * (Pad() - 2) end
    local gap = Th.Size("chipGap")
    -- if it doesn't fit, the level chip loses its XP part before the time chip hides
    local function Layout(noXp)
        local x, hidden = 0, {}
        for _, c in ipairs(row.list) do
            local d = data[c.key]
            if d and d.text then
                local txt = (noXp and c.key == "level" and d.short) or d.text
                c.text:SetText(txt)
                local w = math.ceil((c.text:GetStringWidth() or 30) + 8)
                if c.key == "range" then w = math.min(w, math.floor(room * 0.4)) end
                if x + w > room + 0.5 then hidden[c.key] = true else x = x + w + gap end
            end
        end
        return hidden
    end
    local hid = Layout(false)
    local noXp = false
    if hid.time and data.level and data.level.short then
        local h2 = Layout(true)
        if not h2.time then noXp = true else Layout(false) end
    end
    local x = 0
    for _, c in ipairs(row.list) do
        local d = data[c.key]
        if d and d.text then
            c.text:SetText((noXp and c.key == "level" and d.short) or d.text)
            local w = math.ceil((c.text:GetStringWidth() or 30) + 8)
            if c.key == "range" then w = math.min(w, math.floor(room * 0.4)) end
            if x + w > room + 0.5 then
                c:Hide()
            else
                c:ClearAllPoints()
                c:SetPoint("TOPLEFT", row, "TOPLEFT", x, 0)
                c:SetWidth(w)
                c.tip, c.tipLines = d.tip, d.lines
                c:Show()
                x = x + w + gap
            end
        else
            c:Hide()
        end
    end
end

-- The most the window may grow up now: its top stays under the screen top with the button row above it (beta.13: a
-- window the player put closer to the top than that just doesn't grow; its button row sits under it then, so a
-- taller step never makes the buttons jump from above to under the window).
function UI.GrowMax()
    local f, p = UI.frame, Co.UIParent()
    local t = f and f:GetTop()
    if not (t and p) then return 0 end
    local ps, fs = p:GetEffectiveScale(), f:GetEffectiveScale()
    local ph = (p:GetHeight() or 0) * ((ps and fs and fs > 0) and ps / fs or 1)
    return math.max(0, math.floor((UI.grow or 0) + ph - t - UI.TopRoom()))
end

-- A current step too tall for the room it has (in combat, or at the screen top): one text line, its sub lines
-- dropped, as many goal lines as fit (the rest come back after the fight / on the next step).
-- Finished goals fold into one line ("3 done"): click it to open (the finished goals indented, dim green) or close; closed again on the next
-- step. A goal that just finished flashes green for motion.goalFlash first (0 with reduced motion), then folds in.
-- UI.foldOpen: the fold is open; UI.doneSeen: the goals finished at the last refresh of this step (text -> true).
function UI.ToggleFold()
    UI.foldOpen = not UI.foldOpen
    UI.Refresh()
end

function UI.FoldGoals(d, stepId)
    local goals = d.goals or {}
    if UI.foldStep ~= stepId then
        UI.foldStep, UI.foldOpen, UI.doneSeen, UI.flashUntil = stepId, false, nil, {}
    end
    local now = Co.Now()
    local seen = UI.doneSeen
    local newSeen, done, open, more, wait = {}, {}, {}, {}, nil
    for _, g in ipairs(goals) do
        local key = g.text or ""
        if g.more then
            more[#more + 1] = g
        elseif g.done then
            newSeen[key] = true
            -- just finished on this step: flash first (a goal done when the step came up folds at once)
            if seen and not seen[key] and Th.Motion("goalFlash") > 0 then
                UI.flashUntil[key] = now + Th.Motion("goalFlash")
            end
            local untilT = UI.flashUntil[key]
            if untilT and untilT > now then
                local c = {}
                for k, v in pairs(g) do c[k] = v end
                c.flash = true
                open[#open + 1] = c
                wait = math.max(wait or 0, untilT - now)
            else
                done[#done + 1] = g
            end
        else
            open[#open + 1] = g
        end
    end
    UI.doneSeen = newSeen
    if wait then
        local token = {}
        UI.flashToken = token
        Co.After(wait + 0.05, function() if UI.flashToken == token then UI.Refresh() end end)
    end
    if #done == 0 then return d end
    local out = {}
    for k, v in pairs(d) do out[k] = v end
    local list = { { fold = true, done = true, open = UI.foldOpen, text = ns.U.Fill(L().GOAL_DONE_FOLD, { n = #done }),
        right = UI.foldOpen and L().FOLD_CLOSE or L().FOLD_OPEN } }
    if UI.foldOpen then
        for _, g in ipairs(done) do
            local c = {}
            for k, v in pairs(g) do c[k] = v end
            c.indent = true
            list[#list + 1] = c
        end
    end
    local focus
    for _, g in ipairs(open) do
        list[#list + 1] = g
        if not focus and not g.done then focus = #list end
    end
    for _, g in ipairs(more) do list[#list + 1] = g end
    out.goals, out.focus, out.onFold = list, focus, UI.ToggleFold
    UI.foldCount = #done
    return out
end
-- P5: draws n peek rows (rows 2..n+1) under the step block whose bottom is `y` units under the area's top.
function UI.DrawPeek(m, n, y)
    UI.peekShown = n
    if n <= 0 then
        UI.divider:Hide()
        UI.peekHead:Hide()
        return
    end
    local gap = Th.Size("sectionGap")
    y = y + gap
    UI.divider:ClearAllPoints()
    UI.divider:SetPoint("TOPLEFT", UI.area, "TOPLEFT", Pad(), -y)
    UI.divider:SetPoint("TOPRIGHT", UI.area, "TOPRIGHT", -Pad(), -y)
    UI.divider:Show()
    y = y + gap
    UI.peekHead:ClearAllPoints()
    UI.peekHead:SetPoint("TOPLEFT", UI.area, "TOPLEFT", Pad(), -y)
    UI.peekHead:SetText(tostring(L().PEEK_HEAD or ""):upper())
    UI.peekHead:Show()
    y = y + Th.LineHeight("small") + 2
    for i = 2, n + 1 do
        local r, d = Row(i), m.rows[i]
        if r:GetParent() ~= UI.area then r:SetParent(UI.area) end
        d.fade, d.sep = UI.FADE[i - 1] or 0.6, i > 2
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", UI.area, "TOPLEFT", 0, -y)
        r:SetPoint("TOPRIGHT", UI.area, "TOPRIGHT", 0, -y)
        r:Show()
        y = y + ns.Rows.Set(r, d)
    end
end

-- How many lines sub line i of the step block took when it was last drawn (a long warning wraps in a narrow window);
-- 1 when not drawn yet.
function UI.SubLinesOf(i)
    local r = UI.rows and UI.rows[1]
    local s = r and r.subs and r.subs[i]
    return s and s.text:IsShown() and tonumber(s.lines) or 1
end

local function FitBlock(d, avail)
    local out = {}
    for k, v in pairs(d) do out[k] = v end
    out.maxLines = 1
    -- (P1: the elite / group / dangerous warning is never cut; the other sub lines go)
    local keep, keepLines = nil, 0
    for i, sd in ipairs(d.sub or {}) do
        if sd.danger then
            keep = keep or {}
            keep[#keep + 1] = sd
            keepLines = keepLines + UI.SubLinesOf(i)
        end
    end
    out.sub = keep
    out.note = nil
    -- (the optional boxes go first; they come back after the fight / when there is room)
    out.boxes, out.boxMore = nil, nil
    local base = math.max(LH(), (d.lean and d.leanH or 0) + Th.Size("blockPad")) + keepLines * LG()
    local room = math.max(0, math.floor((avail - base) / LG()))
    -- (v0.2.5: the waits countdown line stays first while there is a line for it)
    if out.wait then
        if room > 0 then room = room - 1 else out.wait = nil end
    end
    local goals = {}
    for i = 1, math.min(#(d.goals or {}), room) do goals[i] = d.goals[i] end
    out.goals = goals
    return out
end

function UI.Refresh()
    if not UI.frame or not UI.frame:IsShown() then return end
    UI.refreshes = UI.refreshes + 1
    local small = UI.Small()
    local ok, m = ns.Errors.Call("ui", UI.Model)
    if not ok or type(m) ~= "table" then m = { state = "error" } end
    UI.model = m
    if m.state ~= "guide" then
        -- (a shrunk area grows back for the state card also in combat: its text needs the room)
        if UI.Grow() < 0 or (UI.Grow() > 0 and not Co.InCombat()) then
            UI.grow = 0
            UI.Layout()
        end
        UI.cardNeed = nil
        DrawState(m)
        -- the card's room (full mode): grow the area to fit the card + a notice, then draw it again in that room
        if not small and UI.cardNeed and UI.cardNeed > UI.ShownAreaHeight(false) + 0.5 then
            UI.grow = math.min(math.ceil(UI.cardNeed - UI.AreaHeight(false)), math.max(UI.Grow(), UI.GrowMax()))
            UI.Layout()
            DrawState(m)
        end
        -- (no guide open: the offer wraps to 2 lines so the zone name shows; the end card keeps one line)
        DrawNotice(m.state == "finished")
        if ns.ModelView and ns.ModelView.frame then ns.Errors.Call("model", ns.ModelView.Update) end
        if ns.Waypoint then ns.Waypoint.Clear("step") elseif ns.Arrow then ns.Arrow.SetTarget(nil) end
        return
    end
    UI.stateIcon:Hide()
    UI.stateText:Hide()
    UI.endLine:Hide()
    UI.endButton:Hide()
    UI.footer.prev:Show()
    UI.footer.next:Show()
    UI.footer.text:Show()
    UI.DrawTitle(m)
    local noticeN = DrawNotice()
    local noticeShown = noticeN > 0
    -- the notice takes the last line(s) under the step (full mode: up to 3 when it wraps)
    -- (2026-12-06: no next steps and no "Next:" line any more; the window shows only the current step)
    -- (+1: the notice sits 1 above the area's bottom in full mode, UI.Layout)
    local reserve = noticeShown and LH() * noticeN + (small and 0 or 1) or 0
    local blockPad = Th.Size("blockPad")
    -- row 1: the step block (3D view on the left when it shows; small mode: one line + the goals that fit)
    local r = Row(1)
    local d = m.rows[1]
    if r:GetParent() ~= UI.area then r:SetParent(UI.area) end
    d.boxed = true
    d.reserveRight = nil
    local MV = ns.ModelView
    local slot, slotH
    if not small and MV and MV.InsideSlot then slot, slotH = MV.InsideSlot(m.cur) end
    slotH = slot and (slotH or slot) or nil
    -- UI.slot / UI.slotH: the 3D view's width / height in the step block (one fixed 3:4 size)
    UI.slot, UI.slotH = slot, slotH
    if slot then
        d.lean, d.leanX, d.leanH = true, Pad() + slot + 8, slotH
    else
        d.lean, d.leanX, d.leanH = nil, nil, nil
    end
    UI.foldCount = 0
    d = UI.FoldGoals(d, m.cur.id)
    -- v0.2.5 waits countdown (full mode): one line after the note, before the goals; UI.waitShape = what it shows
    -- apart from the time (a tick with the same shape only sets the time, UI.WaitTick)
    local wok, wp = false, nil
    if not small and ns.Waits then wok, wp = ns.Errors.Call("waits", ns.Waits.Parts) end
    d.wait = wok and wp or nil
    UI.waitShape = d.wait and (d.wait.label .. (d.wait.over and "|over" or "") .. (d.wait.time and "|t" or "")) or nil
    local base = UI.AreaHeight(small) - reserve - blockPad
    d.boxSmall = small or nil
    if small then d = UI.FitSmall(d, base) end
    -- v0.2 fix: anchor the row before laying it out, so its text
    -- is measured at its real width
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", UI.area, "TOPLEFT", 0, -blockPad)
    r:SetPoint("TOPRIGHT", UI.area, "TOPRIGHT", 0, -blockPad)
    r:Show()
    local h = ns.Rows.Set(r, d)
    -- P5 (basics batch): the peek rows under the step take their room too; they are the first to go when there is none
    local peekN = UI.PeekWanted(m)
    -- the step area fits the step (2026-12-06, no next steps under it): a tall step grows the window up (out of combat,
    -- under the screen top), a short one shrinks it (no empty gap); a step that can't fit is cut to what fits
    local want = math.max(UI.MinGrow(small, reserve), math.ceil(h + UI.PeekHeight(peekN) - base))
    if Co.InCombat() then
        -- (2026-12-06, messy play: the area may now be shrunk to a short step) in combat it only grows as far as the
        -- step's smallest form needs (its line or the 3D view, plus a notice that came up), never for more goals
        -- (part D, messy play: the P1 warning lines are part of that smallest form, FitBlock keeps them; beside the 3D
        -- view they share its height)
        local keepH = 0
        if not small then
            for i, sd in ipairs(d.sub or {}) do if sd.danger then keepH = keepH + LG() * UI.SubLinesOf(i) end end
        end
        local least = math.ceil(math.max(slotH or 0, LH() + keepH) + 2 * blockPad + reserve - UI.AreaHeight(small))
        want = math.min(want, math.max(UI.Grow(), least))
    else
        want = math.min(want, UI.GrowMax())
    end
    -- no room to grow (combat, screen top): the peek rows go first, then the note line, then the usual cuts
    while peekN > 0 and h + UI.PeekHeight(peekN) > base + want + 0.5 do peekN = peekN - 1 end
    -- (a step that shrinks: the area keeps no empty room for peek rows that didn't fit)
    want = math.max(UI.MinGrow(small, reserve), math.min(want, math.ceil(h + UI.PeekHeight(peekN) - base)))
    if h > base + want + 0.5 and d.note then
        local nd = {}
        for k, v in pairs(d) do nd[k] = v end
        nd.note = nil
        d = nd
        h = ns.Rows.Set(r, d)
    end
    -- then the optional boxes (they come back when there is room again)
    if h > base + want + 0.5 and d.boxes and #d.boxes > 0 then
        local nd = {}
        for k, v in pairs(d) do nd[k] = v end
        nd.boxes, nd.boxMore = nil, nil
        d = nd
        h = ns.Rows.Set(r, d)
    end
    if h > base + want + 0.5 then
        d = FitBlock(d, base + want)
        ns.Rows.Set(r, d)
    end
    if want ~= UI.Grow() then
        UI.grow = want
        UI.Layout()
    end
    -- (2026-12-06, the user: "lets revome the next steps"): only the current step is drawn; the model keeps its
    -- next rows for the arrow's "point at the next step" and the self-checks. P5: the peek rows when they're on.
    UI.DrawPeek(m, peekN, blockPad + (r:GetHeight() or h))
    for i = peekN + 2, #UI.rows do UI.rows[i]:Hide() end
    UI.shownRows = 1 + peekN
    UI.nextLine:SetText("")
    -- chips and the progress bar
    if not small then DrawChips(m) end
    local frac = m.count > 0 and (m.index - 1) / m.count or 0
    UI.SetProgress(frac)
    UI.footer.text:SetText(ns.U.Fill(L().NAV_TEXT, { i = m.index, n = m.count, p = math.floor(frac * 100 + 0.5) }))
    -- the 3D view in its square (or not)
    if MV and MV.frame then ns.Errors.Call("model", MV.Update) end
    -- finished-a-step flash on the new top row
    if UI.lastId and UI.lastId ~= m.cur.id and UI.lastStep and ShownDone(m.top, UI.lastStep) then ns.Rows.Flash(UI.rows[1]) end
    UI.lastId, UI.lastStep = m.cur.id, m.cur
    if ns.Waypoint then ns.Waypoint.Set("step", m.cur) elseif ns.Arrow then ns.Arrow.SetTarget(m.cur) end
end

-- ------------------------------------------------------------------ step hover and clicks (v0.2 M3)
-- Left-click: point the arrow at the step's spot (the current step: back to the step itself).
-- Shift-click: the quest's link into the chat box the player has open (never sent).
-- Ctrl-click: the world map at the step's map (out of combat).
function UI.StepClick(step, current)
    if Co.Modifier("shift") then
        if step.quest then return Co.InsertQuestLink(step.quest) end
        return false
    end
    if Co.Modifier("ctrl") then
        if step.map then return Co.OpenMap(step.map) end
        return false
    end
    local WP = ns.Waypoint
    if not (WP and step.map and step.x and step.y) then return false end
    if current then WP.ClearManual() return true end
    local g = ns.Engine.Focused()
    return WP.Set("show", { map = step.map, x = step.x, y = step.y, r = step.r, title = g and g:Top():Text(step) })
end

-- A left-click on a window row. P5: a plain click on a peek row makes that step the current one (undo-able).
-- Q15: a Shift / Ctrl click that can't work (no quest, no chat box open, no map, in a fight) flashes the row once.
function UI.RowClick(row)
    local step = row.step
    if not step then return false end
    local shift, ctrl = Co.Modifier("shift"), Co.Modifier("ctrl")
    if not row.current and not shift and not ctrl then
        return ns.Engine.SetCurrent(step.id)
    end
    local worked = UI.StepClick(step, row.current)
    if worked == false and (shift or ctrl) then
        UI.cantFlashes = (UI.cantFlashes or 0) + 1
        ns.Rows.Flash(row)
    end
    return worked
end

-- The hover lines, in a fixed order: quest, place, why it's grey / waiting, then what clicks do.
-- `before(lines)` (optional) adds lines between the facts and the click lines (the current step's note and
-- on-the-way goals: step text polish 2, ui-check item 3).
function UI.StepLines(step, rightText, before, peek)
    local lines = {}
    if step.quest and ns.Names then
        local name = ns.Names.Quest(step.quest)
        if name then lines[#lines + 1] = name end
    end
    if step.map and step.x and step.y then
        local where = ("%.1f, %.1f"):format(step.x * 100, step.y * 100)
        local zone = Co.MapName(step.map)
        lines[#lines + 1] = zone and (zone .. " " .. where) or where
    end
    if step.minLevel then lines[#lines + 1] = ns.U.Fill(L().TIP_STEP_LEVEL, { level = step.minLevel }) end
    if rightText then lines[#lines + 1] = rightText end
    if step.flags and step.flags.optional then lines[#lines + 1] = L().TIP_STEP_OPTIONAL end
    if before then before(lines) end
    -- (P5: a peek row's click makes it the current step)
    if peek then
        lines[#lines + 1] = L().TIP_PEEK_CLICK
    elseif step.map and step.x and step.y then
        lines[#lines + 1] = L().PIN_CLICK
    end
    if step.quest then lines[#lines + 1] = L().TIP_STEP_SHIFT end
    -- (Q15: the map can't open in a fight, so the Ctrl line leaves the tooltip then)
    if step.map and not Co.InCombat() then lines[#lines + 1] = L().TIP_STEP_CTRL end
    lines[#lines + 1] = L().TIP_STEP_RIGHT
    return lines
end

-- The current step's background goals for its tooltip, appended to `lines`: grouped by quest in route order, a
-- heading per quest (ONWAY_HEAD, or ONWAY_HEAD_PLAIN for goals without a quest), each goal indented under it,
-- and ONWAY_WHY once at the end. Optional steps are not listed (they have their own box).
function UI.OnWayTip(top, step, lines)
    local groups, byKey = {}, {}
    for _, b in ipairs(top:Background()) do
        if b ~= step and not (b.flags and b.flags.optional) then
            local key = b.quest or false
            local grp = byKey[key]
            if not grp then
                grp = { quest = b.quest, texts = {} }
                byKey[key] = grp
                groups[#groups + 1] = grp
            end
            grp.texts[#grp.texts + 1] = top:Text(b)
        end
    end
    if #groups == 0 then return lines end
    -- (step text polish 2: one spacer line first - K.Tooltip drops "" - the headings in the tooltip's white, the
    -- goals dim, and a goal's trailing " for <quest>" left out under a heading that already names that quest)
    lines[#lines + 1] = " "
    for _, grp in ipairs(groups) do
        local name = grp.quest and ns.Names and ns.Names.Quest(grp.quest)
        local named = type(name) == "string" and name ~= ""
        if named then
            lines[#lines + 1] = Th.Wrap("text", ns.U.Fill(L().ONWAY_HEAD, { quest = Th.Wrap("quest", name) }))
        else
            lines[#lines + 1] = Th.Wrap("text", L().ONWAY_HEAD_PLAIN)
        end
        for _, t in ipairs(grp.texts) do
            t = tostring(t)
            if named then
                local tail = " for " .. name
                if #t > #tail and t:sub(-#tail) == tail then t = t:sub(1, -#tail - 1) end
            end
            lines[#lines + 1] = "   - " .. t
        end
    end
    lines[#lines + 1] = Th.Wrap("note", L().ONWAY_WHY)
    return lines
end

function UI.StepTip(row)
    local step = row.step
    local g = ns.Engine.Focused()
    -- (beta.12: no item pictures in tooltips; no icons inside text)
    local title = g and g:Top():Text(step) or step.id
    local lines = UI.StepLines(step, row.rightText, function(lines)
        UI.InfoTip(step, lines)
        -- the note line was cut ("..."): its full text here (beta.8 step notes)
        if row.current and row.noteCut and type(step.why) == "string" then
            lines[#lines + 1] = Th.Wrap("note", step.why)
        end
        -- the current step: its "on the way" goals, one heading per quest ("Optional, for <quest>:") with its
        -- goals under it, then one grey line saying why; above the click lines (step text polish 2)
        if row.current and g then
            UI.OnWayTip(g:Top(), step, lines)
        end
    end, not row.current)
    K.Tooltip(row, title, lines)
end

-- ------------------------------------------------------------------ menus
-- The right-click menu of a step row (v0.2 M3). Everything goes through the engine / arbiter (undo-able).
function UI.StepMenu(step)
    local E, WP = ns.Engine, ns.Waypoint
    local items = {
        { text = L().MENU_STEP_SKIP, fn = function() E.Skip(step.id) end },
    }
    -- ("Make current" only for a step that isn't the current one already: since 2026-12-06 the window shows only the
    -- current step, so its menu never needs it; kept for any other caller)
    local g0 = E.Focused()
    local cur0 = g0 and g0:Top():Current()
    if not (cur0 and cur0.id == step.id) then
        items[#items + 1] = { text = L().MENU_STEP_CURRENT, fn = function() E.SetCurrent(step.id) end }
    end
    if step.quest then
        items[#items + 1] = { text = L().MENU_STEP_NOTDOING, fn = function() E.NotDoing(step.quest) end }
    end
    if WP and step.map and step.x and step.y then
        items[#items + 1] = { text = L().MENU_STEP_POINT, fn = function()
            local g = E.Focused()
            WP.Set("show", { map = step.map, x = step.x, y = step.y, r = step.r, title = g and g:Top():Text(step) })
        end }
        items[#items + 1] = { text = L().MENU_STEP_WAY, fn = function()
            local g = E.Focused()
            local line = WP.WayLine({ map = step.map, x = step.x, y = step.y, title = g and g:Top():Text(step) })
            if line and ns.Popups.Copy then ns.Popups.Copy(L().COPY_WAY, line) end
        end }
    end
    if WP and (WP.targets.show or WP.targets.external) then
        items[#items + 1] = { text = L().MENU_WAY_CLEAR, fn = function() WP.ClearManual() end }
    end
    -- basics batch: Q3 show the arrow again, P30 the quest's web link, P27 report this step, Q2 undo
    local link = step.quest and UI.WebLink(step.quest)
    if link and ns.Popups and ns.Popups.Copy then
        items[#items + 1] = { text = L().MENU_STEP_WEB, fn = function() ns.Popups.Copy(L().COPY_WEB, link) end }
    end
    if ns.HubReport and ns.Hub and ns.Hub.Available and ns.Hub.Available() then
        items[#items + 1] = { text = L().MENU_STEP_REPORT, fn = function() ns.HubReport.Open() end }
    end
    UI.UndoRow(items)
    return items
end

-- The bar menu (P5, basics batch): "Undo: <what>" while there is one, then "Coming up" with the next 5 steps
-- (click = jump there, undo-able), then "Done" with the steps behind (click = go back to one).
UI.COMING_MAX = 5
function UI.ChipItems()
    local items = {}
    local m = UI.model
    if not m or m.state ~= "guide" then return items end
    local top = m.top
    UI.UndoRow(items)
    local coming = Upcoming(top, m.cur, UI.COMING_MAX)
    if #coming > 0 then
        items[#items + 1] = { text = L().MENU_BAR_COMING, disabled = true, heading = true }
        for _, s in ipairs(coming) do
            local id = s.id
            local right = UI.UnderLevelText(top, s)
            local t = UI.PlainText(top:Text(s))
            if right then t = t .. "  (" .. right .. ")" end
            items[#items + 1] = { text = t, fn = function() ns.Engine.SetCurrent(id) end }
        end
    end
    local headAt = #items + 1
    local j = m.pos - 1
    local room = math.min(CHIP_MAX, 19 - #items)
    local done = 0
    while j >= 1 and done < room do
        local s = top:Step(j)
        if s and top:Applicable(s) then
            local id = s.id
            items[#items + 1] = { text = top:Text(s), checked = ShownDone(top, s), fn = function() ns.Engine.SetCurrent(id) end }
            done = done + 1
        end
        j = j - 1
    end
    if done > 0 and headAt > 1 then
        table.insert(items, headAt, { text = L().MENU_BAR_DONE, disabled = true, heading = true })
    end
    return items
end

-- A text without colour codes, links and texture codes (menu rows, labels).
function UI.PlainText(t)
    t = tostring(t or "")
    return (t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""))
end

-- Q2: "Undo: <what>" at the top of a menu while the undo stack isn't empty (B's E.UndoLabel; guarded).
function UI.UndoRow(items)
    local E = ns.Engine
    local label = E.UndoLabel and E.UndoLabel()
    if label then
        items[#items + 1] = { text = ns.U.Fill(L().MENU_UNDO, { what = label }), fn = function()
            if not E.Undo() then ns.Print(L().UNDO_NONE) end
        end }
    end
    return items
end

-- P30: the quest's Wowhead Classic page for the copy box (tos 2026-12-10 item 6: plain link, no extra parameters,
-- only on the player's click); nil for quests outside the classic data (Forever-only quests have no page).
function UI.WebLink(q)
    if type(q) ~= "number" or not (ns.QuestLevels and ns.QuestLevels[q]) then return nil end
    return "https://www.wowhead.com/classic/quest=" .. q
end

-- (v0.2.9guide: horde 1-20"": no "Guide: <name>" rows any
-- more; guides are picked on the guide menu's Guides page only, reached by "Choose a guide" or a left-click.)

-- The tail both menus share: the arrow's click-through switch (a click-through arrow can't be right-clicked,
-- so it's here while it's on) and "Link with Gear Set" (only when Gear Set is loaded, v0.1.1).
local function TailRows(items)
    local gs = ns.GearSet and ns.GearSet.MenuItem()
    if gs then items[#items + 1] = gs end
end

-- The title bar's menu button: left = the guide menu (main window) open / closed, right = the drop-down (beta.11).
-- Without the guide menu: the drop-down on either click.
-- v0.2.9 fix: the left-click opens on the
-- Guides page, not on the page used last (a Settings page has no guides on it); open = close, as before.
function UI.MenuClick(btn, button)
    if button ~= "RightButton" and ns.Hub and ns.Hub.Available() then
        if ns.Menu.IsOpen() then ns.Menu.Close() end
        if ns.Hub.IsShown() then ns.Hub.Close() else ns.Hub.Open("guides") end
        return "hub"
    end
    if ns.Menu.IsOpen() then ns.Menu.Close() else ns.Menu.Open(btn, UI.MenuItems(), { right = true }) end
    return "menu"
end

-- The title menu (2026-11-25, main window plan): with the main window, a short list (the window has every
-- setting); without it (safe mode, feature "hub" off) the full list of switches below, so nothing is lost.
function UI.MenuItems()
    local S = ns.Settings
    if ns.Hub and ns.Hub.Available() then
        local items = {
            { text = L().MENU_GUIDES, fn = function() ns.Errors.Call("hub", UI.OpenGuides) end },
            { text = L().MENU_SETTINGS_MAIN, fn = function() ns.SettingsUI.Open() end },
            { text = L().MENU_REPORT, fn = function() ns.HubReport.Open() end },
            { text = L().MENU_SMALL, checked = S.Get("small"), fn = function() S.Set("small", not S.Get("small")) end },
            { text = L().MENU_LOCK, checked = S.Get("locked"), fn = function() S.Set("locked", not S.Get("locked")) end },
            { text = L().MENU_MODEL, checked = S.Get("modelViewer"),
                fn = function() S.Set("modelViewer", not S.Get("modelViewer")) end },
            -- (quiet mode: on the General page and the minimap button's menu)
            -- Q4 (basics batch): the arrow on / off here too
            { text = L().MENU_ARROW_ON, checked = S.Get("arrow"), fn = function() S.Set("arrow", not S.Get("arrow")) end },
        }
        TailRows(items)
        UI.UndoRow(items)
        return items
    end
    local items = {
        { text = L().MENU_SMALL, checked = S.Get("small"), fn = function() S.Set("small", not S.Get("small")) end },
        { text = L().MENU_LOCK, checked = S.Get("locked"), fn = function() S.Set("locked", not S.Get("locked")) end },
        { text = L().MENU_QUIET, checked = S.Get("quiet"), fn = function() S.Set("quiet", not S.Get("quiet")) end },
        { text = L().MENU_ARROW, checked = S.Get("arrow"), fn = function() S.Set("arrow", not S.Get("arrow")) end },
        { text = L().MENU_MODEL, checked = S.Get("modelViewer"),
            fn = function() S.Set("modelViewer", not S.Get("modelViewer")) end },
        { text = L().MENU_MOTION, checked = S.Get("reducedMotion"),
            fn = function() S.Set("reducedMotion", not S.Get("reducedMotion")) end },
        { text = L().MENU_MAPPINS, checked = S.Get("mapPins"), fn = function() S.Set("mapPins", not S.Get("mapPins")) end },
        { text = L().MENU_MINIPINS, checked = S.Get("minimapPins"),
            fn = function() S.Set("minimapPins", not S.Get("minimapPins")) end },
    }
    -- opacity: one row that steps 100 -> 80 -> 60 -> 40 % (v0.2 M4: was four rows; the settings panel
    -- has the slider)
    local steps, op = { 1, 0.8, 0.6, 0.4 }, S.Get("opacity")
    local nextOp = steps[1]
    for i, v in ipairs(steps) do if math.abs(op - v) < 0.01 then nextOp = steps[i % #steps + 1] end end
    items[#items + 1] = { text = ns.U.Fill(L().MENU_OPACITY, { n = math.floor(op * 100 + 0.5) }),
        fn = function() S.Set("opacity", nextOp) end }
    -- "use it now" reminder level: one row that steps through off / glow / text / sound (v0.2)
    local levels = { "off", "glow", "text", "sound" }
    local cur = S.Get("reminder")
    local nextLevel = levels[1]
    for i, v in ipairs(levels) do if v == cur then nextLevel = levels[i % #levels + 1] end end
    items[#items + 1] = { text = ns.U.Fill(L().MENU_REMINDER, { level = L()["REMINDER_" .. cur:upper()] or cur }),
        fn = function() S.Set("reminder", nextLevel) end }
    items[#items + 1] = { text = L().MENU_RESETPOS, fn = UI.ResetPos }
    -- v0.2 M5: Report a mistake (the Hub's Report page; About and What's new are next to it there)
    if not ns.safeMode then items[#items + 1] = { text = L().MENU_REPORT, fn = function() ns.HubReport.Open() end } end
    TailRows(items)
    -- language: on the Settings > General page and /aog lang; here only without the main window
    local lang = S.Get("lang")
    items[#items + 1] = { text = "English", checked = lang ~= "da",
        fn = function() ns.Locale.Switch("en") end }
    items[#items + 1] = { text = "Dansk", checked = lang == "da",
        fn = function() ns.Locale.Switch("da") end }
    return items
end

-- ------------------------------------------------------------------ show / hide
-- keep = true: don't remember it (the self-test opens and closes the window for a moment).
function UI.Show(keep)
    UI.Build()
    UI.frame:Show()
    ns.Jobs.SetUIShown(true)
    if not ns.safeMode and not keep then ns.Settings.Set("shown", true) end
    UI.Refresh()
    ns.Bus.Fire("WindowToggled")
end

function UI.Hide(keep)
    if not UI.frame then return end
    UI.frame:Hide()
    ns.Jobs.SetUIShown(false)
    ns.Menu.Close()
    if not ns.safeMode and not keep then
        ns.Settings.Set("shown", false)
        -- Q1: one chat line on the player's first close each session (how to get it back, and the keep-arrow switch)
        if not UI.closeTold then
            UI.closeTold = true
            ns.Print(L().CLOSE_TOLD)
        end
    end
    -- P9: with "keep the arrow when hidden" on, the player's own close keeps the step's arrow
    if UI.ArrowAllowed() then
        UI.KeepArrowStep()
    elseif ns.Arrow and ns.Arrow.source == "corpse" and ns.Compat.Ghost() then
        -- (2026-12-11, the user: "Always show as a ghost") the corpse arrow stays up (Arrow.HiddenWhy)
        ns.Arrow.Update()
    elseif ns.Arrow then
        ns.Arrow.SetTarget(nil)
    end
    ns.Bus.Fire("WindowToggled")
end

-- P9 (basics batch): may the arrow show? The window is shown, or the player hid it with keepArrow on (never while
-- it's kept away for "not on this character", a battleground, raid or dungeon; hidden in combat follows keepArrow).
function UI.ArrowAllowed()
    if UI.IsShown() then return true end
    if ns.safeMode or not ns.Settings.Get("keepArrow") then return false end
    local why = UI.suppressed
    return why == nil or why == "combat"
end

-- P9: while the window is hidden and the arrow kept, the waypoint arbiter still gets the current step (no redraw).
function UI.KeepArrowStep()
    if UI.IsShown() or not UI.ArrowAllowed() then return end
    local cur = ns.Engine.Current()
    if ns.Waypoint then
        if cur then ns.Waypoint.Set("step", cur) else ns.Waypoint.Clear("step") end
    elseif ns.Arrow then
        ns.Arrow.SetTarget(cur)
    end
end
local function KeepArrowSoon()
    if not UI.IsShown() then ns.Errors.Call("ui", UI.KeepArrowStep) end
end
ns.Bus.On("StepChanged", UI.KeepArrowStep, KeepArrowSoon, "ui", 72)
ns.Bus.On("QuestsChanged", UI.KeepArrowStep, KeepArrowSoon, "ui", 72)

function UI.Toggle()
    if UI.frame and UI.frame:IsShown() then UI.Hide() else UI.Show() end
end

function UI.IsShown() return UI.frame ~= nil and UI.frame:IsShown() end

-- ------------------------------------------------------------------ wiring
local function OnSettings(_, key)
    if not UI.frame then return end
    if key == "small" or key == "locked" or key == "width" or key == "lines" or key == "modelViewer" or key == "modelPos"
        or key == "modelScale" then
        UI.Layout()
        UI.Refresh()
        -- taller (the slider): the bottom row and grips stay on screen
        if (key == "lines" or key == "small") and not Co.InCombat() and ns.Overlay.KeepOnScreen(UI.frame) then UI.SavePos() end
    elseif key == "opacity" then
        UI.ApplyOpacity()
    elseif key == "reducedMotion" or key == "quiet" or key == "noteLine" or key == "itemIcons" or key == "distUnit"
        or key == "peek" or key == "questInfo" then
        UI.titleKey = nil   -- (distUnit: the title's distance width is measured again)
        UI.Refresh()
    end
end
ns.Bus.On("SettingsChanged", UI, OnSettings, "ui", 70)
ns.Bus.On("StepChanged", UI, function() UI.Refresh() end, "ui", 70)

-- v0.2.5 waits countdown, once a second while something counts: the same line -> only its time text changes;
-- a line that comes, goes or reads differently -> one redraw. Nothing at all while the window is hidden.
function UI.WaitTick()
    local f = UI.frame
    if not (f and f:IsShown() and UI.model and UI.model.state == "guide") then return end
    if ns.Bus.Pending("StepChanged") then return end
    local p = not UI.Small() and ns.Waits and ns.Waits.Parts() or nil
    local shape = p and (p.label .. (p.over and "|over" or "") .. (p.time and "|t" or "")) or nil
    local r = UI.rows[1]
    if shape == UI.waitShape then
        -- (a line cut for room in combat stays cut until the next redraw)
        if p and r and r.waitLine then r.waitLine.right:SetText(p.time or "") end
        UI.waitTicks = (UI.waitTicks or 0) + 1
        return
    end
    UI.Refresh()
end
ns.Bus.On("WaitsTick", UI, function() ns.Errors.Call("ui", UI.WaitTick) end, "ui", 70)
-- The end card / missing card: nil when right, else a reason (self-check "endcard" + offline tests): its button
-- shows when the parts say so, it and the line sit inside the window above the footer, the line above the button.
function UI.EndProblem()
    local m, f = UI.model, UI.frame
    if not (f and f:IsShown() and m and (m.state == "finished" or m.state == "missing")) then return nil end
    local _, label = UI.EndParts(m)
    if (label ~= nil) ~= UI.endButton:IsShown() then return "the end card button doesn't match its state" end
    local fb, ftop = f:GetBottom(), UI.footer:GetTop()
    -- (ui review #7: the state text too, and a notice line on the last row)
    local nl = UI.noticeLine
    local ntop = nl and nl:IsShown() and nl:GetTop()
    local ab = UI.area:GetBottom()
    for _, o in ipairs({ UI.stateText, UI.endLine, UI.endButton }) do
        if o:IsShown() then
            local b = o:GetBottom()
            if type(b) == "number" and type(fb) == "number" and b < fb - 0.5 then return "the end card runs out of the window" end
            if type(b) == "number" and type(ftop) == "number" and UI.footer:IsShown() and b < ftop - 0.5 then
                return "the end card runs into the footer"
            end
            if type(b) == "number" and type(ntop) == "number" and b < ntop - 0.5 then return "the notice line overlaps the end card" end
            if type(b) == "number" and type(ab) == "number" and UI.Small() and b < ab - 0.5 then
                return "the end card runs out of the small window's room"
            end
        end
    end
    if UI.stateText:IsShown() then
        local sb, lt = UI.stateText:GetBottom(), UI.endLine:IsShown() and UI.endLine:GetTop()
        if type(sb) == "number" and type(lt) == "number" and lt > sb + 0.5 then return "the end card line overlaps the state text" end
    end
    if UI.endLine:IsShown() and UI.endButton:IsShown() then
        local lb, bt = UI.endLine:GetBottom(), UI.endButton:GetTop()
        if type(lb) == "number" and type(bt) == "number" and bt > lb + 0.5 then return "the end card button overlaps its line" end
    end
    return nil
end
ns.SelfChecks[#ns.SelfChecks + 1] = { label = "endcard", fn = function(h)
    h.Count()
    local m = UI.model
    if not (m and (m.state == "finished" or m.state == "missing")) then h.Info("endcard: not shown") return end
    local p = UI.EndProblem()
    if p then h.Problem("endcard: " .. p) end
    local line, label = UI.EndParts(m)
    h.Info(("endcard: %s, line '%s', button %s"):format(m.state, tostring(line), tostring(label)))
end }
-- (a pack addon loaded / failed: the end card's and the missing card's state reads anew)
ns.Bus.On("PacksChanged", UI, function() if not ns.Bus.Pending("StepChanged") then UI.Refresh() end end, "ui", 71)
ns.Bus.On("NoticeChanged", UI, function() UI.Refresh() end, "ui", 70)
-- (perf: a StepChanged already waiting in this bus chain refreshes the window right after; no second redraw)
local function RefreshUnlessStep() if not ns.Bus.Pending("StepChanged") then UI.Refresh() end end
ns.Bus.On("QuestsChanged", UI, RefreshUnlessStep, "ui", 70)
ns.Bus.On("ItemsChanged", UI, RefreshUnlessStep, "ui", 70)
ns.Bus.On("NameReady", UI, function() UI.Refresh() end, "ui", 70)
-- level-up / XP (messy-play fix: "in 3 levels" and XP goals stayed old): one refresh per frame at most, and none
-- when a StepChanged in this chain redraws anyway (XP comes often while killing: perf)
function UI.RefreshSoon()
    if UI.soonQueued or not UI.frame then return end
    UI.soonQueued = true
    Co.After(0, function()
        UI.soonQueued = false
        if not ns.Bus.Pending("StepChanged") then ns.Errors.Call("ui", UI.Refresh) end
    end)
end
ns.Bus.On("LevelChanged", UI, function() UI.RefreshSoon() end, "ui", 70)
ns.Bus.On("XPChanged", UI, function() UI.RefreshSoon() end, "ui", 70)
ns.Bus.On("RestedChanged", UI, function() UI.RefreshSoon() end, "ui", 70)   -- P29
-- combat changes nothing in the window's look: every step stays shown, no fade (v0.2 fix)
-- (P13: "hide during fights" hides it at the fight's start and brings it back after, when it was open)
ns.Bus.On("CombatStarted", UI, function()
    UI.inCombat = true
    if UI.frame then UI.ApplyOpacity() UI.Refresh() end
    if ns.Settings.Get("hideInCombat") then ns.Errors.Call("ui", UI.CheckSuppressed) end
end, "ui", 70)
ns.Bus.On("CombatEnded", UI, function()
    UI.inCombat = false
    if UI.frame then UI.ApplyOpacity() UI.Refresh() end
    if UI.suppressed == "combat" or ns.Settings.Get("hideInCombat") then ns.Errors.Call("ui", UI.CheckSuppressed) end
end, "ui", 70)
-- v0.2 M4: high contrast / colour-blind / font size, and scale / screen changes (Theme\Overlay.lua)
ns.Bus.On("LookChanged", UI, function()
    if not UI.frame then return end
    UI.shadow = nil
    -- the one window is anchored by its bottom: a taller or shorter window (font size) grows / shrinks at the top
    UI.Layout()
    UI.ApplyOpacity()
    UI.Refresh()
end, "ui", 70)
-- (tester beta.7 #2: the new height is placed first, then Refresh caps the grow again under the screen top)
ns.Bus.On("ScaleChanged", UI, function()
    if not UI.frame then return end
    UI.Layout()
    UI.Refresh()
    if not Co.InCombat() and ns.Overlay.KeepOnScreen(UI.frame) then UI.SavePos() end
end, "ui", 70)

-- v0.2 M4: why the window stays away by itself: "char" (Use the guide on this character is off), "bg" /
-- "raid" (switched off there), or nil. The player's own show / hide (setting shown) is kept as it is.
function UI.Suppressed()
    local S = ns.Settings
    if not S.Get("useOnChar") then return "char" end
    local kind = Co.InstanceType()
    if (kind == "pvp" or kind == "arena") and S.Get("offInBG") then return "bg" end
    if kind == "raid" and S.Get("offInRaid") then return "raid" end
    -- P13 (basics batch): dungeons (5-man instances) and fights, when the player switched them on
    if kind == "party" and S.Get("hideInDungeons") then return "dungeon" end
    if S.Get("hideInCombat") and (UI.inCombat or Co.InCombat()) then return "combat" end
    return nil
end

-- Hides the window while it's suppressed and brings it back after (only when it was open before).
function UI.CheckSuppressed()
    local why = UI.Suppressed()
    UI.suppressed = why
    if why then
        if UI.IsShown() then UI.Hide(true) end
    elseif ns.Settings.Get("shown") and not UI.IsShown() then
        UI.Show(true)
    end
end

-- After login: open the window if it was open last time (default: open).
ns.Bus.On("Login", UI, function()
    UI.suppressed = UI.Suppressed()
    if ns.Settings.Get("shown") and not UI.suppressed then UI.Show() end
end, "ui", 80)
ns.Bus.On("ZoneChanged", UI, function() ns.Errors.Call("ui", UI.CheckSuppressed) end, "ui", 70)
ns.Bus.On("SettingsChanged", UI.Suppressed, function(_, key)
    if key == "useOnChar" or key == "offInBG" or key == "offInRaid" or key == "hideInCombat" or key == "hideInDungeons" then
        UI.CheckSuppressed()
    elseif key == "keepArrow" and not UI.IsShown() then
        if UI.ArrowAllowed() then UI.KeepArrowStep() elseif ns.Waypoint then ns.Waypoint.Clear("step")
        elseif ns.Arrow then ns.Arrow.SetTarget(nil) end
    end
end, "ui", 71)

-- The step block's state: nil when right (or not judged now), else a short reason. Self-test "stepblock" + the
-- offline tests: the current step is shown on top, inside the window, nothing under it reaches into it, its text
-- ends above its sub / goal lines, the goal lines start under the 3D view, the button row has room above the top.
function UI.BlockProblem()
    local m, r, f = UI.model, UI.rows[1], UI.frame
    if not (f and f:IsShown() and m and m.state == "guide") then return nil end
    if not (r and r:IsShown()) then return "the current step isn't shown" end
    if not (r.step and m.cur and r.step.id == m.cur.id) then return "the block doesn't hold the current step" end
    local ft, fb, fl, frr = f:GetTop(), f:GetBottom(), f:GetLeft(), f:GetRight()
    local rt, rb, rl, rr = r:GetTop(), r:GetBottom(), r:GetLeft(), r:GetRight()
    if not (ft and fb and fl and frr and rt and rb and rl and rr) then return nil end
    if rt > ft - Th.Size("title") + 0.5 or rb < fb - 0.5 or rl < fl - 0.5 or rr > frr + 0.5 then
        return "the current step sticks out of the window"
    end
    -- nothing under the block reaches into it (the next steps, the divider, the notice, the chips, the bar)
    local function Under(o)
        local t = o and o:IsShown() and o:GetTop()
        return type(t) ~= "number" or t <= rb + 0.5
    end
    for _, o in ipairs({ { UI.rows[2], "next row" }, { UI.divider, "divider" }, { UI.noticeLine, "notice" },
        { UI.chips, "chips" }, { UI.footer, "footer" } }) do
        if not Under(o[1]) then
            return ("something overlaps the step block (%s top %.1f, block bottom %.1f)"):format(o[2], o[1]:GetTop(), rb)
        end
    end
    -- the text fits its line(s): it ends above the first sub / goal line
    local s1 = r.subs and r.subs[1]
    local ln = r.lines and r.lines[1]
    local tb = r.text:GetBottom()
    local lt = (s1 and s1.text:IsShown() and s1.text:GetTop()) or (ln and ln.text:IsShown() and ln.text:GetTop())
    if type(tb) == "number" and type(lt) == "number" and tb < lt - 0.5 then
        return "the current step's text runs into its goal lines"
    end
    -- finished goals: one fold line at most; closed = no finished goal on a line of its own (unless it just finished)
    local folds, loose = 0, 0
    for _, l in ipairs(r.lines or {}) do
        if l.text:IsShown() then
            if l.fold then folds = folds + 1
            elseif l.done.base:IsShown() and (l.indent or 0) == 0 then loose = loose + 1 end
        end
    end
    if folds > 1 then return "more than one done line" end
    -- step note (beta.15: right under the step text, above the goals): inside the block, only on the current step
    local nt = r.note and r.note[1]
    local noteShown = {}
    for _, fs in ipairs(r.note or {}) do if fs:IsShown() then noteShown[#noteShown + 1] = fs end end
    if nt and nt:IsShown() then
        local nb = noteShown[#noteShown]:GetBottom()
        if type(nb) == "number" and nb < rb - 0.5 then return "the note line runs out of the step block" end
        local first = ln and ln.text:IsShown() and ln
        local gt, tb2 = first and first.text:GetTop(), r.text:GetBottom()
        if type(gt) == "number" and type(nb) == "number" and nb < gt - 0.5 then return "the note line overlaps the goals" end
        local ntop = nt:GetTop()
        if type(tb2) == "number" and type(ntop) == "number" and ntop > tb2 + 0.5 then return "the note line overlaps the step text" end
    end
    for i = 2, #UI.rows do
        local o = UI.rows[i]
        if o and o:IsShown() and o.note and o.note[1]:IsShown() then return "a next step shows a note line" end
    end
    -- beta.14: the coordinates sit in the title, never again on a line under the step
    local pl = UI.model and UI.model.place
    if pl and pl.coords then
        for _, s in ipairs(r.subs or {}) do
            if s.text:IsShown() and (s.text:GetText() or ""):find(pl.coords, 1, true) then return "the place line still shows under the step" end
        end
        if not UI.Small() and not (UI.titleText or ""):find(pl.coords, 1, true) and (UI.title.title:GetWidth() or 0) > 200 then
            return "the title has no coordinates"
        end
    end
    if (UI.foldCount or 0) > 0 and folds == 0 and loose > 0 and not UI.Small() then return "finished goals aren't folded" end
    -- with the 3D view: goal lines start under its square, the text right of it
    local MV = ns.ModelView
    local v = MV and MV.frame
    if r.lean and v and v:IsShown() and v:GetParent() == f then
        local vb, vr = v:GetBottom(), v:GetRight()
        local gt = ln and ln.text:IsShown() and ln.text:GetTop()
        if type(gt) == "number" and type(vb) == "number" and gt > vb + 0.5 then return "a goal line runs beside the 3D view" end
        local tl = r.text:GetLeft()
        if type(tl) == "number" and type(vr) == "number" and tl < vr - 0.5 then return "the step text runs under the 3D view" end
        -- the note: a line beside the view stays right of it; a line under it starts at the goal text column
        -- (beta.14 bug: pushed right). (rl = the row's left, from the top of this check)
        for _, fs in ipairs(noteShown) do
            local nl, ntp = fs:GetLeft(), fs:GetTop()
            if type(nl) == "number" and type(ntp) == "number" and type(vb) == "number" and type(vr) == "number" then
                if ns.Rows.BesideView(r, rt - ntp) then
                    if nl < vr - 0.5 then return "a note line runs into the 3D view" end
                else
                    if ntp > vb + 0.5 then return "a note line under the 3D view starts beside it" end
                    if math.abs(nl - (rl + ns.Rows.GoalX(r) + Th.Size("tile") + 5)) > 0.6 then
                        return "the note under the 3D view is pushed right"
                    end
                end
            end
        end
    end
    return UI.NextProblem()
end
UI.NowProblem = UI.BlockProblem

-- The next steps (4h): one line each, a framed tag, the target ends before the coords, fading, hairlines.
function UI.NextProblem()
    local prevA
    for i = 2, #UI.rows do
        local r = UI.rows[i]
        if r:IsShown() and r.tagged and not UI.Small() then
            if math.abs((r:GetHeight() or 0) - Th.LineHeight("step")) > 0.5 then return "next step " .. (i - 1) .. " isn't one line" end
            if not (r.tag and r.tag.text:IsShown() and r.tag.edges[1]:IsShown()) then return "next step " .. (i - 1) .. " has no tag" end
            local tr, tl = r.text:GetLeft(), r.tag.text:GetRight()
            if type(tr) == "number" and type(tl) == "number" and tr < tl - 0.5 then return "a next step's target runs into its tag" end
            local te = (r.text:GetLeft() or 0) + (r.text:GetStringWidth() or 0)
            local rl = (r.right:GetText() or "") ~= "" and r.right:GetRight() and (r.right:GetRight() - (r.right:GetStringWidth() or 0))
            if type(rl) == "number" and te > rl - 2 then return "a next step's target runs into its coords" end
            local a = select(4, r.text:GetTextColor())
            if prevA and a and a > prevA + 0.01 then return "the next steps don't fade" end
            prevA = a
            if i > 2 and not r.sep:IsShown() then return "no line between the next steps" end
        end
    end
    return nil
end
ns.SelfChecks[#ns.SelfChecks + 1] = { label = "stepblock", fn = function(h)
    h.Count()
    local bad = UI.BlockProblem()
    if bad then h.Problem("stepblock: " .. bad) end
    -- every theme has the keys a theme needs (Theme.REQUIRED)
    for name in pairs(Th.themes) do
        local miss = Th.MissingKeys(name)
        if #miss > 0 then h.Problem(("theme %s lacks %s"):format(name, table.concat(miss, ", ", 1, math.min(3, #miss)))) end
    end
    -- beta.13 equal tags: every shown next-step tag with a short verb has the common width, the targets one x
    local R = ns.Rows
    local std, x0, n = nil, nil, 0
    for _, row in ipairs(UI.rows or {}) do
        local tg = row.tag
        if row:IsShown() and row.tagged and tg and tg.text:IsShown() and #(tg.text:GetText() or "") <= R.TAG_STD_LEN then
            std = std or R.TagWidth(tg.text)
            local w = tg.text:GetWidth() or 0
            local _, _, _, tx = row.text:GetPoint(1)
            if math.abs(w - std) > 0.5 then h.Problem(("tags: %q is %.1f wide, not %.1f"):format(tg.text:GetText() or "", w, std)) end
            x0 = x0 or tx
            if tx and x0 and math.abs(tx - x0) > 0.5 then h.Problem("tags: the targets don't line up") end
            n = n + 1
        end
    end
    if std then h.Info(("tags: %d next lines, box %d px"):format(n, std)) end
    -- beta.13 flush window: clamped, no margin, the button row on screen and off the window
    local f = UI.frame
    if f then
        if not f:IsClampedToScreen() then h.Problem("window: not clamped to the screen") end
        if f.GetClampRectInsets then
            local l, r, t, b = f:GetClampRectInsets()
            if (l or 0) ~= 0 or (r or 0) ~= 0 or (t or 0) ~= 0 or (b or 0) ~= 0 then
                h.Problem(("window: clamp margin %s,%s,%s,%s (should be 0)"):format(tostring(l), tostring(r), tostring(t), tostring(b)))
            end
        end
        local SB = ns.StepButton
        if f:IsShown() and SB and SB.frame and SB.frame:IsShown() then
            local off = SB.Misplaced()
            if off then h.Problem("window: item button " .. off) end
        end
    end
end }

-- Travel side goals: every theme knows the three side icons and their colours; the current step's side lines
-- (when its quests are in the log) each carry a count or our text, and an open one shows its icon.
ns.SelfChecks[#ns.SelfChecks + 1] = { label = "side goals", fn = function(h)
    h.Count()
    for name in pairs(Th.themes) do
        for _, kind in pairs(ns.Rows.SIDE_BADGE) do
            local b = K.BADGE[kind]
            if Th.Raw("color." .. b[2], name) == nil then h.Problem("side goals: theme " .. name .. " lacks color." .. b[2]) end
            if not ns.Media.Get(Th.Raw("slot." .. b[1], name) or b[1]) then h.Problem("side goals: no art for " .. b[1]) end
        end
    end
    local m = UI.model
    local row = UI.rows and UI.rows[1]
    if not (m and m.state == "guide" and m.rows and m.rows[1] and row and row:IsShown()) then return end
    local n = 0
    for i, g in ipairs(m.rows[1].goals or {}) do
        if g.side then
            n = n + 1
            if type(g.text) ~= "string" or g.text == "" then h.Problem("side goals: line " .. i .. " has no text") end
        end
        if g.more and n ~= UI.SIDE_MAX then h.Problem("side goals: \"more\" line after " .. n .. " lines") end
    end
    -- every open side goal as drawn has its icon. The drawn list (row.drawnGoals), not the model's: finished goals
    -- fold into one "n done" line on top and a cut window drops the last ones, so model goal i isn't line i
    -- (messy-play fix, 2026-12-05); goal i sits on line i + row.lineOff (a waits countdown line comes first)
    for i, g in ipairs(row.drawnGoals or m.rows[1].goals or {}) do
        local ln = row.lines and row.lines[i + (row.lineOff or 0)]
        -- (the kind tile, or the item's picture in its place: messy-play fix)
        -- (a line the small window leaves out, text hidden, needs no icon: messy-play fix, 2026-11-29)
        if g.side and ln and g.kind and not g.done and not ln.pin:IsShown() and not (ln.icon and ln.icon:IsShown())
            and not (ln.text and not ln.text:IsShown()) then
            h.Problem("side goals: line " .. i .. " has no icon")
        end
    end
    h.Info("side goals: " .. n .. " shown")
    -- (step-text review) the step tooltip's on-the-way part: a heading first, the why line last, never a bare list
    local g = ns.Engine.Focused and ns.Engine.Focused()
    local top = g and g:Top()
    local cur = top and top:Current()
    if cur then
        local tl = UI.OnWayTip(top, cur, {})
        -- (step text polish 2: a spacer line " " comes first)
        if tl[1] == " " then table.remove(tl, 1) end
        if #tl > 0 then
            if not (tl[1]:find((L().ONWAY_HEAD_PLAIN:gsub(":$", "")), 1, true) or tl[1]:find((L().ONWAY_HEAD:gsub("{quest}.*", "")), 1, true)) then
                h.Problem("side goals: tooltip has no heading: " .. tostring(tl[1]))
            end
            if not tl[#tl]:find(L().ONWAY_WHY, 1, true) then h.Problem("side goals: tooltip has no why line") end
        end
        h.Info("side goals: tooltip " .. #tl .. " lines")
    end
end }

-- a bare /aog opens the main window on the page used last; without it
-- (safe mode, feature "hub" off) it shows or hides the guide window as before. /aog show always does that.
ns.Slash.SetDefault(function()
    if ns.Hub and ns.Hub.Available() then ns.Hub.Open() else UI.Toggle() end
end)
ns.Slash.Add("show", function() UI.Toggle() end, "HELP_SHOW", { main = true })
ns.Slash.Add("resetpos", function() UI.ResetPos() end, "HELP_RESETPOS")
