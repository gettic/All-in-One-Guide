-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Compares the merged game data (tools/recmerge.lua game data output, src = "gather") with the imported facts
-- (tools/import/import.lua output: quests / npcs / objects) and lists where WoW Forever seems to differ: a quest's
-- level, a quest offered below its minLevel, a giver / turn-in NPC the facts don't name, a giver standing far from
-- every known spawn of that NPC. Nothing is changed or applied: a person (the data agent) reads the list.
-- Both files are read as data only (tools/import/luadata.lua, no code runs).
-- Run (from the repository folder):
--   luajit tools/gatherdiff.lua --gather <merged.lua> --facts <facts.lua> [--far 3] [--out <diff.txt>]
--     [--reactions <file>]   (kind react base facts; private: only a path inside the git-ignored notes folder is accepted;
--     --out too: the list holds collected data such as floors and falls)
-- As a library: local GD = assert(loadfile("tools/gatherdiff.lua"))("--lib", "<tools folder>")
local args = { ... }
local here = (args[1] == "--lib" and args[2]) or (arg and arg[0] and arg[0]:match("^(.*)[/\\][^/\\]+$")) or "tools"
local GD = { FAR = 3 }
local LD = assert(loadfile(here .. "/import/luadata.lua"))()

local function Near(spawns, m, x, y, far)
    if not (m and x and y) then return true end
    local any = false
    for _, p in ipairs(spawns or {}) do
        if p[1] == m then
            any = true
            if math.abs(p[2] - x) <= far and math.abs(p[3] - y) <= far then return true end
        end
    end
    return not any      -- no spawn on that map in the facts: nothing to compare
end

local function Has(list, id)
    for _, v in ipairs(list or {}) do if v == id then return true end end
    return false
end

