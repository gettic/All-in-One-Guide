-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Compiles the readable pack sources (packs-src\*.lua) into readable rows: in the guide's own Routes\ folder, or in
-- a pack addon next to it, as tools\data\pack-folders.lua says. A pack addon gets a
-- generated .toc (LoadOnDemand, depends on AllinOneGuide), LICENSE and Licenses\CREDITS.txt; plus the index
-- AllinOneGuide\Data\KnownPacks.lua. The pack checker runs first; any error stops the build. Every compiled pack
-- file must pass the T29 scan (plain data only, packlib ScanOutput). Same source, same bytes (LF line ends).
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
-- the main addon's generated files (Data\KnownPacks.lua): in the addon,
-- or with --out under <out>\AllinOneGuide\
local mainOut = opts.out and (opts.out .. "/" .. (opts.addon:match("([^/\\]+)$") or opts.addon)) or opts.addon
if #opts.files == 0 then
    for _, f in ipairs(L.ListDir("packs-src", "lua")) do opts.files[#opts.files + 1] = "packs-src/" .. f end
end

local ns = L.AddonParts(opts.addon)
local exploits = assert(L.LoadData(opts.exploits))
local words = PC.LoadWords(opts.words)
local credits = L.ReadFile(opts.addon .. "/Licenses/CREDITS.txt") or ""
local toc = L.ReadFile(opts.addon .. "/AllinOneGuide_Forever.toc") or ""

local failed, built, same, skipped = 0, 0, 0, 0
-- v0.2.5 pack folders (tools\data\pack-folders.lua): which packs ship, and in which LoadOnDemand addon
local folders = assert(L.LoadData(toolsDir .. "/data/pack-folders.lua"))
local folderOf, folderByFaction = {}, {}
-- Addon Manager v0.24.0 rules: folder AllinOneGuide_<Word>, .toc <folder>_Forever.toc (written below), tag
-- <word>-v<version> with a version that starts with a digit; the zip is <folder>-v<version>.zip (check-zip.ps1)
for _, fd in ipairs(folders) do if not fd.main then
    local word = type(fd.folder) == "string" and fd.folder:match("^AllinOneGuide_(%a+)$")
    if not word then print("ERROR pack-folders: bad folder name " .. tostring(fd.folder)) failed = failed + 1 end
    if not (type(fd.version) == "string" and fd.version:match("^%d+%.%d+%.%d+[%w%.%-]*$")) then
        print("ERROR pack-folders: " .. tostring(fd.folder) .. ": version must start with a digit (x.y.z)") failed = failed + 1
    end
    if word and fd.tag ~= word:lower() .. "-v" then
        print("ERROR pack-folders: " .. fd.folder .. ": tag must be '" .. word:lower() .. "-v'") failed = failed + 1
    end
end end
for _, fd in ipairs(folders) do
    fd.files, fd.ids = {}, {}
    if not fd.main then folderByFaction[fd.faction] = folderByFaction[fd.faction] or fd end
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
local shippedHeaders = {}   -- { id, folder, header, routes } of every pack built (KnownPacks, the chain check)
for _, f in ipairs(opts.files) do
    local pack, err = L.LoadData(f)
    if not pack then
        print("ERROR " .. f .. ": " .. tostring(err))
        failed = failed + 1
    elseif L.IsPack(pack) then
        local errs, _, routes = PC.Check(pack, { ns = ns, exploits = exploits, words = words, name = f })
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
        if fd and not fd.main and fd.faction ~= pack.faction then
            errs[#errs + 1] = f .. ": header: faction " .. tostring(pack.faction) .. " in the " .. fd.folder .. " folder"
        end
        if not fd then
            print(("SKIP %s: not in tools\\data\\pack-folders.lua yet (%d problem(s) to fix before it ships)"):format(f, #errs))
            errs = {}
            pack = nil
        end
        if pack then
            local text = L.Compile(ns, pack, routes, src)
            for _, e in ipairs(L.ScanOutput(text, (fd.folder or "AllinOneGuide") .. "/Routes/" .. outName)) do errs[#errs + 1] = "T29 " .. e end
            pack.compiled = text
        end
        for _, e in ipairs(errs) do print("ERROR " .. e) end
        if not pack then
            skipped = skipped + 1
        elseif #errs > 0 then
            failed = failed + 1
        else
            Out((fd.main and mainOut or Root(fd.folder)) .. "/Routes/" .. outName, pack.compiled)
            fd.files[#fd.files + 1] = "Routes\\" .. outName
            fd.ids[#fd.ids + 1] = pack.id
            shippedHeaders[#shippedHeaders + 1] = { id = pack.id, folder = fd.folder, header = pack, routes = routes }
            local listed = toc:find("Routes\\" .. outName, 1, true) ~= nil
            if fd.main and not listed then
                print("ERROR the main .toc doesn't list Routes\\" .. outName)
                failed = failed + 1
            elseif listed and not fd.main then
                print("ERROR the main .toc still lists Routes\\" .. outName .. ": it ships in " .. fd.folder .. " now")
                failed = failed + 1
            end
        end
    end
end
-- the pack folders: .toc (generated), LICENSE and Licenses\CREDITS.txt (copies: each zip carries its licence and credits)
local license = L.ReadFile("LICENSE")
for _, fd in ipairs(folders) do
    if #fd.files > 0 and not fd.main then
        local root = Root(fd.folder)
        Out(root .. "/" .. fd.folder .. "_Forever.toc", L.PackToc(fd, interface, fd.files, fd.ids))
        if license then Out(root .. "/LICENSE", license) end
        Out(root .. "/Licenses/CREDITS.txt", credits)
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
