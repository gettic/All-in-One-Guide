-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Live training (the live brain, slice 2, 2026-12-12; the live brain plan's S2, the user's answers Q1-Q5, Q7, Q11:
-- "Yes, all suggestions"). Worked out from the player's real state, never from the route's fixed stops:
--   * what is waiting: every class spell of Data\Own.lua up to your level that your spell book doesn't know,
--     a later rank only once the rank before it is known or waits too (a talent's ranks never: its first rank comes
--     from the talent); checked against your class trainer's own window (Q7): a spell it doesn't teach drops out, a
--     level it moved is followed (saved per character)
--   * what your money pays for (Q4): brand-new spells first, then the highest new ranks; the rest is one "when you have"
--     line
--   * when (Q1, Q2, Q11): on an event (level up, quest taken / done / handed in, zone change, revive, trainer closed,
--     money, a new step), a class trainer of yours that costs at most NEAR_SECONDS extra compared with going straight
--     to the step you are on (walking / riding time from where you stand; another map of the same continent counts the
--     same way) -> "Train" comes in first as a one-step detour, with one "why" line and Undo (Q15). Never while you
--     picked a step by hand, in combat, dead, on a flight or aboard, nor while another detour is open.
--   * the route's own class train stops are chances (Q6): shown only when something your money pays for is waiting,
--     passed over by themselves otherwise; a train step ticks itself once nothing affordable is left (the trainer
--     window closed, trained elsewhere, a book)
--   * walking away (Q5): AWAY_YD further from the trainer than you have been on this step, without training -> the
--     step steps back to "waiting for the next trainer on the way" with one small line (Undo), no nagging: that
--     trainer is not offered again at this level; nor after Next / Skip / Undo on a train step
-- Never talks to the trainer, opens its window or buys anything (Blizzard rules): data, arrow and text only.
--   ns.Training.Plan() -> { afford = {..}, short = {..}, cost, shortCost } or nil (unknown: no class data, spell
--       book not readable yet)            .IsClassStep(step)   .StepDone(step) -> true / false / nil (unknown)
--   ns.Training.Text(step) -> the live text or nil          .Decide(cause)  (Engine.RefreshAll, through ns.Brain)
local _, ns = ...
local Co, GS = ns.Compat, ns.GameState

local TG = { NEAR_SECONDS = 60, WALK = 7, AWAY_YD = 100, ver = 0, lists = {}, stats = { decides = 0, trips = 0, waved = 0 } }
ns.Training = TG
TG.KIND = "train"

