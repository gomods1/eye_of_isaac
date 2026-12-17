--[[
    Spatial conventions (verify in game; recorded in CLAUDE.md):
      * Room coordinates are screen-aligned: x grows to the right, y grows DOWN.
      * One grid tile is 40 units.
      * The player moves in screen directions (W = up on screen), so directions are spoken in
        screen terms: up, down, left, right, and the diagonals.
    One mapping for every cue (START_HERE 13.7, rule 21): pan = horizontal offset of the thing
    from the player; pitch and repetition rate = closeness (flat 2D game); muffled = the thing
    is below the player on screen ("behind", since up is the direction of the top wall).
]]

local Spatial = {}

Spatial.TILE = 40
Spatial.PAN_RANGE = 280    -- horizontal offset (units) that pans fully to one side
Spatial.NEAR = 40          -- distances for the closeness curve
Spatial.FAR = 400

local DIR_KEYS = { "dir_right", "dir_down_right", "dir_down", "dir_down_left", "dir_left", "dir_up_left", "dir_up", "dir_up_right" }

--- Direction word key for an offset (screen coordinates, y down).
function Spatial.DirectionKey(dx, dy)
    if math.abs(dx) < 12 and math.abs(dy) < 12 then return "dir_here" end
    local a = math.atan(dy, dx)  -- Lua 5.4: two-argument atan
    local sector = math.floor((a / (2 * math.pi)) * 8 + 0.5) % 8
    return DIR_KEYS[sector + 1]
end

function Spatial.Tiles(dist)
    return math.max(1, math.floor(dist / Spatial.TILE + 0.5))
end

-- Half-tile wording for one axis: "half a tile up", "1 tile right", "1 and a half tiles left".
local function axisText(units, posKey, negKey)
    local Loc = IsaacAccess.Loc
    local halves = math.floor(math.abs(units) / (Spatial.TILE / 2) + 0.5)
    if halves == 0 then return nil end
    local dir = Loc.Get(units > 0 and posKey or negKey)
    local whole, half = halves // 2, halves % 2 == 1
    if whole == 0 then return Loc.Get("dist_half", { dir = dir }) end
    if half then return Loc.Get("dist_and_half", { n = whole, dir = dir }) end
    return Loc.Get("dir_distance", { n = whole, dir = dir })
end

--- "3 tiles up left"; within 3 tiles both axes in half tiles: "1 tile right, half a tile down".
function Spatial.Describe(fromPos, toPos)
    local Loc = IsaacAccess.Loc
    local d = toPos - fromPos
    local key = Spatial.DirectionKey(d.X, d.Y)
    if key == "dir_here" then return Loc.Get("dir_here") end
    if d:Length() < Spatial.TILE * 3 then
        local x = axisText(d.X, "dir_right", "dir_left")
        local y = axisText(d.Y, "dir_down", "dir_up")
        if x and y then return x .. ", " .. y end
        if x or y then return x or y end
        return Loc.Get("dir_here")
    end
    return Loc.Get("dir_distance", { n = Spatial.Tiles(d:Length()), dir = Loc.Get(key) })
end

--- Short form for descriptions: "right next to you" within about a tile, else "4 tiles up left".
function Spatial.Rough(fromPos, toPos)
    local Loc = IsaacAccess.Loc
    local d = toPos - fromPos
    local dist = d:Length()
    if dist < Spatial.TILE * 1.25 then return Loc.Get("dir_next_to_you") end
    return Loc.Get("dir_distance", { n = Spatial.Tiles(dist), dir = Loc.Get(Spatial.DirectionKey(d.X, d.Y)) })
end

--- 0 (far) .. 1 (touching)
function Spatial.Closeness(dist)
    local c = 1 - (dist - Spatial.NEAR) / (Spatial.FAR - Spatial.NEAR)
    if c < 0 then return 0 end
    if c > 1 then return 1 end
    return c
end

--- Cue parameters for a thing at `pos` heard from `listener`.
function Spatial.CueParams(listener, pos)
    local d = pos - listener
    local pan = d.X / Spatial.PAN_RANGE
    if pan > 1 then pan = 1 elseif pan < -1 then pan = -1 end
    local dist = d:Length()
    local c = Spatial.Closeness(dist)
    local muffled = d.Y > Spatial.TILE * 0.75
    return pan, c, muffled, dist
end

return Spatial
