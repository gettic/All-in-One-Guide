-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Writes AllinOneGuide\Data\MobPlaces.lua: where the mobs (and things to pick up) of our routes' goals are, for the round
-- over nearby camps (Engine\Spots.lua). Read from a facts file made of forever-db's own recordings and CMaNGOS classic-db
-- (both GPL-3.0, see AllinOneGuide\Licenses\CREDITS.txt).
--   luajit tools/mobplaces.lua <facts.json> <pack source> ... [--out AllinOneGuide/Data/MobPlaces.lua]
-- The facts file: places["c:<creature>" or "o:<object>"] = { recorded = { [map] = { { x, y } } }, cmangos_world = { {
-- continent, x, y, z } } } and goals[quest][n].who. Recorded places are used as they are (percent of the zone map); the
-- others are world positions of the old game, turned into places on today's maps. Only what a pack source uses is taken.
local here = (arg and arg[0] or "tools/mobplaces.lua"):gsub("\\", "/"):match("^(.*)/[^/]*$") or "."
local Lib = assert(loadfile(here .. "/packlib.lua"))()
local MP = {
    -- zone map = { continent, minX, maxX, minY, maxY } in world yards (x north, y west)
    MAPS = { [2482] = { 1, 3990, 6304, -4396, -923 }, [2521] = { 2991, 1248, 4956, -1331, 4231 },
        [2652] = { 1, -3267, -1900, -25, 2025 },
        [1420] = { 0, 825, 3837, -1485, 3033 }, [1421] = { 0, -1133, 1667, -750, 3450 },
        [1413] = { 1, -5144, 1612, -7510, 2623 },
        [1411] = { 1, -1717, 1808, -7250, -1962 }, [1412] = { 1, -3835, 267, -3675, 2479 },
        [1426] = { 0, -7160, -3877, -3123, 1802 }, [1429] = { 0, -10254, -7940, -1935, 1535 },
        [1432] = { 0, -6327, -4488, -4752, -1994 }, [1436] = { 0, -11733, -9400, -483, 3017 },
        [1438] = { 1, 8438, 11831, -1277, 3815 }, [1439] = { 1, 3967, 8333, -3608, 2942 },
        [1431] = { 0, -11517, -9717, -1867, 833 }, [1433] = { 0, -10023, -8575, -3852, -1681 }, [1440] = { 1, 829, 4673, -4067, 1700 },
        [1424] = { 0, -1733, 400, -2133, 1067 }, [1416] = { 0, -367, 1500, -2017, 783 },
        [1417] = { 0, -2533, -133, -4467, -867 }, [1437] = { 0, -4904, -2148, -4525, -390 },
        [1418] = { 0, -7548, -5890, -4567, -2079 }, [1434] = { 0, -15423, -11169, -4160, 2221 },
        [1435] = { 0, -11150, -9621, -4517, -2223 }, [1425] = { 0, -1100, 1467, -5425, -1575 },
        [1427] = { 0, -7587, -6100, -2554, -323 }, [1419] = { 0, -12800, -10567, -4592, -1242 },
        [1442] = { 1, -340, 2917, -1637, 3246 }, [1441] = { 1, -6900, -3967, -4833, -433 },
        [1443] = { 1, -2546, 452, -262, 4233 }, [1445] = { 1, -5533, -2033, -6225, -975 },
        [1444] = { 1, -7000, -2367, -1508, 5442 }, [1446] = { 1, -10475, -5875, -7119, -219 },
        [2548] = { 0, -9700, -6467, -6742, -1892 },
        [1428] = { 0, -8983, -7031, -3196, -267 }, [1422] = { 0, 500, 3367, -3883, 417 },
        [1423] = { 0, 825, 3692, -6558, -2256 }, [1430] = { 0, -11533, -9867, -3333, -833 },
        [1447] = { 1, 1960, 5342, -8348, -3277 }, [1448] = { 1, 3300, 7133, -4108, 1642 },
        [1449] = { 1, -8433, -5967, -3167, 533 }, [1451] = { 1, -8281, -5958, -946, 2538 },
        [1452] = { 1, 3800, 8533, -7417, -317 } },
    -- goals under the ground or inside: the arrow keeps to the step's own place there, never from mob to mob through walls
    INSIDE = { [1206] = true, [541] = true, [547] = true, [1136] = true, [1012] = true, [676] = true, [553] = true, [552] = true, [642] = true, [5741] = true, [5381] = true, [1182] = true, [95934] = true, [3883] = true, [4289] = true, [4301] = true, [5165] = true, [5202] = true, [5203] = true, [5204] = true, [5242] = true, [977] = true, [6021] = true, [6164] = true, [5149] = true, [82] = true, [7727] = true, [7722] = true, [2995] = true, [10] = true,
        [380] = true, [408] = true, [98389] = true, [1821] = true, [516] = true, [1960] = true,
        [425] = true, [435] = true, [863] = true, [452] = true, [6394] = true, [1516] = true, [794] = true,
        [827] = true, [5726] = true, [21] = true, [47] = true, [60] = true, [62] = true, [76] = true,
        [83] = true, [87] = true, [218] = true, [287] = true, [312] = true, [313] = true, [433] = true, [1599] = true,
        [483] = true, [916] = true, [917] = true, [932] = true, [2438] = true, [2541] = true, [2561] = true, [4161] = true,
        [307] = true, [765] = true, [947] = true, [966] = true, [1008] = true, [1525] = true, [2139] = true },
    RESPAWN = 30,   -- tens of seconds: the facts don't have it
    SAME = 0.2,     -- percent: the same place twice
}

