--[[
    Readers over the current room: names and categories of entities, doors and grid hazards.
    All game access for gameplay goes through here (the "Game/" layer of START_HERE 7).
]]

local World = {}

local GS, Loc = nil, nil
local nameCache = {}

function World.Init()
    GS, Loc = IsaacAccess.GameStrings, IsaacAccess.Loc
end

--- Clears cached names (after a language change).
function World.ClearNameCache()
    nameCache = {}
end

function World.Player()
    return Isaac.GetPlayer(0)
end

--- Display name of an entity from entities2.xml through EntityConfig (localized).
--- Machines and beggars have English-only names in the game's data (sighted players only see
--- their sprite), so the mod names them.
function World.EntityName(e)
    local key = e.Type .. "." .. e.Variant .. "." .. e.SubType
    local cached = nameCache[key]
    if cached then return cached end
    if e.Type == EntityType.ENTITY_SLOT and Loc.Has("slot_" .. e.Variant) then
        nameCache[key] = Loc.Get("slot_" .. e.Variant)
        return nameCache[key]
    end
    if e.Type == EntityType.ENTITY_PICKUP then
        local p = e:ToPickup()
        if p then return World.PickupName(p) end   -- not cached: prices and pill knowledge change
    end
    if e.Type == EntityType.ENTITY_BOMB then
        nameCache[key] = Loc.Get("pk_live_bomb")
        return nameCache[key]
    end
    local name
    local ok, cfg = pcall(EntityConfig.GetEntity, e.Type, e.Variant, e.SubType)
    if not ok or not cfg then ok, cfg = pcall(EntityConfig.GetEntity, e.Type, e.Variant) end
    if ok and cfg then
        local okn, raw = pcall(cfg.GetName, cfg)
        if okn and raw and raw ~= "" then name = GS.Get("Entities", raw) end
    end
    name = name or Loc.Get("entity_unknown", { type = e.Type })
    nameCache[key] = name
    return name
end

-- Boss parts named after a different entity than the boss itself: the foot of Mom and of
-- Satan ("Mom Stomp") is still Mom.
local BOSS_PART_OF = {
    [EntityType.ENTITY_MOM] = { [10] = 0 },
    [EntityType.ENTITY_SATAN] = { [10] = 0 },
}

--- The boss's name for boss intros and "defeated" (parts map to the boss they belong to).
function World.BossName(npc)
    local parts = BOSS_PART_OF[npc.Type]
    local base = parts and parts[npc.Variant]
    if base then return World.EntityName({ Type = npc.Type, Variant = base, SubType = 0 }) end
    return World.EntityName(npc)
end

function World.CollectibleName(id)
    local cfg = Isaac.GetItemConfig():GetCollectible(id)
    return cfg and GS.Get("Items", cfg.Name) or Loc.Get("entity_unknown", { type = id })
end

function World.TrinketName(id)
    local cfg = Isaac.GetItemConfig():GetTrinket(id)
    return cfg and GS.Get("Items", cfg.Name) or nil
end

function World.CardName(id)
    local cfg = Isaac.GetItemConfig():GetCard(id)
    return cfg and GS.Get("PocketItems", cfg.Name) or nil
end

