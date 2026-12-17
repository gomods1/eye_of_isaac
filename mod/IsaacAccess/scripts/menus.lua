--[[
    Main menu screens (MenuManager, REPENTOGON). Isaac's menus are keyboard navigable
    (tier A): the arrows move the game's own selection, so the mod reads the selection every
    frame and speaks changes (START_HERE 10.1).

    Menu text is drawn from sprites, not strings, so labels for index-based menus come from
    LABELS below: each entry verified with a screenshot (SCREENS.md). Entries not yet verified
    say "Item N" rather than guess (rule 13).
]]

local Menus = {}

local Loc, Speech, GS = nil, nil, nil
local lastMenu = nil
local lastKey = nil
local lastExtra = nil
local lastChange = nil   -- options row and value last spoken (value-only announcements)
local MENU_WATCH = true   -- dev: log every selection change for the sighted pass

local MT = MainMenuType

local function L(key, args) return Loc.Get(key, args) end

-- Screen-name string keys per menu id.
local SCREEN_KEYS = {
    [MT.TITLE] = "menu_title", [MT.SAVES] = "menu_saves", [MT.GAME] = "menu_game",
    [MT.DAILYRUN] = "menu_dailyrun", [MT.CHARACTER] = "menu_character",
    [MT.SPECIALSEEDS] = "menu_specialseeds", [MT.CHALLENGE] = "menu_challenge",
    [MT.COLLECTION] = "menu_collection", [MT.STATS] = "menu_stats", [MT.OPTIONS] = "menu_options",
    [MT.CONTROLS] = "menu_controls", [MT.KEYCONFIG] = "menu_keyconfig", [MT.ENDINGS] = "menu_endings",
    [MT.BESTIARY] = "menu_bestiary", [MT.MODCHALLENGES] = "menu_modchallenges", [MT.MODS] = "menu_mods",
    [MT.ONLINELOBBY] = "menu_online", [MT.FRIENDLOBBIES] = "menu_online", [MT.MULTIPLAYER] = "menu_online",
    [MT.OPTIONSONLINE] = "menu_online", [MT.CREATELOBBY] = "menu_online", [MT.ONLINEAWARDS] = "menu_online",
}

-- Verified labels for index-based menus: LABELS[menuId][selectedElement] = string key.
-- Each verified with a screenshot in the sighted pass (SCREENS.md, 2026-12-06).
local LABELS = {
    [MT.GAME] = { [0] = "game_new_run", [1] = "game_continue", [2] = "game_online", [3] = "game_challenges",
                  [4] = "game_stats", [5] = "game_options" },
}

-- Unlock requirement shown under a locked character on the character wheel (drawn as a
-- sprite, so transcribed from screenshots). PlayerType -> string key. Characters the game
-- shows as plain "Locked" have no entry.
local UNLOCK_KEYS = {
    [1] = "unlock_magdalene", [2] = "unlock_cain", [5] = "unlock_eve", [6] = "unlock_samson",
    [7] = "unlock_azazel", [8] = "unlock_lazarus", [13] = "unlock_lilith", [15] = "unlock_apollyon",
    [18] = "unlock_bethany", [19] = "unlock_jacob",
}

local function call(name, fn, ...)
    local ok, v = IsaacAccess.Safe.Call(name, fn, ...)
    if ok then return v end
    return nil
end

local function indexLabel(menuId, sel)
    local t = LABELS[menuId]
    local key = t and t[sel]
    if key then return L(key) end
    return L("item_n", { n = (sel or 0) + 1 })
end

-- Per-menu readers: return a selection key (for change detection) and the text to speak.
local readers = {}

readers[MT.SAVES] = function()
    local sel = call("SaveMenu.GetSelectedElement", SaveMenu.GetSelectedElement)
    local deleting = call("SaveMenu.IsDeleteActive", SaveMenu.IsDeleteActive)
    if sel == nil then return nil end
    local key = tostring(sel) .. (deleting and "d" or "")
    if sel == 3 then
        return key, L("save_delete_button")
    end
    if deleting then
        return key, L("save_slot_delete_active", { n = sel + 1 })
    end
    return key, L("save_slot", { n = sel + 1 })
end

-- Continue is greyed out when there is no saved run. Verified 2026-12-06: the Continue widget
-- sprite then plays "Dissapear" (sic) and stays hidden; with a saved run it shows "Character".
local function hasSavedRun()
    local ok, spr = pcall(MainMenu.GetContinueWidgetSprite)
    if not ok or not spr then return true end
    local anim = spr:GetAnimation()
    return anim ~= "Dissapear" and anim ~= "Disappear"
end

-- The mod's own entries, placed right after Options (Down from Options): its settings (rule 18:
-- settings live in the game's menus) and its tutorial. The game's selection stays on Options
-- while one is focused; the menu mask blocks the game's Down, Up, confirm and back so only the
-- mod acts.
local VIRTUAL = { "settings", "tutorial" }
local VIRTUAL_LABELS = { settings = "game_mod_settings", tutorial = "game_mod_tutorial" }
local virtualIndex = 0    -- 0: the game's own entry is focused
local OPTIONS_INDEX = 5
-- The main menu selection as of the previous frame. The game moves its selection before the
-- mod's render callback polls the keys, so Down pressed on Stats arrives with Options already
-- selected; only a Down pressed while Options was ALREADY selected goes on to the mod's entries
-- (pressing Down repeatedly skipped Options, 2026-12-13).
local selBefore = nil
local lastMovie = nil     -- Movies menu entry last focused (which cutscene a confirm starts)

