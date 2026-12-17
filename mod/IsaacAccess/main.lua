--[[
    IsaacAccess - screen reader accessibility for The Binding of Isaac: Repentance+.

    Requires REPENTOGON and the luadebug launch option: speech goes through a native bridge
    (bridge/isaacaccess_bridge.dll -> bridge/SpeechHost.exe -> Prism), loaded with
    package.loadlib, which the Lua sandbox only allows with luadebug.

    Startup order (START_HERE 7): logging, build check, config, speech, buffers, callbacks.
]]

local mod = RegisterMod("IsaacAccess", 1)

IsaacAccess = {
    Mod = mod,
    Version = "0.2.0",
    Dev = true,   -- development helpers (API probe, menu watch logging); false in releases
}

-- `include` re-executes a file on every call: each module is loaded exactly once, here.
IsaacAccess.Log = include("scripts/log")

-- Dev: log every read or write of an undeclared global from this mod's own files (a local
-- declared below the function that uses it silently becomes a global; 2026-12-12). Logging
-- only, and only when nothing else has put a metatable on _G.
if IsaacAccess.Dev and debug and debug.getinfo and getmetatable(_G) == nil then
    local warned = {}
    local function ours()
        local info = debug.getinfo(3, "Sl")
        return info and info.source and info.source:find("IsaacAccess", 1, true) and info
    end
    setmetatable(_G, {
        __index = function(_, k)
            local info = ours()
            if info and not warned[k] then
                warned[k] = true
                IsaacAccess.Log.Info("GLOBAL read of undeclared '" .. tostring(k) .. "' at " .. info.short_src .. ":" .. tostring(info.currentline))
            end
            return nil
        end,
        __newindex = function(t, k, v)
            local info = ours()
            if info and not warned[k] then
                warned[k] = true
                IsaacAccess.Log.Info("GLOBAL write of '" .. tostring(k) .. "' at " .. info.short_src .. ":" .. tostring(info.currentline))
            end
            rawset(t, k, v)
        end,
    })
end
IsaacAccess.Safe = include("scripts/safe")
IsaacAccess.Loc = include("scripts/loc")
IsaacAccess.Text = include("scripts/text")
IsaacAccess.GameStrings = include("scripts/gamestrings")
IsaacAccess.Speech = include("scripts/speech")
IsaacAccess.Buffers = include("scripts/buffers")
IsaacAccess.Input = include("scripts/input")
IsaacAccess.Menus = include("scripts/menus")
IsaacAccess.Changelog = include("scripts/changelog")
IsaacAccess.Spatial = include("scripts/spatial")
IsaacAccess.World = include("scripts/world")
IsaacAccess.Gameplay = include("scripts/gameplay")
IsaacAccess.Pause = include("scripts/pause")
IsaacAccess.Guidance = include("scripts/guidance")
IsaacAccess.Map = include("scripts/map")
IsaacAccess.RoomCursor = include("scripts/roomcursor")
IsaacAccess.Settings = include("scripts/settings")
IsaacAccess.Combat = include("scripts/combat")
IsaacAccess.Help = include("scripts/help")
IsaacAccess.Scenes = include("scripts/scenes")
IsaacAccess.Gamepad = include("scripts/gamepad")
IsaacAccess.Probe = include("scripts/probe")
IsaacAccess.DevCmd = include("scripts/devcmd")

local Log, Safe, Loc, Speech, Buffers, Input, Menus =
    IsaacAccess.Log, IsaacAccess.Safe, IsaacAccess.Loc, IsaacAccess.Speech,
    IsaacAccess.Buffers, IsaacAccess.Input, IsaacAccess.Menus

-- The mod folder, from this script's path (needs the debug library, i.e. luadebug).
local function modDirectory()
    if type(debug) ~= "table" or type(debug.getinfo) ~= "function" then return nil end
    local info = debug.getinfo(1, "S")
    return info and info.source and info.source:match("^@(.*)[/\\]main%.lua$")
end

local modDir = modDirectory()
IsaacAccess.ModDirectory = modDir
Log.OpenFiles(modDir)
Log.Info("IsaacAccess " .. IsaacAccess.Version .. " starting; mod dir " .. tostring(modDir))

-- Build check: REPENTOGON provides every menu and HUD API this mod uses.
if not REPENTOGON then
    Log.Error("REPENTOGON is not loaded; IsaacAccess stays inert")
    return