local PICKUP_KEYS = {
    [PickupVariant.PICKUP_HEART] = "pickup_heart", [PickupVariant.PICKUP_COIN] = "pickup_coin",
    [PickupVariant.PICKUP_KEY] = "pickup_key", [PickupVariant.PICKUP_BOMB] = "pickup_bomb",
    [PickupVariant.PICKUP_CHEST] = "pickup_chest", [PickupVariant.PICKUP_BOMBCHEST] = "pickup_stone_chest",
    [PickupVariant.PICKUP_SPIKEDCHEST] = "pickup_spiked_chest", [PickupVariant.PICKUP_ETERNALCHEST] = "pickup_eternal_chest",
    [PickupVariant.PICKUP_MIMICCHEST] = "pickup_chest", [PickupVariant.PICKUP_LOCKEDCHEST] = "pickup_golden_chest",
    [PickupVariant.PICKUP_GRAB_BAG] = "pickup_sack", [PickupVariant.PICKUP_PILL] = "pickup_pill",
    [PickupVariant.PICKUP_LIL_BATTERY] = "pickup_battery", [PickupVariant.PICKUP_TAROTCARD] = "pickup_card",
    [PickupVariant.PICKUP_TRINKET] = "pickup_trinket", [PickupVariant.PICKUP_REDCHEST] = "pickup_red_chest",
    [PickupVariant.PICKUP_TROPHY] = "pickup_trophy", [PickupVariant.PICKUP_BED] = "pickup_bed",
    [PickupVariant.PICKUP_BIGCHEST] = "pickup_big_chest", [PickupVariant.PICKUP_POOP] = "pickup_poop",
    [PickupVariant.PICKUP_WOODENCHEST] = "pickup_wooden_chest", [PickupVariant.PICKUP_HAUNTEDCHEST] = "pickup_haunted_chest",
    [PickupVariant.PICKUP_MOMSCHEST] = "pickup_chest", [PickupVariant.PICKUP_MEGACHEST] = "pickup_mega_chest",
}

-- Subtype names a sighted player tells apart by sight (string keys pk_<group>_<subtype>).
local SUBTYPE_GROUPS = {
    [PickupVariant.PICKUP_HEART] = "pk_heart", [PickupVariant.PICKUP_COIN] = "pk_coin",
    [PickupVariant.PICKUP_KEY] = "pk_key", [PickupVariant.PICKUP_BOMB] = "pk_bomb",
    [PickupVariant.PICKUP_LIL_BATTERY] = "pk_battery", [PickupVariant.PICKUP_GRAB_BAG] = "pk_sack",
}
local CHEST_VARIANTS = {
    [PickupVariant.PICKUP_CHEST] = true, [PickupVariant.PICKUP_BOMBCHEST] = true, [PickupVariant.PICKUP_SPIKEDCHEST] = true,
    [PickupVariant.PICKUP_ETERNALCHEST] = true, [PickupVariant.PICKUP_MIMICCHEST] = true, [PickupVariant.PICKUP_LOCKEDCHEST] = true,
    [PickupVariant.PICKUP_REDCHEST] = true, [PickupVariant.PICKUP_WOODENCHEST] = true, [PickupVariant.PICKUP_HAUNTEDCHEST] = true,
    [PickupVariant.PICKUP_MOMSCHEST] = true, [PickupVariant.PICKUP_MEGACHEST] = true,
}

--- A pill as a sighted player sees it: its colour (horse pills are bigger), plus the effect once
--- identified (the HUD shows it then).
function World.PillName(color)
    local giant = color & PillColor.PILL_GIANT_FLAG ~= 0
    local base = color & PillColor.PILL_COLOR_MASK
    local colorName = Loc.Has("pill_color_" .. base) and Loc.Get("pill_color_" .. base) or tostring(base)
    local name = Loc.Get(giant and "pk_horse_pill" or "pk_pill", { color = colorName })
    local pool = Game():GetItemPool()
    local okI, known = pcall(pool.IsPillIdentified, pool, color)
    if okI and known then
        local okE, effect = pcall(pool.GetPillEffect, pool, color, Isaac.GetPlayer(0))
        local cfg = okE and effect and effect >= 0 and Isaac.GetItemConfig():GetPillEffect(effect)
        if cfg then
            name = Loc.Get("pk_pill_known", { pill = name, effect = GS.Get("PocketItems", cfg.Name) })
        end
    end
    return name
end

--- A card on the floor: tarot, playing cards and runes look alike within their kind; special
--- cards and soul stones have their own picture, so they are named.
function World.CardFloorName(id)
    local cfg = Isaac.GetItemConfig():GetCard(id)
    if not cfg then return Loc.Get("pickup_card") end
    local t = cfg.CardType
    if t == ItemConfig.CARDTYPE_TAROT or t == ItemConfig.CARDTYPE_TAROT_REVERSE then return Loc.Get("pk_card_tarot") end
    if t == ItemConfig.CARDTYPE_SUIT then return Loc.Get("pk_card_suit") end
    if t == ItemConfig.CARDTYPE_RUNE then return Loc.Get("pk_card_rune") end
    return GS.Get("PocketItems", cfg.Name)
