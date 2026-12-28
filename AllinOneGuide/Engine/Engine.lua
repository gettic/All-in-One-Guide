-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The engine: opens guides, keeps the condition context, and re-evaluates on the bus events that the
-- visible steps (current + background goals) need. Only those events are listened to; the position is
-- polled every 0.25 s only while a visible step needs it. Nothing ticks before the game-state reader is
-- ready, or during loading screens and taxi flights.
--   ns.Engine.Open(packId, routeId) -> guide;  Focused();  Current();  Skip(), SetCurrent(id), Back(), Next()
--   bus: StepChanged(guide)
local _, ns = ...
local P, ST, GS, Co = ns.Packs, ns.StepTypes, ns.GameState, ns.Compat
local E = { guides = {}, focus = nil, listening = {}, ticker = nil, detourSources = {}, refreshes = 0, items = {},
    restored = false }
ns.Engine = E

local ALWAYS = { Ready = true, PauseChanged = true, LevelChanged = true, Login = true, QuestNotAvailable = true,
    SkillChanged = true }   -- v0.2: skill= conditions (rare: a skill point or a new rank)

-- The condition context (one table, refreshed before each evaluation round).
local ctx = { flags = {} }
E.ctx = ctx
ctx.done = function(q) return GS.IsDone(q) end
ctx.inlog = function(q) return GS.InLog(q) end
ctx.ready = function(q) local s = GS.Quest(q) return s ~= nil and s.complete end
ctx.itemCount = function(id)
    if GS.watched[id] then return GS.ItemCount(id) end
    return Co.ItemCount(id) or 0
end

-- basics batch P14: ammo<200 reads the ammo slot's count (nil = uses no ammo / unknown: the condition is false)
ctx.ammo = function() return Co.AmmoCount() end

-- v0.2: skill=<name>>=<n> reads the First Aid module's last (debounced) read; nil = unknown
ctx.skill = function(name)
    local r = ns.FirstAid and ns.FirstAid.Rank(name)
    return type(r) == "number" and r or nil
end

function E.UpdateCtx()
    local p = Co.Player()
    ctx.level = GS.level or p.level
    ctx.class, ctx.race, ctx.faction, ctx.sex = p.class, p.race, p.faction, p.sex
end

function E.Key(packId, routeId) return packId .. "/" .. routeId end

-- Opens (or returns) a guide and focuses it. Returns guide or nil, reason.
function E.Open(packId, routeId)
    -- v0.2.5: a known pack whose folder isn't loaded yet loads now (callers: the player's own picks, the
    -- reopen of saved guides, the first pick; never an ADDON_LOADED handler; in combat it waits: tos T27)
    if not P.packs[packId] and ns.PackLoader then
        E.opening = true
        ns.Errors.Call("packs", ns.PackLoader.EnsurePack, packId)
        E.opening = nil
    end
    local route, err = P.Open(packId, routeId)
    if not route then return nil, err end
    local key = E.Key(packId, route.id)
    local g = E.guides[key]
    if not g then
        g = ns.Guide.New(key, route, ns.DB.Guide(key))
        E.guides[key] = g
        E.RestoreDetours(g)
    end
    E.focus = key
    E.SaveActive()
    E.RefreshAll()
    return g
end

-- Detours saved on a guide's stack come back (nested ones too) if their kind is known; unknown kinds
-- stay saved, parked, and the ones after them wait too (a detour always sits on the one before it).
function E.RestoreDetours(g)
    for _, entry in ipairs(g.save.stack) do
        local src = type(entry) == "table" and type(entry.kind) == "string" and E.detourSources[entry.kind]
        local steps = src and src(entry.id)
        if not steps then return end
        E.RestoreDetours(g:PushDetour(entry.kind, entry.id, steps, entry))
    end
end

