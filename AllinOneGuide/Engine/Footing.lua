-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Which floor you are on (2026-12-15, the new arrow; written from our own design notes). The
-- game gives an addon no height, so this keeps the list of surfaces you could be on and crosses off those you can't
-- have walked to. Inputs: your own map position, the indoors flag (it only orders the list), who you talk to and the
-- walking map.
--   ns.Footing.See(M, wx, wy, indoors) -> list of spots, the likeliest first (M = ns.Ground.Open(cont))
--   .Bump(dx, dy) -> true when running into something showed another floor
--   .Talk(npc) -> true when a person's window told the floor
--   .sure = one surface left   .turn = goes up when the list was thrown away and begun again   .Forget()
local _, ns = ...
local F = {
    JUMP = 30,     -- yards between two reads: no walk (hearth, portal, landing), begin again
    SLACK = 1,     -- steps more than the cells you moved, for a way round a pillar or up a stair
    SAVE_YD = 12,  -- a saved floor counts only this near where it was saved
    SAVE_S = 5,    -- ... and is saved only when the arrow looked this many seconds before you left the game
    FLAG = 100, STEP_FLAG = 8,   -- doubt when the indoors flag says otherwise: at the start, and per cell on the way
    ROUND = 10,    -- doubt for each step more than the cells you moved
    BACK = 5,      -- doubt for a floor only its own step back to yours tells of (a stair beside the level floor)
    UP = 5,        -- doubt for a floor above the land reached over a map stair step the arrow didn't lead you over
    BUMP = 40,     -- doubt when something holds you where this surface goes on
    HELD_S = 20, HELD_YD = 12,   -- held twice within this time and this near: the list may be wrong altogether
    EDGE = 1.5,    -- yards over the line into a cell your floor has no step into: you still stand on your floor
    EDGE_S = 2,    -- ... for this many seconds at most
    CLIP = 2.5,    -- yards round the corner of four cells: a cell only touched there on a slanted step past it
    SETTLE = 15,   -- doubt the likeliest floor leads the next one by: the walk told which floor you are on
    list = {}, doubt = {}, back = {}, sure = false, turn = 0,
}
ns.Footing = F

local abs, max, min, floor = math.abs, math.max, math.min, math.floor

function F.Forget()
    F.list, F.doubt, F.sure, F.M, F.gx, F.saved, F.by, F.back, F.open = {}, {}, false, nil, nil, nil, nil, {}, nil
    F.held = nil
end

-- (B26, arrow builder 2026-12-19) .open: a guess begun afresh under a roof, nothing walked yet, more than one floor
-- possible. The game's indoors flag can't tell the floors of a house apart, so the likeliest one is only a guess: it
-- stays open until a step, a bump or a window shows which floor you are on (Lead: no "You're there" while it is).
-- F.Settled() = sure, or the likeliest floor clearly ahead of the next one.
function F.Settled()
    if F.sure then return true end
    local top = F.list[1]
    if not top then return true end
    for i = 2, #F.list do
        local spot = F.list[i]
        if not F.back[spot] then return F.doubt[spot] - F.doubt[top] >= F.SETTLE end
    end
    return true
end
local function Close()
    if F.open and F.Settled() then F.open = nil end
end
local function Now() local Co = ns.Compat return Co and Co.Now and Co.Now() or 0 end

