-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Compiles the readable pack sources (packs-src\*.lua) into readable rows in the guide pack addons (v0.2.5):
-- <folder>\Routes\*.lua next to AllinOneGuide\, one folder per entry of tools\data\pack-folders.lua, each with a
-- generated .toc (LoadOnDemand, depends on AllinOneGuide), LICENSE and CREDITS.txt; plus the index
-- AllinOneGuide\Data\KnownPacks.lua. The pack checker runs first; any error stops the build. Every compiled pack
-- file must pass the T29 scan (plain data only, packlib ScanOutput). Same source, same bytes (LF line ends).
-- Also builds the smart arrow's connectors (packs-src\connectors\ -> AllinOneGuide\Routes\Connectors.lua,
-- tools\connectors.lua) and writes each step's connector room (`room`) into its row. The spawn spots
-- (packs-src\spots\ -> AllinOneGuide\Routes\Spots.lua, tools\import\spots.lua) too. And the travel table (B3:
-- packs-src\travel\travel.lua -> AllinOneGuide\Routes\Travel.lua, tools\import\travel.lua), whose flight masters
-- fill the taxi `node` of fly / getfp steps that name none.
-- Run (from the repository folder; tools\build.ps1 does this):
--   luajit tools/build.lua [--check] [--out <folder>] [--all] [--addon AllinOneGuide] [--words <file>] [packs-src/x.lua ...]
--   --check: write nothing, fail when a generated file differs from its source (or is missing).
--   --out: a trial build: every folder goes under <folder>\ (<folder>\AllinOneGuide\..., <folder>\AllinOneGuide_Alliance\...).
--   --all: also build the packs not in pack-folders.lua yet, into their faction's folder (their problems then fail).
--   --verbose: also a "built <file>" line per written file, and every travel / chain WARN (by default: one line per
--   kind of warning with its count). ERROR, DIFFERS, SKIP, NOTE and the last line "build: ..." always print.
local argv = { ... }
local toolsDir = (arg and arg[0] and arg[0]:match("^(.*)[/\\][^/\\]+$")) or "tools"
local PC = assert(loadfile(toolsDir .. "/packcheck.lua"))("--lib", toolsDir)
local TL = assert(loadfile(toolsDir .. "/textlint.lua"))("--lib", toolsDir)
local L = PC.Lib()
local CR = assert(loadfile(toolsDir .. "/credits.lua"))()

