-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- v0.3 game data recording, rev 8 (the 42 data gaps and their tos check): quests, loot, vendors,
-- trainers, recipes, talents and the rest of the 42 data gaps that aren't movement (Data\GatherWorld.lua has those).
-- Loads after GatherWorld.lua; also ships unchanged in the All-in-One Guide Data Helper. Same hard rules as
-- Data\Gather.lua. Everything here is READ ONLY: it never buys, trains, crafts, picks a gossip line, accepts, learns a
-- talent, takes the resurrection sickness or releases for the player (the tests trap all of those).
-- Kinds: ofl (Q1 offer lists), qtag (Q2), qobj (Q3), qpoi (Q4), qgone (Q6), qwait (Q7), ldrop (L1), bkill (L2),
-- yield (L3), open (L4), learn (L5), vlist (V1), svc (V2), tsp (V3), rcp (V4), ttree + tpick (C1, C2 trees), cur (C2
-- currency gains), rsick (C3), rcap (C5), ptame (C6), icap (C7), bg (C11).
local _, ns = ...
local G = ns.Gather
if not G or not G.Handle then return end
local Co = ns.Compat
local Bump, Handle = G.Bump, G.Handle
local F = { OFFER = 30, ACTS = 12, QWAIT = 600, QWAIT_KEEP = 25, USED = 10, LEARN = 45, TAME = 60, TAME_SPELL = 1515,
    SICK = 15007, SICK_AGE = 120, LEGACY = { 1187, 1188, 1189 }, NODES = 200, TREE_LEN = 1400, VLIST = 80, VLEN = 1500,
    KEEP = 3000, SERVICE = { [8] = true, [10] = true, [11] = true, [13] = true, [14] = true, [15] = true, [17] = true,
        [18] = true, [19] = true, [21] = true, [22] = true, [23] = true, [24] = true } }
G.Facts = F
for k, n in pairs({ ofl = 40, qtag = 60, qobj = 60, qpoi = 60, qgone = 20, qwait = 30, ldrop = 60, bkill = 20, yield = 40,
    open = 20, learn = 20, vlist = 30, svc = 40, tsp = 20, rcp = 40, ttree = 12, tpick = 40, cur = 20, rsick = 5, rcap = 20,
    ptame = 10, icap = 5, bg = 10 }) do G.KCAP[k] = n end

local S = {}
F.S = function() return S end
local function Now() return Co.Now() end
local Seen = G.World and G.World.Seen or function(set, key)
    if set[key] then return true end
    set[key] = true
    return false