end
Log.Info("REPENTOGON " .. tostring(REPENTOGON.Version) .. ", " .. tostring(_VERSION))

Loc.Refresh()

if not modDir then
    Log.Error("debug library unavailable: start the game with luadebug enabled")
    return
end

local ok, err = Speech.Init(modDir)
if not ok then
    Log.Error("Speech unavailable: " .. tostring(err))
end

Buffers.Register("focus")
Buffers.Register("events", { followLatest = true, maxItems = 200 })
Buffers.Register("room")

IsaacAccess.Settings.Init(mod)
Menus.Init()
IsaacAccess.Changelog.Init()
IsaacAccess.World.Init()
IsaacAccess.Gameplay.Init()
IsaacAccess.Pause.Init()
IsaacAccess.Guidance.Init()
IsaacAccess.Map.Init()
IsaacAccess.RoomCursor.Init()
IsaacAccess.Combat.Init()
IsaacAccess.Help.Init()
IsaacAccess.Scenes.Init()
IsaacAccess.Gamepad.Init()
local Gameplay = IsaacAccess.Gameplay

if IsaacAccess.Dev then
    Safe.Call("Probe.DumpGlobals", IsaacAccess.Probe.DumpGlobals, modDir)
    IsaacAccess.DevCmd.Init(modDir)
end

-------------------------------------------------------------------- keys

local K = Keyboard
for _, key in ipairs({ K.KEY_UP, K.KEY_DOWN, K.KEY_LEFT, K.KEY_RIGHT, K.KEY_F1, K.KEY_F2 }) do
    Input.Watch(key)
end

-- Review buffers: Ctrl+arrows, in every mode (START_HERE 12.1 routing).
Input.AddLayer("buffers", 100, function(key, mods)
    if not mods.ctrl then return false end
    if key == K.KEY_UP then Buffers.MoveDeeper() return true end
    if key == K.KEY_DOWN then Buffers.MoveTowardTop() return true end
    if key == K.KEY_LEFT then Buffers.Switch(-1) return true end
    if key == K.KEY_RIGHT then Buffers.Switch(1) return true end
    return false
end)

-- F2: repeat the focused item / last line.
Input.AddLayer("repeat", 10, function(key, mods)
    if key ~= K.KEY_F2 or mods.ctrl then return false end
    if IsaacAccess.Help.IsOpen() then
        IsaacAccess.Help.Repeat()
    elseif Isaac.IsInGame and not Isaac.IsInGame() then
        Menus.RepeatFocus()
    else
        Speech.Say(Speech.LastText() or "")
    end
    return true
end)

-------------------------------------------------------------------- callbacks

local frameCount = 0
-- MC_PRE_RENDER runs every frame, before the menu or game render callbacks. When neither of
-- those has run for a few frames, a cutscene, ending video or loading screen is up: the mod
-- keeps polling keys and speech from here and says so once (the intro and the endings have no
-- other announcement).
local preTick, lastRealRender = 0, 0
local cutsceneSpoken = false
local function realRender()
    lastRealRender = preTick
    if cutsceneSpoken then
        cutsceneSpoken = false
        IsaacAccess.Scenes.Stop()
        Menus.Reset()   -- the screen under the cutscene is announced again
    end
end

local function frame()
    frameCount = frameCount + 1
    if frameCount % 60 == 0 then Loc.Refresh() end  -- follow a language change in the game's options
    Input.Poll()
    Speech.Pump()
    if IsaacAccess.Dev then IsaacAccess.DevCmd.Poll() end
end

Safe.AddCallback("preRender", ModCallbacks.MC_PRE_RENDER, function()
    preTick = preTick + 1
    if preTick - lastRealRender > 3 then
        frame()
        if not cutsceneSpoken then
            cutsceneSpoken = true
            -- In a run this is the floor transition (the floor name follows); outside a run it
            -- is a cutscene (the intro, an ending).
            local inGame = Isaac.IsInGame()
            Log.Info("No menu or game render: " .. (inGame and "floor transition" or "cutscene"))
            -- The win line already described the ending and said Escape skips.
            local justWon = Gameplay.WonAt and Isaac.GetTime() - Gameplay.WonAt < 15000
            -- The intro (at launch or from the title) and the epilogue get scene descriptions.
            local movie = nil
            if not inGame and Menus.LastMenu() == MainMenuType.ENDINGS then movie = Menus.MovieSelection() end
            local scene = IsaacAccess.Scenes.Guess(inGame, justWon, Gameplay.LastEnding, movie)
            if scene and IsaacAccess.Scenes.Start(scene) then
                -- the opening line names the cutscene and says Escape skips
            elseif not inGame and not justWon then
                Speech.SayEvent(Loc.Get("cutscene_playing"))
            end
        end
        IsaacAccess.Scenes.Update()
    end
end)

