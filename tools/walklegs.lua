-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The walking legs of a route (v0.3.1 P1, smart arrow walks): which step the player walks from to reach each step.
-- Shared by tools\import\walkbake.lua (which bakes a walk per leg) and the build (which checks a baked walk still
-- fits its two step spots). Pure data rules, no game data:
--   * a leg ends at every step with a spot (map, x, y) except fly / hearth steps (their spot is where you land)
--   * it starts at the last "main" step with a spot before it; class / race steps (cond with class= / race=) get a
--     leg from the last main step but never start one
--   * fly / hearth: the next leg starts at their spot (the landing); no spot = no next leg
--   * ride (boat, zeppelin, tram): the leg into it is the walk to the dock; after it there is no next leg
-- Steps use x / y in percent (as in packs-src); pass pct = false when they are 0-1 (decoded rows).
-- Use: local WL = assert(loadfile(toolsDir .. "/walklegs.lua"))()
local WL = {}

local function Side(s)
    local c = type(s.cond) == "string" and s.cond or ""
    return c:find("class=", 1, true) ~= nil or c:find("race=", 1, true) ~= nil
end
WL.Side = Side

local function Spot(s, pct)
    if type(s.map) ~= "number" or type(s.x) ~= "number" or type(s.y) ~= "number" then return nil end
    if pct == false then return { s.map, s.x * 100, s.y * 100 } end
    return { s.map, s.x, s.y }
end
WL.Spot = Spot

-- `lands` (v0.3.1 P3): "map/x/y" in percent, where a step without a walk takes you (a class teleport). The next leg
-- starts there; on a class / race step the side steps after it chain on from it until the next main step.
local function Lands(s)
    if type(s.lands) ~= "string" then return nil end
    local m, x, y = s.lands:match("^(%d+)/([%d%.]+)/([%d%.]+)$")
    if not m then return nil end
    return { tonumber(m), tonumber(x), tonumber(y) }
end
WL.Lands = Lands

-- Returns { { to = step index, from = step index, a = { map, x%, y% }, b = { map, x%, y% } }, ... }
function WL.Legs(steps, pct)
    local legs, origin, sideOrigin = {}, nil, nil
    for i, s in ipairs(steps or {}) do
        local side, spot, lands = Side(s), Spot(s, pct), Lands(s)
        if lands then
            if side then sideOrigin = { i = i, spot = lands } else origin, sideOrigin = { i = i, spot = lands }, nil end
        elseif s.type == "fly" or s.type == "hearth" then
            if not side then
                origin, sideOrigin = spot and { i = i, spot = spot } or nil, nil
            else
                -- a class / race flight or hearth: the side steps after it start at its landing (no spot: no leg),
                -- never back where the player took off
                sideOrigin = { i = i, spot = spot }
            end
        elseif spot then
            local o = (side and sideOrigin) or origin
            if o and o.spot then legs[#legs + 1] = { to = i, from = o.i, a = o.spot, b = spot } end
            if not side then
                sideOrigin = nil
                if s.type == "ride" then origin = nil else origin = { i = i, spot = spot } end
            elseif sideOrigin then
                sideOrigin = { i = i, spot = spot }
            end
        end
    end
    return legs
end

-- Same spot (2 decimals of a percent, as the walks files store them)?
function WL.Same(p, q)
    if type(p) ~= "table" or type(q) ~= "table" then return false end
    return p[1] == q[1] and math.abs(p[2] - q[2]) < 0.006 and math.abs(p[3] - q[3]) < 0.006
end

return WL
