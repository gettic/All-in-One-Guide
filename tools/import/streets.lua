-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- City street lines (round 13): a connector room with `openRoofs` (Stormwind) may list its open ways as `streets`
-- (packs-src\connectors\*.lua, FORMAT.md section 8): lines of { x, y, z } points in map percent. Shortest Path
-- Forever's ceiling data puts a roof over most of Stormwind's streets (and its houses alike), so a roof there can't
-- tell a street from a house; these lines can. A walkable spot within ST.HALF yd of a line (sideways) and ST.DZ yd of
-- its height there is a street. Build-time only (the walk map bake and the offline judge); not in the addon.
--   local ST = dofile("tools/import/streets.lua")
--   local S = ST.Load(W, list)            -- list = CC.LoadAll(dir); W = spfwalk state (W:ToWorld)
--   ST.On(S, cont, wx, wy, z) -> true when on a street
local ST = {}
ST.HALF = 6     -- yd each side of a line: the middle of a street, never into the houses along it
ST.DZ = 6       -- yd up or down from the line's height (not an upper floor over it, not the canal under it)
ST.CELL = 16    -- hash cell (yd)

function ST.Load(W, list)
    local S = { conts = {}, lines = 0 }
    for _, data in ipairs(list or {}) do
        for _, r in ipairs(data.rooms or {}) do
            if r.openRoofs and type(r.streets) == "table" then
                for _, line in ipairs(r.streets) do
                    S.lines = S.lines + 1
                    local prev
                    for _, p in ipairs(line) do
                        local wx, wy, c = W:ToWorld(r.map, p[1], p[2])
                        if wx then
                            local cur = { wx, wy, p[3] }
                            if prev and prev.c == c then
                                local seg = { prev[1], prev[2], prev[3], cur[1], cur[2], cur[3] }
                                local H = S.conts[c] or {}
                                S.conts[c] = H
                                local x0 = math.floor((math.min(seg[1], seg[4]) - ST.HALF) / ST.CELL)
                                local x1 = math.floor((math.max(seg[1], seg[4]) + ST.HALF) / ST.CELL)
                                local y0 = math.floor((math.min(seg[2], seg[5]) - ST.HALF) / ST.CELL)
                                local y1 = math.floor((math.max(seg[2], seg[5]) + ST.HALF) / ST.CELL)
                                for gx = x0, x1 do
                                    for gy = y0, y1 do
                                        local k = gx * 100000 + gy
                                        H[k] = H[k] or {}
                                        H[k][#H[k] + 1] = seg
                                    end
                                end
                            end
                            cur.c = c
                            prev = cur
                        end
                    end
                end
            end
        end
    end
    return S
end

function ST.On(S, cont, wx, wy, z)
    local H = S and S.conts[cont]
    if not H then return false end
    local list = H[math.floor(wx / ST.CELL) * 100000 + math.floor(wy / ST.CELL)]
    if not list then return false end
    for _, s in ipairs(list) do
        local dx, dy = s[4] - s[1], s[5] - s[2]
        local L = dx * dx + dy * dy
        local t = L > 0 and math.max(0, math.min(1, ((wx - s[1]) * dx + (wy - s[2]) * dy) / L)) or 0
        local px, py = s[1] + t * dx - wx, s[2] + t * dy - wy
        if px * px + py * py <= ST.HALF * ST.HALF and math.abs(s[3] + t * (s[6] - s[3]) - z) <= ST.DZ then return true end
    end
    return false
end

return ST