readers[MT.GAME] = function()
    local sel = call("MainMenu.GetSelectedElement", MainMenu.GetSelectedElement)
    if sel == nil then return nil end
    if virtualIndex > 0 then
        local id = VIRTUAL[virtualIndex]
        return id, L(VIRTUAL_LABELS[id])
    end
    if sel == 1 and not hasSavedRun() then
        return "1u", L("game_continue_unavailable")
    end
    return tostring(sel), indexLabel(MT.GAME, sel)
end

local function itemName(id)
    local cfg = Isaac.GetItemConfig():GetCollectible(id)
    return cfg and GS.Get("Items", cfg.Name) or nil
end

local function playerName(ptype)
    local cfg = EntityConfig.GetPlayer(ptype)
    return cfg and GS.Get("Players", cfg:GetName()) or nil
end

local DIFFICULTY_KEYS = { [0] = "difficulty_normal", [1] = "difficulty_hard", [2] = "difficulty_greed", [3] = "difficulty_greedier" }

-- Completion marks in the order of the character page; `key` for names the game has no
-- readable string for (Blue Baby's is "???").
local MARKS = {
    { field = "MomsHeart", type = 78, variant = 0 }, { field = "Isaac", type = 102, variant = 0 },
    { field = "Satan", type = 84, variant = 0 }, { field = "BlueBaby", key = "mark_bluebaby" },
    { field = "Lamb", type = 273, variant = 0 }, { field = "BossRush", key = "room_type_17" },
    { field = "Hush", type = 407, variant = 0 }, { field = "MegaSatan", type = 274, variant = 0 },
    { field = "Delirium", type = 412, variant = 0 }, { field = "Mother", type = 912, variant = 0 },
    { field = "Beast", type = 951, variant = 0 }, { field = "UltraGreed", type = 406, variant = 0, greed = true },
}

readers[MT.CHARACTER] = function()
    local ptype = call("CharacterMenu.GetSelectedCharacterPlayerType", CharacterMenu.GetSelectedCharacterPlayerType)
    local id = call("CharacterMenu.GetSelectedCharacterID", CharacterMenu.GetSelectedCharacterID)
    local unlocked = call("CharacterMenu.GetIsCharacterUnlocked", CharacterMenu.GetIsCharacterUnlocked)
    local status = call("CharacterMenu.GetActiveStatus", CharacterMenu.GetActiveStatus)
    local diff = call("CharacterMenu.GetDifficulty", CharacterMenu.GetDifficulty)
    if id == nil then return nil end
    local name
    if ptype ~= nil and ptype >= 0 then
        local cfg = call("EntityConfig.GetPlayer", EntityConfig.GetPlayer, ptype)
        local raw = cfg and call("PlayerConfig.GetName", cfg.GetName, cfg)
        name = GS.Get("Players", raw)
    end
    name = name or L("character_random")
    local text
    if unlocked == false then
        local req = UNLOCK_KEYS[ptype]
        text = req and L("character_locked_req", { name = name, requirement = L(req) })
            or L("character_locked", { name = name })
    else
        text = L("character_entry", { name = name })
    end
    -- Status (seed page etc.) is not part of the key: confirming changes it and would re-read the name.
    -- Details of an unlocked character (Ctrl+Up): starting health, items and pickups from
    -- players.xml (what the character page's hearts and stat icons summarise).
    local details = nil
    if unlocked ~= false and ptype ~= nil and ptype >= 0 then
        details = function()
            local node = call("XMLData.GetEntryById", XMLData.GetEntryById, XMLNode.PLAYER, ptype)
            if type(node) ~= "table" then return {} end
            local lines = {}
            local function halves(v) local n = tonumber(v or "") or 0; return n end
            -- "3" rather than Lua 5.4's "3.0"; half hearts stay "1.5".
            local function num(x) return math.tointeger(x) or x end
            local red, soul, black = halves(node.hp), halves(node.armor), halves(node.black)
            if red > 0 then lines[#lines + 1] = L("char_red", { n = num(red / 2) }) end
            if soul > 0 then lines[#lines + 1] = L("char_soul", { n = num(soul / 2) }) end
            if black > 0 then lines[#lines + 1] = L("char_black", { n = num(black / 2) }) end
            if red + soul + black == 0 then lines[#lines + 1] = L("char_no_hearts") end
            local names = {}
            for item in tostring(node.items or ""):gmatch("%d+") do
                local n = call("itemName", itemName, tonumber(item))
                if n then names[#names + 1] = n end
            end
            if #names > 0 then lines[#lines + 1] = L("challenge_items", { items = table.concat(names, ", ") }) end
            local pick = {}
            for _, k in ipairs({ "coins", "bombs", "keys" }) do
                local v = tonumber(node[k] or "")
                if v and v > 0 then pick[#pick + 1] = L("count_" .. k, { n = v }) end
            end
            if #pick > 0 then lines[#lines + 1] = L("char_pickups", { list = table.concat(pick, ", ") }) end
            -- Completion marks (the small icons around the portrait) and the streak counter.
            local marks = call("Isaac.GetCompletionMarks", Isaac.GetCompletionMarks, ptype)
            if type(marks) == "table" then
                local done = {}
                for _, m in ipairs(MARKS) do
                    local v = tonumber(marks[m.field] or 0) or 0
                    if v > 0 then
                        local boss = m.key and L(m.key) or IsaacAccess.World.EntityName({ Type = m.type, Variant = m.variant, SubType = 0 })
                        local diffKey = m.greed and (v >= 2 and "difficulty_greedier" or "difficulty_greed")
                            or (v >= 2 and "difficulty_hard" or "difficulty_normal")
                        done[#done + 1] = L("char_mark", { boss = boss, difficulty = L(diffKey) })
                    end
                end
                lines[#lines + 1] = #done > 0 and L("char_marks", { list = table.concat(done, "; ") }) or L("char_marks_none")
            end
            local pgd = Isaac.GetPersistentGameData()
            local win = call("streak", pgd.GetEventCounter, pgd, EventCounter.STREAK_COUNTER) or 0
            local loss = call("streak", pgd.GetEventCounter, pgd, EventCounter.NEGATIVE_STREAK_COUNTER) or 0
            if win > 0 then lines[#lines + 1] = L("char_streak_win", { n = win })
            elseif loss > 0 then lines[#lines + 1] = L("char_streak_loss", { n = loss }) end
            return lines
        end
    end
    local key = table.concat({ tostring(id), tostring(ptype), tostring(unlocked) }, ":")
    -- Difficulty is the "extra": spoken alone when only it changes (Up/Down on this screen).
    local extra = DIFFICULTY_KEYS[diff] and L("difficulty", { name = L(DIFFICULTY_KEYS[diff]) }) or nil
    return key, text, extra, details
end

-- A challenge is locked while any achievement in its "achievements" list is not unlocked
-- (challenges.xml); the game then shows "Locked" instead of its name.
local function challengeLocked(node)
    local list = node and node.achievements
    if not list or list == "" then return false end
    local pgd = Isaac.GetPersistentGameData()
    for a in tostring(list):gmatch("%d+") do
        if not pgd:Unlocked(tonumber(a)) then return true end
    end
    return false
end

readers[MT.CHALLENGE] = function()
    local id = call("ChallengeMenu.GetSelectedChallengeID", ChallengeMenu.GetSelectedChallengeID)
    if id == nil then return nil end
    local node = call("XMLData.GetEntryById", XMLData.GetEntryById, XMLNode.CHALLENGE, id)
    if type(node) ~= "table" then node = nil end
    local locked = call("challengeLocked", challengeLocked, node)
    if locked then
        return tostring(id), L("challenge_locked", { id = id })
    end
    local done = call("Isaac.IsChallengeDone", Isaac.IsChallengeDone, id)
    local args = { id = id, name = node and node.name or L("item_n", { n = id }) }
    local details = {}
    if node then
        local pt = tonumber(node.playertype or "")
        local pn = pt and call("playerName", playerName, pt)
        if pn then details[#details + 1] = L("challenge_character", { name = pn }) end
        local names = {}
        for item in tostring(node.startingitems or ""):gmatch("%d+") do
            local n = call("itemName", itemName, tonumber(item))
            if n then names[#names + 1] = n end
        end
        if #names > 0 then details[#details + 1] = L("challenge_items", { items = table.concat(names, ", ") }) end
        if node.canshoot == "false" then details[#details + 1] = L("challenge_cannot_shoot") end
    end
    return tostring(id), done and L("challenge_done", args) or L("challenge_entry", args), nil, details
end

local function genericReader(menuClassName)
    return function()
        local cls = _G[menuClassName]
        if not cls or not cls.GetSelectedElement then return nil end
        local sel = call(menuClassName .. ".GetSelectedElement", cls.GetSelectedElement)
        if sel == nil then return nil end
        return tostring(sel), indexLabel(MenuManager.GetActiveMenu(), sel)
    end
end

-- Options rows in screen order (verified by screenshots 2026-12-06). kind: "bar" = 10-step bar
-- (value 0..1), "int10" = 10-step bar stored as 0..10, "bool", "enum" (names keyed by value),
-- "gamma" (shown as value * 100), "submenu".
local OPTION_ROWS = {
    [0] = { label = "opt_controls", kind = "submenu" },
    [1] = { label = "opt_sfx", kind = "bar", field = "SFXVolume" },
    [2] = { label = "opt_music", kind = "bar", field = "MusicVolume" },
    [3] = { label = "opt_map_opacity", kind = "bar", field = "MapOpacity" },
    [4] = { label = "opt_fullscreen", kind = "bool", field = "Fullscreen" },
    [5] = { label = "opt_filter", kind = "bool", field = "Filter" },
    [6] = { label = "opt_gamma", kind = "gamma", field = "Gamma" },
    [7] = { label = "opt_rumble", kind = "bool", field = "RumbleEnabled" },
    -- Value names below marked TODO are hypotheses until cycled in game (rule 13).
    [8] = { label = "opt_popups", kind = "enum", field = "DisplayPopups", names = { [0] = "val_off", [1] = "val_big", [2] = "val_small" } }, -- TODO verify 0/2
    [9] = { label = "opt_active_cam", kind = "enum", field = "CameraStyle", names = { [1] = "on", [2] = "off" } },
    [10] = { label = "opt_extra_hud", kind = "enum", field = "ExtraHUDStyle", names = { [0] = "off", [1] = "on", [2] = "val_mini" } },
    [11] = { label = "opt_hud_offset", kind = "bar", field = "HUDOffset" },
    [12] = { label = "opt_found_hud", kind = "bool", field = "FoundHUD" },
    [13] = { label = "opt_charge_bars", kind = "bool", field = "ChargeBars" },
    -- Value labels read from the menu's own sprite sheet (optionsmenu.anm2 frames, 2026-12-12).
    [14] = { label = "opt_bullet_visibility", kind = "enum", field = "BulletVisibility",
             names = { [false] = "val_normal", [true] = "val_high", [0] = "val_normal", [1] = "val_high" } },
    [15] = { label = "opt_jacob_esau", kind = "enum", field = "JacobEsauControls", names = { [0] = "val_classic", [1] = "val_better" } },
    [16] = { label = "opt_mp_hud", kind = "enum", field = "OnlineHUD",
             names = { [0] = "val_normal", [1] = "val_mini", [2] = "val_hearts_only", [3] = "val_off" } },
    [17] = { label = "opt_streamer", kind = "bool", field = "StreamerMode" },
    [18] = { label = "opt_chat", kind = "bool", field = "OnlineChatEnabled" },
    [19] = { label = "opt_player_sound", kind = "int10", field = "OnlinePlayerVolume" },
    [20] = { label = "opt_player_opacity", kind = "int10", field = "OnlinePlayerOpacity" },
    [21] = { label = "opt_player_colors", kind = "enum", field = "OnlineColorSet", names = {} },
    [22] = { label = "opt_input_delay", kind = "int10", field = "OnlineInputDelay" },
}

local function optionValue(row)
    if not row.field then return nil end
    local ok, v = pcall(function() return Options[row.field] end)
    if not ok or v == nil then return nil end
    if row.kind == "bar" then
        return L("bar_value", { n = math.floor(v * 10 + 0.5) })
    elseif row.kind == "int10" then
        return L("bar_value", { n = v })
    elseif row.kind == "bool" then
        return L((v == true or v == 1) and "on" or "off")
    elseif row.kind == "gamma" then
        return tostring(math.floor(v * 100 + 0.5))
    elseif row.kind == "enum" then
        local k = row.names and row.names[v]
        return k and L(k) or tostring(v)
    end
end

-- The pause menu's copy of the list (verified by screenshots 2026-12-13): row 0 is "Change
-- controller" (a "press any button on the controller" prompt; a key picks the keyboard), rows
-- 1..15 are the main menu's, and the online rows (16..22) are absent.
local PAUSE_ROW0 = { label = "opt_change_controller", kind = "button" }

--- The Options field a row changes (nil for a submenu or button).
function Menus.OptionField(sel, inPause)
    if inPause and sel == 0 then return nil end
    local row = OPTION_ROWS[sel]
    return row and row.field
end

--- The focused row of an options list. REPENTOGON's OptionsMenu reads the main menu's list or,
--- in a run, the pause menu's. Returns the row index, its value text (nil for a submenu or
--- button) and the full line.
function Menus.ReadOptionRow(inPause)
    local sel = call("OptionsMenu.GetSelectedElement", OptionsMenu.GetSelectedElement)
    if sel == nil then return nil end
    local row = OPTION_ROWS[sel]
    if inPause and sel == 0 then row = PAUSE_ROW0 end
    if not row then return sel, nil, L("item_n", { n = sel + 1 }) end
    local value = optionValue(row)
    local text
    if row.kind == "submenu" then
        text = L("option_submenu", { label = L(row.label) })
    elseif row.kind == "button" then
        text = L("option_button", { label = L(row.label) })
    elseif row.kind == "bar" or row.kind == "int10" or row.kind == "gamma" then
        text = L("option_slider", { label = L(row.label), value = value or "" })
    else
        text = L("option_choice", { label = L(row.label), value = value or "" })
    end
    return sel, value, text
end

readers[MT.OPTIONS] = function()
    local sel, value, text = Menus.ReadOptionRow(false)
    if sel == nil then return nil end
    -- The value is part of the key so Left/Right changes are spoken (the value alone).
    return tostring(sel) .. "=" .. tostring(value), text, nil, nil, { row = sel, value = value }
end
-- Stats screen (verified by screenshots 2026-12-06): a list on the right (0 Items, 1 Endings,
-- 2 Secrets, 3 Bestiary, 4 Online) and a panel on the left with 6 pages switched by Left/Right.
-- StatsMenu does not expose the page, so the mod counts Left/Right itself.
local STATS_LIST = { [0] = "stats_items", "stats_endings", "stats_secrets", "stats_bestiary", "stats_online" }
local EC = EventCounter
local STATS_PAGES = {
    [0] = { title = "stats_page_game", rows = { { "stat_deaths", EC.DEATHS }, { "stat_items_found", "items" },
        { "stat_mom_kills", EC.MOM_KILLS }, { "stat_secrets", "secrets" }, { "stat_best_streak", EC.BEST_STREAK },
        { "stat_best_online_streak", EC.ONLINE_BEST_STREAK }, { "stat_eden_tokens", EC.EDEN_TOKENS },
        { "stat_dailys_played", EC.DAILYS_PLAYED }, { "stat_dailys_won", EC.DAILYS_WON } } },
    [1] = { title = "stats_page_bosses", rows = { { "stat_isaac_kills", EC.ISAAC_KILLS }, { "stat_satan_kills", EC.SATAN_KILLS },
        { "stat_bluebaby_kills", EC.BLUE_BABY_KILLS }, { "stat_lamb_kills", EC.LAMB_KILLS }, { "stat_hush_kills", EC.HUSH_KILLS },
        { "stat_delirium_kills", EC.DELIRIUM_KILLS }, { "stat_megasatan_kills", EC.MEGA_SATAN_KILLS },
        { "stat_mother_kills", EC.MOTHER_KILLS }, { "stat_beast_kills", EC.BEAST_KILLS },
        { "stat_babyplum_kills", EC.BABY_PLUM_KILLS }, { "stat_bossrushes", EC.BOSSRUSHS_CLEARED } } },
    [2] = { title = "stats_page_shopping", rows = { { "stat_shopkeepers", EC.SHOPKEEPER_KILLED },
        { "stat_items_bought", EC.SHOP_ITEMS_BOUGHT }, { "stat_angel_deals", EC.ANGEL_DEALS_TAKEN },
        { "stat_devil_deals", EC.DEVIL_DEALS_TAKEN }, { "stat_donation_coins", EC.DONATION_MACHINE_COUNTER },
        { "stat_greed_donation_coins", EC.GREED_DONATION_MACHINE_COUNTER } } },
    [3] = { title = "stats_page_gambling", rows = { { "stat_arcades", EC.ARCADES_ENTERED },
        { "stat_shellgames", EC.SHELLGAMES_PLAYED }, { "stat_blood_donations", EC.BLOOD_DONATION_MACHINE_USED },
        { "stat_slots_broken", EC.SLOT_MACHINES_BROKEN }, { "stat_golden_chests", EC.CHESTS_OPENED_WITH_KEY },
        { "stat_secret_walls", EC.SECRET_ROOMS_WALLS_OPENED } } },
    [4] = { title = "stats_page_chaos", rows = { { "stat_rocks", EC.ROCKS_DESTROYED },
        { "stat_tinted_rocks", EC.TINTED_ROCKS_DESTROYED }, { "stat_special_rocks", EC.SUPER_SPECIAL_ROCKS_DESTROYED },
        { "stat_poop", EC.POOP_DESTROYED }, { "stat_rainbow_poop", EC.RAINBOW_POOP_DESTROYED },
        { "stat_pills", EC.PILLS_EATEN }, { "stat_cards", EC.CARDS_USED }, { "stat_batteries", EC.BATTERIES_COLLECTED },
        { "stat_battery_bums", EC.BATTERY_BUMS_KILLED } } },
    [5] = { title = "stats_page_misc", rows = { { "stat_beds", EC.BEDS_USED },
        { "stat_battery_bum_payouts", EC.BATTERY_BUM_COLLECTIBLE_PAYOUTS } } },
}
local statsPage = 0

local function statValue(source)
    local pgd = Isaac.GetPersistentGameData()
    if source == "items" then
        local cfg = Isaac.GetItemConfig()
        local total, found = 0, 0
        for id = 1, cfg:GetCollectibles().Size - 1 do
            local c = cfg:GetCollectible(id)
            if c and not c.Hidden then
                total = total + 1
                if pgd:IsItemInCollection(id) then found = found + 1 end
            end
        end
        return L("position", { index = found, count = total })
    elseif source == "secrets" then
        local total, found = 0, 0
        for id = 1, 640 do
            total = total + 1
            if pgd:Unlocked(id) then found = found + 1 end
        end
        return L("position", { index = found, count = total })
    end
    return tostring(pgd:GetEventCounter(source))
end

local function statsPageLines()
    local page = STATS_PAGES[statsPage]
    local lines = { L("stats_page_title", { name = L(page.title), n = statsPage + 1, count = 6 }) }
    for _, row in ipairs(page.rows) do
        local ok, v = pcall(statValue, row[2])
        lines[#lines + 1] = L("stat_row", { label = L(row[1]), value = ok and v or "?" })
    end
    return lines
end

-- Menu id 0 is reserved by REPENTOGON for its change log (Tab on the title screen).
readers[0] = function() return IsaacAccess.Changelog.Read() end

readers[MT.STATS] = function()
    local sel = call("StatsMenu.GetSelectedElement", StatsMenu.GetSelectedElement)
    if sel == nil then return nil end
    local label = STATS_LIST[sel] and L(STATS_LIST[sel]) or L("item_n", { n = sel + 1 })
    -- The panel page is the screen's own content: its figures are the details (Ctrl+Up).
    return tostring(sel), label, nil, statsPageLines   -- lazy: built only when focus changes
end
readers[MT.SPECIALSEEDS] = genericReader("SpecialSeedsMenu")
readers[MT.DAILYRUN] = genericReader("DailyChallengeMenu")
-- Key config rows (verified by screenshots 2026-12-06): labels are the game's INPUT_* strings.
local KEYCONFIG_ROWS = { [0] = "INPUT_WALK_UP", "INPUT_WALK_DOWN", "INPUT_WALK_LEFT", "INPUT_WALK_RIGHT",
    "INPUT_SHOOT_UP", "INPUT_SHOOT_DOWN", "INPUT_SHOOT_LEFT", "INPUT_SHOOT_RIGHT", "INPUT_BOMB", "INPUT_ITEM",
    "INPUT_PILL_CARD", "INPUT_DROP", "INPUT_MAP", "INPUT_EMOTE", "INPUT_FULLSCREEN", "INPUT_RESTART",
    "INPUT_MUTE", "INPUT_PAUSE" }

readers[MT.KEYCONFIG] = function()
    local sel = call("KeyConfigMenu.GetSelectedElement", KeyConfigMenu.GetSelectedElement)
    if sel == nil then return nil end
    local col = call("KeyConfigMenu.GetSelectedColumn", KeyConfigMenu.GetSelectedColumn)
    local editing = call("KeyConfigMenu.IsEditActive", KeyConfigMenu.IsEditActive)
    local label
    if KEYCONFIG_ROWS[sel] then
        label = (GS.Get("Default", KEYCONFIG_ROWS[sel]) or ""):gsub("%s*:%s*$", ""):gsub("%s*\239\188\154%s*$", "")
    else
        label = L("keyconfig_reset")
    end
    local text = label
    if editing then text = L("keyconfig_editing", { label = label }) end
    -- The column is the "extra": spoken alone when only it changes (Left/Right).
    -- Verified 2026-12-06: column 0 = right (default keys), 1 = left (custom slots, "None").
    local extra = col ~= nil and L(col == 0 and "keyconfig_col_default" or "keyconfig_col_custom") or nil
    return tostring(sel) .. ":" .. tostring(editing), text, extra
end

readers[MT.CONTROLS] = function()
    local sel = call("ControllerSelectMenu.GetSelectedElement", ControllerSelectMenu.GetSelectedElement)
    if sel == nil then return nil end
    local name = call("Input.GetDeviceNameByIdx", Input.GetDeviceNameByIdx, sel)
    return tostring(sel), (name and name ~= "") and name or L("item_n", { n = sel + 1 })
end
-- Endings ("Movies!"): 0 Epilogue, 1-21 End 1-21, 22 Final, 23 Credits (screenshot 2026-12-06).
-- Unwatched endings are greyed; their state is not exposed yet (known gap).
readers[MT.ENDINGS] = function()
    local sel = call("CutscenesMenu.GetSelectedElement", CutscenesMenu.GetSelectedElement)
    if sel == nil then return nil end
    lastMovie = sel
    local text
    if sel == 0 then text = L("ending_epilogue")
    elseif sel <= 21 then text = L("ending_n", { n = sel })
    elseif sel == 22 then text = L("ending_final")
    elseif sel == 23 then text = L("ending_credits")
    else text = L("item_n", { n = sel + 1 }) end
    return tostring(sel), text
end
-- Mods list. The selection is 1-based (one mod installed: "1. IsaacAccess" at sel 1, screenshot
-- 2026-12-06).
local modFieldsLogged = false
readers[MT.MODS] = function()
    local sel = call("ModsMenu.GetSelectedElement", ModsMenu.GetSelectedElement)
    if sel == nil then return nil end
    -- XMLData MOD entries answer GetEntryById(MOD, n) with n 1-based (GetEntryByOrder returns
    -- nil; probed 2026-12-06 with one mod). Order with several mods: to verify.
    local entry = call("XMLData.GetEntryById", XMLData.GetEntryById, XMLNode.MOD, sel)
    if IsaacAccess.Dev and type(entry) == "table" and not modFieldsLogged then
        modFieldsLogged = true
        local f = {}
        for k, v in pairs(entry) do f[#f + 1] = tostring(k) .. "=" .. tostring(v) end
        IsaacAccess.Log.Info("MODS entry fields: " .. table.concat(f, " "))
    end
    local name = type(entry) == "table" and (entry.name or entry.directory) or nil
    if not name then return tostring(sel), L("item_n", { n = sel }) end
    local enabled = type(entry) == "table" and entry.enabled
    local text = name
    if enabled == "false" or enabled == false then text = L("mod_disabled", { name = name }) end
    return tostring(sel), text
end
-- Collection ("Stuff I found"): a grid of 20 x 6 per page. Verified 2026-12-06 (Teleport 2.0, id 419,
-- at index 414 = page 4, row 3, column 15; 717 entries as the game shows): entries are the
-- valid collectible IDs in ascending order (page * 120 + element). Unfound items show "?" to
-- sighted players, so their names are never spoken.
local COLLECTION_PER_PAGE = 120
local collectionIds = nil

local function collectionList()
    if collectionIds then return collectionIds end
    collectionIds = {}
    local cfg = Isaac.GetItemConfig()
    for id = 1, cfg:GetCollectibles().Size - 1 do
        local c = cfg:GetCollectible(id)
        if c and not c.Hidden then collectionIds[#collectionIds + 1] = id end
    end
    if IsaacAccess.Dev then
        local pgd, found = Isaac.GetPersistentGameData(), {}
        for i, id in ipairs(collectionIds) do
            if pgd:IsItemInCollection(id) then found[#found + 1] = id .. "@" .. (i - 1) end
        end
        IsaacAccess.Log.Info("COLLECTION " .. #collectionIds .. " entries; found id@index: " .. table.concat(found, " "))
    end
    return collectionIds
end

readers[MT.COLLECTION] = function()
    local sel = call("CollectionMenu.GetSelectedElement", CollectionMenu.GetSelectedElement)
    local page = call("CollectionMenu.GetSelectedPage", CollectionMenu.GetSelectedPage) or 0
    if sel == nil then return nil end
    local index = page * COLLECTION_PER_PAGE + sel
    local id = collectionList()[index + 1]
    local key = page .. ":" .. sel
    local where = L("collection_pos", { row = sel // 20 + 1, col = sel % 20 + 1, page = page + 1 })
    if not id then return key, L("item_n", { n = index + 1 }) end
    if not Isaac.GetPersistentGameData():IsItemInCollection(id) then
        return key, L("collection_unknown", { where = where })
    end
    local cfg = Isaac.GetItemConfig():GetCollectible(id)
    local name = GS.Get("Items", cfg.Name)
    local details = { where }
    if cfg.Description and cfg.Description ~= "" then table.insert(details, 1, GS.Get("Items", cfg.Description)) end
    return key, name, nil, details
end
-- Bestiary: 4 x 4 per page, monster pages then boss pages (Tab switches). Which enemy sits in
-- which cell is not exposed (known gap): the reader gives the tab, page and cell. Undiscovered
-- entries show "Unknown" to sighted players as well.
readers[MT.BESTIARY] = function()
    local sel = call("BestiaryMenu.GetSelectedElement", BestiaryMenu.GetSelectedElement)
    local page = call("BestiaryMenu.GetSelectedPage", BestiaryMenu.GetSelectedPage)
    local monsterPages = call("BestiaryMenu.GetNumMonsterPages", BestiaryMenu.GetNumMonsterPages) or 0
    local total = call("BestiaryMenu.GetNumPages", BestiaryMenu.GetNumPages) or 0
    if sel == nil or page == nil then return nil end
    local tab = page <= monsterPages and "bestiary_monsters" or "bestiary_bosses"  -- as REPENTOGON bestiary_menu.lua
    -- GetNumPages returns the last page index: the game shows "Page 1/54" when it returns 53.
    return page .. ":" .. sel, L("bestiary_cell", { tab = L(tab), page = page + 1, count = total + 1,
        row = sel // 4 + 1, col = sel % 4 + 1 })
end

--- Called every main-menu render frame.
function Menus.Update()
    local menu = call("MenuManager.GetActiveMenu", MenuManager.GetActiveMenu)
    if menu == nil then return end
    if IsaacAccess.Settings.IsOpen() then return end
    -- Under the help list the game's menus are masked, but REPENTOGON's change log still turns
    -- its pages: hold announcements until help closes, then say where things are.
    if IsaacAccess.Help.IsOpen() and menu == 0 then return end
    -- Tab or Escape closed the change log under its help list: the help goes with it.
    if IsaacAccess.Help.Context() == "changelog" and menu ~= 0 then IsaacAccess.Help.Close() end
    if menu ~= MT.GAME then virtualIndex = 0 end

    -- Main menu: keep the game from wrapping Down past Options, and own the keys on the mod entries.
    local extra = 0
    if menu == MT.GAME then
        local sel = call("MainMenu.GetSelectedElement", MainMenu.GetSelectedElement)
        selBefore = sel
        if virtualIndex > 0 then
            extra = ButtonActionBitwise.ACTION_MENUDOWN | ButtonActionBitwise.ACTION_MENUUP
                | ButtonActionBitwise.ACTION_MENUCONFIRM | ButtonActionBitwise.ACTION_MENUBACK
        elseif sel == OPTIONS_INDEX then
            extra = ButtonActionBitwise.ACTION_MENUDOWN
        end
    end
    if menu ~= MT.GAME then selBefore = nil end
    IsaacAccess.Input.SetMenuExtraClaim(extra)

    local reader = readers[menu]
    local key, text, extra, details, change
    if reader then
        key, text, extra, details, change = reader()
    end

    -- The focused item's buffer: name, then the secondary value, then its detail lines.
    local function focusLines()
        local lines = { text }
        if extra then lines[#lines + 1] = extra end
        if type(details) == "function" then details = details() end
        for _, d in ipairs(details or {}) do lines[#lines + 1] = d end
        return lines
    end

    if menu ~= lastMenu then
        if menu == MT.STATS and lastMenu ~= MT.STATS then statsPage = 0 end
        local changelog = menu == 0 and IsaacAccess.Changelog.IsOpen(menu)
        if changelog then
            IsaacAccess.Changelog.Reset()
            key, text = IsaacAccess.Changelog.Read()
        end
        lastMenu, lastKey, lastExtra, lastChange = menu, key, extra, change
        IsaacAccess.Buffers.ClearFocus()
        local screen = changelog and L("menu_changelog")
            or L(SCREEN_KEYS[menu] or "menu_unknown", { id = menu })
        if MENU_WATCH then IsaacAccess.Log.Info("MENU open " .. tostring(menu) .. " sel=" .. tostring(key)) end
        Speech.SayEvent(screen)
        if text then
            Speech.Say(extra and (text .. ". " .. extra) or text)
            IsaacAccess.Buffers.Focus("focus", focusLines())
        end
        return
    end

    if key ~= nil and key ~= lastKey then
        if MENU_WATCH then IsaacAccess.Log.Info("MENU " .. tostring(menu) .. " sel=" .. tostring(key)) end
        -- An options value changed on the same row (Left/Right): say the new value alone.
        local valueOnly = change and lastChange and change.row == lastChange.row and change.value
        lastKey, lastExtra, lastChange = key, extra, change
        Speech.Say(valueOnly or text)
        IsaacAccess.Buffers.Focus("focus", focusLines())
    elseif extra ~= lastExtra then
        -- Only the secondary value changed (difficulty on character select): say just that.
        if MENU_WATCH then IsaacAccess.Log.Info("MENU " .. tostring(menu) .. " extra=" .. tostring(extra)) end
        lastExtra = extra
        if extra then Speech.Say(extra) end
        IsaacAccess.Buffers.Focus("focus", focusLines())
    end
end

--- Keys for the mod's settings entry on the main menu.
function Menus.HandleKey(key, mods)
    if mods.ctrl or IsaacAccess.Settings.IsOpen() then return false end
    if Isaac.IsInGame() then return false end
    local menu = call("MenuManager.GetActiveMenu", MenuManager.GetActiveMenu)
    local K = Keyboard
    if menu == 0 and IsaacAccess.Changelog.IsOpen(menu) then
        return IsaacAccess.Changelog.HandleKey(key)
    end
    if menu == MT.STATS and (key == K.KEY_LEFT or key == K.KEY_RIGHT) then
        -- The game turns the panel page; the mod follows (not claimed).
        statsPage = (statsPage + (key == K.KEY_RIGHT and 1 or -1)) % 6
        local lines = statsPageLines()
        Speech.Say(lines[1])
        IsaacAccess.Buffers.Focus("focus", lines)
        return false
    end
    if menu ~= MT.GAME then return false end
    if virtualIndex > 0 then
        if key == K.KEY_UP then
            virtualIndex = virtualIndex - 1
            lastKey, lastChange = nil, nil   -- announce the entry above (Options when 0)
            return true
        elseif key == K.KEY_ESCAPE or key == K.KEY_BACKSPACE then
            virtualIndex = 0
            lastKey, lastChange = nil, nil   -- back to Options
            return true
        elseif key == K.KEY_DOWN then
            if virtualIndex < #VIRTUAL then
                virtualIndex = virtualIndex + 1
            else
                Speech.Say(L("list_last"))
                Speech.Say(L(VIRTUAL_LABELS[VIRTUAL[virtualIndex]]))
            end
            return true
        elseif key == K.KEY_ENTER or key == K.KEY_SPACE then
            if VIRTUAL[virtualIndex] == "settings" then
                IsaacAccess.Settings.Open()
            else
                IsaacAccess.Help.OpenTutorial()
            end
            return true
        end
        return false
    end
    if key == K.KEY_DOWN then
        local sel = call("MainMenu.GetSelectedElement", MainMenu.GetSelectedElement)
        if sel == OPTIONS_INDEX and selBefore == OPTIONS_INDEX then
            virtualIndex = 1
            return true
        end
    end
    return false
end

--- The main menu screen last announced (nil outside the main menu's screens).
function Menus.LastMenu()
    return lastMenu
end

--- The Movies menu entry last focused (0 = Epilogue), or nil.
function Menus.MovieSelection()
    return lastMovie
end

--- After the settings screen closes, announce the entry again.
function Menus.Refocus()
    lastKey, lastChange = nil, nil
end

--- Forget the current menu (on leaving the main menu), so it is announced on return.
function Menus.Reset()
    lastMenu, lastKey, lastExtra, lastChange = nil, nil, nil, nil
end

--- Re-read the focused item (the "repeat" key).
function Menus.RepeatFocus()
    local reader = lastMenu and readers[lastMenu]
    if reader then
        local _, text, extra = reader()
        if text then Speech.Say(extra and (text .. ". " .. extra) or text) end
    end
end

function Menus.Init()
    Loc, Speech, GS = IsaacAccess.Loc, IsaacAccess.Speech, IsaacAccess.GameStrings
    IsaacAccess.Input.AddLayer("menus", 60, Menus.HandleKey)
end

return Menus
