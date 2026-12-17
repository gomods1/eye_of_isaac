--[[
    Guidance (template_shooter 11): the player picks a target in the room (G next, Shift+G
    previous) and a beacon plays at the next point of the walking path to it, faster as it gets
    closer, until arrival. The beacon is itself a place (the path point), so it obeys rule 21.

    Path: Isaac's engine pathfinder only steers entities and returns no path, so the path is a
    breadth-first search over the engine's own collision grid (Room:GetGridCollision), 8-way
    without cutting corners. The look-ahead point is the farthest path cell (up to LOOKAHEAD)
    that the engine's line check (Room:CheckLine, ENTITY mode) can reach in a straight line.
    Documented in CLAUDE.md as the one place the mod computes walkability itself.
]]

local Guidance = {}

local Loc, Speech, Spatial, World
local function L(k, a) return Loc.Get(k, a) end

local LOOKAHEAD = 5
local REPLAN_MS = 150
local ARRIVE_DIST = 26
local BEACON_NEAR_MS = 230
local BEACON_FAR_MS = 800
local BEACON_GAIN = 0.7

local targets = {}       -- current candidate list (from World.Targets)
local index = 0          -- selected index in targets
local target = nil       -- { pos, name, kind, entity }
local waypoint = nil     -- Vector
local nextPlan, nextBeacon = 0, 0
local noPath = false
local lastSideX, lastSideY = nil, nil   -- which side of the target's centre lines the player is on
local ALIGN_SLACK = 6                   -- units: crossing inside this band does not re-tick

local function now() return Isaac.GetTime() end

-- Cells taken by solid entities the grid does not know about: burning fireplaces, machines and
-- beggars. Rebuilt on every plan.
local solid = {}

local function collectSolid(room)
    solid = {}
    for _, e in ipairs(World.HazardEntities()) do
        if e.Type == EntityType.ENTITY_FIREPLACE then solid[room:GetGridIndex(e.Position)] = "fire" end
    end
    for _, e in ipairs(Isaac.FindByType(EntityType.ENTITY_SLOT)) do
        solid[room:GetGridIndex(e.Position)] = "slot"
    end
end

-- Walkable for the player: no collision. Pits, rocks, walls block.
local function walkable(room, idx)
    return room:GetGridCollision(idx) == GridCollisionClass.COLLISION_NONE and not solid[idx]
end

local G = GridEntityType
-- What clears a blocking grid cell: string key of the action. Metal blocks, pillars, statues,
-- pits and walls are never cleared this way.
local CLEAR_ACTION = {
    [G.GRID_ROCK] = "block_bomb", [G.GRID_ROCKT] = "block_bomb", [G.GRID_ROCK_BOMB] = "block_bomb",
    [G.GRID_ROCK_ALT] = "block_bomb", [G.GRID_ROCK_ALT2] = "block_bomb", [G.GRID_ROCK_SS] = "block_bomb",
    [G.GRID_ROCK_SPIKED] = "block_bomb", [G.GRID_ROCK_GOLD] = "block_bomb",
    [G.GRID_POOP] = "block_shoot", [G.GRID_TNT] = "block_shoot", [G.GRID_LOCK] = "block_key",
}

--- How the cell could be cleared: action key and thing key, or nil.
local function clearable(room, idx)
    if solid[idx] == "fire" then return "block_shoot", "hazard_fire" end
    if solid[idx] then return nil end
    local ge = room:GetGridEntity(idx)
    if not ge then return nil end
    local t = ge:GetType()
    local action = CLEAR_ACTION[t]
    if not action then return nil end
    return action, World.GridKey(t) or "grid_rock"
end

local STEPS = { {1,0}, {-1,0}, {0,1}, {0,-1}, {1,1}, {1,-1}, {-1,1}, {-1,-1} }

