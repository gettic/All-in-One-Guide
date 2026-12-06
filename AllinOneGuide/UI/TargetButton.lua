-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The target button (the one window, Part B): one secure button above the window that targets the mob the current
-- step names, when the player presses it. The tos check allows it with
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
-- More buttons (2026-12-06, the user: "make more buttons"; checked against Blizzard's rules): a step
-- with several NPC / mob kinds gets one button per kind, at most TB.CAP (8), each its own secure button with its
-- own fixed one-line "/targetexact <name>" (never several names on one button, nothing changes on click), the
-- still-needed kinds first (a kind whose kill objective the quest log says is done is left out, out of combat
-- only). The pool of TB.CAP buttons (AllinOneGuideTargetButton, ...2 .. ...8, each with its own key binding) is
-- made at login out of combat; macro text, show / hide and place change only through the combat queue.
-- Where the names come from (static data only, the first that gives any): targetNpc / npc, buttonNpc (escort
-- NPCs, mixed kill steps; button only, the arrow never uses it), the quest's mobs (Data\QuestMobs.lua), an accept /
-- turn-in step's quest giver (Data\QuestGivers.lua), a flight master / innkeeper (Data\ServiceNpcs.lua), a train
-- step's class trainer picked for your class, faction and place (Engine\Trainers.lua: target only, it never
-- talks to them or learns anything).
-- Moon marker (on by default solo and in groups): an optional fixed second line "/tm [exists,harm,nodead] ~N" (",nogroup" when "mark in groups" is
-- off). Blizzard's /tm "~N" never puts N on a unit that has any marker; N on a new unit takes it off the old one.
-- The addon never calls SetRaidTarget / GetRaidTargetIndex itself. "Tagged by someone else": read only, the
-- player's own target, UnitIsTapDenied through Co.IsTrue; never picks another mob by itself.
--   ns.TargetButton.Update(replace), .NameFor(step), .Clean(name), .Macro(name), .Wanted(), .Problem(),
--   .Marker(), .MarkLine(), .Tapped(), .TapLines(step)
local _, ns = ...
local Th, K, Co = ns.Theme, ns.UIKit, ns.Compat
local CQ = ns.CombatQueue
local TB = { NAME = "AllinOneGuideTargetButton", MAX = 60, LOCALES = { enUS = true, enGB = true }, name = nil, want = nil,
    tapped = false, CAP = 8, frames = {}, names = {}, wants = nil }
ns.TargetButton = TB

-- The global name of button i (1 = AllinOneGuideTargetButton, the rest ...2 .. ...8).
function TB.FrameName(i) return i == 1 and TB.NAME or (TB.NAME .. i) end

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

-- Conditions 3 and 7: the NPC or mob of the current step from the static name table, or nil: its targetNpc, else
-- its npc on any step type (2026-12-06, the user: "way is there no tarket butten for the \"chief engineer\"?":
-- quest givers, hand-ins, flight masters ... too, not only kill / loot steps).
function TB.NameFor(step)
    local list = TB.NamesFor(step)
    return list and list[1] or nil
end

-- The creature ids for the step's buttons, in button order (at most TB.CAP), or nil.
function TB.IdsFor(step)
    if type(step) ~= "table" then return nil end
    local out, seen = {}, {}
    local function Add(id)
        id = tonumber(id)
        if id and id > 0 and not seen[id] and #out < TB.CAP then seen[id] = true out[#out + 1] = id end
    end
    Add(tonumber(step.targetNpc) or tonumber(step.npc))
    -- (the step's lists may be read-only proxies: index them, ipairs is raw in Lua 5.1)
    local bn = step.buttonNpc
    if type(bn) == "table" then
        local k = 1
        while bn[k] ~= nil and k <= TB.CAP do Add(bn[k]) k = k + 1 end
    end
    -- v0.2.8: an objective step that names no mob gets the quest's own mobs from static data (Data\QuestMobs.lua,
    -- generated from cmangos / QuestieDB). First the mob of the first kill objective not done yet, else (2026-12-06)
    -- the step's mob with a spawn spot nearest the player (static spot data), else the first; then the others,
    -- leaving out the kinds the quest log says are done. One "/targetexact" line per button (condition 1).
    local mobs = ns.ModelView and ns.ModelView.MobsFor and ns.ModelView.MobsFor(step)
    if mobs then
        local done = TB.DoneKinds(step.quest, mobs)
        local pick = mobs[TB.OpenKill(step.quest) or 0]
        if not pick then
            local near = ns.Spots and ns.Spots.NearestMob and ns.Spots.NearestMob(step)
            for _, m in ipairs(mobs) do if m == near and not done[m] then pick = m end end
        end
        Add(pick)
        for _, m in ipairs(mobs) do if not done[m] then Add(m) end end
    end
    if #out == 0 then
        -- (2026-12-06) steps whose NPC only the generated tables know
        local q = tonumber(step.quest)
        local g = q and ns.QuestGivers and ns.QuestGivers[q]
        if type(g) == "table" and step.type == "accept" then Add(g[1])
        elseif type(g) == "table" and step.type == "turnin" then Add(g[2]) end
        if (step.type == "getfp" or step.type == "sethearth") and ns.ModelView and ns.ModelView.ServiceNpc then
            Add(ns.ModelView.ServiceNpc(step))
        end
        local tr = ns.Trainers and ns.Trainers.For(step)
        if tr then Add(tr.id) end
    end
    return out[1] and out or nil
