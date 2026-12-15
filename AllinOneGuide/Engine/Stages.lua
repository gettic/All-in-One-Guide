-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The steady arrow (2026-12-07, the default arrow mode; the user, 2026-12-06: "it jumps all over the place, changes
-- all the time"). The arrow points straight at ONE fixed point per stage and only moves on when something real
-- happens. A stage is a door / cave mouth / gate / stairs / lift / tram / portal of our connectors (Engine\SmartRoute.lua
-- graph), a tower ramp point, the walk's next turning point round a hill, house or fence (one held point, worked out
-- once when the stage starts, never while walking to it), or the goal (the step, the flight master / dock the travel
-- pick chose, a spawn spot, a map pin, the corpse).
-- The stage changes only on:
--   * the stage point reached (its radius; a turning point also once the way on can be walked straight from here);
--   * another room for ROOM_POLLS reads in a row (into / out of a building, a cave, a hand-made area, up a lift);
--   * another continent (a boat, a zeppelin, a loading screen), a new target (step, waypoint, corpse, travel pick).
-- A rebuilt chain whose first point is the stage held now keeps it (no swap, no pulse). Nothing else moves the target:
-- no re-plan timer, no "moved 8 yd" rule, no stuck rule. In combat the chain is kept and only "reached" moves on.
-- Reload: nothing saved; the chain is built from where you stand (the same stage, by construction).
-- Display only: static data + the player's own position, as the walking arrow.
-- The state is SR.state (same fields: target, route, i, why, how = "steady"), so the path line, the spawn spot trail,
-- the arrow's pulse and the tests read one state whatever the mode.
--   ns.Stages.Mode() -> "steady" | "walk" | "straight"   .Steady()   .Aim(t, map, x, y) -> point, info | t, nil
--   .Held(info, yards) -> true while the arrow should hold still (flight master / dock / lift)   .Reset()
local _, ns = ...
local ST = {
    ROOM_POLLS = 2,       -- reads in a row in another room before the chain is built again
    DETOUR_FOOT = 15,     -- yards: a turning point counts as reached this close (on foot) ...
    DETOUR_MOUNT = 25,    -- ... mounted ...
    DETOUR_AT = 3,        -- ... always this close, and farther only once the way on can be walked straight
    LEAD_MIN = 4,         -- yards: a walk's first turning point this near you is passed already
    STRAIGHT_NEAR = 8,    -- yards: a turning point this near the next stage is no turn
    FIRST_SLICES = 8,     -- walk search slices at once when a stage starts (found in the same read, mostly)
                          -- (phase 9: 4 -> 8, wander jumps 141 -> 59, FAIL lines 262 -> 243; 16 gave 234 but 122
                          -- jumps; at most 8 x LiveWalk BUDGET_MS = 16 ms in the read a stage starts)
    PULL_MS = 6,          -- ms: a walk found but not yet straightened when a stage starts is straightened at once
    SPLICE = true,        -- (phase 7) a found walk whose first stage is the one held: its later stages taken in
    REACHED_KEEP = true,  -- (phase 8) past a stage, the old chain leads while the walk on is found (no stand-in)
    ROOM_PASS = true,     -- (phase 9) into / out of a room through its door: moved on in the same chain (Rebuild)
    MOUNT_SPEED = 9,
    HOLD = { fly = 8, boat = 15, zeppelin = 15, tram = 15, gossip = 8, lift = 15 },  -- held-still radius by kind
    HOLD_LEAVE = 5,
    ROOM_CHECK = true,    -- (tests may turn it off to measure it) no straight line through a house you are not in
    -- (tried 2026-12-07 and removed in phase 6: FLOOR_CHECK, SEES_STRICT, UNCUT - Org 40-50 no better, more jumps)
    BLOCKED = false,      -- (off: tried 2026-12-07 in Orgrimmar, re-plans made it jump 15x more and arrive less)
    BLOCKED_S = 3, BLOCKED_GAIN = 1,   -- s / yd: trying to move this long without getting this much nearer = blocked       -- yards past the held radius before it lets go
    -- (phase 12, Silverpine cliff over 53.4,12.6 / Goldshire inn's east wall) pinned: running (current speed > 0) but
    -- not moving STILL_YD in STILL_S s, out of combat = the walking map's surface for you is doubted and the chain
    -- built again (the narrow part of BLOCKED: only when you truly can't move, never while you get on slowly)
    -- (2026-12-11, Azshara: bouncing to and fro 0.85 yd at a wall corner never counted as still; now on, once per
    -- stage, with LW.Block - was off: firing every 4 s cost Org jumps 39 -> 182)
    -- (2026-12-13, B13 "puts me through trees and fences": a tree or fence the walking map doesn't know is only found by
    -- running into it; 4 s of pressing it before the way round came was the bug the player sees) STILL_S 4 -> 2:
    -- running and not 1.5 yd on in 2 s is pinned (a run covers ~14 yd in that time). bug_spots Tirisfal start, wall
    -- presses 32 -> 8 (local, 2026-12-13)
    STILL = true, STILL_S = 2, STILL_YD = 1.5,
    -- (2026-12-11, arrow hold best; the user: "Yes, build it") the stand-in shown while a stage's walk is still being
    -- found is the walk to the search's best cell so far (SmartRoute QuickLive, points `bestHold`); when the walk is
    -- found and the stand-in's point lies within HOLD_ON_YD of it, that point is kept until reached and the found walk
    -- takes over after it (no swap); else the new stage is turned to (TURN)
    HOLD_BEST = true, HOLD_ON_YD = 3,
    -- (2026-12-11, smoother turn; the user: "Make the turn smoother", "Yes, as part 3", "No, keep it smooth") after a
    -- stuck re-route (STILL / BLOCKED), a room / floor re-route or a stand-in hand-over the arrow turns to the new
    -- point at most TURN_DEG per read (one read at least TURN_READ s after the last step; the short way round; 180 deg
    -- = 5 reads), pointing at the real point's distance. Ends at the new direction, on a stage reached, a new target or
    -- continent, after moving TURN_END_YD yd (0 = never), and on a reload (nothing saved). Goals nearer than TURN_NEAR
    -- yd are never turned to (the arrived ring is the arrow's).
    -- (TURN_END_YD 3 snapped to the new way after ~2 reads of running - test run 20261211-032627-d648: wander FAIL
    -- walks 158 with 3, 152 with 0; jumps 18 -> 1; Org jumps 15 -> 10: 0, the turn always finishes)
    TURN = true, TURN_DEG = 40, TURN_READ = 0.2, TURN_END_YD = 0, TURN_NEAR = 10,
    -- (2026-12-11, the user: "Faster hand-over if opposite (Recommended)") a stand-in hand-over whose new way differs
    -- from the direction shown by more than TURN_OPP_DEG turns in the fewest reads of at most TURN_OPP_STEP (just under
    -- the 45 deg a read the arrow test calls a jump: 161-179 deg = 4 reads, not 5); every other turn stays at TURN_DEG
    -- (Tirisfal spf-bind / tir-acc-5481: the 5-read turn back cost ~20 polls). 0 = off.
    TURN_OPP_DEG = 135, TURN_OPP_STEP = 44.99,
    -- (2026-12-11, routing B) after a stuck re-route the new walk's own first point leads (Chain strict, the new
    -- chain taken, DropStuck); pinned on the way to the goal counts as stuck too (STILL_GOAL)
    STUCK_STRICT = true,
    STILL_GOAL = true, STILL_GOAL_YD = 8, STILL_GOAL_N = 2, STILL_GOAL_MOVE = 10,
    -- (2026-12-11, routing D: Silverpine spf-ti-443 - 32 stuck re-routes on one spot, each found the same first point,
    -- no progress: a CPU loop) pinned again within STILL_AGAIN_YD of the last stuck re-route toward the same point:
    -- every way into the cell ahead is blocked (LW.BlockAround), and after STILL_AGAIN_MAX re-routes there no more
    -- (the next one waits until you moved off)
    STILL_AGAIN = true, STILL_AGAIN_YD = 3, STILL_AGAIN_MAX = 4,
    -- (2026-12-12, stuck rows 165 / 168-170: Felwood fer-obj-2970 - pinned in a pocket a few yards wide, every stuck
    -- re-route led to another point of the same pocket (3 first points in turn, ~75 re-routes in 6 min, each a new long
    -- walk search: the search ran without a break) within STILL_AREA_YD of the first stuck re-route for one target, a
    -- re-route that leads to a point an earlier one there already led to is a repeat; each repeat doubles the pinned
    -- time before the next stuck re-route (STILL_S x 2, 4, 8 - at most 2^STILL_AREA_MAX), so the search rests. Reset
    -- when you are that far from it or a new target. (A hard stop after 6 re-routes, or after 3 repeats, cost wish_walk
    -- 30-40 "goal not reached" - test runs 20261212-083722-46a5 / 084430-7aa3: repeated re-routes do help in the end.)
    STILL_AREA = true, STILL_AREA_YD = 15, STILL_AREA_MAX = 3,
    -- (2026-12-12, B03 "it still wants me to go inside a wall") the walk's first point: never one you can't walk to
    -- straight from where you stand when the one before it can be (FIRST_SEES, Chain); a first point diagonally next to
    -- your cell across a corner the walking map marks blocked: the open side cell's middle first (FIRST_SIDE, SidePoint)
    -- (FIRST_SIDE measured in test run 20261212-074554-347e: wander 148 -> 157 FAIL walks, jumps 2 -> 8 - the side
    -- point comes and goes between the quick and the found walk; off until that is solved)
    -- (FIRST_SEES alone: wander 144 -> 148, dk-obj-376 not fixed - test run 20261212-075926-39f6)
    FIRST_SEES = false, FIRST_SIDE = true,
    -- (2026-12-12, B03 dk-obj-376 "fights" / "skip ahead": the stage held was worked out where you could walk to it
    -- straight; then you went another way - chasing a mob, your own way round - and from where you stand now the
    -- walking map has a wall in that straight line, but nothing re-planned until you were pinned 4 s) SEE_AGAIN: once
    -- you moved SEE_AGAIN_YD from where the held stage was last looked at, it is looked at again; a stage you could
    -- walk to straight before and can't now = the chain built again from here (only on that change, so a stage that
    -- was never in view - no walking map, a K1 point - never re-plans on every few yards). Turning points and the goal
    -- within SEE_AGAIN_FAR yd; not doors / ramps / rides (their own rules).
    SEE_AGAIN = true, SEE_AGAIN_YD = 3, SEE_AGAIN_FAR = 120, SEE_AGAIN_SHARE = 0.5,
    -- (2026-12-13, wall presses at Deathknell 33.6,62.1: dk-obj-364 / dk-cls-wlk-imp1) a turning point counted as
    -- reached DETOUR_AT yd early, then the straight line from there to the next one clipped a side cell the walking map
    -- has no step into (a fence corner): the walk itself turns right at the point. AT_SEES: within DETOUR_AT the point is
    -- passed early only when the way on can be walked straight from here (else at DETOUR_TIGHT). Outdoors only.
    -- (measured 2026-12-13, tickets 20261213-072539-2e15 / -081630-2ba5: on = routing_wander 122 -> 137 FAIL walks,
    -- "walked into a wall" 21 -> 31, start_rooms 234 -> 229; bug_spots walls hardly change. Off until it is solved)
    AT_SEES = false, DETOUR_TIGHT = 1,
    -- (2026-12-13, B15 "Bot wants me to go all the way back" / B13 fights: the line folded back past the player, or led
    -- into a wall after a fight) the stage held was worked out where you stood when it started; you left that way (a
    -- fight's chase, your own way round, wandering off) and the line went on from the old start: to a turning point
    -- behind you, then back past you. OFF_LINE: out of combat, once you are OFF_LINE_YD from the straight way between
    -- where the stage started and the stage (a turning point or the goal; doors / ramps / rides have their own rules),
    -- the chain is built again from where you stand (the same stage kept when the new chain agrees: no swap), and that
    -- spot is the new start (so the next look needs another OFF_LINE_YD off).
    -- (measured 2026-12-13, ticket 20261213-084223-dbc9: on = routing_wander 117 -> 122 FAIL walks, bug_fold the same
    -- 575 on or off. Off until it helps)
    OFF_LINE = false, OFF_LINE_YD = 10,
    -- (2026-12-13 round 2, B13 "puts me through trees and fences"; bug_spots wall presses 746, 199 of them on a turning
    -- point the walking map itself says can't be walked to straight from where you stand: you were counted past the
    -- point before it up to DETOUR_AT yd early, or a stuck re-route started from your cell's middle, and the line from
    -- where you really stand clips a fence corner or a tree) PIN_BACK: pinned against it PIN_BACK_N reads in a row
    -- while the walking map says that = back to the point before it (else your cell's middle) when that point is
    -- within PIN_BACK_YD, in view, and the stage is in view from it; that point is reached only right at it (DETOUR_TIGHT)
    -- or once the stage is in view. Once per stage; the STILL re-route stays the fallback.
    -- (measured 2026-12-13, ticket 20261213-114020-b5b5: on = bug_spots walls 746 -> 743 only, routing_org_4050
    -- 40 -> 42. Off until it helps)
    PIN_BACK = false, PIN_BACK_N = 2, PIN_BACK_YD = 8,
    -- (2026-12-13 round 2, B13) STILL_S_OPEN: pinned on open ground (no room: not in a city, a building or a cave)
    -- the stuck re-route comes after this many s instead of STILL_S. Measured with STILL_S 1 everywhere (ticket
    -- 20261213-114020-b5b5 r2spst1 / r2arst1): bug_spots walls 746 -> 579, wander 116, start_rooms 222, but Orgrimmar
    -- (routing_org_4050) 40 -> 44 - so cities, buildings and caves keep STILL_S
    STILL_S_OPEN = 1,
    -- (2026-12-11, routing E; the user: "Yes, only when pinned (Recommended)") a stuck or floor turn that starts while
    -- you are pinned against a wall (running, moving under PIN_SHARE of your speed since the last read) never sweeps
    -- the arrow into that wall: when the short way round shows the wall, it turns the other way round (if that way
    -- doesn't, in at most WALL_OTHER_READS reads), else it points at the new way at once (WALL_SNAP). Hand-over and
    -- room turns stay smooth. false = off
    -- A way "shows the wall" when it has no step on the walking map or leads into the wall just hit (the part of your
    -- push the wall took, from how you slid; cos > WALL_FACE). PIN_WALL: also need no walking-map step the way shown
    -- (off: the map's step there is often the very one you can't make - Durotar dur-fa.learn)
    -- (WALL_SNAP measured in test run 20261211-060549-61e4: on = Durotar dur-fa.learn passes, but wander 117 -> 122 FAIL
    -- walks, jumps 0 -> 36 in 27 walks, Org jumps 11 -> 43 - the arrow test calls a snap over 45 deg a jump; off = the
    -- same verdicts as without WALL_TURN. Off until the manager / the user decides)
    WALL_TURN = true, WALL_SNAP = false, WALL_OTHER_READS = 5, PIN_SHARE = 0.65, PIN_WALL = false, WALL_FACE = 0.1,
    stats ={ polls = 0, builds = 0, keeps = 0, reached = 0, adopted = 0, rooms = 0, turns = 0, turnReads = 0,
        turnMax = 0, turnLong = 0, holdKept = 0, holdHanded = 0 },
    force = nil,          -- tests: "steady" / "walk" / "straight" for a run
}
ns.Stages = ST

local function Num(v) return type(v) == "number" and v == v end

-- The arrow mode: the setting (DB\Settings.lua S.ArrowMode: a save from before with the smart arrow off reads
-- "straight", everyone else "steady"). A namespace without it (older offline tests) keeps the walking arrow.
function ST.Mode()
    if ST.force then return ST.force end
    local S = ns.Settings
    if S and S.ArrowMode then
        local ok, m = pcall(S.ArrowMode)
        if ok and m then return m end
    end
    return "walk"
end
function ST.Steady() return ST.Mode() == "steady" end

local function Co() return ns.Compat end
local function Now()
    local C = Co()
    return (C and C.Now and C.Now()) or 0
end
local function InCombat()
    local C = Co()
    return C and C.InCombat and C.InCombat() == true or false
end
local function Indoors()
    local C = Co()
    if C and C.Indoors then return C.Indoors() end
    return nil
end
local function Mounted()
    local C = Co()
    local run = C and C.RunSpeed and C.RunSpeed()
    return type(run) == "number" and run >= ST.MOUNT_SPEED
end

local function Yards(a, b)
    local SR = ns.SmartRoute
    return SR and SR.Yards(a, b) or nil
end

local function Key(t) return ("%s:%s:%s"):format(tostring(t.map), tostring(t.x), tostring(t.y)) end

-- The room you are in: the smallest outline holding you; indoors and just outside every outline (rough outlines),
-- the nearest indoor room within 12 yd (the one you were in first).
-- (phase 3, routing_start_rooms: in the Northshire abbey hall a roofless spot read "outdoors" and the chain was built
-- from outside and back again every 2 reads, never up the stairs) as the walking arrow's hysteresis: the flag alone
-- never takes you out of the room you are in while you stand inside its outline; and on a stairwell / ramp room the
-- stage you walk to is on, inside its outline, you are on it whatever the flag says.
local function RoomHere(map, x, y, indoors, prefer, cur, fresh)
    local SR = ns.SmartRoute
    local room = SR.RoomAt(map, x, y, indoors)
    -- (an outdoor room - a walled city, the hill over the Deathknell crypt - counts as no outline here, as SR.Aim:
    -- indoors under it you are in the building / crypt below; crypt_exit "2.5 yd west of the hall outline")
    -- (phase 6, stand_still "outside the abbey door, indoor flicker": as SR.Aim, only from inside an indoor room (up to
    -- SNAP_YARDS) or with no chain yet (fresh: up to SNAP_FRESH); someone outdoors stays outdoors - a flickering flag
    -- by a door isn't a way in)
    local rr = room and SR.rooms and SR.rooms[room]
    if (not room or (rr and not rr.indoor)) and indoors == true and SR.NearRoom then
        local was = prefer and SR.rooms and SR.rooms[prefer]
        local yards = (was and was.indoor and (SR.SNAP_YARDS or 12)) or (fresh and (SR.SNAP_FRESH or 4)) or nil
        if yards then room = SR.NearRoom(map, x, y, yards, prefer) or room end
    end
    if prefer and room ~= prefer and indoors == false and SR.RoomAt(map, x, y, nil) == prefer then room = prefer end
    local pr = room == nil and cur and cur.room and SR.rooms and SR.rooms[cur.room]
    if pr and pr.chain and pr.map == map and x >= pr.minx and x <= pr.maxx and y >= pr.miny and y <= pr.maxy
        and SR.InPoly(pr.poly, x, y) then
        room = cur.room
    end
    return room
end

-- ------------------------------------------------------------------ the chain
-- From a full plan (SmartRoute's live walk + connectors, or the graph alone) the stages: the walk's turning points
-- before the first connector / ramp / goal (none when that can be walked to straight from here; a point within
-- LEAD_MIN of you is passed already), every connector and ramp point, the goal. Walk points after a connector are left
-- out: reaching that connector builds the chain again from there, with its own turning points. Each turning point is
-- held until reached (no re-plan on the way: the walk was found once, when the stage started).
-- (2026-12-07, routing_steady: Northshire, by the abbey door the arrow flipped "Go around" / "Through the abbey door"
-- because the straight line to the turning point went through the abbey) the straight line from you to p crosses one
-- of our indoor rooms (a house, a cave, a crypt) you are not in. Same map only; samples every 2 yd.
-- The indoor room the straight line you -> p crosses (not yours, not p's), or nil.
local function CrossedRoom(player, p, here)
    local SR = ns.SmartRoute
    if not (p and p.map == player.map and SR.RoomAt) then return nil end
    local d = Yards(player, p)
    if not d or d < 4 then return nil end
    local n = math.min(60, math.ceil(d / 2))
    for k = 1, n - 1 do
        local u = k / n
        local x, y = player.x + (p.x - player.x) * u, player.y + (p.y - player.y) * u
        local r = SR.RoomAt(player.map, x, y, true)
        if r and r ~= here and r ~= p.room and SR.RoomAt(player.map, x, y, false) == nil then return r end
    end
    return nil
end
local function ThroughRoom(player, p, here) return ST.ROOM_CHECK and CrossedRoom(player, p, here) ~= nil end
ST.ThroughRoom = ThroughRoom

-- (2026-12-07, phase 3: Northshire step 5, the walk's first turning point 48.02,41.29 is straight past the abbey's
-- south-west corner from its door, so you walked into the doorway, the room rule sent you back out, and round again)
-- A corner to walk round that room: one of its outline's corners pushed AROUND_OUT yd out, from which both the line
-- from you and the line on to p stay outside the outline; the shortest way. nil when none (the walk's own points
-- lead then). Worked out in yards on the map's own axes (a zone map is a flat, axis-aligned piece of the world).
ST.AROUND_OUT, ST.AROUND_CLEAR = 4, 2.5
local function AroundRoom(player, p, roomId)
    local SR = ns.SmartRoute
    local room = SR.rooms and SR.rooms[roomId]
    if not (room and room.poly and room.map == player.map) then return nil end
    local map = player.map
    -- yards per map unit (world x north = map y down, world y west = map x right)
    local c0, x0, y0 = ns.Geo.World(map, 0, 0)
    local c1, _, y1 = ns.Geo.World(map, 1, 0)
    local c2, x2 = ns.Geo.World(map, 0, 1)
    if not (c0 and c1 and c2) then return nil end
    local sx, sy = math.abs(y1 - y0), math.abs(x2 - x0)
    if sx == 0 or sy == 0 then return nil end
    local poly = {}
    for i, q in ipairs(room.poly) do poly[i] = { q[1] * sx, q[2] * sy } end
    local np = #poly
    if np < 3 then return nil end
    local function Seg(ax, ay, bx, by, cx, cy, dx, dy)
        local function O(px, py, qx, qy, rx, ry) return (qx - px) * (ry - py) - (qy - py) * (rx - px) end
        local d1, d2 = O(ax, ay, bx, by, cx, cy), O(ax, ay, bx, by, dx, dy)
        local d3, d4 = O(cx, cy, dx, dy, ax, ay), O(cx, cy, dx, dy, bx, by)
        return ((d1 > 0) ~= (d2 > 0)) and ((d3 > 0) ~= (d4 > 0))
    end
    local function EdgeDist(px, py)
        local best
        for i = 1, np do
            local a, b = poly[i], poly[i % np + 1]
            local vx, vy = b[1] - a[1], b[2] - a[2]
            local l2 = vx * vx + vy * vy
            local u = l2 > 0 and math.max(0, math.min(1, ((px - a[1]) * vx + (py - a[2]) * vy) / l2)) or 0
            local d = math.sqrt((px - a[1] - u * vx) ^ 2 + (py - a[2] - u * vy) ^ 2)
            if not best or d < best then best = d end
        end
        return best
    end
    local function Clear(ax, ay, bx, by)
        for i = 1, np do
            local a, b = poly[i], poly[i % np + 1]
            if Seg(ax, ay, bx, by, a[1], a[2], b[1], b[2]) then return false end
        end
        return true
    end
    local function Inside(px, py) return SR.InPoly(room.poly, px / sx, py / sy) end
    local ax, ay, bx, by = player.x * sx, player.y * sy, p.x * sx, p.y * sy
    local best, bestL
    for i = 1, np do
        local v = poly[i]
        for k = 0, 7 do
            local an = k * math.pi / 4
            local cx, cy = v[1] + math.cos(an) * ST.AROUND_OUT, v[2] + math.sin(an) * ST.AROUND_OUT
            if not Inside(cx, cy) and EdgeDist(cx, cy) >= ST.AROUND_CLEAR and Clear(ax, ay, cx, cy) and Clear(cx, cy, bx, by) then
                local l = math.sqrt((cx - ax) ^ 2 + (cy - ay) ^ 2) + math.sqrt((bx - cx) ^ 2 + (by - cy) ^ 2)
                if not bestL or l < bestL then best, bestL = { cx / sx, cy / sy }, l end
            end
        end
    end
    if not best then return nil end
    return { map = map, x = best[1], y = best[2], r = 3, walk = true, detour = true, around = roomId, after = p }
end
ST.AroundRoom = AroundRoom

-- (2026-12-12, B03 FIRST_SIDE: dk-obj-376 "at the step" / "from the last step" - the walk's first point is the cell
-- diagonally next to yours and the straight line from where you stand to it is not walkable on the walking map (it
-- cuts the corner of a cell with a wall), so the arrow aimed into that wall) first the middle of the side cell the
-- line can be walked through: straight from you to it, and straight on from it to the walk's point. nil = none needed
-- or none found (the walk's own point leads, as before).
local function SidePoint(job, player, cp, px, py, p, InView)
    local LW, SR = ns.LiveWalk, ns.SmartRoute
    if not (job and job.D and job.V and LW and LW.Sees and LW.Clear and LW.Cell and LW.Mid and LW.NL and SR and SR.ToMap
        and p and cp and cp == job.cont) then return nil end
    if InView(p) then return nil end
    local cq, qx, qy = ns.Geo.World(p.map, p.x, p.y)
    if cq ~= cp then return nil end
    local D = job.D
    local gx, gy = LW.Cell(D, px, py)
    local tx, ty = LW.Cell(D, qx, qy)
    local dx, dy = tx - gx, ty - gy
    if math.abs(dx) ~= 1 or math.abs(dy) ~= 1 then return nil end
    local set = job.cellSet
    if not set then return nil end
    local lb = job.cellLayer and job.cellLayer[tx * job.GY + ty]
    local tfx, tfy = (qx - D.x0) / D.cs, (qy - D.y0) / D.cs
    local best, bestL
    for _, o in ipairs({ { gx + dx, gy }, { gx, gy + dy } }) do
        local sx, sy = LW.Mid(D, o[1], o[2])
        -- (from you: your own level, as InView; on from the side cell: any surface of it)
        local ok1, v1 = pcall(LW.Sees, job, px, py, sx, sy)
        if ok1 and v1 then
            local on = false
            for l = 0, LW.NL(job.V, o[1], o[2]) - 1 do
                local ok2, v2 = pcall(LW.Clear, job, o[1] + 0.5, o[2] + 0.5, tfx, tfy, set, 0, l, lb)
                if ok2 and v2 then on = true break end
            end
            if on then
                local l = math.sqrt((sx - px) ^ 2 + (sy - py) ^ 2) + math.sqrt((qx - sx) ^ 2 + (qy - sy) ^ 2)
                if not bestL or l < bestL then best, bestL = { sx, sy }, l end
            end
        end
    end
    if not best then return nil end
    local mx, my = SR.ToMap(player.map, cp, best[1], best[2])
    if not mx then return nil end
    return { map = player.map, x = mx, y = my, r = 3, walk = true, detour = true, lw = job, tight = true, side = true }
end

-- strict (2026-12-11, routing B: after a stuck re-route 27-29 of ~50 aims were a later walk point you can't walk to
-- straight - the first one was within LEAD_MIN or "passed" - so the arrow pointed back into the wall): a walk point is
-- skipped only when the one after it can be walked to straight from here (ST.STUCK_STRICT)
local function Chain(route, player, room, strict)
    local out = {}
    if type(route) ~= "table" then return out end
    local k, lead = 1, {}
    while route[k] and route[k].walk and not route[k].id and not route[k].ramp and not route[k].goal do
        lead[#lead + 1] = route[k]
        k = k + 1
    end
    local nextStage = route[k]
    local LW, job = ns.LiveWalk, route.lw
    -- (2026-12-07, phase 6: Orgrimmar's Cleft of Shadow - the walk went one cell east round a ledge and back; its
    -- second point was nearer, so the arrow led straight into the ledge) the walk point nearest you is taken only when
    -- it can be walked to straight from here (the walking map's own rule), else an earlier one
    local cp, px, py = ns.Geo.World(player.map, player.x, player.y)
    local function InView(p)
        if not (job and LW and LW.Sees and p and cp == job.cont) then return true end
        local cq, qx, qy = ns.Geo.World(p.map, p.x, p.y)
        if cq ~= cp then return true end
        local ok, v = pcall(LW.Sees, job, px, py, qx, qy)
        return not ok or v ~= false
    end
    if #lead > 0 and nextStage then
        -- (from the piece of the walk nearest you: a walk found while you moved on starts behind you)
        local first, best = 1, nil
        for j, p in ipairs(lead) do
            local d = Yards(player, p)
            if d and (not best or d < best) then best, first = d, j end
        end
        -- (the nearest one behind a wall: back along the walk to one you can walk to; Org 40-50: never arrive 30 -> 27,
        -- wander 295 -> 291 FAIL lines. Also checking the "past it" step below made wander worse: +12 jumps)
        while first > 1 and not InView(lead[first]) do first = first - 1 end
        -- (2026-12-12, B03 FIRST_SEES: dk-obj-376 "fights" - the walk's first point was your own cell's middle 4 yd
        -- off, you stood "past it", so the arrow aimed at the next point across a wall the walking map marks) a point
        -- you can walk to straight is never left for one you can't
        local keepSeen = strict or ST.FIRST_SEES
        local function Hidden(q)
            return keepSeen and not InView(q) and (strict or InView(lead[first]))
        end
        if best and first < #lead then
            -- the nearest point: on to the next one when you are already past it (nearer the next than it is)
            local dn, pn = Yards(player, lead[first + 1]), Yards(lead[first], lead[first + 1])
            if dn and pn and dn < pn and not Hidden(lead[first + 1]) then first = first + 1 end
        end
        while first and lead[first] do
            local d = Yards(player, lead[first])
            if d and d > ST.LEAD_MIN then break end
            -- (strict: a near point stays when the one after it is behind a wall from here)
            if Hidden(lead[first + 1] or nextStage) then break end
            first = first + 1
        end
        if first and not lead[first] then first = nil end
        -- (never a first point whose straight line goes through a house you are not in: back to the walk's earlier
        -- point, the one before the corner)
        while first and first > 1 and ThroughRoom(player, lead[first], room) do first = first - 1 end
        -- (no turn: the only point is the goal cell's middle, or the next stage can be walked to straight from here)
        local near = first and Yards(lead[first], nextStage)
        if first and near and near <= ST.STRAIGHT_NEAR and first == #lead then first = nil end
        if first == nil and #lead > 0 and ThroughRoom(player, nextStage, room) then
            -- (straight to the next stage would go through a house: the walk's points stay)
            first = 1
            while lead[first + 1] and Yards(player, lead[first]) and Yards(player, lead[first]) <= ST.LEAD_MIN do first = first + 1 end
        end
        -- (the walk's last point right by the next stage - its goal cell's middle - is no turn of its own)
        if first and job and LW and LW.Sees and not ThroughRoom(player, nextStage, room) then
            local cn, nx, ny = ns.Geo.World(nextStage.map, nextStage.x, nextStage.y)
            if cp and cp == cn and cp == job.cont and LW.Sees(job, px, py, nx, ny) then first = nil end
        end
        if first then
            local side = ST.FIRST_SIDE and SidePoint(job, player, cp, px, py, lead[first], InView)
            if side then
                side.after = lead[first]
                out[#out + 1] = side
                ST.stats.firstSide = (ST.stats.firstSide or 0) + 1
            end
            for j = first, #lead do
                local p = lead[j]
                -- (the last one right by the next stage is no turn of its own)
                local nd = j == #lead and Yards(p, nextStage)
                if not (nd and nd <= ST.STRAIGHT_NEAR) then
                    local d = {}
                    for f, v in pairs(p) do d[f] = v end
                    d.detour, d.lw = true, job
                    -- the way on from it: the walk's next point (or the next stage)
                    d.after = lead[j + 1] or nextStage
                    out[#out + 1] = d
                end
            end
        end
    end
    for j = k, #route do
        local p = route[j]
        if not (p.walk and not p.id and not p.ramp and not p.goal) then out[#out + 1] = p end
    end
    out.lw = job
    return out
end

-- The first stage's straight line crosses a house / cave / crypt you are not in: a corner round it first (AroundRoom).
local function Corner(chain, player, room)
    local p = chain[1]
    if not ST.ROOM_CHECK or not p or p.gapFar then return end
    local rid = CrossedRoom(player, p, room)
    if not rid then return end
    local c = AroundRoom(player, p, rid)
    if c then table.insert(chain, 1, c) end
end

-- Builds the stage chain for target t from where you stand. A live walk still being searched: the graph's chain
-- now, the walk's turning point adopted when its search ends (ST.Aim). why: "target", "room", "zone", "reached".
local function Build(t, player, indoors, room, why)
    local SR = ns.SmartRoute
    ST.stats.builds = ST.stats.builds + 1
    SR.planFirst = ST.FIRST_SLICES
    local ok, route, how, job, args = pcall(SR.Plan, t, player.map, player.x, player.y, indoors, room)
    SR.planFirst = nil
    if not ok then ST.lastError = route route, how, job, args = nil, "error", nil, nil end
    -- (SR.Plan gives the graph's route meanwhile when the live walk is still being found)
    local pending = job and not job.done and job or nil
    -- (2026-12-07, phase 5: Orgrimmar's "poll 2" jumps - the quick stand-in, then the long walk a read later the other
    -- way) the long walk's search already ended and only its straightening is left: finished now (PULL_MS), so the
    -- first stage is the long walk's own
    local LW = ns.LiveWalk
    if pending and pending.pull and LW and LW.PullRun and args and SR.LiveRoute then
        local Cm = Co()
        local t0 = Cm and Cm.Ms and Cm.Ms() or 0
        local okp, fin = pcall(LW.PullRun, pending, t0, ST.PULL_MS)
        if okp and fin and not pending.failed then
            local okr, r = pcall(SR.LiveRoute, pending, args.map, args.rest, args.pre)
            if okr and r then
                route, how, pending = SR.RampFix(r, player.map, player.x, player.y), "live", nil
                ST.stats.pulled = (ST.stats.pulled or 0) + 1
            end
        end
    end
    -- (meanwhile a quick walk along the first LIVE_FIRST yd: its turning points lead until the long one is found)
    if pending and SR.QuickLive then
        local okq, quick = pcall(SR.QuickLive, job, player, args)
        if okq and quick then route, how = quick, "quick" end
    end
    if not route then
        if SR.PlanBase then
            local ok2, r2, h2 = pcall(SR.PlanBase, t, player.map, player.x, player.y, indoors, room)
            if ok2 and r2 then route, how = SR.RampFix(r2, player.map, player.x, player.y), h2 end
        end
    end
    local chain = Chain(route, player, room, ST.STUCK_STRICT and why == "stuck")
    if #chain == 0 or not chain[#chain].goal then
        chain[#chain + 1] = { map = t.map, x = t.x, y = t.y, r = t.r, goal = true }
    end
    Corner(chain, player, room)
    return { target = t, key = Key(t), route = chain, i = 1, room = room, why = why, how = "steady", plan = how,
        job = pending, args = pending and args or nil, cont = (ns.Geo.World(player.map, player.x, player.y)),
        at = Now(), steady = true, passed = {} }
end

-- Same stage? (a connector by id; any other point by place, within 5 yd)
local function Same(a, b)
    if not (a and b) then return false end
    if a.id or b.id then return a.id == b.id end
    if a.goal and b.goal then return true end
    local d = Yards(a, b)
    return d ~= nil and d <= 5
end

-- (phase 11) the stairs / ramp points already walked up for this target (passed["ramp:<id>"] = highest point reached)
-- are not led again while you are still by the ramp's top (RAMP_KEEP yd): a new chain planned at the top of the
-- stairs up to an NPC began again at their foot (the game gives no height: the plan can't tell you are up there)
ST.RAMP_KEEP = 15
local function SkipRamps(n, passed, player)
    if not passed then return end
    while n.route[n.i + 1] do
        local p = n.route[n.i]
        local done = p.ramp and p.ri and p.ri > 0 and passed["ramp:" .. p.ramp]
        if not (done and p.ri <= done.ri) then break end
        local d = Yards(player, done.top)
        if not (d and d <= ST.RAMP_KEEP) then break end
        n.i = n.i + 1
    end
end

-- (2026-12-12, FIRST_SIDE: wander jumps 2 -> 8 - a side point came in one chain and not the next) the side point and
-- the walk point after it count as one stage: a new chain that agrees but for the side point keeps the held stage.
-- chain from index i, cur = the stage held; changes the chain in place
local function SideAgree(chain, i, cur)
    if not (ST.FIRST_SIDE and cur and chain and chain[i]) then return end
    if chain[i].side and not cur.side and chain[i + 1] and Same(chain[i + 1], cur) then
        table.remove(chain, i)
    elseif cur.side and not chain[i].side and cur.after and Same(chain[i], cur.after) then
        table.insert(chain, i, cur)
    end
end

-- A new chain from here; the stage held now is kept when the new chain starts with it.
local function Rebuild(old, t, player, indoors, room, why)
    local st = Build(t, player, indoors, room, why)
    if why ~= "stuck" then SideAgree(st.route, st.i, old.route and old.route[old.i]) end
    -- never back to a stage passed on the way to this target
    while st.route[st.i + 1] and old.passed and st.route[st.i].id and old.passed[st.route[st.i].id] do st.i = st.i + 1 end
    SkipRamps(st, old.passed, player)
    st.passed = old.passed or {}
    local cur = old.route and old.route[old.i]
    -- (2026-12-11, routing B: a stuck re-route that kept the old chain led on along the old walk - the one you got stuck
    -- on - instead of the new walk found round the blocked step; STUCK_STRICT: the new chain is taken)
    if cur and Same(cur, st.route[st.i]) and not (ST.STUCK_STRICT and why == "stuck") then
        -- the same stage: the old chain stays as it was (no swap, no pulse), its room follows you
        ST.stats.keeps = ST.stats.keeps + 1
        old.room, old.cont = room, st.cont
        if st.job and not old.job then old.job, old.args = st.job, st.args end
        return old
    end
    -- (2026-12-07, phase 9: Brill's inn and town hall, Deathknell - wander "room" jumps) into / out of a room you walked
    -- through its door: the new chain's first stage is one further on in the chain you follow (passed on the way in),
    -- or the stage held is that room's own door point (you came through it) - moved on in the same chain, no swap
    local nf = st.route[st.i]
    if ST.ROOM_PASS and why == "room" and cur and nf and old.route then
        old.passed = old.passed or {}
        for k = old.i + 1, #old.route do
            if Same(old.route[k], nf) then
                for j = old.i, k - 1 do if old.route[j].id then old.passed[old.route[j].id] = true end end
                old.i, old.room, old.cont = k, room, st.cont
                ST.stats.roomPass = (ST.stats.roomPass or 0) + 1
                return old
            end
        end
        if cur.id and not cur.gapFar and (cur.room == room or cur.room == old.room) then
            local r = old.route
            old.passed[cur.id] = true
            for k = #r, old.i + 1, -1 do r[k] = nil end
            for k = st.i, #st.route do r[#r + 1] = st.route[k] end
            r.lw = st.route.lw
            old.i, old.room, old.cont, old.plan = old.i + 1, room, st.cont, st.plan
            old.job, old.args = st.job, st.args
            ST.stats.roomPass = (ST.stats.roomPass or 0) + 1
            return old
        end
    end
    return st
end

-- After a stuck re-route: the stage you got stuck at (sp) is still the first one = it is dropped, on to the next one.
-- (STUCK_STRICT: the new chain's own next one, and only when it can be walked to straight from here - else the new
-- chain's first point stays: the walk found from your surface leads there)
local function DropStuck(st, old, sp, player)
    if not ST.STUCK_STRICT then
        if st == old and sp.detour and st.route[st.i] == sp and st.route[st.i + 1] then st.i = st.i + 1 end
        return
    end
    local p, nx = st.route[st.i], st.route[st.i + 1]
    if not (sp.detour and p and p.detour and nx and Same(p, sp)) then return end
    local LW, job = ns.LiveWalk, p.lw or st.route.lw
    if job and LW and LW.Sees then
        local cp, px, py = ns.Geo.World(player.map, player.x, player.y)
        local cn, qx, qy = ns.Geo.World(nx.map, nx.x, nx.y)
        if cp and cp == cn and cp == job.cont then
            local ok, v = pcall(LW.Sees, job, px, py, qx, qy)
            if ok and v == false then ST.stats.stuckKeep = (ST.stats.stuckKeep or 0) + 1 return end
        end
    end
    st.i = st.i + 1
end

-- Reached? A connector / ramp point by its radius; a turning point within DETOUR_AT, or within the detour radius once
-- the way on can be walked straight from here (or you are nearer the way on than the point is: passed it).
local function Reached(p, player)
    local d = Yards(player, p)
    if not d then return false end
    if p.detour then
        -- (PIN_BACK) the point you were taken back to: only right at it, or once the stage after it is in view
        if p.back then
            if d <= ST.DETOUR_TIGHT then return true end
            local LW, job, a = ns.LiveWalk, p.lw, p.after
            if not (job and LW and LW.Sees and a) then return d <= ST.DETOUR_AT end
            local cp, px, py = ns.Geo.World(player.map, player.x, player.y)
            local ca, ax, ay = ns.Geo.World(a.map, a.x, a.y)
            if not (cp and cp == ca and cp == job.cont) then return d <= ST.DETOUR_AT end
            local ok, v = pcall(LW.Sees, job, px, py, ax, ay)
            return ok and v == true
        end
        if d <= ST.DETOUR_AT then
            -- (AT_SEES) outdoors, a turning point whose way on is behind a wall corner from here: only right at it
            if not ST.AT_SEES or d <= ST.DETOUR_TIGHT or p.around or Indoors() == true then return true end
            local LW, job, a = ns.LiveWalk, p.lw, p.after
            -- (the way on: the walk's next point or the goal; never a door / ramp / ride point - their own rules)
            if not (job and LW and LW.Sees and a) or a.id or a.ramp or a.gapFar or not (a.walk or a.detour or a.goal) then return true end
            local cp, px, py = ns.Geo.World(player.map, player.x, player.y)
            local ca, ax, ay = ns.Geo.World(a.map, a.x, a.y)
            if not (cp and cp == ca and cp == job.cont) then return true end
            local ok, v = pcall(LW.Sees, job, px, py, ax, ay)
            if not ok or v ~= false then return true end
            ST.stats.atTight = (ST.stats.atTight or 0) + 1
            return false
        end
        local R = Mounted() and ST.DETOUR_MOUNT or ST.DETOUR_FOOT
        -- (a corner round a house: passed once the way on clears the house)
        if p.around then return d <= R and CrossedRoom(player, p.after, nil) ~= p.around end
        -- (phase 3, routing_start_rooms: up the Northshire abbey's stairs a turn on the landing was passed 4 yd early
        -- - the walking map's "way on in view" is one floor's - and the next leg ran into the railing) indoors a
        -- turning point is passed only at DETOUR_AT
        if Indoors() == true then return false end
        local LW, job, a = ns.LiveWalk, p.lw, p.after
        if not (job and LW and LW.Sees and a) then return d <= R end
        local cp, px, py = ns.Geo.World(player.map, player.x, player.y)
        local ca, ax, ay = ns.Geo.World(a.map, a.x, a.y)
        if not (cp and cp == ca and cp == job.cont) then return d <= R end
        -- (the walk's own reach radius at a turn: 3-6 yd, 2.5 by a wall; the way on must be walkable straight)
        local rr = math.max(p.r or 3, ST.DETOUR_AT)
        -- (from your level: LiveSearch LW.Here, level by continuity)
        return d <= rr and LW.Sees(job, px, py, ax, ay) and true or false
    end
    if p.gapFar then return false end   -- a ride's far end: reached by the room you come into there
    local SR = ns.SmartRoute
    local r = p.r or (SR.RADIUS and SR.RADIUS[p.kind]) or 3
    if p.door and r < 3 then r = 3 end
    return d <= r
end

-- (SEE_AGAIN) the stage p walkable straight from where you stand on the walking map: true / false, nil = not known
-- (no walking map here, another continent, a door / ramp / ride, too far)
local function StageSees(st, p, player, pc, pwx, pwy)
    local LW = ns.LiveWalk
    if not (p and LW and LW.Sees) or p.id or p.ramp or p.gapFar or not (p.detour or p.goal) then return nil end
    local d = Yards(player, p)
    if not d or d > ST.SEE_AGAIN_FAR then return nil end
    local job = p.lw or st.route.lw
    if p.goal and not (job and job.cont == pc) and LW.Ctx then
        local ok, j = pcall(LW.Ctx, pc)
        job = ok and j or nil
    end
    if not (job and job.cont == pc) then return nil end
    local cq, qx, qy = ns.Geo.World(p.map, p.x, p.y)
    if cq ~= pc then return nil end
    local ok, v = pcall(LW.Sees, job, pwx, pwy, qx, qy)
    if not ok then return nil end
    return v ~= false
end

-- (PIN_BACK) a point near you the stage p can be walked to straight from, and you can walk to straight: the walk's
-- point before p (you were counted past it a few yards early), else the middle of the walking map's cell you stand in.
-- A turning point { back = true } (reached only right at it, or once p is in view), or nil.
local function BackPoint(st, p, player, pc, pwx, pwy)
    local LW = ns.LiveWalk
    local job = p.lw or st.route.lw
    if not (LW and LW.Sees and job and job.cont == pc) then return nil end
    local cq, qx, qy = ns.Geo.World(p.map, p.x, p.y)
    if cq ~= pc then return nil end
    local cands = {}
    local b = st.route[st.i - 1]
    if b and Num(b.x) and Num(b.y) and b.map == player.map and not (b.id or b.ramp or b.gapFar) then
        local cb, bx, by = ns.Geo.World(b.map, b.x, b.y)
        if cb == pc then cands[#cands + 1] = { bx, by } end
    end
    local h, c = LW.here, LW.Ctx and LW.Ctx(pc)
    local D = c and c.D
    if h and h.cont == pc and D and Num(D.cs) and D.cs > 0 and Num(h.gx) and Num(h.gy) then
        cands[#cands + 1] = { D.x0 + (h.gx + 0.5) * D.cs, D.y0 + (h.gy + 0.5) * D.cs }
    end
    for _, w in ipairs(cands) do
        local d = math.sqrt((w[1] - pwx) ^ 2 + (w[2] - pwy) ^ 2)
        if d > 0.5 and d <= ST.PIN_BACK_YD then
            local ok1, v1 = pcall(LW.Sees, job, pwx, pwy, w[1], w[2])
            local ok2, v2 = false, false
            if ok1 and v1 then ok2, v2 = pcall(LW.Sees, job, w[1], w[2], qx, qy) end
            if ok2 and v2 then
                local SR = ns.SmartRoute
                local mx, my = SR.ToMap(player.map, pc, w[1], w[2])
                if mx then
                    return { map = player.map, x = mx, y = my, detour = true, back = true, after = p, lw = job, r = ST.DETOUR_TIGHT }
                end
            end
        end
    end
    return nil
end

-- Yards left along the chain (you -> the stage -> ... -> the goal)
local function Left(st, player)
    local sum, prev = 0, player
    for k = st.i, #st.route do
        local p = st.route[k]
        if not p.gapFar then
            local d = Yards(prev, p)
            if not d then return nil end
            sum = sum + d
        end
        prev = p
    end
    return sum
end

function ST.Reset()
    local SR = ns.SmartRoute
    if SR and SR.state and SR.state.steady then SR.state = nil end
    -- (2026-12-11, routing E) every piece of the steady arrow's session memory: the offline walks call it per walk
    -- (a STILL_AGAIN / STILL_GOAL count from the walk before at the same spot and target changed this walk's verdict)
    ST.shown, ST.stillGoal, ST.stillAgain, ST.heldFor, ST.pinLast, ST.stillArea = nil, nil, nil, nil, nil, nil
end

local function Bump(k, n) ST.stats[k] = (ST.stats[k] or 0) + (n or 1) end

-- ------------------------------------------------------------------ hold the best point (2026-12-11)
-- The found walk's line (its start, then its points; world yards): how far (x, y) is from it and how far along it the
-- nearest spot on it lies. nil when the walk has no points.
local function OnLine(job, x, y)
    local pts = job and job.points
    if not (pts and #pts > 0 and Num(job.ax) and Num(job.ay)) then return nil end
    local ax, ay, run = job.ax, job.ay, 0
    local best, at
    for _, q in ipairs(pts) do
        local bx, by = q[1], q[2]
        local vx, vy = bx - ax, by - ay
        local l2 = vx * vx + vy * vy
        local u = l2 > 0 and math.max(0, math.min(1, ((x - ax) * vx + (y - ay) * vy) / l2)) or 0
        local d = math.sqrt((x - ax - u * vx) ^ 2 + (y - ay - u * vy) ^ 2)
        local len = math.sqrt(l2)
        if not best or d < best then best, at = d, run + u * len end
        run = run + len
        ax, ay = bx, by
    end
    return best, at
end

-- The held stand-in point p lies on the walk found (within HOLD_ON_YD): the index in the found chain of the first stage
-- past it along the walk (the chain after p), else nil.
local function HeldOnWalk(job, p, chain)
    local cp, px, py = ns.Geo.World(p.map, p.x, p.y)
    if not (cp and job and cp == job.cont) then return nil end
    local d, at = OnLine(job, px, py)
    if not (d and d <= ST.HOLD_ON_YD) then return nil end
    for k = 1, #chain do
        local c = chain[k]
        if c.goal or c.id or c.ramp or c.gapFar then return k end
        local cc, cx, cy = ns.Geo.World(c.map, c.x, c.y)
        if cc ~= cp then return k end
        local _, ck = OnLine(job, cx, cy)
        if ck and ck > at + 1 then return k end
    end
    return nil
end

-- ------------------------------------------------------------------ the eased turn (2026-12-11)
local function Wrap(a)
    a = (a + math.pi) % (2 * math.pi) - math.pi
    return a
end

-- (2026-12-11, routing E: wall turn) true when the walking map has no step from your cell (any surface the floor
-- tracker holds you on) one step's way along bearing b (radians, world); false when it has one or can't tell
local function WallAt(pc, pwx, pwy, b)
    local LW = ns.LiveWalk
    local h = LW and LW.here
    if not (h and h.cont == pc and h.nodes and h.nodes[1] and LW.Ctx and LW.LinkTo and LW.Split) then return false end
    local c = LW.Ctx(pc)
    local D = c and c.D
    if not (D and c.V and Num(D.cs) and D.cs > 0) then return false end
    local gx, gy = math.floor((pwx - D.x0) / D.cs), math.floor((pwy - D.y0) / D.cs)
    if gx ~= h.gx or gy ~= h.gy then return false end
    local r = math.max(2, D.cs)
    local tx = math.floor((pwx + math.cos(b) * r - D.x0) / D.cs)
    local ty = math.floor((pwy + math.sin(b) * r - D.y0) / D.cs)
    if (tx == gx and ty == gy) or math.abs(tx - gx) > 1 or math.abs(ty - gy) > 1 then return false end
    for _, id in ipairs(h.nodes) do
        local _, _, l = LW.Split(c.GY, id)
        if LW.LinkTo(c.V, gx, gy, l, tx, ty) ~= 0 then return false end
    end
    return true
end
ST.WallAt = WallAt   -- (tests)
-- a turn of `ang` radians from b0 the `sign` way round in steps of `step`: does a read on the way show a wall - one
-- with no walking-map step, or toward the wall just hit (`wall`: its unit vector, world; WALL_FACE)? (reads)
local function WallOnWay(pc, pwx, pwy, b0, sign, ang, step, wall)
    local n = math.ceil(ang / step - 1e-9)
    for k = 1, n - 1 do
        local bk = b0 + sign * k * step
        if (wall and math.cos(bk) * wall[1] + math.sin(bk) * wall[2] > ST.WALL_FACE) or WallAt(pc, pwx, pwy, bk) then
            return true, n
        end
    end
    return false, n
end
-- (routing E) the wall just hit, from the way you pushed (bearing b) and how you moved (mx, my world yd): the part of
-- the push the wall took (you slid along it), as a unit vector; the push itself when you hardly moved
local function WallHit(b, mx, my)
    local px, py = math.cos(b), math.sin(b)
    local m = math.sqrt(mx * mx + my * my)
    if m < 0.2 then return { px, py } end
    local sx, sy = mx / m, my / m
    local d = px * sx + py * sy
    local bx, by = px - d * sx, py - d * sy
    local bl = math.sqrt(bx * bx + by * by)
    if bl < 0.2 then return { px, py } end
    return { bx / bl, by / bl }
end

-- Starts a turn from the direction shown last read (ST.shown) for the same target on the same continent.
-- pinned: (routing E) a stuck / floor turn while you are pinned against a wall (WALL_TURN): true, or the wall just
-- hit (WallHit's unit vector)
local function StartTurn(st, why, pc, pwx, pwy, pinned)
    local sh = ST.shown
    if not (ST.TURN and sh and sh.key == st.key and sh.cont == pc and Num(sh.b) and sh.n == ST.stats.polls - 1) then return end
    local pin = pinned and (why == "stuck" or why == "floor") or nil
    st.turn = { b = sh.b, x0 = pwx, y0 = pwy, t = sh.t, why = why, reads = 0, deg = 0,
        pin = pin and true or nil, wall = pin and type(pinned) == "table" and pinned or nil }
end
ST.StartTurn = StartTurn   -- (tests: a turn from a chosen direction)

-- The point to show for the real one: on a turn, the real point's distance along the eased direction.
local function Turned(st, real, isGoal, pc, pwx, pwy, map)
    local tr = st.turn
    local cr, rx, ry = ns.Geo.World(real.map, real.x, real.y)
    if not (cr and cr == pc) then st.turn = nil return nil end
    local dist = math.sqrt((rx - pwx) ^ 2 + (ry - pwy) ^ 2)
    local b = math.atan2(ry - pwy, rx - pwx)
    if tr then
        local stop = (ST.TURN_END_YD > 0 and math.sqrt((pwx - tr.x0) ^ 2 + (pwy - tr.y0) ^ 2) >= ST.TURN_END_YD)
            or (isGoal and dist <= ST.TURN_NEAR) or dist < 1
        local diff = Wrap(b - tr.b)
        -- (a hand-over to the opposite way: decided once, at the turn's start)
        -- (the fewest reads at most TURN_OPP_STEP each, split evenly: 170 deg = 4 reads of 42.5 instead of 5 of 40)
        if tr.reads == 0 and tr.step == nil then
            local ad = math.deg(math.abs(diff))
            tr.step = ST.TURN_DEG
            if tr.why == "handover" and (ST.TURN_OPP_STEP or 0) > ST.TURN_DEG and ad > (ST.TURN_OPP_DEG or 180) then
                local n = math.ceil(ad / ST.TURN_OPP_STEP)
                if ad / n > ST.TURN_DEG then tr.step = ad / n Bump("turnFast") end
            end
            -- (routing E, WALL_TURN) pinned against a wall: never sweep along it - the other way round, or at once
            if tr.pin and ST.WALL_TURN and not stop then
                local s0, sg = math.rad(tr.step), diff > 0 and 1 or -1
                if math.abs(diff) > s0 and WallOnWay(pc, pwx, pwy, tr.b, sg, math.abs(diff), s0, tr.wall) then
                    local wall2, n2 = WallOnWay(pc, pwx, pwy, tr.b, -sg, 2 * math.pi - math.abs(diff), s0, tr.wall)
                    if not wall2 and n2 <= ST.WALL_OTHER_READS then
                        tr.dir = -sg
                        Bump("wallOther")
                    elseif ST.WALL_SNAP then
                        st.turn = nil
                        Bump("wallSnap")
                        ST.shown = { key = st.key, cont = pc, b = b, t = Now(), n = ST.stats.polls }
                        return nil
                    end
                end
            end
        end
        local step = math.rad(tr.step or ST.TURN_DEG)
        -- (WALL_TURN: the long way round - what is left that way)
        local left = math.abs(diff)
        if tr.dir then
            left = (tr.dir * (b - tr.b)) % (2 * math.pi)
            if left > 2 * math.pi - step then left = 0 end
        end
        if stop or left <= step then
            st.turn = nil
        else
            local now = Now()
            -- (one step a read: a second ask in the same read - an arrow update - shows the same direction)
            if now == 0 or not tr.t or now - tr.t >= ST.TURN_READ then
                tr.b = Wrap(tr.b + (tr.dir or (diff > 0 and 1 or -1)) * step)
                tr.t, tr.reads, tr.deg = now, tr.reads + 1, tr.deg + (tr.step or ST.TURN_DEG)
                Bump("turnReads")
                if tr.reads == 1 then Bump("turns") end
                if tr.reads > (ST.stats.turnMax or 0) then ST.stats.turnMax = tr.reads end
                if tr.reads == 4 then Bump("turnLong") end
            end
            local SR = ns.SmartRoute
            local mx, my = SR.ToMap(map, pc, pwx + math.cos(tr.b) * dist, pwy + math.sin(tr.b) * dist)
            if not mx then st.turn = nil return nil end
            ST.shown = { key = st.key, cont = pc, b = tr.b, t = tr.t, n = ST.stats.polls }
            return { map = map, x = mx, y = my, turn = true, step = tr.step }
        end
    end
    ST.shown = { key = st.key, cont = pc, b = b, t = Now(), n = ST.stats.polls }
    return nil
end

-- The poll (UI\Arrow.lua ReadPosition through SmartRoute.Aim, every 0.25 s): the stage point and its info, or (t, nil)
-- at the goal (the arrow points straight at it; "Arrived" is the arrow's).
function ST.Aim(t, map, x, y)
    local SR = ns.SmartRoute
    if not (t and Num(map) and Num(x) and Num(y) and Num(t.map) and Num(t.x) and Num(t.y)) then return t, nil end
    ST.stats.polls = ST.stats.polls + 1
    local player = { map = map, x = x, y = y }
    local pc, pwx, pwy = ns.Geo.World(map, x, y)
    if not pc then return t, nil end
    local indoors = Indoors()
    -- (the walking map's floor tracker follows you on every read: a turning point is worked out from your floor)
    local LW = ns.LiveWalk
    if SR.LIVE and LW and LW.raw and LW.raw[pc] and LW.Here then
        -- (level by continuity: at a fork the tracker takes the way the walk you follow goes)
        local s0 = SR.state
        local p0 = s0 and s0.steady and s0.route and s0.route[s0.i]
        LW.prefer = (p0 and p0.lw) or (s0 and s0.steady and s0.route and s0.route.lw) or nil
        LW.Here(pc, pwx, pwy, indoors)
    end
    -- (routing E, WALL_TURN) pinned against a wall this read: running, moved under PIN_SHARE of your speed since the
    -- last read, and the way shown last read has no step on the walking map
    local pinned = false
    if ST.WALL_TURN then
        local lp, now, C0 = ST.pinLast, Now(), Co()
        local cur
        if C0 and C0.RunSpeed then cur = select(2, C0.RunSpeed()) end
        local dt = lp and now - lp.t
        local d = lp and lp.map == map and Yards(lp, player)
        local sh = ST.shown
        if d and Num(cur) and cur > 0 and dt and dt > 0 and dt <= 1 and d < ST.PIN_SHARE * cur * dt
            and sh and sh.cont == pc and Num(sh.b) and sh.n == ST.stats.polls - 1
            and (not ST.PIN_WALL or WallAt(pc, pwx, pwy, sh.b)) then
            -- (the wall just hit: what of your push it took, from how you slid)
            local lc, lx, ly = ns.Geo.World(lp.map, lp.x, lp.y)
            pinned = (lc == pc and lx) and WallHit(sh.b, pwx - lx, pwy - ly) or true
        end
        ST.pinLast = { map = map, x = x, y = y, t = now }
    end
    local st = SR.state
    local combat = InCombat()
    -- (2026-12-11 arrival) stuck next to the goal and counted as arrived (Engine\Arrival.lua): no more stuck
    -- re-routes or goal turns for this target
    local AR = ns.Arrival
    local arrived = AR and AR.Here and AR.Here(t) or false
    local ease = nil   -- (2026-12-11) a re-route this read that turns the arrow TURN_DEG a read: why
    if not (st and st.steady and st.target == t) then
        -- a new target (or the same spot as a new table: a step refreshed): built from here
        local room = RoomHere(map, x, y, indoors, st and st.room, nil, true)
        if st and st.steady and st.key == Key(t) then
            st.target = t
        else
            st = Build(t, player, indoors, room, "target")
            SR.state = st
        end
    end
    -- the walk search of this stage ended: its turning point taken (part of the stage's start)
    if st.job and st.job.done then
        local job, args = st.job, st.args
        st.job, st.args = nil, nil
        if not job.failed and args and SR.LiveRoute then
            local ok, route = pcall(SR.LiveRoute, job, args.map, args.rest, args.pre)
            if ok and route then
                local chain = Chain(SR.RampFix(route, map, x, y), player, st.room, ST.STUCK_STRICT and st.why == "stuck")
                Corner(chain, player, st.room)
                SideAgree(chain, 1, st.route[st.i])
                -- (phase 8) the found walk's first stage is the one just reached (you stepped off it while it was
                -- found): already done, the walk goes on from its next one
                local back = st.route[st.i - 1]
                if ST.REACHED_KEEP and #chain > 1 and back and not back.goal and Same(chain[1], back) then
                    table.remove(chain, 1)
                end
                local cur = st.route[st.i]
                local k0 = ST.HOLD_BEST and cur and cur.bestHold and #chain > 0 and chain[#chain].goal
                    and not Same(chain[1], cur) and HeldOnWalk(job, cur, chain)
                if k0 then
                    -- (2026-12-11, hold best) the held stand-in point is on the walk found: kept until reached, the
                    -- found walk's stages after it follow (no swap)
                    local r = st.route
                    for k = #r, st.i + 1, -1 do r[k] = nil end
                    for k = k0, #chain do r[#r + 1] = chain[k] end
                    r.lw = chain.lw
                    if cur.detour then cur.after, cur.lw = chain[k0], chain.lw end
                    cur.bestHold = nil
                    st.plan = "live"
                    Bump("holdKept")
                elseif #chain > 0 and chain[#chain].goal and not Same(chain[1], st.route[st.i]) then
                    ST.stats.adopted = ST.stats.adopted + 1
                    if ST.HOLD_BEST and cur and cur.bestHold then
                        -- (the held point is off the walk found: the arrow turns to the new stage, TURN_DEG a read)
                        ease = "handover"
                        Bump("holdHanded")
                    end
                    local n = { target = t, key = st.key, route = chain, i = 1, room = st.room, why = "live", how = "steady",
                        plan = "live", cont = st.cont, at = Now(), steady = true, passed = st.passed }
                    st = n
                    SR.state = st
                elseif #chain > 1 and chain[#chain].goal and ST.SPLICE then
                    -- (2026-12-07, phase 7) the long walk agrees with the stand-in's stage: the stage stays (no swap),
                    -- the stages after it are the long walk's (the stand-in only knew the way to where the search
                    -- had got, then straight on)
                    local r = st.route
                    for k = #r, st.i + 1, -1 do r[k] = nil end
                    for k = 2, #chain do r[#r + 1] = chain[k] end
                    r.lw = chain.lw
                    if r[st.i] and r[st.i].detour then r[st.i].after, r[st.i].lw = chain[1].after or chain[2], chain.lw end
                    st.plan = "live"
                    ST.stats.spliced = (ST.stats.spliced or 0) + 1
                end
            end
        end
    end
    -- another continent: built again
    if st.cont ~= pc and not combat then
        st = Rebuild(st, t, player, indoors, RoomHere(map, x, y, indoors, nil, nil, true), "zone")
        st.turn, ease = nil, nil
        SR.state = st
    end
    -- another room for ROOM_POLLS reads in a row: built again from the room you are in
    local room = RoomHere(map, x, y, indoors, st.room, st.route and st.route[st.i])
    if room ~= st.room then
        if st.roomNew == room then st.roomPolls = (st.roomPolls or 0) + 1 else st.roomNew, st.roomPolls = room, 1 end
        if st.roomPolls >= ST.ROOM_POLLS and not combat then
            ST.stats.rooms = ST.stats.rooms + 1
            -- (part 3: a room re-route turns TURN_DEG a read; walked on through the door in the same chain doesn't)
            local pass0 = ST.stats.roomPass or 0
            st = Rebuild(st, t, player, indoors, room, "room")
            if (ST.stats.roomPass or 0) == pass0 then ease = "room" end
            st.room, st.roomNew, st.roomPolls = room, nil, 0
            SR.state = st
        end
    else
        st.roomNew, st.roomPolls = nil, 0
    end
    -- (2026-12-07, phase 5: level by continuity) the walking map's tracker corrected the level it takes you to be on
    -- (the walk showed it can't be yours - LiveSearch LW.Here): the chain was worked out from the wrong floor, built
    -- again from yours (the same stage kept when the new chain agrees: no swap)
    local gen = LW and LW.here and LW.here.cont == pc and LW.here.gen or nil
    if st.levelGen == nil or gen == nil then st.levelGen = gen
    elseif gen ~= st.levelGen and not combat then
        ST.stats.floors = (ST.stats.floors or 0) + 1
        st = Rebuild(st, t, player, indoors, room, "floor")
        st.levelGen = gen
        ease = "floor"
        SR.state = st
    end
    -- reached: on to the next stage (a few in one read when you cut past them); past a connector / ramp point (out of
    -- combat) the chain is built again from there (the next stretch's own turning points); a turning point reached just
    -- hands on to the next one of the same walk
    local moved = false
    for _ = 1, 4 do
        local p = st.route[st.i]
        if not p or p.goal or not Reached(p, player) then break end
        ST.stats.reached = ST.stats.reached + 1
        if p.id then st.passed[p.id] = true end
        if p.ramp and p.ri and p.ri > 0 then
            local key = "ramp:" .. p.ramp
            local was = st.passed[key]
            if not was or p.ri > was.ri then st.passed[key] = { ri = p.ri, top = p } end
        end
        st.i = st.i + 1
        moved = true
    end
    -- (SEE_AGAIN, B03) the stage held: still walkable straight from here? Lost from view since it was last looked at
    -- (you went another way) = built again from here
    if ST.SEE_AGAIN and not moved and not combat and not arrived then
        local p = st.route[st.i]
        local here = { map = player.map, x = player.x, y = player.y }
        local walked = p and st.seeFor == p and Yards(player, st.seeP) or 0
        if st.seeFor ~= p then
            st.seeFor, st.seeP, st.seeOk, st.seeD = p, here, StageSees(st, p, player, pc, pwx, pwy), Yards(player, p)
        elseif walked >= ST.SEE_AGAIN_YD then
            local v = StageSees(st, p, player, pc, pwx, pwy)
            local dNow, dWas = Yards(player, p), st.seeD
            st.seeP, st.seeD = here, dNow
            -- (only when you went another way - not nearer the stage by SEE_AGAIN_SHARE of what you walked: following
            -- the arrow, a line the walking map loses for a moment (its floor tracker, a roof cell) re-planned and
            -- flipped the hint text back and forth - test run 20261212-124539-42e5: wander text flicker 5 -> 19)
            local off = not (dNow and dWas) or (dWas - dNow) < ST.SEE_AGAIN_SHARE * walked
            if st.seeOk == true and v == false and off then
                Bump("seeAgain")
                st = Rebuild(st, t, player, indoors, RoomHere(map, x, y, indoors, st.room), "see")
                local np = st.route[st.i]
                st.seeFor, st.seeP, st.seeOk, st.seeD = np, here, StageSees(st, np, player, pc, pwx, pwy), Yards(player, np)
                if np ~= p then ease = "see" end
                SR.state = st
            elseif not (st.seeOk == true and v == false) then
                -- (lost while you head for it: still counted as seen, so going another way from here re-plans)
                st.seeOk = v
            end
        end
    end
    -- (OFF_LINE, B15 / B13) off the way the held stage was started on: built again from here
    if ST.OFF_LINE then
        local p = st.route[st.i]
        if st.legFor ~= p then
            st.legFor, st.legFrom = p, { map = player.map, x = player.x, y = player.y }
        elseif p and not moved and not combat and not arrived and not p.id and not p.ramp and not p.gapFar
            and (p.detour or p.goal) and st.legFrom then
            local cf, fx, fy = ns.Geo.World(st.legFrom.map, st.legFrom.x, st.legFrom.y)
            local cq, qx, qy = ns.Geo.World(p.map, p.x, p.y)
            if cf == pc and cq == pc then
                local vx, vy = qx - fx, qy - fy
                local l2 = vx * vx + vy * vy
                local u = l2 > 0 and math.max(0, math.min(1, ((pwx - fx) * vx + (pwy - fy) * vy) / l2)) or 0
                local off = math.sqrt((pwx - fx - u * vx) ^ 2 + (pwy - fy - u * vy) ^ 2)
                if off >= ST.OFF_LINE_YD then
                    Bump("offLine")
                    st = Rebuild(st, t, player, indoors, RoomHere(map, x, y, indoors, st.room), "off")
                    local np = st.route[st.i]
                    st.legFor, st.legFrom = np, { map = player.map, x = player.x, y = player.y }
                    st.seeFor, st.seeP, st.seeOk, st.seeD = np, st.legFrom, StageSees(st, np, player, pc, pwx, pwy), Yards(player, np)
                    if np ~= p then ease = "see" end
                    SR.state = st
                end
            end
        end
    end
    -- (PIN_BACK, B13 round 2) pinned against something while the walking map itself says the stage held can't be walked
    -- to straight from here: back to the point you came by, the one it can be walked to from
    -- (counted once per read: a second ask in the same read - the spot arrow's own - sees no time passed, never pinned)
    local nowPB = Now()
    if ST.PIN_BACK and st.pinBackT ~= nowPB then
        st.pinBackT = nowPB
        local p = st.route[st.i]
        local ok = pinned and not moved and not combat and not arrived and p and st.pinBackFor ~= p
            and StageSees(st, p, player, pc, pwx, pwy) == false
        st.pinBackN = ok and (st.pinBackN or 0) + 1 or 0
        if ok and st.pinBackN >= ST.PIN_BACK_N then
            st.pinBackN, st.pinBackFor = 0, p
            local q = BackPoint(st, p, player, pc, pwx, pwy)
            if q then
                table.insert(st.route, st.i, q)
                Bump("pinBack")
                st.stillP, st.stillAt = nil, nil
                ease = "stuck"
            else
                Bump("pinBackNone")
            end
        end
    end
    -- blocked (2026-12-07, Orgrimmar 40-50 step 1: a turning point the walking map takes for open ground behind a wall
    -- corner): trying to move for BLOCKED_S s without getting BLOCKED_GAIN yd nearer the stage, out of combat = the
    -- chain is built again from here (the same stage stays when the new walk agrees: no swap)
    local sp = st.route[st.i]
    local dsp = sp and not sp.goal and Yards(player, sp)
    local C = Co()
    -- (2026-12-11 fix, routing H: RunSpeed's first value is the run speed, never 0 - "trying" read the current speed,
    -- the second; unknown = not trying)
    local trying = true
    if C and C.RunSpeed then
        local _, curSpd = C.RunSpeed()
        trying = type(curSpd) == "number" and curSpd > 0
    end
    if ST.BLOCKED and dsp and trying and not combat and not moved and not arrived then
        if not st.bestD or dsp < st.bestD - ST.BLOCKED_GAIN then st.bestD, st.bestAt = dsp, Now()
        elseif Now() - (st.bestAt or Now()) >= ST.BLOCKED_S then
            ST.stats.blocked = (ST.stats.blocked or 0) + 1
            if LW and LW.Doubt and sp.lw then
                -- (B13) the way you were held back tells which surface you stand on (LW.DOUBT_DIR)
                local cp, px, py = ns.Geo.World(player.map, player.x, player.y)
                local ca, ax, ay = ns.Geo.World(sp.map, sp.x, sp.y)
                if not (cp and cp == ca) then px, py, ax, ay = nil, nil, nil, nil end
                pcall(LW.Doubt, sp.lw, px, py, ax, ay)
            end
            local old = st
            st = Rebuild(st, t, player, indoors, RoomHere(map, x, y, indoors, st.room), "stuck")
            st.bestD, st.bestAt = nil, nil
            -- (the same chain kept: its stage is still blocked, so the turning point is dropped - on to the next one)
            DropStuck(st, old, sp, player)
            ease = "stuck"
            SR.state = st
        end
    elseif moved or not dsp then
        st.bestD, st.bestAt = nil, nil
    end
    -- (2026-12-11, routing B: Darkshore -> Westfall from the landing ended pinned 26 yd from the Sentinel Hill goal - the
    -- tracker on the surface above yours, the arrow straight at the goal - and STILL never looked at the goal stage)
    -- STILL_GOAL: pinned on the way to the goal itself (farther than STILL_GOAL_YD) counts too, at most STILL_GOAL_N
    -- times per target and spot (STILL_GOAL_MOVE yd)
    local gsp = ST.STILL_GOAL and sp and sp.goal and not dsp and Yards(player, sp)
    if gsp and gsp <= ST.STILL_GOAL_YD then gsp = nil end
    if gsp then
        local g = ST.stillGoal
        if g and g.key == st.key and g.n >= ST.STILL_GOAL_N and (Yards(player, g.at) or 1e9) < ST.STILL_GOAL_MOVE then gsp = nil end
    end
    -- (STILL_AGAIN: the same spot, re-routed STILL_AGAIN_MAX times already: no more until you moved off it)
    local sa = ST.STILL_AGAIN and ST.stillAgain
    if sa and not (sa.key == st.key and (Yards(player, sa.at) or 1e9) <= ST.STILL_AGAIN_YD) then sa = nil end
    -- (STILL_AREA: repeats of stuck re-routes for this target round here: the next one waits longer)
    local sar = ST.STILL_AREA and ST.stillArea
    if sar and not (sar.key == st.key and (Yards(player, sar.at) or 1e9) <= ST.STILL_AREA_YD) then sar = nil end
    if ST.STILL and (dsp or gsp) and not combat and not moved and not arrived and st.stillFor ~= sp
        and not (sa and sa.n >= ST.STILL_AGAIN_MAX) then
        local _, cur = nil, nil
        if C and C.RunSpeed then _, cur = C.RunSpeed() end
        local sp0 = st.stillP
        if not (cur and cur > 0) or not sp0 or (Yards(player, sp0) or 0) > ST.STILL_YD then
            st.stillP, st.stillAt = { map = player.map, x = player.x, y = player.y }, Now()
        elseif Now() - (st.stillAt or Now()) >= ((st.room == nil and indoors ~= true) and (ST.STILL_S_OPEN or ST.STILL_S) or ST.STILL_S)
            * (sar and 2 ^ math.min(sar.n, ST.STILL_AREA_MAX) or 1) then
            ST.stats.still = (ST.stats.still or 0) + 1
            if ST.STILL_AREA and not sar then
                sar = { key = st.key, n = 0, pts = {}, at = { map = player.map, x = player.x, y = player.y } }
                ST.stillArea = sar
            end
            -- (2026-12-11) once per stage: the step you ran into is remembered (LW.Block, as the walking arrow's
            -- stuck rule) so the new walk goes round it
            st.stillFor = sp
            -- (the goal: its walk, else the walking map of this continent - a straight line has no walk)
            local lw = sp.lw
            if not lw and gsp then
                lw = st.route.lw
                if not (lw and lw.cont == pc) and LW and LW.Ctx then lw = LW.Ctx(pc) end
                local g = ST.stillGoal
                if g and g.key == st.key and (Yards(player, g.at) or 1e9) < ST.STILL_GOAL_MOVE then g.n = g.n + 1
                else ST.stillGoal = { key = st.key, n = 1, at = { map = player.map, x = player.x, y = player.y } } end
                ST.stats.stillGoal = (ST.stats.stillGoal or 0) + 1
            end
            -- (STILL_AGAIN) the same spot and point as the last stuck re-route: every way into the cell ahead
            local again = false
            if ST.STILL_AGAIN then
                if sa and Same(sa.sp, sp) then sa.n = sa.n + 1 again = true
                else
                    ST.stillAgain = { key = st.key, n = 1, at = { map = player.map, x = player.x, y = player.y },
                        sp = { map = sp.map, x = sp.x, y = sp.y, id = sp.id, goal = sp.goal } }
                end
            end
            local hx, hy, hax, hay
            if LW and LW.Block and lw then
                local cp, px, py = ns.Geo.World(player.map, player.x, player.y)
                local ca, ax, ay = ns.Geo.World(sp.map, sp.x, sp.y)
                if cp and cp == ca and cp == lw.cont then
                    hx, hy, hax, hay = px, py, ax, ay
                    pcall(LW.Block, lw, px, py, ax, ay)
                    if again and LW.BlockAround then
                        ST.stats.stillAgain = (ST.stats.stillAgain or 0) + 1
                        pcall(LW.BlockAround, lw, px, py, ax, ay)
                    end
                end
            end
            -- (B13) the way you were held back tells which surface you stand on (LW.DOUBT_DIR)
            if LW and LW.Doubt and lw then pcall(LW.Doubt, lw, hx, hy, hax, hay) end
            local old = st
            st = Rebuild(st, t, player, indoors, RoomHere(map, x, y, indoors, st.room), "stuck")
            DropStuck(st, old, sp, player)
            -- (STILL_AREA) a re-route here that leads to a point one before already led to is a repeat
            if sar then
                local np = st.route[st.i]
                local seen = false
                for _, q in ipairs(sar.pts) do if np and Same(q, np) then seen = true break end end
                if seen then
                    sar.n = sar.n + 1
                    Bump("stillArea")
                elseif np then
                    sar.pts[#sar.pts + 1] = np
                end
            end
            -- (the doubt moved the floor tracker: this chain is already built from the new level - no second re-route)
            local g2 = LW and LW.here and LW.here.cont == pc and LW.here.gen or nil
            if g2 and ST.STUCK_STRICT then st.levelGen = g2 end
            st.stillP, st.stillAt = { map = player.map, x = player.x, y = player.y }, Now()
            ease = "stuck"
            SR.state = st
        end
    elseif moved then
        st.stillP = nil
    end
    local cur0 = st.route[st.i]
    if moved and not combat and not (cur0 and cur0.detour) then
        local cur = st.route[st.i]
        -- (straight to a connector / the goal with nothing in the way needs no new plan; a stage after a walk
        -- point or a goal that may be round a hill does)
        if cur and not (cur.ramp or cur.gapFar) then
            local old = st
            local n = Build(t, player, indoors, RoomHere(map, x, y, indoors, st.room), "reached")
            while n.route[n.i + 1] and n.route[n.i].id and old.passed[n.route[n.i].id] do n.i = n.i + 1 end
            SkipRamps(n, old.passed, player)
            n.passed = old.passed
            -- the new chain leads to the same next stage (or a turning point before it): taken; it never leads back to
            -- the stage just reached (that would be the walk's start: kept on the old chain)
            local back = old.route[old.i - 1]
            if n.job and not n.job.done and ST.REACHED_KEEP then
                -- (2026-12-07, phase 8: Crossroads bar-acc-850 looped 1400 yd) the long walk from here is still being
                -- found: the old chain's own next stage leads meanwhile (it is the real walk's), not a stand-in guess;
                -- the found walk is taken when it ends (above), never back to the stage just reached
                st.job, st.args, st.why = n.job, n.args, "reached"
            elseif not (back and Same(n.route[n.i], back)) then
                -- spliced into the same chain after the stage reached (the pulse and the path line see "moved on")
                local r = st.route
                for k = #r, st.i, -1 do r[k] = nil end
                for k = n.i, #n.route do r[#r + 1] = n.route[k] end
                r.lw = n.route.lw
                st.job, st.args, st.plan, st.why = n.job, n.args, n.plan, "reached"
            end
        end
    end
    -- (2026-12-10, Azshara hang) searches started this read and not taken by the chain (a rebuild that kept the old
    -- chain, a newer one replacing it) leave the queue: only the one this chain waits for keeps its slices
    if LW and LW.KeepOnly then LW.KeepOnly(st.job) end
    local p = st.route[st.i]
    -- (2026-12-11) the eased turn: a stage reached ends it (real progress); a re-route this read starts one
    if moved then st.turn, ease = nil, nil end
    if ease and ST.TURN then StartTurn(st, ease, pc, pwx, pwy, pinned) end
    if arrived then return t, nil end   -- (arrived: straight at the goal, the arrow's ring; no eased turn / stage)
    local isGoal = not p or p.goal
    local shown = Turned(st, isGoal and t or p, isGoal, pc, pwx, pwy, map)
    if isGoal then
        if not shown then return t, nil end
        -- (turning to the goal: shown as a stage for these reads; `turnGoal` - no "moved on" pulse when it ends)
        return shown, { via = true, point = p or t, index = st.i, route = st.route, left = 0,
            goalYards = Left(st, player), stage = true, turn = true, turnGoal = true, turnStep = shown.step }
    end
    -- (a turning point with no word of its own: "Go around")
    local hint = (p.detour and not p.hint) and ns.L.VIA_WALK_AROUND or SR.Hint(p, st.route[st.i + 1])
    local info = { via = true, point = p, hint = hint, kind = p.kind, index = st.i, route = st.route,
        left = #st.route - st.i, goalYards = Left(st, player), stage = true, held = p.gapFar or nil,
        turn = shown and true or nil, turnStep = shown and shown.step or nil }
    return shown or p, info
end

-- The arrow holds still (the arrived ring + the action line, no turning) at a flight master, a dock or a lift:
-- inside its HOLD radius, and until you walk HOLD_LEAVE yd out of it.
function ST.Held(via, yards)
    if not (via and Num(yards)) then ST.heldFor = nil return false end
    local kind = via.travel and via.travel.kind or (via.held and "lift") or nil
    local r = kind and ST.HOLD[kind]
    if not r then ST.heldFor = nil return false end
    local key = via.travel or via.point
    if yards <= r or (ST.heldFor == key and yards <= r + ST.HOLD_LEAVE) then
        ST.heldFor = key
        return true
    end
    ST.heldFor = nil
    return false
end
