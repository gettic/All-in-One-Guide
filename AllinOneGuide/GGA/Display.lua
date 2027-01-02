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

-- The arrow lies flat like a real thing, so it is drawn from 60 sides, straight ahead round to straight back
-- (art-src/build_arrow.py). Left turns are the same pictures mirrored. The first 60 cells are grey and get the
-- colour, the next 60 are the light on top.
local CELL_W, CELL_H, COLUMNS, SIDES, SHEET = 100, 84, 10, 60, 1024
local GREEN, YELLOW, RED = { .26, .82, .55 }, { .91, .77, .28 }, { .94, .38, .35 }

local function layer(sub)
    local texture = frame:CreateTexture(nil, "ARTWORK", nil, sub)
    texture:SetPoint("CENTER")
    texture:SetSize(CELL_W, CELL_H)
    texture:SetTexture(ns.FOLDER .. "Arrow.tga")
    return texture
end
local arrow, light = layer(1), layer(2)

local function cell(texture, k, mirrored)
    local left, top = k % COLUMNS * CELL_W, math.floor(k / COLUMNS) * CELL_H
    local right = left + CELL_W
    if mirrored then left, right = right, left end
    texture:SetTexCoord(left / SHEET, right / SHEET, top / SHEET, (top + CELL_H) / SHEET)
end

-- Green ahead, yellow to the side, red behind, with a soft change between them.
local function colour(degrees)
    local from, to, part = GREEN, YELLOW, (degrees - 30) / 30
    if degrees > 85 then from, to, part = YELLOW, RED, (degrees - 110) / 30 end
    part = math.max(0, math.min(1, part))
    return from[1] + (to[1] - from[1]) * part, from[2] + (to[2] - from[2]) * part, from[3] + (to[3] - from[3]) * part
end

local shown -- the picture on screen: its number, minus for a left turn

-- turn: radians to the left of straight ahead, nil hides the arrow. plain: always green (a dungeon route points on
-- the map, not from where the player looks).
local function point(turn, plain)
    frame.turned = turn
    arrow:SetShown(turn ~= nil)
    light:SetShown(turn ~= nil)
    if not turn then return end
    turn = (turn + math.pi) % (2 * math.pi) - math.pi
    local k = math.floor(math.abs(turn) / math.pi * (SIDES - 1) + .5)
    local id = turn > 0 and -k or k
    if id ~= shown then
        shown = id
        cell(arrow, k, turn > 0)
        cell(light, k + SIDES, turn > 0)
    end
    arrow:SetVertexColor(colour(plain and 0 or math.deg(math.abs(turn))))
end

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
        point(result.rotation, true)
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
        point(nil)
        detail:SetText("You're here")
        if first and entry.onArrive then ns.CallSafely(entry.onArrive) end
        return
    end

    point(result.rotation)
    local yards = result.walk or entry.left or result.distance
    local time = ns.db.time and ns.TimeText(yards)
    detail:SetText(ns.DistanceText(yards) .. (time and ", " .. time or "") .. (result.walk and ", known path" or ""))
end

local elapsedTotal = 0
frame:SetScript("OnUpdate", function(_, elapsed)
    elapsedTotal = elapsedTotal + elapsed
    if elapsedTotal < UPDATE_EVERY then return end
    elapsedTotal = 0
    if not ns.Guarded(update) then
        point(nil)
        detail:SetText("Arrow problem, saved in the checks")
    end
end)

-- Called whenever the targets change. A hidden frame runs no updates.
function ns.Refresh()
    if not ns.db then return end
    elapsedTotal = UPDATE_EVERY
    frame:SetShown(ns.Current() ~= nil)
end