end

-- The cleaned names for the step's buttons (static name tables only), or nil.
function TB.NamesFor(step)
    local ids = TB.IdsFor(step)
    local names = ns.MobNames
    if not ids or type(names) ~= "table" then return nil end
    local out, seen = {}, {}
    for _, id in ipairs(ids) do
        local n = TB.Clean(names[id] or TB.QuestMobName(id))
        if n and not seen[n] then seen[n] = true out[#out + 1] = n end
    end
    return out[1] and out or nil
end

-- The quest's mob kinds whose kill objective is done (quest log, read only): { [creature id] = true }. Only when
-- the game lists exactly one kill objective per mob of the static list (same order); else none (keep them all).
-- At least one kind always stays.
function TB.DoneKinds(quest, mobs)
    local list = quest and Co.Objectives(quest)
    if type(list) ~= "table" or type(mobs) ~= "table" then return {} end
    local kills = {}
    for _, o in ipairs(list) do
        if type(o) == "table" and o.type == "monster" then kills[#kills + 1] = o.finished == true end
    end
    if #kills ~= #mobs then return {} end
    local done, open = {}, false
    for k, m in ipairs(mobs) do
        if kills[k] then done[m] = true else open = true end
    end
    return open and done or {}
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

-- The buttons may show at all: the setting, English client, feature on, the full window shown.
local function Gate()
    if not (ns.Settings.Get("targetButton") and TB.Allowed() and ns.Feature.IsOn("targetbutton")) or ns.safeMode then
        return false
    end
    return ns.UI and ns.UI.IsShown and ns.UI.IsShown() and not ns.UI.Small() or false
end

-- The name the first button should have now (nil = hidden).
function TB.Wanted()
    if not Gate() then return nil end
    return TB.NameFor(ns.Engine.Current())
end

-- All the names the buttons should have now (nil = all hidden).
function TB.WantedAll()
    if not Gate() then return nil end
    return TB.NamesFor(ns.Engine.Current())
end

local function Build(i)
    local CreateFrame = _G.CreateFrame
    local SB = ns.StepButton
    local size = SB.SIZE
    local b = CreateFrame("Button", TB.FrameName(i), Co.fn.UIParent, "SecureActionButtonTemplate")
    b.index = i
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
    -- look only: the crosshair turns white on hover
    b:SetScript("OnEnter", function(self)
        self.icon:SetVertexColor(Th.Color("white"))
        ns.Errors.Call("targetbutton", TB.Tooltip, self)
    end)
    b:SetScript("OnLeave", function(self)
        self.icon:SetVertexColor(Th.Color("target"))
        K.HideTooltip()
    end)
    TB.frames[i] = b
    if i == 1 then TB.frame = b end
    return b
end

-- The pool of TB.CAP buttons, made once (at login out of combat, through the combat queue; tos: none made in combat).
function TB.Pool()
    for i = 1, TB.CAP do
        if not TB.frames[i] then Build(i) end
    end
end

-- How many buttons show (the item button goes right of them).
function TB.ShownCount()
    local n = 0
    for i = 1, TB.CAP do
        local b = TB.frames[i]
        if b and b:IsShown() then n = i end
    end
    return n
end

function TB.Tooltip(owner)
    local tip = Co.Tooltip()
    local name = owner and owner.mobName or TB.name
    if not tip or not name then return end
    tip:SetOwner(owner, "ANCHOR_RIGHT")
    tip:SetText(ns.U.Fill(ns.L.TIP_TARGET, { name = name }), Th.Color("target"))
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
    local pending = CQ.Pending("targetbutton")
    for i = 1, TB.CAP do
        local b = TB.frames[i]
        if b then
            b.wait:SetShown(pending and b:IsShown())
            b.key:SetText(Co.BindingKey("CLICK " .. TB.FrameName(i) .. ":LeftButton") or "")
        end
    end
end

-- Button i's spot in the row above the window: the first buttons (beta.8); the item button goes right of the
-- last one shown, so it follows (StepButton.SpotIndex / FollowTarget).
function TB.Spot(i) return i or 1 end

-- Two lists hold the same names in the same order.
local function Same(a, b)
    a, b = a or {}, b or {}
    if #a ~= #b then return false end
    for i = 1, #a do if a[i] ~= b[i] then return false end end
    return true
end
TB.Same = Same

-- Secure part: macro text, place, shown, for every button of the pool. Only ever called through the combat queue
-- (condition 5). names = the cleaned names in button order (at most TB.CAP), or nil.
local function Apply(names)
    TB.Pool()
    local applied = {}
    TB.mark = 0
    for i = 1, TB.CAP do
        local b = TB.frames[i]
        local name = type(names) == "table" and #applied == i - 1 and names[i] or nil
        local macro = name and TB.Macro(name)
        if macro then
            b:SetAttribute("macrotext", macro)
            b.mobName = TB.Clean(name)
            applied[#applied + 1] = b.mobName
            if macro:find("\n/tm ", 1, true) then TB.mark = TB.Marker() end
            local x, y, s = ns.StepButton.Spot(TB.Spot(i))
            b:SetScale(s)
            ns.StepButton.Raise(b)
            b:ClearAllPoints()
            if x then
                b:SetPoint("TOPLEFT", Co.fn.UIParent, "BOTTOMLEFT", x, y)
            else
                b:SetPoint("CENTER", Co.fn.UIParent, "CENTER", (-150 + (i - 1) * 52) / s, 0)
            end
            b:Show()
        else
            b:SetAttribute("macrotext", nil)
            b.mobName = nil
            b:Hide()
        end
    end
    TB.names = applied
    TB.name = applied[1]
    TB.Look()
    TB.CheckTap()   -- another mob (or hidden): the warning follows
    -- the item button sits right of the last one, or takes spot 1 when none shows (its own combat queue key)
    if ns.StepButton and ns.StepButton.FollowTarget then ns.StepButton.FollowTarget() end
end

-- Follows the current step (out of combat at once, else after combat; the last wish wins). Never targets
-- anything itself (condition 4).
function TB.Update(replace)
    local names = TB.WantedAll()
    TB.wants = names
    TB.want = names and names[1] or nil
    -- (messy-play fix: a change queued in combat for another mob must be replaced, so only skip when none waits)
    if not replace and Same(names, TB.names) and not CQ.Pending("targetbutton")
        and (not names or (TB.frame and TB.frame:IsShown())) then
        TB.Look()
        return
    end
    -- (nothing to hide when never built, unless a change for a mob waits: that one must be replaced)
    if not names and not TB.frame and not CQ.Pending("targetbutton") then return end
    CQ.Run("targetbutton", Apply, names)
    TB.Look()
end

-- The only allowed 2nd line: "/tm [exists,harm,nodead] ~N" or with ",nogroup",
-- N 1-8, "~" required, nothing else (no 3rd line: a line break left in it fails).
function TB.GoodMarkLine(s)
    if type(s) ~= "string" then return false end
    local n = tonumber(s:match("^/tm %[exists,harm,nodead%] ~(%d)$") or s:match("^/tm %[exists,harm,nodead,nogroup%] ~(%d)$"))
    return n ~= nil and n >= 1 and n <= 8
end

-- nil when everything holds for every button of the pool, else a short reason (self-test + offline tests).
function TB.Problem()
    if #TB.names > TB.CAP then return "more than " .. TB.CAP .. " buttons" end
    local seen = {}
    for i = 1, TB.CAP do
        local b = TB.frames[i]
        if b then
            local bad = TB.ProblemAt(b, i)
            if bad then return (i > 1 and ("button " .. i .. ": ") or "") .. bad end
            local m = b.mobName
            if b:IsShown() and m then
                if seen[m] then return "two buttons hold " .. m end
                seen[m] = true
            end
        end
    end
    return nil
end

function TB.ProblemAt(b, i)
    local want = TB.wants and TB.wants[i] or nil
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
        if (want ~= nil) ~= b:IsShown() then return "shown / hidden against the step" end
        if want and want ~= b.mobName then return "holds another mob than the step" end
        if want and m ~= TB.Macro(want) then return "the marker line doesn't match the settings" end
        local bad = ns.StepButton.MisplacedAt(b, TB.Spot(i))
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
    -- (no current step, e.g. the end card while combat keeps the last button: no step line to warn under)
    if not ns.Engine.Current() then return false end
    local id = Co.UnitNpcId("target")
    if not id then return false end
    local names = ns.MobNames or {}
    local n = TB.Clean(names[id] or TB.QuestMobName(id))
    local mine = false
    for _, v in ipairs(TB.names) do if v == n then mine = true end end
    if not mine then return false end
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
        if Co.InCombat() or CQ.Pending("targetbutton") then return end
        for i = 1, TB.CAP do
            local b = TB.frames[i]
            if b and b:IsShown() and ns.StepButton.MisplacedAt(b, TB.Spot(i)) then
                Replace()
                return
            end
        end
    end, "targetbutton")
    -- a train step's trainer is picked for where you are: another zone can mean another trainer
    ns.Bus.On("ZoneChanged", TB, Up, "targetbutton")
    -- the pool of buttons, made now (out of combat) or right after combat; never in combat (tos)
    CQ.Run("targetbutton.pool", TB.Pool)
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
