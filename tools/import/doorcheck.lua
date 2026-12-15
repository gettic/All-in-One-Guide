-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Door check (B13 fix, 2026-12-13; W-23 "never into a wall, a mountain or a building with no way in"): a building's
-- door has an inside point (in its room) and an outside point. The outside point must stand just outside the door:
--   inside  never in an indoor room's outline (tools\connectors.lua checks this one on every build too);
--   past    the baked walks (packs-src\walks\) never reach it and turn more than PAST_DEG back to the inside point
--           (the arrow's line runs on past the door and hooks back in: Deathknell tir-g327-657-s, Brill tir-g611-517)
--           at MIN_HOOKS+ walks while another of the walking grid's own steps out of the same door cell would be
--           reached by none of them that way (a clear win only).
-- Read on a LOCAL copy of Shortest Path Forever's walking grid (https://github.com/cjber/shortest-path-forever,
-- GPL-3.0-or-later, by Cillian Berragan; its own decoder, tools\import\spfwalk.lua); nothing of SPF is copied, only
-- our own coordinates are kept. Only doors measured on SPF (src = "spf") with one link are looked at; an outside
-- point is only moved to a step that is open (no roof), dry, on the door cell's own floor (PAST_DZ), in no room, and
-- not a slant step past a corner of the building.
-- Run (from the repository folder; the SPF copy and its unpacked cache are arguments, never stored):
--   luajit tools/import/doorcheck.lua --spf <SPF dir> [--cache <dir>] [--fix]
--   default: FAIL lines and exit 1 when a door can be fixed; --fix: writes the moved outside points into
--   packs-src\connectors\*.lua (then tools\build.ps1, then tools\import\walkbake.lua, then this check again).
local args = { ... }
local toolsDir = (arg and arg[0] and arg[0]:match("^(.*)[/\\]import[/\\][^/\\]+$")) or "tools"
local repo = toolsDir .. "/.."
local opts = {}
do
    local i = 1
    while i <= #args do
        local a = args[i]
        if a == "--spf" or a == "--cache" then opts[a:sub(3)] = args[i + 1] i = i + 2
        elseif a == "--fix" then opts.fix = true i = i + 1
        else error("doorcheck: unknown argument " .. tostring(a)) end
    end
end
local PAST_DEG, PAST_DZ, MIN_HOOKS = 100, 3, 2
-- outside points kept where they are on purpose, one reason each (checked by a rebake, never guessed)
local KEEP = {
    ["dm-g287-695-out"] = "Anvilmar, Coldridge Valley: the other step (28.75,69.70) left 7 legs out of the building with "
        .. "no walk at all (walkbake 2026-12-13)",
    ["eln-g347-839-out"] = "Stonefield farm, Elwynn: the house's door cell opens west, south and north; moved west "
        .. "(34.49,84.29) a player from the east walked 78 yd where SPF's best is 46 (routing_start_rooms eln-ti-111, "
        .. "ticket 20261213-103430-c74b); kept south-east for both sides (2 baked walks hook back)",
}

local function Exists(path) local fh = io.open(path, "rb") if fh then fh:close() return true end return false end
if not opts.spf or not Exists(opts.spf .. "/Routing/PathGrid.lua") then
    print("doorcheck: SPF copy not found (--spf <Shortest Path Forever folder>): nothing checked")
    os.exit(0)
end
local version = "?"
do
    local fh = io.open(opts.spf .. "/ShortestPathForever.toc", "rb")
    if fh then version = fh:read("*a"):match("## Version:%s*(%S+)") or "?" fh:close() end
end
opts.cache = opts.cache or ((os.getenv("LOCALAPPDATA") or ".") .. "/AllinOneGuide/spf-cache/" .. version)

local CC = assert(loadfile(toolsDir .. "/connectors.lua"))("--lib", toolsDir)
local SW = assert(loadfile(toolsDir .. "/import/spfwalk.lua"))()
local W, err = SW.Open({ spf = opts.spf, cache = opts.cache })
if not W then print("doorcheck: " .. tostring(err)) os.exit(1) end
local zr = assert(CC.LoadData(toolsDir .. "/data/zoneregions.lua"))
local list = CC.LoadAll(repo .. "/packs-src/connectors")
local walks = CC.LoadWalks(repo .. "/packs-src/walks")