end

--- Name of a pickup, with its shop price.
function World.PickupName(p)
    local name
    local v = p.Variant
    if v == PickupVariant.PICKUP_COLLECTIBLE then
        if p.SubType == 0 then
            name = Loc.Get("pickup_empty_pedestal")
        else
            name = World.CollectibleName(p.SubType)
            -- Curse of the Blind and "?" pedestals hide the item from sighted players too.
            local okb, blind = pcall(p.IsBlind, p)
            if okb and blind then name = Loc.Get("pickup_unknown_item") end
        end
    elseif v == PickupVariant.PICKUP_TRINKET then
        name = World.TrinketName(p.SubType & 0x7FFF) or Loc.Get("pickup_trinket")
    elseif v == PickupVariant.PICKUP_TAROTCARD then
        name = World.CardFloorName(p.SubType)
    elseif v == PickupVariant.PICKUP_PILL then
        name = World.PillName(p.SubType)
    elseif SUBTYPE_GROUPS[v] and Loc.Has(SUBTYPE_GROUPS[v] .. "_" .. p.SubType) then
        name = Loc.Get(SUBTYPE_GROUPS[v] .. "_" .. p.SubType)
    elseif CHEST_VARIANTS[v] and p.SubType == ChestSubType.CHEST_OPENED then
        name = Loc.Get("pk_chest_open")
    else
        local k = PICKUP_KEYS[v]
        name = k and Loc.Get(k) or World.EntityName(p)
    end
    if p.Price and p.Price > 0 then
        name = Loc.Get("pickup_price", { name = name, price = p.Price })
    elseif p.Price and p.Price < 0 and p.Price ~= PickupPrice.PRICE_FREE then
        name = Loc.Get("pickup_deal_cost", { name = name, cost = World.DealCost(p.Price) })
    end
    return name
end

local DEAL_KEYS = {
    [-1] = "deal_one_heart", [-2] = "deal_two_hearts", [-3] = "deal_three_soul", [-4] = "deal_heart_two_soul",
    [-5] = "deal_spikes", [-6] = "deal_soul", [-7] = "deal_one_soul", [-8] = "deal_two_soul",
    [-9] = "deal_heart_soul",
}

function World.DealCost(price)
    return Loc.Get(DEAL_KEYS[price] or "deal_unknown")
end

-- What a pickup does, in the mod's words, for the kinds a sighted player tells apart by
-- sight. Keys: pkdesc_<group>_<subtype> (hearts, coins, keys, bombs, batteries, sacks) or
-- PKDESC_VARIANT below. Rotten hearts, sticky nickels, golden pennies and golden batteries
-- have none yet.
local PKDESC_VARIANT = {
    [PickupVariant.PICKUP_CHEST] = "pkdesc_chest", [PickupVariant.PICKUP_LOCKEDCHEST] = "pkdesc_golden_chest",
    [PickupVariant.PICKUP_BOMBCHEST] = "pkdesc_stone_chest", [PickupVariant.PICKUP_SPIKEDCHEST] = "pkdesc_spiked_chest",
    [PickupVariant.PICKUP_ETERNALCHEST] = "pkdesc_eternal_chest", [PickupVariant.PICKUP_REDCHEST] = "pkdesc_red_chest",
    [PickupVariant.PICKUP_WOODENCHEST] = "pkdesc_wooden_chest", [PickupVariant.PICKUP_HAUNTEDCHEST] = "pkdesc_haunted_chest",
    [PickupVariant.PICKUP_MEGACHEST] = "pkdesc_mega_chest", [PickupVariant.PICKUP_PILL] = "pkdesc_pill",
    [PickupVariant.PICKUP_TAROTCARD] = "pkdesc_card", [PickupVariant.PICKUP_TRINKET] = "pkdesc_trinket",
}
-- Plain kinds whose name says it all: no description in the G line (still in Ctrl+Up).
local OBVIOUS = { pkdesc_heart_1 = true, pkdesc_heart_2 = true, pkdesc_coin_1 = true, pkdesc_key_1 = true,
                  pkdesc_bomb_1 = true, pkdesc_pill = true, pkdesc_card = true, pkdesc_trinket = true }