Safe.AddCallback("mainMenuRender", ModCallbacks.MC_MAIN_MENU_RENDER, function()
    realRender()
    Input.UpdateMenuMask()
    frame()
    Menus.Update()
end)

Safe.AddCallback("postRender", ModCallbacks.MC_POST_RENDER, function()
    realRender()
    frame()
    Gameplay.OnRender()
    if Gameplay.InRun() then IsaacAccess.Pause.Update() end
end)

Safe.AddCallback("newRoom", ModCallbacks.MC_POST_NEW_ROOM, function()
    Gameplay.OnNewRoom()
end)

Safe.AddCallback("newLevel", ModCallbacks.MC_POST_NEW_LEVEL, function()
    Gameplay.OnNewLevel()
end)

Safe.AddCallback("playerDamage", ModCallbacks.MC_POST_ENTITY_TAKE_DMG, function(_, entity, amount, flags, source)
    Gameplay.OnPlayerDamage(entity, amount, flags, source)
end, EntityType.ENTITY_PLAYER)

Safe.AddCallback("useItem", ModCallbacks.MC_USE_ITEM, function()
    Gameplay.OnUseItem()
end)

Safe.AddCallback("fireTear", ModCallbacks.MC_POST_FIRE_TEAR, function(_, tear)
    IsaacAccess.Combat.OnFireTear(tear)
end)

Safe.AddCallback("entityKill", ModCallbacks.MC_POST_ENTITY_KILL, function(_, entity)
    Gameplay.OnEntityKill(entity)
end)

Safe.AddCallback("gameEnd", ModCallbacks.MC_POST_GAME_END, function(_, isGameOver)
    Gameplay.OnGameEnd(isGameOver)
end)

Safe.AddCallback("itemText", ModCallbacks.MC_PRE_ITEM_TEXT_DISPLAY, function(_, title, subtitle, sticky, isCurse)
    Gameplay.OnItemText(title, subtitle, sticky, isCurse)
end)

Safe.AddCallback("bossIntro", ModCallbacks.MC_POST_BOSS_INTRO_SHOW, function()
    Gameplay.OnBossIntro()
end)

Safe.AddCallback("achievement", ModCallbacks.MC_POST_ACHIEVEMENT_UNLOCK, function(_, id)
    Gameplay.OnAchievement(id)
end)

Safe.AddCallback("gameExit", ModCallbacks.MC_PRE_GAME_EXIT, function()
    Gameplay.OnGameExit()
end)

Safe.AddCallback("inputAction", ModCallbacks.MC_INPUT_ACTION, function(_, entity, hook, action)
    return Input.OnInputAction(entity, hook, action)
end)

Safe.AddCallback("menuInputAction", ModCallbacks.MC_MENU_INPUT_ACTION, function(_, entity, hook, action)
    return Input.OnInputAction(entity, hook, action)
end)

local instancesDumped = false
Safe.AddCallback("gameStarted", ModCallbacks.MC_POST_GAME_STARTED, function(_, continued)
    Menus.Reset()
    Buffers.ClearFocus()
    Loc.Refresh()
    Gameplay.OnGameStarted(continued)
    if IsaacAccess.Dev and not instancesDumped then
        instancesDumped = true
        Safe.Call("Probe.DumpInstances", IsaacAccess.Probe.DumpInstances, modDir)
    end
end)

Safe.AddCallback("preModUnload", ModCallbacks.MC_PRE_MOD_UNLOAD, function(_, unloading)
    if unloading == mod then
        Log.Info("Unloading; stopping the speech host")
        Speech.Shutdown()
    end
end)

Speech.Say(Loc.Get("mod_loaded"))
Log.Info("IsaacAccess ready")
