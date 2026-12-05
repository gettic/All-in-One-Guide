-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- All-in-One Guide Data Helper: records game facts with All-in-One Guide's own recorder (the files in Shared\ are
-- copied unchanged from the guide by tools\build.lua; tools\data\helper-files.lua lists them), for players who
-- don't use the guide. This file stands in for the guide's Core\Init.lua: the namespace and the chat line only.
-- No global is made here (the guide's code global AllinOneGuide belongs to the guide).
local ADDON, ns = ...

ns.ADDON = ADDON
ns.HELPER = true                    -- the shared files check this (pages get ad=h; no flag on the guide's global)
ns.TITLE = "All-in-One Guide Data Helper"
ns.COLOR = "2fc4a8"
ns.version = "?"                    -- the .toc version at ADDON_LOADED (Helper\Helper.lua)
ns.Test = {}                        -- private test hooks (offline tests only)
ns.SelfChecks = {}                  -- the recorder's self-check (Data\Gather.lua) adds itself here

-- The guide's feature switches, cut down: a part whose calls error 3 times is switched off (Core\Errors.lua).
local off = {}
ns.Feature = {
    IsOn = function(feature) return not off[feature] end,
    Get = function(feature) return off[feature] and "errors" or "on" end,
    Set = function(feature, state) off[feature] = state ~= "on" or nil end,
}

-- The few texts the shared files may show (English only until v1.0).
ns.L = {
    ERROR_LINE = "something went wrong ({feature}). Type /aogdata for the status.",
    FEAT_GATHER = "the recording",
    FEAT_OTHER = "the addon",
}

function ns.Print(text)
    local line = "|cff" .. ns.COLOR .. ns.TITLE .. ":|r " .. tostring(text)
    local frame = rawget(_G, "DEFAULT_CHAT_FRAME")
    if type(frame) == "table" and type(frame.AddMessage) == "function" then
        frame:AddMessage(line)
    else
        print(line)
    end
end
