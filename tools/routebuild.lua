-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Turns what the route recorder kept (AllinOneGuide\Dev\RouteRec.lua, "/aog route on") into a pack source.
--   lua tools\routebuild.lua <SavedVariables\AllinOneGuide.lua>                 lists the runs
--   lua tools\routebuild.lua <file> --run 1 --id my-start --title "My start" [--from 1 --to 10] [--out packs-src\x.lua]
-- The steps come in the order they were played. The report (stderr) names what a person has to look at.
-- Never put the saved file itself in the repository.
local here = (arg and arg[0] or "tools/routebuild.lua"):gsub("\\", "/"):match("^(.*)/[^/]*$") or "."
local Lib = assert(loadfile(here .. "/packlib.lua"))()
local RB = { WIDE = 150, MIN_R = 10, FAR = 60 }

-- The saved file only sets globals: it runs with an empty environment, so it can't call anything.
function RB.Load(path)
    local chunk, err = loadfile(path)
    if not chunk then return nil, err end
    local env = {}
    setfenv(chunk, env)
    local ok, e = pcall(chunk)
    if not ok then return nil, e end
    local db = env.AllinOneGuideRouteDB
    if type(db) ~= "table" or type(db.runs) ~= "table" then return nil, "no recorded route in this file" end
    return db
end

local function Unesc(s) return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end