local nodes, rooms = {}, {}
for _, data in ipairs(list) do
    for _, c in ipairs(data.connectors or {}) do nodes[c.id] = c end
    for _, r in ipairs(data.rooms or {}) do rooms[r.id] = r end
end
local function InPoly(poly, x, y)
    local inside, j = false, #poly
    for i = 1, #poly do
        local xi, yi, xj, yj = poly[i][1], poly[i][2], poly[j][1], poly[j][2]
        if (yi > y) ~= (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi then inside = not inside end
        j = i
    end
    return inside
end
local function AnyRoom(m, x, y)
    for _, r in pairs(rooms) do
        if r.map == m and r.indoor and not r.grid and type(r.poly) == "table" and #r.poly >= 3 and InPoly(r.poly, x, y) then return r.id end
    end
end
local function Yd(m, x, y)
    local z = zr[m]
    if not z then return x, y end
    return x * (z.maxY - z.minY) / 100, y * (z.maxX - z.minX) / 100
end
local function Turn(m, a, b, c)
    local ax, ay = Yd(m, a[1], a[2])
    local bx, by = Yd(m, b[1], b[2])
    local cx, cy = Yd(m, c[1], c[2])
    local ux, uy, vx, vy = bx - ax, by - ay, cx - bx, cy - by
    local lu, lv = math.sqrt(ux * ux + uy * uy), math.sqrt(vx * vx + vy * vy)
    if lu < 1 or lv < 1 then return 0 end
    return math.deg(math.acos(math.max(-1, math.min(1, (ux * vx + uy * vy) / (lu * lv)))))
end

-- the SPF doors (inside point in an indoor room, one outside point) and the walks' points next to each outside point
local doors = {}
local ids = {}
for id in pairs(nodes) do ids[#ids + 1] = id end
table.sort(ids)
for _, id in ipairs(ids) do
    local c = nodes[id]
    local r = c.kind == "door" and c.inside and rooms[c.inside]
    if r and r.indoor and not r.grid and c.src == "spf" and #(c.link or {}) == 1 then
        local l = c.link[1]
        local o = nodes[type(l) == "table" and (l[1] or l.id) or l]
        if o and o.inside == nil and o.src == "spf" and o.kind == "door" and #(o.link or {}) == 1 and o.map == c.map then
            doors[#doors + 1] = { i = c, o = o, r = r, near = {} }
        end
    end
end
for _, w in ipairs(walks) do
    for k = 2, #w.pts - 1 do
        local p = w.pts[k]
        for _, d in ipairs(doors) do
            if d.o.map == w.map and math.abs(d.o.x - p[1]) < 0.015 and math.abs(d.o.y - p[2]) < 0.015 then
                for _, nb in ipairs({ w.pts[k - 1], w.pts[k + 1] }) do
                    if not InPoly(d.r.poly, nb[1], nb[2]) then d.near[#d.near + 1] = nb end
                end
            end
        end
    end
end
local function Score(d, x, y)
    local hooks, sum = 0, 0
    for _, nb in ipairs(d.near) do
        local t = Turn(d.o.map, nb, { x, y }, { d.i.x, d.i.y })
        if t > PAST_DEG then hooks = hooks + 1 end
        sum = sum + t
    end
    return hooks, sum
end

local fails, moves, buf, notes = {}, {}, {}, 0
for _, d in ipairs(doors) do
    local h0 = Score(d, d.o.x, d.o.y)
    if h0 > 0 and KEEP[d.o.id] then
        notes = notes + 1
    elseif h0 > 0 then
        local m = d.i.map
        local wx, wy, cont = W:ToWorld(m, d.i.x, d.i.y)
        local st = wx and W:State(cont)
        local a = st and W:Snap(st, wx, wy, d.i.z)
        local best
        if a then
            local z0 = st.z[a.k][a.n + 1]
            -- (2026-12-13, round 2) the outside point now a straight step out of the door cell (same row or column as
            -- the inside point): never moved to a slant one - a slant step out of a doorway brushes the wall beside it
            -- (routing_start_rooms nar-acc-752: Camp Narache's tent mul-g438-769 moved E -> SE, the player from the
            -- west pressed the tent wall 668 reads; dks-acc-986 Auberdine dks-g393-438 the same)
            local function Slant(x, y) return math.abs(x - d.i.x) > 0.02 and math.abs(y - d.i.y) > 0.02 end
            local nowStraight = not Slant(d.o.x, d.o.y)
            for q = 1, W:Steps(st, a.k, a.n, buf) do
                local s = buf[q]
                local z = st.z[s[1]][s[2] + 1]
                if math.abs(z - z0) <= PAST_DZ and not W:Wet(st, s[1], s[2]) and W:Roofed(st, s[1], s[2]) == false then
                    local bx, by = W:NodeWorld(st, s[1], s[2])
                    local x, y = W:ToMap(m, bx, by)
                    x, y = math.floor(x * 100 + 0.5) / 100, math.floor(y * 100 + 0.5) / 100
                    local slant = s[3] ~= 0 and s[4] ~= 0
                    local cut = slant and (InPoly(d.r.poly, x, d.i.y) or InPoly(d.r.poly, d.i.x, y))
                    if not AnyRoom(m, x, y) and not cut and not (slant and nowStraight) then
                        local h, sm = Score(d, x, y)
                        -- (fewest hooks; then a straight step before a slant one; then the smallest turns)
                        local better = not best or h < best.h or (h == best.h and best.slant and not slant)
                            or (h == best.h and best.slant == slant and sm < best.s)
                        if better then best = { x = x, y = y, h = h, s = sm, slant = slant } end
                    end
                end
            end
        end
        -- (a clear win only: the other step is guessed with the walks baked for this one, and a rebake for the other
        -- one comes round from another side - drt-g429-692 flipped between two steps on every rebake, 2026-12-13)
        if best and best.h == 0 and h0 >= MIN_HOOKS then
            fails[#fails + 1] = ("FAIL %s: the outside point %.2f,%.2f lies past the door (%d of %d walks hook back); SPF's step "
                .. "%.2f,%.2f out of the same door cell: %d"):format(d.o.id, d.o.x, d.o.y, h0, #d.near, best.x, best.y, best.h)
            moves[d.o.id] = best
        else
            notes = notes + 1
        end
    end
end
for _, f in ipairs(fails) do print(f) end

if opts.fix and next(moves) then
    local dir = repo .. "/packs-src/connectors"
    local p = io.popen('dir /b "' .. dir:gsub("/", "\\") .. '\\*.lua" 2>nul')
    for f in p:lines() do
        f = f:gsub("\r", "")
        local path = dir .. "/" .. f
        local fh = assert(io.open(path, "rb"))
        local text = fh:read("*a")
        fh:close()
        local changed = false
        for id, mv in pairs(moves) do
            local s, e = text:find('{ id = "' .. id:gsub("%-", "%%-") .. '",[^\n]*')
            if s then
                local line = text:sub(s, e)
                local nl, n = line:gsub("x = [%d%.]+, y = [%d%.]+", ("x = %.2f, y = %.2f"):format(mv.x, mv.y), 1)
                if n == 1 then
                    text = text:sub(1, s - 1) .. nl .. text:sub(e + 1)
                    changed = true
                    moves[id] = nil
                end
            end
        end
        if changed then
            local out = assert(io.open(path, "wb"))
            out:write(text)
            out:close()
            print("doorcheck: moved outside points in " .. f)
        end
    end
    p:close()
end
print(("doorcheck: %d SPF doors, %d past their door, %d with walks that still hook back (no clear better step)%s"):format(#doors,
    #fails, notes, opts.fix and " (fixed: rebuild, rebake, check again)" or ""))
os.exit((#fails > 0 and not opts.fix) and 1 or 0)
