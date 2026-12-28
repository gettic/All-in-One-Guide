-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Real doors: when you walk into a house (or out of one), the place where the game's "indoors" changes is the door. It is
-- kept in your own saved data and used by Engine\WayIn.lua from that moment on, in place of the points in
-- Data\WaysIn.lua. Only numbers are kept: continent, outside, inside. Display only: reads your own position.
--   ns.Doors.Near(continent, ax, ay, bx, by) -> { continent, n, outsideX, outsideY, insideX, insideY } | nil
--       the nearest door to the way from a (outside) to b (inside), world yards
local _, ns = ...
local Co = ns.Compat
local D = {
    EVERY = 0.15,   -- seconds between two readings
    OUT = 3,        -- yards before the door
    IN = 3,         -- yards behind it
    BEND = 1,       -- yards your way through it may bend: else a door post could be in the straight line
    STEP = 4,       -- yards between two readings: more is a jump (a portal, a lag)
    SAME = 3,       -- yards between two doors that are one
    NEAR = 10,      -- yards from the way in: that house's door
    KEEP = 30,      -- readings remembered
    MOST = 400,     -- doors remembered
    trail = {},
}
ns.Doors = D
local sqrt, floor, abs = math.sqrt, math.floor, math.abs

local function Dist(ax, ay, bx, by) return sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) end
local function Round(v) return floor(v * 10 + 0.5) / 10 end

local function All(write)
    if not ns.DB.account then return nil end
    if write then
        if ns.DB.readOnly.account then return nil end
        local m, copy = ns.DB.Module("ways", "account", 1)
        if copy then return nil end
        if type(m.doors) ~= "table" then m.doors = {} end
        return m.doors
    end
    local all = ns.DB.account.modules
    local m = type(all) == "table" and all.ways
    return type(m) == "table" and type(m.doors) == "table" and m.doors or nil
end

function D.Near(c, ax, ay, bx, by)
    local best, yards
    for _, d in ipairs(All() or {}) do
        if type(d) == "table" and d[1] == c and d[6] then
            local mx, my = (d[3] + d[5]) / 2, (d[4] + d[6]) / 2
            local far = math.min(Dist(mx, my, ax, ay), Dist(mx, my, bx, by), Dist(mx, my, (ax + bx) / 2, (ay + by) / 2))
            if far <= D.NEAR and (not yards or far < yards) then best, yards = d, far end
        end
    end
    return best
end

local function Save(c, ox, oy, ix, iy)
    local list = All(true)
    if not list then return end
    local mx, my = (ox + ix) / 2, (oy + iy) / 2
    for i, d in ipairs(list) do
        if type(d) == "table" and d[1] == c and d[6] and Dist(mx, my, (d[3] + d[5]) / 2, (d[4] + d[6]) / 2) <= D.SAME then
            -- walked through it again: the middle of all the times
            local n = math.min(d[2] or 1, 9)
            local function Mean(old, new) return Round((old * n + new) / (n + 1)) end
            d[2], d[3], d[4], d[5], d[6] = n + 1, Mean(d[3], ox), Mean(d[4], oy), Mean(d[5], ix), Mean(d[6], iy)
            if i ~= #list then
                table.remove(list, i)
                list[#list + 1] = d
            end
            return
        end
    end
    if #list >= D.MOST then table.remove(list, 1) end
    list[#list + 1] = { c, 1, Round(ox), Round(oy), Round(ix), Round(iy) }
    ns.Errors.Call("huntpath", ns.WayIn.Learned)
end

local function Forget()
    D.trail, D.at = {}, nil
end

function D.Read()
    local indoors = Co.Indoors and Co.Indoors()
    if indoors == nil or Co.OnTaxi() or Co.InInstance() or Co.Ghost() then return Forget() end
    local map, x, y = ns.Geo.Player()
    local c, wx, wy = ns.Geo.World(map, x, y)
    if not c then return Forget() end
    local trail = D.trail
    local last = trail[#trail]
    if last then
        local d = Dist(wx, wy, last[2], last[3])
        if last[1] ~= c or d > D.STEP then
            Forget()
            trail = D.trail
        elseif last[4] ~= indoors then
            -- the door is between these two readings; D.at goes on until you are clear of it
            local nx, ny = (wx + last[2]) / 2, (wy + last[3]) / 2
            D.at = nil
            for i = #trail, 1, -1 do
                if trail[i][4] == indoors then break end
                if Dist(trail[i][2], trail[i][3], nx, ny) >= D.OUT then
                    D.at = { nx, ny, trail[i][2], trail[i][3], indoors }
                    break
                end
            end
        elseif d < 0.2 then
            return
        end
    end
    trail[#trail + 1] = { c, wx, wy, indoors }
    if #trail > D.KEEP then table.remove(trail, 1) end
    local at = D.at
    if at and Dist(wx, wy, at[1], at[2]) >= D.IN then
        D.at = nil
        local ax, ay, on, straight = at[3], at[4], false, true
        for _, p in ipairs(trail) do
            on = on or p[2] == ax and p[3] == ay
            if on then
                -- yards beside the straight line through the door
                local off = abs((wx - ax) * (p[3] - ay) - (wy - ay) * (p[2] - ax)) / Dist(ax, ay, wx, wy)
                if off > D.BEND then straight = false end
            end
        end
        if not (on and straight) then return end
        if at[5] then Save(c, at[3], at[4], wx, wy) else Save(c, wx, wy, at[3], at[4]) end
    end
end

ns.Bus.On("Login", D, function()
    Co.Ticker(D.EVERY, function() ns.Errors.Call("huntpath", D.Read) end)
end, "ui", 90)
