-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The tick box on the current step (2026-12-09; the user picked "Current step only (Recommended)": one small box
-- on the current step only; tick = done / skip, the guide moves on; undo as usual).
-- A plain button at the right end of the step block's first line (placed by ns.Rows.Set). Left-click = Engine.Tick
-- (the footer Next on that step: steps the game can't confirm are marked done, the rest skipped; an Undo line);
-- right-click = the step's menu. Only our own save changes: no quest, gossip, taxi or item call, nothing secure.
-- A click within TICK_GRACE s after the step on screen changed (the guide moved on by itself, a double-click) is
-- ignored, so a step the player never saw is never ticked.
--   ns.TickBox.Wanted() / Place(row, step, LH, right) -> room / Hide(row) / State(step) / Click(b, button) / Lines(b)
local _, ns = ...
local Th, K, Co = ns.Theme, ns.UIKit, ns.Compat
local TB = { TICK_GRACE = 0.4, GAP = 4, HIT = 3, MIN = 10, clicks = 0, ignored = 0 }
ns.TickBox = TB

local function L() return ns.L end

function TB.Wanted()
    return ns.Settings.Get("tickBox") ~= false
end

-- "done" (the step on screen is already done: a Back / picked done step), "open", or nil (no guide).
function TB.State(step)
    local g = ns.Engine.Focused()
    local top = g and g:Top()
    if not (top and step) then return nil end
    return top:Done(step) and "done" or "open"
end

local function Show(b, state)
    b.state = state
    b.tick:SetShown(state == "done")
    K.Tint(b.box, state == "done" and "goalDoneEdge" or "goalBoxEmpty")
    b.fill:SetShown(state == "done")
end

function TB.Make(row)
    if row.check then return row.check end
    local b = CreateFrame("Button", nil, row)
    b:SetFrameLevel((row:GetFrameLevel() or 0) + 5)
    b:SetHitRectInsets(-TB.HIT, -TB.HIT, -TB.HIT, -TB.HIT)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.hover = K.Fill(b, "BACKGROUND", "buttonHoverBg")
    b.hover:SetPoint("TOPLEFT", b, "TOPLEFT", -TB.HIT, TB.HIT)
    b.hover:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", TB.HIT, -TB.HIT)
    b.hover:Hide()
    b.fill = K.Fill(b, "BORDER", "goalDoneBox")
    b.fill:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
    b.fill:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
    b.fill:Hide()
    b.box = K.Glyph(b, "check.box", TB.MIN, "goalBoxEmpty")
    b.box:SetAllPoints(b)
    b.tick = K.Glyph(b, "check.tick", TB.MIN, "goalDone", "OVERLAY")
    b.tick:SetAllPoints(b)
    b.tick:Hide()
    b:SetScript("OnClick", function(self, button) ns.Errors.Click("ui", TB.Click, self, button) end)
    b:SetScript("OnEnter", function(self)
        self.hover:Show()
        ns.Errors.Call("ui", TB.Tip, self)
    end)
    b:SetScript("OnLeave", function(self)
        self.hover:Hide()
        K.HideTooltip()
    end)
    row.check = b
    return b
end

-- Places (and shows) the box for `step` on `row`; right = the space kept free at the row's right edge.
-- Returns the room the first line gives it (box + gap).
function TB.Place(row, step, LH, right)
    local b = TB.Make(row)
    local s = math.max(TB.MIN, math.min(Th.Size("box"), (LH or 14) - 2))
    b:SetSize(s, s)
    b:ClearAllPoints()
    b:SetPoint("TOPRIGHT", row, "TOPRIGHT", -(right or 0), -math.max(0, ((LH or s) - s) / 2))
    if b.stepId ~= step.id then
        b.stepId, b.step, b.since = step.id, step, Co.Now()
    end
    b.step = step
    Show(b, TB.State(step) or "open")
    b:Show()
    return s + TB.GAP
end

function TB.Hide(row)
    local b = row and row.check
    if not b then return end
    b:Hide()
    b.stepId, b.step = nil, nil
end

-- A click that came too soon after the step changed: the box blinks amber once and nothing else happens.
local function Deny(b)
    TB.ignored = TB.ignored + 1
    K.Tint(b.box, "wait")
    Co.After(0.3, function() if b.state then Show(b, b.state) end end)
end

function TB.Click(b, button)
    local step = b and b.step
    if not step then return false end
    if button == "RightButton" then
        if ns.UI and ns.UI.StepMenu then ns.Menu.Open(b, ns.UI.StepMenu(step)) end
        return true
    end
    if Co.Now() - (b.since or 0) < TB.TICK_GRACE then Deny(b) return false end
    TB.clicks = TB.clicks + 1
    K.HideTooltip()
    return ns.Engine.Tick(b.stepId)
end

-- The hover lines: what a tick does on this step, the Next key, right-click.
function TB.Lines(b)
    local step = b.step
    local lines = {}
    if b.state == "done" then
        lines[#lines + 1] = L().TIP_TICK_MOVEON
    elseif step and ns.StepTypes.Get(step.type).manualDone then
        lines[#lines + 1] = L().TIP_TICK_DONE
    else
        lines[#lines + 1] = L().TIP_TICK_SKIP
    end
    local key = Co.BindingKey and Co.BindingKey("ALLINONEGUIDE_NEXT")
    if key then lines[#lines + 1] = ns.U.Fill(L().TIP_TICK_KEY, { key = key }) end
    lines[#lines + 1] = L().TIP_STEP_RIGHT
    return lines
end

function TB.Tip(b)
    K.Tooltip(b, L().TIP_TICK, TB.Lines(b))
end

-- Off / on: the window draws the step again (the box goes or comes, the first line gets its room back).
ns.Bus.On("SettingsChanged", TB, function(_, key)
    if key == "tickBox" and ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
end)

-- Self-test: the box shows with the current step (setting on), inside the step block, clear of the right-hand
-- text, big enough to hit, its state matches the step; hidden on the state cards (end card, no guide, error).
ns.SelfChecks[#ns.SelfChecks + 1] = { label = "tick box", fn = function(h)
    h.Count()
    local UI = ns.UI
    local row = UI and UI.rows and UI.rows[1]
    local b = row and row.check
    if not (UI and UI.frame and UI.frame:IsShown()) then h.Info("tick box: window hidden") return end
    local m = UI.model
    if not (m and m.state == "guide") then
        if b and b:IsVisible() then h.Problem("tick box: shown on the " .. tostring(m and m.state) .. " card") end
        h.Info("tick box: no step (" .. tostring(m and m.state) .. ")")
        return
    end
    if not TB.Wanted() then
        if b and b:IsVisible() then h.Problem("tick box: shown while switched off") end
        h.Info("tick box: off")
        return
    end
    if not (b and b:IsVisible()) then h.Problem("tick box: not shown on the current step") return end
    local w = b:GetWidth() or 0
    if w < TB.MIN - 0.5 or w + 2 * TB.HIT < 16 then h.Problem(("tick box: too small (%.1f)"):format(w)) end
    local l, r, rr = b:GetLeft(), b:GetRight(), row:GetRight()
    if r and rr and r > rr + 0.5 then h.Problem("tick box: past the step block's right edge") end
    local rt = row.right
    if l and rt and rt:IsShown() and (rt:GetText() or "") ~= "" then
        local tr = rt:GetRight()
        if tr and tr > l + 0.5 then h.Problem("tick box: over the right-hand text") end
    end
    if m.cur and b.stepId ~= m.cur.id then h.Problem("tick box: drawn for " .. tostring(b.stepId)) end
    local want = m.cur and TB.State(m.cur)
    if want and b.state ~= want then h.Problem("tick box: shows " .. tostring(b.state) .. ", step is " .. want) end
    h.Info(("tick box: %s, %d px (%d ticks, %d too soon)"):format(tostring(b.state), math.floor(w + 0.5), TB.clicks, TB.ignored))
end }