-- ------------------------------------------------------------------ data
-- A class's spells the class trainers of your faction teach: { { id, level, cost, prev, rank, teach }, ... } by level
-- (parsed once per class and faction; prev = the spell it needs first: the rank before it, or a quest spell).
-- faction: "Alliance" / "Horde" (default: yours; unknown = both factions' spells).
local SIDE = { Alliance = 1, Horde = 2 }
function TG.List(class, faction)
    if not class then return nil end
    if faction == nil then faction = Co.Player().faction end
    local key = tostring(class) .. "|" .. tostring(faction)
    local l = TG.lists[key]
    if l ~= nil then return l or nil end
    local flat = type(ns.ClassSpells) == "table" and ns.ClassSpells[class]
    if type(flat) ~= "table" then TG.lists[key] = false return nil end
    local side = SIDE[faction]
    l = {}
    for k = 1, #flat - 6, 7 do
        local s = flat[k + 6] or 3
        if not side or s == 3 or s == side then
            l[#l + 1] = { id = flat[k], level = flat[k + 1], cost = flat[k + 2], prev = flat[k + 3], rank = flat[k + 4], teach = flat[k + 5] }
        end
    end
    if #l == 0 then l = false end
    TG.lists[key] = l
    return l or nil
end

-- The per-character save (Q7 window check, the waved trainer): { off = { [id] = true }, lvl = { [id] = level },
-- wave = { npc, level } }. Read-only (a newer save): a copy that is never written back.
local save
local function Save()
    if save then return save end
    if not (ns.DB and ns.DB.char and ns.DB.Module) then return {} end
    local t = ns.DB.Module("training", "char", 1)
    t.off = type(t.off) == "table" and t.off or {}
    t.lvl = type(t.lvl) == "table" and t.lvl or {}
    t.need = type(t.need) == "table" and t.need or {}
    if type(t.wave) ~= "table" then t.wave = nil end
    save = t
    return t
end
TG.Save = Save

function TG.Changed()
    TG.ver = TG.ver + 1
    TG.cache = nil
end

local function Level() return GS.level or Co.Player().level end
local function Class() return Co.Player().class end

-- ------------------------------------------------------------------ what is waiting
-- Unknown spells a trainer of yours teaches now (in order: a later rank right after the one before it), or nil when
-- the spell book can't be read (no class data, the game state isn't ready, the spell reads answer nothing).
function TG.Pending()
    if not GS.ready then return nil end
    local class, lv = Class(), Level()
    local list = TG.List(class)
    if not (list and type(lv) == "number") then return nil end
    local c = TG.cache
    if c and c.ver == TG.ver and c.lv == lv and c.class == class then return c.list end
    local sv = Save()
    local known = {}
    local function Known(id)
        local k = known[id]
        if k == nil then
            k = Co.IsPlayerSpell(id)
            if k == nil then return nil end
            known[id] = k
        end
        return k
    end
    -- the spell book must answer (the first spell of the list is asked; nil = not readable)
    if Known(list[1].id) == nil then return nil end
    local out, soon, again = {}, {}, true
    while again do
        again = false
        for _, e in ipairs(list) do
            local need = sv.lvl[e.id] or e.level
            if need <= lv and not soon[e.id] and not sv.off[e.id] and not sv.need[e.id] and Known(e.id) == false
                and (e.prev == 0 or Known(e.prev) == true or soon[e.prev]) then
                soon[e.id] = true
                out[#out + 1] = e
                again = true
            end
        end
    end
    TG.cache = { ver = TG.ver, lv = lv, class = class, list = out }
    return out
end

-- What the money pays for (Q4): brand-new spells first, then the highest new ranks (a rank only after the one before
-- it, known or bought in this plan). Money unknown: everything. Cached per spell-book change, level and money.
local function Better(a, b)
    local na, nb = a.prev == 0, b.prev == 0
    if na ~= nb then return na end
    if a.level ~= b.level then return a.level > b.level end
    return a.teach < b.teach
end
function TG.Plan()
    local pend = TG.Pending()
    if not pend then return nil end
    local money = Co.Money()
    local p = TG.plan
    if p and p.from == pend and p.money == money then return p end
    local order = {}
    for i, e in ipairs(pend) do order[i] = e end
    table.sort(order, Better)
    local inPend, taken = {}, {}
    for _, e in ipairs(pend) do inPend[e.id] = true end
    local left = money or math.huge
    local afford, cost, again = {}, 0, true
    while again do
        again = false
        for _, e in ipairs(order) do
            if not taken[e.id] and (not inPend[e.prev] or taken[e.prev]) and e.cost <= left then
                taken[e.id] = true
                left = left - e.cost
                cost = cost + e.cost
                afford[#afford + 1] = e
                again = true
            end
        end
    end
    local short, shortCost = {}, 0
    for _, e in ipairs(order) do
        if not taken[e.id] then
            short[#short + 1] = e
            shortCost = shortCost + e.cost
        end
    end
    table.sort(afford, Better)
    p = { from = pend, money = money, afford = afford, short = short, cost = cost, shortCost = shortCost }
    TG.plan = p
    return p
end

-- ------------------------------------------------------------------ class train steps
local trainerIds
local function IsClassTrainer(id)
    if not trainerIds then
        trainerIds = {}
        for _, flat in pairs(type(ns.ClassTrainers) == "table" and ns.ClassTrainers or {}) do
            local k = 1
            while type(flat[k]) == "number" do
                trainerIds[flat[k]] = true
                k = k + 3 + (flat[k + 2] or 0) * 3
            end
        end
    end
    return trainerIds[id] == true
end
TG.IsClassTrainer = IsClassTrainer

-- A train step about your class spells: our own live one, a route step at a class trainer, or one that names no
-- trainer (the class trainer is picked live, Engine\Trainers.lua). Weapon masters, First Aid: not.
function TG.IsClassStep(step)
    if type(step) ~= "table" or step.type ~= "train" then return false end
    if step.live then return true end
    local npc = tonumber(step.npc) or tonumber(step.targetNpc)
    if npc then return IsClassTrainer(npc) end
    return true
end

-- A class train step is done once nothing your money pays for is waiting; nil = unknown (the step is ticked by hand).
function TG.StepDone(step)
    if not TG.IsClassStep(step) then return nil end
    local p = TG.Plan()
    if not p then return nil end
    return #p.afford == 0
end

-- ------------------------------------------------------------------ text
local function Coins(c)
    local L = ns.L
    c = math.floor(tonumber(c) or 0)
    local g, s, k = math.floor(c / 10000), math.floor(c % 10000 / 100), c % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = ns.U.Fill(L.COIN_GOLD, { n = g }) end
    if s > 0 then parts[#parts + 1] = ns.U.Fill(L.COIN_SILVER, { n = s }) end
    if k > 0 or #parts == 0 then parts[#parts + 1] = ns.U.Fill(L.COIN_COPPER, { n = k }) end
    return table.concat(parts, " ")
end
TG.Coins = Coins

local function Names(list)
    local L = ns.L
    local out = {}
    for _, e in ipairs(list) do
        local name = Co.SpellName(e.id) or Co.SpellName(e.teach) or L.TRAIN_SPELL_UNKNOWN
        if (e.rank or 0) >= 2 then name = ns.U.Fill(L.TRAIN_RANK, { name = name, rank = e.rank }) end
        out[#out + 1] = name
    end
    return table.concat(out, ", ")
end

-- How much more money (copper) the spells your money doesn't pay for need: all waiting spells' cost minus your money
-- now (unknown money: their own cost).
function TG.MoreNeeded(p)
    local money = p and p.money
    if type(money) ~= "number" then return p and p.shortCost or 0 end
    return math.max(1, p.cost + p.shortCost - money)
end

-- The live text of a class train step ("Train A, B (1s 20c)" and the "when you have" line), or nil (the route's own).
function TG.Text(step)
    if not TG.IsClassStep(step) then return nil end
    local p = TG.Plan()
    if not p or (#p.afford == 0 and #p.short == 0) then return nil end
    local L = ns.L
    local lines = {}
    if #p.afford > 0 then
        lines[1] = ns.U.Fill(L.TRAIN_LIVE, { spells = Names(p.afford), cost = Coins(p.cost) })
    end
    if #p.short > 0 then
        lines[#lines + 1] = ns.U.Fill(L.TRAIN_LATER_GOLD, { spells = Names(p.short), gold = Coins(TG.MoreNeeded(p)) })
    end
    return table.concat(lines, "\n")
end

-- ------------------------------------------------------------------ deciding (Q1, Q2, Q11)
-- Seconds the trainer t costs on top of going straight from here (m, x, y) to the step's spot (none: there and back).
local function Speed()
    local run = Co.RunSpeed and Co.RunSpeed()
    return (type(run) == "number" and run > TG.WALK) and run or TG.WALK
end
function TG.Extra(m, x, y, t, step)
    local Geo = ns.Geo
    local toT = Geo.Distance(m, x, y, t.map, t.x, t.y)
    if not toT then return nil end
    local extra = toT * 2
    if step and step.map and step.x and step.y then
        local direct = Geo.Distance(m, x, y, step.map, step.x, step.y)
        local after = Geo.Distance(t.map, t.x, t.y, step.map, step.x, step.y)
        if direct and after then extra = toT + after - direct end
    end
    return math.max(0, extra) / Speed(), toT
end

-- The class trainer of yours that costs the least extra time on the way to `step`, if at most NEAR_SECONDS:
-- entry, seconds, yards to it.
function TG.Near(step)
    local TR = ns.Trainers
    local p = Co.Player()
    if not (TR and p.class) then return nil end
    local m, x, y = ns.Geo.Player()
    if not m then return nil end
    local sv = Save()
    local wave = sv.wave
    local lv = Level()
    local best, bs, by
    for _, t in ipairs(TR.List(p.class, p.faction)) do
        if not (wave and wave.level == lv and (wave.all or wave.npc == t.id)) then
            local s, yd = TG.Extra(m, x, y, t, step)
            if s and s <= TG.NEAR_SECONDS and (not bs or s < bs) then best, bs, by = t, s, yd end
        end
    end
    return best, bs, by
end

-- The detour's steps from its id ("<npc>_<map>_<x%>_<y%>"): one live train step at that trainer.
function TG.DetourSteps(id)
    local npc, map, x, y = tostring(id):match("^(%d+)_(%d+)_([%d%.]+)_([%d%.]+)$")
    if not npc then return nil end
    return { { type = "train", live = true, npc = tonumber(npc), map = tonumber(map), x = tonumber(x) / 100,
        y = tonumber(y) / 100, r = 8 } }
end

local function TrainDetour(g)
    local c = g and g.child
    return c and c.save and c.save.kind == TG.KIND and c or nil
end
TG.TrainDetour = TrainDetour

-- Waves live training for this level (Undo, Next / Skip / another step picked on a train step, walking away): no
-- trainer of yours is offered as a "Train" stop again until a level ("waiting for the next trainer on the way", Q5 =
-- the route's own train stops, which still show as chances, or the next level). npc = the trainer said no to.
-- (an older save's { npc, level } without `all` waves only that trainer, as before)
function TG.Wave(npc)
    local sv = Save()
    if type(npc) ~= "number" then return end
    sv.wave = { npc = npc, level = Level(), all = true }
    TG.stats.waved = TG.stats.waved + 1
end

-- The trainer a train step stands for (its own, or the one picked live), or nil.
local function StepTrainer(step)
    local npc = tonumber(step.npc) or tonumber(step.targetNpc)
    if npc then return npc, step.map, step.x, step.y end
    local TR = ns.Trainers
    local e = TR and TR.For(step)
    if e then return e.id, e.map, e.x, e.y end
    return nil, step.map, step.x, step.y
end

local function Blocked(g)
    local st = ns.Brain and ns.Brain.state or {}
    if st.combat or st.dead or st.ghost or st.taxi or GS.taxi or Co.OnTaxi() then return true end
    if not GS.ready or g.pinned then return true end
    return false
end

-- Q5: on a class train step that isn't done, walking AWAY_YD further from its trainer than the closest you have been
-- on this step -> the step steps back (the detour closes / the route's chance is passed) with one line and Undo.
local function WalkAway(g)
    local top = g:Top()
    local cur = top:Current()
    if not (cur and TG.IsClassStep(cur)) or top.pinned then TG.away = nil return false end
    local st = ns.Brain and ns.Brain.state or {}
    if st.dead or st.ghost or st.taxi then TG.away = nil return false end
    if TG.keep and TG.keep[cur.id] then return false end
    local npc, tm, tx, ty = StepTrainer(cur)
    if not (tm and tx and ty) then return false end
    local d = ns.Geo.PlayerDistance(tm, tx, ty)
    if not d then return false end
    local a = TG.away
    if not (a and a.id == cur.id and a.key == top.key) then
        TG.away = { id = cur.id, key = top.key, min = d }
        return false
    end
    if d < a.min then a.min = d end
    -- our own "Train" stop also steps back once going there from where you stand now costs more than "close" (Q1)
    -- on the way to the step it was put in front of (you walked past it towards the step; walking towards the trainer
    -- never raises it)
    local far = d > a.min + TG.AWAY_YD
    if not far and cur.live and top ~= g then
        local m, x, y = ns.Geo.Player()
        local s = m and TG.Extra(m, x, y, { map = tm, x = tx, y = ty }, g:Current())
        far = s ~= nil and s > TG.NEAR_SECONDS
    end
    if not far then return false end
    if TG.StepDone(cur) ~= false then return false end
    -- step back: one line, Undo brings the step back (and keeps it)
    TG.away = nil
    local E = ns.Engine
    local id = cur.id
    local undo
    if cur.live and TrainDetour(g) then
        local detourId = TrainDetour(g).save.id
        g:PopDetour()
        g:Refresh()   -- quests taken or handed in while the "Train" stop showed: the route hadn't looked
        undo = { kind = "fn", label = ns.L.TRAIN_WAITS, fn = function()
            local sv = Save()
            sv.wave = nil
            local child = g:Top():PushDetour(TG.KIND, detourId, TG.DetourSteps(detourId) or {})
            TG.keep = TG.keep or {}
            TG.keep[TG.KIND .. ":" .. detourId .. ":1"] = true
            return child ~= nil
        end }
    else
        local snap = top:Snapshot()
        top.save.done = top.save.done or {}
        top.save.done[id] = true
        top:Advance()
        top:Store()
        undo = { guide = top, snap = snap, label = ns.L.TRAIN_WAITS, after = function()
            TG.keep = TG.keep or {}
            TG.keep[id] = true
            Save().wave = nil
        end }
    end
    TG.Wave(npc)
    if ns.Brain then ns.Brain.Note(top, id, top.save.current, "train:away") end
    if E and E.UndoLine then E.UndoLine(ns.L.TRAIN_WAITS, undo, { quiet = true }) end
    return true
end
TG.WalkAway = WalkAway

-- After each evaluation round (Engine.RefreshAll, through Brain.Train): walking away (every round), then whether a
-- trainer comes in first (events and new steps only, never just because you walked).
function TG.Decide(cause)
    if TG.busy then return false end
    local E = ns.Engine
    local g = E and E.Focused()
    if not g then return false end
    local top = g:Top()
    local cur = top:Current()
    local shownNow = cur and (top.key .. "|" .. tostring(cur.id)) or nil
    local newStep = shownNow ~= TG.shown
    -- a class train step left without training (Next, Skip, picking another step, Back: the round after the player's
    -- action runs before its StepAction): that trainer waits until the next level, like Undo (no nagging)
    if newStep and TG.shownNpc and not (TG.keep and TG.keep[TG.shownId or ""]) then
        local p = TG.Plan()
        if p and #p.afford > 0 then TG.Wave(TG.shownNpc) end
    end
    TG.shown = shownNow
    TG.shownNpc, TG.shownId = nil, nil
    if cur and TG.IsClassStep(cur) then TG.shownNpc, TG.shownId = StepTrainer(cur), cur.id end
    TG.busy = true
    local ok, changed = pcall(function()
        if WalkAway(g) then return true end
        if (cause == "tick" or cause == "Position") and not newStep then return false end
        if top ~= g or not cur or Blocked(g) then return false end
        if TG.IsClassStep(cur) then return false end
        if cur.type == "ride" and ns.Ride and ns.Ride.OnBoard and ns.Ride.OnBoard(cur) then return false end
        local p = TG.Plan()
        if not (p and #p.afford > 0) then return false end
        TG.stats.decides = TG.stats.decides + 1
        local t = TG.Near(cur)
        if not t then return false end
        local id = ("%d_%d_%.2f_%.2f"):format(t.id, t.map, t.x * 100, t.y * 100)
        local before = cur.id
        local child = g:PushDetour(TG.KIND, id, TG.DetourSteps(id))
        if not child then return false end
        TG.stats.trips = TG.stats.trips + 1
        child:Refresh()
        local now = child:CurrentId()
        if ns.Brain then ns.Brain.Note(child, before, now, "train") end
        local L = ns.L
        local why = L.TRAIN_WHY   -- (never more than NEAR_SECONDS away, so no number)
        E.UndoLine(why, { kind = "fn", label = why, fn = function()
            local d = TrainDetour(g)
            if d then
                g:PopDetour()
                g:Refresh()
            end
            TG.Wave(t.id)
            return true
        end }, { quiet = true })
        return true
    end)
    TG.busy = false
    if not ok then error(changed, 0) end
    if changed then   -- (Engine.RefreshAll tells the window: StepChanged)
        local t2 = g:Top()
        local c2 = t2:Current()
        TG.shown = c2 and (t2.key .. "|" .. tostring(c2.id)) or nil
        TG.shownNpc, TG.shownId = nil, nil
        if c2 and TG.IsClassStep(c2) then TG.shownNpc, TG.shownId = StepTrainer(c2), c2.id end
    end
    return changed
end

-- Next / Skip on a class train step (the player isn't training now): that trainer waits until the next level.
-- (StepAction: what, the guide's key, the step id; our own detour's step id names its trainer)
ns.Bus.On("StepAction", TG, function(_, what, key, id)
    if what ~= "Next" and what ~= "Skip" then return end
    local npc = tostring(id):match("^" .. TG.KIND .. ":(%d+)_")
    if npc then TG.Wave(tonumber(npc)) return end
    local E = ns.Engine
    local g = E and E.guides and E.guides[key]
    local i = g and g:IndexOf(id)
    local s = i and g:Step(i)
    if s and TG.IsClassStep(s) then TG.Wave((StepTrainer(s))) end
end, "engine")

-- ------------------------------------------------------------------ the trainer window (Q7) and the spell book
-- Your class trainer's window: a spell of ours it doesn't list at all is not for you (another race's, a changed list):
-- it drops out; one it lists as "unavailable" at another level waits for that level; one it lists as "unavailable" at
-- your level while its rank before is known needs something else first (a quest spell, e.g. a stance or form): it
-- waits until you learn a spell from outside the class list (or the next window says otherwise). Only when the
-- "available" and "unavailable" services show (the window's filters; "used" lists only what you know, not needed) and
-- it is a class trainer of your class. Read only (the filters are never set); saved: these three lists.
local KINDS = { available = true, unavailable = true, used = true }
local NEED_SHOWN = { "available", "unavailable" }
function TG.ReadWindow()
    local id = Co.UnitNpcId("npc")
    local p = Co.Player()
    if not (id and p.class and IsClassTrainer(id)) then return false end
    local mine = false
    for _, t in ipairs(ns.Trainers and ns.Trainers.List(p.class, p.faction) or {}) do
        if t.id == id then mine = true break end
    end
    if not mine then return false end
    local F = Co.fn
    if F.TradeskillTrainer then
        local ok, ts = pcall(F.TradeskillTrainer)
        if ok and ts == true then return false end
    end
    local filt = F.TrainerTypeFilter
    if not filt then return false end
    for _, k in ipairs(NEED_SHOWN) do
        local ok, on = pcall(filt, k)
        if not ok or (on ~= true and on ~= 1) then return false end
    end
    local list = TG.List(p.class)
    if not list then return false end
    local byTeach, byId = {}, {}
    for _, e in ipairs(list) do byTeach[e.teach], byId[e.id] = e, e end
    local n = Co.NumOf("TrainerNum")
    if not n or n <= 0 then return false end
    local seen, needs = {}, {}
    local lv = Level() or 0
    for i = 1, math.min(n, 300) do
        local ok, _, a, b, lvl = pcall(F.TrainerInfo or error, i)
        local kind = ok and ((KINDS[a] and a) or (KINDS[b] and b)) or nil
        local tip = kind and Co.TableOf("TrainerTip", i)
        local sp = tip and Co.Num(tip.id)
        local e = sp and (byId[sp] or byTeach[sp])
        if e then
            seen[e.id] = true
            local need = Co.Num(lvl)
            -- (the 1.60.1 order is name, type, texture, level; another order gives no plain level here)
            if kind == "unavailable" and need and need > 1 and need <= 60 and need ~= e.level then Save().lvl[e.id] = need end
            -- unavailable at a level you have, its rank before known: it needs something else first
            if kind == "unavailable" and need and need <= lv and Co.IsPlayerSpell(e.id) == false
                and (e.prev == 0 or Co.IsPlayerSpell(e.prev) == true) then
                needs[e.id] = true
            end
        end
    end
    -- only a list that read at least one of our spells says what isn't there
    if not next(seen) then return false end
    local sv = Save()
    for _, e in ipairs(list) do
        if not seen[e.id] and e.level <= lv and Co.IsPlayerSpell(e.id) == false then sv.off[e.id] = true end
    end
    sv.need = needs
    TG.Changed()
    return true
end

-- A spell learned from outside your class list (a class quest's stance, form, totem...): what waited for "something
-- else first" is looked at again (the trainer's next window says what is still missing).
local function LearnedOther(_, spell)
    local sv = Save()
    if not (sv.need and next(sv.need)) then return end
    local list = TG.List(Class())
    for _, e in ipairs(list or {}) do
        if e.id == spell or e.teach == spell then return end
    end
    sv.need = {}
    TG.Changed()
end
TG.LearnedOther = LearnedOther

-- PLAYER_MONEY is listened to only while a spell waits that the money doesn't pay for (the only time a money gain
-- can bring "Train" in); the data recorder's rule (tos T5: its own PLAYER_MONEY only inside a loot window) stays
-- true for every player whose spells are paid for or unknown. Quest rewards also come through the hand-in round.
local Money
local function MoneyWatch()
    local p = TG.Plan()
    local want = p ~= nil and #p.short > 0
    if want ~= (TG.moneyOn == true) then
        TG.moneyOn = want
        if want then ns.Events.On("PLAYER_MONEY", TG, Money, "engine") else ns.Events.Off("PLAYER_MONEY", TG) end
    end
end
TG.MoneyWatch = MoneyWatch
local function Fire()
    TG.Changed()
    ns.Events.Debounce("training", 0.2, function()
        ns.Bus.Fire("TrainChanged")
        MoneyWatch()
    end, "engine")
end
-- Money gained (looting, a quest reward; the user, 2026-12-12, Q-C: "Yes"): when it now pays for a spell it didn't
-- before, that is a cause like a level-up (the same combat / dead / flight rules in Decide). Money lost: the shown
-- step's text follows (TrainChanged). TG.affordSeen = the spells the money paid for at the last look.
local function AffordGrew()
    local p = TG.Plan()
    local seen = TG.affordSeen or {}
    local now, grew = {}, false
    for _, e in ipairs(p and p.afford or {}) do
        now[e.id] = true
        if not seen[e.id] then grew = true end
    end
    TG.affordSeen = now
    return grew
end
TG.AffordGrew = AffordGrew
Money = function()
    ns.Events.Debounce("training.money", 0.2, function()
        ns.Bus.Fire("TrainChanged")
        local E = ns.Engine
        if AffordGrew() and E and E.RefreshAll and not (E.listening and E.listening.TrainChanged) then
            E.RefreshAll("Money")
        end
        MoneyWatch()
    end, "engine")
end
ns.Events.On("SPELLS_CHANGED", TG, Fire, "engine")
-- (1.60.1: LEARNED_SPELL_IN_SKILL_LINE, spellID first; the old LEARNED_SPELL_IN_TAB no longer exists there,
-- SpellBookDocumentation.lua and Blizzard_Deprecated\11_0_0_SpellBookAPITransitionGuide.lua)
ns.Events.On("LEARNED_SPELL_IN_SKILL_LINE", TG, function(ev, spell)
    LearnedOther(ev, spell)
    Fire()
end, "engine")
ns.Events.On("TRAINER_SHOW", TG, function() ns.Errors.Call("engine", TG.ReadWindow) end, "engine")
ns.Events.On("TRAINER_CLOSED", TG, Fire, "engine")
ns.Bus.On("LevelChanged", TG, function() TG.Changed() ns.Errors.Call("engine", MoneyWatch) end, "engine", 10)
ns.Bus.On("Ready", TG, function() ns.Errors.Call("engine", MoneyWatch) end, "engine", 70)
-- a level-up in combat / as a ghost: the decision waits for the fight's end / the revive and still comes (the engine
-- listens to these only while a step needs them; here only while something your money pays for is waiting)
local function Later(ev)
    local E = ns.Engine
    if not (E and E.listening) or E.listening[ev] then return end
    local p = TG.Plan()
    if p and #p.afford > 0 then E.RefreshAll(ev) end
end
ns.Bus.On("CombatEnded", TG, Later, "engine", 70)
ns.Bus.On("DeadChanged", TG, Later, "engine", 70)

-- The detour comes back after a /reload (Engine.RestoreDetours); done by then -> it closes by itself.
if ns.Engine and ns.Engine.RegisterDetour then ns.Engine.RegisterDetour(TG.KIND, TG.DetourSteps) end

-- self-test: the class spell data is there for your class, and a shown class train step names something to learn
ns.SelfChecks[#ns.SelfChecks + 1] = { label = "training", fn = function(h)
    h.Count()
    local p = Co.Player()
    if not TG.List(p.class) then h.Info("training: no class spell data for " .. tostring(p.class)) return end
    local plan = TG.Plan()
    if not plan then h.Info("training: the spell book isn't readable yet") return end
    h.Info(("training: %d waiting, %d your money pays for"):format(#plan.afford + #plan.short, #plan.afford))
    local cur = ns.Engine and ns.Engine.Current and ns.Engine.Current()
    if cur and TG.IsClassStep(cur) and #plan.afford == 0 and not cur.live then
        local g = ns.Engine.Focused()
        if g and not g:Top().pinned then h.Problem("training: a class train step shows with nothing to learn") end
    end
end }
