-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Display: the arrow on screen, its text, dragging and the update timer.

local _, addon = ...
local ns = addon.GGA

local UPDATE_EVERY = 1 / 30 -- seconds

local frame = CreateFrame("Frame", "GGAFrame", UIParent)
frame:SetSize(64, 64)
frame:SetPoint("CENTER", 0, 200)
frame:SetClampedToScreen(true)
frame:SetMovable(true)
frame:RegisterForDrag("LeftButton")
frame:Hide()

local arrow = frame:CreateTexture(nil, "ARTWORK")
arrow:SetPoint("CENTER")
arrow:SetSize(90, 90) -- the game shrinks a texture by about 0.7 when it turns
arrow:SetTexture(ns.FOLDER .. "Arrow.tga")

local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("TOP", frame, "BOTTOM", 0, -4)
title:SetWidth(220)
title:SetMaxLines(2) -- long titles wrap once, then end in "..."

local detail = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
detail:SetPoint("TOP", title, "BOTTOM", 0, -2)

-- Small arrows either side of the text, shown only on a dungeon route.
local function routeButton(label, point, x, onClick)
    local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    button:SetSize(24, 20)
    button:SetPoint(point, frame, point == "RIGHT" and "LEFT" or "RIGHT", x, 0)
    button:SetText(label)
    button:SetScript("OnClick", function()
        local entry = ns.Current()
        if entry and entry.checkpoints then onClick(entry) end
    end)
    button:Hide()
    return button
end
local back = routeButton("<", "RIGHT", -6, function(entry) ns.RouteBack(entry) end)
local forward = routeButton(">", "LEFT", 6, function(entry) ns.RouteNext(entry) end)

frame:SetScript("OnDragStart", frame.StartMoving)
frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relativePoint, x, y = self:GetPoint(1)
    ns.db.point, ns.db.relativePoint, ns.db.x, ns.db.y = point, relativePoint, x, y
    ns.ApplySettings()
end)

function ns.ApplySettings()
    local db = ns.db
    frame:SetScale(db.scale)
    frame:SetAlpha(db.alpha)
    frame:EnableMouse(not db.locked)
    frame:ClearAllPoints()
    frame:SetPoint(db.point, UIParent, db.relativePoint or db.point, db.x, db.y)
end

local function update()
    local entry = ns.Current()
    if not entry then return end

    local result = ns.Measure(entry)
    title:SetText(ns.Title(entry))
    back:SetShown(result.state == "route")
    forward:SetShown(result.state == "route")

    if result.state ~= "pointing" then
        arrow:SetShown(result.rotation ~= nil)
        if result.rotation then arrow:SetRotation(result.rotation) end
        detail:SetText(result.message)
        return
    end

    -- Flying over a target on a flight path is not arriving.
    if result.distance <= entry.arrive and not UnitOnTaxi("player") then
        local first = not entry.reached
        entry.reached = true
        if first then ns.CheckArrived() end
        if not entry.keep then
            ns.Finish(entry, entry.onArrive)
            return
        end
        arrow:Hide()
        detail:SetText("You're here")
        if first and entry.onArrive then ns.CallSafely(entry.onArrive) end
        return
    end

    arrow:SetRotation(result.rotation)
    arrow:Show()
    detail:SetText(ns.DistanceText(result.walk or entry.left or result.distance) .. (result.walk and ", known path" or ""))
end

local elapsedTotal = 0
frame:SetScript("OnUpdate", function(_, elapsed)
    elapsedTotal = elapsedTotal + elapsed
    if elapsedTotal < UPDATE_EVERY then return end
    elapsedTotal = 0
    if not ns.Guarded(update) then
        arrow:Hide()
        detail:SetText("Arrow problem, saved in the checks")
    end
end)

-- Called whenever the targets change. A hidden frame runs no updates.
function ns.Refresh()
    if not ns.db then return end
    elapsedTotal = UPDATE_EVERY
    frame:SetShown(ns.Current() ~= nil)
end
