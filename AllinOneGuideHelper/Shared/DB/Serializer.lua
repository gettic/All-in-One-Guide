-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The one serializer for every string that can leave the PC (status line, error copy text; the report
-- string from v0.2). Each kind has an allowlist of fields; anything else is refused. Values are plain
-- numbers, booleans or short strings; "|", ";", "=" and line breaks are escaped. It never reads saves.
local _, ns = ...
local Ser = {}
ns.Serializer = Ser

Ser.kinds = {
    status = { "v", "client", "st", "on", "off", "safe", "ro", "err", "login", "mem" },
    -- v0.2 M5: the report string "AOGR2..." (Data\Report.lua reads it).
    -- Fields: report id, addon version, client line, self-test line, language, type (about), pack / pack
    -- version / format / route, step id / step hash / include path, quest state, condition result, level,
    -- XP %, faction, race, class, Hardcore, map / x / y / radius / distance, location removed, NPC id
    -- (evidence), knownIssue, other addons, last 3 steps, engine lines, note. Never a name.
    -- Better reports (2026-11-27): step state / type / place / detour / goals shown / seconds on it, the step
    -- quest's objectives and pre-quests, spec (no realm: the report worker drops it), player state, route settings,
    -- facing, the arrow (target, hidden, via, yards, bearing), target NPC dead, quest log count and ids, items.
    R2 = { "rid", "v", "c", "st", "lang", "ab", "pk", "pv", "fv", "rt", "sid", "sh", "inc", "ss", "ty", "pos", "dt",
        "bg", "ts", "qs", "qo", "pre", "cnd", "lv", "xp", "fa", "ra", "cl", "sp", "hc", "ps", "set", "map", "x",
        "y", "r", "d", "fc", "aw", "ah", "av", "ay", "br", "noloc", "npc", "nd", "ki", "cf", "ql", "qi", "it", "l3",
        "eng", "note" },
    -- v0.2 M6: the dev recorder export "AOGREC1 ..." (Dev\Recorder.lua; tools\recmerge.lua reads it).
    -- Header: h=1, addon version, client line, records on this page, page "i/n". Records: kind, quest,
    -- NPC id, object id, instance id, start item, map, x / y (0-100), sightings, item ids. Never a name.
    REC1 = { "h", "v", "c", "cnt", "pg", "k", "q", "npc", "obj", "ins", "from", "m", "x", "y", "n", "it" },
    -- v0.3 game data pages "AOGD1 ..." (Data\Gather.lua; the Addon Manager and tools\recmerge.lua read them).
    -- Header: page id (random, new per page), h=1, addon version, client build, faction A / H, class token, record
    -- count. Records: ids, map / x / y / cell, counts, XP / money gains, levels, seconds, lists of ids. Never a name.
    -- (data helper) `ad` = which addon recorded the page, header only: "h" = the All-in-One
    -- Guide Data Helper (missing = the guide); right after h=1 (the Addon Manager's page rule starts "rid=..;h=1;")
    D1 = { "rid", "h", "ad", "v", "b", "fac", "cls", "race", "realm", "loc", "day", "cnt", "k", "q", "npc", "obj", "ins", "from", "m", "x", "y", "c", "n",
        "xp", "mo", "pl", "ql", "it", "loot", "got", "cu", "sh", "gray", "cloth", "herb", "ore", "pk", "s", "t", "fn", "tn",
        "sec", "lo", "hi", "cl", "fa", "gain", "sp", "sk", "lv", "dif", "tries", "ups", "sv", "rc", "sup", "min", "boss", "qs",
        "pz", "pn", "dd", "gs", "gx", "rt", "gph",
        -- rev 6 (Data\GatherMore.lua)
        "e", "st", "skp", "und", "nd", "bk", "spc", "ns", "hs", "fl", "wk", "hr", "mt", "sw", "ft", "dev", "pct", "rd", "kv",
        "ms", "rf", "uk", "on", "fe", "msg", "at", "stk", "tt", "nq", "oi", "why", "ch", "sz", "ct", "cf", "ml", "hc", "cn", "cb",
        "eq", "stt", "am", "qcu", "vcu", "dcu", "mcu", "gv", "sks",
        -- rev 7 (kind react): reaction bucket, you can attack it, it can attack you, your PvP flag, it attacked first
        "re", "ca", "ea", "pv", "af",
        -- rev 8 (data gaps; Data\GatherWorld.lua, Data\GatherFacts.lua): packed lists (ed edges, cs cells, its items,
        -- sps spell ids, rg reagents, tnd talent nodes), 0.5 % cells (pa, pb), height band zb (rev 9:
        -- no longer written, kept for old saved records), fall drop dz, maps / instances
        -- (ma, mb, ia, ib), seconds (wt), hops, bands (db distance, ps pack, sb speed), offer lists (av, ac), quest tags
        -- (tg, el, gz, rp, fq), objectives (ot), quests accepted since (aq), encounter / order (en, od), service type (ty),
        -- learned id (lid), output qty (iq), talents (tr, pt, nn, rk), currency (cy), instance entries (ni), vignette /
        -- area POI / holiday ids (vi, vt, ap, ev), battleground (wn, hon), death cause (dc), header: reset hours (rsd, rsw)
        "ed", "cs", "its", "sps", "rg", "tnd", "pa", "pb", "zb", "dz", "ma", "mb", "ia", "ib", "wt", "hp", "db", "ps", "sb",
        "av", "ac", "tg", "el", "gz", "rp", "fq", "ot", "aq", "en", "od", "ty", "lid", "iq", "tr", "pt", "nn", "rk", "cy",
        "ni", "vi", "vt", "ap", "ev", "wn", "hon", "dc", "rsd", "rsw",
        -- (2026-12-07, real-player arrow checks N1) indoors bit of an NPC reach spot (1 indoors / 0 outdoors)
        "inb", "ck" },
}
-- kinds whose values are escaped strictly: every byte outside a small plain set becomes %XX (non-ASCII,
-- line breaks, separators), so the string survives any paste
Ser.strict = { R2 = true, REC1 = true, D1 = true }

local function Escape(v)
    local s = tostring(v)
    s = s:gsub("%%", "%%25"):gsub("|", "%%7C"):gsub(";", "%%3B"):gsub("=", "%%3D"):gsub("[\r\n]", " ")
    return s
end
Ser.Escape = Escape

local function StrictEscape(v)
    return (tostring(v):gsub("[^%w %.,:_/%+%(%)'!%?%-]", function(c) return ("%%%02X"):format(c:byte()) end))
end
Ser.StrictEscape = StrictEscape

-- fields = { key = value, ... }; returns "AOG<kind> k=v;k=v" in the allowlist's order.
function Ser.Build(kind, fields)
    local allow = Ser.kinds[kind]
    if not allow then error("serializer: unknown kind " .. tostring(kind), 2) end
    local allowed = {}
    for _, k in ipairs(allow) do allowed[k] = true end
    for k in pairs(fields) do
        if not allowed[k] then error("serializer: field " .. tostring(k) .. " is not allowed in " .. kind, 2) end
    end
    local parts = {}
    for _, k in ipairs(allow) do
        local v = fields[k]
        if v ~= nil then
            local t = type(v)
            if t ~= "string" and t ~= "number" and t ~= "boolean" then
                error("serializer: field " .. k .. " must be plain, got " .. t, 2)
            end
            if t == "boolean" then v = v and 1 or 0 end
            parts[#parts + 1] = k .. "=" .. (Ser.strict[kind] and StrictEscape(v) or Escape(v))
        end
    end
    return "AOG" .. kind .. " " .. table.concat(parts, ";")
end