local opts = { addon = "AllinOneGuide", files = {}, exploits = "packs-src/known-exploits.lua" }
local i = 1
while i <= #argv do
    local a = argv[i]
    if a == "--check" then
        opts.check = true
        i = i + 1
    elseif a == "--verbose" then
        opts.verbose = true
        i = i + 1
    elseif a == "--all" then
        opts.all = true
        i = i + 1
    elseif a == "--out" or a == "--addon" or a == "--words" or a == "--exploits" then
        opts[a:sub(3)] = argv[i + 1]
        i = i + 2
    else
        opts.files[#opts.files + 1] = a
        i = i + 1
    end
end
-- the main addon's generated files (Routes\Connectors.lua, Routes\Spots.lua, Data\KnownPacks.lua): in the addon,
-- or with --out under <out>\AllinOneGuide\
local mainOut = opts.out and (opts.out .. "/" .. (opts.addon:match("([^/\\]+)$") or opts.addon)) or opts.addon
if #opts.files == 0 then
    for _, f in ipairs(L.ListDir("packs-src", "lua")) do opts.files[#opts.files + 1] = "packs-src/" .. f end
end

local ns = L.AddonParts(opts.addon)
local exploits = assert(L.LoadData(opts.exploits))
local words = PC.LoadWords(opts.words)
local credits = L.ReadFile(opts.addon .. "/CREDITS.txt") or ""
local toc = L.ReadFile(opts.addon .. "/AllinOneGuide_Forever.toc") or ""

local failed, built, same, skipped = 0, 0, 0, 0
-- v0.2.5 pack folders (tools\data\pack-folders.lua): which packs ship, and in which LoadOnDemand addon
local folders = assert(L.LoadData(toolsDir .. "/data/pack-folders.lua"))
local folderOf, folderByFaction = {}, {}
-- Addon Manager v0.24.0 rules: folder AllinOneGuide_<Word>, .toc <folder>_Forever.toc (written below), tag
-- <word>-v<version> with a version that starts with a digit; the zip is <folder>-v<version>.zip (check-zip.ps1)
for _, fd in ipairs(folders) do
    local word = type(fd.folder) == "string" and fd.folder:match("^AllinOneGuide_(%a+)$")
    if not word then print("ERROR pack-folders: bad folder name " .. tostring(fd.folder)) failed = failed + 1 end
    if not (type(fd.version) == "string" and fd.version:match("^%d+%.%d+%.%d+[%w%.%-]*$")) then
        print("ERROR pack-folders: " .. tostring(fd.folder) .. ": version must start with a digit (x.y.z)") failed = failed + 1
    end
    if word and fd.tag ~= word:lower() .. "-v" then
        print("ERROR pack-folders: " .. fd.folder .. ": tag must be '" .. word:lower() .. "-v'") failed = failed + 1
    end
end
for _, fd in ipairs(folders) do
    fd.files, fd.ids = {}, {}
    folderByFaction[fd.faction] = folderByFaction[fd.faction] or fd
    for _, id in ipairs(fd.packs or {}) do folderOf[id] = fd end
end
-- where a folder's files go: next to the main addon (repository root), or under --out
local function Root(folder)
    if opts.out then return opts.out .. "/" .. folder end
    return (opts.addon:match("^(.*)[/\\][^/\\]+$") and (opts.addon:match("^(.*)[/\\][^/\\]+$") .. "/") or "") .. folder
end
local interface = toc:match("## Interface: (%d+)") or "16001"
-- writes (or, with --check, compares) one generated file; makes its folder (two levels) on first use
local function Out(path, text)
    local old = L.ReadFile(path)
    if old == text then
        same = same + 1
        return
    end
    if opts.check then
        print("DIFFERS " .. path .. (old and "" or " (missing)") .. ": run tools\\build.ps1")
        failed = failed + 1
        return
    end
    local fh = io.open(path, "wb")
    if not fh then
        local dir = path:match("^(.*)[/\\][^/\\]+$")
        if package.config:sub(1, 1) == "\\" then dir = dir:gsub("/", "\\") end
        os.execute('mkdir "' .. dir .. '" 2>nul')
        fh = assert(io.open(path, "wb"))
    end
    fh:write(text)
    fh:close()
    built = built + 1
    if opts.verbose then print("built " .. path) end
end
-- warnings: every one with --verbose, else one line per kind (tools\textlint.lua TL.WarnSummary)
local function Warns(list, kindOf)
    if opts.verbose then
        for _, w in ipairs(list) do print("WARN " .. w) end
    else
        for _, l in ipairs(TL.WarnSummary(list, kindOf)) do print(l) end
    end
end
-- "travel packs-src/x.lua: normal/og-fp (getfp): no flight master ... on map nil" -> "travel: no flight master ..."
local function TravelKind(m)
    return "travel: " .. (TL.WarnKind(m:gsub("^travel ", "")):gsub("^%S+: ", ""))
end
local travelWarns = {}
local shippedHeaders = {}   -- { id, folder, header, routes } of every pack built (KnownPacks, the chain check)
-- smart arrow connectors (packs-src\connectors\): the step rules in the checker, and step.room in the rows
local connectors = PC.Connectors()
-- B3 travel table (packs-src\travel\travel.lua, tools\import\travel.lua): fills the taxi node of fly / getfp steps
-- that name none (the user's answer, 2026-11-30: "Build fills them in"), and is compiled into Routes\Travel.lua
local TR = assert(loadfile(toolsDir .. "/import/travel.lua"))("--lib", toolsDir)
local travel = PC.Travel()
local nodesFilled, nodesMissed = 0, 0
local walksFilled, walkWarns = 0, {}
local enText = TL.LoadLocales(opts.addon)   -- walk hint keys must exist (connectors.lua CC.WalkCheck)
-- spots for steps with a place but none of their own (packs-src\places\places.lua, tools\import\places.lua)
local PL = assert(loadfile(toolsDir .. "/import/places.lua"))("--lib", toolsDir)
local places = L.LoadData("packs-src/places/places.lua")
local trainers
do
    local tns = {}
    local fn = loadfile(opts.addon .. "/Data/ClassTrainers.lua")
    if fn and pcall(fn, "x", tns) then trainers = tns.ClassTrainers end
end
local placesFilled, placesExempt, placesLiveN, placesWarns = 0, 0, 0, {}
local placesLive = PL.LiveData(L, opts.addon)
if not places then print("ERROR packs-src/places/places.lua is missing or broken: run tools/import/places.lua") failed = failed + 1 end
for _, f in ipairs(opts.files) do
    local pack, err = L.LoadData(f)
    if not pack then
        print("ERROR " .. f .. ": " .. tostring(err))
        failed = failed + 1
    elseif L.IsPack(pack) then
        local errs, _, routes = PC.Check(pack, { ns = ns, exploits = exploits, words = words, name = f,
            connectors = connectors })
        -- (2026-12-06) steps with a place but no spot get their NPC's / object's / trainer's spot (tools\import\places.lua);
        -- first, so the rooms, taxi nodes and walks below see it. One left without a reason fails the build.
        if routes and places then
            local n, left, nLive = PL.Fill(routes, places, pack.faction, trainers, placesLive)
            placesLiveN = placesLiveN + nLive
            placesFilled = placesFilled + n
            for _, e in ipairs(left) do
                if PL.Exempt(e.reason) then
                    placesExempt = placesExempt + 1
                elseif PL.Warn(e.reason) then
                    placesWarns[#placesWarns + 1] = f .. ": " .. tostring(e.id) .. ": " .. e.reason
                else
                    errs[#errs + 1] = f .. ": " .. tostring(e.route) .. "/" .. tostring(e.id) .. " (" .. e.type
                        .. ") has a place but no spot: " .. e.reason .. " (run tools/import/places.lua or give it map / x / y)"
                end
            end
        end
        if connectors then PC.CC().SetRooms(routes, connectors) end
        if travel and routes then
            local filled, miss = TR.FillNodes(routes, travel, PC.MapSizes(), pack.faction)
            nodesFilled, nodesMissed = nodesFilled + filled, nodesMissed + #miss
            for _, m in ipairs(miss) do travelWarns[#travelWarns + 1] = "travel " .. f .. ": " .. m end
            -- B2: a `ride` step without its own spot stands at its leg's dock (map / x / y / r from the table)
            local legs = {}
            for _, l in ipairs(travel.legs or {}) do legs[l.id] = l end
            for _, r in ipairs(routes) do
                for _, s in ipairs(r.steps) do
                    local l = s.type == "ride" and s.leg and legs[s.leg]
                    if l and s.map == nil and s.x == nil and s.y == nil then
                        s.map, s.x, s.y, s.r = l.dock[1], l.dock[2], l.dock[3], s.r or l.dock[4]
                    end
                end
            end
        end
        -- v0.3.1: baked walks (packs-src\walks\, tools\import\walkbake.lua) onto the steps whose leg still matches;
        -- after the rooms and the ride docks, so the legs are the ones the bake saw. No walks file = nothing to do.
        if routes then
            local filled, stale = L.FillWalks(pack, routes)
            walksFilled = walksFilled + filled
            for _, id in ipairs(stale) do
                walkWarns[#walkWarns + 1] = f .. ": baked walk no longer fits its leg (step " .. id .. "): run tools\\import\\walkbake.lua"
            end
            if filled > 0 then
                for _, e in ipairs(PC.CC().WalkCheck(routes, enText, connectors)) do errs[#errs + 1] = f .. ": " .. e end
            end
        end
        local src = f:match("([^/\\]+)$")
        local outName = L.OutName(pack)
        -- one CREDITS.txt entry per source site, not per page (tools\credits.lua).
        -- A pack's own `credits` list (per page) is optional: it stays in the readable source as notes.
        for _, e in ipairs(CR.Problems(pack, routes, credits, f)) do errs[#errs + 1] = e end
        if not outName:match("^[%w%-_]+%.lua$") then errs[#errs + 1] = f .. ": header: bad file name" end
        -- a pack that isn't listed in tools\data\pack-folders.lua doesn't ship: work in progress. It is still
        -- checked (and reported), but it doesn't fail the build and isn't written; --all builds the unshipped packs
        -- too, into their faction's folder (and then their problems fail it).
        local fd = folderOf[pack.id] or (opts.all and folderByFaction[pack.faction]) or nil
        if fd and fd.faction ~= pack.faction then
            errs[#errs + 1] = f .. ": header: faction " .. tostring(pack.faction) .. " in the " .. fd.folder .. " folder"
        end
        if not fd then
            print(("SKIP %s: not in tools\\data\\pack-folders.lua yet (%d problem(s) to fix before it ships)"):format(f, #errs))
            errs = {}
            pack = nil
        end
        if pack then
            local text = L.Compile(ns, pack, routes, src)
            for _, e in ipairs(L.ScanOutput(text, fd.folder .. "/Routes/" .. outName)) do errs[#errs + 1] = "T29 " .. e end
            pack.compiled = text
        end
        for _, e in ipairs(errs) do print("ERROR " .. e) end
        if not pack then
            skipped = skipped + 1
        elseif #errs > 0 then
            failed = failed + 1
        else
            Out(Root(fd.folder) .. "/Routes/" .. outName, pack.compiled)
            fd.files[#fd.files + 1] = "Routes\\" .. outName
            fd.ids[#fd.ids + 1] = pack.id
            shippedHeaders[#shippedHeaders + 1] = { id = pack.id, folder = fd.folder, header = pack, routes = routes }
            if toc:find("Routes\\" .. outName, 1, true) then
                print("ERROR the main .toc still lists Routes\\" .. outName .. ": it ships in " .. fd.folder .. " now")
                failed = failed + 1
            end
        end
    end
end
-- the pack folders: .toc (generated), LICENSE and CREDITS.txt (copies: each zip carries its licence and credits)
local license = L.ReadFile("LICENSE")
for _, fd in ipairs(folders) do
    if #fd.files > 0 then
        local root = Root(fd.folder)
        Out(root .. "/" .. fd.folder .. "_Forever.toc", L.PackToc(fd, interface, fd.files, fd.ids))
        if license then Out(root .. "/LICENSE", license) end
        Out(root .. "/CREDITS.txt", credits)
    end
end
-- the chain check over every pack built (tools\packcheck.lua): joins targets, must-do quests per faction
if #shippedHeaders > 0 then
    local cerrs, cwarns = PC.ChainCheck(shippedHeaders)
    local cw = {}
    for _, w in ipairs(cwarns) do cw[#cw + 1] = "chain " .. w end
    Warns(cw)
    for _, e in ipairs(cerrs) do print("ERROR chain " .. e) end
    if #cerrs > 0 then failed = failed + 1 end
end
-- the index the guide reads without loading the folders -> <addon>\Data\KnownPacks.lua
Out(mainOut .. "/Data/KnownPacks.lua", L.KnownPacks(folders, shippedHeaders))
if not toc:find("Data\\KnownPacks.lua", 1, true) then print("NOTE add 'Data\\KnownPacks.lua' to the main .toc") end
-- smart arrow connectors -> <out>\Connectors.lua (tools\connectors.lua: its own checks; --check compares)
do
    if opts.out and not opts.check then
        local dir = mainOut .. "/Routes"
        if package.config:sub(1, 1) == "\\" then dir = dir:gsub("/", "\\") end
        os.execute('mkdir "' .. dir .. '" 2>nul')
    end
    local code = PC.CC().Run({ addon = opts.addon, out = mainOut .. "/Routes/Connectors.lua", check = opts.check,
        exploits = opts.exploits })
    if code ~= 0 then failed = failed + 1 end
end
-- spawn spots (packs-src\spots\*.lua, tools\import\spots.lua) -> <out>\Spots.lua: checked, then compiled into one
-- file; --check compares
do
    local SP = assert(loadfile(toolsDir .. "/import/spots.lua"))("--lib", toolsDir)
    local files, bad = {}, false
    for _, f in ipairs(L.ListDir("packs-src/spots", "lua")) do
        local path = "packs-src/spots/" .. f
        local d, err = L.LoadData(path)
        local errs = d and SP.Check(d, path) or { path .. ": " .. tostring(err) }
        for _, e in ipairs(errs) do print("ERROR spots " .. e) end
        if #errs > 0 then bad = true else files[#files + 1] = path end
    end
    -- v0.3.1: the spot rounds (packs-src\spottours\tours.lua, tools\import\spottour.lua), checked against the spots
    local tours
    do
        local path = "packs-src/spottours/tours.lua"
        if L.ReadFile(path) then
            local ST = assert(loadfile(toolsDir .. "/import/spottour.lua"))("--lib", toolsDir)
            local d, err = L.LoadData(path)
            local data = ST.LoadSpots()
            local errs = d and ST.Check(d, data, path) or { path .. ": " .. tostring(err) }
            for _, e in ipairs(errs) do print("ERROR spot rounds " .. e) end
            if #errs > 0 then bad = true else tours = d end
        end
    end
    if bad then
        failed = failed + 1
    elseif #files > 0 then
        -- spots are per mob and map (shared by every pack), so they stay in the main addon
        Out(mainOut .. "/Routes/Spots.lua", SP.Compile(files, tours))
    end
end
-- travel table -> <out>\Travel.lua (checked first; --check compares)
if travel then
    local terrs = TR.Check(travel, assert(L.LoadData(toolsDir .. "/data/maps.lua")))
    for _, e in ipairs(terrs) do print("ERROR " .. e) end
    if #terrs > 0 then
        failed = failed + 1
    else
        Out(mainOut .. "/Routes/Travel.lua", TR.Compile(travel))
    end
    if not toc:find("Routes\\Travel.lua", 1, true) then print("NOTE add 'Routes\\Travel.lua' to the main .toc") end
    Warns(travelWarns, TravelKind)
    print(("travel: taxi node filled on %d fly / getfp step(s), %d without a flight master nearby"):format(nodesFilled, nodesMissed))
else
    print("ERROR packs-src/travel/travel.lua is missing or broken: run tools/import/travel.lua")
    failed = failed + 1
end
Warns(placesWarns)
print(("places: %d step(s) got their NPC's / trainer's / objective's spot, %d objective(s) placed in game, %d left on purpose (item-started, several classes, learn), %d objective(s) with nothing to place them by")
    :format(placesFilled, placesLiveN, placesExempt, #placesWarns))
Warns(walkWarns)
print(("walks: %d step(s) got a baked walk, %d no longer fit their leg"):format(walksFilled, #walkWarns))
-- the All-in-One Guide Data Helper's copy of the recorder (tools\data\helper-files.lua): each file copied unchanged
-- into <helper>\Shared\ (readable, the same bytes); --check fails when a copy differs from its source (drift)
do
    local H = L.LoadData(toolsDir .. "/data/helper-files.lua")
    if type(H) ~= "table" or type(H.files) ~= "table" then
        print("ERROR tools/data/helper-files.lua is missing or broken")
        failed = failed + 1
    else
        local root = Root(H.folder) .. "/Shared/"
        for _, rel in ipairs(H.files) do
            local path = rel:gsub("\\", "/")
            local text = L.ReadFile(opts.addon .. "/" .. path)
            if not text then
                print("ERROR helper: no source " .. opts.addon .. "/" .. path)
                failed = failed + 1
            else
                Out(root .. path, text)
            end
        end
    end
end
-- text style lint of the addon's own texts (tools\textlint.lua; v0.1.1): any error fails the build
local en, da = TL.LoadLocales(opts.addon)
if en then
    local lerrs = TL.LintLocale(TL.Rules(), en, da, words)
    for _, e in ipairs(lerrs) do print("ERROR locale " .. e) end
    if #lerrs > 0 then failed = failed + 1 end
end
print(string.format("build: %d built, %d unchanged, %d failed%s", built, same, failed,
    skipped > 0 and (", " .. skipped .. " not shipped yet") or ""))
if failed > 0 then os.exit(1) end