--- Shortest path from the player's cell to the target cell. Plain mode: walkable cells only
--- (BFS). With `through` set, cells that a bomb, a shot or a key can clear are allowed at a
--- high cost (Dijkstra on a small grid), so the path shows what is in the way. Returns a list
--- of grid indices (excluding the start, including the goal) or nil.
local function findPath(room, startIdx, goalIdx, through)
    if startIdx == goalIdx then return {} end
    local w = room:GetGridWidth()
    local size = room:GetGridSize()
    local CLEAR_COST = 20
    local function cost(n)
        if n == goalIdx or walkable(room, n) then return 1 end
        if through and clearable(room, n) then return CLEAR_COST end
        return nil
    end
    local dist, prev, done = { [startIdx] = 0 }, { [startIdx] = -1 }, {}
    local open = { startIdx }
    while #open > 0 do
        -- Smallest distance first (rooms have at most a few hundred cells).
        local bi = 1
        for i = 2, #open do if dist[open[i]] < dist[open[bi]] then bi = i end end
        local cur = table.remove(open, bi)
        if cur == goalIdx then break end
        if not done[cur] then
            done[cur] = true
            local cx, cy = cur % w, cur // w
            for _, s in ipairs(STEPS) do
                local nx, ny = cx + s[1], cy + s[2]
                local n = ny * w + nx
                if nx >= 0 and nx < w and ny >= 0 and n < size and not done[n] then
                    local c = cost(n)
                    -- No corner cutting on diagonals.
                    if c and s[1] ~= 0 and s[2] ~= 0 then
                        if not (walkable(room, cy * w + nx) and walkable(room, ny * w + cx)) then c = nil end
                        if c then c = c * 1.4 end
                    end
                    if c and (dist[n] == nil or dist[cur] + c < dist[n]) then
                        dist[n] = dist[cur] + c
                        prev[n] = cur
                        open[#open + 1] = n
                    end
                end
            end
        end
    end
    if prev[goalIdx] == nil then return nil end
    local path = {}
    local c = goalIdx
    while c ~= startIdx do
        table.insert(path, 1, c)
        c = prev[c]
    end
    return path
end

local blocker = nil        -- { idx, pos, action, thing } when the path needs something cleared
local blockerSpoken = false

local function plan(p)
    local room = Game():GetRoom()
    collectSolid(room)
    if target.entity and target.entity:Exists() then target.pos = target.entity.Position end
    local startIdx = room:GetGridIndex(p.Position)
    local goalIdx = room:GetGridIndex(target.pos)
    if startIdx < 0 or goalIdx < 0 then
        waypoint, noPath = target.pos, true
        return
    end
    local path = findPath(room, startIdx, goalIdx, false)
    local wasBlocked = blocker ~= nil
    blocker = nil
    -- A pickup lying on a rock or a poop (blown there, dropped on it): the goal tile itself is
    -- the thing to clear.
    if path and not target.isDoor and goalIdx ~= startIdx and not walkable(room, goalIdx) then
        local action, thing = clearable(room, goalIdx)
        if action then
            blocker = { idx = goalIdx, pos = room:GetGridPosition(goalIdx), action = action, thing = thing }
        end
    end
    if not path then
        path = findPath(room, startIdx, goalIdx, true)
        if path then
            for i, idx in ipairs(path) do
                local action, thing = nil, nil
                if idx ~= goalIdx and not walkable(room, idx) then action, thing = clearable(room, idx) end
                if action then
                    blocker = { idx = idx, pos = room:GetGridPosition(idx), action = action, thing = thing }
                    -- Walk only up to the obstacle.
                    local cut = {}
                    for j = 1, i do cut[j] = path[j] end
                    path = cut
                    break
                end
            end
        end
    end
    if wasBlocked and not blocker and path then
        blockerSpoken = false
        Speech.Channel("guide", L("guide_path_open"), { priority = 2 })
    end
    if not path then
        waypoint, noPath = target.pos, true
        return
    end
    noPath = false
    local goalPos = blocker and blocker.pos or target.pos
    waypoint = goalPos
    for k = math.min(LOOKAHEAD, #path), 1, -1 do
        local cell = room:GetGridPosition(path[k])
        if k == #path then cell = goalPos end
        local clear = room:CheckLine(p.Position, cell, LineCheckMode.ENTITY, 0, false, false)
        if clear or k == 1 then
            waypoint = cell
            break
        end
    end
end

--- "Blocked by a rock, 1 tile up. Bomb it." for the current blocker, or nil.
local function blockerText(p)
    if not blocker then return nil end
    return L("guide_blocked", { thing = L(blocker.thing), where = Spatial.Describe(p.Position, blocker.pos),
        action = L(blocker.action) })
end

local function describeTarget(p)
    return L("guide_target", { name = target.name, where = Spatial.Describe(p.Position, target.pos) })
end

--- G / Shift+G: select the next / previous target and announce it.
function Guidance.Cycle(delta)
    IsaacAccess.Map.Stop()
    local p = World.Player()
    targets = World.Targets(p)
    if #targets == 0 then
        Guidance.Stop()
        Speech.Say(L("guide_none"))
        return
    end
    -- Keep the selection stable: find the current target in the fresh list.
    local cur = 0
    if target then
        for i, t in ipairs(targets) do
            -- Entity handles are new userdata on every query: compare stable keys.
            if t.key == target.key then cur = i end
        end
    end
    if cur == 0 then
        index = delta > 0 and 1 or #targets
    else
        index = ((cur - 1 + delta) % #targets) + 1
    end
    target = targets[index]
    nextPlan, nextBeacon = 0, 0
    lastSideX, lastSideY = nil, nil
    blocker, blockerSpoken = nil, false
    plan(p)
    local text = describeTarget(p)
    if noPath then text = L("guide_no_path", { text = text })
    elseif blocker then text = text .. ". " .. blockerText(p) end
    -- What it does, in a few words: the item's own quote, or what a sack, chest or machine is
    -- for (a sighted player sees the thing itself; 2026-12-13: "shop things don't show what
    -- they do").
    if target.brief then text = text .. ". " .. target.brief end
    local spoken = L("guide_position", { text = text, index = index, count = #targets })
    Speech.Say(spoken)
    -- More details (item kind, charges, price against your coins) are one Ctrl+Up away (rule 17).
    local lines = { spoken }
    for _, d in ipairs(target.details or {}) do
        if d ~= target.brief then lines[#lines + 1] = d end
    end
    IsaacAccess.Buffers.Focus("focus", lines)
end

--- Target a door of the current room by slot (used by map routes). Returns the "Next: ..." line;
--- speaks it too unless `quiet`.
function Guidance.TargetDoor(slot, quiet)
    local p = World.Player()
    for _, d in ipairs(World.Doors()) do
        if d.slot == slot then
            target = { pos = d.pos, name = d.text, key = "door" .. slot, isDoor = true }
            nextPlan, nextBeacon = 0, 0
            lastSideX, lastSideY = nil, nil
            plan(p)
            local text = L("map_next_door", { text = describeTarget(p) })
            if not quiet then Speech.Say(text) end
            return text
        end
    end
    return nil
end

--- Make a position the target (the room cursor's tile). name: what is there.
function Guidance.TargetPosition(pos, name)
    IsaacAccess.Map.Stop()
    local p = World.Player()
    target = { pos = pos, name = name, key = "pos" .. math.floor(pos.X) .. ":" .. math.floor(pos.Y) }
    nextPlan, nextBeacon = 0, 0
    lastSideX, lastSideY = nil, nil
    blocker, blockerSpoken = nil, false
    plan(p)
    local text = describeTarget(p)
    if noPath then text = L("guide_no_path", { text = text })
    elseif blocker then text = text .. ". " .. blockerText(p) end
    Speech.Say(text)
end

--- Dev: current guidance state as text.
function Guidance.DebugState()
    local function v(x) return x and string.format("(%.0f,%.0f)", x.X, x.Y) or "nil" end
    return string.format("target=%s pos=%s waypoint=%s noPath=%s blocker=%s spoken=%s",
        target and target.name or "nil", v(target and target.pos), v(waypoint), tostring(noPath),
        blocker and (blocker.thing .. "@" .. v(blocker.pos)) or "nil", tostring(blockerSpoken))
end

function Guidance.Stop()
    target, waypoint, blocker = nil, nil, nil
end

function Guidance.Active()
    return target ~= nil
end

--- Speak the current target and distance (the same key as cycling when nothing changed).
function Guidance.Describe()
    if not target then return L("guide_none_selected") end
    local p = World.Player()
    local text = describeTarget(p)
    if noPath then return L("guide_no_path", { text = text }) end
    if blocker then return text .. ". " .. blockerText(p) end
    return text
end

--- Per frame while in a run and not paused.
function Guidance.Update()
    if not target then return end
    local p = World.Player()
    if not p then return end
    -- The target was taken (a pickup collected, a pedestal emptied): the pickup's own events
    -- speak; only something that vanished away from the player is reported as gone.
    local pk = target.entity and target.entity:Exists() and target.entity:ToPickup()
    local taken = target.entity and (not target.entity:Exists()
        or (pk and pk.Variant == PickupVariant.PICKUP_COLLECTIBLE and pk.SubType == 0))
    if taken then
        if (target.pos - p.Position):Length() > Spatial.TILE * 2 then
            Speech.Channel("guide", L("guide_gone", { name = target.name }), { priority = 2 })
        end
        Guidance.Stop()
        return
    end
    local t = now()
    if t >= nextPlan then
        plan(p)
        nextPlan = t + REPLAN_MS
    end
    local dist = (target.pos - p.Position):Length()
    -- Next to the thing in the way: say once what to do about it.
    if blocker and not blockerSpoken and (blocker.pos - p.Position):Length() < Spatial.TILE * 1.6 then
        blockerSpoken = true
        Speech.Channel("guide", L("guide_blocker_near", { thing = L(blocker.thing), action = L(blocker.action) }),
            { priority = 2 })
    end
    -- A wall to bomb (possible secret room): arrival is standing against it.
    if target.isWall and dist < Spatial.TILE * 1.4 then
        Speech.Cue("arrive", 0, 1, 0.8, false)
        Speech.Channel("guide", L("guide_at_wall"), { priority = 2 })
        Guidance.Stop()
        return
    end
    -- Doors: walking through is the arrival (the new room is announced), nothing to add.
    if dist < ARRIVE_DIST and not target.isDoor then
        -- Pickups announce themselves when collected; one that stays put gets the reason
        -- (health full, not enough coins). Everything else: "arrived".
        local pick = target.entity and target.entity:ToPickup()
        if not pick then
            Speech.Cue("arrive", 0, 1, 0.8, false)
            Speech.Channel("guide", L("guide_arrived", { name = target.name }), { priority = 2 })
            Guidance.Stop()
        elseif not target.arrived then
            target.arrived = true
            Speech.Cue("arrive", 0, 1, 0.8, false)
            local reason = World.PickupRefusal(pick, p)
            if reason then Speech.Channel("guide", reason, { priority = 2 }) end
        end
        return
    end
    -- Alignment detent: a tick at the target when the player crosses its vertical or
    -- horizontal centre line (lining up with a door or a pedestal).
    local dx, dy = p.Position.X - target.pos.X, p.Position.Y - target.pos.Y
    local sx = dx > ALIGN_SLACK and 1 or (dx < -ALIGN_SLACK and -1 or 0)
    local sy = dy > ALIGN_SLACK and 1 or (dy < -ALIGN_SLACK and -1 or 0)
    -- Tick once on entering the band around a centre line, or on jumping straight across it.
    local function crossedLine(side, last)
        return last ~= nil and last ~= 0 and side ~= last
    end
    if crossedLine(sx, lastSideX) or crossedLine(sy, lastSideY) then
        local pan, _, muffled = Spatial.CueParams(p.Position, target.pos)
        Speech.Cue("ui_tick", pan, 1.0, 0.9, muffled)
    end
    lastSideX, lastSideY = sx, sy

    if t >= nextBeacon and waypoint then
        local pan, c, muffled = Spatial.CueParams(p.Position, waypoint)
        local cTarget = Spatial.Closeness(dist)
        Speech.Cue("beacon", pan, 0.85 + 0.5 * cTarget, BEACON_GAIN * (0.6 + 0.4 * c), muffled)
        nextBeacon = t + (BEACON_FAR_MS - (BEACON_FAR_MS - BEACON_NEAR_MS) * cTarget)
    end
end

function Guidance.Init()
    Loc, Speech, Spatial, World = IsaacAccess.Loc, IsaacAccess.Speech, IsaacAccess.Spatial, IsaacAccess.World
end

return Guidance