-- gather = list of merged facts; facts = { quests, npcs, objects }; opts = { far = 3 }. Returns lines (sorted).
function GD.Diff(gather, facts, opts)
    opts = opts or {}
    local far = opts.far or GD.FAR
    local quests, npcs, objects = facts.quests or {}, facts.npcs or {}, facts.objects or {}
    local out = {}
    local function Say(fmt, ...) out[#out + 1] = fmt:format(...) end
    for _, r in ipairs(gather) do
        local q = r.q and quests[r.q]
        if r.k == "qxp" and q and r.ql and q.level and r.ql ~= q.level then
            Say("quest %d: level %d on Forever, %d in the facts (%d pages)", r.q, r.ql, q.level, r.batches or 0)
        elseif r.k == "offer" and q and r.pl and q.minLevel and r.pl < q.minLevel then
            Say("quest %d: offered at level %d, minLevel %d in the facts (%d pages)", r.q, r.pl, q.minLevel, r.batches or 0)
        elseif (r.k == "accept" or r.k == "turnin") and q then
            local side = q[r.k == "accept" and "start" or "finish"] or {}
            if r.npc and side.npc and not Has(side.npc, r.npc) then
                Say("quest %d: %s at NPC %d, the facts name %s", r.q, r.k, r.npc, table.concat(side.npc, ","))
            elseif r.obj and side.obj and not Has(side.obj, r.obj) then
                Say("quest %d: %s at object %d, the facts name %s", r.q, r.k, r.obj, table.concat(side.obj, ","))
            end
            local who = r.npc and npcs[r.npc] or (r.obj and objects[r.obj])
            if who and not Near(who.spawns, r.m, r.x, r.y, far) then
                Say("quest %d: %s spot %d %.2f,%.2f is far from every known spawn of %s %d", r.q, r.k, r.m, r.x, r.y,
                    r.npc and "NPC" or "object", r.npc or r.obj)
            end
        elseif (r.k == "merchant" or r.k == "trainer" or r.k == "inn" or r.k == "fm") and r.npc and npcs[r.npc]
            and not Near(npcs[r.npc].spawns, r.m, r.x, r.y, far) then
            Say("NPC %d (%s): seen at %d %.2f,%.2f, far from every known spawn", r.npc, r.k, r.m, r.x, r.y)
        else
            GD.Rev6(r, facts, Say, opts)
        end
    end
    for _, l in ipairs(GD.Floors(gather)) do out[#out + 1] = l end
    table.sort(out)
    return out
end

-- ------------------------------------------------------------------ floors and falls (recorder rev 9)
-- For the arrow keeper (recorder floor): per map cell, the floors real players were seen on (walk edge ends
-- "a_b:f0:f1", ind cells "c:f1" with their indoors / outdoors counts) where 2+ floors were seen, and every merged fall
-- (kind ledge: from cell, to cell, about dz yd). The keeper compares these with the walking map's layers there (is the
-- top layer walked; is there a fall where the map has no way down). PRIVATE: lines from collected data (the tool's
-- --out only takes a private path).
local function CellXY(c) return math.floor(c / 1000) / 2 + 0.25, (c % 1000) / 2 + 0.25 end
local function Unpack(s)
    local out = {}
    for part in tostring(s or ""):gmatch("[^,]+") do
        local entry, letters = part:match("^(.-)/(.*)$")
        if entry then
            local t = {}
            for l, n in letters:gmatch("(%a)(%d+)") do t[l] = (t[l] or 0) + tonumber(n) end
            out[entry] = t
        end
    end
    return out
end
function GD.Floors(gather)
    local cells, order, out = {}, {}, {}
    local function Cell(m, c)
        local key = m .. ":" .. c
        local e = cells[key]
        if not e then e = { m = m, c = c, fl = {} } cells[key] = e order[#order + 1] = key end
        return e
    end
    local function Add(m, c, f, n, i, o)
        local e = Cell(m, c).fl
        local x = e[f] or { n = 0, i = 0, o = 0 }
        e[f] = x
        x.n, x.i, x.o = x.n + (n or 0), x.i + (i or 0), x.o + (o or 0)
    end
    for _, r in ipairs(gather) do
        if r.k == "walk" and r.m and r.ed then
            for entry, l in pairs(Unpack(r.ed)) do
                local a, b, fa, fb = entry:match("^(%d+)_(%d+):f(%d+):?f?(%d*)$")
                if a then
                    local n = (l.f or 0) + (l.r or 0) + (l.s or 0) + (l.u or 0)
                    Add(r.m, tonumber(a), tonumber(fa), n)
                    Add(r.m, tonumber(b), tonumber(fb) or tonumber(fa), n)
                end
            end
        elseif r.k == "ind" and r.m and r.cs then
            for entry, l in pairs(Unpack(r.cs)) do
                local c, f = entry:match("^(%d+):f(%d+)$")
                if c then Add(r.m, tonumber(c), tonumber(f), 0, l.i, l.o) end
            end
        elseif r.k == "ledge" and r.m and r.pa and r.pb then
            local x, y = CellXY(r.pa)
            out[#out + 1] = ("fall at map %d cell %d (%.2f,%.2f) -> cell %d: about %s yd down, %d times"):format(r.m, r.pa,
                x, y, r.pb, tostring(r.dz or "?"), r.n or 0)
        end
    end
    for _, key in ipairs(order) do
        local e, fs = cells[key], {}
        for f in pairs(e.fl) do fs[#fs + 1] = f end
        if #fs >= 2 then
            table.sort(fs)
            local parts = {}
            for _, f in ipairs(fs) do
                local x = e.fl[f]
                parts[#parts + 1] = ("floor %d x%d (indoors %d / outdoors %d)"):format(f, x.n, x.i, x.o)
            end
            local x, y = CellXY(e.c)
            out[#out + 1] = ("floors at map %d cell %d (%.2f,%.2f): %s"):format(e.m, e.c, x, y, table.concat(parts, ", "))
        end
    end
    return out
end

-- rev 6 kinds: what each one reports (thresholds in opts or GD.MIN: enough samples before a line is worth reading)
GD.MIN = { n = 5, rate = 0.3 }
function GD.Rev6(r, facts, Say, opts)
    local min, rate = (opts and opts.minN) or GD.MIN.n, (opts and opts.rate) or GD.MIN.rate
    local quests, items = facts.quests or {}, facts.items or {}
    local n = r.n or 0
    local k = r.k
    if k == "miss" then
        Say("NPC %d offers %s (level %s) that the guide %s doesn't use", r.npc or 0, r.q and ("quest " .. r.q) or ("'" .. tostring(r.tt) .. "'"),
            tostring(r.ql or "?"), tostring(r.pk or "?"))
    elseif k == "pmiss" then
        Say("quest %d: the guide expects it at NPC %d, not offered there (level %s, %d pages): a missing prerequisite?",
            r.q, r.npc or 0, tostring(r.pl or "?"), r.batches or 0)
    elseif k == "qgv" then
        -- v0.3 C3: the quest giver check's verdict with the guessed cause (level / pre / who / closed / data)
        Say("quest %d: NPC %d didn't offer it (cause %s, level %s, %d times)", r.q, r.npc or 0, tostring(r.why or "?"),
            tostring(r.pl or "?"), n)
    elseif k == "qgok" then
        Say("quest %d: offered after all from level %s on", r.q, tostring(r.pl or "?"))
    elseif k == "lost" and n >= min then
        -- v0.3 C8: lost quests (st 1 back, 2 skip, 3 ask) and how often the player undid the guide's pick
        Say("quest %d: lost %d times (%s), guide picked %s, undone %d", r.q, n, tostring(r.why or "?"),
            ({ "back", "skip", "ask" })[r.st or 0] or "?", r.und or 0)
    elseif k == "chain" then
        local q = quests[r.q]
        Say("quest %d hand-in at NPC %d opens %s%s", r.q, r.npc or 0, tostring(r.nq), q and q.next and (" (facts: next " .. tostring(q.next) .. ")") or "")
    elseif k == "qstart" then
        local it = items[r.it]
        if not (it and it.startsQuest == r.q) then Say("item %d starts quest %d (dropped by %s %d)", r.it, r.q, r.npc and "NPC" or "object", r.npc or r.obj or 0) end
    elseif k == "ostk" and n >= min then
        Say("step %s %s: objective of quest %d without progress for 10+ min, %d times", tostring(r.pk), tostring(r.s), r.q, n)
    elseif k == "sact" and n >= min and ((r.skp or 0) + (r.nd or 0)) / n >= rate then
        Say("step %s %s: skipped %d / not doing %d of %d", tostring(r.pk), tostring(r.s), r.skp or 0, r.nd or 0, n)
    elseif k == "step" and n >= min and (r.st or 0) / n >= rate then
        Say("step %s %s: stuck %d of %d times (expected %ss)", tostring(r.pk), tostring(r.s), r.st or 0, n, tostring(r.e or "?"))
    elseif k == "death" and n >= min then
        Say("deaths: %d at map %d square %s (level %s, NPC %s)", n, r.m or 0, tostring(r.c), tostring(r.pl or "?"), tostring(r.npc or "?"))
    elseif (k == "abandon" or k == "qfail") and n >= min then
        Say("quest %d: %s %d times%s", r.q, k == "abandon" and "abandoned" or "failed", n, r.why and (" (" .. r.why .. ")") or "")
    elseif (k == "pull" or k == "tap") and n >= min then
        Say("NPC %d on map %d: %s %d times", r.npc or 0, r.m or 0, k == "pull" and "pulled while on another step" or "tagged by others", n)
    elseif k == "err" then
        -- which addon hit it (page header ad: h = the Data Helper, else the guide) and the newest version that did
        local who = (r.ad == "h" and "Data Helper " or "guide ") .. tostring(r.v or "?")
        Say("addon error in %s x%d: %s at %s (%s)", who, n, tostring(r.msg), tostring(r.at), tostring(r.stk or ""))
    elseif k == "react" then
        GD.React(r, facts, Say, opts)
    elseif k == "reach" and r.npc and r.pa then
        -- (2026-12-07, N1) where players really reach an NPC: a spot far from every known spawn is worth a look
        -- (cell = x index * 1000 + y index, index = map % * 2); the floor is for the arrow checks (arrow-keeper)
        local x, y = math.floor(r.pa / 1000) / 2 + 0.25, (r.pa % 1000) / 2 + 0.25
        local npc = (facts.npcs or {})[r.npc]
        local far = (opts and opts.far) or GD.FAR
        if npc and not Near(npc.spawns, r.m, x, y, far) then
            Say("NPC %d: reached at %d %.2f,%.2f (%s), far from every known spawn (%d times)", r.npc,
                r.m or 0, x, y, r.inb == 1 and "indoors" or (r.inb == 0 and "outdoors" or "indoors unknown"), n)
        end
    elseif k == "alost" and n >= min then
        -- (2026-12-07, N3) where the arrow got lost (w no way / r planned again and again / t players walked away)
        local why = ({ w = "no way found", r = "planned again and again", t = "players walked away from it" })[r.why]
        Say("arrow lost at map %d cell %s: %s, %d times", r.m or 0, tostring(r.pa), why or tostring(r.why), n)
    elseif k == "leg" and (r.sec or 0) > 0 then
        Say("stretch %s from %s: %d XP per hour over %d steps (levels %s-%s)", tostring(r.pk), tostring(r.s),
            r.xph or math.floor((r.xp or 0) / r.sec * 3600), r.ns or 0, tostring(r.lo), tostring(r.hi))
    end
end

-- ------------------------------------------------------------------ kind react: creature reactions (rev 7)
-- The /data report group "creature reactions that differ". The static side comes from opts.static[npc] = { A = b, H = b }
-- or facts.npcs[npc].react (the same shape; b = 1 hostile, 2 unfriendly, 3 neutral, 4 friendly), when the build has one.
GD.BUCKET = { "hostile", "unfriendly", "neutral", "friendly" }
function GD.React(r, facts, Say, opts)
    local name = GD.BUCKET[r.re or 0] or "?"
    local side = r.fac == "A" and "Alliance" or (r.fac == "H" and "Horde" or "?")
    local pvp = r.pv == 1 and " while PvP-flagged" or ""
    if r.rep == 1 then
        Say("NPC %d to %s%s: reaction follows reputation (most %s, %d%% agree, %d pages): no base fact", r.npc or 0, side, pvp,
            name, math.floor((r.agree or 0) * 100 + 0.5), r.batches or 0)
        return
    end
    if (r.af or 0) >= 3 then Say("NPC %d to %s: attacked first %d times (%d pages)", r.npc or 0, side, r.af, r.batches or 0) end
    if r.pv == 1 then return end
    local st = opts and opts.static and opts.static[r.npc]
    if not st then
        local npc = facts.npcs and facts.npcs[r.npc]
        st = npc and npc.react
    end
    local ours = type(st) == "table" and st[r.fac] or nil
    if ours == nil then
        if not (opts and opts.all) then return end
        Say("NPC %d to %s: %s (%d%% of %d pages), no static value", r.npc or 0, side, name, math.floor((r.agree or 0) * 100 + 0.5), r.batches or 0)
    elseif ours ~= r.re then
        Say("NPC %d to %s: %s on Forever, %s in our data (%d%% of %d pages)", r.npc or 0, side, name, GD.BUCKET[ours] or "?",
            math.floor((r.agree or 0) * 100 + 0.5), r.batches or 0)
    end
end

-- The PRIVATE reactions file the danger build may read (the user, 2026-12-04: "Keep it all private, so only we can use
-- it."): only base facts (no reputation-driven or PvP-flag ones), creature id -> { A = bucket, H = bucket, aggro side }.
-- It may only go into a private, git-ignored folder: a path inside a public folder (the addons, tools, packs-src,
-- art-src) or a bare file name in the project root is refused, so it can never land in packs-src or the addon.
GD.PUBLIC_DIRS = { "tools", "packs-src", "art-src" }
function GD.ReactionsOk(path)
    local p = tostring(path or ""):gsub("\\", "/"):gsub("^%./", ""):lower()
    if p == "" or not p:find("/") then return false end
    for seg in p:gmatch("[^/]+") do
        if seg:find("^allinoneguide") then return false end
        for _, d in ipairs(GD.PUBLIC_DIRS) do if seg == d then return false end end
    end
    return true
end
function GD.ReactionsText(gather)
    local t, ids = {}, {}
    for _, r in ipairs(gather) do
        if r.k == "react" and r.rep ~= 1 and r.pv ~= 1 and r.re and (r.fac == "A" or r.fac == "H") and r.npc then
            local e = t[r.npc]
            if not e then e = {} t[r.npc] = e ids[#ids + 1] = r.npc end
            e[r.fac] = r.re
            if (r.af or 0) >= 3 or r.ea == 1 then e["x" .. r.fac] = 1 end
        end
    end
    table.sort(ids)
    local lines = { "-- PRIVATE (never commit, ship or copy into packs-src): merged creature reactions from the recorder.",
        "-- [npc] = { A / H = 1 hostile, 2 unfriendly, 3 neutral, 4 friendly; xA / xH = 1 can attack or attacked first }",
        "return {" }
    for _, id in ipairs(ids) do
        local e, p = t[id], {}
        for _, k in ipairs({ "A", "H", "xA", "xH" }) do if e[k] then p[#p + 1] = k .. " = " .. e[k] end end
        lines[#lines + 1] = ("    [%d] = { %s },"):format(id, table.concat(p, ", "))
    end
    lines[#lines + 1] = "}"
    lines[#lines + 1] = ""
    return table.concat(lines, "\n"), #ids
end

local function Load(path)
    local fh = io.open(path, "rb")
    if not fh then return nil, "cannot read " .. path end
    local text = fh:read("*a")
    fh:close()
    return LD.Parse(text, { maxBytes = 64 * 1024 * 1024 })
end

function GD.Main(a)
    local o = {}
    local i = 1
    while i <= #a do
        local k = a[i]
        if k == "--gather" or k == "--facts" or k == "--out" or k == "--far" or k == "--reactions" then o[k:sub(3)] = a[i + 1] i = i + 1 end
        i = i + 1
    end
    -- (rev 9) the difference list holds collected data too (floors, falls): only into a private folder
    if o.out and not GD.ReactionsOk(o.out) then
        print("gatherdiff: --out must be a file in a private, git-ignored folder (not the addons, tools, packs-src or art-src)")
        return false
    end
    if o.reactions and not GD.ReactionsOk(o.reactions) then
        print("gatherdiff: --reactions must be a file in a private, git-ignored folder (not the addons, tools, packs-src or art-src)")
        return false
    end
    if not (o.gather and o.facts) then
        print("usage: luajit tools/gatherdiff.lua --gather <merged.lua> --facts <facts.lua> [--far 3] [--out <diff.txt>]")
        return false
    end
    local gather, e1 = Load(o.gather)
    local facts, e2 = Load(o.facts)
    if type(gather) ~= "table" or type(facts) ~= "table" then print(tostring(e1 or e2)) return false end
    local lines = GD.Diff(gather, facts, { far = tonumber(o.far) })
    local text = table.concat(lines, "\n") .. "\n"
    if o.out then
        local fh = assert(io.open(o.out, "wb"))
        fh:write(text)
        fh:close()
    else
        io.write(text)
    end
    print(("gatherdiff: %d differences (never applied; a person checks each)"):format(#lines))
    if o.reactions then
        local rt, n = GD.ReactionsText(gather)
        local fh = assert(io.open(o.reactions, "wb"))
        fh:write(rt)
        fh:close()
        print(("gatherdiff: %d creature reactions written to the private file %s"):format(n, o.reactions))
    end
    return true
end

if args[1] == "--lib" then return GD end
if not GD.Main(args) then os.exit(1) end
