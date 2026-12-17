--[[
    In-run play: room and floor announcements, HUD keys, event speech, the room scan and the
    live positional cues. Real-time play: speech says what happened, cues say where things are
    (template_shooter intro).

    HUD keys (game bindings checked: WASD, arrows, E, Space, Q, Left Ctrl, Tab, Left Alt, F, R,
    M, P are the game's; these letters are free):
      H health   C coins, bombs, keys   I items   L location   Z scan the room
]]

local Gameplay = {}

local Loc, Speech, World, Spatial, Buffers, Text
local function L(k, a) return Loc.Get(k, a) end

local inRun = false
local lastCounts = nil
local lastHealth = nil
local lastEnemyCount = nil
local knownDoors = {}        -- door slot -> true for doors present (to announce new ones)
local lastCharge = nil       -- active item charge, for "ready"
local pendingBossIntro = false
local onlineSpoken = false
local knownPickups = {}      -- InitSeed -> true for pickups present (to announce new ones)
local knownGridTargets = {}  -- grid index -> true for trapdoors/stairs present
local bossMarks = {}         -- boss key -> last 25 % band announced
local wasClear = nil
local cuesMuted = false
local lastDamageSource = nil      -- name of what last hurt the player (for the death screen)
local pendingRoomAnnounce = false  -- set on room entry, spoken on the room's first update
local pendingSince = 0
local newLevel = false             -- the next room announcement starts with the floor name
local bannerSkip = nil             -- { title, untilTime }: the floor banner already said with the room
local defeatedNames = {}           -- boss names announced as defeated in this room

-- Cue tuning (START_HERE 13.7: kept in one place, to be tuned with the user).
local CUE = {
    enemyMax = 3,              -- nearest enemies that ping at once (voice budget)
    enemyIntervalNear = 260,   -- ms between pings when touching (the cue is ~120 ms long)
    enemyIntervalFar = 1100,   -- ms between pings at Spatial.FAR
    enemyGain = 0.55,
    masterVolume = 0.6,        -- first measurement (2026-12-06): 4 flies at 0.9 gain clipped
    projectileRange = 160,     -- units; only incoming shots closer than this
    projectileInterval = 110,
    projectileGain = 0.8,
    scanGap = 170,             -- ms between scan one-shots
    obstacleProbe = 34,        -- units ahead of the player checked while walking
    obstacleRepeat = 350,      -- ms before the same blocked cell sounds again
    obstacleGain = 0.6,
    wallGain = 0.3,
    hazardRange = 64,          -- units (1.6 tiles)
    bombRange = 120,           -- units: lit bombs (blast radius is about 2 tiles)
    hazardRepeat = 450,
    hazardGain = 0.7,
}

local nextPing = {}        -- entity key -> time of its next ping
local nextCell = {}        -- grid index -> time it may sound again (obstacle/hazard sensor)
local scanQueue = {}       -- { time, name, pan, pitch, gain, muffled }

local function now() return Isaac.GetTime() end

local function entityKey(e)
    return tostring(e.InitSeed) .. ":" .. tostring(e.Index)
end

-------------------------------------------------------------------- health and counts

local function halves(n)
    -- n half hearts -> "3", "2 and a half", "a half"
    local whole = n // 2
    local half = n % 2 == 1
    if whole == 0 and half then return L("half_heart") end
    if half then return L("hearts_and_half", { n = whole }) end
    return tostring(whole)
end

local function bitCount(x)
    local c = 0
    while x and x > 0 do c = c + (x & 1); x = x >> 1 end
    return c
end

local function curseActive(curse)
    return (Game():GetLevel():GetCurses() & curse) ~= 0
end

local function healthLines(p)
    -- Curse of the Unknown hides the health bar from sighted players too.
    if curseActive(LevelCurse.CURSE_OF_THE_UNKNOWN) then return { L("health_unknown") } end
    local lines = {}
    local red, max = p:GetHearts(), p:GetMaxHearts()
    if max > 0 or red > 0 then
        lines[#lines + 1] = L("health_red", { n = halves(red), max = halves(max) })
    end
    local soulTotal = p:GetSoulHearts()
    local black = bitCount(p:GetBlackHearts()) * 2
    local soul = math.max(0, soulTotal - black)
    if soul > 0 then lines[#lines + 1] = L("health_soul", { n = halves(soul) }) end
    if black > 0 then lines[#lines + 1] = L("health_black", { n = halves(math.min(black, soulTotal)) }) end
    local bone = p:GetBoneHearts()
    if bone > 0 then lines[#lines + 1] = L("health_bone", { n = bone }) end
    if p:GetEternalHearts() > 0 then lines[#lines + 1] = L("health_eternal") end
    local gold = p:GetGoldenHearts()
    if gold > 0 then lines[#lines + 1] = L("health_golden", { n = gold }) end
    local rotten = p:GetRottenHearts()
    if rotten > 0 then lines[#lines + 1] = L("health_rotten", { n = rotten }) end
    local broken = p:GetBrokenHearts()
    if broken > 0 then lines[#lines + 1] = L("health_broken", { n = broken }) end
    if #lines == 0 then lines[1] = L("health_none") end
    return lines
end

local function healthTotal(p)
    return p:GetHearts() + p:GetSoulHearts() + p:GetBoneHearts() * 2 + p:GetEternalHearts()
end

local function counts(p)
    return { coins = p:GetNumCoins(), bombs = p:GetNumBombs(), keys = p:GetNumKeys() }
end

local function itemLines(p)
    local lines = {}
    local active = p:GetActiveItem(ActiveSlot.SLOT_PRIMARY)
    if active and active > 0 then
        local charge = p:GetActiveCharge(ActiveSlot.SLOT_PRIMARY)
        local cfg = Isaac.GetItemConfig():GetCollectible(active)
        local maxc = cfg and cfg.MaxCharges or 0
        if maxc > 0 then
            lines[#lines + 1] = L("item_active_charge", { name = World.CollectibleName(active), n = charge, max = maxc })
        else
            lines[#lines + 1] = L("item_active", { name = World.CollectibleName(active) })
        end
    else
        lines[#lines + 1] = L("item_no_active")
    end
    local card = p:GetCard(0)
    local pill = p:GetPill(0)
    if card and card > 0 then
        lines[#lines + 1] = L("item_card", { name = World.CardName(card) or L("pickup_card") })
    elseif pill and pill > 0 then
        lines[#lines + 1] = Gameplay.PillName(pill)   -- already "Pill, all orange"
    end
    local trinket = p:GetTrinket(0)
    if trinket and trinket > 0 then
        lines[#lines + 1] = L("item_trinket", { name = World.TrinketName(trinket & 0x7FFF) or "" })
    end
    lines[#lines + 1] = L("item_collectible_count", { n = p:GetCollectibleCount() })
    return lines
end

function Gameplay.PillName(color)
    return World.PillName(color)
end

local function fmt2(x) return string.format("%.2f", x) end

--- The six stats the pause screen and the optional stats HUD show.
function Gameplay.StatLines(p)
    return {
        L("stat_speed", { v = fmt2(p.MoveSpeed) }),
        L("stat_tears", { v = fmt2(30 / (p.MaxFireDelay + 1)) }),
        L("stat_damage", { v = fmt2(p.Damage) }),
        L("stat_range", { v = fmt2(p.TearRange / 40) }),
        L("stat_shot_speed", { v = fmt2(p.ShotSpeed) }),
        L("stat_luck", { v = fmt2(p.Luck) }),
    }
end

-------------------------------------------------------------------- room

local function roomSummary()
    local room = Game():GetRoom()
    local parts = { World.RoomTypeName() }
    local list = World.Enemies()
    local enemies = #list
    if enemies > 0 then
        -- Grouped by kind, most numerous first: "5 enemies: 2 Fatty, 2 Attack Fly, Moter".
        local counts, order = {}, {}
        for _, e in ipairs(list) do
            local n = World.EntityName(e)
            if not counts[n] then counts[n] = 0; order[#order + 1] = n end
            counts[n] = counts[n] + 1
        end
        table.sort(order, function(a, b) return counts[a] > counts[b] end)
        local names = {}
        for _, n in ipairs(order) do
            names[#names + 1] = counts[n] > 1 and L("enemy_group", { n = counts[n], name = n }) or n
        end
        local p = World.Player()
        if enemies == 1 and p then
            -- "1 enemy: Sloth, 2 tiles down"
            parts[#parts + 1] = L("room_enemies_named", { n = 1, names = L("thing_at", { name = names[1], where = Spatial.Describe(p.Position, list[1].Position) }) })
            p = nil
        else
            parts[#parts + 1] = L("room_enemies_named", { n = enemies, names = table.concat(names, ", ") })
        end
        -- Where the closest one is: the first thing to react to.
        if p then
            local best, bd
            for _, e in ipairs(list) do
                local d = (e.Position - p.Position):Length()
                if not bd or d < bd then best, bd = e, d end
            end
            parts[#parts + 1] = L("room_nearest", { name = World.EntityName(best), where = Spatial.Describe(p.Position, best.Position) })
        end
    elseif room:IsClear() then
        parts[#parts + 1] = L("room_clear_state")
    end
    local items, pickups = 0, 0
    for _, p in ipairs(World.Pickups()) do
        if p.Variant == PickupVariant.PICKUP_COLLECTIBLE then items = items + 1 else pickups = pickups + 1 end
    end
    if items > 0 then parts[#parts + 1] = L("room_items", { n = items }) end
    if pickups > 0 then parts[#parts + 1] = L("room_pickups", { n = pickups }) end
    -- Machines and beggars, and the way down, by name (a sighted player spots them at once).
    local seen = {}
    for _, e in ipairs(Isaac.FindByType(EntityType.ENTITY_SLOT)) do
        local n = World.EntityName(e)
        if not seen[n] then seen[n] = true; parts[#parts + 1] = n end
    end
    for _, g in ipairs(World.GridThings()) do
        if g.target and g.type ~= GridEntityType.GRID_PRESSURE_PLATE then
            local n = L(g.key)
            if not seen[n] then seen[n] = true; parts[#parts + 1] = n end
        end
    end
    return Text.Join(parts)
end

--[[
    The room described as a sighted player takes it in on entry (2026-12-13, user: "describe the
    room: a door on your right, a fireplace to the left, a trap..."): what kind of room, the
    enemies and where they are, the doors (and the one you came through), what is for sale or
    lying around, machines, the way down and hazards; in a calm room also the obstacles. In a
    fight it stays shorter (pickups are counted, obstacles left out). Returns a list of sentences.
    full = false gives the old one-line summary (setting describeRooms off).
]]
local DESCRIBE_CLEAR = { [RoomType.ROOM_DEFAULT] = true, [RoomType.ROOM_BOSS] = true, [RoomType.ROOM_MINIBOSS] = true,
                         [RoomType.ROOM_CHALLENGE] = true, [RoomType.ROOM_BOSSRUSH] = true }

local function groupedText(groups, p)
    local out = {}
    for _, g in ipairs(groups) do
        local where = Spatial.Rough(p.Position, g.pos)
        if g.count > 1 then
            out[#out + 1] = L("group_at", { n = g.count, name = Loc.Plural(g.name, g.count), where = where })
        else
            out[#out + 1] = L("thing_at", { name = g.name, where = where })
        end
    end
    return out
end

--- Groups things by name, nearest group first: { name, count, pos (nearest), d }.
local function groupByName(list)
    local by, order = {}, {}
    for _, t in ipairs(list) do
        local g = by[t.name]
        if not g then g = { name = t.name, count = 0 }; by[t.name] = g; order[#order + 1] = g end
        g.count = g.count + 1
        if not g.d or t.d < g.d then g.d, g.pos = t.d, t.pos end
    end
    table.sort(order, function(a, b) return a.d < b.d end)
    return order
end

local function describeRoom(full)
    if not full then return { roomSummary() } end
    local p = World.Player()
    local game = Game()
    local room, level = game:GetRoom(), game:GetLevel()
    local parts = {}
    local enemies = World.Enemies()
    local fight = #enemies > 0
    local function dist(pos) return (pos - p.Position):Length() end
    local function at(name, pos) return L("thing_at", { name = name, where = Spatial.Rough(p.Position, pos) }) end

    local head = World.RoomTypeName()
    if not fight and room:IsClear() and DESCRIBE_CLEAR[room:GetType()] then head = Text.Join({ head, L("room_clear_state") }) end
    parts[#parts + 1] = head

    if fight then
        local list = {}
        for _, e in ipairs(enemies) do list[#list + 1] = { name = World.EntityName(e), pos = e.Position, d = dist(e.Position) } end
        parts[#parts + 1] = L("room_enemies_named", { n = #enemies, names = table.concat(groupedText(groupByName(list), p), "; ") })
    end

    -- Doors, the one you came through last.
    local okE, enter = pcall(function() return level.EnterDoor end)
    local doors, back = {}, nil
    for _, d in ipairs(World.Doors()) do
        if okE and d.slot == enter then back = L("door_came_in", { text = d.short }) else doors[#doors + 1] = d.short end
    end
    if back then doors[#doors + 1] = back end
    if #doors > 0 then parts[#parts + 1] = L("doors_list", { list = table.concat(doors, "; "), n = #doors }) end

    -- Things to take: wares, devil deals, item pedestals, pickups.
    local wares, deals, items, pickups = {}, {}, {}, {}
    for _, pk in ipairs(World.Pickups()) do
        local t = { text = at(World.PickupName(pk), pk.Position), d = dist(pk.Position) }
        if pk.Price and pk.Price > 0 then wares[#wares + 1] = t
        elseif pk.Price and pk.Price < 0 and pk.Price ~= PickupPrice.PRICE_FREE then deals[#deals + 1] = t
        elseif pk.Variant == PickupVariant.PICKUP_COLLECTIBLE then items[#items + 1] = t
        else pickups[#pickups + 1] = t end
    end
    local function texts(list)
        table.sort(list, function(a, b) return a.d < b.d end)
        local out = {}
        for _, t in ipairs(list) do out[#out + 1] = t.text end
        return table.concat(out, "; ")
    end
    if #wares > 0 then parts[#parts + 1] = L("room_desc_sale", { list = texts(wares) }) end
    if #deals > 0 then parts[#parts + 1] = L("room_desc_deals", { list = texts(deals) }) end
    if #items > 0 then parts[#parts + 1] = L("room_desc_items", { n = #items, list = texts(items) }) end
    if #pickups > 0 then
        if fight or #pickups > 3 then
            table.sort(pickups, function(a, b) return a.d < b.d end)
            parts[#parts + 1] = L("room_desc_pickups_many", { n = #pickups, list = pickups[1].text })
        else
            parts[#parts + 1] = L("room_desc_pickups", { n = #pickups, list = texts(pickups) })
        end
    end

    -- Machines and beggars, the way down, buttons; then hazards grouped by kind.
    local others = {}
    for _, e in ipairs(Isaac.FindByType(EntityType.ENTITY_SLOT)) do
        others[#others + 1] = { text = at(World.EntityName(e), e.Position), d = dist(e.Position) }
    end
    local hazards = {}
    for _, g in ipairs(World.GridThings()) do
        if g.target then others[#others + 1] = { text = at(L(g.key), g.pos), d = dist(g.pos) }
        elseif g.hazard then hazards[#hazards + 1] = { name = L(g.key), pos = g.pos, d = dist(g.pos) } end
    end
    for _, e in ipairs(World.HazardEntities()) do
        if e.Type == EntityType.ENTITY_FIREPLACE then
            hazards[#hazards + 1] = { name = World.EntityName(e), pos = e.Position, d = dist(e.Position) }
        end
    end
    if #others > 0 then parts[#parts + 1] = texts(others) end
    if #hazards > 0 then parts[#parts + 1] = table.concat(groupedText(groupByName(hazards), p), "; ") end

    if not fight then
        local solid = {}
        for _, g in ipairs(World.GridThings()) do if not g.hazard then solid[#solid + 1] = g end end
        local obstacles = World.ObstacleSummary(solid)
        if obstacles ~= "" then parts[#parts + 1] = L("room_obstacles", { list = obstacles }) end
    end
    return parts
end

-- The first room of a run has the controls drawn on its floor (gfx/backdrop/controls.anm2, one
-- frame per character; key glyphs from controls_buttons.anm2 follow the player's bindings, the
-- mod names the default keys). Words per character as drawn, PlayerType -> list of string keys.
local CONTROLS_DEFAULT = { "ctl_move", "ctl_attack", "ctl_bomb", "ctl_item" }
local CONTROLS = {
    [7] = { "ctl_move", "ctl_attack_hold", "ctl_bomb", "ctl_item" },          -- Azazel
    [16] = { "ctl_move", "ctl_attack", "ctl_bomb", "ctl_item", "ctl_switch" }, -- The Forgotten
    [17] = { "ctl_move", "ctl_attack", "ctl_bomb", "ctl_item", "ctl_switch" },
    [19] = { "ctl_move", "ctl_attack", "ctl_bomb", "ctl_item_je", "ctl_hold_ctrl" }, -- Jacob and Esau
    [20] = { "ctl_move", "ctl_attack", "ctl_bomb", "ctl_item_je", "ctl_hold_ctrl" },
    [22] = { "ctl_move", "ctl_attack", "ctl_bomb", "ctl_hug" },                -- Tainted Magdalene
    [23] = { "ctl_move", "ctl_attack", "ctl_collect", "ctl_craft" },           -- Tainted Cain
    [24] = { "ctl_move", "ctl_attack", "ctl_bomb", "ctl_phase" },             -- Tainted Judas
    [25] = { "ctl_move", "ctl_attack", "ctl_poop", "ctl_hold" },               -- Tainted ???
    [26] = { "ctl_move", "ctl_attack", "ctl_bleed", "ctl_item" },              -- Tainted Eve
    [27] = { "ctl_move", "ctl_attack", "ctl_bomb", "ctl_kill" },               -- Tainted Samson
    [28] = { "ctl_move", "ctl_attack_hold", "ctl_bomb", "ctl_item" },          -- Tainted Azazel
    [37] = { "ctl_move", "ctl_attack", "ctl_bomb", "ctl_repent" },             -- Tainted Jacob
    [39] = { "ctl_move", "ctl_attack", "ctl_bomb", "ctl_repent" },
}

local function floorControlsLine()
    local game = Game()
    local level = game:GetLevel()
    if game:IsGreedMode() or level:GetStage() ~= LevelStage.STAGE1_1 then return nil end
    if level:GetCurrentRoomIndex() ~= level:GetStartingRoomIndex() then return nil end
    local p = World.Player()
    local words = {}
    local keys = CONTROLS[p:GetPlayerType()] or CONTROLS_DEFAULT
    -- On a gamepad the drawing shows the pad's buttons: name the buttons the game binds.
    local Pad = IsaacAccess.Gamepad
    if Pad.IsPlayerOnPad(p) then
        local BA = ButtonAction
        local PAD_ACTIONS = {
            ctl_move = { BA.ACTION_LEFT }, ctl_attack = { BA.ACTION_SHOOTLEFT },
            ctl_attack_hold = { BA.ACTION_SHOOTLEFT }, ctl_bomb = { BA.ACTION_BOMB },
            ctl_item = { BA.ACTION_ITEM }, ctl_switch = { BA.ACTION_DROP }, ctl_hold_ctrl = { BA.ACTION_DROP },
            ctl_item_je = { BA.ACTION_ITEM, BA.ACTION_PILLCARD },
        }
        for _, k in ipairs(keys) do
            local acts = PAD_ACTIONS[k]
            local a = acts and Pad.ActionLabel(acts[1])
            local b = acts and acts[2] and Pad.ActionLabel(acts[2])
            if acts and a and (not acts[2] or b) then
                words[#words + 1] = L(k:gsub("^ctl_", "ctl_pad_"), { a = a, b = b })
            elseif not acts then
                words[#words + 1] = L(k)
            end
        end
        return L("floor_controls_pad", { list = table.concat(words, "; ") })
    end
    for _, k in ipairs(keys) do words[#words + 1] = L(k) end
    return L("floor_controls", { list = table.concat(words, "; ") })
end

--- Everything in the room, nearest first: { pos, text, cue }.
local function roomThings()
    local p = World.Player()
    local things = {}
    for _, e in ipairs(World.Enemies()) do
        things[#things + 1] = { pos = e.Position, name = World.EntityName(e), cue = "enemy" }
    end
    for _, pk in ipairs(World.Pickups()) do
        local cue = pk.Variant == PickupVariant.PICKUP_COLLECTIBLE and "item" or "pickup"
        things[#things + 1] = { pos = pk.Position, name = World.PickupName(pk), cue = cue }
    end
    for _, d in ipairs(World.Doors()) do
        things[#things + 1] = { pos = d.pos, name = d.text, cue = "door" }
    end
    for _, e in ipairs(Isaac.FindByType(EntityType.ENTITY_SLOT)) do
        things[#things + 1] = { pos = e.Position, name = World.EntityName(e), cue = "pickup" }
    end
    for _, g in ipairs(World.GridThings()) do
        if g.hazard or g.target then
            things[#things + 1] = { pos = g.pos, name = L(g.key), cue = g.hazard and "hazard" or "door" }
        end
    end
    for _, e in ipairs(World.HazardEntities()) do
        things[#things + 1] = { pos = e.Position, name = World.EntityName(e), cue = "hazard" }
    end
    for _, t in ipairs(things) do
        t.dist = (t.pos - p.Position):Length()
        t.text = L("thing_at", { name = t.name, where = Spatial.Describe(p.Position, t.pos) })
    end
    -- Threats first (what a sighted player looks at first in a fight), then hazards close by,
    -- then items, pickups and machines, then doors, then distant hazards; nearest first inside
    -- each group.
    local NEAR_HAZARD = Spatial.TILE * 2
    local function rank(t)
        if t.cue == "enemy" then return 0 end
        if t.cue == "hazard" then return t.dist <= NEAR_HAZARD and 1 or 4 end
        if t.cue == "door" then return 3 end
        return 2
    end
    table.sort(things, function(a, b)
        local ra, rb = rank(a), rank(b)
        if ra ~= rb then return ra < rb end
        return a.dist < b.dist
    end)
    return things
end

local function roomBufferLines()
    local lines = describeRoom(true)
    local controls = floorControlsLine()
    if controls then lines[#lines + 1] = controls end
    for _, t in ipairs(roomThings()) do lines[#lines + 1] = t.text end
    return lines
end

local function announceRoom(extra)
    local text = Text.Join(describeRoom(IsaacAccess.Settings.Get("describeRooms")), ". ")
    if extra then text = text .. ". " .. extra end
    if newLevel then
        -- A new floor: its name first (the game's banner shows it a moment later and is then
        -- not repeated; a curse in the banner is still spoken).
        newLevel = false
        local name = Game():GetLevel():GetName()
        if name and name ~= "" then
            text = L("location_line", { floor = name, room = text })
            bannerSkip = { title = Text.Clean(name), untilTime = now() + 6000 }
        end
    end
    Speech.SayEvent(text)
    -- The game's only tutorial: the controls drawn on the floor of the run's first room.
    local room = Game():GetRoom()
    local okF, first = pcall(room.IsFirstVisit, room)
    if okF and first then
        local controls = floorControlsLine()
        if controls then Speech.SayEvent(controls) end
    end
    Buffers.Get("room"):Set(roomBufferLines(), -1)
end

-------------------------------------------------------------------- scan

function Gameplay.Scan()
    local p = World.Player()
    local things = roomThings()
    if #things == 0 then
        Speech.Say(L("scan_nothing"))
        return
    end
    local t0 = now()
    scanQueue = {}
    for i, t in ipairs(things) do
        local pan, c, muffled = Spatial.CueParams(p.Position, t.pos)
        scanQueue[#scanQueue + 1] = { time = t0 + (i - 1) * CUE.scanGap, name = t.cue, pan = pan,
                                      pitch = 0.8 + 0.6 * c, gain = 0.6 + 0.4 * c, muffled = muffled }
    end
    local lines = {}
    local SPOKEN = 6
    for i = 1, math.min(SPOKEN, #things) do lines[#lines + 1] = things[i].text end
    if #things > SPOKEN then lines[#lines + 1] = L("and_more", { n = #things - SPOKEN }) end
    Speech.Say(table.concat(lines, ". "))
    Buffers.Focus("room", roomBufferLines())
end

-------------------------------------------------------------------- live cues

local function updateCues()
    local game = Game()
    if cuesMuted or game:IsPaused() then return end
    local p = World.Player()
    if not p then return end
    local t = now()

    -- Scan one-shots.
    while scanQueue[1] and scanQueue[1].time <= t do
        local s = table.remove(scanQueue, 1)
        Speech.Cue(s.name, s.pan, s.pitch, s.gain, s.muffled)
    end

    -- Nearest enemies ping, faster and higher when closer.
    local enemies = World.Enemies()
    table.sort(enemies, function(a, b)
        return (a.Position - p.Position):LengthSquared() < (b.Position - p.Position):LengthSquared()
    end)
    local seen = {}
    for i = 1, math.min(CUE.enemyMax, #enemies) do
        local e = enemies[i]
        local key = entityKey(e)
        seen[key] = true
        local pan, c, muffled = Spatial.CueParams(p.Position, e.Position)
        local due = nextPing[key]
        if not due or t >= due then
            if IsaacAccess.Settings.Get("enemyCues") then Speech.Cue("enemy", pan, 0.8 + 0.8 * c, CUE.enemyGain * (0.45 + 0.55 * c), muffled) end
            local interval = CUE.enemyIntervalFar - (CUE.enemyIntervalFar - CUE.enemyIntervalNear) * c
            nextPing[key] = t + interval
        end
    end

    -- Obstacle sensor: the cell just ahead in the walking direction (and each axis of it).
    local room = game:GetRoom()
    local vel = p.Velocity
    if vel:Length() > 0.8 then
        local dir = vel:Normalized()
        local probes = { dir }
        if math.abs(dir.X) > 0.3 and math.abs(dir.Y) > 0.3 then
            probes[2] = Vector(dir.X > 0 and 1 or -1, 0)
            probes[3] = Vector(0, dir.Y > 0 and 1 or -1)
        end
        for _, d in ipairs(probes) do
            local idx = room:GetGridIndex(p.Position + d * CUE.obstacleProbe)
            if idx >= 0 then
                local coll = room:GetGridCollision(idx)
                if coll ~= GridCollisionClass.COLLISION_NONE and (nextCell[idx] or 0) <= t then
                    local cellPos = room:GetGridPosition(idx)
                    local pan, c, muffled = Spatial.CueParams(p.Position, cellPos)
                    local wall = coll == GridCollisionClass.COLLISION_WALL
                    if IsaacAccess.Settings.Get("obstacleCues") then Speech.Cue("obstacle", pan, wall and 0.8 or 1.0, wall and CUE.wallGain or CUE.obstacleGain, muffled) end
                    nextCell[idx] = t + CUE.obstacleRepeat
                end
            end
        end
    end

    -- Hazards close by: spikes and fires.
    for _, g in ipairs(World.GridThings()) do
        if g.hazard and (g.pos - p.Position):Length() < CUE.hazardRange and (nextCell[g.idx] or 0) <= t then
            local pan, c, muffled = Spatial.CueParams(p.Position, g.pos)
            if IsaacAccess.Settings.Get("hazardCues") then Speech.Cue("hazard", pan, 0.9 + 0.4 * c, CUE.hazardGain, muffled) end
            nextCell[g.idx] = t + CUE.hazardRepeat
        end
    end
    for _, e in ipairs(World.HazardEntities()) do
        local key = entityKey(e)
        -- A lit bomb's blast reaches about two tiles: warn from farther away.
        local range = e.Type == EntityType.ENTITY_BOMB and CUE.bombRange or CUE.hazardRange
        if (e.Position - p.Position):Length() < range then
            seen[key] = true
            if not nextPing[key] or t >= nextPing[key] then
                local pan, c, muffled = Spatial.CueParams(p.Position, e.Position)
                if IsaacAccess.Settings.Get("hazardCues") then Speech.Cue("hazard", pan, 0.9 + 0.4 * c, CUE.hazardGain, muffled) end
                nextPing[key] = t + CUE.hazardRepeat
            end
        end
    end

    -- Incoming enemy shots close to the player.
    for _, pr in ipairs(World.EnemyProjectiles()) do
        local d = p.Position - pr.Position
        local dist = d:Length()
        if dist < CUE.projectileRange and pr.Velocity:Dot(d) > 0 then
            local key = entityKey(pr)
            seen[key] = true
            local due = nextPing[key]
            if not due or t >= due then
                local pan, c, muffled = Spatial.CueParams(p.Position, pr.Position)
                if IsaacAccess.Settings.Get("projectileCues") then Speech.Cue("projectile", pan, 0.9 + 0.5 * c, CUE.projectileGain * (0.5 + 0.5 * c), muffled) end
                nextPing[key] = t + CUE.projectileInterval
            end
        end
    end
    for k in pairs(nextPing) do
        if not seen[k] then nextPing[k] = nil end
    end
    IsaacAccess.Combat.Update(p)
end

--- Living bosses in the room (what the boss health bar shows).
function Gameplay.Bosses()
    local out = {}
    for _, e in ipairs(World.Enemies()) do
        if e:IsBoss() then out[#out + 1] = e end
    end
    return out
end

-------------------------------------------------------------------- per-frame events

local appearedQueue = {}   -- things that appeared and are not spoken yet
local lastPocket, lastTrinket = nil, nil
local spacePressedAt, itemUsedAt = nil, 0
local pocketText, endingText

--- The first pocket slot as spoken ("Pill, all orange", "0 - The Fool"); "" when empty.
pocketText = function(p)
    local card = p:GetCard(0)
    if card and card > 0 then return World.CardName(card) or L("pickup_card") end
    local pill = p:GetPill(0)
    if pill and pill > 0 then return Gameplay.PillName(pill) end
    return ""
end

--- The "Appeared: ..." line, built at speaking time (Speech.Channel calls it).
local function appearedText()
    local queue = appearedQueue
    appearedQueue = {}
    local p = World.Player()
    if not p then return nil end
    local items = {}
    for _, a in ipairs(queue) do
        if a.entity then
            local pk = a.entity
            if pk:Exists() and not pk:IsDead() and not (pk.Variant == PickupVariant.PICKUP_COLLECTIBLE and pk.SubType == 0) then
                items[#items + 1] = L("thing_at", { name = World.PickupName(pk), where = Spatial.Describe(p.Position, pk.Position) })
            end
        elseif a.pos then
            items[#items + 1] = L("thing_at", { name = a.name, where = Spatial.Describe(p.Position, a.pos) })
        else
            items[#items + 1] = a.text
        end
    end
    if #items == 0 then return nil end
    local shown = {}
    for i = 1, math.min(3, #items) do shown[i] = items[i] end
    local text = L("appeared", { list = table.concat(shown, ". ") })
    if #items > 3 then text = text .. ". " .. L("and_more", { n = #items - 3 }) end
    return text
end

local function pollEvents()
    local p = World.Player()
    if not p then return end
    -- Coins, bombs, keys.
    local c = counts(p)
    if lastCounts then
        for _, k in ipairs({ "coins", "bombs", "keys" }) do
            if c[k] ~= lastCounts[k] and IsaacAccess.Settings.Get("announceCounts") then
                Speech.Channel("count_" .. k, L("count_" .. k, { n = c[k] }), { merge = Speech.BURST_MS, priority = 1 })
            end
        end
    end
    lastCounts = c
    -- Pocket item and trinket picked up or swapped (the game shows no text for these).
    local pocket = pocketText(p)
    if lastPocket ~= nil and pocket ~= lastPocket and pocket ~= "" then
        Speech.Channel("pocket", L("pocket_now", { name = pocket }), { merge = Speech.BURST_MS, priority = 2 })
    end
    lastPocket = pocket
    local trinket = p:GetTrinket(0)
    if lastTrinket ~= nil and trinket ~= lastTrinket and trinket > 0 then
        Speech.Channel("trinket", L("item_trinket", { name = World.TrinketName(trinket & 0x7FFF) or "" }), { merge = Speech.BURST_MS, priority = 2 })
    end
    lastTrinket = trinket
    -- Space pressed and the item was not used (MC_USE_ITEM did not fire): if it lacks charge,
    -- say so; the game does nothing and only the charge bar shows why.
    if spacePressedAt and now() - spacePressedAt > 150 then
        local pressed = spacePressedAt
        spacePressedAt = nil
        local item = p:GetActiveItem(ActiveSlot.SLOT_PRIMARY)
        if item and item > 0 and itemUsedAt < pressed then
            local okMin, need = pcall(p.GetActiveMinUsableCharge, p, ActiveSlot.SLOT_PRIMARY)
            local charge = p:GetActiveCharge(ActiveSlot.SLOT_PRIMARY) + p:GetBatteryCharge(ActiveSlot.SLOT_PRIMARY)
            if okMin and need and need > 0 and charge < need then
                Speech.Channel("charge", L("item_not_charged", { name = World.CollectibleName(item), n = charge, max = need }),
                    { priority = 2 })
            end
        end
    end
    -- Active item fully charged.
    local active = p:GetActiveItem(ActiveSlot.SLOT_PRIMARY)
    if active and active > 0 then
        local cfg = Isaac.GetItemConfig():GetCollectible(active)
        local maxc = cfg and cfg.MaxCharges or 0
        local charge = p:GetActiveCharge(ActiveSlot.SLOT_PRIMARY)
        if maxc > 0 and lastCharge and lastCharge < maxc and charge >= maxc then
            Speech.Channel("charge", L("item_ready", { name = World.CollectibleName(active) }), { priority = 2 })
        end
        lastCharge = charge
    else
        lastCharge = nil
    end
    -- Health up (damage is announced by the damage callback).
    local h = healthTotal(p)
    if lastHealth and h > lastHealth then
        Speech.Channel("health", L("health_gained", { health = healthLines(p)[1] }), { merge = Speech.BURST_MS, priority = 2 })
    end
    lastHealth = h
    -- Enemies falling: "3 enemies left" (low priority; replaced by newer counts).
    -- Only a new low for this room is announced: the count bounces while enemies jump, burrow
    -- or spawn (Monstro's leaps made "4 enemies left" repeat, 2026-12-06).
    local enemyCount = #World.Enemies()
    if lastEnemyCount and enemyCount < lastEnemyCount and enemyCount > 0 and IsaacAccess.Settings.Get("announceEnemiesLeft") then
        Speech.Channel("enemies", L("enemies_left", { n = enemyCount }), { merge = Speech.BURST_MS, priority = 1 })
    end
    if not lastEnemyCount or enemyCount < lastEnemyCount then lastEnemyCount = enemyCount end
    -- Things that appear: rewards, drops, trapdoors (coalesced into one line). The line is
    -- built when it is spoken: directions from where the player is then, and anything already
    -- picked up is left out.
    local fresh = false
    for _, pk in ipairs(World.Pickups()) do
        if not knownPickups[pk.InitSeed] then
            knownPickups[pk.InitSeed] = true
            appearedQueue[#appearedQueue + 1] = { entity = pk }
            fresh = true
        end
    end
    for _, g in ipairs(World.GridThings()) do
        if g.target and not knownGridTargets[g.idx] then
            knownGridTargets[g.idx] = true
            appearedQueue[#appearedQueue + 1] = { name = L(g.key), pos = g.pos }
            fresh = true
        end
    end
    -- Doors that appear (devil/angel door after a boss, boss rush, the Void...).
    for _, d in ipairs(World.Doors()) do
        if not knownDoors[d.slot] then
            knownDoors[d.slot] = true
            appearedQueue[#appearedQueue + 1] = { text = d.text }
            fresh = true
        end
    end
    if pendingRoomAnnounce or not IsaacAccess.Settings.Get("announceAppeared") then
        appearedQueue = {}
    elseif fresh then
        Speech.Channel("appeared", appearedText, { merge = Speech.BURST_MS, priority = 1 })
    end

    -- Boss health: announce crossing 75, 50 and 25 percent.
    for _, b in ipairs(Gameplay.Bosses()) do
        local key = entityKey(b)
        local band = math.floor(b.HitPoints / math.max(1, b.MaxHitPoints) * 4)
        -- band 3 = 75-99 %, 2 = 50-74 %, 1 = 25-49 %, 0 = under 25 %. Entering band 2, 1 or 0
        -- means the boss just fell below 75, 50 or 25 percent.
        if bossMarks[key] and band < bossMarks[key] and band <= 2 then
            Speech.Channel("boss", L("boss_below", { name = World.BossName(b), pct = (band + 1) * 25 }), { merge = Speech.BURST_MS, priority = 2 })
        end
        bossMarks[key] = band
    end

    -- Room cleared.
    local clear = Game():GetRoom():IsClear()
    if wasClear == false and clear then
        Speech.Channel("room", L("room_cleared"), { priority = 2 })
    end
    wasClear = clear
end

-------------------------------------------------------------------- callbacks

function Gameplay.OnGameStarted(continued)
    inRun = true
    lastCounts, lastHealth = nil, nil
    nextPing, scanQueue = {}, {}
    Speech.ClearChannels()
end

function Gameplay.OnGameExit()
    inRun = false
    Speech.ClearChannels()
    Speech.SilenceCues()
    Buffers.ClearFocus()
end

-- The floor name and its curse are announced through the game's own banner (item text,
-- MC_PRE_ITEM_TEXT_DISPLAY), which also covers continued runs; nothing to add here yet.
function Gameplay.OnNewLevel()
    newLevel = true
end

-- MC_POST_NEW_ROOM fires before MC_POST_GAME_STARTED at run start and before
-- MC_POST_NEW_LEVEL on a new floor, so the room is announced one frame later.
local function resetRoomState()
    nextPing, scanQueue, nextCell = {}, {}, {}
    IsaacAccess.Guidance.Stop()
    IsaacAccess.RoomCursor.Reset()
    Speech.ClearChannel("guide")
    wasClear = Game():GetRoom():IsClear()
    lastEnemyCount = nil
    knownPickups, knownGridTargets, bossMarks = {}, {}, {}
    for _, pk in ipairs(World.Pickups()) do knownPickups[pk.InitSeed] = true end
    for _, g in ipairs(World.GridThings()) do if g.target then knownGridTargets[g.idx] = true end end
    knownDoors = {}
    for _, d in ipairs(World.Doors()) do knownDoors[d.slot] = true end
    IsaacAccess.Combat.OnNewRoom()
    Buffers.Get("room"):Set({}, -1)
    defeatedNames = {}
    appearedQueue = {}
end

function Gameplay.OnNewRoom()
    inRun = true
    resetRoomState()
    pendingRoomAnnounce = true
    pendingSince = now()
end

--- Online co-op (rule 25): any player that is not local means the mod stays silent.
local function isOnline()
    for i = 0, Game():GetNumPlayers() - 1 do
        local pl = Isaac.GetPlayer(i)
        local ok, localPlayer = pcall(pl.IsLocalPlayer, pl)
        if ok and localPlayer == false then return true end
    end
    return false
end

function Gameplay.OnBossIntro()
    pendingBossIntro = true
end

function Gameplay.OnRender()
    if not inRun then return end
    if isOnline() then
        if not onlineSpoken then
            onlineSpoken = true
            Speech.SilenceCues()
            Speech.SayEvent(L("online_inert"))
        end
        return
    end
    if pendingBossIntro then
        pendingBossIntro = false
        local names = {}
        for _, e in ipairs(Isaac.GetRoomEntities()) do
            local npc = e:ToNPC()
            if npc and npc:IsBoss() and not npc.Parent then
                local n = World.BossName(npc)
                local dup = false
                for _, m in ipairs(names) do if m == n then dup = true end end
                if not dup then names[#names + 1] = n end
            end
        end
        if #names > 0 then Speech.SayEvent(L("boss_intro", { names = table.concat(names, ", ") })) end
    end
    -- Wait for the room's first update: before it (and during a boss "VS" splash) entities
    -- still sit at their spawn points and directions would be wrong.
    if pendingRoomAnnounce and (Game():GetRoom():GetFrameCount() >= 1 or now() > pendingSince + 3000) then
        pendingRoomAnnounce = false
        if IsaacAccess.Dev then
            local p = World.Player()
            IsaacAccess.Log.Info("room announce at frame " .. Game():GetRoom():GetFrameCount() .. " player " .. tostring(p and p.Position))
        end
        announceRoom(IsaacAccess.Map.OnNewRoom())
        if IsaacAccess.Dev then World.DebugDump() end
    end
    pollEvents()
    updateCues()
    if not Game():IsPaused() and not cuesMuted and IsaacAccess.Settings.Get("guidanceCues") then IsaacAccess.Guidance.Update() end
end

--- A boss died (MC_POST_ENTITY_KILL): "Dingle defeated", once per boss name per room
--- (segmented bosses die piece by piece).
function Gameplay.OnEntityKill(e)
    local npc = e and e:ToNPC()
    if not npc or not npc:IsBoss() or not inRun then return end
    if npc:HasEntityFlags(EntityFlag.FLAG_FRIENDLY) then return end
    local name = World.BossName(npc)
    if defeatedNames[name] then return end
    -- Only when no other living piece of the same boss is left.
    for _, other in ipairs(Gameplay.Bosses()) do
        if other.Index ~= npc.Index and World.BossName(other) == name and not other:IsDead() then return end
    end
    defeatedNames[name] = true
    Speech.Channel("boss_dead", L("boss_defeated", { name = name }), { priority = 2 })
end

--- What hurt the player, for "Killed by ...": the source entity (or what fired it), else the
--- source's type (Mom's foot leaves no entity), else the kind of damage.
local function damageSourceName(flags, source)
    local src = source and source.Entity
    if src then
        local t = src.Type
        if (t == EntityType.ENTITY_PROJECTILE or t == EntityType.ENTITY_LASER or t == EntityType.ENTITY_EFFECT
            or t == EntityType.ENTITY_KNIFE) and src.SpawnerEntity then
            src = src.SpawnerEntity
        end
        if src.Type ~= EntityType.ENTITY_EFFECT and src.Type ~= EntityType.ENTITY_PLAYER then return World.EntityName(src) end
    end
    if source and (source.Type or 0) > 0 and source.Type < 1000 and source.Type ~= EntityType.ENTITY_PLAYER
        and source.Type ~= EntityType.ENTITY_PICKUP and source.Type ~= EntityType.ENTITY_BOMB then
        return World.EntityName({ Type = source.Type, Variant = source.Variant or 0, SubType = 0 })
    end
    flags = flags or 0
    if flags & DamageFlag.DAMAGE_SPIKES ~= 0 then return L("grid_spikes") end
    if flags & DamageFlag.DAMAGE_CURSED_DOOR ~= 0 then return L("cause_cursed_door") end
    if flags & DamageFlag.DAMAGE_EXPLOSION ~= 0 then return L("cause_explosion") end
    if flags & DamageFlag.DAMAGE_FIRE ~= 0 then return L("hazard_fire") end
    if flags & DamageFlag.DAMAGE_PITFALL ~= 0 then return L("cause_pit") end
    return nil
end

function Gameplay.OnPlayerDamage(entity, amount, flags, source)
    local p = entity:ToPlayer()
    if not p then return end
    -- The last hit decides the killer; an unknown source never keeps an older one.
    lastDamageSource = damageSourceName(flags, source)
    -- Only hits that cost health are announced (shields, invincibility frames and debug
    -- invincibility fire this callback too). MC_POST_ENTITY_TAKE_DMG runs after the damage.
    local total = healthTotal(p)
    if lastHealth and total >= lastHealth then return end
    lastHealth = total
    local lines = healthLines(p)
    Speech.Channel("damage", L("damage_taken", { health = table.concat(lines, ", ") }), { priority = 3 })
end

--- What the ending cutscene shows, when it has no narration of its own: from the game's notes
--- in cutscenes.xml, chosen by the floor and the final boss (the API does not say which plays).
endingText = function()
    local game = Game()
    local level = game:GetLevel()
    local stage, stype = level:GetStage(), level:GetStageType()
    local ok, boss = pcall(function() return game:GetRoom():GetBossID() end)
    boss = ok and boss or 0
    local key
    if game:IsGreedMode() then key = "ending_greed"
    elseif boss == BossType.MEGA_SATAN then key = "ending_megasatan"
    elseif boss == BossType.HUSH then key = "ending_hush"
    elseif stage <= LevelStage.STAGE3_2 then key = "ending_mom"
    elseif stage <= LevelStage.STAGE4_2 then key = "ending_womb"
    elseif stage == LevelStage.STAGE5 then key = stype == StageType.STAGETYPE_WOTL and "ending_cathedral" or "ending_sheol"
    elseif stage == LevelStage.STAGE6 then key = stype == StageType.STAGETYPE_WOTL and "ending_chest" or "ending_darkroom"
    else key = "ending_other" end
    Gameplay.LastEnding = key   -- the epilogue (Mom) gets scene descriptions (scenes.lua)
    return L(key)
end

--- Death screen ("Dear Diary"): MC_POST_GAME_END with isGameOver.
function Gameplay.OnGameEnd(isGameOver)
    Speech.ClearChannels()
    Speech.SilenceCues()
    inRun = false
    if not isGameOver then
        Speech.SayEvent(L("run_won", { ending = endingText() }))
        Gameplay.WonAt = now()
        return
    end
    local level = Game():GetLevel()
    local seed = Game():GetSeeds():GetStartSeedString()
    Speech.SayEvent(L("death_screen", { killer = lastDamageSource or L("death_unknown"), floor = level:GetName(), seed = seed }))
end

--- Unlock notices ("You unlocked ..."): the achievement's own text from achievements.xml.
function Gameplay.OnAchievement(id)
    local ok, node = pcall(XMLData.GetEntryById, XMLNode.ACHIEVEMENT, id)
    local text = ok and type(node) == "table" and node.text or nil
    Speech.Channel("unlock" .. tostring(id), text and L("unlock_notice", { text = text }) or L("unlock_notice_unknown"),
        { priority = 2 })
end

function Gameplay.OnItemText(title, subtitle, sticky, isCurse)
    if sticky then return end
    local t = Text.Clean(title)
    if bannerSkip and now() < bannerSkip.untilTime and t == bannerSkip.title then
        bannerSkip = nil
        t = ""   -- the floor name was said with the first room
    end
    local text = Text.Join({ t, Text.Clean(subtitle) }, ". ")
    if text ~= "" then Speech.Channel("itemtext", text, { priority = 2 }) end
end

-------------------------------------------------------------------- keys

local K = Keyboard

function Gameplay.HandleKey(key, mods)
    if not inRun or mods.ctrl then return false end
    local p = World.Player()
    if not p then return false end
    if key == K.KEY_H then
        local lines = healthLines(p)
        Speech.Say(table.concat(lines, ", "))
        return true
    elseif key == K.KEY_C then
        local c = counts(p)
        Speech.Say(Text.Join({ L("count_coins", { n = c.coins }), L("count_bombs", { n = c.bombs }), L("count_keys", { n = c.keys }) }))
        return true
    elseif key == K.KEY_I then
        local lines = itemLines(p)
        Speech.Say(lines[1] .. (lines[2] and (". " .. lines[2]) or ""))
        Buffers.Focus("focus", lines)
        return true
    elseif key == K.KEY_L then
        -- Where you are: the floor, then the room described in full (doors included).
        local level = Game():GetLevel()
        local parts = describeRoom(true)
        parts[1] = L("location_line", { floor = level:GetName(), room = parts[1] })
        local walls = IsaacAccess.Map.SecretWalls()
        if #walls > 0 then
            local sides = {}
            for _, w in ipairs(walls) do sides[#sides + 1] = w.side end
            parts[#parts + 1] = L("secret_hint", { sides = table.concat(sides, ", ") })
        end
        Speech.Say(Text.Join(parts, ". "))
        local lines = {}
        for _, x in ipairs(parts) do lines[#lines + 1] = x end
        local controls = floorControlsLine()
        if controls then lines[#lines + 1] = controls end
        for _, t in ipairs(roomThings()) do lines[#lines + 1] = t.text end
        Buffers.Focus("room", lines)
        return true
    elseif key == K.KEY_Z then
        Gameplay.Scan()
        return true
    elseif key == K.KEY_G then
        IsaacAccess.Guidance.Cycle(mods.shift and -1 or 1)
        return true
    elseif key == K.KEY_B then
        local bosses = Gameplay.Bosses()
        if #bosses == 0 then
            Speech.Say(L("boss_none"))
        else
            local parts = {}
            for _, b in ipairs(bosses) do
                parts[#parts + 1] = L("boss_health", { name = World.EntityName(b),
                    pct = math.floor(b.HitPoints / math.max(1, b.MaxHitPoints) * 100 + 0.5) })
            end
            Speech.Say(table.concat(parts, ". "))
        end
        return true
    elseif key == K.KEY_V then
        Speech.Say(table.concat(Gameplay.StatLines(p), ", "))
        return true
    elseif key == K.KEY_J then
        IsaacAccess.Map.Cycle(mods.shift and -1 or 1)
        return true
    elseif key == K.KEY_T then
        Speech.Say(IsaacAccess.Guidance.Describe())
        return true
    elseif key == K.KEY_F12 and IsaacAccess.Dev then
        -- Dev helper (never in releases): toggle invincibility through the debug console.
        Isaac.ExecuteCommand("debug 3")
        Speech.Say("debug 3 toggled")
        return true
    elseif key == K.KEY_F9 and IsaacAccess.Dev then
        -- Dev helper (never in releases): spawn Monstro to test boss readouts.
        Isaac.ExecuteCommand("spawn 20.0")
        return true
    elseif key == K.KEY_F10 and IsaacAccess.Dev then
        -- Dev helper (never in releases): a random item pedestal near the player.
        Isaac.ExecuteCommand("spawn 5.100")
        return true
    elseif key == K.KEY_F11 and IsaacAccess.Dev then
        -- Dev helper (never in releases): die now, to reach the death screen quickly.
        p:Die()
        return true
    elseif key == K.KEY_SPACE then
        -- Observed only (the game uses the item itself); checked a moment later in pollEvents.
        if not mods.shift and not mods.alt and not Game():IsPaused() then spacePressedAt = now() end
        return false
    elseif key == K.KEY_F3 then
        cuesMuted = not cuesMuted
        if cuesMuted then Speech.SilenceCues() end
        Speech.Say(L(cuesMuted and "cues_muted" or "cues_unmuted"))
        return true
    end
    return false
end

function Gameplay.Init()
    Loc, Speech, Buffers, Text = IsaacAccess.Loc, IsaacAccess.Speech, IsaacAccess.Buffers, IsaacAccess.Text
    World, Spatial = IsaacAccess.World, IsaacAccess.Spatial
    for _, k in ipairs({ K.KEY_H, K.KEY_C, K.KEY_I, K.KEY_L, K.KEY_Z, K.KEY_G, K.KEY_J, K.KEY_T, K.KEY_B, K.KEY_V, K.KEY_SPACE, K.KEY_F3, K.KEY_F9, K.KEY_F10, K.KEY_F11, K.KEY_F12 }) do
        IsaacAccess.Input.Watch(k)
    end
    IsaacAccess.Input.AddLayer("gameplay", 50, Gameplay.HandleKey)
    -- Loaded in the middle of a run (luamod reload): no start callback will come.
    inRun = Isaac.IsInGame()
    if inRun then
        local ok, err = pcall(resetRoomState)
        if not ok then IsaacAccess.Log.Warn("room state on reload: " .. tostring(err)) end
    end
end

--- MC_USE_ITEM: an active item was used.
function Gameplay.OnUseItem()
    itemUsedAt = now()
end

function Gameplay.InRun()
    return inRun
end

return Gameplay