end
local function Sorted(set)
    local t = {}
    for id in pairs(set or {}) do if type(id) == "number" then t[#t + 1] = id end end
    table.sort(t)
    return t
end
local function Spec() local v = Co.Spec() return v and v > 0 and v or nil end
local function Wide(part)
    local w = G.db and G.db.wide
    if type(w) ~= "table" then return {} end
    if type(w[part]) ~= "table" then w[part] = {} end
    return w[part]
end
-- a saved "already sent" mark (vendor lists, trainer lists, recipes, talent trees): sig changes = record again
local function Changed(part, key, sig)
    local w = Wide(part)
    if w[key] == sig then return false end
    if w[key] == nil then
        w.n = (w.n or 0) + 1
        if w.n > F.KEEP then return false end      -- full: only changes of what's kept are recorded
    end
    w[key] = sig
    return true
end

-- ------------------------------------------------------------------ quests: offer lists, tags, objectives, POIs
local function Acts(since)
    local out = {}
    for _, a in ipairs(S.acts) do if a.t >= since and #out < 5 then out[#out + 1] = a.q end end
    return #out > 0 and table.concat(out, ",") or nil
end
G.On_("talk", function(event)
    if event ~= "GOSSIP_SHOW" and event ~= "QUEST_GREETING" then return end
    local id, kind = Co.UnitNpcId("npc")
    if not (id and kind == "npc") then return end
    local avail, active = Co.NpcQuestLists(event == "GOSSIP_SHOW" and "gossip" or "greeting")
    if not avail then return end
    local av, ac = Sorted(avail), Sorted(active)
    while #av > 40 do table.remove(av) end            -- (a field stays far under G.FIELD_MAX)
    while #ac > 40 do table.remove(ac) end
    local avs, acs = table.concat(av, ","), table.concat(ac, ",")
    local pl = G.Level()
    -- Q1: what this NPC offers / takes back at your level (also without the guide)
    local sig = id .. ":" .. avs .. "|" .. acs
    if not Seen(S.ofl, sig) and (#av > 0 or #ac > 0) then
        local r = G.Add("ofl:" .. ns.Format.Adler32(sig), { k = "ofl", npc = id, pl = pl, av = avs ~= "" and avs or nil,
            ac = acs ~= "" and acs or nil, m = Co.PlayerMap() })
        if r and pl and (not r.pl or pl < r.pl) then r.pl = pl end
    end
    -- Q6: a quest this NPC offered earlier this session and no longer does, though you never took it (breadcrumbs,
    -- either-or quests): with the quests you took or handed in since
    local prev = S.offers[id]
    if prev then
        for q in pairs(prev.av) do
            if not avail[q] and not active[q] and not S.took[q] and not Co.OnQuest(q) and not Co.QuestFlagged(q) then
                G.Add("qgone:" .. id .. ":" .. q, { k = "qgone", npc = id, q = q, pl = pl, aq = Acts(prev.t) })
            end
        end
    elseif S.offersN < F.OFFER * 4 then
        S.offersN = S.offersN + 1
    else
        return
    end
    S.offers[id] = { av = avail, t = Now() }
end)

local function Act(q)
    local a = S.acts
    a[#a + 1] = { q = q, t = Now() }
    if #a > F.ACTS then table.remove(a, 1) end
end

G.On_("accept", function(q)
    S.took[q] = true
    Act(q)
    -- Q2: tags (group size, elite, dungeon / raid / PvP tag id, repeatable, daily / weekly)
    if not Seen(S.qtag, q) then
        local info = Co.TableOf("QuestTagInfo", q)
        local tg = info and Co.Num(info.tagID)
        local el = info and Co.IsTrue(info.isElite) and 1 or nil
        local gz, rp = Co.NumOf("QuestGroupSize", q), Co.FlagOf("QuestRepeatable", q)
        local fq
        local idx = Co.NumOf("QuestLogIndex", q)
        local li = idx and Co.TableOf("QuestInfo", idx)
        if li then fq = Co.Num(li.frequency) end
        G.Add("qtag:" .. q, { k = "qtag", q = q, tg = tg, el = el, gz = gz and gz > 0 and gz or nil,
            rp = rp == true and 1 or (rp == false and 0 or nil), fq = fq })
    end
    -- Q3: objective types and counts (numbers only; the text is never read)
    if not Seen(S.qobj, q) then
        local objs = Co.Objectives(q)
        local parts = {}
        for i, o in ipairs(objs or {}) do
            if i > 8 then break end
            local ty = type(o) == "table" and o.type
            local need = type(o) == "table" and Co.Num(o.numRequired)
            if type(ty) == "string" and not Co.IsSecret(ty) and ty:match("^%a+$") then parts[#parts + 1] = ty:sub(1, 12) .. ":" .. (need or 0) end
        end
        if #parts > 0 then G.Add("qobj:" .. q, { k = "qobj", q = q, ot = table.concat(parts, ",") }) end
    end
    -- Q7: accept -> first progress (escorts, timed starts)
    local n = 0
    for _ in pairs(S.qwait) do n = n + 1 end
    if n < F.QWAIT_KEEP then S.qwait[q] = Now() end
end)
G.On_("turnin", function(q) Act(q) S.qwait[q] = nil end)

local function QuestWait()
    if not G.on then return end
    local t = Now()
    for q, at in pairs(S.qwait) do
        if t - at > F.QWAIT then
            S.qwait[q] = nil
        else
            for _, o in ipairs(Co.Objectives(q) or {}) do
                if type(o) == "table" and (Co.Num(o.numFulfilled) or 0) > 0 then
                    S.qwait[q] = nil
                    local r = G.Add("qwait:" .. q, { k = "qwait", q = q, sec = 0 })
                    Bump(r, "sec", math.floor((t - at) / 5 + 0.5) * 5)
                    break
                end
            end
        end
    end
end
Handle("QUEST_LOG_UPDATE", function()
    if next(S.qwait) then ns.Events.Debounce("gather.qwait", 1, function() ns.Errors.Call("gather", QuestWait) end, "gather") end
end)

-- Q4: the quest map spots of the quests in your log on this map (whole %)
local function QuestPois()
    if not G.on then return end
    local m = Co.PlayerMap()
    local list = m and Co.TableOf("QuestsOnMap", m)
    for i, info in ipairs(list or {}) do
        if i > 30 then break end
        local q = type(info) == "table" and Co.Num(info.questID)
        local x, y = q and Co.Num(info.x), q and Co.Num(info.y)
        if q and x and y and x > 0 and y > 0 then
            local xw, yw = math.floor(x * 100), math.floor(y * 100)
            if not Seen(S.qpoi, q .. ":" .. m .. ":" .. xw .. ":" .. yw) then
                local r = G.Add(table.concat({ "qpoi", q, m, xw, yw }, ":"), { k = "qpoi", q = q, m = m })
                if r then r.x, r.y = xw, yw end
            end
        end
    end
end
Handle("QUEST_POI_UPDATE", function() ns.Events.Debounce("gather.qpoi", 2, function() ns.Errors.Call("gather", QuestPois) end, "gather") end)

-- ------------------------------------------------------------------ loot: drops, yields, opened items (L1, L3, L4)
local function Keep(e)
    if not e.item or e.quest or e.starts or e.coin then return false end
    local class, sub = Co.ItemClass(e.item)
    if class == 9 then return false end                       -- recipes: kind rdrop already
    if class == 15 and (sub == 2 or sub == 5) then return true end   -- companions, mounts
    return (e.quality or 0) >= 2
end
-- packed item list: letter q = quantity, n = times it came out
local function Items(kind, base, f, slots)
    local r
    for _, e in ipairs(slots) do
        if e.item and not e.coin then
            r = G.Pack(kind, base, f, "its", e.item, "q", e.qty or 1, 60) or r
            G.Pack(kind, base, f, "its", e.item, "n", 1, 60)
        end
    end
    return r
end

G.On_("loot", function(slots, _, _, m, x, y)
    -- L1: green and better, mounts and pets, per NPC / object (the loot counter is kind coin / gather)
    for _, e in ipairs(slots) do
        if Keep(e) then
            for _, s in ipairs(e.sources) do
                local f = s[2] == "object" and { k = "ldrop", obj = s[1] } or { k = "ldrop", npc = s[1] }
                G.Pack("ldrop", (s[2] == "object" and "o" or "n") .. s[1], f, "its", e.item, "n", 1, 60)
            end
        end
    end
    -- L3: a gathering node / skinned NPC (G.pendGather) or a fishing spot
    local pg = G.pendGather
    if pg and pg.node and not pg.used and Now() - (pg.t or 0) <= 3 then
        pg.used = true
        local f = { k = "yield", sk = pg.sk, m = m }
        if pg.node:sub(1, 1) == "o" then f.obj = tonumber(pg.node:sub(2)) else f.npc = tonumber(pg.node:sub(2)) end
        local r = Items("yield", pg.node .. ":" .. (m or ""), f, slots)
        Bump(r, "loot")
    elseif Co.FlagOf("FishingLoot") == true and m and x then
        local c = G.Cell(x, y, G.CELL)
        local r = Items("yield", "fish:" .. m .. ":" .. c, { k = "yield", sk = 356, m = m, c = c }, slots)
        Bump(r, "loot")
    end
end)

-- which bag item the player opened / used (hooked, never called): lockboxes, clams, recipes, mount items
local function OnUse(bag, slot)
    if not G.on then return end
    local id = Co.BagItemID(bag, slot)
    if id then S.used = { it = id, t = Now() } end
end
function F.HookUse()
    if F.useHooked or not Co.fn.UseContainerItem or type(rawget(_G, "hooksecurefunc")) ~= "function" then return end
    local C = rawget(_G, "C_Container")
    if type(C) ~= "table" then return end
    F.useHooked = true
    hooksecurefunc(C, "UseContainerItem", function(bag, slot) ns.Errors.Call("gather", OnUse, bag, slot) end)
end
local function Used(age)
    local u = S.used
    if u and Now() - u.t <= (age or F.USED) then return u.it end
    return nil
end

-- L4: what came out of a lockbox / bag / disenchant (from = the opened item, sp = a spell just before)
G.On_("lootItem", function(slots)
    local from = Used(5)
    local sp = S.spell and Now() - S.spell.t <= 5 and S.spell.id or nil
    if not (from or sp) then return end
    local r = Items("open", (from or 0) .. ":" .. (sp or 0), { k = "open", from = from, sp = sp }, slots)
    Bump(r, "loot")
end)
G.On_("spell", function(spell)
    S.spell = { id = spell, t = Now() }
    if spell == F.TAME_SPELL then
        local id, kind = Co.UnitNpcId("target")
        if id and kind == "npc" then S.tame = { npc = id, t = Now() } end
    end
end)

-- L5: where a mount / toy / pet / recipe was learned from (the item used, else the trainer / vendor talked to)
local function Learned(ty, lid)
    lid = Co.Num(lid)
    if not (G.on and lid and lid > 0) then return end
    local tk = G.talk
    local npc = tk and tk.kind == "npc" and tk.id and Now() - tk.t <= F.LEARN and tk.id or nil
    local from = Used(F.LEARN)
    G.Add("learn:" .. ty .. ":" .. lid, { k = "learn", ty = ty, lid = lid, from = from, npc = not from and npc or nil,
        pl = G.Level(), m = Co.PlayerMap() })
end
Handle("NEW_MOUNT_ADDED", function(_, id) Learned("m", id) end)
Handle("NEW_TOY_ADDED", function(_, id) Learned("t", id) end)
Handle("NEW_RECIPE_LEARNED", function(_, id) Learned("r", id) end)
Handle("NEW_PET_ADDED", function(_, guid)
    if type(guid) ~= "string" or Co.IsSecret(guid) then return end
    Learned("p", Co.NumOf("PetByPetID", guid))        -- the species id only (never the pet's own name)
end)

-- L2: a boss of your own run: encounter, the NPC (your dead target), the spot, its place in the run, minutes
G.On_("boss", function(enc, ins, order, min)
    local id, kind = Co.UnitNpcId("target")
    local npc = id and kind == "npc" and Co.UnitDead("target") and id or nil
    local m, x, y = G.Where()
    local r = G.Add("bkill:" .. (ins or 0) .. ":" .. enc, { k = "bkill", ins = ins, en = enc, npc = npc, od = order, min = min,
        m = m }, x and { x, y } or nil)
    if r and npc and not r.npc then r.npc = npc end
end)

-- ------------------------------------------------------------------ vendors, services, trainers, recipes (V1-V4)
local function CostParts(i)
    local n = Co.NumOf("MerchantCostInfo", i)
    local f = Co.fn.MerchantCostItem
    if not (n and n > 0 and f) then return nil end
    local out = {}
    for j = 1, math.min(n, 3) do
        local ok, _, value, link = pcall(f, i, j)
        value = ok and Co.Num(value)
        if value and type(link) == "string" and not Co.IsSecret(link) then
            local item, cur = link:match("item:(%d+)"), link:match("currency:(%d+)")
            if item then out[#out + 1] = "i" .. item .. "x" .. value
            elseif cur then out[#out + 1] = "c" .. cur .. "x" .. value end
        end
    end
    return #out > 0 and table.concat(out, "+") or nil
end
-- V1: the whole list (all item classes): "id:price[:flags][:costs]", flags l = limited, x = you can't use it,
-- s<n> = stack size; costs i<item>x<n> / c<currency>x<n> joined with "+"; sorted by id
function F.Vendor()
    local id, kind = Co.UnitNpcId("npc")
    if not (G.on and id and kind == "npc") then return end
    local m, x, y = G.Where()
    if Co.FlagOf("CanRepair") == true and not Seen(S.svc, "rp:" .. id) then
        G.Add("svc:rp:" .. id .. ":" .. (m or ""), { k = "svc", ty = "rp", npc = id, m = m }, x and { x, y } or nil)
    end
    local n = Co.NumOf("MerchantNum")
    local info = Co.fn.MerchantInfo
    if not n or n <= 0 then return end
    local list = {}
    for i = 1, math.min(n, F.VLIST) do
        local item = Co.NumOf("MerchantItemID", i)
        if item and item > 0 then
            local price, stack, avail, usable
            if info then
                local ok, _, _, p, st, a, _, u = pcall(info, i)
                if ok then price, stack, avail, usable = Co.Num(p), Co.Num(st), Co.Num(a), u end
            end
            local flags = (avail and avail >= 0 and "l" or "") .. ((usable == false and not Co.IsSecret(usable)) and "x" or "")
                .. (stack and stack > 1 and ("s" .. stack) or "")
            local cost = CostParts(i)
            list[#list + 1] = { item, item .. ":" .. (price or 0) .. ((flags ~= "" or cost) and (":" .. flags) or "")
                .. (cost and (":" .. cost) or "") }
        end
    end
    table.sort(list, function(a, b) return a[1] < b[1] end)
    local parts, len = {}, 0
    for _, e in ipairs(list) do
        if len + #e[2] + 1 > F.VLEN then break end
        parts[#parts + 1] = e[2]
        len = len + #e[2] + 1
    end
    if #parts == 0 then return end
    local text = table.concat(parts, ",")
    if Changed("v", id, ns.Format.Adler32(text)) then
        G.Add("vlist:" .. id, { k = "vlist", npc = id, m = m, its = text })
    end
end
Handle("MERCHANT_SHOW", function() F.Vendor() end)

-- V2: service NPCs and objects (bank, mailbox, auction house, stable, spirit healer, battlemaster ...): the NPC / object
-- and the spot only; never mail, bank or auction contents
Handle("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(_, ty)
    ty = Co.Num(ty)
    if not (ty and F.SERVICE[ty]) then return end
    local id, kind = Co.UnitNpcId("npc")
    local m, x, y = G.Where()
    if not (m or id) then return end
    local who = id and ((kind == "object" and "o" or "n") .. id) or ("@" .. (x and G.Cell(x, y, G.CELL) or ""))
    if Seen(S.svc, ty .. ":" .. who .. ":" .. (m or "")) then return end
    G.Add("svc:" .. ty .. ":" .. who .. ":" .. (m or ""), { k = "svc", ty = tostring(ty), npc = kind == "npc" and id or nil,
        obj = kind == "object" and id or nil, m = m }, x and { x, y } or nil)
end)

-- V3: the trainer's spell ids (from the service tooltip data) with level, skill rank and cost; sorted by spell
function F.Trainer()
    local id, kind = Co.UnitNpcId("npc")
    if not (G.on and id and kind == "npc") then return end
    local n = Co.NumOf("TrainerNum")
    if not n or n <= 0 then return end
    local list = {}
    for i = 1, math.min(n, 80) do
        local ok, _, what, _, lvl = pcall(Co.fn.TrainerInfo or error, i)
        if ok and not Co.IsSecret(what) and what ~= "header" then
            local tip = Co.TableOf("TrainerTip", i)
            local sp = tip and Co.Num(tip.id)
            if sp and sp > 0 then
                local rank = Co.fn.TrainerSkill and select(3, pcall(Co.fn.TrainerSkill, i)) or nil
                local cost = Co.NumOf("TrainerCost", i)
                list[#list + 1] = { sp, ("%d:%d:%d:%d"):format(sp, Co.Num(lvl) or 0, Co.Num(rank) or 0, cost or 0) }
            end
        end
    end
    if #list == 0 then return end
    table.sort(list, function(a, b) return a[1] < b[1] end)
    local parts, len = {}, 0
    for _, e in ipairs(list) do
        if len + #e[2] + 1 > F.VLEN then break end
        parts[#parts + 1] = e[2]
        len = len + #e[2] + 1
    end
    local text = table.concat(parts, ",")
    if Changed("t", id, ns.Format.Adler32(text)) then G.Add("tsp:" .. id, { k = "tsp", npc = id, sps = text }) end
end
Handle("TRAINER_SHOW", function() F.Trainer() end)

-- V4: recipe reagents and product (read only; never a craft), once per recipe
function F.Recipes()
    if not G.on then return end
    local ids = Co.TableOf("RecipeIDs")
    local done = 0
    for _, sp in ipairs(ids or {}) do
        if done >= 40 then break end
        sp = Co.Num(sp)
        if sp and sp > 0 and not Wide("r")[sp] then
            local s = Co.TableOf("RecipeSchematic", sp, false)
            local out = s and Co.Num(s.outputItemID)
            local rg = {}
            for i, slot in ipairs(s and type(s.reagentSlotSchematics) == "table" and s.reagentSlotSchematics or {}) do
                if i > 8 then break end
                local need = type(slot) == "table" and Co.Num(slot.quantityRequired)
                local first = need and type(slot.reagents) == "table" and slot.reagents[1]
                local item = type(first) == "table" and Co.Num(first.itemID)
                if item then rg[#rg + 1] = item .. ":" .. need end
            end
            if s and (out or #rg > 0) and Changed("r", sp, 1) then
                done = done + 1
                G.Add("rcp:" .. sp, { k = "rcp", sp = sp, it = out, iq = Co.Num(s.quantityMin),
                    rg = #rg > 0 and table.concat(rg, ",") or nil })
            end
        end
    end
end
Handle("TRADE_SKILL_SHOW", function() Co.After(1, function() ns.Errors.Call("gather", F.Recipes) end) end)

-- ------------------------------------------------------------------ talents (C1, C2 Legacy trees): read only
local function TreeConfigs()
    local out = {}
    local cfg = Co.NumOf("ActiveConfig")
    local info = cfg and Co.TableOf("TraitConfigInfo", cfg)
    for _, t in ipairs(info and type(info.treeIDs) == "table" and info.treeIDs or {}) do
        t = Co.Num(t)
        if t then out[#out + 1] = { t, cfg } end
    end
    for _, t in ipairs(F.LEGACY) do
        local c = Co.NumOf("TraitConfigByTree", t)
        if c and c > 0 then out[#out + 1] = { t, c } end
    end
    return out
end
local function NodeSpell(cfg, entry)
    local e = Co.TableOf("TraitEntryInfo", cfg, entry)
    local def = e and Co.Num(e.definitionID)
    local d = def and Co.TableOf("TraitDefInfo", def)
    return d and Co.Num(d.spellID) or 0
end
-- tree shape: "node:maxRanks:spell:x:y:edgeTo.edgeTo:condition.condition" (positions / 100), deduped across pages
function F.Talents()
    if not G.on then return end
    if Co.InCombat() then S.talentWait = true return end
    S.ranks = {}
    for _, tc in ipairs(TreeConfigs()) do
        local tree, cfg = tc[1], tc[2]
        local nodes = Co.TableOf("TraitTreeNodes", tree)
        local list, ranks = {}, {}
        for i, node in ipairs(nodes or {}) do
            if i > F.NODES then break end
            node = Co.Num(node)
            local ni = node and Co.TableOf("TraitNodeInfo", cfg, node)
            if ni then
                local edges, conds = {}, {}
                for _, e in ipairs(type(ni.visibleEdges) == "table" and ni.visibleEdges or {}) do
                    local to = type(e) == "table" and Co.Num(e.targetNode)
                    if to and #edges < 4 then edges[#edges + 1] = to end
                end
                for _, c in ipairs(type(ni.conditionIDs) == "table" and ni.conditionIDs or {}) do
                    c = Co.Num(c)
                    if c and #conds < 3 then conds[#conds + 1] = c end
                end
                local entries = type(ni.entryIDs) == "table" and ni.entryIDs or {}
                local entry = Co.Num(entries[1])
                list[#list + 1] = { node, ("%d:%d:%d:%d:%d:%s:%s"):format(node, Co.Num(ni.maxRanks) or 0,
                    entry and NodeSpell(cfg, entry) or 0, math.floor((Co.Num(ni.posX) or 0) / 100),
                    math.floor((Co.Num(ni.posY) or 0) / 100), table.concat(edges, "."), table.concat(conds, ".")) }
                ranks[node] = Co.Num(ni.ranksPurchased)
            end
        end
        S.ranks[tree] = { cfg = cfg, r = ranks }
        table.sort(list, function(a, b) return a[1] < b[1] end)
        local all = {}
        for _, e in ipairs(list) do all[#all + 1] = e[2] end
        if #all > 0 and Changed("tt", tree, ns.Format.Adler32(table.concat(all, ","))) then
            local part, cur, len = 1, {}, 0
            for _, s in ipairs(all) do
                if len + #s + 1 > F.TREE_LEN then
                    G.Add("ttree:" .. tree .. ":" .. part, { k = "ttree", tr = tree, pt = part, tnd = table.concat(cur, ",") })
                    part, cur, len = part + 1, {}, 0
                end
                cur[#cur + 1] = s
                len = len + #s + 1
            end
            G.Add("ttree:" .. tree .. ":" .. part, { k = "ttree", tr = tree, pt = part, tnd = table.concat(cur, ",") })
        end
    end
end
-- your own picks: a node's purchased ranks went up (gains only), at your level
function F.Picks()
    if not (G.on and S.ranks) then return end
    local pl = G.Level()
    for tree, t in pairs(S.ranks) do
        for node, old in pairs(t.r) do
            local ni = Co.TableOf("TraitNodeInfo", t.cfg, node)
            local now = ni and Co.Num(ni.ranksPurchased)
            if now and old and now > old and pl then
                G.Add(table.concat({ "tpick", tree, node, now, pl }, ":"), { k = "tpick", tr = tree, nn = node, rk = now, pl = pl,
                    spc = Spec() })
            end
            if now then t.r[node] = now end
        end
    end
end
Handle("TRAIT_CONFIG_UPDATED", function()
    ns.Events.Debounce("gather.picks", 1, function() ns.Errors.Call("gather", F.Picks) end, "gather")
end)

-- C2: currency gains (Legacy currency 4225 and every other; never the total)
Handle("CURRENCY_DISPLAY_UPDATE", function(_, cy, _, change)
    cy, change = Co.Num(cy), Co.Num(change)
    local pl = G.Level()
    if not (cy and change and change > 0 and pl) then return end
    local r = G.Add("cur:" .. cy .. ":" .. pl, { k = "cur", cy = cy, pl = pl, gain = 0 })
    Bump(r, "gain", change)
end)

-- ------------------------------------------------------------------ death, rep cap, pets, instances, battlegrounds
-- C3: the spirit healer's resurrection (CONFIRM_XP_LOSS; never AcceptXPLoss): the sickness length (0 = none)
Handle("CONFIRM_XP_LOSS", function() S.xpLoss = Now() end)
local function Sickness()
    local pl = G.Level()
    local f = Co.fn.PlayerAura
    if not (G.on and pl and f) then return end
    local ok, aura = pcall(f, F.SICK)
    if not ok or Co.IsSecret(aura) then return end
    local dur = type(aura) == "table" and Co.Num(aura.duration)
    if type(aura) == "table" and not dur then return end      -- an aura with an unreadable length: skipped
    local sec = math.floor((dur or 0) / 60 + 0.5) * 60
    G.Add("rsick:" .. pl .. ":" .. sec, { k = "rsick", pl = pl, sec = sec })
end
local function Alive()
    if S.xpLoss and Now() - S.xpLoss <= F.SICK_AGE then
        S.xpLoss = nil
        Co.After(1, function() ns.Errors.Call("gather", Sickness) end)
    end
end
Handle("PLAYER_UNGHOST", Alive)
Handle("PLAYER_ALIVE", Alive)

-- C5: a creature whose kills gave reputation earlier this session gives none now (the cap; never your standing)
G.On_("repKill", function(npc, fa)
    S.repKill[npc] = S.repKill[npc] or {}
    S.repKill[npc][fa] = true
    S.repAt[npc] = Now()
end)
G.On_("combat", function(on)
    if on then S.fightAt = Now() return end
    local id, kind = Co.UnitNpcId("target")
    if not (id and kind == "npc" and S.repKill[id] and Co.UnitDead("target")) then return end
    if Co.FlagOf("TapDenied", "target") ~= false and Co.fn.TapDenied then return end   -- not your kill
    local start = S.fightAt or Now()
    Co.After(2, function()
        ns.Errors.Call("gather", function()
            local facs = S.repKill[id]
            if not (G.on and facs) or (S.repAt[id] or 0) >= start then return end
            S.repKill[id] = nil
            for fa in pairs(facs) do G.Add("rcap:" .. id .. ":" .. fa, { k = "rcap", npc = id, fa = fa, pl = G.Level() }) end
        end)
    end)
end)

-- C6: the beast you tamed and its pet bar abilities (spell ids, ranks included)
local function PetSpells()
    local t = S.tame
    local f = Co.fn.PetAction
    if not (G.on and t and f) then return end
    local set = {}
    for i = 1, 10 do
        local ok, sp = pcall(function() return select(7, f(i)) end)
        sp = ok and Co.Num(sp)
        if sp and sp > 0 then set[sp] = true end
    end
    local list = Sorted(set)
    if #list == 0 then return end
    S.tame = nil
    G.Add("ptame:" .. t.npc, { k = "ptame", npc = t.npc, sps = table.concat(list, ","), pl = G.Level() })
end
Handle("PET_BAR_UPDATE", function()
    local t = S.tame
    if t and Now() - t.t <= F.TAME then Co.After(1, function() ns.Errors.Call("gather", PetSpells) end)
    elseif t then S.tame = nil end
end)

-- C7: the instances-per-hour cap: your dungeon / raid entries in the last hour when the game refuses one (the error
-- type's name, never its text; never advice about resets)
Handle("PLAYER_ENTERING_WORLD", function()
    local kind = Co.InstanceType()
    if kind ~= "party" and kind ~= "raid" then return end
    local db = G.db
    if type(db.ient) ~= "table" then db.ient = {} end
    local t, keep = Now(), {}
    for _, v in ipairs(db.ient) do if type(v) == "number" and v <= t and t - v < 7200 then keep[#keep + 1] = v end end
    keep[#keep + 1] = t
    while #keep > 10 do table.remove(keep, 1) end
    db.ient = keep
end)
Handle("UI_ERROR_MESSAGE", function(_, et)
    et = Co.Num(et)
    local f = Co.fn.GameMessage
    if not (et and f) then return end
    local name = S.errName[et]
    if name == nil then
        local ok, v = pcall(f, et)
        name = ok and type(v) == "string" and not Co.IsSecret(v) and v or false
        S.errName[et] = name
    end
    if not (name and name:find("TOO_MANY_INSTANCE", 1, true)) then return end
    local t, n, oldest = Now(), 0, nil
    for _, v in ipairs(type(G.db.ient) == "table" and G.db.ient or {}) do
        if type(v) == "number" and t - v < 3600 then
            n = n + 1
            oldest = oldest and math.min(oldest, v) or v
        end
    end
    local pl = G.Level()
    if pl then G.Add("icap:" .. pl .. ":" .. n, { k = "icap", pl = pl, ni = n, min = oldest and math.floor((t - oldest) / 60 + 0.5) or nil }) end
end)

-- C11: a battleground's end: your own scoreboard row only (honor gained, win), its length, the bracket (your level)
Handle("PVP_MATCH_COMPLETE", function(_, winner, duration)
    local gf = Co.fn.UnitGUID
    local me = gf and gf("player")
    if Co.IsSecret(me) or type(me) ~= "string" then return end
    local row = Co.TableOf("PvPScore", me)            -- (the GUID is only passed in, never kept)
    local pl = G.Level()
    if not (row and pl) then return end
    local fac, w = Co.Num(row.faction), Co.Num(winner)
    local sec = Co.Num(duration)
    G.db.bgs = (tonumber(G.db.bgs) or 0) + 1
    G.Add("bg:" .. G.db.bgs, { k = "bg", ins = Co.InstanceId(), pl = pl, hon = Co.Num(row.honorGained),
        wn = fac and w and (fac == w and 1 or 0) or nil, min = sec and math.floor(sec / 60 + 0.5) or nil })
end)

-- ------------------------------------------------------------------ start, stop
G.On_("start", function()
    S = { ofl = {}, offers = {}, offersN = 0, took = {}, acts = {}, qtag = {}, qobj = {}, qwait = {}, qpoi = {}, svc = {},
        repKill = {}, repAt = {}, errName = {} }
    S.t0 = Now()
    F.HookUse()
end)
-- once a session, outside the login time and out of combat (the first stop after F.LATER s; no waiting timer): the
-- talent trees and the snapshot for your own picks
F.LATER = 60
Handle("PLAYER_STOPPED_MOVING", function()
    if S.talents or not S.t0 or Now() - S.t0 < F.LATER or Co.InCombat() then return end
    S.talents = true
    F.Talents()
end)
G.On_("combat", function(on)
    if not on and S.talentWait then
        S.talentWait = nil
        Co.After(2, function() if G.on then ns.Errors.Call("gather", F.Talents) end end)
    end
end)
G.On_("stop", function() S.used, S.tame, S.xpLoss = nil, nil, nil end)