local function pickupDescKey(p)
    local g = SUBTYPE_GROUPS[p.Variant]
    if g then
        local k = "pkdesc_" .. g:sub(4) .. "_" .. p.SubType   -- "pk_heart" -> "pkdesc_heart_3"
        if Loc.Has(k) then return k end
        return nil
    end
    if CHEST_VARIANTS[p.Variant] and p.SubType == ChestSubType.CHEST_OPENED then return nil end
    return PKDESC_VARIANT[p.Variant]
end

--- The game's own text for a collectible or trinket: its pickup quote ("Filled with goodies").
local function quote(p)
    local cfg
    if p.Variant == PickupVariant.PICKUP_COLLECTIBLE and p.SubType > 0 then
        local okb, blind = pcall(p.IsBlind, p)
        if okb and blind then return nil end
        cfg = Isaac.GetItemConfig():GetCollectible(p.SubType)
    elseif p.Variant == PickupVariant.PICKUP_TRINKET then
        cfg = Isaac.GetItemConfig():GetTrinket(p.SubType & 0x7FFF)
    end
    if cfg and cfg.Description and cfg.Description ~= "" then
        local t = GS.Get("Items", cfg.Description)
        if t and t ~= "" then return t end
    end
    return nil
end

--- What kind of collectible: active (and its charge), passive or familiar.
local function collectibleKind(id)
    local cfg = Isaac.GetItemConfig():GetCollectible(id)
    if not cfg then return nil end
    if cfg.Type == ItemType.ITEM_ACTIVE then
        local okT, ct = pcall(function() return cfg.ChargeType end)
        if okT and ct == 1 then return Loc.Get("item_kind_active_timed") end
        if (cfg.MaxCharges or 0) <= 0 then return Loc.Get("item_kind_active_free") end
        return Loc.Get("item_kind_active", { n = cfg.MaxCharges })
    elseif cfg.Type == ItemType.ITEM_FAMILIAR then
        return Loc.Get("item_kind_familiar")
    end
    return Loc.Get("item_kind_passive")
end

--- Short description for the G line: the item's quote, or what a less obvious pickup does.
function World.PickupBrief(p)
    local q = quote(p)
    if q then return q end
    local k = pickupDescKey(p)
    if k and not OBVIOUS[k] then return Loc.Get(k) end
    return nil
end

