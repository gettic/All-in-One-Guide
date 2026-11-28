-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The 3D viewer (v0.3): one PlayerModel frame `AllinOneGuideModel` that shows the NPC or mob the current step is
-- about. Setting modelPos: "now" (default, "Inside the window") = a square at the step block's top-left in the one
-- window, the step text right of it and the goal lines under it (UI\Window.lua + UI\Rows.lua `lean`; stays frozen in
-- combat). Or docked to the window: left / right / below, or free. Display only:
-- no targeting, no reading of other units, nothing secure (PlayerModel isn't protected, so it may move in combat).
--   * target, in order: a hunt-path target (SetTarget(npc, "hunt"), static pack data only, never a live
--     "nearest mob"), else the step's `model` (a display id), `targetNpc`, `npc`
--   * load: SetCreature(npc) first (by NPC id, the client's own model files); when no model file shows after
--     OnModelLoaded or CHECK_AFTER s, SetDisplayInfo(ns.ModelIds[npc]); then the fallback card (our own badge
--     art + "No 3D view"). Only when the target (or the SD / HD answer) changes.
--   * go-to steps (setting modelMurloc): a walking murloc (MV.MurlocChain: Azurky -> Murky), else the go-to picture
--   * hidden: setting off, safe mode, window hidden / suppressed, small mode, no target, in combat
--     (modelHideCombat; off = it stays but freezes: no reload until the fight ends)
--   * the frame is built the first time it shows (setting off = no frame); ClearModel after CLEAR_AFTER s hidden
--   * mouse: drag turns it (OnUpdate only while dragging), wheel zooms, double-click resets, right-click menu,
--     Shift+drag moves it in "free" position
--   ns.ModelView.Update(), .TargetFor(step), .SetTarget(npc, source), .Why(), .Place(), .Misplaced()
local _, ns = ...
local Th, K, Co = ns.Theme, ns.UIKit, ns.Compat
local MV = {
    NAME = "AllinOneGuideModel", POSITIONS = { "now", "left", "right", "below", "free" },
    ZOOM_MAX = 0.8, ZOOM_STEP = 0.1, TURN = 0.02, CHECK_AFTER = 0.5, CLEAR_AFTER = 30, DOUBLE = 0.35,
    -- beta.13 (the user: "rotate the 3d model a little so you dont see it straight on ... more like 45"): every new
    -- model starts turned FACING radians (45 degrees) toward the window's text; positive = toward the screen's
    -- right (SetRotation / SetFacing turn counter-clockwise seen from above; 0 looks at the camera)
    FACING = math.pi / 4,
    -- go-to steps (the user, 2026-11-26: "for that walking steps can we use a murloc walking?", their pick "Try
    -- Azurky, else Murky"): a baby murloc walking on the spot instead of the go-to picture. Display only (tos
    -- 2026-11-26). Chain: Azurky (the Forever shop pet, creature AZURKY: its display id from the pet journal, else
    -- SetCreature) -> Murky (display MURKY, 1.12 data) -> the go-to picture. A murloc that doesn't load (no model
    -- file after OnModelLoaded / CHECK_AFTER) or has no Walk animation is skipped for the rest of the session.
    AZURKY = 275487, MURKY = 15369, WALK = 4,
    -- beta.14 zoom drift: the wheel moves the camera straight in (SetCamDistanceScale, 1 at zoom 0 down to CAM_NEAR
    -- at ZOOM_MAX); SetPortraitZoom stays 0 (see Zoomed)
    CAM_NEAR = 0.45,
    zoom = 0, loads = 0, token = 0, murlocBad = {},
}
ns.ModelView = MV
local TWO_PI = math.pi * 2
-- The start facing: toward the text, so turned to the left when the view is docked right of the window.
function MV.DefaultFacing()
    local pos = ns.Settings and ns.Settings.Get and ns.Settings.Get("modelPos")
    local a = pos == "right" and -MV.FACING or MV.FACING
    return a % TWO_PI
end
MV.facing = MV.FACING

local function S() return ns.Settings end
local function L() return ns.L end
local function PosInt(v) return type(v) == "number" and v > 0 and v == math.floor(v) and v or nil end

-- ------------------------------------------------------------------ what to show
-- { npc, display, key } or { picture = true, item | kind, key } or nil (no step).
-- beta.13 (the user: "why are we switching the 3d viewer off? ... it makes the look of the guide jump around", their
-- pick "Big step picture"): a step without a unit shows a big picture in the same frame instead of hiding it: the
-- step's own item (II.Ids: item, useItem, cond item=) or else its kind tile (accept, turn in, go to ...).
function MV.TargetFor(step)
    local h = MV.hunt
    local model = step and PosInt(step.model)
    if h then
        -- the hunt's mob is the step's own mob: the step's display override (`model`) still wins, as the step's own
        -- target (same key: no reload when the hunt starts / stops). Since the spot data has the mob's spawns, a
        -- hunt runs on such steps too (e.g. Elwynn wolves 299@1429).
        if model and h == (PosInt(step.targetNpc) or PosInt(step.npc)) then
            return { display = model, key = "d" .. model, source = "step" }
        end
        return { npc = h, display = ns.ModelIds and ns.ModelIds[h], key = "n" .. h, source = "hunt" }
    end
    if not step then return nil end
    if model then return { display = model, key = "d" .. model, source = "step" } end
    local npc = PosInt(step.targetNpc) or PosInt(step.npc)
    if npc then return { npc = npc, display = ns.ModelIds and ns.ModelIds[npc], key = "n" .. npc, source = "step" } end
    -- 2026-11-28 3D models plan (plans\3d-models\plan.md; the user: "when ever we can dont use icons in teh 3d viwer
    -- use ingame art or 3d models"): a step without an NPC of its own shows a real model from our data first,
    -- then the game's own art (quest marker, item icon, taxi texture), our glyph only last.
    local kind = MV.KindOf(step)
    local q = PosInt(step.quest)
    -- accept / turn-in: the quest's starter / ender (Data\QuestGivers.lua; the user, beta.2: "it says turn in mindless
    -- ones ... I can see the NPC ... still in the 3D viewer, there's just a question mark")
    local g = q and ns.QuestGivers and ns.QuestGivers[q]
    local who = g and ((step.type == "accept" and g[1]) or (step.type == "turnin" and g[2])) or nil
    if who and who > 0 then
        return { npc = who, display = ns.ModelIds and ns.ModelIds[who], key = "n" .. who, source = "giver", fallback = kind }
    end
    local t = who and who < 0 and MV.ObjectTarget(-who, kind, "giver")
    if t then return t end
    -- service steps (get flight path, set hearth, train): the nearest flight master / innkeeper / your trainer
    local svc = MV.ServiceNpc(step)
    if svc then
        return { npc = svc, display = ns.ModelIds and ns.ModelIds[svc], key = "n" .. svc, source = "service",
            fallback = kind, thenUnit = true }
    end
    local II = ns.ItemIcons
    local item = II and II.Ids and II.Ids(step)[1]
    if not item and step.type == "accept" and q and ns.QuestItemStart then item = PosInt(ns.QuestItemStart[q]) end
    -- an item: its own 3D model (SetItem) when the client has one, else its game icon
    if item then return { item = item, itemModel = true, key = "i" .. item, source = "step", kind = kind } end
    -- v0.2.8 (the user: "for step 4 there are no 3d models for the zombies i need to kill"): an objective step that
    -- names no mob shows the quest's own mobs (Data\QuestMobs.lua: the kill targets, then who drops its items),
    -- taking turns every MOB_TURN s when there are several (MV.mobI)
    local mobs = MV.MobsFor(step)
    if mobs then
        local sk = tostring(step.id or step)
        if MV.mobStep ~= sk then MV.mobStep, MV.mobI = sk, 1 end
        local i = ((MV.mobI or 1) - 1) % #mobs + 1
        local id = mobs[i]
        local info = ns.QuestMobInfo and ns.QuestMobInfo[id]
        return { npc = id, display = ns.ModelIds and ns.ModelIds[id] or (info and info[1]) or nil, key = "n" .. id,
            source = "step", mobs = mobs, mobI = i }
    end
    -- an objective with no mob: the quest's game object (a crate, a plant, a ritual circle), else your character
    local objs = step.type == "objective" and q and ns.QuestObjects and ns.QuestObjects[q]
    t = objs and MV.ObjectTarget(objs[1], kind, "object")
    if t then t.thenUnit = true return t end
    if kind == "goto" and S().Get("modelMurloc") then
        local chain = MV.MurlocChain()
        if chain[1] then return { murloc = true, chain = chain, i = 1, kind = kind, key = "w", source = "step" } end
    end
    if kind == "goto" then return { picture = true, kind = kind, key = "k" .. kind, source = "step" } end
    -- fly: the faction's flight mount, else the game's taxi texture
    if step.type == "fly" then
        local m = MV.MountFor(step)
        return { npc = m, display = ns.ModelIds and ns.ModelIds[m], key = "m" .. m, source = "mount", mount = true,
            kind = kind, texture = MV.TAXI_TEXTURE }
    end
    -- accept / turn-in with nothing known: the game's quest marker
    if step.type == "accept" or step.type == "turnin" then
        return { picture = true, kind = kind, key = "k" .. kind, source = "step" }
    end
    -- everything else (hearth, level, note, grind, train / set hearth without a service NPC, objectives with nothing
    -- known): your own character; hearth falls back to the hearthstone's icon
    return { unit = "player", key = "u" .. kind, source = "self", kind = kind,
        item = (step.type == "hearth" or step.type == "sethearth") and MV.HEARTHSTONE or nil }
end

-- A game object's model target (Data\ObjectModels.lua: entry -> model file id), or nil when we have no file.
function MV.ObjectTarget(entry, kind, source)
    local file = entry and ns.ObjectModels and PosInt(ns.ObjectModels[entry])
    if not file then return nil end
    return { object = entry, file = file, key = "o" .. entry, source = source, fallback = kind }
end

-- Flight mounts (cmangos creature_template, plans\3d-models\plan.md): gryphon (Alliance, Eastern Kingdoms),
-- hippogryph (Alliance, Kalimdor), wind rider (Horde), bat (Horde: Tirisfal / Silverpine / Undercity). By the step's
-- map and your faction: an estimate (the client's taxi node data isn't in cmangos).
MV.MOUNTS = { gryphon = 541, hippogryph = 3837, windrider = 2224, bat = 3574 }
MV.KALIMDOR = {}
for _, m in ipairs({ 1411, 1412, 1413, 1414, 1438, 1439, 1440, 1441, 1442, 1443, 1444, 1445, 1446, 1447, 1448, 1449,
    1450, 1451, 1452, 1454, 1456, 1457 }) do MV.KALIMDOR[m] = true end
MV.BAT_MAPS = { [1420] = true, [1421] = true, [1458] = true }
-- the game's own taxi texture (named in Blizzard_UIPanels_Game\Shared\TaxiFrame.lua, Forever) and the hearthstone
MV.TAXI_TEXTURE = "Interface\\TaxiFrame\\UI-Taxi-Icon-Green"
MV.HEARTHSTONE = 6948
function MV.MountFor(step, faction)
    faction = faction or (Co.Player and Co.Player().faction)
    local m = type(step) == "table" and step.map
    if faction == "Horde" then return (m and MV.BAT_MAPS[m]) and MV.MOUNTS.bat or MV.MOUNTS.windrider end
    return (m and MV.KALIMDOR[m]) and MV.MOUNTS.hippogryph or MV.MOUNTS.gryphon
end

-- The nearest service NPC for a get-flight-path / set-hearth / train step without one (Data\ServiceNpcs.lua): a
-- creature id, per class for train steps (class = a class file name, default yours), or nil.
function MV.ServiceNpc(step, class)
    local v = ns.ServiceNpcs and type(step) == "table" and step.id and ns.ServiceNpcs[step.id]
    if type(v) == "table" then
        class = class or (Co.Player and Co.Player().class)
        return class and PosInt(v[class]) or nil
    end
    return PosInt(v)
end

-- The quest's mobs for an objective step with no mob of its own (a list of creature ids), or nil.
function MV.MobsFor(step)
    if type(step) ~= "table" or step.type ~= "objective" then return nil end
    local q = PosInt(step.quest)
    local list = q and ns.QuestMobs and ns.QuestMobs[q]
    if type(list) == "table" and list[1] then return list end
    return nil
end

-- Several mobs: the next one after MOB_TURN s while the view shows it (held while you turn it, drag, or fight).
MV.MOB_TURN = 5
function MV.ScheduleTurn()
    MV.turnSeq = (MV.turnSeq or 0) + 1
    local t = MV.target
    if not (t and t.mobs and #t.mobs > 1) then return end
    local seq = MV.turnSeq
    Co.After(MV.MOB_TURN, function()
        if seq ~= MV.turnSeq then return end
        local cur = MV.target
        if not (cur and cur.mobs and #cur.mobs > 1 and MV.frame and MV.frame:IsShown()) then return end
        if MV.dragging or MV.turned or Co.InCombat() then
            MV.ScheduleTurn()
            return
        end
        MV.mobI = (cur.mobI or 1) % #cur.mobs + 1
        MV.turns = (MV.turns or 0) + 1
        ns.Errors.Call("model", MV.Update)
    end)
end

-- The murlocs still worth trying this session, in order: Azurky by its journal display id, Azurky by creature id,
-- Murky by display id (entries in MV.murlocBad failed before). The journal is read once per session.
function MV.MurlocChain()
    if MV.azurkyDisplay == nil then MV.azurkyDisplay = Co.PetDisplay and Co.PetDisplay(MV.AZURKY) or false end
    local all = {}
    if MV.azurkyDisplay then
        all[#all + 1] = { name = "Azurky", display = MV.azurkyDisplay, key = "d" .. MV.azurkyDisplay }
    end
    all[#all + 1] = { name = "Azurky", creature = MV.AZURKY, key = "c" .. MV.AZURKY }
    all[#all + 1] = { name = "Murky", display = MV.MURKY, key = "d" .. MV.MURKY }
    local list = {}
    for _, e in ipairs(all) do
        if not MV.murlocBad[e.key] then list[#list + 1] = e end
    end
    return list
end

-- One line for the self-test: which murloc walks, which failed, or why none.
function MV.MurlocState()
    if not S().Get("modelMurloc") then return "off" end
    local failed = {}
    for key in pairs(MV.murlocBad) do failed[#failed + 1] = key end
    table.sort(failed)
    local bad = #failed > 0 and " (failed: " .. table.concat(failed, ", ") .. ")" or ""
    local t = MV.target
    if t and t.murloc and MV.result == "murloc" then
        local e = t.chain[t.i]
        return ("%s walking (%s)%s"):format(e.name, e.display and "display " .. e.display or "creature " .. e.creature, bad)
    end
    if t and t.murloc and t.picture then return "none loaded: go-to picture" .. bad end
    if t and t.murloc then return "loading " .. ((t.chain[t.i] or {}).name or "?") .. bad end
    if #failed > 0 and not MV.MurlocChain()[1] then return "none loaded: go-to picture" .. bad end
    return "not on a go-to step" .. bad
end

-- The step's tile kind as its row shows it (the verb at the start of its text, else its type).
function MV.KindOf(step)
    local UI, g = ns.UI, ns.Engine.Focused and ns.Engine.Focused()
    if UI and UI.Verb and g then
        local ok, _, kind = pcall(UI.Verb, step, g:Top():Text(step))
        if ok and type(kind) == "string" then return kind end
    end
    return K.TileKind(step)
end

-- The hunt path's contract (plans\model-viewer\plan.md section 8): its current segment's mob from its static
-- data; source "hunt" wins while set, nil clears it. Anything else is ignored.
function MV.SetTarget(npc, source)
    if source ~= "hunt" then return false end
    local step = ns.Engine.Current()
    local before = MV.InsideSlot(step)
    MV.hunt = PosInt(npc)
    -- inside the NOW window: only when the row must make (or give back) room, redraw the guide on the next
    -- frame (never from inside the caller: the hunt path calls this while the arrow is being aimed)
    if (before ~= nil) ~= (MV.InsideSlot(step) ~= nil) and ns.UI and ns.UI.frame then
        Co.After(0, function()
            ns.Errors.Call("ui", ns.UI.Refresh)
            ns.Errors.Call("model", MV.Update)
        end)
    end
    MV.Update()
    return true
end

-- Inside the window (position "now", the default): the square in the step block.
function MV.InsideMode()
    return S().Get("modelPos") == "now"
end

-- The view's width and height from the settings alone (the window keeps this room for it whether a step has a
-- model or not), or nil when the view isn't inside (off / another position / small mode / safe mode).
-- 2026-11-28 (the user: "B: 3:4 portrait", "I still only want one size for the 3D viewer"): a 3:4 portrait,
-- size.modelInside x size.modelInsideH (72 x 96); under 272 wide size.modelInsideMin wide at the same shape. The
-- size never depends on what it shows: every model is fitted into it by its camera (MV.FIT).
function MV.InsideSize()
    if not (S().Get("modelViewer") and MV.InsideMode()) or ns.safeMode or S().Get("small") then return nil end
    if not ns.Feature.IsOn("model") then return nil end
    local w = Th.Size("modelInside")
    local h = Th.Has("size.modelInsideH") and Th.Size("modelInsideH") or w
    if ns.UI and ns.UI.Width and ns.UI.Width() < 272 then
        local m = Th.Size("modelInsideMin")
        h, w = h * m / w, m
    end
    local k = S().Get("modelScale")
    return math.floor(w * k + 0.5), math.floor(h * k + 0.5)
end

-- The view's width and height (window units) when the step block shows the 3D view for this step, else nil.
-- Pure (UI\Window.lua Refresh asks it before laying out the row): the same rules as Why() below, so the room
-- is kept exactly when the viewer shows. A step with nothing to show (card targets) shows its tile and text from
-- the left; the card stands in only when a model fails to load.
function MV.InsideSlot(step)
    local w, h = MV.InsideSize()
    if not w or not step then return nil end
    -- (beta.13: every step has a model or a big picture: the room is always the view's)
    if not MV.TargetFor(step) then return nil end
    return w, h
end

-- Why it's hidden now, or nil when it shows.
-- Inside the NOW window it never hides for combat (the user's answer: "Stay, frozen"): the window's look
-- doesn't change in fights; it just doesn't load anything new until the fight ends.
function MV.Why()
    if not S().Get("modelViewer") then return "off" end
    if ns.safeMode then return "safe" end
    if not (ns.UI and ns.UI.IsShown and ns.UI.IsShown()) then return "window" end
    if ns.UI.suppressed then return "suppressed" end
    if S().Get("small") then return "small" end
    local inside = MV.InsideMode()
    if not inside and Co.InCombat() and S().Get("modelHideCombat") then return "combat" end
    -- (beta.13: no "none" for a step without a unit any more: it shows its big picture)
    if not MV.TargetFor(ns.Engine.Current()) then return "none" end
    return nil
end

-- ------------------------------------------------------------------ building
local function Edges(f)
    local e = {}
    local b = K.Hair(Th.Size("border"))
    for i, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local t = K.Fill(f, "BORDER", "modelEdge")
        if side == "TOP" or side == "BOTTOM" then
            t:SetPoint(side .. "LEFT", f, side .. "LEFT", 0, 0)
            t:SetPoint(side .. "RIGHT", f, side .. "RIGHT", 0, 0)
            t:SetHeight(b)
        else
            t:SetPoint("TOP" .. side, f, "TOP" .. side, 0, 0)
            t:SetPoint("BOTTOM" .. side, f, "BOTTOM" .. side, 0, 0)
            t:SetWidth(b)
        end
        e[i] = t
    end
    return e
end

local function Build()
    local CreateFrame = _G.CreateFrame
    local f = CreateFrame("Frame", MV.NAME, Co.UIParent())
    f:SetFrameStrata("MEDIUM")
    f:SetSize(Th.Size("modelW"), Th.Size("modelH"))
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    if f.EnableMouseWheel then f:EnableMouseWheel(true) end
    f:Hide()
    f.bg = K.Fill(f, "BACKGROUND", "modelBg")
    f.bg:SetAllPoints()
    f.edges = Edges(f)
    local m = CreateFrame("PlayerModel", nil, f)
    local inset = Th.Size("modelInset")
    m:SetPoint("TOPLEFT", f, "TOPLEFT", inset, -inset)
    m:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -inset, inset)
    m:EnableMouse(false)
    -- (beta.12 bug: no SetKeepModelOnHide; warcraft.wiki.gg API_PlayerModel_SetKeepModelOnHide marks it
    -- AllowedWhenUntainted, so an addon can't rely on it: MV.Update loads again whenever the view is shown again)
    if m.HasScript and m:HasScript("OnModelLoaded") then
        m:SetScript("OnModelLoaded", function() ns.Errors.Call("model", MV.Check, "loaded") end)
    end
    f.model = m
    -- the fallback card: the step's badge (our own art) and "No 3D view"
    local card = CreateFrame("Frame", nil, f)
    card:SetAllPoints()
    card.badge = K.Badge(card, 32)
    card.badge.disc:SetPoint("CENTER", card, "CENTER", 0, 10)
    card.text = K.Text(card, "goal", "modelText", "CENTER")
    card.text:SetPoint("TOP", card.badge.disc, "BOTTOM", 0, -6)
    card.text:SetText(L().MODEL_NONE)
    card:Hide()
    f.card = card
    -- beta.13 the big step picture (a step without a unit): the item's icon or the step's kind tile, centred
    local pic = CreateFrame("Frame", nil, f)
    pic:SetAllPoints()
    pic.icon = pic:CreateTexture(nil, "ARTWORK", nil, 1)
    pic.icon:SetPoint("CENTER")
    pic.icon:SetTexCoord(MV.PIC_CROP, 1 - MV.PIC_CROP, MV.PIC_CROP, 1 - MV.PIC_CROP)   -- (again after every SetTexture)
    pic.tile = K.Tile(pic, 32)
    pic.tile.base:SetPoint("CENTER")
    -- 2026-11-27 crisp kind picture (see MV.DrawPicture): a rounded plate (9-slice, native corners) in the kind's
    -- colour with the kind's 32 px glyph on top; nil plate = the theme has no slice art (the capped tile stands in)
    pic.plateFrame = CreateFrame("Frame", nil, pic)
    pic.plateFrame:SetPoint("CENTER")
    pic.plateFrame:SetSize(32, 32)
    pic.plate = K.Slice(pic.plateFrame, "round.s", MV.PLATE_CORNER, "tile.base", { layer = "ARTWORK", sub = 1 })
    pic.glyph = pic.plateFrame:CreateTexture(nil, "ARTWORK", nil, 3)
    pic.glyph:SetPoint("CENTER")
    pic.plateFrame:Hide()
    -- v0.2.8 the game's own quest marker (atlas by name) for accept / turn-in steps
    pic.marker = pic:CreateTexture(nil, "ARTWORK", nil, 2)
    pic.marker:SetPoint("CENTER")
    pic.marker:Hide()
    pic:Hide()
    f.pic = pic
    f:SetScript("OnMouseDown", function(self, button) ns.Errors.Call("model", MV.MouseDown, self, button) end)
    f:SetScript("OnMouseUp", function(self, button) ns.Errors.Call("model", MV.MouseUp, self, button) end)
    f:SetScript("OnMouseWheel", function(_, delta) ns.Errors.Call("model", MV.Zoom, delta) end)
    f:SetScript("OnEnter", function(self) ns.Errors.Call("model", MV.Tip, self) end)
    f:SetScript("OnLeave", function() K.HideTooltip() end)
    f:SetScript("OnHide", function(self)
        if MV.dragging then MV.dragging = nil self:SetScript("OnUpdate", nil) end
        if MV.moving then MV.moving = nil self:StopMovingOrSizing() end
    end)
    MV.frame = f
    return f
end
MV.Build = function() return MV.frame or Build() end

-- Inside the window: a rounded box (round.s at size.cornerButton) instead of the square fill + hairlines.
function MV.Round(on)
    local f = MV.frame
    if not f then return end
    if on and not f.round then
        f.round = K.Slice(f, "round", Th.Size("cornerButton"), "modelBg", { sub = -1 })
        f.roundEdge = K.Slice(f, "frame.border", Th.Size("cornerButton"), "modelEdge", { layer = "BORDER" })
        if not f.round then f.round = false end
    end
    local r = on and f.round and true or false
    K.SliceShown(f.round or nil, r)
    K.SliceShown(f.roundEdge or nil, r)
    f.bg:SetShown(not r)
    for _, e in ipairs(f.edges) do e:SetShown(not r) end
end

-- ------------------------------------------------------------------ placing
local function Scale()
    local s = ns.Overlay.WindowScale()
    if type(s) ~= "number" or s <= 0 then s = 1 end
    return s * S().Get("modelScale")
end

local function FreeSpot()
    local m = ns.DB.char and type(ns.DB.char.modules) == "table" and ns.DB.char.modules.model
    if type(m) ~= "table" or type(m.left) ~= "number" or type(m.top) ~= "number" then return nil end
    return m
end

local function CanSave() return not ns.safeMode and not (ns.DB.readOnly and ns.DB.readOnly.char) end

-- Remembers the free spot (UIParent units, so a size change keeps its top-left corner).
function MV.SaveSpot()
    local f, p = MV.frame, Co.UIParent()
    if not (f and p and CanSave()) then return false end
    local l, t, ps = f:GetLeft(), f:GetTop(), p:GetEffectiveScale()
    if not (l and t and ps and ps > 0) then return false end
    local k = f:GetEffectiveScale() / ps
    local m = ns.DB.Module("model", "char", 1)
    m.left, m.top = math.floor(l * k + 0.5), math.floor(t * k + 0.5)
    return true
end

-- The item / target buttons sit in a row above the window (not beside it): a left dock takes no room for them.
local function ButtonRoom() return 0 end

-- Which side it docks to: the wanted one, or another one when that has no room on the screen.
-- below -> above -> left / right (whichever fits) when the screen is too short for both.
function MV.Side(want, f, w)
    local p = Co.UIParent()
    if want == "free" or not (p and w) then return want end
    local ps = p:GetEffectiveScale()
    local wl, wr, wb, wt = w:GetLeft(), w:GetRight(), w:GetBottom(), w:GetTop()
    if not (ps and ps > 0 and wl and wr and wb and wt) then return want end
    local kw, kf = w:GetEffectiveScale() / ps, Scale() * (p:GetEffectiveScale() / ps)
    local gap = Th.Size("modelGap") * kw
    local vw, vh = Th.Size("modelW") * kf, Th.Size("modelH") * kf
    local pw, ph = p:GetWidth(), p:GetHeight()
    local roomL = wl * kw - gap - vw >= 0
    local roomR = wr * kw + gap + vw <= pw
    local top = wt * kw
    local roomB = wb * kw - gap - vh >= 0
    local roomA = top + gap + vh <= ph
    if want == "left" and not roomL and roomR then return "right" end
    if want == "right" and not roomR and roomL then return "left" end
    if want == "below" and not roomB then
        if roomA then return "above" end
        if roomL then return "left" end
        if roomR then return "right" end
    end
    return want
end

function MV.Place()
    local f, w, p = MV.frame, ns.UI and ns.UI.frame, Co.UIParent()
    if not f then return end
    if MV.InsideMode() and w then
        -- inside the window: a 3:4 portrait at the step block's top-left, the step text right of it (Refresh keeps
        -- the room)
        if f:GetParent() ~= w then f:SetParent(w) end
        local vw, vh = MV.InsideSize()
        if not vw then
            local k = S().Get("modelScale")
            vw = math.floor(Th.Size("modelInside") * k + 0.5)
            vh = math.floor((Th.Has("size.modelInsideH") and Th.Size("modelInsideH") or Th.Size("modelInside")) * k + 0.5)
        end
        f:SetScale(1)
        f:SetSize(vw, vh)
        f:ClearAllPoints()
        local x, y = ns.UI.SlotSpot()
        f:SetPoint("TOPLEFT", w, "TOPLEFT", x, -y)
        f:SetFrameLevel((w:GetFrameLevel() or 0) + 3)
        MV.side = "now"
        MV.Round(true)
        return
    end
    MV.Round(false)
    if p and f:GetParent() ~= p then f:SetParent(p) f:SetFrameStrata("MEDIUM") end
    local s = Scale()
    f:SetScale(s)
    f:SetSize(Th.Size("modelW"), Th.Size("modelH"))
    f:ClearAllPoints()
    local want = S().Get("modelPos")
    if want == "now" then want = "left" end   -- (inside not possible, e.g. small mode: the left dock)
    local side = MV.Side(want, f, w)
    MV.side = side
    local ms = S().Get("modelScale")
    local gap = Th.Size("modelGap") / ms   -- window units -> the viewer's own units
    if side == "free" or not w then
        local m = FreeSpot()
        local ps = p and p:GetEffectiveScale()
        if m and ps and ps > 0 then
            local k = f:GetEffectiveScale() / ps
            f:SetPoint("TOPLEFT", p, "BOTTOMLEFT", m.left / k, m.top / k)
        elseif w then
            f:SetPoint("TOPRIGHT", w, "TOPLEFT", -gap, -ButtonRoom() / ms)
        else
            f:SetPoint("CENTER", p, "CENTER", 0, 0)
        end
    elseif side == "right" or side == "left" then
        -- level with the window's top
        if side == "right" then
            f:SetPoint("TOPLEFT", w, "TOPRIGHT", gap, 0)
        else
            f:SetPoint("TOPRIGHT", w, "TOPLEFT", -gap, -ButtonRoom() / ms)
        end
    elseif side == "below" then
        f:SetPoint("TOPLEFT", w, "BOTTOMLEFT", 0, -gap)
    elseif side == "above" then
        f:SetPoint("BOTTOMLEFT", w, "TOPLEFT", 0, gap)
    else
        f:SetPoint("TOPRIGHT", w, "TOPLEFT", -gap, -ButtonRoom() / ms)
    end
end

-- Inside the window: at the step block's top-left under the title bar, the square's size, beside (never under)
-- the step text, and the row shows no number / icon. nil when right.
function MV.InsideProblem()
    local f = MV.frame
    local n = ns.UI and ns.UI.frame
    if not (n and n:IsShown()) then return "the window is hidden" end
    if f:GetParent() ~= n then return "not in the window" end
    local k = n:GetEffectiveScale()
    local function R(o)
        local l, r, b, t = o:GetLeft(), o:GetRight(), o:GetBottom(), o:GetTop()
        if not (l and r and b and t) then return nil end
        local e = o:GetEffectiveScale() / k   -- in the window's units
        return l * e, r * e, b * e, t * e
    end
    local fl, fr, fb, ft = R(f)
    local nl, nr, nb, nt = R(n)
    if not (fl and nl) then return nil end
    local want, wantH = ns.UI.slot, ns.UI.slotH or ns.UI.slot
    if want and (math.abs((fr - fl) - want) > 0.5 or math.abs((ft - fb) - wantH) > 0.5) then
        return ("size %.0fx%.0f, wanted %dx%d"):format(fr - fl, ft - fb, want, wantH)
    end
    local x, y = ns.UI.SlotSpot()
    if math.abs(fl - (nl + x)) > 0.5 or math.abs(ft - (nt - y)) > 0.5 then return "not at the window's left, under its title" end
    if fb < nb - 0.5 or fr > nr + 0.5 then return "sticks out of the window" end
    local row = ns.UI.rows and ns.UI.rows[1]
    if row and row:IsShown() and row:GetParent() == ns.UI.area and ns.UI.slot then
        if not row.lean then return "the step row still has its number / icon" end
        if row.num:IsShown() or row.badge.disc:IsShown() then return "the step number / icon still show" end
        local ln = row.lines and row.lines[1]
        local gt = ln and ln.text:IsShown() and ln.text:GetTop()
        if gt and gt * (row:GetEffectiveScale() / k) > fb + 0.5 then return "a goal line runs beside the 3D view" end
        local tl = R(row.text)
        if tl and tl < fr - 0.5 then return "the step text runs under the 3D view" end
    end
    return nil
end

-- nil when it sits where it should (or can't be judged now), else a short reason. Self-test + offline tests.
function MV.Misplaced()
    local f, w, p = MV.frame, ns.UI and ns.UI.frame, Co.UIParent()
    if not (f and w and p and f:IsShown() and w:IsShown()) or MV.side == "free" or MV.moving then return nil end
    if MV.side == "now" then return MV.InsideProblem() end
    local ps = p:GetEffectiveScale()
    local fl, fr, fb, ft = f:GetLeft(), f:GetRight(), f:GetBottom(), f:GetTop()
    local wl, wr, wb, wt = w:GetLeft(), w:GetRight(), w:GetBottom(), w:GetTop()
    if not (ps and fl and fr and fb and ft and wl and wr and wb and wt) then return nil end
    local kf, kw = f:GetEffectiveScale() / ps, w:GetEffectiveScale() / ps
    local want = Scale() * (p:GetEffectiveScale() / ps)
    if math.abs(kf - want) > 0.01 then return ("scale %.2f, wanted %.2f"):format(kf, want) end
    fl, fr, fb, ft = fl * kf, fr * kf, fb * kf, ft * kf
    wl, wr, wb, wt = wl * kw, wr * kw, wb * kw, wt * kw
    local gap = Th.Size("modelGap") * kw
    -- never on the guide window, also when the screen edge clamps it (beta.5)
    if fl < wr - 0.5 and fr > wl + 0.5 and fb < wt - 0.5 and ft > wb + 0.5 then return "covers the guide window" end
    -- clamped at a screen edge: the gaps aren't judged
    if fl < 0.5 or fb < 0.5 or fr > p:GetWidth() - 0.5 or ft > p:GetHeight() - 0.5 then return nil end
    local side = MV.side
    if side == "left" then
        if math.abs((wl - fr) - gap) > 1 then return ("left gap %.1f, wanted %.1f"):format(wl - fr, gap) end
        if math.abs((wt - ft) - ButtonRoom() * kw) > 1 then return "not under the step button / window top" end
    elseif side == "right" then
        if math.abs((fl - wr) - gap) > 1 then return ("right gap %.1f, wanted %.1f"):format(fl - wr, gap) end
        if math.abs(ft - wt) > 1 then return "not level with the window's top" end
    elseif side == "below" then
        if math.abs((wb - ft) - gap) > 1 then return ("gap below %.1f, wanted %.1f"):format(wb - ft, gap) end
        if math.abs(fl - wl) > 1 then return "not level with the window's left edge" end
    elseif side == "above" then
        if math.abs((fb - wt) - gap) > 1 then return ("gap above %.1f, wanted %.1f"):format(fb - wt, gap) end
        if math.abs(fl - wl) > 1 then return "not level with the window's left edge" end
    end
    return nil
end

-- ------------------------------------------------------------------ loading
-- SD / HD character models (#20): true / false, or nil when the game can't tell. Read on every update.
local function SD() return Co.SDModels() end

local function ShowCard(on)
    local f = MV.frame
    f.card:SetShown(on)
    f.model:SetShown(not on)
    f.pic:Hide()
    if on then
        local step = ns.Engine.Current()
        K.SetBadge(f.card.badge, step and K.BadgeKind(step) or "manual")
        f.card.text:SetText(L().MODEL_NONE)
    end
end

-- beta.13 the big step picture: PIC_SHARE of the frame's smaller side, centred; the item's icon (II.Icon: the
-- theme's unknown-item file until the game has it, then it is drawn again) or the kind tile. Never with the model.
MV.PIC_SHARE = 0.65
-- beta.13 bug (the user: "the new book in the 3d viwer have some white sports in the cornors"): a 1.x item icon's
-- bevelled border has light, rounded corners that reach further in than the 7 % crop, and at the big picture's
-- size the filtering pulls them in; the crop was also only set once at Build, never after SetTexture. Now 10 %,
-- set again after every SetTexture (as the step button does).
MV.PIC_CROP = 0.1
-- The kind picture (a step without a unit or item): kind -> its 32 x 32 glyph (glyphs.tga), drawn at most
-- PIC_GLYPH_MAX (its own size: crisp) and PIC_GLYPH_SHARE of the plate; the plate's corners PLATE_CORNER (round.s
-- has 8 px corners). PIC_TILE_MAX: the 16 px tile's biggest size when there is no plate (twice its art).
MV.PIC_GLYPH = { accept = "glyph.step.accept", turnin = "glyph.step.turnin", kill = "glyph.step.kill",
    loot = "glyph.step.collect", use = "glyph.step.useitem", ["goto"] = "glyph.step.goto", train = "glyph.step.train",
    fly = "glyph.step.fly", hearth = "glyph.step.hearth", note = "glyph.step.note", done = "glyph.step.done",
    -- (icon review #6: these kinds have their own row tiles now; the 3D view keeps their existing 32 px glyphs)
    level = "glyph.step.level", grind = "glyph.step.grind", getfp = "glyph.step.getfp", sethearth = "glyph.step.sethearth" }
MV.PIC_GLYPH_MAX, MV.PIC_GLYPH_SHARE, MV.PLATE_CORNER, MV.PIC_TILE_MAX = 32, 0.62, 8, 32
-- v0.2.8 (the user: "the new ! still look bad like the . is inside the l, can we change it to wows own quest marker
-- and the same for ? when we need to turn them in"): accept / turn-in steps show the game's own yellow quest marker,
-- by atlas name only (never copied), the first one this client has (C_Texture.GetAtlasInfo via ns.Atlas.Has):
-- "QuestNormal" (Blizzard_SharedMapDataProviders\QuestOfferDataProvider.xml:18, Forever) / "QuestTurnin" (its
-- turn-in partner) and "UI-QuestIcon-TurnIn-Normal" (Blizzard_POIButton\POIButton.lua:237). None = our plate + glyph.
-- Drawn at the atlas's own size times a whole number (MV.MarkerSize), so it stays sharp.
MV.PIC_MARKER = { accept = { "QuestNormal" }, turnin = { "QuestTurnin", "UI-QuestIcon-TurnIn-Normal" } }
MV.MARKER_MAX_X = 2   -- at most twice the atlas's own size

-- The marker atlas for a kind (the first the client has) and its own width / height, or nil.
function MV.MarkerFor(kind)
    local list = MV.PIC_MARKER[kind]
    if not (list and ns.Atlas) then return nil end
    for _, name in ipairs(list) do
        if ns.Atlas.Has(name) then
            local info = Co.AtlasInfo(name) or {}
            local w, h = tonumber(info.width) or 0, tonumber(info.height) or 0
            if w > 0 and h > 0 then return name, w, h end
        end
    end
    return nil
end

-- The marker's size in the room `room`: its own size x a whole number (1 .. MARKER_MAX_X) that fits, or scaled
-- down to fit when even its own size is too big.
function MV.MarkerSize(w, h, room)
    local k = math.min(MV.MARKER_MAX_X, math.floor(room / math.max(w, h)))
    if k >= 1 then return w * k, h * k end
    local s = room / math.max(w, h)
    return math.floor(w * s + 0.5), math.floor(h * s + 0.5)
end

function MV.DrawPicture()
    local f, t = MV.frame, MV.target
    if not (f and t and t.picture) then return end
    f.card:Hide()
    f.model:Hide()
    f.pic:Show()
    local w, h = f:GetWidth() or 0, f:GetHeight() or 0
    local size = math.max(16, math.floor(math.min(w, h) * MV.PIC_SHARE + 0.5))
    local pic = f.pic
    -- (3D models plan: the game's taxi texture for a fly step whose mount didn't load; a texture that doesn't load
    -- falls to the kind picture below)
    local texOk = not t.item and t.texture and pic.icon:SetTexture(t.texture) ~= false
    if t.item or texOk then
        local II = ns.ItemIcons
        if t.item then pic.icon:SetTexture(II and II.Icon(t.item) or Th.File("itemUnknown")) end
        pic.icon:SetTexCoord(MV.PIC_CROP, 1 - MV.PIC_CROP, MV.PIC_CROP, 1 - MV.PIC_CROP)
        pic.icon:SetSize(size, size)
        pic.icon:Show()
        K.TileShown(pic.tile, false)
        pic.plateFrame:Hide()
        pic.marker:Hide()
        MV.picLook, MV.picMarker = "icon", nil
    else
        pic.icon:Hide()
        local kt, glyph = K.TILE[t.kind], MV.PIC_GLYPH[t.kind]
        local marker, mw, mh = MV.MarkerFor(t.kind)
        MV.picMarker = marker
        if marker and pic.marker.SetAtlas then
            -- the game's own quest marker (v0.2.8)
            K.TileShown(pic.tile, false)
            pic.plateFrame:Hide()
            pic.marker:SetTexCoord(0, 1, 0, 1)
            pic.marker:SetAtlas(marker)
            local w2, h2 = MV.MarkerSize(mw, mh, size)
            pic.marker:SetSize(w2, h2)
            pic.marker:Show()
            MV.picLook = "marker"
            MV.picMarkerSize = { w2, h2, mw, mh }
        elseif pic.plate and kt and glyph then
            pic.marker:Hide()
            -- bug 2026-11-27 (the user: "for the fist step as unded there is a yellow ! in the 3d viewer, it looks bad
            -- and pixilated"): the kind tile is 16 x 16 art (round.tga, shown 12-16 px) and was stretched to PIC_SHARE
            -- of the view (about 52 px inside the window, 98 px docked): blocky. Now a 9-slice plate (its corners stay
            -- at their native 8 px, only the flat middle stretches) and the kind's 32 x 32 glyph at its own size.
            K.TileShown(pic.tile, false)
            pic.plateFrame:SetSize(size, size)
            K.TintSlice(pic.plate, kt[2])
            local g = math.min(MV.PIC_GLYPH_MAX, math.floor(size * MV.PIC_GLYPH_SHARE + 0.5))
            Th.Glyph(pic.glyph, glyph)
            pic.glyph:SetVertexColor(Th.Color(kt[3]))
            pic.glyph:SetSize(g, g)
            pic.plateFrame:Show()
            MV.picLook, MV.picGlyph = "plate", g
        else
            -- no slice art in this theme (or no glyph for the kind): the tile, never past twice its 16 px art
            pic.plateFrame:Hide()
            pic.marker:Hide()
            local s = math.min(size, MV.PIC_TILE_MAX)
            pic.tile.base:SetSize(s, s)
            K.SetTile(pic.tile, t.kind)
            K.TileShown(pic.tile, true)
            MV.picLook, size = "tile", s
        end
    end
    MV.picSize = size
end

-- Turns the model to MV.facing. beta.13 bug (the user: "after we have rotated the 3d model. when i now zoom in the
-- model moves other to the rigth side and are not centered anymore"): SetFacing (SimpleModel) turns the model in
-- world space round its root, while SetPortraitZoom aims the camera at the model's portrait point as it was before
-- the turn, so with any turn (the 45-degree start, a drag) zooming in slid the model sideways. SetRotation
-- (CharacterModelBase, FrameAPICharacterModelBaseDocumentation:229) turns it under the portrait camera, and is what
-- Blizzard pairs with SetPortraitZoom (Blizzard_SharedXML\Mainline\ModelFrames.lua:19/48/60). SetFacing only when a
-- client has no SetRotation. MV.turnBy says which one was used (the self-check reads GetFacing only for SetFacing).
local function Turn(m)
    if m.SetRotation then
        m:SetRotation(MV.facing, false)
        MV.turnBy = "rotation"
    elseif m.SetFacing then
        m:SetFacing(MV.facing)
        MV.turnBy = "facing"
    end
end
MV.Turn = Turn

-- The camera distance for a zoom level: 1 (whole model) at 0, CAM_NEAR at ZOOM_MAX.
function MV.CamScale(zoom)
    local z = ns.U.Clamp(zoom or 0, 0, MV.ZOOM_MAX)
    return 1 - (1 - MV.CAM_NEAR) * z / MV.ZOOM_MAX
end

-- Zooms the model. beta.14 bug (the user: "the 3d model still moves over to the rigth on zoom!"): the beta.14 fix
-- (SetRotation instead of SetFacing) wasn't the cause. SetPortraitZoom doesn't move the camera straight in: it
-- slides the camera from the whole-model view toward the model's portrait (head) point, and on a turned model that
-- point sits off to one side (a head ahead of the root, like a kobold's, turned 45 degrees), so the more you zoom
-- the further the view slides sideways, whichever way the model was turned. SetCamDistanceScale
-- (FrameAPICharacterModelBaseDocumentation.lua:143, Forever 1.60.1) moves the camera along its own line of sight,
-- so the point it looks at (the model's middle, centred at zoom 0) stays in the middle at every zoom and facing.
-- SetPortraitZoom is held at 0. A client without SetCamDistanceScale doesn't zoom (better than sliding off).
-- MV.zoomBy says which was used (self-check).
-- Zoom aims up (bug 2026-11-27, the user: "when i how zoom in on a 3d model in the 3d viwer we zoom in on the
-- croutch! i dont like that"): the camera looks at the model's middle (hips), so zooming in ended on the crotch.
-- The view is now shifted down as you zoom (SetViewTranslation, SimpleModelAPIDocumentation.lua:734, Forever; a
-- 2D shift of the drawn picture in UI units, so it can't slide sideways like SetPortraitZoom did): at zoom 0 no
-- shift (the whole model, as before), at ZOOM_MAX the point LIFT_AIM of the model's height above its middle (chest
-- / neck) sits in the view's middle. The fit camera makes every model about FILL of the view's height at zoom 0,
-- so the shift is in view heights and fits small and tall models alike. Linear in the zoom: no jump.
-- v0.2.10: FILL 0.9 -> 0.72 (the user: "they're really small": the client's fit at camera 1 leaves a wide margin;
-- 0.72 is our estimate of it, the FIT cams below bring it up to about 0.92)
MV.LIFT_AIM, MV.FILL = 0.28, 0.72
-- The view shift (UI units, negative = the picture moves down) for a zoom level and view height; cam = the fit's
-- camera start (MV.FIT, 1 when nil: a model further back is drawn smaller, so its chest sits nearer the middle).
function MV.Lift(zoom, h, cam)
    local z = ns.U.Clamp(zoom or 0, 0, MV.ZOOM_MAX)
    if z <= 0 or not (h and h > 0) then return 0 end
    return -(z / MV.ZOOM_MAX) * MV.LIFT_AIM * MV.FILL * h / (MV.CamScale(z) * (cam or 1))
end

-- One fixed frame for every model (2026-11-28, the user: "I still only want one size for the 3D viewer. I don't
-- want it to change if we put something else in it."; plans\icon-review\3d-plan.md section 3): the client's camera
-- fit (RefreshCamera) frames a model by its height, which suits a standing humanoid in the 3:4 portrait; a long,
-- low beast or a huge giant would then run out at the sides. So the camera starts further back for those, by the
-- creature's type (Data\ModelFit.lua from cmangos CreatureType): cam = the SetCamDistanceScale factor at zoom 0
-- (x MV.CamScale while zooming), drop = how far the feet sit lower (share of the view's height, fades out as you
-- zoom in like the murloc's). Never a frame resize. Estimates (no game here): each is one number to tweak.
-- v0.2.10 (the user: "zoom in a little ... As it is now, they're really small"): every start is closer; a model
-- fills about FILL / cam of the view's height at zoom 0 (tall 0.72 / 0.78 = 0.92). The zoom wheel still goes on top.
MV.FIT = {
    tall = { cam = 0.78, drop = 0 },       -- humanoid / undead / demon / unknown: ~92 % of the height (was 1)
    w = { cam = 0.9, drop = 0.06 },        -- beast / critter / mechanical: fits by width, feet lower (was 1.15)
    b = { cam = 1.0, drop = 0 },           -- dragonkin / elemental / giant: further back (was 1.3)
    murloc = { cam = 1, drop = 0 },        -- the walking murloc: as before (MURLOC_DROP puts it on the ground)
}
-- The fit kind for a target: "w" / "b" / "tall" / "murloc" (pictures, cards and display-only models: "tall").
function MV.FitKind(t)
    if t and t.murloc then return "murloc" end
    -- a game object: "w" when its box is wider than tall (Data\ObjectModels.lua ObjectFit)
    if t and t.object and not t.picture then return (ns.ObjectFit and ns.ObjectFit[t.object] == "w") and "w" or "tall" end
    local id = t and not t.picture and not t.unit and t.npc
    local k = id and ns.ModelFit and ns.ModelFit[id]
    return (k and MV.FIT[k]) and k or "tall"
end
function MV.Fit(t) return MV.FIT[MV.FitKind(t)] end

-- v0.2.8 (the user: "for the new follow 3d viwe, the murloc is a ttle to far up, and its walking a little fast"):
-- the walking murloc stands MURLOC_DROP of the view's height lower (feet toward the bottom, like on the ground);
-- the drop fades out as you zoom in, so the zoom still ends on its chest / head. An estimate (no game here): a later
-- tweak is this one number.
MV.MURLOC_DROP = 0.12
function MV.MurlocDrop(zoom, h)
    if not (h and h > 0) then return 0 end
    local z = ns.U.Clamp(zoom or 0, 0, MV.ZOOM_MAX)
    return -MV.MURLOC_DROP * h * (1 - z / MV.ZOOM_MAX)
end

local function Zoomed(m)
    if m.SetCamDistanceScale then
        if m.SetPortraitZoom then m:SetPortraitZoom(0) end
        local fit = MV.Fit(MV.target)
        MV.fitKind = MV.FitKind(MV.target)
        m:SetCamDistanceScale(MV.CamScale(MV.zoom) * fit.cam)
        MV.zoomBy = "distance"
        if m.SetViewTranslation then
            local h = m:GetHeight()
            local feet = fit.drop > 0 and -fit.drop * h * (1 - ns.U.Clamp(MV.zoom or 0, 0, MV.ZOOM_MAX) / MV.ZOOM_MAX) or 0
            MV.lift = MV.Lift(MV.zoom, h, fit.cam) + (MV.stage == "murloc" and MV.MurlocDrop(MV.zoom, h) or feet)
            m:SetViewTranslation(0, MV.lift)
        end
    else
        MV.zoomBy = "none"
    end
end
MV.Zoomed = Zoomed

local function ApplyView()
    local m = MV.frame.model
    Turn(m)
    Zoomed(m)
    -- the murloc walks on the spot; set again after every load / update (an animation set before the model file
    -- is in is lost: Blizzard sets theirs in OnModelLoaded, Blizzard_ArtifactPerks.lua:153)
    if MV.stage == "murloc" and m.SetAnimation then m:SetAnimation(MV.WALK) end
    MV.Pace(m)
end

-- v0.2.8 the murloc walks slower: a model frame has no animation speed (CharacterModelBase SetAnimation takes only
-- anim + variation, FrameAPICharacterModelBaseDocumentation.lua:124; animSpeed is ModelScene actors only), so the
-- walk's clock is held for the share 1 - WALK_SPEED of the drawn frames (SimpleModel SetPaused,
-- SimpleModelAPIDocumentation.lua:625), spread evenly (every 4th frame at 0.75): the walk plays at WALK_SPEED.
-- Only while the murloc shows; any other model runs freely. An estimate (no game here): one number to tweak.
MV.WALK_SPEED = 0.75
function MV.Pace(m)
    local on = MV.stage == "murloc" and MV.WALK_SPEED < 1 and m.SetPaused and m.SetScript and true or false
    if on == (MV.pacing or false) then return end
    MV.pacing = on
    if on then
        local acc = 0
        m:SetScript("OnUpdate", function(self)
            acc = acc + MV.WALK_SPEED
            if acc >= 1 then
                acc = acc - 1
                self:SetPaused(false)
            else
                self:SetPaused(true)
            end
        end)
    else
        if m.SetScript then m:SetScript("OnUpdate", nil) end
        if m.SetPaused then m:SetPaused(false) end
    end
end

-- stage: "npc" (SetCreature), "display" (SetDisplayInfo), "murloc" (the go-to murloc, chain entry t.i),
-- "card" (nothing to show), "picture"
local function Try(stage)
    local f, t = MV.frame, MV.target
    local m = f.model
    MV.token = MV.token + 1
    MV.stage = stage
    if stage == "picture" then
        MV.inModel = nil
        if m.ClearModel then m:ClearModel() end
        MV.DrawPicture()
        return
    end
    -- v0.2.10 a new model over a loaded one starts from an empty frame (MV.Fresh), so it is centred by its own
    -- bounds like the first model
    if stage == "npc" then
        ShowCard(false)
        MV.Fresh(m, "c" .. tostring(t.npc))
        m:SetCreature(t.npc)
    elseif stage == "display" then
        ShowCard(false)
        MV.Fresh(m, "d" .. tostring(t.display))
        m:SetDisplayInfo(t.display)
    elseif stage == "murloc" then
        ShowCard(false)
        local e = t.chain[t.i]
        MV.Fresh(m, e.display and ("d" .. tostring(e.display)) or ("c" .. tostring(e.creature)))
        if e.display then m:SetDisplayInfo(e.display) else m:SetCreature(e.creature) end
    elseif stage == "unit" or stage == "item" or stage == "object" then
        -- 3D models plan: your character (CharacterModelBase SetUnit), an item's model (SetItem), a game object's
        -- model file (Model SetModel(fileID); ids from Data\ObjectModels.lua): a client without the call steps down
        local call = stage == "unit" and "SetUnit" or stage == "item" and "SetItem" or "SetModel"
        if not m[call] then
            local nxt = MV.StepDown(stage)
            Try(nxt)
            if nxt == "picture" then MV.result = "picture" end
            return
        end
        ShowCard(false)
        local arg = stage == "unit" and "player" or stage == "item" and t.item or t.file
        MV.Fresh(m, stage:sub(1, 1) .. tostring(arg))
        m[call](m, arg)
    else
        MV.inModel = nil
        if m.ClearModel then m:ClearModel() end
        ShowCard(true)
        return
    end
    MV.loads = MV.loads + 1
    ApplyView()
    local token = MV.token
    Co.After(MV.CHECK_AFTER, function()
        if MV.token == token then ns.Errors.Call("model", MV.Check, "timer") end
    end)
end

local function Next(stage)
    local t = MV.target
    if stage == "murloc" then
        -- this murloc failed: skip it for the session; the next one, else the go-to picture (never the card)
        local e = t.chain[t.i]
        if e then MV.murlocBad[e.key] = true end
        t.i = t.i + 1
        if t.chain[t.i] then return "murloc" end
        -- the go-to picture under its own key (= what TargetFor gives from now on: no reload, same as a /reload)
        t.picture, t.key = true, "k" .. t.kind
        MV.loadedKey = t.key .. "|" .. tostring(MV.sd)
        return "picture"
    end
    if stage == "npc" and t.display then return "display" end
    return MV.StepDown(stage)
end

-- 3D models plan: where a model that didn't load goes next. A game object or service NPC: your character; anything
-- with game art (an item's icon, the taxi texture, the quest marker of its kind): that picture, under the same key
-- (no reload; MV.Check leaves a picture alone); the step's own NPC with nothing else: the "No 3D view" card.
function MV.StepDown(stage)
    local t = MV.target
    if t.thenUnit and stage ~= "unit" then
        t.thenUnit, t.unit = nil, "player"
        return "unit"
    end
    if (stage == "unit" or stage == "item" or stage == "object" or t.fallback or t.texture)
        and (t.item or t.texture or t.fallback or t.kind) then
        t.picture = true
        t.kind = t.kind or t.fallback
        if not t.item and not t.texture and not t.kind then return "card" end
        return "picture"
    end
    return "card"
end

-- A loaded murloc without a Walk animation counts as failed (only asked after OnModelLoaded: before that the
-- model's animation data may not be in yet).
local function NoWalk(why)
    local m = MV.frame.model
    if MV.stage ~= "murloc" or why ~= "loaded" or not m.HasAnimation then return false end
    local ok, has = pcall(m.HasAnimation, m, MV.WALK)
    return ok and has == false
end

-- v0.2.9 (the user: "when the 3d viwer switches betrean models one of them are on the lef and on is in the
-- middle"): the model frame fits its camera to the first model it loads; SetCreature / SetDisplayInfo over a loaded
-- model (the kill step's mobs taking turns, or the next step's NPC) kept the old model's camera, so the new model
-- sat off to the side. Like Blizzard (TalkingHeadUI.lua:265 OnModelLoaded -> RefreshCamera; Blizzard_Wardrobe.lua
-- :494; FrameAPICharacterModelBaseDocumentation.lua:108, Forever), the camera is fitted again to each model once
-- it is in, before our turn and zoom go on top (ApplyView). MV.refits counts them (tests).
function MV.Refit(m)
    if not (m and m.RefreshCamera) then return end
    if MV.ZERO_CENTRE and m.ZeroCachedCenterXY then m:ZeroCachedCenterXY() end
    m:RefreshCamera()
    MV.refits = (MV.refits or 0) + 1
end

-- v0.2.10 (the user, Tirisfal zombies taking turns: "the green zombies are in the middle, but when we go to the
-- more brownish zombies, it's like it's in the left side"): the v0.2.9 RefreshCamera didn't centre the second one.
-- The frame keeps the model centre it worked out for the first model it got (CharacterModelBase has
-- ZeroCachedCenterXY, FrameAPICharacterModelBaseDocumentation.lua:266, so the centre is cached), and RefreshCamera
-- only fits the distance: a model whose bounds sit elsewhere from its root lands off to the side. The 16001
-- client has no bounds query for a PlayerModel (GetActiveBoundingBox is ModelScene actors only,
-- FrameAPIModelSceneFrameActorBaseDocumentation.lua:18; SimpleModelAPIDocumentation.lua has none), so we can't
-- shift by the bounds ourselves. Instead each new model goes into an emptied frame (ClearModel, like the first
-- load), so the client centres it by its own bounds. key = the model about to be set ("c<creature>" /
-- "d<display>"); MV.inModel = the one in the frame (nil when empty: after a picture, card or unload), so the same
-- model shown again (re-show after a hide) isn't cleared. MV.freshes counts them (tests). MV.ZERO_CENTRE (off) is the next
-- knob if a model still sits off: MV.Refit then also calls ZeroCachedCenterXY (the camera aims at the model's
-- root, as Blizzard's Garrison follower models do on each load, Blizzard_GarrisonMissionTemplates.xml:902).
MV.ZERO_CENTRE = false
function MV.Fresh(m, key)
    local was = MV.inModel
    MV.inModel = key
    if not (m and m.ClearModel) or was == nil or was == key then return end
    m:ClearModel()
    MV.freshes = (MV.freshes or 0) + 1
end

-- Did the model load? why = "loaded" (OnModelLoaded) or "timer". A late model brings the view back.
function MV.Check(why)
    local f = MV.frame
    if not (f and MV.target) or MV.stage == nil or MV.stage == "picture" or MV.target.picture then return end
    -- a hidden view drops its model (beta.12): no verdict on a murloc then (it would be skipped for the session);
    -- showing again loads it again
    if MV.stage == "murloc" and not f:IsShown() then return end
    -- no way to ask: trust what was asked for (never step down on a guess)
    if not f.model.GetModelFileID then
        if MV.stage ~= "card" then MV.result = MV.stage end
        return
    end
    local id = f.model:GetModelFileID()
    if type(id) == "number" and id > 0 and not NoWalk(why) then
        if MV.stage == "card" then
            -- a late model after all: back to the view (the last thing asked for)
            if MV.target.card then return end
            ShowCard(false)
            MV.stage = MV.target.display and "display" or "npc"
        end
        MV.result = MV.stage
        MV.token = MV.token + 1   -- no step down any more
        MV.Refit(f.model)
        ApplyView()
        return
    end
    if MV.stage == "card" then return end
    if why == "loaded" or why == "timer" then
        local nxt = Next(MV.stage)
        Try(nxt)
        if nxt == "card" then MV.result = "none" end
        if nxt == "picture" then MV.result = "picture" end
    end
end

-- Loads the target when it (or the SD / HD answer) changed. Returns true when it loaded something new.
local function Load(t)
    local sd = SD()
    local key = t.key .. "|" .. tostring(sd)
    if key == MV.loadedKey then return false end
    MV.loadedKey = key
    MV.target = t
    MV.sd = sd
    MV.result = nil
    -- beta.13: every new model starts at the 45-degree default (a drag turn lasts until the next model)
    MV.facing, MV.turned = MV.DefaultFacing(), nil
    if t.picture then
        Try("picture")
        MV.result = "picture"
    elseif t.card then
        Try("card")
        MV.result = "none"
    elseif t.murloc then
        Try("murloc")
    elseif t.unit then
        Try("unit")
    elseif t.object then
        Try("object")
    elseif t.itemModel then
        Try("item")
    elseif t.npc then
        Try("npc")
    else
        Try("display")
    end
    MV.ScheduleTurn()
    return true
end

-- ------------------------------------------------------------------ show / hide
function MV.Update()
    -- (for MV.StepUp: which window refresh and which step this update saw)
    MV.doneAt, MV.doneFor = ns.UI and ns.UI.refreshes, (ns.Engine.Current())
    local why = MV.Why()
    MV.why = why
    local f = MV.frame
    if why then
        if f and f:IsShown() then
            f:Hide()
            if ns.Menu.anchor == f and ns.Menu.IsOpen() then ns.Menu.Close() end   -- only our own menu
            -- one unload timer per hide: showing again (or another hide) cancels it (beta.5 fix)
            MV.hideSeq = (MV.hideSeq or 0) + 1
            local token, seq = MV.token, MV.hideSeq
            MV.hiddenAt = Co.Now()
            Co.After(MV.CLEAR_AFTER, function()
                if MV.frame and not MV.frame:IsShown() and MV.token == token and MV.hideSeq == seq then
                    ns.Errors.Call("model", MV.Unload)
                end
            end)
        end
        return
    end
    f = f or Build()
    -- beta.12 bug (the user: "go forward some steps and then back to step 10 ... the 3d viewer window is gone"): the
    -- client drops a PlayerModel's model while it is hidden, so the same target shown again after a hide was an
    -- empty box (its key hadn't changed: no reload). Shown again = load again, and only once it is shown.
    local wasHidden = not f:IsShown()
    if wasHidden then
        MV.hideSeq = (MV.hideSeq or 0) + 1
        MV.loadedKey = nil
        MV.reshows = (MV.reshows or 0) + 1
    end
    MV.Place()
    if wasHidden and not Co.InCombat() then f:Show() end
    -- in combat with modelHideCombat off: it stays as it is (no reload until the fight ends); with nothing
    -- loaded (first show or after the unload) the card stands in until then (beta.5 fix: an empty box)
    MV.waiting = nil
    -- v0.2.5 messy-play fix (seed 20261126 #132: "/aog undo" in combat back onto a go-to step, right after the end
    -- card had hidden the view): a picture target loads no model, only a texture, so it is drawn in combat too.
    -- Before, the view shown again in combat got the waiting card while MV.target still held the last step's
    -- picture (the self-check's "a step without a unit but no picture").
    local want = MV.TargetFor(ns.Engine.Current())
    if not Co.InCombat() or (want and want.picture) then
        Load(want)
        -- beta.13: some clients reset the facing when a model (re)loads: set it again on every update (step
        -- change, window shown); the default follows the dock side until the player turns the model
        if not MV.turned then MV.facing = MV.DefaultFacing() end
        if MV.stage == "picture" then
            MV.DrawPicture()   -- (again on every update: the item's icon may have come in, the size changed)
        elseif MV.stage and MV.stage ~= "card" then
            ApplyView()
        end
    elseif not MV.loadedKey then
        -- (the card stands in for a model until the fight ends: no target of an earlier step is kept with it)
        MV.waiting = true
        MV.stage, MV.target = "card", nil
        ShowCard(true)
    end
    f:Show()
end

-- Frees the model (after CLEAR_AFTER s hidden); the next show loads it again.
function MV.Unload()
    local f = MV.frame
    if not f then return end
    if f.model.ClearModel then f.model:ClearModel() end
    MV.token = MV.token + 1
    MV.loadedKey, MV.target, MV.stage, MV.inModel = nil, nil, nil, nil
    MV.unloads = (MV.unloads or 0) + 1
end

-- ------------------------------------------------------------------ mouse
function MV.Wrap(a)
    a = a % TWO_PI
    if a < 0 then a = a + TWO_PI end
    return a
end

local function DragUpdate(self)
    local x = Co.Cursor(self)
    if not (x and MV.dragging) then return end
    local d = MV.dragging
    if math.abs(x - d.x0) > 2 then d.moved = true end
    MV.facing = MV.Wrap(d.f0 + (x - d.x0) * MV.TURN)
    if x ~= d.x0 then MV.turned = true end
    Turn(self.model)
end
MV.DragUpdate = DragUpdate

function MV.MouseDown(self, button)
    if button ~= "LeftButton" then return end
    if S().Get("modelPos") == "free" and Co.Modifier("shift") then
        MV.moving = true
        self:StartMoving()
        return
    end
    local x = Co.Cursor(self)
    MV.dragging = { x0 = x or 0, f0 = MV.facing }
    self:SetScript("OnUpdate", DragUpdate)
end

function MV.MouseUp(self, button)
    if button == "RightButton" then
        ns.Menu.Open(self, MV.MenuItems())
        return
    end
    if button ~= "LeftButton" then return end
    if MV.moving then
        MV.moving = nil
        self:StopMovingOrSizing()
        MV.SaveSpot()
        MV.Place()
        return
    end
    local d = MV.dragging
    MV.dragging = nil
    self:SetScript("OnUpdate", nil)
    if d and d.moved then MV.lastClick = nil return end
    local now = Co.Now()
    if MV.lastClick and now - MV.lastClick <= MV.DOUBLE then
        MV.lastClick = nil
        MV.ResetView()
    else
        MV.lastClick = now
    end
end

function MV.Zoom(delta)
    MV.zoom = ns.U.Clamp(MV.zoom + (delta > 0 and MV.ZOOM_STEP or -MV.ZOOM_STEP), 0, MV.ZOOM_MAX)
    local f = MV.frame
    if f then Zoomed(f.model) end
end

function MV.ResetView()
    MV.facing, MV.zoom, MV.turned = MV.DefaultFacing(), 0, nil   -- (beta.13: back to the 45-degree start)
    if MV.frame then ApplyView() end
end

function MV.Tip(owner)
    local step = ns.Engine.Current()
    local g = ns.Engine.Focused()
    local title = (step and g and g:Top():Text(step)) or L().MODEL_TITLE
    local lines = {}
    if MV.stage ~= "card" and MV.stage ~= "picture" then
        lines[#lines + 1] = L().MODEL_TIP_DRAG
        lines[#lines + 1] = L().MODEL_TIP_WHEEL
        lines[#lines + 1] = L().MODEL_TIP_RESET
    end
    if S().Get("modelPos") == "free" then lines[#lines + 1] = L().MODEL_TIP_MOVE end
    lines[#lines + 1] = L().MODEL_TIP_RIGHT
    K.Tooltip(owner, title, lines)
end

local POS_LABEL = { now = "CHOICE_MODEL_NOW", left = "CHOICE_MODEL_LEFT", right = "CHOICE_MODEL_RIGHT", below = "CHOICE_MODEL_BELOW", free = "CHOICE_MODEL_FREE" }
MV.POS_LABEL = POS_LABEL

function MV.MenuItems()
    local set = S()
    local cur = set.Get("modelPos")
    local nxt = MV.POSITIONS[1]
    for i, v in ipairs(MV.POSITIONS) do if v == cur then nxt = MV.POSITIONS[i % #MV.POSITIONS + 1] end end
    return {
        { text = L().MENU_MODEL_RESET, fn = MV.ResetView },
        { text = ns.U.Fill(L().MENU_MODEL_POS, { pos = L()[POS_LABEL[cur]] or cur }), fn = function() set.Set("modelPos", nxt) end },
        { text = L().MENU_MODEL_COMBAT, checked = set.Get("modelHideCombat"),
            fn = function() set.Set("modelHideCombat", not set.Get("modelHideCombat")) end },
        { text = L().MENU_MODEL_HIDE, fn = function() set.Set("modelViewer", false) end },
    }
end

-- /aog model: on / off
function MV.Toggle()
    local on = not S().Get("modelViewer")
    S().Set("modelViewer", on)
    ns.Print(on and L().MODEL_SHOWN or L().MODEL_HIDDEN)
end
ns.Slash.Add("model", function() MV.Toggle() end, "HELP_MODEL")

-- ------------------------------------------------------------------ wiring
local SETTING_KEYS = { modelViewer = true, modelPos = true, modelScale = true, modelHideCombat = true, modelMurloc = true, small = true,
    scale = true, followUIScale = true, width = true }

-- StepChanged: the window's refresh (order 70) has usually just updated the 3D view for this step already; update
-- again only when it didn't (window hidden, not refreshed, or another step) (perf: one update per step change)
function MV.StepUp()
    local UI = ns.UI
    if MV.doneAt ~= nil and UI and MV.doneAt == UI.refreshes and MV.doneFor ~= nil
        and MV.doneFor == (ns.Engine.Current()) and UI.IsShown() then
        MV.stepSkips = (MV.stepSkips or 0) + 1
        return
    end
    MV.Update()
end

ns.Bus.On("Login", MV, function()
    local function Up() ns.Errors.Call("model", MV.Update) end
    ns.Bus.On("StepChanged", MV, function() ns.Errors.Call("model", MV.StepUp) end, "model", 85)
    ns.Bus.On("WindowToggled", MV, Up, "model", 85)
    ns.Bus.On("WindowMoved", MV, Up, "model", 85)
    ns.Bus.On("WindowLayout", MV, Up, "model", 85)
    ns.Bus.On("ScaleChanged", MV, Up, "model", 85)
    ns.Bus.On("LookChanged", MV, Up, "model", 85)
    ns.Bus.On("CombatStarted", MV, Up, "model", 85)
    ns.Bus.On("CombatEnded", MV, Up, "model", 85)
    ns.Bus.On("ZoneChanged", MV, Up, "model", 85)
    -- the step button shows / hides (a left dock sits under it)
    ns.Bus.On("CombatQueueChanged", MV, Up, "model", 85)
    ns.Bus.On("SettingsChanged", MV, function(_, key)
        if key == "modelPos" and S().Get("modelPos") == "free" and MV.frame and MV.frame:IsShown() and not FreeSpot() then
            MV.SaveSpot()   -- free starts where it is
        end
        -- inside the NOW window the step row makes or gives back the room: redraw the guide first
        if (key == "modelViewer" or key == "modelPos" or key == "modelScale") and ns.UI.frame then
            ns.Errors.Call("ui", ns.UI.Refresh)
        end
        if SETTING_KEYS[key] then Up() end
    end, "model", 85)
    Up()
end, "model", 95)

-- In-game self-test: docked where it should be, theme keys, and how the current target loaded.
ns.SelfChecks[#ns.SelfChecks + 1] = { label = "model", fn = function(h)
    h.Count()
    for _, key in ipairs({ "color.modelBg", "color.modelEdge", "color.modelText", "size.modelW", "size.modelH",
        "size.modelGap", "size.modelInset", "size.modelInside", "size.modelInsideH" }) do
        if not Th.Has(key) then h.Problem("model: theme lacks " .. key) end
    end
    local f = MV.frame
    if not f then
        h.Info("model: not built (" .. tostring(MV.Why() or "not shown yet") .. ")")
        return
    end
    if f:IsShown() ~= (MV.Why() == nil) then h.Problem("model: shown " .. tostring(f:IsShown()) .. ", why " .. tostring(MV.Why())) end
    local bad = MV.Misplaced()
    if bad then h.Problem("model: " .. bad) end
    local t = MV.target
    local res = MV.result == "npc" and "npc ok" or MV.result == "display" and "display fallback"
        or MV.result == "none" and "none" or MV.result == "picture" and "picture"
        or MV.result == "murloc" and "murloc walking" or MV.result == "unit" and "your character"
        or MV.result == "item" and "item model" or MV.result == "object" and "object model" or "loading"
    -- 3D models plan: what the view shows comes from (real model / game art / our glyph); our glyph only when
    -- nothing else exists
    if f:IsShown() and t then
        local src = (t.picture and (MV.picLook == "plate" or MV.picLook == "tile") and "our glyph (last fallback)")
            or (t.picture and "game art (" .. tostring(MV.picLook) .. ")") or ("model (" .. tostring(MV.stage) .. ")")
        h.Info(("model source: %s, from %s"):format(src, tostring(t.source)))
        if t.picture and (MV.picLook == "plate" or MV.picLook == "tile") and (t.item or t.texture or MV.PIC_MARKER[t.kind or ""] and MV.picMarker) then
            h.Problem("model: our glyph shows although game art exists for this step")
        end
    end
    -- beta.13: the model and the big picture never show together; a picture target shows the picture
    if f:IsShown() and f.pic then
        if f.pic:IsShown() and f.model:IsShown() then h.Problem("model: the model and the picture both show") end
        if t and t.picture and not f.pic:IsShown() then h.Problem("model: a step without a unit but no picture") end
        if t and not t.picture and f.pic:IsShown() then h.Problem("model: a picture on a step with a unit") end
    end
    -- the go-to murloc: which one walks (Azurky / Murky) or why none; a walking one has its Walk animation
    h.Info("model murloc: " .. MV.MurlocState())
    if MV.stage == "murloc" then
        h.Info(("model murloc pace: %s, drop %d %%"):format(MV.pacing and ("%d %% speed"):format(MV.WALK_SPEED * 100)
            or "full speed (no SetPaused)", MV.MURLOC_DROP * 100))
        if f:IsShown() and MV.WALK_SPEED < 1 and f.model.SetPaused and not MV.pacing then
            h.Problem("model: the murloc walks at full speed")
        end
    end
    if t and t.murloc and not t.picture and MV.result == "murloc" and f.model.HasAnimation then
        local ok, has = pcall(f.model.HasAnimation, f.model, MV.WALK)
        if ok and has == false then h.Problem("model: the murloc has no walk animation") end
    end
    -- the big picture's item icon is cropped (beta.13 white corners)
    if f.pic and f.pic.icon.GetTexCoord then
        local l = f.pic.icon:GetTexCoord()
        if type(l) == "number" and math.abs(l - MV.PIC_CROP) > 0.001 then h.Problem("model: the picture's icon isn't cropped") end
    end
    -- the kind picture is never small art blown up (2026-11-27 the pixelated "!")
    if f.pic and f.pic:IsShown() and MV.picLook ~= "icon" then
        local tw = f.pic.tile.base:IsShown() and f.pic.tile.base:GetWidth()
        if type(tw) == "number" and tw > MV.PIC_TILE_MAX + 0.5 then h.Problem(("model: the kind tile is stretched to %d px"):format(tw)) end
        local gw = f.pic.plateFrame:IsShown() and f.pic.glyph:GetWidth()
        if type(gw) == "number" and gw > MV.PIC_GLYPH_MAX + 0.5 then h.Problem(("model: the kind glyph is stretched to %d px"):format(gw)) end
        local ms = MV.picMarkerSize
        if MV.picLook == "marker" and ms and ms[1] > ms[3] and ms[1] % ms[3] ~= 0 then
            h.Problem(("model: the quest marker is stretched to %d px (own %d)"):format(ms[1], ms[3]))
        end
    end
    if f.pic and MV.PIC_MARKER and t and MV.PIC_MARKER[t.kind] then
        h.Info("model quest marker: " .. (MV.picMarker or "none on this client (our own plate)"))
    end
    h.Info(("model: %s %s, %s (sd %s, side %s, facing %d deg%s)"):format(t and (t.murloc and not t.picture and "murloc "
        .. ((t.chain[t.i] or {}).name or "?") or t.unit and not t.picture and "your character"
        or t.object and not t.picture and "object " .. t.object or t.npc and "npc " .. t.npc or t.display and "display " .. t.display
        or t.item and "picture item " .. t.item or t.kind and "picture " .. t.kind or "card") or "-",
        t and t.source or "", res, tostring(MV.sd), tostring(MV.side), math.floor(math.deg(MV.facing or 0) + 0.5),
        MV.turned and ", turned by you" or ""))
    -- beta.13: an untouched model faces the 45-degree start (the model's own answer when the client has GetFacing)
    if not MV.turned and math.abs((MV.facing or 0) - MV.DefaultFacing()) > 0.01 then
        h.Problem(("model: facing %.2f, not the start %.2f"):format(MV.facing or 0, MV.DefaultFacing()))
    end
    local m = f.model
    if MV.turnBy then h.Info("model turn: " .. (MV.turnBy == "rotation" and "SetRotation" or "SetFacing (no SetRotation)")) end
    if MV.frame and MV.frame.model then
        h.Info("model camera fit: " .. (MV.frame.model.RefreshCamera and ("RefreshCamera on each load (" .. (MV.refits or 0) .. " so far)")
            or "off (no RefreshCamera)"))
    end
    -- one fixed size (the user's pick "B", 3:4): the frame never follows what it shows
    local fw, fh = f:GetWidth(), f:GetHeight()
    if MV.side == "now" and ns.UI.slot then
        h.Info(("model size: %.0f x %.0f inside (fit %s, camera start %.2f)"):format(fw or 0, fh or 0,
            MV.FitKind(t), MV.Fit(t).cam))
    elseif MV.side and MV.side ~= "now" then
        if math.abs((fw or 0) - Th.Size("modelW")) > 0.5 or math.abs((fh or 0) - Th.Size("modelH")) > 0.5 then
            h.Problem(("model: docked size %.0f x %.0f, wanted %d x %d"):format(fw or 0, fh or 0, Th.Size("modelW"), Th.Size("modelH")))
        end
        h.Info(("model size: %.0f x %.0f docked (fit %s, camera start %.2f)"):format(fw or 0, fh or 0, MV.FitKind(t), MV.Fit(t).cam))
    end
    if MV.zoomBy then
        h.Info(("model zoom: %s (zoom %.1f, camera %.2f, aim up %s)"):format(MV.zoomBy == "distance" and "SetCamDistanceScale"
            or "off (no SetCamDistanceScale)", MV.zoom or 0, MV.CamScale(MV.zoom),
            MV.lift and ("%.0f"):format(math.abs(MV.lift)) or "off (no SetViewTranslation)"))
    end
    if MV.turnBy == "facing" and not MV.turned and f:IsShown() and MV.stage ~= "card" and MV.stage ~= "picture" and m.GetFacing then
        local got = m:GetFacing()
        if type(got) == "number" and math.abs(MV.Wrap(got) - MV.DefaultFacing()) > 0.05 then
            h.Problem(("model: the model faces %.2f, not %.2f (the client reset it)"):format(got, MV.DefaultFacing()))
        end
    end
end }
