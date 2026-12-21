-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Walking NPCs (B20, the user on beta.10: "on step 36, the player is never told that the quest giver can walk
-- around. It just leads to one point and he's not there. No info that he's on a track"). A step whose NPC (the quest
-- giver of an accept, the one you hand in to, the step's npc / target) walks a track that passes the step's spot
-- (Data\Walkers.lua, QuestieDB walk paths) gets:
--   * a line under the step: "The quest giver walks a track: the arrow follows it" (UI\Window.lua SubLines);
--   * the track as the step's hunt path (Engine\HuntPath.lua): once you are at the step's spot or on the track, the
--     arrow leads along it (an open path that turns round at its ends), never to one fixed point only.
-- Display only: static data and your own position; never the NPC's live position, a unit, nameplate or target.
--   ns.Walkers.Track(step) -> { pts = { { x, y } ... 0-1 }, open, r, npc } | nil      .Line(step) -> text | nil
local _, ns = ...
local W = { NEAR = 60, FAR = 40, R = 12, MAXPTS = 40, cache = {} }
ns.Walkers = W

local sqrt = math.sqrt
local function Num(v) return type(v) == "number" and v == v end

-- the step's NPCs that may walk, in order
local function Npcs(t)
    local out = {}
    local function Add(v) if Num(v) and v > 0 then out[#out + 1] = v end end
    Add(t.npc)
    Add(t.targetNpc)
    local g = Num(t.quest) and type(ns.QuestGivers) == "table" and ns.QuestGivers[t.quest]
    if type(g) == "table" then
        if t.type == "accept" then Add(g[1]) end
        if t.type == "turnin" then Add(g[2]) end
    end
    return out
end

local function Yd(map, ax, ay, bx, by)
    local ca, wax, way = ns.Geo.World(map, ax, ay)
    local cb, wbx, wby = ns.Geo.World(map, bx, by)
    if not (ca and cb) or ca ~= cb then return nil end
    return sqrt((wbx - wax) ^ 2 + (wby - way) ^ 2)
end

local function Decode(text)
    local pts = {}
    for x, y in text:gmatch("(%d+),(%d+)") do pts[#pts + 1] = { x = tonumber(x) / 1000, y = tonumber(y) / 1000 } end
    return pts
end

local function Find(t)
    if not (Num(t.map) and Num(t.x) and Num(t.y)) or type(ns.WalkerPaths) ~= "table" then return nil end
    for _, npc in ipairs(Npcs(t)) do
        local all = ns.WalkerPaths[npc]
        if type(all) == "string" then
            for part in all:gmatch("[^|]+") do
                local m, list = part:match("^(%d+):(.+)$")
                if tonumber(m) == t.map then
                    local pts = Decode(list)
                    local near, far = nil, 0
                    for _, p in ipairs(pts) do
                        local d = Yd(t.map, t.x, t.y, p.x, p.y)
                        if d then
                            if not near or d < near then near = d end
                            if d > far then far = d end
                        end
                    end
                    if near and near <= W.NEAR and far >= W.FAR and #pts >= 2 then
                        -- at most MAXPTS points, spread evenly; an open track needs 3 points for the hunt path
                        if #pts > W.MAXPTS then
                            local keep = {}
                            for k = 1, W.MAXPTS do keep[k] = pts[math.floor((k - 1) * (#pts - 1) / (W.MAXPTS - 1)) + 1] end
                            pts = keep
                        end
                        if #pts == 2 then
                            pts = { pts[1], { x = (pts[1].x + pts[2].x) / 2, y = (pts[1].y + pts[2].y) / 2 }, pts[2] }
                        end
                        local a, b = pts[1], pts[#pts]
                        local closed = (Yd(t.map, a.x, a.y, b.x, b.y) or math.huge) <= W.R
                        if closed then table.remove(pts) end
                        if #pts >= 3 then return { pts = pts, open = not closed, r = W.R, npc = npc } end
                    end
                end
            end
        end
    end
    return nil
end

-- The step's walking track, or nil (cached per step and spot).
function W.Track(t)
    if type(t) ~= "table" or not ns.Geo then return nil end
    local key = ("%s:%s:%s:%s"):format(tostring(t.id), tostring(t.map), tostring(t.x), tostring(t.y))
    local hit = W.cache[key]
    if hit == nil then
        local ok, tr = pcall(Find, t)
        hit = ok and tr or false
        W.cache[key] = hit
    end
    return hit or nil
end

-- The line under the step, or nil.
function W.Line(t)
    local tr = W.Track(t)
    if not tr then return nil end
    -- (B20 camps) a track all in camps isn't followed (HuntPath.SafeTrack): no line saying it is
    if ns.Hunt and ns.Hunt.SafeTrack and not ns.Hunt.SafeTrack(t, tr) then return nil end
    local L = ns.L
    local who = (t.type == "accept" and L.WALKER_GIVER) or (t.type == "turnin" and L.WALKER_ENDER) or L.WALKER_NPC
    return ns.U.Fill(L.WALKER_LINE, { who = who })
end
