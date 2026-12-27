-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Travel sweep (v0.3.1 P3, report only): over every walking leg of the shipped routes, where would the arrow's
-- travel pick (tools\lib\TravelPick.lua) say a flight / boat / hearth / class teleport is faster? Prints one line per
-- pack and a total; --out <file> writes the legs (tab-separated). Also checks TravelPick's islands against the baked
-- walks: a walk from one land to another means an island outline is wrong (exit 1).
-- Run (from the repository folder; reads the compiled routes, so build first):
--   luajit tools/travelsweep.lua [--out <file.tsv>]
--   luajit tools/travelsweep.lua --regions <Shortest Path Forever folder>   (writes tools\data\zoneregions.lua once
--     per SPF version: the zone map regions in world yards from its Data\Zones.lua, GPL-3.0-or-later)
local args = { ... }
local toolsDir = (arg and arg[0] and arg[0]:match("^(.*)[/\\][^/\\]+$")) or "tools"
local repo = toolsDir .. "/.."
local opts = {}
do
    local i = 1
    while i <= #args do
        if args[i] == "--out" or args[i] == "--regions" then opts[args[i]:sub(3)] = args[i + 1] i = i + 2
        else i = i + 1 end
    end
end

if opts.regions then
    local env = { math = math, string = string, table = table, ipairs = ipairs, pairs = pairs, type = type,
        tostring = tostring, tonumber = tonumber, setmetatable = setmetatable, select = select, next = next,
        error = error, assert = assert, pcall = pcall, unpack = unpack, print = function() end }
    local chunk = assert(loadfile(opts.regions .. "/Data/Zones.lua"))
    setfenv(chunk, env)
    local zns = {}
    assert(pcall(chunk, "ShortestPathForever", zns))
    local version = "?"
    local fh = io.open(opts.regions .. "/ShortestPathForever.toc", "rb")
    if fh then version = fh:read("*a"):match("## Version:%s*(%S+)") or "?" fh:close() end
    local ids = {}
    for id, z in pairs(zns.Zones) do if type(z.minX) == "number" then ids[#ids + 1] = id end end
    table.sort(ids)
    local lines = {
        "-- SPDX-License-Identifier: GPL-3.0-or-later",
        "-- Copyright (C) 2026 gettic",
        "-- Zone map regions in world yards per uiMapID: c = continent (0 Eastern Kingdoms, 1 Kalimdor), minX..maxY",
        "-- (x north, y west). Numbers from Shortest Path Forever " .. version .. " (https://github.com/cjber/shortest-path-forever,",
        "-- GPL-3.0-or-later, Copyright (C) Cillian Berragan), Data\\Zones.lua (made from the WoW Forever client's",
        "-- UiMapAssignment). Written by tools\\travelsweep.lua --regions; used only by the build tools (travel pick checks).",
        "return {",
    }
    for _, id in ipairs(ids) do
        local z = zns.Zones[id]
        lines[#lines + 1] = ("    [%d] = { c = %d, minX = %s, maxX = %s, minY = %s, maxY = %s },"):format(id, z.map,
            tostring(z.minX), tostring(z.maxX), tostring(z.minY), tostring(z.maxY))
    end
    lines[#lines + 1] = "}"
    local out = assert(io.open(toolsDir .. "/data/zoneregions.lua", "wb"))
    out:write(table.concat(lines, "\n") .. "\n")
    out:close()
    print(("travelsweep: %d zone regions written (SPF %s)"):format(#ids, version))
    os.exit(0)
end

local Lib = assert(loadfile(toolsDir .. "/packlib.lua"))()
local ns = Lib.AddonParts(repo .. "/AllinOneGuide")
local Fm = ns.Format
local TL = assert(loadfile(toolsDir .. "/travellib.lua"))(toolsDir)
if not TL.ok then
    print("travelsweep: no tools\\data\\zoneregions.lua or Routes\\Travel.lua: run with --regions first / build first")
    os.exit(1)
end
local TP = TL.TP
local folders = assert(Lib.LoadData(toolsDir .. "/data/pack-folders.lua"))

local function LoadCompiled(path)
    local chunk = loadfile(path)
    if not chunk then return nil end
    local got
    setfenv(chunk, { AllinOneGuide = { RegisterPack = function(meta, routes) got = { meta = meta, routes = routes } end } })
    if not pcall(chunk) then return nil end
    return got
end
local packs = {}
for _, fd in ipairs(folders) do
    for _, f in ipairs(Lib.ListDir(repo .. "/" .. fd.folder .. "/Routes", "lua")) do
        local got = LoadCompiled(repo .. "/" .. fd.folder .. "/Routes/" .. f)
        if got and got.meta.id and not got.meta.id:match("^demo") then packs[got.meta.id] = got end
    end
end
-- start packs on their own; the main chain carries flight paths, bind and clock
local CHAINS = {
    { "Alliance", "normal-start-dunmorogh" }, { "Alliance", "normal-start-teldrassil" },
    { "Alliance", "normal-alliance", "normal-alliance-20-30", "normal-alliance-30-40", "normal-alliance-40-50", "normal-alliance-50-60" },
    { "Horde", "normal-start-mulgore" }, { "Horde", "normal-start-tirisfal" },
    { "Horde", "normal-horde", "normal-horde-20-30", "normal-horde-30-40", "normal-horde-40-50", "normal-horde-50-60" },
}
local tsv = opts.out and assert(io.open(opts.out, "wb"))
if tsv then tsv:write("pack\tstep\tfrom\tlevel\twalkS\tbestS\tsaveS\tkind\tway\trouteSays\n") end
local function Way(b)
    if b.kind == "fly" then return "fly " .. b.node .. ">" .. b.to end
    if b.leg then return b.kind .. " " .. b.leg end
    if b.spell then return "spell " .. b.spell end
    return b.kind
end
print("pack\tlegs\tcovered\twins\tfly\thearth\tboat\tzeppelin\ttram\tspell\tno walk\tsaved min\troute text says")
local total, bad = { legs = 0, covered = 0, wins = 0, saved = 0, nowalk = 0, says = 0 }, 0
local kinds = { "fly", "hearth", "boat", "zeppelin", "tram", "spell" }
local tk = {}
for _, chain in ipairs(CHAINS) do
    local st
    for c = 2, #chain do
        local id = chain[c]
        local got = packs[id]
        if got then
            st = st or TL.NewState(chain[1], got.meta.knownNodes)
            st.levels = got.meta.levels
            local walks = (Lib.LoadWalks(id) or {}).steps or {}
            local n = { legs = 0, covered = 0, wins = 0, saved = 0, nowalk = 0, says = 0 }
            local per = {}
            for _, route in ipairs(got.routes) do
                local steps = {}
                for _, row in ipairs(route.rows or {}) do
                    local s = Fm.DecodeRow(row)
                    if s then steps[#steps + 1] = s end
                end
                for _, r in ipairs(TL.Route(steps, false, st, walks)) do
                    n.legs = n.legs + 1
                    if r.covered then n.covered = n.covered + 1 end
                    local b = r.best
                    if b then
                        n.wins = n.wins + 1
                        per[b.kind] = (per[b.kind] or 0) + 1
                        if r.walkS == math.huge then n.nowalk = n.nowalk + 1 else n.saved = n.saved + b.save end
                        if r.says then n.says = n.says + 1 end
                        if tsv then
                            tsv:write(("%s\t%s\t%s\t%d\t%.0f\t%.0f\t%.0f\t%s\t%s\t%s\n"):format(id, tostring(r.id), tostring(r.from),
                                r.level, r.walkS == math.huge and -1 or r.walkS, b.cost, r.walkS == math.huge and -1 or b.save,
                                b.kind, Way(b), r.says and "yes" or "no"))
                        end
                    end
                end
            end
            -- islands against the baked walks: no walk may join two lands
            for sid, w in pairs(walks) do
                if type(w.a) == "table" and type(w.b) == "table" then
                    local la = TP.Land(w.a[1], w.a[2] / 100, w.a[3] / 100)
                    local lb = TP.Land(w.b[1], w.b[2] / 100, w.b[3] / 100)
                    if la and lb and la ~= lb then
                        bad = bad + 1
                        print(("ISLAND %s %s: a baked walk joins %s and %s"):format(id, sid, tostring(la), tostring(lb)))
                    end
                end
            end
            local row = { id, n.legs, n.covered, n.wins }
            for _, k in ipairs(kinds) do row[#row + 1] = per[k] or 0 tk[k] = (tk[k] or 0) + (per[k] or 0) end
            row[#row + 1] = n.nowalk
            row[#row + 1] = ("%.1f"):format(n.saved / 60)
            row[#row + 1] = n.says
            print(table.concat(row, "\t"))
            for key in pairs(total) do total[key] = total[key] + n[key] end
        end
    end
end
local row = { "ALL", total.legs, total.covered, total.wins }
for _, k in ipairs(kinds) do row[#row + 1] = tk[k] or 0 end
row[#row + 1] = total.nowalk
row[#row + 1] = ("%.1f"):format(total.saved / 60)
row[#row + 1] = total.says
print(table.concat(row, "\t"))
if tsv then tsv:close() end
if bad > 0 then os.exit(1) end