-- Just enough JSON for the facts file.
local function Json(s)
    local pos = 1
    local Value
    local function Skip() pos = s:find("%S", pos) or #s + 1 end
    local function Text()
        local e = pos + 1
        while true do
            local c = s:sub(e, e)
            assert(c ~= "", "unfinished text")
            if c == "\\" then e = e + 2 elseif c == '"' then break else e = e + 1 end
        end
        local t = s:sub(pos + 1, e - 1)
        pos = e + 1
        return t
    end
    local function List(close, Item)
        pos = pos + 1
        Skip()
        while s:sub(pos, pos) ~= close do
            Item()
            Skip()
            if s:sub(pos, pos) == "," then pos = pos + 1 Skip() end
            assert(pos <= #s, "unfinished list")
        end
        pos = pos + 1
    end
    function Value()
        Skip()
        local c = s:sub(pos, pos)
        if c == "{" then
            local t = {}
            List("}", function()
                local k = Text()
                Skip()
                pos = pos + 1   -- the colon
                t[k] = Value()
            end)
            return t
        elseif c == "[" then
            local t = {}
            List("]", function() t[#t + 1] = Value() end)
            return t
        elseif c == '"' then
            return Text()
        end
        local word = s:match("^[%w%.%+%-]+", pos)
        assert(word, "bad value at " .. pos)
        pos = pos + #word
        return tonumber(word) or word == "true"
    end
    return Value()
end

local function OnMap(p, map)
    local m = MP.MAPS[map]
    local x, y = (m[5] - p[3]) / (m[5] - m[4]) * 100, (m[3] - p[2]) / (m[3] - m[2]) * 100
    if p[1] == m[1] and x > 0 and x < 100 and y > 0 and y < 100 then return x, y end
    return nil
end

-- "x,y,respawn;..." per map, x and y in tenths of a percent. maps = the maps our goals are on: two zones can overlap.
function MP.Places(e, maps)
    local out = {}
    local function Add(map, x, y)
        if not MP.MAPS[map] or not maps[map] then return end
        local list = out[map] or {}
        out[map] = list
        for _, p in ipairs(list) do
            if math.abs(p[1] - x) < MP.SAME and math.abs(p[2] - y) < MP.SAME then return end
        end
        list[#list + 1] = { x, y }
    end
    for map, list in pairs(e.recorded or {}) do for _, p in ipairs(list) do Add(tonumber(map), p[1], p[2]) end end
    for _, p in ipairs(e.cmangos_world or {}) do
        for map in pairs(maps) do
            local x, y = OnMap(p, map)
            if x then Add(map, x, y) end
        end
    end
    for map, list in pairs(out) do
        table.sort(list, function(a, b) if a[1] ~= b[1] then return a[1] < b[1] end return a[2] < b[2] end)
        local t = {}
        for i, p in ipairs(list) do
            t[i] = ("%d,%d,%d"):format(math.floor(p[1] * 10 + 0.5), math.floor(p[2] * 10 + 0.5), MP.RESPAWN)
        end
        out[map] = table.concat(t, ";")
    end
    return out
end

-- text without the places in left ("x,y;..."): those under a roof, where the arrow would point at a wall
function MP.Outside(text, left)
    if not left then return text end
    local out, skip = {}, {}
    for p in left:gmatch("[^;]+") do skip[p] = true end
    for p in text:gmatch("[^;]+") do
        if not skip[p:match("^%d+,%d+")] then out[#out + 1] = p end
    end
    return table.concat(out, ";")
end

function MP.Main(args)
    local roofed = dofile("tools/data/roofed.lua")
    local out, files = "AllinOneGuide/Data/MobPlaces.lua", {}
    local i = 1
    while args[i] do
        if args[i] == "--out" then i = i + 1 out = args[i] else files[#files + 1] = args[i] end
        i = i + 1
    end
    assert(files[2], "usage: mobplaces.lua <facts.json> <pack source> ...")
    local facts = Json(assert(Lib.ReadFile(files[1]), "can't read " .. files[1]))
    local want, things = {}, {}
    for k = 2, #files do
        for _, route in ipairs(assert(loadfile(files[k]))().routes) do
            for _, sec in ipairs(route.sections) do
                for _, s in ipairs(sec.steps) do
                    if s.type == "objective" and s.quest and not MP.INSIDE[s.quest] then
                        for _, g in pairs(facts.goals[tostring(s.quest)] or {}) do
                            for _, who in ipairs(g.who) do
                                want[who] = want[who] or {}
                                if MP.MAPS[s.map] then want[who][s.map] = true end
                                local object = tonumber(who:match("^o:(%d+)$"))
                                if object then things[s.quest] = object end
                            end
                        end
                    end
                end
            end
        end
    end
    local lines = { "-- SPDX-License-Identifier: GPL-3.0-or-later", "-- Copyright (C) 2026 gettic",
        "-- Generated by tools\\mobplaces.lua: where the mobs and things of our routes' goals are. Never edit by hand.",
        "-- [creature or -object @ map] = \"x,y,respawn;...\", x and y in 1/1000 of the map, respawn in tens of seconds (a",
        "-- guess). Not checked in the game. Used by Engine\\Spots.lua.",
        "local _, ns = ...", "ns.Spots.Register(\"own\", {" }
    local rows, n = {}, 0
    for who, maps in pairs(want) do
        local kind, id = who:match("^(%a):(%d+)$")
        id = tonumber(id) * (kind == "o" and -1 or 1)
        for map, text in pairs(MP.Places(facts.places[who] or {}, maps)) do
            text = MP.Outside(text, roofed[("%d@%d"):format(id, map)])
            if text ~= "" then
                rows[#rows + 1] = { id, map, text }
                n = n + select(2, text:gsub(";", "")) + 1
            end
        end
    end
    table.sort(rows, function(a, b) if a[1] ~= b[1] then return a[1] < b[1] end return a[2] < b[2] end)
    for _, r in ipairs(rows) do lines[#lines + 1] = ('    ["%d@%d"] = "%s",'):format(r[1], r[2], r[3]) end
    lines[#lines + 1] = "})"
    local quests = {}
    for q in pairs(things) do quests[#quests + 1] = q end
    table.sort(quests)
    for _, q in ipairs(quests) do lines[#lines + 1] = ("ns.QuestObjects[%d] = { %d }"):format(q, things[q]) end
    local f = assert(io.open(out, "wb"))
    f:write(table.concat(lines, "\n"), "\n")
    f:close()
    print(("mobplaces: %d places of %d mobs and things -> %s"):format(n, #rows, out))
end

if arg and arg[0] and arg[0]:gsub("\\", "/"):match("mobplaces%.lua$") then MP.Main(arg) end
return MP
