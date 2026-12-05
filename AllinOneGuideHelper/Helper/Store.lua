-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The helper's save and its one switch, standing in for the guide's DB\DB.lua, DB\Settings.lua and Core\Slash.lua
-- with the same calls the shared recorder uses (ns.DB.Module / account / char / readOnly, ns.Settings.Get / Set /
-- schema, ns.Slash.Add). The save: AllinOneGuideHelperDB = { layout = 1, off = true|nil, modules = { gather = {...} } }:
-- the recorder's pages sit at modules.gather.pages, the same place as in the guide's save, so the Addon Manager reads
-- both the same way. Nothing in it is ever thrown away: a broken part is kept aside (_bad...), a newer layout is
-- only read.
local _, ns = ...
local LAYOUT = 1

local DB = { readOnly = { account = false, char = false }, account = nil, char = { modules = {} } }
ns.DB = DB

-- At ADDON_LOADED: our SavedVariables (a missing one starts empty; anything odd is kept aside, never dropped).
function DB.Init()
    local sv = rawget(_G, "AllinOneGuideHelperDB")
    if sv ~= nil and type(sv) ~= "table" then sv = { _bad = sv } end
    sv = sv or {}
    if type(sv.modules) ~= "table" then
        if sv.modules ~= nil then sv._badModules = sv.modules end
        sv.modules = {}
    end
    local layout = tonumber(sv.layout)
    if layout and layout > LAYOUT then
        DB.readOnly.account = true          -- saved by a newer helper: read only, nothing recorded or changed
    else
        sv.layout = LAYOUT
    end
    if sv.off ~= nil and sv.off ~= true then sv.off = nil end
    AllinOneGuideHelperDB = sv
    DB.account = sv
    return sv
end

-- Like the guide's DB.Module: the module table (made when missing; a non-table kept aside). The character scope is
-- in memory only (the helper keeps no per-character save; the shared Data\Taxi.lua and GameState.lua ask for it).
function DB.Module(name, scope, schemaVersion)
    local root = scope == "char" and DB.char or DB.account
    local t = root.modules[name]
    if type(t) ~= "table" then
        if t ~= nil then root.modules["_bad_" .. name] = t end
        t = {}
        root.modules[name] = t
    end
    local v = tonumber(t.schemaVersion) or 0
    if v > schemaVersion then return ns.U.Copy(t), true end
    if v < schemaVersion then t.schemaVersion = schemaVersion end
    return t, false
end

-- ------------------------------------------------------------------ the one setting: "Don't record"
-- gatherData = recording on (default on: the user's standing decision, no notice); stored as `off = true`.
local Settings = { schema = {} }
ns.Settings = Settings

function Settings.Get(key)
    if key ~= "gatherData" then return nil end
    local sv = DB.account
    return not (type(sv) == "table" and sv.off == true)
end

function Settings.Set(key, value)
    local sv = DB.account
    if key ~= "gatherData" or type(sv) ~= "table" or DB.readOnly.account then return false end
    sv.off = (value == false) or nil
    ns.Bus.Fire("SettingsChanged", key, value == true)
    return true
end

-- ------------------------------------------------------------------ /aogdata
-- The shared recorder adds its own sub command ("data": the guide's info page, which the helper doesn't have); the
-- helper's own commands are set in Helper\Helper.lua. SLASH_AOGDATA1 is the helper's only slash name.
local Slash = { list = {} }
ns.Slash = Slash
function Slash.Add(name, fn) Slash.list[name] = fn end
