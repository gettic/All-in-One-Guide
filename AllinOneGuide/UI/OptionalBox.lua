-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The optional box (2026-12-06, the user's pick "Own box under the step"): every background goal ("as you go",
-- whileUntil) and every optional step or line gets its own box under the current step, apart from the step's own
-- goals. Per box: the header "OPTIONAL - do it at the same time", the counters (item name left, count right), the quest's
-- name with its XP (an optional quest to accept: only while its quest giver is near), a why line worked out
-- from the data (which creatures drop the items, "Kill them as you meet them" / "Pick them up as you pass"; the
-- step's own text when nothing is known) and a plain [Skip it] button (the same as
-- "Not doing this quest"; undo works as usual; never a secure button, fine in combat). At most OB.MAX boxes, then
-- "+n more optional". Small mode: one compact line per box (title, counts, Skip).
--   ns.OptBox.Model(top, step) -> boxes, more;  ns.OptBox.Draw(row, d, h, reserve) -> h;  ns.OptBox.Hide(row)
--   ns.OptBox.Why(q, counters, fallback), .Plural(word), .Skip(box)
-- A box: { key, quest, title, xp, why, counters = { { text, have, need, done, kind } }, texts = { ... }, skip, stepId,
--   also = { quests of the same name and giver } }
local _, ns = ...
local Th, K, Co = ns.Theme, ns.UIKit, ns.Compat
local OB = { MAX = 2 }
ns.OptBox = OB

local function L() return ns.L end

-- ------------------------------------------------------------------ the words of the why line
-- English plural of one word (the why line names creatures and items in the plural). Mass nouns and words that
-- already end in s stay as they are.
local IRREG = { tooth = "teeth", foot = "feet", wolf = "wolves", leaf = "leaves", thief = "thieves", knife = "knives",
    mouse = "mice", man = "men", woman = "women", ox = "oxen", louse = "lice", goose = "geese", child = "children",
    hoof = "hooves", scarf = "scarves", elf = "elves", dwarf = "dwarves", calf = "calves", half = "halves",
    wife = "wives", life = "lives", shelf = "shelves", loaf = "loaves" }
local MASS = { meat = true, cloth = true, blood = true, venom = true, dust = true, ichor = true, silk = true,
    ore = true, flesh = true, essence = true, leather = true, hair = true, wool = true, slime = true, ooze = true,
    moss = true, silt = true, mud = true, sap = true, fur = true, oil = true, powder = true, gunpowder = true,
    sand = true, ash = true, bone = false, mail = true, gear = true, salt = true, water = true, ink = true }
function OB.Plural(w)
    w = tostring(w or "")
    local low = w:lower()
    if low == "" then return w end
    if IRREG[low] then
        local p = IRREG[low]
        return w:sub(1, 1) == w:sub(1, 1):upper() and (p:sub(1, 1):upper() .. p:sub(2)) or p
    end
    if MASS[low] or low:match("s$") then return w end
    if low:match("[^aeiou]y$") then return w:sub(1, -2) .. "ies" end
    if low:match("x$") or low:match("ch$") or low:match("sh$") or low:match("z$") then return w .. "es" end
    return w .. "s"
end

-- words that never name a kind of creature on their own ("Young Scavenger", "Mangy Duskbat")
local STOP = { the = true, ["of"] = true, ["and"] = true, young = true, old = true, elder = true, greater = true,
    lesser = true, small = true, large = true, mangy = true, ragged = true, giant = true, ancient = true, rabid = true,
    diseased = true, plagued = true, starving = true, dire = true, great = true, mature = true, adult = true,
    elite = true, chief = true, captain = true, sergeant = true, scout = true, slain = true }

