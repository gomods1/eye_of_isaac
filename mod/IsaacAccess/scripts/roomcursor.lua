--[[
    Room cursor (START_HERE 13.3 "world cursor", rule 7): a read-only cursor over the room's
    tiles, so a blind player can learn the layout a sighted player takes in at a glance (where
    the rocks, pits and blocks are, what encloses a pickup).

      Shift+arrows   move the cursor one tile (starts on the player's tile in every room)
      Shift+Home     back to the player's tile
      Shift+Enter    make the cursor's tile the guidance target (an action: the beacon leads there)

    Each step speaks what is on the tile and where it is from the player in whole tiles, and plays
    a tick at the tile's position (pan = left/right of the player, muffled = below).
]]

local RoomCursor = {}

local Loc, Speech, World, Spatial
local function L(k, a) return Loc.Get(k, a) end

local cursor = nil       -- grid index

function RoomCursor.Reset()
    cursor = nil
end

local function offsetText(p, idx)
    local room = Game():GetRoom()
    local w = room:GetGridWidth()
    local pIdx = room:GetGridIndex(p.Position)
    local dx = idx % w - pIdx % w
    local dy = idx // w - pIdx // w
    if dx == 0 and dy == 0 then return "" end
    local parts = {}
    if dx ~= 0 then parts[#parts + 1] = L("cursor_tiles", { n = math.abs(dx), dir = L(dx > 0 and "dir_right" or "dir_left") }) end
    if dy ~= 0 then parts[#parts + 1] = L("cursor_tiles", { n = math.abs(dy), dir = L(dy > 0 and "dir_down" or "dir_up") }) end
    return table.concat(parts, ", ")
end

--- What a sighted player sees on the tile: creatures and pickups first, then the tile itself.
function RoomCursor.Contents(idx)
    local room = Game():GetRoom()
    local names = {}
    local p = World.Player()
    if p and room:GetGridIndex(p.Position) == idx then names[#names + 1] = L("cursor_you") end
    for _, e in ipairs(World.Enemies()) do
        if room:GetGridIndex(e.Position) == idx then names[#names + 1] = World.EntityName(e) end
    end
    for _, pk in ipairs(World.Pickups()) do
        if room:GetGridIndex(pk.Position) == idx then names[#names + 1] = World.PickupName(pk) end
    end
    for _, t in ipairs({ EntityType.ENTITY_SLOT, EntityType.ENTITY_FIREPLACE, EntityType.ENTITY_SHOPKEEPER, EntityType.ENTITY_BOMB }) do
        for _, e in ipairs(Isaac.FindByType(t)) do
            if room:GetGridIndex(e.Position) == idx and not (t == EntityType.ENTITY_FIREPLACE and e.HitPoints <= 1) then
                names[#names + 1] = World.EntityName(e)
            end
        end
    end
    for _, d in ipairs(World.Doors()) do
        if room:GetGridIndex(d.pos) == idx then names[#names + 1] = d.text end
    end
    local ge = room:GetGridEntity(idx)
    local key = ge and World.GridKey(ge:GetType())
    local coll = room:GetGridCollision(idx)
    if key and (coll ~= GridCollisionClass.COLLISION_NONE or World.GridIsPassive(ge:GetType())) then
        names[#names + 1] = L(key)
    elseif #names == 0 then
        if coll == GridCollisionClass.COLLISION_WALL or coll == GridCollisionClass.COLLISION_WALL_EXCEPT_PLAYER then
            names[#names + 1] = L("cursor_wall")
        elseif coll ~= GridCollisionClass.COLLISION_NONE then
            names[#names + 1] = L("cursor_blocked")
        else
            names[#names + 1] = L("cursor_floor")
        end
    end
    return table.concat(names, ", ")
end

local function announce()
    local p = World.Player()
    local room = Game():GetRoom()
    local what, where = RoomCursor.Contents(cursor), offsetText(p, cursor)
    if where == "" and what ~= L("cursor_you") then where = L("cursor_your_tile") end
    Speech.Say(where == "" and what or L("cursor_line", { what = what, where = where }))
    local pan, _, muffled = Spatial.CueParams(p.Position, room:GetGridPosition(cursor))
    Speech.Cue("ui_tick", pan, 1.0, 0.8, muffled)
end

function RoomCursor.Move(dx, dy)
    local p = World.Player()
    if not p then return end
    local room = Game():GetRoom()
    local w, size = room:GetGridWidth(), room:GetGridSize()
    local h = size // w
    if not cursor then cursor = room:GetGridIndex(p.Position) end
    local x, y = cursor % w + dx, cursor // w + dy
    if x < 0 or x >= w or y < 0 or y >= h then
        Speech.Say(L("cursor_edge"))
        return
    end
    cursor = y * w + x
    announce()
end

function RoomCursor.Home()
    local p = World.Player()
    if not p then return end
    cursor = Game():GetRoom():GetGridIndex(p.Position)
    announce()
end

function RoomCursor.Guide()
    if not cursor then
        Speech.Say(L("cursor_none"))
        return
    end
    IsaacAccess.Guidance.TargetPosition(Game():GetRoom():GetGridPosition(cursor), RoomCursor.Contents(cursor))
end

local K = Keyboard

function RoomCursor.HandleKey(key, mods)
    if not mods.shift or mods.ctrl then return false end
    if not (Isaac.IsInGame() and IsaacAccess.Gameplay.InRun()) or Game():IsPaused() then return false end
    if key == K.KEY_UP then RoomCursor.Move(0, -1)
    elseif key == K.KEY_DOWN then RoomCursor.Move(0, 1)
    elseif key == K.KEY_LEFT then RoomCursor.Move(-1, 0)
    elseif key == K.KEY_RIGHT then RoomCursor.Move(1, 0)
    elseif key == K.KEY_HOME then RoomCursor.Home()
    elseif key == K.KEY_ENTER then RoomCursor.Guide()
    else return false end
    return true
end

function RoomCursor.Init()
    Loc, Speech, World, Spatial = IsaacAccess.Loc, IsaacAccess.Speech, IsaacAccess.World, IsaacAccess.Spatial
    IsaacAccess.Input.Watch(K.KEY_HOME)
    IsaacAccess.Input.Watch(K.KEY_ENTER)
    IsaacAccess.Input.AddLayer("roomcursor", 70, RoomCursor.HandleKey)
end

return RoomCursor