local function Split(line)
    local t = {}
    for f in (line .. "|"):gmatch("(.-)|") do t[#t + 1] = Unesc(f) end
    return t
end

local function Who(s)
    local kind, id, name = (s or ""):match("^(%a+):(%d+):(.*)$")
    if not kind then return {} end
    return { kind = kind, id = tonumber(id), name = name ~= "" and name or nil }
end

local function Place(s)
    local map, x, y, sub = (s or ""):match("^(%d+):([%d.]*):([%d.]*):(.*)$")
    if not map or x == "" then return nil end
    return { map = tonumber(map), x = tonumber(x), y = tonumber(y), sub = sub ~= "" and sub or nil }
end

-- Most common value of a list; the first one wins a tie.
local function Most(list)
    local n, best = {}, nil
    for _, v in ipairs(list) do n[v] = (n[v] or 0) + 1 end
    for _, v in ipairs(list) do if not best or n[v] > n[best] then best = v end end
    return best
end

-- The middle of the spots where an objective went up: the real spot nearest to the median, and the radius round it.
function RB.Spot(spots, sizes)
    if #spots == 0 then return nil end
    local maps, on = {}, {}
    for _, p in ipairs(spots) do maps[#maps + 1] = p.map end
    local map = Most(maps)
    for _, p in ipairs(spots) do if p.map == map then on[#on + 1] = p end end
    local size = sizes[map] or {}
    local w, h = size.w or 0, size.h or 0
    local function Mid(k)
        local t = {}
        for _, p in ipairs(on) do t[#t + 1] = p[k] end
        table.sort(t)
        return t[math.ceil(#t / 2)]
    end
    local function Yards(a, bx, by) return math.sqrt(((a.x - bx) * w / 100) ^ 2 + ((a.y - by) * h / 100) ^ 2) end
    local mx, my, best = Mid("x"), Mid("y"), nil
    for _, p in ipairs(on) do if not best or Yards(p, mx, my) < Yards(best, mx, my) then best = p end end
    local r = 0
    for _, p in ipairs(on) do r = math.max(r, Yards(p, best.x, best.y)) end
    return best, math.ceil(r)
end

-- Which "left the log" lines are a quest given up: not handed in since it was taken, and not handed in next.
-- (the game may say "left the log" just before or just after "handed in")
function RB.GivenUp(lines)
    local up, open, wait = {}, {}, {}
    for i, f in ipairs(lines) do
        local k, q = f[1], f[3]
        if k == "a" then open[q], wait[q] = true, nil
        elseif k == "t" then
            open[q] = nil
            if wait[q] then up[wait[q]], wait[q] = nil, nil end
        elseif k == "x" and open[q] then open[q], up[i], wait[q] = nil, true, i end
    end
    return up
end

-- One run -> steps, notes. opts = { id, from, to } (levels)
function RB.Steps(run, opts)
    local steps, notes, sizes, names = {}, {}, {}, {}
    local seen, level, ids = nil, 1, {}
    local lines, turned, accepted = {}, {}, {}
    for _, l in ipairs(run.log) do
        local f = Split(l)
        lines[#lines + 1] = f
        if f[1] == "t" then turned[tonumber(f[3])] = true end
    end
    local function Note(...) notes[#notes + 1] = string.format(...) end
    Note("played by one %s %s: check which quests are only for that class or race", tostring(run.race), tostring(run.class))
    local function Step(id, s, p)
        id = opts.id .. "-" .. id
        ids[id] = (ids[id] or 0) + 1
        -- ("|" parts the fields of a pack row, so no text may hold one)
        for _, k in ipairs({ "text", "qname", "inn" }) do if s[k] then s[k] = s[k]:gsub("%s*|%s*", " / ") end end
        s.id = ids[id] > 1 and id .. "-" .. ids[id] or id
        if p then s.map, s.x, s.y = p.map, p.x, p.y else Note("%s: no place on the map", s.id) end
        s.src, s.seen, s.confirmed = "rec", seen, true
        if level >= (opts.from or 1) and level <= (opts.to or 99) then steps[#steps + 1] = s end
        return s
    end
    local goals, going, home = {}, nil, nil
    local givenUp = RB.GivenUp(lines)
    for n, f in ipairs(lines) do
        local k = f[1]
        if k == "s" then
            seen, level = f[3]:match("^%d+%-%d+"), tonumber(f[5]) or level
        elseif k == "m" then
            sizes[tonumber(f[3])] = { w = tonumber(f[5]) or 0, h = tonumber(f[6]) or 0 }
            names[tonumber(f[3])] = f[4]
        elseif k == "a" or k == "t" then
            local q, title, who, p = tonumber(f[3]), f[4], Who(f[6]), Place(f[7])
            level = tonumber(f[8]) or level
            local s = { quest = q, qname = title ~= "" and title or nil }
            local by = who.name and ((k == "a" and " from " or " to ") .. who.name) or ""
            if k == "a" then
                accepted[q] = true
                s.type, s.text = "accept", "Accept {quest}" .. by
                if who.kind == "npc" then s.npc = who.id elseif who.kind then s.from = who.kind
                else Note("quest %d %s: giver not seen (shared by a player?)", q, title) end
                Step("acc-" .. q, s, p)
            else
                s.type, s.text = "turnin", "Hand in {quest}" .. by
                s.xp = tonumber(f[9])
                if s.xp == 0 then s.xp = nil end
                if who.kind == "npc" then s.npc = who.id end
                if not accepted[q] then
                    Note("quest %d %s: handed in, but taken before the recording began", q, title)
                end
                Step("turn-" .. q, s, p)
            end
            if not s.qname then Note("quest %d: name not read", q) end
            if s.qname then names["q" .. q] = s.qname end
        elseif k == "x" then
            if givenUp[n] then
                -- what was done for it goes; if it is taken again later, that counts
                local q = tonumber(f[3])
                for j = #steps, 1, -1 do
                    if steps[j].quest == q then
                        ids[steps[j].id] = nil
                        table.remove(steps, j)
                    end
                end
                for key in pairs(goals) do if key:match("^(%d+)%-") == f[3] then goals[key] = nil end end
                accepted[q] = nil
                Note("quest %d %s: given up at level %d, left out up to there", q, names["q" .. q] or "", level)
            end
        elseif k == "o" then
            local q, i, have, need, kind, text = tonumber(f[3]), tonumber(f[4]), tonumber(f[5]), tonumber(f[6]), f[7], f[8]
            local key = q .. "-" .. i
            local g = goals[key] or { spots = {}, mobs = {}, names = {} }
            goals[key] = g
            local p, who = Place(f[10]), Who(f[9])
            if p then g.spots[#g.spots + 1] = p end
            if who.id and who.kind == "npc" then
                g.mobs[#g.mobs + 1] = who.id
                g.names[who.id] = g.names[who.id] or who.name
            end
            if have >= need and not g.done then
                g.done = true
                local spot, r = RB.Spot(g.spots, sizes)
                local mob = (kind == "monster" or kind == "item") and Most(g.mobs) or nil
                local s = { type = "objective", quest = q, obj = { i }, qname = names["q" .. q], npc = mob }
                local what = text:gsub("%s+slain$", "")
                if what == "" then
                    s.text = "Get the goal of {quest} done"
                    Note("quest %d goal %d: the game gave no text", q, i)
                elseif kind == "monster" then s.text = ("Kill %d %s"):format(need, what)
                elseif kind == "item" then
                    s.text = ("Collect %d %s"):format(need, what) .. (g.names[mob] and " from " .. g.names[mob] or "")
                else s.text = "Get this done for {quest}: " .. what end
                if spot then s.r = math.max(RB.MIN_R, r) end
                Step("obj-" .. key, s, spot)
                if r and r > RB.WIDE then Note("%s: done over a wide area (%d yards)", s.id, r) end
            end
        elseif k == "l" then
            level = tonumber(f[3]) or level
        elseif k == "f" then
            Step("fp-" .. f[3], { type = "getfp", node = tonumber(f[3]), text = "Learn the flight path at " .. f[4] }, Place(f[5]))
        elseif k == "fly" then
            going = { type = "fly", node = tonumber(f[4]), text = "Fly to " .. f[5] }
        elseif k == "f+" and going then
            Step("fly-" .. going.node, going, Place(f[3]))
            going = nil
        elseif k == "b" then
            local who = Who(f[4])
            Step("inn", { type = "sethearth", inn = f[3], npc = who.kind == "npc" and who.id or nil,
                text = "Set your hearthstone to " .. f[3] }, Place(f[5]))
            home = f[3]
        elseif k == "h+" then
            Step("hearth", { type = "hearth", text = "Use your hearthstone" .. (home and " to " .. home or "") }, Place(f[3]))
        elseif k == "tr" and f[5] == "1" then
            local who = Who(f[3])
            Step("train-" .. (who.id or 0), { type = "train", npc = who.kind == "npc" and who.id or nil,
                cond = run.class and "class=" .. run.class or nil,
                text = "Learn new skills from " .. (who.name or "the trainer") }, Place(f[4]))
        elseif k == "d" then
            local p = Place(f[3])
            Note("died at level %d%s", level, p and (" near %s %.1f, %.1f"):format(names[p.map] or p.map, p.x, p.y) or "")
        elseif k == "in" then
            Note("went into dungeon %s: nothing inside has a place", f[3])
        end
    end
    for _, s in ipairs(steps) do
        if s.type == "accept" and not turned[s.quest] then Note("quest %d %s: never handed in", s.quest, s.qname or "") end
    end
    return steps, notes, names
end

-- Steps -> a pack: a new section whenever the map changes.
function RB.Pack(run, steps, names, opts)
    local sections, map = {}, nil
    for _, s in ipairs(steps) do
        if #sections == 0 or (s.map and s.map ~= map) then
            map = s.map or map
            sections[#sections + 1] = { title = names[map] or opts.title, steps = {} }
        end
        local list = sections[#sections].steps
        list[#list + 1] = s
    end
    return { id = opts.id, file = opts.file, title = opts.title, author = "All-in-One Guide", category = "leveling",
        kind = "route", faction = run.faction, levels = { opts.from or 1, opts.to or 60 },
        conditions = "faction=" .. tostring(run.faction), formatVersion = 3, minFormat = 1, version = "0.1.0",
        license = "GPL-3.0-or-later", source = "packs-src/" .. opts.id .. ".lua at the matching GitHub tag",
        credits = {}, routes = { { id = "normal", title = "Normal", sections = sections } } }
end

-- The source file's text: one step per line.
function RB.Text(pack)
    local L = { "-- SPDX-License-Identifier: GPL-3.0-or-later", "-- Copyright (C) 2026 gettic",
        "-- Made by tools\\routebuild.lua from our own recorded play.", "return {" }
    local keys = {}
    for k in pairs(pack) do if k ~= "routes" then keys[#keys + 1] = k end end
    table.sort(keys)
    for _, k in ipairs(keys) do L[#L + 1] = "    " .. k .. " = " .. Lib.Lit(pack[k]) .. "," end
    local route = pack.routes[1]
    L[#L + 1] = ("    routes = { { id = %q, title = %q, sections = {"):format(route.id, route.title)
    for _, sec in ipairs(route.sections) do
        L[#L + 1] = ("        { title = %q, steps = {"):format(sec.title)
        for _, s in ipairs(sec.steps) do L[#L + 1] = "            " .. Lib.Lit(s) .. "," end
        L[#L + 1] = "        } },"
    end
    L[#L + 1] = "    } } },"
    L[#L + 1] = "}"
    return table.concat(L, "\n") .. "\n"
end

function RB.Main(argv)
    local opts, file, i = {}, nil, 1
    while i <= #argv do
        local k = argv[i]:match("^%-%-(%a+)$")
        if k then opts[k] = argv[i + 1] i = i + 2 else file = argv[i] i = i + 1 end
    end
    if not file then io.stderr:write("usage: lua tools/routebuild.lua <saved file> [--run n --id x --title t]\n") return 2 end
    local db, err = RB.Load(file)
    if not db then io.stderr:write(tostring(err), "\n") return 1 end
    if not opts.run then
        for n, run in pairs(db.runs) do
            print(("run %s: %s %s, %s, %d lines"):format(n, tostring(run.race), tostring(run.class), tostring(run.faction), #run.log))
        end
        return 0
    end
    local run = db.runs[tonumber(opts.run)]
    if not run then io.stderr:write("no such run\n") return 1 end
    opts.from, opts.to = tonumber(opts.from), tonumber(opts.to)
    opts.id = opts.id or "recorded"
    opts.title = opts.title or opts.id
    local steps, notes, names = RB.Steps(run, opts)
    local text = RB.Text(RB.Pack(run, steps, names, opts))
    if opts.out then
        local fh = assert(io.open(opts.out, "wb"))
        fh:write(text)
        fh:close()
    else
        io.write(text)
    end
    io.stderr:write(#steps, " steps\n")
    for _, n in ipairs(notes) do io.stderr:write("look at: ", n, "\n") end
    return 0
end

if ... == "--lib" then return RB end
os.exit(RB.Main({ ... }))
