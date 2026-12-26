-- Outdoor: where the player is, how far the target is, and which way it lies.

local _, ns = ...

-- The game can hide a value from addons. Doing maths on a hidden value is an error.
local function readable(v)
    if issecretvalue and issecretvalue(v) then return false end
    return v ~= nil
end

-- Map position (0 to 1) to world position in yards.
-- World x grows to the north and world y grows to the west.
function ns.MapToWorld(map, x, y)
    local continent, world = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(x, y))
    if not readable(continent) or not world then return end
    local north, west = world:GetXY()
    if not readable(north) or not readable(west) then return end
    return continent, north, west
end

-- The player's map and position on it. Small maps such as caves may have no
-- position, so this tries each larger map in turn.
function ns.PlayerMapPosition()
    local map = C_Map.GetBestMapForUnit("player")
    while readable(map) and map > 0 do
        local pos = C_Map.GetPlayerMapPosition(map, "player")
        if pos then
            local x, y = pos:GetXY()
            if readable(x) and readable(y) and ns.MapToWorld(map, x, y) then
                return map, x, y
            end
        end
        local info = C_Map.GetMapInfo(map)
        map = info and info.parentMapID
    end
end

local LEAVE = 3 -- yards past the arrival distance before "You're here" goes away

local messages = {
    arrived = "You're here",
    continent = "Target is on another continent",
    instance = "No route for this dungeon",
    noposition = "Position not available here",
}

local function hidden(state)
    return { state = state, message = messages[state] }
end

function ns.Measure(entry)
    if entry.checkpoints then return ns.MeasureRoute(entry) end

    local map, x, y = ns.PlayerMapPosition()
    local facing = GetPlayerFacing()
    if not map or not readable(facing) then
        return hidden(IsInInstance() and "instance" or "noposition")
    end

    local continent, north, west = ns.MapToWorld(map, x, y)
    if continent ~= entry.continent then return hidden("continent") end

    local dNorth, dWest = entry.north - north, entry.west - west
    local distance = math.sqrt(dNorth * dNorth + dWest * dWest)
    if entry.reached and distance <= entry.arrive + LEAVE then
        local result = hidden("arrived")
        result.distance = distance
        return result
    end
    return {
        state = "pointing",
        distance = distance,
        -- Facing is 0 at north and grows counterclockwise, and so does this
        -- angle and the texture's rotation.
        rotation = math.atan2(dWest, dNorth) - facing,
    }
end
