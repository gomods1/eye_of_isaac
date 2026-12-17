--[[
    Development probe (not active in release builds). Dumps the live Lua API surface of this
    game + REPENTOGON build to api_dump.txt next to the mod, so every call the mod makes can be
    checked against the running build (START_HERE rule 1 and 13). Run once per game/REPENTOGON
    update; the result is copied to docs/api_dump.txt.
]]

local Probe = {}

local out
local seen

local function w(line)
    if out then out:write(line, "\n") end
end

local function sortedKeys(t)
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    return keys
end

-- Writes the keys of a table/metatable chain (LuaBridge-style: methods in the metatable,
-- properties in __propget, parent class in __parent).
local function dumpMeta(prefix, mt, depth)
    if type(mt) ~= "table" or seen[mt] or depth > 4 then return end
    seen[mt] = true
    local plain = {}
    for _, k in ipairs(sortedKeys(mt)) do
        if not k:match("^__") then plain[#plain + 1] = k end
    end
    if #plain > 0 then w(prefix .. " methods: " .. table.concat(plain, ", ")) end
    if type(mt.__propget) == "table" then
        w(prefix .. " props: " .. table.concat(sortedKeys(mt.__propget), ", "))
    end
    if type(mt.__index) == "table" and mt.__index ~= mt then
        dumpMeta(prefix .. ".__index", mt.__index, depth + 1)
    end
    if type(mt.__parent) == "table" then
        dumpMeta(prefix .. ".__parent", mt.__parent, depth + 1)
    end
    local mm = getmetatable(mt)
    if type(mm) == "table" then
        dumpMeta(prefix .. ".meta", mm, depth + 1)
    end
end

local function isEnumTable(t)
    local n = 0
    for _, v in pairs(t) do
        if type(v) ~= "number" then return false end
        n = n + 1
    end
    return n > 0
end

function Probe.DumpGlobals(modDir)
    if type(io) ~= "table" then return end
    out = io.open(modDir .. "/api_dump.txt", "w")
    if not out then return end
    seen = {}
    w("== globals (" .. _VERSION .. ", REPENTOGON " .. tostring(REPENTOGON and REPENTOGON.Version) .. ")")
    for _, name in ipairs(sortedKeys(_G)) do
        local v = _G[name]
        local tv = type(v)
        if tv == "function" then
            w("fn " .. name)
        elseif tv == "table" or tv == "userdata" then
            if tv == "table" and isEnumTable(v) then
                w("enum " .. name)
            else
                w("class " .. name .. " (" .. tv .. ")")
                if tv == "table" then dumpMeta("  " .. name, v, 0) end
                dumpMeta("  " .. name .. ".mt", getmetatable(v), 0)
            end
        end
    end
    out:flush()
end

--- Dumps the metatables of live instances; call once a run has started.
function Probe.DumpInstances(modDir)
    if type(io) ~= "table" then return end
    out = io.open(modDir .. "/api_dump_instances.txt", "w")
    if not out then return end
    seen = {}
    local game = Game()
    local samples = {
        Game = game,
        Level = game:GetLevel(),
        Room = game:GetRoom(),
        HUD = game:GetHUD(),
        Player = Isaac.GetPlayer(0),
        Seeds = game:GetSeeds(),
        ItemPool = game:GetItemPool(),
        RoomDescriptor = game:GetLevel():GetCurrentRoomDesc(),
        ItemConfig = Isaac.GetItemConfig(),
        CollectibleConfig = Isaac.GetItemConfig():GetCollectible(1),
        Vector = Vector(0, 0),
    }
    for _, e in ipairs(Isaac.GetRoomEntities()) do
        local npc = e:ToNPC()
        if npc and not samples.NPC then samples.NPC = npc end
        local pickup = e:ToPickup()
        if pickup and not samples.Pickup then samples.Pickup = pickup end
    end
    local grid = game:GetRoom():GetGridEntity(game:GetRoom():GetGridIndex(Isaac.GetPlayer(0).Position + Vector(0, -40)))
    samples.GridEntity = grid
    local door = game:GetRoom():GetDoor(0) or game:GetRoom():GetDoor(1) or game:GetRoom():GetDoor(2) or game:GetRoom():GetDoor(3)
    samples.Door = door
    for _, name in ipairs(sortedKeys(samples)) do
        local v = samples[name]
        if v ~= nil then
            w("instance " .. name)
            dumpMeta("  " .. name, getmetatable(v), 0)
        else
            w("instance " .. name .. " = nil")
        end
    end
    out:close()
    out = nil
end

return Probe