--- Detail lines of a pickup for its Focus buffer (Ctrl+Up): what it does, what kind of item,
--- price and affordability.
function World.PickupDetails(p)
    local lines = {}
    local q = quote(p)
    if q then lines[#lines + 1] = q end
    if p.Variant == PickupVariant.PICKUP_COLLECTIBLE and p.SubType > 0 and q then
        local kind = collectibleKind(p.SubType)
        if kind then lines[#lines + 1] = kind end
    end
    local k = pickupDescKey(p)
    if k then lines[#lines + 1] = Loc.Get(k) end
    if p.Price and p.Price > 0 then
        local coins = World.Player():GetNumCoins()
        lines[#lines + 1] = Loc.Get(coins >= p.Price and "price_affordable" or "price_too_much",
            { price = p.Price, coins = coins })
    elseif p.Price and p.Price < 0 and p.Price ~= PickupPrice.PRICE_FREE then
        lines[#lines + 1] = Loc.Get("price_deal", { cost = World.DealCost(p.Price) })
    end
    return lines
end

--- What a machine or beggar does (slot_desc_<variant>, else "walk into it").
function World.SlotDesc(e)
    local k = "slot_desc_" .. e.Variant
    return Loc.Get(Loc.Has(k) and k or "slot_desc_any")
end

--- Why touching this pickup does nothing (the game shows nothing either; a sighted player knows
--- from the HUD): not enough coins, health full. nil when it can be taken.
function World.PickupRefusal(pk, player)
    if pk.Price and pk.Price > 0 and player:GetNumCoins() < pk.Price then
        return Loc.Get("price_too_much", { price = pk.Price, coins = player:GetNumCoins() })
    end
    if pk.Variant == PickupVariant.PICKUP_HEART then
        local st = pk.SubType
        local H = HeartSubType
        local ok, can = true, true
        if st == H.HEART_FULL or st == H.HEART_HALF or st == H.HEART_DOUBLEPACK or st == H.HEART_SCARED then
            ok, can = pcall(player.CanPickRedHearts, player)
        elseif st == H.HEART_SOUL or st == H.HEART_HALF_SOUL then
            ok, can = pcall(player.CanPickSoulHearts, player)
        elseif st == H.HEART_BLACK then
            ok, can = pcall(player.CanPickBlackHearts, player)
        elseif st == H.HEART_BONE then
            ok, can = pcall(player.CanPickBoneHearts, player)
        elseif st == H.HEART_ROTTEN then
            ok, can = pcall(player.CanPickRottenHearts, player)
        elseif st == H.HEART_GOLDEN then
            ok, can = pcall(player.CanPickGoldenHearts, player)
        elseif st == H.HEART_BLENDED then
            local ok1, r = pcall(player.CanPickRedHearts, player)
            local ok2, so = pcall(player.CanPickSoulHearts, player)
            can = (ok1 and r) or (ok2 and so)
        end
        if ok and can == false then return Loc.Get("pickup_health_full") end
    end
    return nil
end

--- Enemies a sighted player would treat as threats right now.
function World.Enemies()
    local out = {}
    for _, e in ipairs(Isaac.GetRoomEntities()) do
        local npc = e:ToNPC()
        if npc and npc:IsActiveEnemy(false) and npc:IsVulnerableEnemy() and not npc:HasEntityFlags(EntityFlag.FLAG_FRIENDLY) then
            out[#out + 1] = npc
        end
    end
    return out
end

function World.EnemyProjectiles()
    local out = {}
    for _, e in ipairs(Isaac.FindByType(EntityType.ENTITY_PROJECTILE)) do
        out[#out + 1] = e
    end
    return out
end

function World.Pickups()
    local out = {}
    for _, e in ipairs(Isaac.FindByType(EntityType.ENTITY_PICKUP)) do
        local p = e:ToPickup()
        if p and not (p.Variant == PickupVariant.PICKUP_COLLECTIBLE and p.SubType == 0) then
            out[#out + 1] = p
        end
    end
    return out
end

local DIR_DOOR_KEYS = { [0] = "dir_left", [1] = "dir_up", [2] = "dir_right", [3] = "dir_down" }

--- Doors of the current room: { pos, text, slot }.
function World.Doors()
    local room = Game():GetRoom()
    local out = {}
    for slot = 0, 7 do
        local door = room:GetDoor(slot)
        -- An undiscovered secret door is invisible to sighted players: it only shows (as an
        -- open hole) once bombed. Never reveal it.
        local t = door and door.TargetRoomType
        local hiddenSecret = door and (t == RoomType.ROOM_SECRET or t == RoomType.ROOM_SUPERSECRET
            or t == RoomType.ROOM_ULTRASECRET) and not door:IsOpen()
        if door and not hiddenSecret then
            local target = Loc.Get("room_type_" .. tostring(door.TargetRoomType))
            local state
            if door:IsLocked() then state = Loc.Get("door_locked")
            elseif door:IsOpen() then state = Loc.Get("door_open")
            else state = Loc.Get("door_closed") end
            -- Curse room doors are spiked: walking through either way costs health.
            local spiked = door.TargetRoomType == RoomType.ROOM_CURSE or room:GetType() == RoomType.ROOM_CURSE
            if spiked then state = Loc.Get("door_spiked", { state = state }) end
            local side = Loc.Get(DIR_DOOR_KEYS[door.Direction] or "dir_here")
            -- Short form for door lists: "down to Curse room, spiked".
            local short = side
            if door.TargetRoomType ~= RoomType.ROOM_DEFAULT then short = Loc.Get("door_short_to", { side = side, target = target }) end
            if door:IsLocked() then short = Loc.Get("door_short_state", { text = short, state = Loc.Get("door_locked") }) end
            if spiked then short = Loc.Get("door_short_state", { text = short, state = Loc.Get("door_spiked_short") }) end
            out[#out + 1] = {
                pos = door.Position,
                slot = slot,
                -- An ordinary room is not named ("Door left, open", not "to Room").
                text = door.TargetRoomType == RoomType.ROOM_DEFAULT
                    and Loc.Get("door_entry_plain", { side = side, state = state })
                    or Loc.Get("door_entry", { side = side, target = target, state = state }),
                short = short,
                open = door:IsOpen(),
            }
        end
    end
    return out
end

--- Dev: every entity in the room with the filters the mod applies (for classification bugs).
function World.DebugDump()
    for _, e in ipairs(Isaac.GetRoomEntities()) do
        local npc = e:ToNPC()
        IsaacAccess.Log.Info(string.format("ENT %d.%d.%d %s npc=%s active=%s vuln=%s hp=%.1f",
            e.Type, e.Variant, e.SubType, World.EntityName(e), tostring(npc ~= nil),
            tostring(npc and npc:IsActiveEnemy(false)), tostring(npc and npc:IsVulnerableEnemy()), e.HitPoints))
    end
end


-------------------------------------------------------------------- grid

local G = GridEntityType
-- Grid entity type -> string key. Decorations, walls and doors are left out (doors come from
-- World.Doors, walls from collision).
local GRID_KEYS = {
    [G.GRID_ROCK] = "grid_rock", [G.GRID_ROCKB] = "grid_block", [G.GRID_ROCKT] = "grid_tinted_rock",
    [G.GRID_ROCK_BOMB] = "grid_bomb_rock", [G.GRID_ROCK_ALT] = "grid_rock", [G.GRID_ROCK_ALT2] = "grid_rock",
    [G.GRID_ROCK_SS] = "grid_rock", [G.GRID_ROCK_SPIKED] = "grid_spiked_rock", [G.GRID_ROCK_GOLD] = "grid_gold_rock",
    [G.GRID_PIT] = "grid_pit", [G.GRID_SPIKES] = "grid_spikes", [G.GRID_SPIKES_ONOFF] = "grid_spikes",
    [G.GRID_SPIDERWEB] = "grid_web", [G.GRID_LOCK] = "grid_key_block", [G.GRID_TNT] = "grid_tnt",
    [G.GRID_POOP] = "grid_poop", [G.GRID_TRAPDOOR] = "grid_trapdoor", [G.GRID_STAIRS] = "grid_stairs",
    [G.GRID_PRESSURE_PLATE] = "grid_button", [G.GRID_STATUE] = "grid_statue", [G.GRID_PILLAR] = "grid_pillar",
    [G.GRID_TELEPORTER] = "grid_teleporter",
}
--- Grid things that never block but are seen on the floor (spikes, trapdoors, plates, webs).
function World.GridIsPassive(t)
    return t == G.GRID_SPIKES or t == G.GRID_SPIKES_ONOFF or t == G.GRID_TRAPDOOR or t == G.GRID_STAIRS
        or t == G.GRID_PRESSURE_PLATE or t == G.GRID_SPIDERWEB or t == G.GRID_TELEPORTER
end

--- String key of a grid entity type ("grid_rock"), or nil.
function World.GridKey(t)
    return GRID_KEYS[t]
end

local GRID_HAZARD = { [G.GRID_SPIKES] = true, [G.GRID_SPIKES_ONOFF] = true, [G.GRID_ROCK_SPIKED] = true }
-- Grid things worth walking to (guidance targets).
local GRID_TARGET = { [G.GRID_TRAPDOOR] = true, [G.GRID_STAIRS] = true, [G.GRID_PRESSURE_PLATE] = true,
                      [G.GRID_TELEPORTER] = true }

--- Present grid things: { idx, type, key, pos, hazard, target }. Destroyed rocks and poops
--- (no collision left) are skipped, except things that never collide (spikes, plates, webs...).
function World.GridThings()
    local room = Game():GetRoom()
    local out = {}
    for i = 0, room:GetGridSize() - 1 do
        local ge = room:GetGridEntity(i)
        if ge then
            local t = ge:GetType()
            local key = GRID_KEYS[t]
            if key then
                local blocks = ge.CollisionClass ~= GridCollisionClass.COLLISION_NONE
                local passive = GRID_HAZARD[t] or GRID_TARGET[t] or t == G.GRID_SPIDERWEB
                if blocks or passive then
                    out[#out + 1] = { idx = i, type = t, key = key, pos = room:GetGridPosition(i),
                                      hazard = GRID_HAZARD[t] or false, target = GRID_TARGET[t] or false }
                end
            end
        end
    end
    return out
end

--- "6 rocks, 2 pits"
function World.ObstacleSummary(things)
    local counts, order = {}, {}
    for _, g in ipairs(things) do
        if not g.target then
            if not counts[g.key] then counts[g.key] = 0; order[#order + 1] = g.key end
            counts[g.key] = counts[g.key] + 1
        end
    end
    local parts = {}
    for _, k in ipairs(order) do parts[#parts + 1] = Loc.Get(k .. "_count", { n = counts[k] }) end
    return table.concat(parts, ", ")
end

--- Fires and other hazard entities: burning fireplaces and lit bombs (any bomb hurts the
--- player, his own included).
function World.HazardEntities()
    local out = {}
    for _, e in ipairs(Isaac.FindByType(EntityType.ENTITY_FIREPLACE)) do
        if e.HitPoints > 1 then out[#out + 1] = e end
    end
    for _, e in ipairs(Isaac.FindByType(EntityType.ENTITY_BOMB)) do
        if not e:IsDead() then out[#out + 1] = e end
    end
    return out
end

--- Guidance targets: doors, items, pickups, machines and beggars, grid targets; nearest first.
function World.Targets(p)
    local list = {}
    for _, d in ipairs(World.Doors()) do
        list[#list + 1] = { pos = d.pos, name = d.text, key = "door" .. d.slot, isDoor = true }
    end
    for _, pk in ipairs(World.Pickups()) do
        list[#list + 1] = { pos = pk.Position, name = World.PickupName(pk), entity = pk, details = World.PickupDetails(pk),
                            brief = World.PickupBrief(pk), key = "e" .. pk.InitSeed .. ":" .. pk.Index }
    end
    for _, e in ipairs(Isaac.FindByType(EntityType.ENTITY_SLOT)) do
        local desc = World.SlotDesc(e)
        list[#list + 1] = { pos = e.Position, name = World.EntityName(e), entity = e, brief = desc, details = { desc },
                            key = "e" .. e.InitSeed .. ":" .. e.Index }
    end
    for _, g in ipairs(World.GridThings()) do
        if g.target then
            list[#list + 1] = { pos = g.pos, name = Loc.Get(g.key), key = "grid" .. g.idx }
        end
    end
    -- Walls the minimap suggests bombing (Map.SecretWalls): listed after everything else.
    local walls = IsaacAccess.Map and IsaacAccess.Map.SecretWalls() or {}
    for _, t in ipairs(list) do t.dist = (t.pos - p.Position):Length() end
    table.sort(list, function(a, b) return a.dist < b.dist end)
    for _, w in ipairs(walls) do
        list[#list + 1] = { pos = w.pos, name = Loc.Get("secret_wall", { side = w.side }), key = "secret" .. w.slot,
                            isDoor = true, isWall = true, dist = (w.pos - p.Position):Length() }
    end
    return list
end

function World.RoomTypeName()
    local room = Game():GetRoom()
    local level = Game():GetLevel()
    if room:GetType() == RoomType.ROOM_DEFAULT and level:GetCurrentRoomIndex() == level:GetStartingRoomIndex() then
        return Loc.Get("room_start")
    end
    return Loc.Get("room_type_" .. tostring(room:GetType()))
end

--- "Doors: up, down to Curse room, spiked, right to Treasure room"
function World.DoorSummary()
    local parts = {}
    for _, d in ipairs(World.Doors()) do parts[#parts + 1] = d.short end
    if #parts == 0 then return Loc.Get("doors_none") end
    return Loc.Get("doors_list", { list = table.concat(parts, "; ") })
end

return World