-- every surface at your spot
local function All(M, wx, wy)
    local G = ns.Ground
    local gx, gy = G.Near(M, wx, wy, 1)
    local out = {}
    if gx then for l = 0, G.Count(M, gx, gy) - 1 do out[#out + 1] = G.Spot(M, gx, gy, l) end end
    return out
end

-- doubt[spot] = how unlikely a surface is; it goes with you from cell to cell. Likeliest first.
local function Sort(list, doubt)
    table.sort(list, function(a, b)
        if doubt[a] ~= doubt[b] then return doubt[a] < doubt[b] end
        return a < b
    end)
end
-- nothing known yet: the land itself before the rest, dry before wet, and what the indoors flag says
local function First(M, list, indoors)
    local G, doubt = ns.Ground, {}
    for _, spot in ipairs(list) do
        local gx, gy, l = G.Split(M, spot)
        local kind = G.Kind(M, spot)
        local d = l == G.Main(M, gx, gy) and 0 or 1 + l
        if kind == G.WATER then d = d + 10 end
        if indoors ~= nil and (kind == G.ROOF) ~= indoors then d = d + F.FLAG end
        doubt[spot] = d
    end
    Sort(list, doubt)
    return doubt
end

-- the surfaces of cell (gx, gy) that can be walked to from one surface within `steps` steps. The straightest way
-- there decides: a longer one round to another floor counts only when there is none.
local ways = { up = {} }
local function Walked(M, from, gx, gy, steps)
    local G = ns.Ground
    local seen, edge, hit, up = { [from] = true }, { from }, {}, {}
    for n = 1, steps do
        local on = {}
        for _, spot in ipairs(edge) do
            for i = 1, G.Ways(M, spot, ways) do
                local to = ways[i]
                if not seen[to] then
                    seen[to] = true
                    -- (up = got there over a map stair step (>= 256) onto a floor above the land)
                    local tx, ty, tl = G.Split(M, to)
                    up[to] = up[spot] or (ways.up[i] and tl ~= G.Main(M, tx, ty)) or nil
                    local x, y = G.Split(M, to)
                    if x == gx and y == gy then hit[#hit + 1] = to end
                    on[#on + 1] = to
                end
            end
        end
        if #hit > 0 then return hit, n, up end
        edge = on
    end
    return hit, steps, up
end

-- are these two surfaces one floor: a few straight steps from one to the other
function F.Beside(M, from, to)
    local G = ns.Ground
    local ax, ay = G.Split(M, from)
    local bx, by = G.Split(M, to)
    if ax == bx and ay == by then return from == to end
    -- (bar-acc-850: not over a stair step up onto a floor above: since beta.7's up steps that floor is a few steps from
    -- the land under it, and "You're there" came 6 yd under the NPC)
    local hits, _, up = Walked(M, from, bx, by, max(abs(ax - bx), abs(ay - by)) + F.SLACK)
    for _, spot in ipairs(hits) do
        if spot == to then return not up[spot] end
    end
    return false
end

-- ------------------------------------------------------------------ the floors kept over a login or /reload
-- (2026-12-16: all the surfaces you could be on with their doubts, not only a floor that is certain: a guess afresh in
-- a house often takes the wrong one.)
-- the surfaces of a cell and the steps from them as one number: after an update of the map the layers can mean others
local function Mark(M, gx, gy)
    local G = ns.Ground
    local n = G.Count(M, gx, gy)
    local h = n
    for l = 0, n - 1 do
        local spot = G.Spot(M, gx, gy, l)
        h = (h * 31 + G.Kind(M, spot)) % 2147483647
        for i = 1, G.Ways(M, spot, ways) do h = (h * 31 + ways[-i] * 4 + ways[i] % 4) % 2147483647 end
    end
    return h
end
-- what is saved: plain numbers, the likeliest surface first
local function Save()
    local G, M, top = ns.Ground, F.M, F.list[1]
    if not (M and F.gx and top) or Now() - (F.at or 0) > F.SAVE_S then return nil end
    local cx, cy = G.Split(M, top)
    local s = { cont = M.cont, x = F.wx, y = F.wy, gx = F.gx, gy = F.gy, cx = cx, cy = cy, mark = Mark(M, cx, cy),
        roof = F.flag, layers = {}, doubt = {} }
    for i, spot in ipairs(F.list) do s.layers[i], s.doubt[i] = spot % 4, F.doubt[spot] - F.doubt[top] end
    return s
end
local function Whole(v) return type(v) == "number" and v >= 0 and v < 1e6 and v % 1 == 0 end
-- -> true when the saved surfaces are yours again, as they were at the spot where they were saved
local function Back(M, wx, wy, s)
    local G = ns.Ground
    local d2 = (s.x - wx) ^ 2 + (s.y - wy) ^ 2
    if s.cont ~= M.cont or d2 ~= d2 or d2 > F.SAVE_YD ^ 2 then return false end
    if not (Whole(s.gx) and Whole(s.gy) and Whole(s.cx) and Whole(s.cy)) or type(s.layers) ~= "table"
        or type(s.doubt) ~= "table" then return false end
    local count = G.Count(M, s.cx, s.cy)
    if count == 0 or Mark(M, s.cx, s.cy) ~= s.mark then return false end
    local list, doubt = {}, {}
    for i, l in ipairs(s.layers) do
        local d = s.doubt[i]
        if not (Whole(l) and l < count and type(d) == "number" and d == d) then return false end
        local spot = G.Spot(M, s.cx, s.cy, l)
        if not doubt[spot] then list[#list + 1] = spot end
        doubt[spot] = d
    end
    if #list == 0 then return false end
    Sort(list, doubt)
    F.list, F.doubt, F.M, F.gx, F.gy, F.wx, F.wy = list, doubt, M, s.gx, s.gy, s.x, s.y
    F.sure = #list == 1
    F.by = nil
    return true
end
-- the game says another thing about the roof over you than when you left: that is newer than the saved floors.
-- -> true when none of them fits it (begin again); a floor that doesn't fit falls behind when you are still in that cell.
-- (a /reload while you walk into the next cell is a step like any other: you went through a door, nobody moved you)
local function Elsewhere(M, s, indoors)
    if indoors == nil or s.roof == indoors or not F.list[1] then return false end
    local G, fits = ns.Ground, {}
    for _, spot in ipairs(F.list) do
        if (G.Kind(M, spot) == G.ROOF) == indoors then fits[spot], fits.any = true, true end
    end
    local gx, gy = G.Split(M, F.list[1])
    local still = gx == s.cx and gy == s.cy
    if not fits.any then return still or not s.reload end
    if still or not s.reload then
        for _, spot in ipairs(F.list) do if not fits[spot] then F.doubt[spot] = F.doubt[spot] + F.FLAG end end
        Sort(F.list, F.doubt)
    end
    return false
end

-- (2026-12-21, the ramp in Ban'ethil den, 44.1,58.3) just over the line into the next cell, and the floor you are on
-- has no step into it: you stand at the edge of your floor. Counted as walked into, the turn of the ramp under you was
-- the only surface there, and the arrow pointed on from that one, into the edge.
-- (only when no floor you could be on goes on there: else walking over the line is what tells which one is yours;
-- never out of the cell the arrow points you into: the innkeeper in Stormwind stands just behind the line, dsw-bind)
local function OnEdge(M, wx, wy, gx, gy)
    local G, top = ns.Ground, F.list[1]
    if not top then return false end
    local tx, ty = G.Split(M, top)
    if tx ~= F.gx or ty ~= F.gy or max(abs(gx - tx), abs(gy - ty)) ~= 1 or F.aim == gx * M.GY + gy then return false end
    for _, spot in ipairs(F.list) do if G.Toward(M, spot, gx - tx, gy - ty) then return false end end
    local fx, fy = wx - M.x0 - gx * M.cs, wy - M.y0 - gy * M.cs     -- how far in, from the sides you came over
    local ix = gx > tx and fx or gx < tx and M.cs - fx or 0
    local iy = gy > ty and fy or gy < ty and M.cs - fy or 0
    if max(ix, iy) >= F.EDGE then return false end
    local now = Now()
    if not F.edgeAt or now < F.edgeAt then F.edgeAt = now end
    return now - F.edgeAt <= F.EDGE_S
end

-- (2026-12-21, the crypt stairs of the undead start 30.1,72.7) a slanted step from cell a into cell c, clipping the corner
-- of cell b between them: b's floor there goes on to the crypt under the stair, and the arrow turned you round on it.
-- Never further than CLIP yd from that corner while in b, and the way being led goes straight from a to c's floor: that
-- floor comes first again (the other one stays on the list, a step tells).
local clip = {}
local function Near(M, wx, wy)      -- how far you are from the corner nearest to you
    local fx, fy = (wx - M.x0) / M.cs, (wy - M.y0) / M.cs
    return max(abs(fx - floor(fx + 0.5)), abs(fy - floor(fy + 0.5))) * M.cs
end
local function Clipped(M, gx, gy, now, doubt, by, back)
    local a = clip
    if not a.gx or a.M ~= M or a.far > F.CLIP or a.bx ~= F.gx or a.by ~= F.gy then return end
    if abs(gx - a.gx) ~= 1 or abs(gy - a.gy) ~= 1 then return end
    local to = F.way and F.way[gx * M.GY + gy]
    local from = F.way and F.way[a.gx * M.GY + a.gy]
    if not (to and from and a.top == from) or ns.Ground.Toward(M, from, gx - a.gx, gy - a.gy) ~= to then return end
    local least
    for _, spot in ipairs(now) do least = min(least or doubt[spot], doubt[spot]) end
    if doubt[to] and doubt[to] <= least then return end
    if not doubt[to] then now[#now + 1] = to end
    doubt[to], by[to], back[to] = (least or 1) - 1, from, nil
end

function F.See(M, wx, wy, indoors)
    local G = ns.Ground
    local gx, gy = G.Cell(M, wx, wy)
    local saved = F.saved
    F.saved = nil
    -- (back in the game: on from the saved floors, as if you had only walked the last steps)
    if saved and not Back(M, wx, wy, saved) then saved = nil end
    F.at, F.flag = Now(), indoors
    if F.M ~= M or not F.gx or (wx - F.wx) ^ 2 + (wy - F.wy) ^ 2 > F.JUMP ^ 2 then
        F.back = {}
        F.list = All(M, wx, wy)
        F.turn = F.turn + 1
        F.doubt = First(M, F.list, indoors)
        F.by = nil   -- (a fresh guess: no step brought you onto these)
        F.fresh = true
    elseif gx ~= F.gx or gy ~= F.gy then
        if G.Count(M, gx, gy) == 0 or OnEdge(M, wx, wy, gx, gy) then
            -- a cell the map calls shut (a doorstep, a ledge), or the edge of your floor: the list waits, you are
            -- still next to it
            F.wx, F.wy = wx, wy
            return F.list, F.sure
        end
        -- (each surface you could be on is walked on by itself: the true one may need a step more than a wrong one)
        local need = max(abs(gx - F.gx), abs(gy - F.gy))
        local now, doubt, by, back = {}, {}, {}, {}
        for _, spot in ipairs(F.list) do
            local hits, took, up = Walked(M, spot, gx, gy, need + F.SLACK)
            for _, to in ipairs(hits) do
                local d = F.doubt[spot] + (took - need) * F.ROUND
                if up[to] and not (F.way and F.way[gx * M.GY + gy] == to) then d = d + F.UP end
                if indoors ~= nil and (G.Kind(M, to) == G.ROOF) ~= indoors then d = d + F.STEP_FLAG end
                if not doubt[to] then now[#now + 1], back[to] = to, F.back[spot]
                elseif not F.back[spot] then back[to] = nil end
                if took == 1 and d < (doubt[to] or d + 1) then by[to] = spot end
                doubt[to] = min(doubt[to] or d, d)
            end
            -- (led: you take the step the arrow sent you over)
            local led = F.way and need == 1 and F.way[floor(spot / 4)] == spot and F.way[gx * M.GY + gy]
            led = led and by[led] == spot
            for l = 0, need == 1 and G.Count(M, gx, gy) - 1 or -1 do
                local to = G.Spot(M, gx, gy, l)
                local sx, sy = G.Split(M, spot)
                if not doubt[to] and abs(sx - gx) <= 1 and abs(sy - gy) <= 1 and G.Toward(M, to, sx - gx, sy - gy) == spot then
                    now[#now + 1] = to
                    doubt[to] = F.doubt[spot] + F.BACK + (indoors ~= nil and (G.Kind(M, to) == G.ROOF) ~= indoors and F.STEP_FLAG or 0)
                    by[to], back[to] = spot, led and "led" or true
                end
            end
        end
        if #now > 0 and F.CLIP > 0 then Clipped(M, gx, gy, now, doubt, by, back) end
        clip = need == 1 and (gx == F.gx or gy == F.gy)
            and { M = M, gx = F.gx, gy = F.gy, bx = gx, by = gy, top = F.list[1], far = 0 } or {}
        if #now == 0 then
            now = All(M, wx, wy)
            doubt, back = First(M, now, indoors), {}
            F.turn = F.turn + 1
            F.fresh = true
        end
        F.list, F.doubt, F.by, F.back = now, doubt, by, back
        Sort(now, doubt)
    end
    if saved and Elsewhere(M, saved, indoors) then
        F.list = All(M, wx, wy)
        F.turn = F.turn + 1
        F.doubt = First(M, F.list, indoors)
        F.by = nil
        F.fresh = true
    end
    F.M, F.gx, F.gy, F.wx, F.wy = M, gx, gy, wx, wy
    if clip.bx == gx and clip.by == gy then clip.far = max(clip.far, Near(M, wx, wy)) else clip = {} end
    F.edgeAt = nil
    -- (a floor only a step back tells of doesn't make you unsure of the way)
    local n = 0
    for _, spot in ipairs(F.list) do if not F.back[spot] then n = n + 1 end end
    F.sure = n == 1
    if F.fresh then
        F.fresh = nil
        F.open = indoors == true and not F.Settled() or nil
    else
        Close()
    end
    return F.list, F.sure
end

-- (2026-12-21, Brill inn br-ti-8, Tallonkai tel-acc-932) a guess begun afresh, nothing walked yet: which surface comes
-- first is only the map's own order, and the way began upstairs for one who stood beside the person. The surface that
-- is one floor with the person's (pin) comes first then, unless the indoors flag speaks against it. Still a guess
-- (.open stays): a step, a bump or a window tells the floor as before. -> true when another one is first now
function F.Prefer(pin)
    local M, top = F.M, F.list[1]
    if not (M and top and pin) or F.by or F.Settled() or F.Beside(M, top, pin) then return false end
    for i = 2, #F.list do
        local spot = F.list[i]
        if not F.back[spot] and F.doubt[spot] - F.doubt[top] < F.SETTLE and F.Beside(M, spot, pin) then
            F.doubt[spot] = F.doubt[top] - 1
            Sort(F.list, F.doubt)
            return true
        end
    end
    return false
end

-- You run and something holds you, on your way into the next cell (dx, dy): a surface with an open step there is
-- less likely yours than one that ends there (also when the likeliest one ends there already: the way may have been
-- made from another). -> true when that changed which surface comes first.
function F.Bump(dx, dy)
    local G, M, top = ns.Ground, F.M, F.list[1]
    if not (M and top) or G.Split(M, top) ~= F.gx then return false end
    for _, spot in ipairs(F.list) do
        if G.Toward(M, spot, dx, dy) then F.doubt[spot] = F.doubt[spot] + F.BUMP end
    end
    -- (B26, 2026-12-18: a floor the walk already ruled out stays out; one bump against a wall doesn't put you on
    -- the roof over you, where the next way would begin)
    -- (2026-12-21, caves: held AGAIN here though every surface on the list goes on: you are on none of them. The other
    -- surfaces of this cell that end there come back in, first)
    local h, now = F.held, Now()
    local again = h and now >= h.at and now - h.at <= F.HELD_S and (F.wx - h.wx) ^ 2 + (F.wy - h.wy) ^ 2 <= F.HELD_YD ^ 2
    F.held = { at = now, wx = F.wx, wy = F.wy }
    if again then
        local all, least = true, nil
        for _, spot in ipairs(F.list) do
            if not G.Toward(M, spot, dx, dy) then all = false end
            least = min(least or F.doubt[spot], F.doubt[spot])
        end
        for l = 0, all and G.Count(M, F.gx, F.gy) - 1 or -1 do
            local spot = G.Spot(M, F.gx, F.gy, l)
            if not F.doubt[spot] and not G.Toward(M, spot, dx, dy) then
                F.list[#F.list + 1], F.doubt[spot] = spot, least - 1
                F.held = nil
            end
        end
    end
    Sort(F.list, F.doubt)
    F.sure = #F.list == 1
    Close()
    return F.list[1] ~= top
end

-- (B23, 2026-12-21) you stand at the person's spot and they aren't there: you are not on their floor (the surface
-- `off`). It goes to the end of the list, the other surfaces of this cell come in when the walk had ruled them out.
-- -> true when a floor that isn't theirs is the likeliest now.
function F.NotHere(off)
    local G, M, top = ns.Ground, F.M, off
    if not (M and top and F.list[1]) then return false end
    local gx, gy = G.Split(M, top)
    if gx ~= F.gx or gy ~= F.gy or G.Count(M, gx, gy) < 2 then return false end
    local most = 0
    for _, spot in ipairs(F.list) do most = max(most, F.doubt[spot]) end
    for l = 0, G.Count(M, gx, gy) - 1 do
        local spot = G.Spot(M, gx, gy, l)
        if not F.doubt[spot] then
            most = most + 1
            F.list[#F.list + 1], F.doubt[spot] = spot, most
        end
    end
    F.doubt[top] = most + F.SETTLE
    F.back = {}
    Sort(F.list, F.doubt)
    F.sure, F.open = false, nil
    return F.list[1] ~= top
end

-- ------------------------------------------------------------------ who you talk to
-- A window of a person whose surface the map knows (pin "npc:<id>") tells your floor: the surfaces at your feet you
-- can walk to from there. Rules check 2026-12-15: the id only through Compat, only when a
-- window opens, never kept; hidden or unknown = nothing learned, the list stays as it is.
F.TALK_STEPS = 3
function F.Talk(npc)
    local G, M = ns.Ground, F.M
    if not (M and F.gx and npc and #F.list > 1) then return false end
    local pin = G.Pin(M, "npc:" .. tostring(npc))
    if not pin then return false end
    local px, py = G.Split(M, pin)
    if max(abs(px - F.gx), abs(py - F.gy)) > F.TALK_STEPS then return false end
    local can = { [pin] = true }
    if px ~= F.gx or py ~= F.gy then
        can = {}
        for _, spot in ipairs(Walked(M, pin, F.gx, F.gy, F.TALK_STEPS + F.SLACK)) do can[spot] = true end
    end
    local now = {}
    for _, spot in ipairs(F.list) do if can[spot] then now[#now + 1] = spot end end
    if #now == 0 or #now == #F.list then return false end
    F.list, F.sure = now, #now == 1
    Close()
    return true
end
if ns.Events and ns.Events.On then
    local function Window()
        local Co = ns.Compat
        F.talkAt = Now()
        F.Talk(Co and Co.UnitNpcId and Co.UnitNpcId("npc") or nil)
    end
    for _, ev in ipairs({ "GOSSIP_SHOW", "QUEST_GREETING", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE",
        "MERCHANT_SHOW", "TRAINER_SHOW", "TAXIMAP_OPENED" }) do ns.Events.On(ev, F, Window, "smartarrow") end
end

-- ------------------------------------------------------------------ leaving the game and coming back
-- (kept over a login or /reload only: after any other loading screen you can be anywhere)
local function Box()
    local DB = ns.DB
    if ns.safeMode or not (DB and DB.char and DB.Module) then return nil end
    local t, readOnly = DB.Module("footing", "char", 1)
    return not readOnly and t or nil
end
local Ev = ns.Events
if Ev and Ev.On then
    Ev.On("PLAYER_LOGOUT", F, function()
        local t = Box()
        if not t then return end
        t.at = F.saved or Save()   -- (F.saved: a second /reload before the arrow looked)
    end, "smartarrow")
    Ev.On("PLAYER_ENTERING_WORLD", F, function(_, login, reload)
        F.Forget()
        local Co = ns.Compat
        if Co and Co.IsSecret and (Co.IsSecret(login) or Co.IsSecret(reload)) then return end
        local t = Box()
        if not t then return end
        if (login == true or reload == true) and type(t.at) == "table" and type(t.at.x) == "number"
            and type(t.at.y) == "number" then
            F.saved = t.at
            t.at.reload = reload == true
        end
        t.at = nil
    end, "smartarrow")
end
