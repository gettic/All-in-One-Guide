-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The target button (the one window, Part B): one secure button above the window that targets the mob the current
-- step names, when the player presses it. The tos check (plans\guide-window-look\tos-target.md) allows it with
-- these conditions, all kept here and checked by the self-test:
--   1. the macro is exactly one line "/targetexact <name>" (no other command, no cycling, one name)
--   2. the name is cleaned (no ; [ ] or line breaks, at most TB.MAX characters)
--   3. the name comes only from static data for the current step (Data\MobNames.lua by the step's mob id, or
--      Data\QuestMobs.lua by its quest when the step names no mob); never
--      from units, nameplates, the combat log or "nearest"
--   4. only the player's press targets (a SecureActionButtonTemplate, type "macro"); the addon never clicks it
--   5. macro text, show / hide and position change only out of combat (ns.CombatQueue "targetbutton"); in combat
--      it keeps the last mob
--   6. only on English clients (enUS / enGB): the names are English
--   7. creature names only (MobNames holds creature_template names; never a player's)
-- /targetexact: Forever's UI source (1.60.1) Blizzard_ChatFrameBase\Shared\SlashCommands.lua; type "macro" +
-- "macrotext": Blizzard_FrameXML\SecureTemplates.lua SECURE_ACTIONS.macro.
-- Named AllinOneGuideTargetButton so a key binding can click it (Bindings.xml).
-- Moon marker (plans\target-moon\plan.md, tos plans\target-moon\tos.md; the user: "bouth solo and grupe on by
-- default"): an optional fixed second line "/tm [exists,harm,nodead] ~N" (",nogroup" when "mark in groups" is
-- off). Blizzard's /tm "~N" never puts N on a unit that has any marker; N on a new unit takes it off the old one.
-- The addon never calls SetRaidTarget / GetRaidTargetIndex itself. "Tagged by someone else": read only, the
-- player's own target, UnitIsTapDenied through Co.IsTrue; never picks another mob by itself.
--   ns.TargetButton.Update(replace), .NameFor(step), .Clean(name), .Macro(name), .Wanted(), .Problem(),
--   .Marker(), .MarkLine(), .Tapped(), .TapLines(step)
local _, ns = ...
local Th, K, Co = ns.Theme, ns.UIKit, ns.Compat
local CQ = ns.CombatQueue
local TB = { NAME = "AllinOneGuideTargetButton", MAX = 60, LOCALES = { enUS = true, enGB = true }, name = nil, want = nil,
    tapped = false }
ns.TargetButton = TB

-- The setting's choice -> the game's marker index (0 = off).
TB.MARKERS = { off = 0, star = 1, circle = 2, diamond = 3, triangle = 4, moon = 5, square = 6, cross = 7, skull = 8 }
TB.MARK_ICON = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_"   -- built-in game texture, by name (+ 1..8)

-- The marker index the setting asks for (0 = off).
function TB.Marker()
    local v = ns.Settings.Get("targetMarker")
    local n = TB.MARKERS[v]
    if type(n) ~= "number" then n = TB.MARKERS.moon end
    return n
end

-- The fixed /tm line for marker n (1-8) and the group setting, or nil when off.
function TB.MarkLine(n, groups)
    if type(n) ~= "number" or n < 1 or n > 8 or n % 1 ~= 0 then return nil end
    return ("/tm [exists,harm,nodead%s] ~%d"):format(groups and "" or ",nogroup", n)
end

-- Condition 2: the cleaned name, or nil when nothing usable is left.
function TB.Clean(name)
    if type(name) ~= "string" then return nil end
    name = name:gsub("[;%[%]\r\n%c]", ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" or #name > TB.MAX then return nil end
    return name
end

-- Condition 1: the /targetexact line, plus the fixed marker line when the marker is on.
function TB.Macro(name)
    name = TB.Clean(name)
    if not name then return nil end
    local mark = TB.MarkLine(TB.Marker(), ns.Settings.Get("targetMarkGroup") ~= false)
    return "/targetexact " .. name .. (mark and ("\n" .. mark) or "")
end

-- Condition 6: English clients only.
function TB.Allowed()
    return TB.LOCALES[Co.Locale() or ""] == true
end

-- Conditions 3 and 7: the mob of the current step (a kill / loot step's mob, or its targetNpc) from the static
-- name table, or nil.
function TB.NameFor(step)
    if type(step) ~= "table" then return nil end
    local names = ns.MobNames
    if type(names) ~= "table" then return nil end
    local id = tonumber(step.targetNpc)
    if not id and step.type == "objective" then id = tonumber(step.npc) end
    if id then return TB.Clean(names[id] or TB.QuestMobName(id)) end
    -- v0.2.8 (the user: "for step 4 ... there is no marking button!"): an objective step that names no mob gets the
    -- quest's own mob from static data (Data\QuestMobs.lua, generated from cmangos): one name, the first kill
    -- objective not done yet, else the first mob. Still one "/targetexact" line (condition 1), no cycling.
    local mobs = ns.ModelView and ns.ModelView.MobsFor and ns.ModelView.MobsFor(step)
    if not mobs then return nil end
    local pick = mobs[TB.OpenKill(step.quest) or 1] or mobs[1]
    return TB.Clean(names[pick] or TB.QuestMobName(pick))
end

-- The English creature name from Data\QuestMobs.lua's info table, or nil.
function TB.QuestMobName(id)
    local info = ns.QuestMobInfo and ns.QuestMobInfo[id]
    local name = info and info[2]
    return type(name) == "string" and name ~= "" and name or nil
end

-- The index (among the quest's kill objectives, in the game's order = the quest's creature order) of the first one
-- not finished, or nil when the game gives no kill objectives.
function TB.OpenKill(quest)
    local list = quest and Co.Objectives(quest)
    if type(list) ~= "table" then return nil end
    local k = 0
    for _, o in ipairs(list) do
        if type(o) == "table" and o.type == "monster" then
            k = k + 1
            if not o.finished then return k end
        end
    end
    return nil
end

-- The name the button should have now (nil = hidden).
function TB.Wanted()
    if not (ns.Settings.Get("targetButton") and TB.Allowed() and ns.Feature.IsOn("targetbutton")) or ns.safeMode then
        return nil
    end
    if not (ns.UI and ns.UI.IsShown and ns.UI.IsShown()) or ns.UI.Small() then return nil end
    return TB.NameFor(ns.Engine.Current())
end

local function Build()
    local CreateFrame = _G.CreateFrame
    local SB = ns.StepButton
    local size = SB.SIZE
    local b = CreateFrame("Button", TB.NAME, Co.fn.UIParent, "SecureActionButtonTemplate")
    b:SetSize(size, size)
    b:SetClampedToScreen(true)
    SB.Clicks(b)   -- up and down (beta.11 fix: ActionButtonUseKeyDown acts on the down click; see StepButton.CLICKS)
    b:SetAttribute("type", "macro")
    b:Hide()
    b.bg = K.Fill(b, "BACKGROUND", "targetBg")
    b.bg:SetAllPoints()
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(size - 8, size - 8)
    b.icon:SetPoint("CENTER")
    Th.Glyph(b.icon, Th.Has("slot.btn.target") and "btn.target" or "state.none")
    b.icon:SetVertexColor(Th.Color("target"))
    b.border = b:CreateTexture(nil, "BORDER")
    b.border:SetSize(52, 52)
    b.border:SetPoint("CENTER")
    Th.Glyph(b.border, Th.Has("slot.frame.button") and "frame.button" or "frame.stepbutton")
    b.border:SetVertexColor(Th.Color("stepFrame"))
    b.key = K.Text(b, "buttonText", "counter", "LEFT")
    b.key:SetPoint("TOPLEFT", 3, -3)
    b.wait = b:CreateTexture(nil, "OVERLAY")
    b.wait:SetSize(16, 16)
    b.wait:SetPoint("CENTER", b, "TOPRIGHT", -2, -2)
    Th.Glyph(b.wait, "state.wait")
    b.wait:SetVertexColor(Th.Color("wait"))
    b.wait:Hide()
    -- the marker the press puts on (the game's own marker icon), bottom right; hidden when the marker is off
    -- (ui look check: 16 px with a thin dark outline for contrast, the same icon in black 2 px bigger behind it;
    -- centre 9 px in from the corner keeps both inside the ring)
    b.markShadow = b:CreateTexture(nil, "OVERLAY", nil, 1)
    b.markShadow:SetSize(18, 18)
    b.markShadow:SetPoint("CENTER", b, "BOTTOMRIGHT", -9, 9)
    b.markShadow:SetVertexColor(0, 0, 0, 0.85)
    b.markShadow:Hide()
    b.mark = b:CreateTexture(nil, "OVERLAY", nil, 2)
    b.mark:SetSize(16, 16)
    b.mark:SetPoint("CENTER", b, "BOTTOMRIGHT", -9, 9)   -- inside the ring
    b.mark:Hide()
    -- look only: the crosshair turns white on hover
    b:SetScript("OnEnter", function(self)
        self.icon:SetVertexColor(Th.Color("white"))
        ns.Errors.Call("targetbutton", TB.Tooltip, self)
    end)
    b:SetScript("OnLeave", function(self)
        self.icon:SetVertexColor(Th.Color("target"))
        K.HideTooltip()
    end)
    TB.frame = b
    return b
end

function TB.Tooltip(owner)
    local tip = Co.Tooltip()
    if not tip or not TB.name then return end
    tip:SetOwner(owner, "ANCHOR_RIGHT")
    tip:SetText(ns.U.Fill(ns.L.TIP_TARGET, { name = TB.name }), Th.Color("target"))
    tip:AddLine(ns.L.TIP_TARGET_HINT, Th.Color("counter"))
    local n = TB.mark or 0
    if n > 0 then
        local key
        for k, v in pairs(TB.MARKERS) do if v == n then key = k end end
        local label = key and ns.L["CHOICE_MARK_" .. key:upper()] or tostring(n)
        tip:AddLine(ns.U.Fill(ns.L.TIP_TARGET_MARK, { marker = label }), Th.Color("counter"))
    end
    tip:Show()
end

-- Look only (safe in combat): the hourglass while a change waits, the key.
function TB.Look()
    local b = TB.frame
    if not b then return end
    b.wait:SetShown(CQ.Pending("targetbutton"))
    b.key:SetText(Co.BindingKey("CLICK " .. TB.NAME .. ":LeftButton") or "")
end

-- Its spot in the row above the window: always the first (beta.8, the user: the item button goes "to the other side
-- of target"); the item button follows it (StepButton.SpotIndex / FollowTarget).
function TB.Spot() return 1 end

-- Secure part: macro text, place, shown. Only ever called through the combat queue (condition 5).
local function Apply(name)
    local b = TB.frame or Build()
    local macro = TB.Macro(name)
    TB.name = macro and TB.Clean(name) or nil
    TB.mark = macro and macro:find("\n/tm ", 1, true) and TB.Marker() or 0
    if TB.mark > 0 then
        b.mark:SetTexture(TB.MARK_ICON .. TB.mark)
        b.markShadow:SetTexture(TB.MARK_ICON .. TB.mark)
        b.mark:Show()
        b.markShadow:Show()
    else
        b.mark:Hide()
        b.markShadow:Hide()
    end
    if macro then
        b:SetAttribute("macrotext", macro)
        local x, y, s = ns.StepButton.Spot(TB.Spot())
        b:SetScale(s)
        ns.StepButton.Raise(b)
        b:ClearAllPoints()
        if x then
            b:SetPoint("TOPLEFT", Co.fn.UIParent, "BOTTOMLEFT", x, y)
        else
            b:SetPoint("CENTER", Co.fn.UIParent, "CENTER", -150 / s, 0)
        end
        b:Show()
    else
        b:SetAttribute("macrotext", nil)
        b:Hide()
    end
    TB.Look()
    TB.CheckTap()   -- another mob (or hidden): the warning follows
    -- the item button sits right of this one, or takes spot 1 when this one hides (its own combat queue key)
    if ns.StepButton and ns.StepButton.FollowTarget then ns.StepButton.FollowTarget() end
end

-- Follows the current step (out of combat at once, else after combat; the last wish wins). Never targets
-- anything itself (condition 4).
function TB.Update(replace)
    local name = TB.Wanted()
    TB.want = name
    -- (messy-play fix: a change queued in combat for another mob must be replaced, so only skip when none waits)
    if not replace and name == TB.name and not CQ.Pending("targetbutton") and (not name or (TB.frame and TB.frame:IsShown())) then
        TB.Look()
        return
    end
    -- (nothing to hide when never built, unless a change for a mob waits: that one must be replaced)
    if not name and not TB.frame and not CQ.Pending("targetbutton") then return end
    CQ.Run("targetbutton", Apply, name)
    TB.Look()
end

-- The only allowed 2nd line (tos plans\target-moon\tos.md): "/tm [exists,harm,nodead] ~N" or with ",nogroup",
-- N 1-8, "~" required, nothing else (no 3rd line: a line break left in it fails).
function TB.GoodMarkLine(s)
    if type(s) ~= "string" then return false end
    local n = tonumber(s:match("^/tm %[exists,harm,nodead%] ~(%d)$") or s:match("^/tm %[exists,harm,nodead,nogroup%] ~(%d)$"))
    return n ~= nil and n >= 1 and n <= 8
end

-- nil when everything holds, else a short reason (self-test + offline tests).
function TB.Problem()
    local b = TB.frame
    if not b then return nil end
    local t = b:GetAttribute("type")
    if t ~= "macro" then return "type is " .. tostring(t) end
    local m = b:GetAttribute("macrotext")
    if m ~= nil then
        if type(m) ~= "string" or m:find("[\r;]") then return "the macro isn't plain lines" end
        local first, second = m:match("^([^\n]*)\n(.*)$")
        first = first or m
        if second and not TB.GoodMarkLine(second) then return "the 2nd line isn't the fixed /tm ~N line" end
        local name = first:match("^/targetexact (.+)$")
        if not name then return "the macro isn't /targetexact <name>" end
        if TB.Clean(name) ~= name then return "the name isn't clean" end
        -- creature names only: it must be one of the static mob names
        local known = false
        for _, v in pairs(ns.MobNames or {}) do
            if v == name then known = true break end
        end
        if not known then
            for _, info in pairs(ns.QuestMobInfo or {}) do
                if info[2] == name then known = true break end
            end
        end
        if not known then return "the name isn't a mob from the guide data" end
        if not TB.Allowed() then return "shown on a non-English client" end
    end
    if b:IsShown() and m == nil then return "shown without a mob" end
    if not Co.InCombat() and not CQ.Pending("targetbutton") then
        if (TB.want ~= nil) ~= b:IsShown() then return "shown / hidden against the step" end
        if TB.want and TB.want ~= TB.name then return "holds another mob than the step" end
        if TB.want and m ~= TB.Macro(TB.want) then return "the marker line doesn't match the settings" end
        local bad = ns.StepButton.MisplacedAt(b, TB.Spot())
        if bad then return bad end
        local nope = b:IsShown() and ns.StepButton.Unclickable(b, "macro", "macrotext")
        if nope then return "can't be clicked: " .. nope end
    end
    return nil
end

-- "Tagged by someone else": true when the button is shown, the player's target is the button's mob (by its npc id
-- through the static name tables, never the unit's name), alive, and UnitIsTapDenied says so (secret = unknown = no).
function TB.Tapped()
    if not (TB.name and TB.frame and TB.frame:IsShown()) then return false end
    local id = Co.UnitNpcId("target")
    if not id then return false end
    local names = ns.MobNames or {}
    if TB.Clean(names[id] or TB.QuestMobName(id)) ~= TB.name then return false end
    if Co.UnitDead("target") then return false end
    local f = Co.fn.TapDenied
    return f ~= nil and Co.IsTrue(f("target"))
end

-- The window's warning lines under the current step (UI.SubLines), or nil.
function TB.TapLines(step)
    if not TB.tapped or step ~= ns.Engine.Current() then return nil end
    return {
        { text = Th.Wrap("tagWarn", ns.L.TARGET_TAPPED), warn = true },
        { text = Th.Wrap("tagHint", ns.L.TARGET_TAPPED_HINT), warn = true },
    }
end

-- Re-reads the tap state; the window redraws only when it changed.
function TB.CheckTap()
    local now = TB.Tapped() == true
    if now ~= TB.tapped then
        TB.tapped = now
        if ns.UI and ns.UI.RefreshSoon then ns.UI.RefreshSoon() end
    end
end

ns.SelfChecks[#ns.SelfChecks + 1] = { label = "targetbutton", fn = function(h)
    h.Count()
    -- the cleaning always holds (condition 2)
    if TB.Clean("A;B[C]\nD") ~= "ABCD" or TB.Clean(("x"):rep(TB.MAX + 1)) ~= nil then
        h.Problem("targetbutton: the name cleaning is broken")
    end
    -- the marker line: only the fixed shapes ("~" required, 1-8, nothing after it)
    if not (TB.GoodMarkLine(TB.MarkLine(5, true)) and TB.GoodMarkLine(TB.MarkLine(8, false)))
        or TB.GoodMarkLine("/tm 5") or TB.GoodMarkLine("/tm [exists,harm,nodead] ~9")
        or TB.GoodMarkLine("/tm [exists,harm,nodead] ~5\n/cast x") then
        h.Problem("targetbutton: the marker line check is broken")
    end
    local bad = TB.Problem()
    if bad then h.Problem("targetbutton: " .. bad) end
end }

ns.Bus.On("Login", TB, function()
    local function Up() ns.Errors.Call("targetbutton", TB.Update) end
    local function Replace() ns.Errors.Call("targetbutton", TB.Update, true) end
    ns.Bus.On("StepChanged", TB, Up, "targetbutton")
    ns.Bus.On("WindowToggled", TB, Up, "targetbutton")
    -- v0.2.8: a kill objective done -> the next mob of the quest (Update only changes the macro out of combat)
    ns.Bus.On("QuestsChanged", TB, Up, "targetbutton")
    ns.Bus.On("WindowMoved", TB, Replace, "targetbutton")
    ns.Bus.On("WindowLayout", TB, Replace, "targetbutton")
    ns.Bus.On("ScaleChanged", TB, Replace, "targetbutton", 81)
    -- the item button came or went: the target button takes the other spot
    ns.Bus.On("CombatQueueChanged", TB, function()
        TB.Look()
        local b = TB.frame
        if b and b:IsShown() and not Co.InCombat() and not CQ.Pending("targetbutton")
            and ns.StepButton.MisplacedAt(b, TB.Spot()) then
            Replace()
        end
    end, "targetbutton")
    ns.Bus.On("SettingsChanged", TB, function(_, key)
        if key == "targetButton" or key == "small" then Up() end
        if key == "targetMarker" or key == "targetMarkGroup" then Replace() end
    end, "targetbutton")
    -- the tagged-by-someone-else line: the player's own target only (read only)
    local function Tap() ns.Errors.Call("targetbutton", TB.CheckTap) end
    ns.Events.On("PLAYER_TARGET_CHANGED", TB, Tap, "targetbutton")
    ns.Events.On("UNIT_FLAGS", TB, function(_, unit) if unit == "target" then Tap() end end, "targetbutton")
    ns.Bus.On("StepChanged", "targetbutton.tap", Tap, "targetbutton")
    Up()
end, "targetbutton", 91)
