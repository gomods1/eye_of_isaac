--[[
    Floor map (START_HERE 13.5, template_shooter 9.5). J / Shift+J cycle the rooms the minimap
    shows (only what a sighted player sees: RoomDescriptor.DisplayFlags), each with its type,
    visited state and the route to it. Choosing one starts a route: guidance targets the door of
    the current room that leads one step along it, and re-targets on every room entry until the
    destination is reached.

    Adjacency comes from the engine (RoomDescriptor:GetNeighboringRooms, REPENTOGON). The route
    only passes through rooms the player knows (visited or shown on the minimap).
]]

local Map = {}

local Loc, Speech, Guidance, Buffers
local function L(k, a) return Loc.Get(k, a) end

local route = nil        -- { listIndex, name }
local index = 0
local WIDTH = 13         -- level grid width

local function level() return Game():GetLevel() end

local function known(desc)
    return desc and (desc.VisitedCount > 0 or (desc.DisplayFlags or 0) > 0)
end

local function typeName(desc)
    local t = desc.Data and desc.Data.Type or 1
    return L("room_type_" .. tostring(t))
end

local function neighbors(desc)
    local ok, n = pcall(desc.GetNeighboringRooms, desc)
    if not ok or type(n) ~= "table" then return {} end
    return n
end

--- BFS over known rooms from the current room. Returns prev map (listIndex -> listIndex) and
--- dist map.
local function search()
    local lvl = level()
    local start = lvl:GetCurrentRoomDesc()
    local prev, dist = { [start.ListIndex] = -1 }, { [start.ListIndex] = 0 }
    local byList = { [start.ListIndex] = start }
    local queue, head = { start }, 1
    while head <= #queue do
        local cur = queue[head]; head = head + 1
        for _, nb in pairs(neighbors(cur)) do
            -- The engine reports placement neighbours; only known rooms can be walked to.
            if nb and known(nb) and prev[nb.ListIndex] == nil then
                local t = nb.Data and nb.Data.Type
                local secret = t == RoomType.ROOM_SECRET or t == RoomType.ROOM_SUPERSECRET or t == RoomType.ROOM_ULTRASECRET
                -- A secret room only connects once the player has been there (door blown open).
                if not secret or nb.VisitedCount > 0 then
                    prev[nb.ListIndex] = cur.ListIndex
                    dist[nb.ListIndex] = dist[cur.ListIndex] + 1
                    byList[nb.ListIndex] = nb
                    queue[#queue + 1] = nb
                end
            end
        end
    end
    return prev, dist, byList
end

local function gridXY(desc)
    return desc.GridIndex % WIDTH, desc.GridIndex // WIDTH
end

-- "2 up, 1 right" between the top-left cells of two rooms (the minimap's own layout).
local function offsetText(from, to)
    local fx, fy = gridXY(from)
    local tx, ty = gridXY(to)
    local parts = {}
    if ty < fy then parts[#parts + 1] = L("map_rooms_dir", { n = fy - ty, dir = L("dir_up") }) end
    if ty > fy then parts[#parts + 1] = L("map_rooms_dir", { n = ty - fy, dir = L("dir_down") }) end
    if tx < fx then parts[#parts + 1] = L("map_rooms_dir", { n = fx - tx, dir = L("dir_left") }) end
    if tx > fx then parts[#parts + 1] = L("map_rooms_dir", { n = tx - fx, dir = L("dir_right") }) end
    return table.concat(parts, ", ")
end

--- Known rooms other than the current one, nearest by route first.
function Map.Destinations()
    local lvl = level()
    local current = lvl:GetCurrentRoomDesc()
    local _, dist = search()
    local rooms = lvl:GetRooms()
    local out = {}
    for i = 0, rooms.Size - 1 do
        local desc = rooms:Get(i)
        if desc and desc.ListIndex ~= current.ListIndex and known(desc) then
            out[#out + 1] = { desc = desc, steps = dist[desc.ListIndex] }
        end
    end
    table.sort(out, function(a, b)
        local sa, sb = a.steps or 999, b.steps or 999
        if sa ~= sb then return sa < sb end
        return a.desc.ListIndex < b.desc.ListIndex
    end)
    return out
end

local function describe(entry, current)
    local desc = entry.desc
    local parts = { typeName(desc) }
    parts[#parts + 1] = L(desc.VisitedCount > 0 and (desc.Clear and "map_visited_clear" or "map_visited") or "map_not_visited")
    local where = offsetText(current, desc)
    if where ~= "" then parts[#parts + 1] = where end
    if entry.steps then
        parts[#parts + 1] = L("map_rooms_away", { n = entry.steps })
    else
        parts[#parts + 1] = L("map_no_route")
    end
    return table.concat(parts, ", ")
end

-- Door slot of the current room that leads to the next room on the route to `listIndex`.
local function nextDoorTo(listIndex)
    local prev = search()
    if prev[listIndex] == nil then return nil end
    local lvl = level()
    local current = lvl:GetCurrentRoomDesc()
    local step = listIndex
    while prev[step] ~= current.ListIndex do
        step = prev[step]
        if step == nil or step == -1 then return nil end
    end
    local room = Game():GetRoom()
    for slot = 0, 7 do
        local door = room:GetDoor(slot)
        if door then
            local target = lvl:GetRoomByIdx(door.TargetRoomIndex)
            if target and target.ListIndex == step then return slot end
        end
    end
    return nil
end

-- One step of the route. quiet: return the text instead of speaking it (room entry folds it
-- into the room announcement, so it cannot expire behind other speech).
local function routeStep(quiet)
    if not route then return nil end
    local current = level():GetCurrentRoomDesc()
    local text
    if current.ListIndex == route.listIndex then
        text = L("map_arrived", { name = route.name })
        route = nil
    else
        local slot = nextDoorTo(route.listIndex)
        if not slot then
            text = L("map_route_lost", { name = route.name })
            route = nil
        else
            text = Guidance.TargetDoor(slot, true)
        end
    end
    if not quiet and text then Speech.Say(text) end
    return text
end

--- J / Shift+J.
function Map.Cycle(delta)
    local list = Map.Destinations()
    if #list == 0 then
        Speech.Say(L("map_none"))
        return
    end
    local cur = 0
    if route then
        for i, e in ipairs(list) do if e.desc.ListIndex == route.listIndex then cur = i end end
    end
    if cur == 0 then index = delta > 0 and 1 or #list
    else index = ((cur - 1 + delta) % #list) + 1 end
    local entry = list[index]
    local current = level():GetCurrentRoomDesc()
    local text = describe(entry, current)
    Speech.Say(L("guide_position", { text = text, index = index, count = #list }))
    Buffers.Focus("focus", { text })
    if entry.steps then
        route = { listIndex = entry.desc.ListIndex, name = typeName(entry.desc) }
        routeStep(false)
    else
        route = nil
    end
end

--- On every new room: continue the route. Returns the line to add to the room announcement.
function Map.OnNewRoom()
    if route then return routeStep(true) end
    return nil
end

function Map.Stop()
    route = nil
end

-------------------------------------------------------------------- secret room spots

-- A sighted player finds secret rooms by reading the minimap: the gaps with known rooms on the
-- most sides (three or four, else two) are where the game usually puts the secret room. This repeats that reasoning on
-- the minimap's own data only (known rooms), so it can be wrong exactly as often as the
-- player's eye: a gap may hold nothing, and an unknown ordinary room may fill it.
local LEVEL_H = 13
local SLOT_DIR = { [0] = { -1, 0 }, [1] = { 0, -1 }, [2] = { 1, 0 }, [3] = { 0, 1 },
                   [4] = { -1, 0 }, [5] = { 0, -1 }, [6] = { 1, 0 }, [7] = { 0, 1 } }
local SLOT_SIDE = { [0] = "dir_left", [1] = "dir_up", [2] = "dir_right", [3] = "dir_down",
                    [4] = "dir_left", [5] = "dir_up", [6] = "dir_right", [7] = "dir_down" }

-- Known room occupying a level cell (any cell of a large room), or nil.
local function knownAt(lvl, x, y)
    if x < 0 or y < 0 or x >= WIDTH or y >= LEVEL_H then return nil end
    local ok, desc = pcall(lvl.GetRoomByIdx, lvl, y * WIDTH + x)
    if not ok or not desc or not desc.Data or (desc.GridIndex or -1) < 0 then return nil end
    if not known(desc) then return nil end
    return desc
end

local function candidateScore(lvl, x, y)
    if x < 0 or y < 0 or x >= WIDTH or y >= LEVEL_H then return 0 end
    if knownAt(lvl, x, y) then return 0 end
    local n = 0
    for _, d in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
        local nb = knownAt(lvl, x + d[1], y + d[2])
        -- The game never puts the secret room next to the boss room.
        if nb then
            if nb.Data.Type == RoomType.ROOM_BOSS then return 0 end
            n = n + 1
        end
    end
    return n
end

-- The best gap score on the known map: a sighted player bombs the gaps with the most known
-- neighbours first. At least 2 (a gap next to one room is a guess, not a reading of the map).
local function bestGapScore(lvl)
    local best = 0
    for y = 0, LEVEL_H - 1 do
        for x = 0, WIDTH - 1 do
            local sc = candidateScore(lvl, x, y)
            if sc > best then best = sc end
        end
    end
    return math.max(2, math.min(best, 3))
end

--- Walls of the current room with a likely secret room behind: { slot, pos, side, score }.
function Map.SecretWalls()
    local out = {}
    local lvl = level()
    local room = Game():GetRoom()
    local desc = lvl:GetCurrentRoomDesc()
    if not desc or (desc.GridIndex or -1) < 0 or lvl:GetCurrentRoomIndex() < 0 then return out end
    local t = room:GetType()
    if t == RoomType.ROOM_BOSS or t == RoomType.ROOM_SECRET or t == RoomType.ROOM_SUPERSECRET then return out end
    local rx, ry = gridXY(desc)
    local tl = room:GetTopLeftPos()
    local seen = {}
    local need = bestGapScore(lvl)
    for slot = 0, 7 do
        -- Doors are never looked at (a hidden secret door is a door object): a visible door
        -- leads to a room the minimap shows, so its cell is never a gap anyway.
        if room:IsDoorSlotAllowed(slot) then
            local pos = room:GetDoorSlotPosition(slot)
            local cx = math.max(0, math.floor((pos.X - tl.X) / (13 * 40)))
            local cy = math.max(0, math.floor((pos.Y - tl.Y) / (7 * 40)))
            local d = SLOT_DIR[slot]
            local x, y = rx + cx + d[1], ry + cy + d[2]
            local score = candidateScore(lvl, x, y)
            if score >= need and not seen[y * WIDTH + x] then
                seen[y * WIDTH + x] = true
                out[#out + 1] = { slot = slot, pos = pos, side = L(SLOT_SIDE[slot]), score = score }
            end
        end
    end
    return out
end

function Map.Init()
    Loc, Speech, Guidance, Buffers = IsaacAccess.Loc, IsaacAccess.Speech, IsaacAccess.Guidance, IsaacAccess.Buffers
end

return Map