-- The active list keeps guides whose pack is not installed right now (never dropped from the save).
function E.SaveActive()
    local list, seen = {}, {}
    for _, k in ipairs(ns.DB.char.active or {}) do
        if type(k) == "string" and not seen[k] and (E.guides[k] or not P.packs[k:match("^([^/]+)")]) then
            list[#list + 1], seen[k] = k, true
        end
    end
    local open = {}
    for k in pairs(E.guides) do if not seen[k] then open[#open + 1] = k end end
    table.sort(open)
    for _, k in ipairs(open) do list[#list + 1] = k end
    ns.DB.SetActive(list, E.focus)
end

-- After the first full game-state snapshot: reopen the saved active guides (the focused one last).
local function Reopen()
    local focus = ns.DB.char.focus
    for _, k in ipairs(ns.DB.char.active or {}) do
        local packId, routeId = tostring(k):match("^([^/]+)/(.+)$")
        if packId and P.packs[packId] and k ~= focus then E.Open(packId, routeId) end
    end
    local fp, fr = tostring(focus or ""):match("^([^/]+)/(.+)$")
    if fp and P.packs[fp] then E.Open(fp, fr) end
    E.RefreshAll()
    -- beta.4 tester: after a /reload with the window open nothing else said "the step is there", so the window,
    -- arrow, pins and path line waited for some later event. Once here, with the reopened guide.
    local g = E.Focused()
    if g then ns.Bus.Fire("StepChanged", g) end
end

function E.Restore()
    E.restored = true
    -- v0.2.5: the routes are in LoadOnDemand pack addons; load the folders this character needs first (out of
    -- combat; a load that waits for the end of combat reopens through PacksChanged below)
    if ns.PackLoader then
        E.restoring = true
        ns.Errors.Call("packs", ns.PackLoader.LoadNeeded)
        E.restoring = nil
    end
    Reopen()
    if not ns.Test.quietFirstRun then
        -- a renamed character: ask "move data?" first; the first-login pick only runs when there is nothing to move
        local _, asked = ns.Errors.Call("engine", E.OfferMove)
        if not asked then
            ns.Errors.Call("engine", E.FixWrongStart)   -- a v0.1 pick for another start (bug-first-step cause 2)
            ns.Errors.Call("engine", E.FirstPick)
        end
        ns.Errors.Call("engine", E.OfferUpgrade)
        -- v0.3 B1: the one-click "Start at my level" offer (nothing opens or moves before the click)
        if ns.StartAt then ns.Errors.Call("startat", ns.StartAt.Check, "login") end
    end
end

-- A pack folder loaded later (after combat, a click, "Turn on"): reopen the saved guides it holds, and run the
-- first pick when nothing is open yet. Nothing opens from here before the first Restore.
function E.OnPacksChanged(_, ok)
    if not (E.restored and ok) or E.restoring or E.opening then return end
    local missing = false
    for _, k in ipairs(ns.DB.char.active or {}) do
        local packId = tostring(k):match("^([^/]+)/")
        if packId and P.packs[packId] and not E.guides[k] then missing = true end
    end
    if missing then Reopen() end
    if not E.Focused() and not ns.Test.quietFirstRun then ns.Errors.Call("engine", E.FirstPick) end
    if ns.StartAt and not ns.Test.quietFirstRun then ns.Errors.Call("startat", ns.StartAt.Check, "packs") end
end
ns.Bus.On("PacksChanged", E, E.OnPacksChanged, "engine")

-- ------------------------------------------------------------------ "move data?" after a rename
-- DB.FindMoveCandidate (at login) found exactly one known character with the same class, race, faction and
-- level under another name, and this character's save is new. Ask once; yes copies its guide progress here
-- (the old entry is kept), no goes on with the normal first-login pick. Returns true when the dialog is queued.
function E.OfferMove()
    local cand = ns.DB.moveCandidate
    if type(cand) ~= "string" or ns.safeMode or ns.DB.readOnly.char or ns.DB.readOnly.account then return false end
    if E.Focused() then return false end
    local name = ns.DisplayName(cand:match("^([^%-]+)") or cand)
    return ns.Popups.Confirm({ kind = "move", text = ns.U.Fill(ns.L.DIALOG_MOVE, { name = name }),
        acceptText = ns.L.POPUP_MOVE, cancelText = ns.L.POPUP_FRESH,
        accept = function() E.MoveIn(cand) end,
        cancel = function()
            ns.DB.moveCandidate = nil
            E.FirstPick()
        end }) == true
end

function E.MoveIn(cand)
    local open = {}
    for k in pairs(E.guides) do open[#open + 1] = k end
    for _, k in ipairs(open) do E.Close(k) end
    if not ns.DB.MoveFrom(cand) then return false end
    local flags = ns.DB.char.flags
    if type(flags) == "table" then flags.guidePicked = true end
    Reopen()
    local g = E.Focused()
    if g then ns.Bus.Fire("StepChanged", g) end
    ns.Print(ns.L.MOVE_DONE)
    return true
end

-- ------------------------------------------------------------------ picking a guide
-- Does a route pack fit this character? Header conditions (faction ...) and a level range that isn't
-- behind it; with needEntry also the pack's `entry` (race / start area): a guide is only picked by
-- itself where the character really starts (beta.2 fix: a night elf no longer gets Elwynn).
-- An unknown race never matches an entry (then nothing is picked by itself).
function E.Fits(id, needEntry)
    local h = P.Header(id)
    if not (h and h.kind == "route") then return false end
    local cond = h.conditions
    if type(cond) == "string" and cond ~= "" and not ns.Conditions.Check(ns.Conditions.Get(cond), ctx) then return false end
    local top = type(h.levels) == "table" and tonumber(h.levels[2])
    if top and type(ctx.level) == "number" and ctx.level > top then return false end
    if needEntry then
        local entry = h.entry
        if type(entry) ~= "string" or entry == "" then return false end
        if ctx.race == nil then return false end
        if not ns.Conditions.Check(ns.Conditions.Get(entry), ctx) then return false end
    end
    return true
end

local function IsDemo(id) return id:match("^demo%-") ~= nil end
E.IsDemo = IsDemo

-- Fitting route packs, best first: real routes before demo packs, then by id (never load order).
function E.Fitting(needEntry)
    E.UpdateCtx()
    local ids = {}
    for _, id in ipairs(P.List()) do if E.Fits(id, needEntry) then ids[#ids + 1] = id end end
    table.sort(ids, function(a, b)
        if IsDemo(a) ~= IsDemo(b) then return not IsDemo(a) end
        return a < b
    end)
    return ids
end

-- The guide to open by itself on a first login, or nil (then the "none" state and the guide list).
function E.Suggest() return E.Fitting(true)[1] end

-- The short name the player types: the pack id without "demo-".
function E.ShortName(id) return (id:gsub("^demo%-", "")) end

-- "elwynn, durotar": the guides for this character (faction / level fit), or every installed route pack.
function E.GuideList()
    local ids = E.Fitting(false)
    if #ids == 0 then
        for _, id in ipairs(P.List()) do
            local h = P.Header(id)
            if h and h.kind == "route" then ids[#ids + 1] = id end
        end
        table.sort(ids)
    end
    local names = {}
    for _, id in ipairs(ids) do names[#names + 1] = E.ShortName(id) end
    return table.concat(names, ", "), ids
end

local function GuideTitle(packId)
    local h = P.Header(packId) or {}
    return (ns.Locale.code == "daDK" and h.da) or h.title or packId
end

-- The very first login of a character with no guide open: open the fitting guide (Alliance gets
-- Elwynn, Horde Durotar) and say so in one chat line; or say how to pick one. Only once per character.
function E.FirstPick()
    if ns.safeMode or E.Focused() then return end
    if not ns.Settings.Get("useOnChar") then return end   -- v0.2 M4: "Use the guide on this character" off
    local flags = ns.DB.char.flags
    if type(flags) ~= "table" then return end
    -- (a character that had no route yet was marked as picked before beta 32; it never opened one, so pick again)
    if flags.guidePicked and not (type(ns.DB.char.guides) == "table" and next(ns.DB.char.guides) == nil and E.Suggest()) then
        return
    end
    -- v0.2 picks by start (entry), so FixWrongStart has nothing to undo for this character
    if not ns.DB.readOnly.char then flags.guidePicked, flags.startChecked = true, true end
    local id = E.Suggest()
    local g = id and E.Open(id)
    if g then
        ns.Bus.Fire("StepChanged", g)
        ns.Print(ns.U.Fill(ns.L.GUIDE_OPENED, { guide = GuideTitle(id) }))
    else
        -- No route for this character yet. Don't mark it as picked, so the pick runs once a new version (or the pack
        -- addon) brings one; say so once per character.
        if not ns.DB.readOnly.char then flags.guidePicked = nil end
        local PL = ns.PackLoader
        local folder = not E.HaveRoutes() and PL and PL.FolderForFaction(ns.Compat.Player().faction)
        -- v0.3 B1: a character past its start area gets the "Start at my level" offer instead (Engine\StartAt.lua)
        if not folder and ns.StartAt and E.HaveRoutes() then
            local ok, offered = ns.Errors.Call("startat", ns.StartAt.Check, "firstpick")
            if ok and offered then return end
        end
        if flags.packHint then return end
        if not ns.DB.readOnly.char then flags.packHint = true end
        ns.Print(folder and ns.U.Fill(ns.L.PACKS_NONE, { title = PL.Title(folder) })
            or E.HasRouteForMe() and ns.U.Fill(ns.L.GUIDE_LIST, { list = (E.GuideList()) }) or ns.L.GUIDE_NONE)
    end
end

-- Is there a route for where this character starts, or is? (The empty window says so when there isn't.)
function E.HasRouteForMe()
    local PL = ns.PackLoader
    local folder = PL and PL.FolderForFaction(ns.Compat.Player().faction)
    if folder and PL.State(folder) ~= "loaded" then return true end   -- an old route addon that isn't on yet
    if E.Suggest() or (ns.StartAt and ns.StartAt.Get()) then return true end
    -- a later part of a route ("Horde 20-30") has no start of its own: it fits by level
    for _, id in ipairs(E.Fitting(false)) do
        local h = P.Header(id)
        local low = type(h.levels) == "table" and tonumber(h.levels[1])
        if not h.entry and low and type(ctx.level) == "number" and ctx.level >= low then return true end
    end
    return false
end

-- Is any route pack installed for this character's faction (or a neutral one)?
function E.HaveRoutes()
    E.UpdateCtx()
    for _, id in ipairs(P.List()) do
        local h = P.Header(id)
        if h and h.kind == "route" and (h.faction == nil or h.faction == "Neutral" or h.faction == ctx.faction) then
            return true
        end
    end
    return false
end

-- bug-first-step cause 2: v0.1 picked by faction only, so a v0.1 character may sit on a guide for another
-- start (a gnome on Elwynn) and keep it (flags.guidePicked). Once per character, at login: when the focused
-- guide's pack has an `entry` that doesn't fit this character's race, and the character is still on that
-- guide's first step with nothing skipped or done, close it, say so, and open the fitting guide (or print
-- the guide list). Never touches a guide the player has moved on in. Returns true when it closed one.
function E.FixWrongStart()
    if ns.safeMode or ns.DB.readOnly.char then return false end
    if not ns.Settings.Get("useOnChar") then return false end
    local flags = ns.DB.char.flags
    if type(flags) ~= "table" or flags.startChecked then return false end
    local g = E.Focused()
    if not g then return false end
    local packId = g.key:match("^([^/]+)/")
    local h = packId and P.Header(packId)
    if not (h and type(h.entry) == "string" and h.entry ~= "") then return false end
    E.UpdateCtx()
    if ctx.race == nil then return false end   -- an unknown race: can't judge, ask again next login
    flags.startChecked = true
    if E.Fits(packId, true) then return false end
    -- still at the very start: no detour, nothing skipped / done / dropped, current = first step that applies
    if g:Top() ~= g then return false end
    local save = g.save or {}
    for _, t in ipairs({ save.skips, save.done, save.notDoing }) do
        if type(t) == "table" and next(t) ~= nil then return false end
    end
    local cur = g:Current()
    if not cur then return false end
    local first
    for i = 1, g:Count() do
        local s = g:Step(i)
        if s and g:Applicable(s, true) then first = s break end
    end
    if not (first and first.id == cur.id) then return false end
    E.Close(g.key)
    E.SaveActive()
    ns.Print(ns.U.Fill(ns.L.GUIDE_WRONG_START, { guide = GuideTitle(packId) }))
    local id = E.Suggest()
    local ng = id and E.Open(id)
    if ng then
        E.SaveActive()
        ns.Bus.Fire("StepChanged", ng)
        ns.Print(ns.U.Fill(ns.L.GUIDE_OPENED, { guide = GuideTitle(id) }))
    else
        if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end   -- the "none" state
        ns.Print(ns.L.GUIDE_NONE)
    end
    return true
end

-- A character on a demo pack gets one offer of a real route for the same start, once one is installed.
-- Yes copies the demo's progress (the real routes keep the demo step ids) and opens the route.
function E.OfferUpgrade()
    if ns.safeMode or ns.DB.readOnly.char then return false end
    local g = E.Focused()
    if not g then return false end
    local packId, routeId = g.key:match("^([^/]+)/(.+)$")
    if not (packId and IsDemo(packId)) then return false end
    local flags = ns.DB.char.flags
    if type(flags) ~= "table" or flags.routeOffered then return false end
    local newId
    for _, id in ipairs(E.Fitting(true)) do if not IsDemo(id) then newId = id break end end
    if not newId then return false end
    flags.routeOffered = true
    return ns.Popups.Confirm({ kind = "route", text = ns.U.Fill(ns.L.DIALOG_ROUTE, { guide = GuideTitle(newId) }),
        accept = function() E.Upgrade(g.key, newId, routeId) end })
end

function E.Upgrade(oldKey, newId, routeId)
    local route = P.Open(newId, routeId) or P.Open(newId)
    if not route then return false end
    local newKey = E.Key(newId, route.id)
    local guides = ns.DB.char.guides
    if type(guides[newKey]) ~= "table" and type(guides[oldKey]) == "table" then
        guides[newKey] = ns.U.Copy(guides[oldKey])
    end
    E.Close(oldKey)
    local g = E.Open(newId, route.id)
    if g then
        E.SaveActive()
        ns.Bus.Fire("StepChanged", g)
        ns.Print(ns.U.Fill(ns.L.GUIDE_OPENED, { guide = GuideTitle(newId) }))
    end
    return g ~= nil
end

-- ------------------------------------------------------------------ v0.2.5 C1: pack chaining
-- Where a finished guide goes on: its pack header's `joins` ({ pack, step, route?, cond? } or a list; the first whose
-- cond fits). The header comes from the loaded pack, else from Data\KnownPacks.lua. Returns
-- { pack, route, step, title, state } (state = the PackLoader pack state: "loaded", "ready", "missing" ...) or nil.
function E.NextOf(g)
    if not g then return nil end
    return E.JoinOf(g.key:match("^([^/]+)/"))
end

-- v0.3 B1: the same answer for a pack id (Engine\StartAt.lua follows a character's chain of packs with it).
function E.JoinOf(packId)
    if type(packId) ~= "string" then return nil end
    local h = P.Header(packId)
    local known = type(ns.KnownPacks) == "table" and type(ns.KnownPacks.packs) == "table" and ns.KnownPacks.packs or {}
    local joins = (h and h.joins) or (known[packId] and known[packId].joins)
    if type(joins) ~= "table" then return nil end
    local list = (joins.pack ~= nil or joins.step ~= nil) and { joins } or joins
    E.UpdateCtx()
    for _, j in ipairs(list) do
        if type(j) == "table" and type(j.pack) == "string" and type(j.step) == "string" then
            local fits = true
            if type(j.cond) == "string" and j.cond ~= "" then fits = ns.Conditions.Check(ns.Conditions.Get(j.cond), ctx) end
            if fits then
                local th = P.Header(j.pack) or known[j.pack] or {}
                local title = (ns.Locale.code == "daDK" and th.da) or th.title or j.pack
                local state = ns.PackLoader and (ns.PackLoader.PackState(j.pack)) or (P.packs[j.pack] and "loaded" or "missing")
                return { pack = j.pack, route = j.route, step = j.step, title = title, state = state }
            end
        end
    end
    return nil
end

-- "Play next" (a click only, tos T34): opens the joined guide at the join step. A joined guide already started is
-- only focused (its progress is never reset). The finished guide closes; its save stays. Safe to repeat (a reload
-- in the middle, a double click). Returns the new guide, or nil + reason.
function E.Chain(g, auto)
    g = g or E.Focused()
    if not (g and g:Finished()) then return nil, "not finished" end
    local nx = E.NextOf(g)
    if not nx then return nil, "no next" end
    if not P.packs[nx.pack] and ns.PackLoader then
        local r = ns.PackLoader.EnsurePack(nx.pack)
        if r == "queued" then return nil, "queued" end
    end
    local route = P.Open(nx.pack, nx.route)
    if not route then return nil, "missing" end
    local key = E.Key(nx.pack, route.id)
    if ns.DB.readOnly.char then return nil, "read-only" end
    local save = ns.DB.Guide(key)
    local fresh = save.current == nil and not save.finished and next(save.skips or {}) == nil
        and next(save.done or {}) == nil
    -- written first: a reload from here on repeats the same thing
    if save.chainedFrom == nil then save.chainedFrom = g.key end
    if fresh and not E.guides[key] and P.IndexOf(route, nx.step) then
        save.current = nx.step
        -- a join in the middle of a route: the quests before it are passed over, as with "Start at my level"
        if P.IndexOf(route, nx.step) > 1 then save.startAt = { step = nx.step, level = ctx.level } end
    end
    local oldKey = g.key
    E.Close(oldKey)
    local ng = E.Open(nx.pack, route.id)
    if not ng then return nil, "missing" end
    E.SaveActive()
    -- (Q2 label: Undo goes back to the finished guide)
    table.insert(E.undo, { kind = "chain", from = oldKey, to = key, label = GuideTitle(oldKey:match("^([^/]+)/")) })
    while #E.undo > E.UNDO_MAX do table.remove(E.undo, 1) end
    E.finSeen[key] = ng:Finished()
    ns.Bus.Fire("StepChanged", ng)
    if auto then
        ns.Print(ns.U.Fill(ns.L.AUTO_NEXT_DONE, { guide = GuideTitle(oldKey:match("^([^/]+)/")), next = GuideTitle(nx.pack) }))
    else
        ns.Print(ns.U.Fill(ns.L.CHAIN_OPENED, { guide = GuideTitle(nx.pack) }))
    end
    return ng
end

-- P32 (basics batch, the user: "Yes, on by default"; tos 2026-12-10 full version ok): a guide finished *during play*
-- (its last step done, ticked or skipped this session) opens the next guide by itself after E.AUTO_NEXT_DELAY s,
-- through E.Chain (undo-able). Never for a guide that was already finished when it was opened or at login (finSeen
-- holds each open guide's last finished state), never with the setting off, in safe mode or read-only. The next pack
-- must be installed and turned on ("loaded" / "ready"; a turned-off pack keeps the end card's click). In combat the
-- open waits for the fight's end (chat line AUTO_NEXT_COMBAT).
E.finSeen = {}
E.AUTO_NEXT_DELAY = 2
E.autoNextToken = 0
function E.AutoNextCheck(g)
    if not g or not g.key then return end
    local fin = g:Finished() == true
    local was = E.finSeen[g.key]
    E.finSeen[g.key] = fin
    if was ~= false or not fin then return end
    if ns.safeMode or ns.DB.readOnly.char or not ns.Settings.Get("autoNextGuide") then return end
    local nx = E.NextOf(g)
    if not (nx and (nx.state == "loaded" or nx.state == "ready")) then return end
    E.autoNextToken = E.autoNextToken + 1
    local token, key = E.autoNextToken, g.key
    E.autoNextKey, E.autoNextTries, E.autoNextWait = key, 0, nil
    Co.After(E.AUTO_NEXT_DELAY, function() ns.Errors.Call("engine", E.AutoNextRun, token, key) end)
end

-- The delayed part: still the same focused, finished guide (no Back / Undo / other guide in the 2 s), else nothing.
function E.AutoNextRun(token, key)
    if token ~= E.autoNextToken then return false end
    local g = E.Focused()
    if not (g and g.key == key and g:Finished()) then E.autoNextKey = nil return false end
    if Co.InCombat() then
        if not E.autoNextWait then
            E.autoNextWait = true
            local nx = E.NextOf(g)
            ns.Print(ns.U.Fill(ns.L.AUTO_NEXT_COMBAT, { guide = GuideTitle(key:match("^([^/]+)/")),
                next = nx and nx.title or "" }))
        end
        return false
    end
    E.autoNextWait, E.autoNextKey = nil, nil
    local ng, why = E.Chain(g, true)
    if not ng and why == "queued" and (E.autoNextTries or 0) < 5 then
        -- (the pack is loading: a few more tries when it's in)
        E.autoNextTries = (E.autoNextTries or 0) + 1
        E.autoNextKey = key
        Co.After(E.AUTO_NEXT_DELAY, function() ns.Errors.Call("engine", E.AutoNextRun, token, key) end)
    end
    return ng ~= nil
end
ns.Bus.On("StepChanged", E.finSeen, function(_, g) ns.Errors.Call("engine", E.AutoNextCheck, g) end, "engine", 90)
ns.Bus.On("CombatEnded", E.finSeen, function()
    if E.autoNextWait and E.autoNextKey then
        local key = E.autoNextKey
        Co.After(0.5, function() ns.Errors.Call("engine", E.AutoNextRun, E.autoNextToken, key) end)
    end
end, "engine", 90)

-- "/aog guide elwynn": a pack id, or the id without its "demo-" part.
function E.FindPack(word)
    word = tostring(word or ""):lower()
    if word == "" then return nil end
    for _, id in ipairs(P.List()) do
        local l = id:lower()
        if l == word or l == "demo-" .. word then return id end
    end
    -- v0.2.5: a known pack in a pack addon that isn't loaded yet (E.Open loads it)
    local known = type(ns.KnownPacks) == "table" and type(ns.KnownPacks.packs) == "table" and ns.KnownPacks.packs or {}
    local ids = {}
    for id in pairs(known) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local l = id:lower()
        if l == word or l == "demo-" .. word then return id end
    end
    return nil
end

-- Opens a guide by pack id (the slash command and the title menu's guide rows).
function E.OpenGuide(id)
    local g = E.Open(id)
    if not g then return nil end
    -- picked by hand: FixWrongStart never undoes the player's own choice
    local flags = ns.DB.char and ns.DB.char.flags
    if type(flags) == "table" and not ns.DB.readOnly.char then flags.startChecked = true end
    E.SaveActive()
    ns.Bus.Fire("StepChanged", g)
    ns.Print(ns.U.Fill(ns.L.GUIDE_OPENED, { guide = GuideTitle(id) }))
    if ns.UI and not ns.UI.IsShown() then ns.UI.Show() end
    return g
end
E.GuideTitle = GuideTitle

ns.Slash.Add("guide", function(arg)
    arg = strtrim(tostring(arg or ""))
    if arg == "" then ns.Print(ns.U.Fill(ns.L.GUIDE_LIST, { list = (E.GuideList()) })) return end
    local id = E.FindPack(arg)
    if not id or not E.OpenGuide(id) then
        ns.Print(ns.U.Fill(ns.L.GUIDE_UNKNOWN, { word = arg, list = (E.GuideList()) }))
    end
end, "HELP_GUIDE", { main = true })

function E.Close(key)
    local g = E.guides[key]
    if not g then return end
    P.Close(g.route)
    E.guides[key] = nil
    if E.focus == key then E.focus = next(E.guides) end
    local list = {}
    for _, k in ipairs(ns.DB.char.active or {}) do if k ~= key then list[#list + 1] = k end end
    ns.DB.SetActive(list, E.focus)
    E.Rewire()
end

function E.Focused() return E.focus and E.guides[E.focus] or nil end

-- The step shown for the focused guide (its deepest detour first).
function E.Current()
    local g = E.Focused()
    if not g then return nil end
    local top = g:Top()
    return top:Current(), top
end

-- 2026-12-06 step 3 bug: the open guide's quests are the ones worth asking the game about when a collapsed quest log
-- header hides quests (Compat\Compat.lua Co.NumQuestEntries). A detour's quests count too.
function E.QuestIds()
    local g = E.Focused()
    if not g then return nil end
    local top = g:Top()
    local set = g:RouteQuests()
    if top == g then return set end
    local both = {}
    for q in pairs(set) do both[q] = true end
    for q in pairs(top:RouteQuests()) do both[q] = true end
    return both
end
ns.Compat.questIdSources[#ns.Compat.questIdSources + 1] = E.QuestIds

-- self-test: every quest of the open guide the game says you are on is seen by the guide (collapsed headers too)
ns.SelfChecks[#ns.SelfChecks + 1] = { label = "questlog seen", fn = function(h)
    h.Count()
    local set = E.QuestIds()
    if not set or not ns.GameState.ready then return end
    for q in pairs(set) do
        if ns.Compat.OnQuest(q) and not ns.GameState.InLog(q) then
            h.Problem(("questlog: quest %d is in your quest log but the guide doesn't see it"):format(q))
            return
        end
    end
end }

-- ------------------------------------------------------------------ evaluation
-- cause (optional, for the live brain's decision log): the bus event, "tick" (the position poll) or "action"
function E.RefreshAll(cause)
    if not GS.CanTick() then return end
    E.refreshes = E.refreshes + 1
    E.UpdateCtx()
    ns.Brain.Read(cause)   -- the player's state, once per round (Engine\Brain.lua)
    for _, g in pairs(E.guides) do
        -- one broken guide (e.g. a corrupt row) is caught and reported; the others keep going
        local ok, changed = ns.Errors.Call("engine", g.RefreshTree, g)
        if ok and changed then ns.Bus.Fire("StepChanged", g) end
    end
    -- live brain S2: your class trainer first, when it is close (Engine\Training.lua)
    local okT, moved = ns.Errors.Call("engine", ns.Brain.Train, cause)
    if okT and moved and E.Focused() then ns.Bus.Fire("StepChanged", E.Focused()) end
    E.Rewire()
    ns.Errors.Call("engine", E.AfterRefresh)
end

-- After each round (v0.2): ask about the quests of the shown steps (rate-limited, tos R2), and the
-- "quest log full" hint with the log quests this route doesn't use.
-- Optimizer #5: the 0.25 s ticker runs this round while a travel step shows, so its lists are reused
-- tables (wiped each round; nobody keeps them).
local function Wipe(t) for k in pairs(t) do t[k] = nil end return t end
local idsBuf, wantBuf, itemsBuf, visBuf = {}, {}, {}, {}

function E.AfterRefresh()
    -- B2: the ride step's phase (to the dock / waiting / on board), display only; no ticker of its own
    if ns.Ride then ns.Errors.Call("ride", ns.Ride.Update) end
    local g = E.Focused()
    if not g then return end
    local top = g:Top()
    local ids, n, j = Wipe(idsBuf), top:Count(), top.pos
    while j <= n and #ids < 6 do
        local s = top:Step(j)
        if s and s.quest and top:Applicable(s) and not top.save.skips[s.id] then ids[#ids + 1] = s.quest end
        j = j + 1
    end
    if ns.QuestData then ns.QuestData.Check(ids) end
    local Nt = ns.Notice
    if not Nt then return end
    if top.status == "logfull" then
        local names = {}
        for _, id in ipairs(top:UnneededLogQuests()) do
            if #names >= 5 then break end
            names[#names + 1] = ns.Names.Quest(id, "#" .. id)
        end
        local L = ns.L
        local text = #names > 0 and ns.U.Fill(L.LOGFULL_LIST, { list = table.concat(names, ", ") }) or L.LOGFULL
        Nt.Push({ id = "logfull", kind = "tip", priority = 70, icon = "notice.tip", text = text })
        E.logfullShown = true
    elseif E.logfullShown then
        E.logfullShown = false
        Nt.Remove("logfull")
    end
end

-- The visible steps of a guide (its background goals, then the current step), into `list` (appended).
local function Visible(g, list)
    local top = g:Top()
    for _, b in ipairs(top.bg) do
        local s = top:Step(b)
        if s and top:IsStop(s, b) then list[#list + 1] = s end
    end
    local cur = top:Current()
    if cur then list[#list + 1] = cur end
    return list
end

-- Travel steps can complete by themselves only when both the player's map position and world
-- positions (for yards) can be read; otherwise the player moves past them by hand.
function E.CanTrack() return ns.Feature.IsOn("position") and ns.Feature.IsOn("worldpos") end

-- Listens only to what the visible steps need; watches only their items.
function E.Rewire()
    -- (a nested round, which nothing here causes today, would get its own tables)
    local nested = E.rewiring
    E.rewiring = true
    local want = nested and {} or Wipe(wantBuf)
    local items = nested and {} or Wipe(itemsBuf)
    local vis = nested and {} or Wipe(visBuf)
    for ev in pairs(ALWAYS) do want[ev] = true end
    for _, g in pairs(E.guides) do
        Visible(g, vis)
        -- v0.2: optional steps that show only while an item is in the bags (cond item=<id>)
        for id in pairs(g:Top():CondItems()) do
            items[id] = true
            want.ItemsChanged = true
        end
        -- 2026-12-06: waiting on a step "on the way": a quest, flight path, bind or spot ahead moves the guide on
        local top = g:Top()
        if top:WatchesAhead() then
            want.QuestsChanged, want.QuestTurnedIn, want.TaxiChanged, want.BindChanged = true, true, true, true
            want.Position, want.ZoneChanged = true, true
            local ahead = top.ahead
            if ahead and ahead.items and next(ahead.items) then
                want.ItemsChanged = true
                for id in pairs(ahead.items) do items[id] = true end
            end
        end
    end
    do
        for _, s in ipairs(vis) do
            local def = ST.Get(s.type)
            for _, ev in ipairs(def.events) do want[ev] = true end
            -- a travel step auto-skips when its target gets done; an override goal reads quests and items
            if def.travel then want.QuestsChanged, want.QuestTurnedIn = true, true end
            if s.overrideAst then want.QuestsChanged, want.QuestTurnedIn, want.ItemsChanged = true, true, true end
            if s.item then items[s.item] = true end
            if s.useItem then items[s.useItem] = true end   -- v0.2: the step button and "use it now"
            -- an any-order group picks the nearest step, so it follows the player's position
            if s.anyOrder then want.Position = true end
        end
    end
    for id in pairs(E.items) do
        if not items[id] then
            GS.UnwatchItem(id)
            E.items[id] = nil
        end
    end
    -- an item that's newly watched and already in the bags may finish a step at once (e.g. after a
    -- /reload, or loot picked up before the step came up): evaluate again once it's read
    local fresh
    for id in pairs(items) do
        if not E.items[id] then
            GS.WatchItem(id)
            E.items[id] = true
            if GS.ItemCount(id) > 0 then
                fresh = fresh or {}
                fresh[id] = true
            end
        end
    end
    for ev in pairs(E.listening) do
        if not want[ev] then
            if ev ~= "Position" then ns.Bus.Off(ev, E) end
            E.listening[ev] = nil
        end
    end
    for ev in pairs(want) do
        if not E.listening[ev] then
            if ev ~= "Position" then ns.Bus.On(ev, E, E.OnBus, "engine", 60) end
            E.listening[ev] = true
        end
    end
    local poll = want.Position and E.CanTrack()
    if poll and not E.ticker then
        E.ticker = Co.Ticker(0.25, function() ns.Errors.Call("engine", E.RefreshAll, "tick") end)
    elseif not poll and E.ticker then
        E.ticker:Cancel()
        E.ticker = nil
    end
    E.rewiring = nested
    if fresh then
        -- beta.5 bug 1: the window, the step button and the tooltip may have drawn this item's count before it was
        -- read (StepChanged comes first, then this rewire), so its first read is also an ItemsChanged, like any bag
        -- change. The engine re-evaluates first, as before. Ends: the next round watches nothing new.
        E.RefreshAll()
        ns.Bus.Fire("ItemsChanged", fresh)
    end
end

function E.OnBus(ev)
    if not E.restored and GS.ready then return E.Restore() end
    E.RefreshAll(ev)
end
for ev in pairs(ALWAYS) do
    ns.Bus.On(ev, E, E.OnBus, "engine", 60)
    E.listening[ev] = true
end

-- ------------------------------------------------------------------ the player's actions (focused guide)
-- Undo (v0.2): the last 10 of the player's skip / next / not doing / set current actions, this session.
-- An "Undo" button shows on the notice line for 30 s after a skip or "not doing"; /aog undo works later too.
E.undo = {}
-- (basics batch Q2: the undo line stays 30 s; every entry may carry a `label`, "Skipped: Kill Hogger")
E.UNDO_MAX, E.UNDO_SECONDS = 10, 30
local undoToken = 0

local function PushUndo(entry)
    table.insert(E.undo, entry)
    if #E.undo > E.UNDO_MAX then table.remove(E.undo, 1) end
end

-- Q2: what the next Undo takes back, as a short label ("Skipped: Kill Hogger"), or nil when the stack is empty.
-- An entry without its own label gets the plain word (UNDO).
function E.UndoLabel()
    local u = E.undo[#E.undo]
    if not u then return nil end
    if type(u.label) == "string" and u.label ~= "" then return u.label end
    return ns.L.UNDO
end

-- A step's plain text for an undo label (colour codes and links out, cut to 40 letters); nil when it has none.
local function StepLabel(top, step)
    if not (top and step) then return nil end
    local ok, t = pcall(top.Text, top, step)
    if not ok or type(t) ~= "string" then return nil end
    t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", "")
    t = t:gsub("^%s+", ""):gsub("%s+$", "")
    if t == "" then return nil end
    return ns.U.Utf8Cut and ns.U.Utf8Cut(t, 40) or t
end
E.StepLabel = StepLabel

-- v0.3: the one undo line (30 s, Undo button; /aog undo works later too). entry = a new undo stack entry (nil:
-- the caller pushed it); opts { source, menu = { { text, fn } }, why (hover line), quiet }. Used by Skip / Not
-- doing and by what the guide decides by itself (quest giver check, lost quests).
function E.UndoLine(text, entry, opts)
    opts = opts or {}
    if entry then PushUndo(entry) end
    local Nt = ns.Notice
    if not Nt then return end
    undoToken = undoToken + 1
    local token = undoToken
    Nt.Push({ id = "undo", kind = "tip", priority = 60, icon = "notice.tip", text = text, source = opts.source,
        menu = opts.menu, why = opts.why, button = { text = ns.L.UNDO, fn = function() E.Undo() end } }, opts.quiet)
    Co.After(E.UNDO_SECONDS, function()
        if token == undoToken and ns.Notice then ns.Notice.Remove("undo") end
    end)
end

-- The undo text for an action on `step` (Q2: it names the step, "Skipped: Kill Hogger"; the old plain text for a
-- step with no text).
local function UndoText(kind, top, step)
    local L = ns.L
    local name = StepLabel(top, step)
    if kind == "NotDoing" then
        return name and ns.U.Fill(L.UNDO_NOTDOING_STEP, { step = name }) or L.UNDO_NOTDOING
    elseif kind == "Tick" then
        return name and ns.U.Fill(L.UNDO_TICKED_STEP, { step = name }) or L.UNDO_TICKED
    end
    return name and ns.U.Fill(L.UNDO_SKIPPED_STEP, { step = name }) or L.UNDO_SKIPPED
end
E.UndoText = UndoText

local function UndoNotice(text)
    -- quiet: Act's StepChanged redraws it
    E.UndoLine(text, nil, { quiet = true })
end

-- (2026-12-09) set only while E.Tick runs Act: every tick gets the undo line (a box is easier to hit by mistake)
local ticking = false

local function Act(method, ...)
    local g = E.Focused()
    if not g then return false end
    local top = g:Top()
    local before = top:Snapshot()
    local cur = top:Current()
    local wasDone = cur and top:Done(cur)
    local ok = top[method](top, ...)
    if ok then
        -- v0.3 B1: the player picks a step before the "start at my level" spot: the earlier part works normally again
        -- (only the player's own pick; a Back press or the guide's own jumps keep it; Undo puts it back)
        if method == "SetCurrent" and top.save.startAt then
            local si = top:StartIndex()
            if si and top.pos < si then
                top.save.startAt = nil
                top:Store()
            end
        end
        -- Q2: the entry's label says what Undo takes back (the step it was on: skipped / ticked / not doing / moved)
        local kind
        if ticking and cur and not wasDone then
            kind = ST.Get(cur.type).manualDone and "Tick" or "Skip"
        elseif method == "Skip" or method == "NotDoing" or (method == "Next" and cur and not wasDone
            and not ST.Get(cur.type).manualDone) then
            kind = method
            -- (taking a "Not doing" back has no undo line of its own)
            if method == "NotDoing" and select(2, ...) == false then kind = nil end
        end
        local text
        if kind then
            -- (Skip / NotDoing name their own step or quest when given one; else the step it was on)
            local subject = cur
            local arg = ...
            if method == "Skip" and arg ~= nil then
                local i = top:IndexOf(top:Resolve(arg))
                subject = (i and top:Step(i)) or cur
            end
            text = UndoText(kind, top, subject)
            -- (not doing: the quest's own name when known)
            local qn = method == "NotDoing" and type(arg) == "number" and ns.Names and ns.Names.Quest(arg)
            if type(qn) == "string" and qn ~= "" then text = ns.U.Fill(ns.L.UNDO_NOTDOING_STEP, { step = qn }) end
        end
        if method ~= "Back" then
            PushUndo({ guide = top, snap = before, label = text or StepLabel(top, cur) })
        end
        if text then UndoNotice(text) end
        -- (live brain decision log: the player's own move; the ids are the ones Store already wrote, no lookups)
        ns.Brain.Note(top, cur and cur.id, top.save.current, "player:" .. method)
        E.RefreshAll("action")
        ns.Bus.Fire("StepChanged", g)
        -- v0.3 game data recording (Data\Gather.lua): what the player did on which step (the guide + step id only)
        -- (a Next on a step that isn't done counts as a skip; NotDoing with on = false is taking it back)
        if cur then
            local what = method
            if method == "Next" and not wasDone and not ST.Get(cur.type).manualDone then what = "Skip" end
            if method == "NotDoing" and select(2, ...) == false then what = "Doing" end
            ns.Bus.Fire("StepAction", what, top.key, cur.id)
        end
    end
    return ok
end
function E.Skip(id) return Act("Skip", id) end
function E.SetCurrent(id) return Act("SetCurrent", id) end
function E.Back() return Act("Back") end
function E.Next() return Act("Next") end
-- (2026-12-09) the tick box (UI\TickBox.lua): Next on the step the box was drawn for, only while it is still the
-- focused guide's current step (a stale click does nothing). Changes only our own save (done / skips), never the game.
function E.Tick(id)
    local g = E.Focused()
    local cur = g and g:Top():Current()
    if id == nil or not cur or cur.id ~= id then return false end
    ticking = true
    local ok, r = pcall(Act, "Next")
    ticking = false
    if not ok then error(r, 0) end
    return r
end
-- "Not doing this quest": its steps and its follow-ups (through `pre`) drop out; on = false takes it back.
function E.NotDoing(questID, on) return Act("NotDoing", questID, on) end

-- v0.3 C8: what the guide decides by itself on guide `top` (any open guide or detour, not only the focused one):
-- method "NotDoing" (q) or "SetCurrent" (step id) only. Guide methods only: never a quest-log function (tos).
-- Snapshot + undo entry like the player's own actions; text = the undo line (nil = none); opts as E.UndoLine plus
-- `after` (run after an Undo restored the snapshot). StepAction "Auto<method>" for the recorder.
E.AUTO = { NotDoing = true, SetCurrent = true }
function E.Auto(top, method, arg, text, opts)
    if not (top and E.AUTO[method]) then return false end
    local before = top:Snapshot()
    local cur = top:Current()
    local ok = top[method](top, arg, method == "SetCurrent" or nil)
    if not ok then return false end
    ns.Brain.Note(top, cur and cur.id, top.save.current, "auto:" .. method)   -- (decision log)
    opts = opts or {}
    local entry = { guide = top, snap = before, after = opts.after }
    if text then
        E.UndoLine(text, entry, { source = opts.source, menu = opts.menu, why = opts.why, quiet = true })
    else
        PushUndo(entry)
    end
    E.RefreshAll("action")
    local g = E.Focused()
    if g then ns.Bus.Fire("StepChanged", g) end
    if cur then ns.Bus.Fire("StepAction", "Auto" .. method, top.key, cur.id) end
    return true
end

function E.Undo()
    local u = table.remove(E.undo)
    if not u then return false end
    if u.kind == "qg" then
        -- v0.3 C3: quests the quest giver check passed over come back ("Show it again")
        undoToken = undoToken + 1
        if ns.Notice then ns.Notice.Remove("undo") end
        local QG, any = ns.QuestGiver, false
        for _, q in ipairs(u.quests or {}) do
            if QG and QG.ShowAgain(q) then any = true end
        end
        return any
    end
    if u.kind == "startat" then
        -- v0.3 B1: back to the guide / step from before "Start here" (Engine\StartAt.lua)
        undoToken = undoToken + 1
        if ns.Notice then ns.Notice.Remove("undo") end
        local ok, done = ns.Errors.Call("startat", ns.StartAt.Undo, u)
        return ok and done == true
    end
    if u.kind == "fn" then
        -- live brain S2 (Engine\Training.lua): a "Training first" / "Training waits" line taken back
        undoToken = undoToken + 1
        if ns.Notice then ns.Notice.Remove("undo") end
        local ok, r = ns.Errors.Call("engine", u.fn)
        E.RefreshAll("action")
        local g = E.Focused()
        if g then ns.Bus.Fire("StepChanged", g) end
        return ok and r == true
    end
    if u.kind == "chain" then
        -- v0.2.5: back to the finished guide (the joined guide stays saved, with its progress)
        local packId, routeId = u.from:match("^([^/]+)/(.+)$")
        if E.guides[u.to] then E.Close(u.to) end
        local og = packId and E.Open(packId, routeId)
        E.SaveActive()
        if og then ns.Bus.Fire("StepChanged", og) end
        return og ~= nil
    end
    local fromId = u.guide.save.current
    u.guide:Restore(u.snap)
    if u.after then ns.Errors.Call("engine", u.after, u.guide) end   -- v0.3 C8 (E.Auto)
    ns.Brain.Note(u.guide, fromId, u.guide.save.current, "undo")   -- (decision log)
    undoToken = undoToken + 1
    if ns.Notice then ns.Notice.Remove("undo") end
    E.RefreshAll("action")
    local g = E.Focused()
    if g then ns.Bus.Fire("StepChanged", g) end
    local s = u.guide:Current()
    if s then ns.Bus.Fire("StepAction", "Undo", u.guide.key, s.id) end
    return true
end

-- Self-test line (beta.11 bug: later steps' "Optional:" lines after going back): how many optional lines the
-- current step shows and where they come from: "behind" (steps before it, the normal case), "group" (its any-order
-- group), "ahead" (a step after it: a bug), "waiting" (riding along unseen until their quest is in the log).
ns.SelfChecks[#ns.SelfChecks + 1] = { label = "optional", fn = function(h)
    h.Count()
    local g = E.Focused()
    local top = g and g:Top()
    local cur = top and top:Current()
    if not cur then h.Info("optional: no current step") return end
    local shown, behind, group, ahead, waiting = 0, 0, 0, {}, 0
    for _, s in ipairs(top:Background()) do
        if s.flags.optional then
            shown = shown + 1
            if s.index < cur.index then behind = behind + 1
            elseif s.anyOrder and s.anyOrder == cur.anyOrder then group = group + 1
            else ahead[#ahead + 1] = s.id end
        end
    end
    for _, b in ipairs(top.bg) do
        local s = top:Step(b)
        if s and s.flags.optional and top:WaitsForQuest(s) then waiting = waiting + 1 end
    end
    h.Info(("optional: %d lines at %s (behind %d, group %d, ahead %d, waiting %d)"):format(shown, tostring(cur.id),
        behind, group, #ahead, waiting))
    if #ahead > 0 then h.Problem("optional: lines from later steps: " .. table.concat(ahead, ",", 1, math.min(#ahead, 3))) end
end }

-- Detours: a module registers how to rebuild a kind's steps (so an active detour survives /reload).
function E.RegisterDetour(kind, fn) E.detourSources[kind] = fn end

function E.PushDetour(kind, id)
    local g = E.Focused()
    local src = E.detourSources[kind]
    local steps = g and src and src(id)
    if not steps then return false end
    g:Top():PushDetour(kind, id, steps)
    E.RefreshAll()
    ns.Bus.Fire("StepChanged", g)
    return true
end

-- ------------------------------------------------------------------ basics batch P11 / P12
-- P11: why a step of guide `top` is left out, for the Skipped page: "skip" (the player skipped it), "notdoing",
-- "notoffered" (the quest giver didn't offer it); nil for anything else (not on this server, before the start spot,
-- a lost quest: those have their own ways back).
function E.SkippedWhy(top, step)
    local why = top and step and top:SkipReason(step)
    if why == "skip" or why == "notdoing" or why == "notoffered" then return why end
    return nil
end

-- P11: the skipped steps of guide `top` in route order, { step, why } each; a quest marked "Not doing" shows once
-- (its first step), not once per step.
function E.SkippedList(top)
    local out, seenQ = {}, {}
    if not top then return out end
    for i = 1, top:Count() do
        local s = top:Step(i)
        local why = s and top:Applicable(s, true) and E.SkippedWhy(top, s)
        if why then
            local q = s.quest
            local qkey = (why ~= "skip" and q) and (why .. ":" .. q) or nil
            -- (Next on the accept step drops the quest: that one line stands for all its steps)
            if why == "skip" and s.type == "accept" and q then seenQ["notdoing:" .. q] = true end
            if not (qkey and seenQ[qkey]) then
                if qkey then seenQ[qkey] = true end
                out[#out + 1] = { step = s, why = why }
            end
        end
    end
    return out
end

-- P11 "Bring back" (undo-able): a skipped step behind the current one becomes the current step (pinned, as picking
-- it); one ahead just comes back on the way. A "Not doing" quest is taken back; a quest the giver didn't offer is
-- shown again. Returns true when something changed.
function E.BringBack(id)
    local g = E.Focused()
    if not g then return false end
    local top = g:Top()
    local i = top:IndexOf(top:Resolve(id))
    local s = i and top:Step(i)
    local why = s and E.SkippedWhy(top, s)
    if not why then return false end
    local before = top:Snapshot()
    local ok
    if why == "notdoing" then
        -- (the quest itself, or the dropped quest it follows through `pre`)
        local nd = top.save.notDoing or {}
        local q = s.quest
        for _ = 1, 10 do
            if nd[q] or top:PassedByHand(q, "accept") then break end
            local from
            for _, p in ipairs(top:PreMap()[q] or {}) do
                if top:Dropped(p) then from = p break end
                if top:PassedByHand(p, "turnin") then
                    for _, k in ipairs(top:QuestSteps()[p].turnin) do top.save.skips[top:Step(k).id] = nil end
                end
            end
            if not from then break end
            q = from
        end
        ok = top:NotDoing(q, false)
    elseif why == "notoffered" then
        local QG = ns.QuestGiver
        ok = QG and QG.ShowAgain and QG.ShowAgain(s.quest) or false
    else
        top.save.skips[s.id] = nil
        if i < top.pos then
            ok = top:SetCurrent(s.id)
        else
            top:Store()
            ok = true
        end
    end
    if not ok then return false end
    local label = ns.U.Fill(ns.L.BROUGHT_BACK, { step = StepLabel(top, s) or tostring(s.id) })
    if why == "notoffered" then
        E.UndoLine(label, nil, { quiet = true })
    else
        E.UndoLine(label, { guide = top, snap = before, label = label }, { quiet = true })
    end
    E.RefreshAll()
    ns.Bus.Fire("StepChanged", g)
    return true
end

-- P12 "Start this guide over" (the focused guide; its detours close; other guides untouched). The player's skips,
-- ticks, "not doing", start spot and place are cleared; quests the game says are done stay done (the steps advance
-- past them again). Undo takes it back this session; the old progress is also kept as one saved backup
-- (save.restartBackup) so "Bring back my old progress" works after a /reload: saved data is never thrown away.
local function BackupOf(save)
    local U = ns.U
    return { skips = U.Copy(save.skips or {}), done = save.done and U.Copy(save.done) or nil,
        notDoing = save.notDoing and U.Copy(save.notDoing) or nil, startAt = save.startAt and U.Copy(save.startAt) or nil,
        current = save.current, pin = save.pin, finished = save.finished, time = Co.Now and Co.Now() or nil }
end

function E.Restart()
    local g = E.Focused()
    if not g or ns.DB.readOnly.char then return false end
    for _ = 1, 10 do
        if g:Top() == g then break end
        g:PopDetour()
    end
    local before = g:Snapshot()
    local save = g.save
    save.restartBackup = BackupOf(save)
    save.skips, save.done, save.notDoing, save.startAt = {}, nil, nil, nil
    save.current, save.pin, save.finished, save.far = nil, nil, nil, nil
    g.pos, g.pinned, g.pinDone, g.passed, g.bg = 1, false, false, nil, {}
    g:Advance()
    g:Store()
    local title = GuideTitle(g.key:match("^([^/]+)/"))
    E.UndoLine(ns.U.Fill(ns.L.UNDO_RESTART, { guide = title }), { guide = g, snap = before,
        label = ns.U.Fill(ns.L.UNDO_RESTART, { guide = title }),
        after = function(gg) gg.save.restartBackup = nil end }, { quiet = true })
    ns.Print(ns.U.Fill(ns.L.RESTART_DONE, { guide = title }))
    E.RefreshAll()
    ns.Bus.Fire("StepChanged", g)
    return true
end

-- P12: the saved backup of guide `g` (the focused one by default), or nil.
function E.RestartBackup(g)
    g = g or E.Focused()
    local b = g and g.save and g.save.restartBackup
    return type(b) == "table" and b or nil
end

-- P12 "Bring back my old progress": the backup goes back in (undo-able); the backup itself is used up.
function E.RestoreBackup()
    local g = E.Focused()
    local b = E.RestartBackup(g)
    if not b or ns.DB.readOnly.char then return false end
    for _ = 1, 10 do
        if g:Top() == g then break end
        g:PopDetour()
    end
    local before = g:Snapshot()
    local save = g.save
    save.skips = type(b.skips) == "table" and b.skips or {}
    save.done, save.notDoing, save.startAt = b.done, b.notDoing, b.startAt
    save.current, save.pin, save.finished = b.current, b.pin, b.finished
    save.restartBackup = nil
    g.pinned, g.pinDone, g.passed, g.bg = false, false, nil, {}
    g:Load()
    g:Store()
    PushUndo({ guide = g, snap = before, label = ns.L.RESTART_BACKUP,
        after = function(gg) gg.save.restartBackup = b end })
    E.RefreshAll()
    ns.Bus.Fire("StepChanged", g)
    return true
end

-- Slash words for moving by hand (the window gets buttons in M3).
ns.Slash.Add("next", function() E.Next() end, "HELP_NEXT")   -- Q9
-- P12: asks first (the confirm dialog), then E.Restart. Used by /aog restart and the active card's button.
function E.AskRestart()
    local g = E.Focused()
    if not g then return false end
    local title = GuideTitle(g.key:match("^([^/]+)/"))
    if ns.Popups and ns.Popups.Confirm then
        return ns.Popups.Confirm({ kind = "restart", text = ns.U.Fill(ns.L.DIALOG_RESTART, { guide = title }),
            accept = function() E.Restart() end })
    end
    return E.Restart()
end
ns.Slash.Add("restart", function() E.AskRestart() end, "HELP_RESTART")
ns.Slash.Add("skip", function() E.Skip() end, "HELP_SKIP")
ns.Slash.Add("undo", function()
    if not E.Undo() then ns.Print(ns.L.UNDO_NONE) end
end, "HELP_UNDO")
ns.Slash.Add("back", function() E.Back() end, "HELP_BACK")