local function Words(s)
    local out = {}
    for w in tostring(s or ""):gmatch("[%a']+") do out[#out + 1] = w end
    return out
end
local function Single(w) return (w:lower():gsub("s$", "")) end

-- The item's name from a counter's text ("Scavenger Paw: 0/6" -> "Scavenger Paw").
local function ItemName(text)
    local t = tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    t = t:gsub("%s*:%s*%d+%s*/%s*%d+%s*$", ""):gsub("^%s*%d+%s*/%s*%d+%s+", ""):gsub("^%s+", ""):gsub("%s+$", "")
    return t
end

-- The creature names a quest's mobs have (Data\Own.lua).
local function MobNames(q)
    local list, info, out = q and ns.QuestMobs and ns.QuestMobs[q], ns.QuestMobInfo, {}
    for _, id in ipairs(list or {}) do
        local r = info and info[id]
        if type(r) == "table" and type(r[2]) == "string" and r[2] ~= "" then out[#out + 1] = r[2] end
    end
    return out
end

-- Which word of an item's name is also a creature's ("Scavenger Paw" / "Ragged Scavenger" -> "Scavenger").
local function SharedWord(item, mobs)
    local best
    for _, iw in ipairs(Words(item)) do
        local si = Single(iw)
        if #si >= 4 and not STOP[si] then
            for _, m in ipairs(mobs) do
                for _, mw in ipairs(Words(m)) do
                    if Single(mw) == si and (not best or #mw > #best) then best = mw end
                end
            end
        end
    end
    return best
end

local function Cap(s) return (tostring(s):gsub("^%l", string.upper)) end

local function JoinAnd(list)
    if #list <= 1 then return list[1] or "" end
    return table.concat(list, ", ", 1, #list - 1) .. " " .. L().OPTBOX_AND .. " " .. list[#list]
end

-- The why line of a box: which creature drops which item ("Scavengers drop paws, duskbats drop wings."), then what to
-- do ("Kill them as you meet them." / "Pick them up as you pass."). fallback (the step's own text) when nothing about
-- the goals is known.
function OB.Why(q, counters, fallback)
    local mobs = MobNames(q)
    local objects = q and ns.QuestObjects and ns.QuestObjects[q]
    local groups, order, unmatched = {}, {}, {}
    local kill, pick, known = false, false, false
    for _, c in ipairs(counters or {}) do
        if c.kind == "kill" then
            kill, known = true, true
        elseif c.kind == "loot" then
            local item = ItemName(c.text)
            local word = item ~= "" and SharedWord(item, mobs)
            if word then
                local rest = {}
                for _, w in ipairs(Words(item)) do if Single(w) ~= Single(word) then rest[#rest + 1] = w end end
                local noun = #rest > 0 and table.concat(rest, " ") or item
                local ws = Words(noun)
                ws[#ws] = OB.Plural(ws[#ws])
                local key = Single(word)
                if not groups[key] then
                    groups[key] = { mob = OB.Plural(word):lower(), items = {} }
                    order[#order + 1] = key
                end
                table.insert(groups[key].items, table.concat(ws, " "):lower())
                kill, known = true, true
            elseif #mobs > 0 then
                unmatched[#unmatched + 1] = item ~= "" and item or nil
                kill, known = true, true
            elseif objects and #objects > 0 then
                pick, known = true, true
            end
        elseif c.kind == "use" then
            if objects and #objects > 0 then pick, known = true, true end
        end
    end
    if not known then return fallback end
    local parts = {}
    for _, key in ipairs(order) do
        local g = groups[key]
        parts[#parts + 1] = ns.U.Fill(L().OPTBOX_DROP, { mobs = g.mob, items = JoinAnd(g.items) })
    end
    local out = {}
    if #parts > 0 then out[#out + 1] = Cap(table.concat(parts, ", ")) .. "." end
    if #unmatched > 0 then
        local names = {}
        for i = 1, math.min(3, #mobs) do names[i] = OB.Plural(mobs[i]) end
        out[#out + 1] = Cap(ns.U.Fill(L().OPTBOX_FROM, { items = JoinAnd(unmatched), mobs = JoinAnd(names) }))
    end
    if kill then out[#out + 1] = L().OPTBOX_KILL end
    if pick then out[#out + 1] = L().OPTBOX_PICK end
    return table.concat(out, " ")
end

-- ------------------------------------------------------------------ the boxes of the current step
-- The quest's XP: the step's own xp, else the xp of the quest's turn-in step on the route; nil when unknown.
local function QuestXp(top, b)
    if tonumber(b.xp) then return tonumber(b.xp) end
    local q = b.quest
    local qs = q and top.QuestSteps and top:QuestSteps()[q]
    for _, i in ipairs(qs and qs.turnin or {}) do
        local s = top:Step(i)
        if s and tonumber(s.xp) then return tonumber(s.xp) end
    end
    return nil
end

local COUNTER_TYPES = { objective = true, useitem = true }

-- An optional quest to accept shows only while the player is near its quest giver, so it doesn't stay on screen
-- after they moved on. It comes at NEAR yards and goes at FAR, so it can't flicker at the edge. No position (a cave,
-- a loading screen): as it was. A slow ticker looks again, only while the step has such a quest.
OB.NEAR, OB.FAR, OB.POLL = 150, 200, 2
local near, watched = {}, nil

local function NearGiver(b)
    if not (b.map and b.x and b.y) then return true end
    local map, x, y = ns.Geo.Player()
    if map then
        local yd = ns.Geo.Distance(map, x, y, b.map, b.x, b.y)
        near[b.id] = yd ~= nil and yd <= (near[b.id] and OB.FAR or OB.NEAR)
    end
    return near[b.id] == true
end

local function Look()
    for _, b in ipairs(watched or {}) do
        local was = near[b.id] == true
        if NearGiver(b) ~= was then return ns.UI.Refresh() end
    end
end

local function Watch(list)
    watched = #list > 0 and list or nil
    if watched and not OB.ticker then
        OB.ticker = Co.Ticker(OB.POLL, function() ns.Errors.Call("ui", Look) end)
    elseif not watched and OB.ticker then
        OB.ticker:Cancel()
        OB.ticker = nil
    end
end

-- An accept's line under the quest's name says "it", not the name again.
local function LineText(text, title)
    local a, z = text:find(title, 1, true)
    return a and text:sub(1, a - 1) .. L().OPTBOX_IT .. text:sub(z + 1) or text
end

-- Two quests with the same name from the same quest giver (one follows the other) are one box.
local function SameBox(list, box)
    for _, o in ipairs(list) do
        if o.accept and o.title == box.title and #o.texts == 1 and o.texts[1] == box.texts[1] then return o end
    end
end

-- The boxes for the current step (background goals and optional steps riding along, then the First Aid tips), in
-- route order; boxes over OB.MAX are counted in `more`. A goal whose quest isn't in the log shows nothing (it comes
-- back when it is), like the old side lines.
function OB.Model(top, step)
    local UI = ns.UI
    local list, byKey, givers = {}, {}, {}
    for _, b in ipairs(top:Background()) do
        if b ~= step then
            local counters
            local show = true
            if COUNTER_TYPES[b.type] or b.whileUntil then
                counters = UI.SideLines(top, b, {})
                if #counters == 0 then show = false end
            end
            if b.type == "accept" then
                givers[#givers + 1] = b
                show = NearGiver(b)
            end
            if show then
                local key = b.quest and ("q" .. b.quest) or ("s:" .. tostring(b.id))
                local box = byKey[key]
                if not box then
                    local title
                    if b.quest and ns.Names then title = ns.Names.Quest(b.quest, b.qname) end
                    if type(title) ~= "string" or title == "" then title = nil end
                    box = { key = key, quest = b.quest, title = title or top:Text(b), xp = QuestXp(top, b), at = b.index or 0,
                        counters = {}, texts = {}, stepId = b.id, own = {}, skip = b.quest and "quest" or "step" }
                    byKey[key] = box
                    list[#list + 1] = box
                end
                if counters then
                    for _, c in ipairs(counters) do box.counters[#box.counters + 1] = c end
                    box.own[#box.own + 1] = top:Text(b)
                elseif box.title ~= top:Text(b) then
                    -- an optional accept / turn-in / walk: its own text is the line to read
                    box.accept = b.type == "accept" and b.quest ~= nil and #box.texts == 0
                    box.texts[#box.texts + 1] = b.type == "accept" and LineText(top:Text(b), box.title) or top:Text(b)
                end
            end
        end
    end
    -- route order (the background list keeps the order the goals came in; an Undo adds them back at its end)
    Watch(givers)
    local all = list
    list = {}
    for _, box in ipairs(all) do
        local same = box.accept and #box.counters == 0 and #box.texts == 1 and SameBox(list, box)
        if same then
            same.also = same.also or {}
            table.insert(same.also, box.quest)
        else
            list[#list + 1] = box
        end
    end
    for i, box in ipairs(list) do box.n = i end
    table.sort(list, function(a, b) if a.at ~= b.at then return a.at < b.at end return a.n < b.n end)
    for _, box in ipairs(list) do
        -- open parts first, done parts after them (route order otherwise)
        local open, done = {}, {}
        for _, c in ipairs(box.counters) do
            c.side = nil
            if c.done then done[#done + 1] = c else open[#open + 1] = c end
        end
        for _, c in ipairs(done) do open[#open + 1] = c end
        box.counters = open
        if #box.counters > 0 then
            box.why = OB.Why(box.quest, box.counters, box.own[1])
            -- the counter text "Scavenger Paw: 0/6" shows as "Scavenger Paw" (the count is on the right)
            for _, c in ipairs(box.counters) do
                if c.need then c.text = ItemName(c.text) end
            end
        end
    end
    -- v0.2 First Aid tips (Engine\FirstAid.lua) in a box of their own
    local fa = ns.FirstAid and ns.FirstAid.Lines() or {}
    if #fa > 0 then
        local texts = {}
        for i, t in ipairs(fa) do texts[i] = Cap(t) end
        list[#list + 1] = { key = "firstaid", title = L().OPTBOX_FIRSTAID, counters = {}, texts = texts,
            skip = "firstaid", firstAid = true }
    end
    local more = math.max(0, #list - OB.MAX)
    for i = #list, OB.MAX + 1, -1 do list[i] = nil end
    return list, more
end

-- [Skip it]: the quest's "Not doing this quest" (its box and its later steps go; Undo brings them back), a step
-- without a quest is skipped, the First Aid box turns the First Aid tips off (the setting brings them back).
-- Plain clicks only; the engine's actions are fine in combat.
function OB.Skip(box)
    if type(box) ~= "table" then return false end
    local E = ns.Engine
    if box.skip == "quest" and box.quest then
        local done = E.NotDoing(box.quest)
        -- the other quests in this box go with it; one Undo brings them all back (the first one's snapshot)
        for _, q in ipairs(box.also or {}) do
            local last = E.undo[#E.undo]
            E.NotDoing(q)
            if done and E.undo[#E.undo] ~= last then table.remove(E.undo) end
        end
        return done
    end
    if box.skip == "firstaid" then
        ns.Settings.Set("firstAidSteps", false)
        if ns.FirstAid and ns.FirstAid.Update then ns.FirstAid.Update() end
        if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
        return true
    end
    if box.stepId then return E.Skip(box.stepId) end
    return false
end

-- ------------------------------------------------------------------ drawing (inside the current step's row)
OB.GAP, OB.PADX, OB.PADY = 6, 7, 4
OB.WHY_MAX = 3

local function Color(key, fallback) return Th.Has("color." .. key) and key or fallback end

local function SkipButton(row, bx)
    local b = CreateFrame("Button", nil, row)
    b:SetFrameLevel((row:GetFrameLevel() or 0) + 3)
    b.fill = K.Fill(b, "BACKGROUND", Color("optBoxButton", "buttonHoverBg"))
    b.fill:SetAllPoints()
    b.hover = K.Fill(b, "BACKGROUND", "buttonHoverBg", 1)
    b.hover:SetAllPoints()
    b.hover:Hide()
    b.edges = {}
    for i = 1, 4 do b.edges[i] = K.Fill(b, "BORDER", Color("optBoxEdge", "border")) end
    local hair = K.Hair(1)
    local e = b.edges
    e[1]:SetPoint("TOPLEFT") e[1]:SetPoint("TOPRIGHT") e[1]:SetHeight(hair)
    e[2]:SetPoint("BOTTOMLEFT") e[2]:SetPoint("BOTTOMRIGHT") e[2]:SetHeight(hair)
    e[3]:SetPoint("TOPLEFT") e[3]:SetPoint("BOTTOMLEFT") e[3]:SetWidth(hair)
    e[4]:SetPoint("TOPRIGHT") e[4]:SetPoint("BOTTOMRIGHT") e[4]:SetWidth(hair)
    b.text = K.Text(b, "small", "text", "CENTER")
    b.text:SetPoint("CENTER")
    b:SetScript("OnEnter", function(self)
        self.hover:Show()
        K.Tooltip(self, L().OPTBOX_SKIP, { bx.box and bx.box.skip == "firstaid" and L().OPTBOX_SKIP_TIP_FA
            or L().OPTBOX_SKIP_TIP })
    end)
    b:SetScript("OnLeave", function(self) self.hover:Hide() K.HideTooltip() end)
    b:SetScript("OnClick", function() ns.Errors.Click("ui", OB.Skip, bx.box) end)
    return b
end

local function Box(row, i)
    row.optBoxes = row.optBoxes or {}
    local bx = row.optBoxes[i]
    if bx then return bx end
    bx = { lines = {}, texts = {} }
    bx.hold = CreateFrame("Frame", nil, row)
    bx.bg = K.Slice(row, "round", Th.Size("cornerSquare"), Color("optBoxBg", "buttonHoverBg"), { rel = bx.hold, sub = 1 })
    if not bx.bg then
        bx.bgFlat = K.Fill(row, "BACKGROUND", Color("optBoxBg", "buttonHoverBg"), 1)
        bx.bgFlat:SetAllPoints(bx.hold)
    end
    bx.edges = {}
    local hair = K.Hair(1)
    for k = 1, 4 do bx.edges[k] = K.Fill(row, "BORDER", Color("optBoxEdge", "border")) end
    local e = bx.edges
    e[1]:SetPoint("TOPLEFT", bx.hold, "TOPLEFT") e[1]:SetPoint("TOPRIGHT", bx.hold, "TOPRIGHT") e[1]:SetHeight(hair)
    e[2]:SetPoint("BOTTOMLEFT", bx.hold, "BOTTOMLEFT") e[2]:SetPoint("BOTTOMRIGHT", bx.hold, "BOTTOMRIGHT") e[2]:SetHeight(hair)
    e[3]:SetPoint("TOPLEFT", bx.hold, "TOPLEFT") e[3]:SetPoint("BOTTOMLEFT", bx.hold, "BOTTOMLEFT") e[3]:SetWidth(hair)
    e[4]:SetPoint("TOPRIGHT", bx.hold, "TOPRIGHT") e[4]:SetPoint("BOTTOMRIGHT", bx.hold, "BOTTOMRIGHT") e[4]:SetWidth(hair)
    bx.head = K.Text(row, "small", Color("optBoxHead", "accentText"))
    bx.title = K.Text(row, "goal", "quest")
    bx.why = K.Text(row, "goal", "text.dim")
    bx.why:SetJustifyV("TOP")
    bx.right = K.Text(row, "goal", "goalCount", "RIGHT")
    bx.skip = SkipButton(row, bx)
    row.optBoxes[i] = bx
    return bx
end

local function Counter(row, bx, i)
    local c = bx.lines[i]
    if c then return c end
    local size = Th.Size("tile")
    c = { tile = K.Tile(row, size, 3), done = K.Tile(row, size, 3), open = K.Tile(row, size, 3) }
    K.SetTile(c.done, "done")
    K.SetTile(c.open, "open")
    c.done.base:SetAllPoints(c.tile.base)
    c.open.base:SetAllPoints(c.tile.base)
    c.text = K.Text(row, "goal", "goal")
    c.text:SetJustifyV("MIDDLE")
    c.right = K.Text(row, "goal", "goalCount", "RIGHT")
    c.right:SetJustifyV("MIDDLE")
    bx.lines[i] = c
    return c
end

local function TextLine(row, bx, i)
    local t = bx.texts[i]
    if t then return t end
    t = K.Text(row, "goal", "goal")
    t:SetJustifyV("TOP")
    bx.texts[i] = t
    return t
end

local function HideCounter(c)
    K.TileShown(c.tile, false)
    K.TileShown(c.done, false)
    K.TileShown(c.open, false)
    c.text:Hide()
    c.right:Hide()
end

local function HideBox(bx)
    bx.box = nil
    bx.hold:Hide()
    K.SliceShown(bx.bg, false)
    if bx.bgFlat then bx.bgFlat:Hide() end
    for _, e in ipairs(bx.edges) do e:Hide() end
    bx.head:Hide()
    bx.title:Hide()
    bx.why:Hide()
    bx.right:Hide()
    bx.skip:Hide()
    for _, c in ipairs(bx.lines) do HideCounter(c) end
    for _, t in ipairs(bx.texts) do t:Hide() end
end

-- A wrapping text measured at its real width: up to `max` lines, the text gets exactly its lines. Returns its height.
local function Wrapped(fs, text, top, x0, x1, row, LG, max)
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", row, "TOPLEFT", x0, -top)
    fs:SetPoint("TOPRIGHT", row, "TOPRIGHT", -x1, -top)
    fs:SetWordWrap(true)
    if fs.SetMaxLines then fs:SetMaxLines(max) end
    fs:SetText(text)
    fs:SetHeight(LG * max)
    local sh = fs:GetStringHeight() or 0
    local fsz = Th.FontSize("goal")
    local n = 1
    for k = 2, max do if sh > fsz * (k - 0.4) then n = k end end
    fs:SetHeight(LG * n)
    fs:Show()
    return LG * n
end

local function CountText(box)
    local parts = {}
    for _, c in ipairs(box.counters) do
        if c.need and c.need > 1 then parts[#parts + 1] = ("%d/%d"):format(c.have or 0, c.need) end
    end
    return table.concat(parts, "  ")
end

local function TitleText(box)
    local t = tostring(box.title or "")
    if box.xp then t = t .. "  " .. Th.Wrap("text.dim", ns.U.Fill(L().OPTBOX_XP, { xp = ns.Locale.BigNumber and
        ns.Locale.BigNumber(box.xp) or box.xp })) end
    return t
end

-- Draws d.boxes (+ d.boxMore) under the row's goals from height h; returns the row's new height. reserve = units kept
-- free on the right. d.boxSmall: one compact line per box.
function OB.Draw(row, d, h, reserve)
    local boxes = d.boxes or {}
    local LG, LS = Th.LineHeight("goal"), Th.LineHeight("small")
    local small = d.boxSmall and true or false
    local x0, xr = Th.Size("pad"), Th.Size("pad") + (reserve or 0)
    local PX, PY = OB.PADX, OB.PADY
    local ts = math.max(8, math.min(Th.Size("tile"), LG - 2))
    row.optBoxes = row.optBoxes or {}
    row.boxDrawn = {}
    for i, box in ipairs(boxes) do
        local bx = Box(row, i)
        bx.box = box
        row.boxDrawn[i] = bx
        local top = h + (i == 1 and OB.GAP or 4)
        local y = top
        bx.hold:Show()
        K.SliceShown(bx.bg, true)
        if bx.bgFlat then bx.bgFlat:Show() end
        for _, e in ipairs(bx.edges) do e:Show() end
        for _, c in ipairs(bx.lines) do HideCounter(c) end
        for _, t in ipairs(bx.texts) do t:Hide() end
        local skip = bx.skip
        skip.text:SetText(L().OPTBOX_SKIP)
        local bw = math.ceil(skip.text:GetStringWidth() or 30) + 12
        if small then
            -- one line: "Optional: The Damned" ..... 0/6  0/6  [Skip it]
            local lh = LG + 4
            bx.head:Hide()
            bx.why:Hide()
            skip:ClearAllPoints()
            skip:SetPoint("TOPRIGHT", row, "TOPRIGHT", -(xr + 3), -(y + 2))
            skip:SetSize(bw, lh - 4)
            skip:Show()
            local counts = CountText(box)
            bx.right:ClearAllPoints()
            bx.right:SetPoint("TOPRIGHT", row, "TOPRIGHT", -(xr + 3 + bw + 6), -(y + 2))
            bx.right:SetHeight(LG)
            bx.right:SetText(counts)
            bx.right:SetShown(counts ~= "")
            local rw = counts ~= "" and math.ceil(bx.right:GetStringWidth() or 0) + 8 or 0
            bx.title:ClearAllPoints()
            bx.title:SetPoint("TOPLEFT", row, "TOPLEFT", x0 + PX, -(y + 2))
            bx.title:SetPoint("TOPRIGHT", row, "TOPRIGHT", -(xr + 3 + bw + 6 + rw), -(y + 2))
            bx.title:SetHeight(LG)
            bx.title:SetWordWrap(false)
            bx.title:SetText(ns.U.Fill(L().OPTBOX_SMALL, { quest = tostring(box.title or "") }))
            bx.title:Show()
            y = y + lh
        else
            y = y + PY
            bx.head:ClearAllPoints()
            bx.head:SetPoint("TOPLEFT", row, "TOPLEFT", x0 + PX, -y)
            bx.head:SetPoint("TOPRIGHT", row, "TOPRIGHT", -(xr + PX), -y)
            bx.head:SetHeight(LS)
            bx.head:SetText(L().OPTBOX_HEAD)
            bx.head:Show()
            y = y + LS
            for k, c in ipairs(box.counters or {}) do
                local ln = Counter(row, bx, k)
                ln.tile.base:SetSize(ts, ts)
                ln.tile.base:ClearAllPoints()
                ln.tile.base:SetPoint("TOPLEFT", row, "TOPLEFT", x0 + PX + 4, -(y + (LG - ts) / 2))
                local kindTile = not c.done and c.kind and ns.Rows.GOAL_TILE[c.kind]
                if kindTile then K.SetTile(ln.tile, kindTile) end
                K.TileShown(ln.tile, kindTile and true or false)
                K.TileShown(ln.done, c.done and true or false)
                K.TileShown(ln.open, not kindTile and not c.done)
                ln.right:ClearAllPoints()
                ln.right:SetPoint("TOPRIGHT", row, "TOPRIGHT", -(xr + PX), -y)
                ln.right:SetHeight(LG)
                ln.right:SetText(c.need and c.need > 1 and ("%d/%d"):format(c.have or 0, c.need) or "")
                K.Color(ln.right, c.done and "goalDone" or "goalCount")
                ln.right:Show()
                local rw = (ln.right:GetText() or "") ~= "" and math.ceil(ln.right:GetStringWidth() or 0) + 6 or 0
                ln.text:ClearAllPoints()
                ln.text:SetPoint("TOPLEFT", row, "TOPLEFT", x0 + PX + 4 + Th.Size("tile") + 5, -y)
                ln.text:SetPoint("TOPRIGHT", row, "TOPRIGHT", -(xr + PX + rw), -y)
                ln.text:SetHeight(LG)
                ln.text:SetWordWrap(false)
                ln.text:SetText(c.text or "")
                K.Color(ln.text, c.done and "goalDone" or "goal")
                ln.text:Show()
                y = y + LG
            end
            bx.title:ClearAllPoints()
            bx.title:SetPoint("TOPLEFT", row, "TOPLEFT", x0 + PX, -y)
            bx.title:SetPoint("TOPRIGHT", row, "TOPRIGHT", -(xr + PX), -y)
            bx.title:SetHeight(LG)
            bx.title:SetWordWrap(false)
            bx.title:SetText(TitleText(box))
            bx.title:Show()
            y = y + LG
            if type(box.why) == "string" and box.why ~= "" then
                y = y + Wrapped(bx.why, box.why, y, x0 + PX, xr + PX, row, LG, OB.WHY_MAX)
            else
                bx.why:Hide()
            end
            for k, text in ipairs(box.texts or {}) do
                local t = TextLine(row, bx, k)
                K.Color(t, "goal")
                y = y + Wrapped(t, text, y, x0 + PX, xr + PX, row, LG, 3)
            end
            bx.right:Hide()
            -- [Skip it] at the bottom right
            local bh = LS + 4
            y = y + 2
            skip:ClearAllPoints()
            skip:SetPoint("TOPRIGHT", row, "TOPRIGHT", -(xr + PX), -y)
            skip:SetSize(bw, bh)
            skip:Show()
            y = y + bh + PY
        end
        bx.hold:ClearAllPoints()
        bx.hold:SetPoint("TOPLEFT", row, "TOPLEFT", x0, -top)
        bx.hold:SetPoint("TOPRIGHT", row, "TOPRIGHT", -xr, -top)
        bx.hold:SetHeight(y - top)
        bx.top, bx.bottom = top, y
        h = y
    end
    for i = #boxes + 1, #row.optBoxes do HideBox(row.optBoxes[i]) end
    -- "+n more optional"
    if (d.boxMore or 0) > 0 and #boxes > 0 then
        if not row.boxMore then row.boxMore = K.Text(row, "small", "text.dim") end
        local m = row.boxMore
        m:ClearAllPoints()
        m:SetPoint("TOPLEFT", row, "TOPLEFT", x0 + PX, -(h + 2))
        m:SetPoint("TOPRIGHT", row, "TOPRIGHT", -xr, -(h + 2))
        m:SetHeight(LS)
        m:SetText(ns.U.Fill(L().OPTBOX_MORE, { n = d.boxMore }))
        m:Show()
        h = h + 2 + LS
    elseif row.boxMore then
        row.boxMore:Hide()
    end
    return h
end

function OB.Hide(row)
    for _, bx in ipairs(row.optBoxes or {}) do HideBox(bx) end
    if row.boxMore then row.boxMore:Hide() end
    row.boxDrawn = nil
end

-- The height one box takes in small mode (UI.FitSmall counts with it).
function OB.SmallHeight(first)
    return (first and OB.GAP or 4) + Th.LineHeight("goal") + 4
end

-- ------------------------------------------------------------------ in-game self-check
-- Every drawn box has its header (full mode), a title, a shown [Skip it] inside the box, and an icon on every open
-- counter; no box runs into the next one.
ns.SelfChecks = ns.SelfChecks or {}
ns.SelfChecks[#ns.SelfChecks + 1] = { label = "optional box", fn = function(h)
    h.Count()
    local UI = ns.UI
    local m = UI and UI.model
    local row = UI and UI.rows and UI.rows[1]
    if not (m and m.state == "guide" and row and row:IsShown()) then return end
    local n, prevBottom = 0, nil
    for i, bx in ipairs(row.boxDrawn or {}) do
        n = n + 1
        local box = bx.box
        if not box then h.Problem("optional box " .. i .. ": no data") else
            if (bx.title:GetText() or "") == "" then h.Problem("optional box " .. i .. ": no title") end
            if not bx.skip:IsShown() then h.Problem("optional box " .. i .. ": no Skip button") end
            if prevBottom and bx.top < prevBottom then h.Problem("optional box " .. i .. ": runs into the box above") end
            prevBottom = bx.bottom
            if not UI.Small() then
                for k, c in ipairs(box.counters or {}) do
                    local ln = bx.lines[k]
                    if not (ln and ln.text:IsShown()) then h.Problem("optional box " .. i .. ": counter " .. k .. " not drawn")
                    elseif not c.done and not (ln.tile.base:IsShown() or ln.open.base:IsShown()) then
                        h.Problem("optional box " .. i .. ": counter " .. k .. " has no icon")
                    end
                end
            end
        end
    end
    h.Info("optional box: " .. n .. " shown")
end }
