--[[
    Keyboard input (START_HERE 12).

    Keys are polled every render frame (Input.IsButtonPressed on the keyboard, controller
    index 0) with our own edge detection and hold-to-repeat. Handlers are registered in
    priority layers; the first layer whose handler returns true owns the key press.

    Suppression (12.2): while a claim is active the game must not also act on the key.
      * Ctrl held: the arrows belong to the review buffers, so the game's shoot and menu
        movement actions are suppressed.
      * Ctrl is also the game's default Drop key. Drop is held back while Ctrl is down. If Ctrl
        is released without a mod combo, a short Drop press is replayed; if Ctrl is held alone
        longer than DROP_HOLD_MS, Drop is passed through so "hold to drop a trinket" still works.
      * Mod modals (help list) claim arrows, confirm and back.
      * Gamepad (gamepad.lua): buttons pressed for the mod hold back the game actions bound to
        them; a held stick-button layer blocks the main menu's actions like Ctrl does.
]]

local GameInput = _G.Input  -- the game's Input class; this module's table shadows the name
local Input = {}

local REPEAT_DELAY_MS = 400
local REPEAT_RATE_MS = 90
local DROP_HOLD_MS = 350
local DROP_REPLAY_MS = 120

local K = Keyboard
Input.Keys = K

-- Keys polled for edge detection. Extended by Input.Watch.
local watched = {}
local state = {}   -- key -> { down = bool, since = ms, nextRepeat = ms }
local layers = {}  -- { name, priority, fn(key, mods, isRepeat) -> bool }

local ctrlComboUsed = false
local ctrlDownSince = nil
local dropReplayUntil = 0
local claimArrows = false   -- a mod modal owns arrows/confirm/back

local function now() return Isaac.GetTime() end

local function pressed(key)
    if GameInput.IsButtonPressed(key, 0) then return true end
    local dev = IsaacAccess.Dev and IsaacAccess.DevCmd
    return dev and dev.IsDown(key) or false
end

--- Is the key held (the game's keyboard state, plus the dev harness's virtual keys).
Input.Pressed = pressed

function Input.Watch(key)
    if key and not watched[key] then
        watched[key] = true
        state[key] = { down = false, since = 0, nextRepeat = 0 }
    end
end

function Input.Mods()
    return {
        ctrl = pressed(K.KEY_LEFT_CONTROL) or pressed(K.KEY_RIGHT_CONTROL),
        shift = pressed(K.KEY_LEFT_SHIFT) or pressed(K.KEY_RIGHT_SHIFT),
    }
end

--- Registers a handler layer. Higher priority runs first.
function Input.AddLayer(name, priority, fn)
    layers[#layers + 1] = { name = name, priority = priority, fn = fn }
    table.sort(layers, function(a, b) return a.priority > b.priority end)
end

function Input.SetModalClaim(on)
    claimArrows = on and true or false
end

local lastKeyAt = 0

local function dispatch(key, mods, isRepeat)
    for _, layer in ipairs(layers) do
        local ok, handled = pcall(layer.fn, key, mods, isRepeat)
        if not ok then
            IsaacAccess.Log.Error("Input layer " .. layer.name .. ": " .. tostring(handled))
        elseif handled then
            if mods.ctrl then ctrlComboUsed = true end
            return true
        end
    end
    return false
end

--- Called once per render frame (game and main menu).
function Input.Poll()
    local t = now()
    local mods = Input.Mods()

    -- Ctrl / Drop arbitration.
    if mods.ctrl then
        if not ctrlDownSince then
            ctrlDownSince = t
            ctrlComboUsed = false
        end
    elseif ctrlDownSince then
        if not ctrlComboUsed and t - ctrlDownSince < DROP_HOLD_MS then
            dropReplayUntil = t + DROP_REPLAY_MS
        end
        ctrlDownSince = nil
    end

    local virtual = IsaacAccess.Dev and IsaacAccess.DevCmd and IsaacAccess.DevCmd.Active()
    if not virtual and not IsaacAccess.Speech.IsForeground() then
        return
    end

    for key, s in pairs(state) do
        local down = pressed(key)
        if down and not s.down then
            s.down, s.since, s.nextRepeat = true, t, t + REPEAT_DELAY_MS
            lastKeyAt = t
            dispatch(key, mods, false)
        elseif down and s.down and t >= s.nextRepeat then
            s.nextRepeat = t + REPEAT_RATE_MS
            dispatch(key, mods, true)
        elseif not down then
            s.down = false
        end
    end
    if IsaacAccess.Gamepad then IsaacAccess.Gamepad.Poll() end
end

--- A key event from another device (the gamepad): runs through the same layers as a key press.
function Input.Inject(key, mods, isRepeat)
    local m = { ctrl = mods and mods.ctrl or false, shift = mods and mods.shift or false, pad = true }
    return dispatch(key, m, isRepeat or false)
end

--- Time of the last keyboard key press (help starts on the gamepad section when the pad was
-- used more recently).
function Input.LastKeyAt() return lastKeyAt end

local ARROW_ACTIONS = {
    [ButtonAction.ACTION_SHOOTLEFT] = true, [ButtonAction.ACTION_SHOOTRIGHT] = true,
    [ButtonAction.ACTION_SHOOTUP] = true, [ButtonAction.ACTION_SHOOTDOWN] = true,
    [ButtonAction.ACTION_MENULEFT] = true, [ButtonAction.ACTION_MENURIGHT] = true,
    [ButtonAction.ACTION_MENUUP] = true, [ButtonAction.ACTION_MENUDOWN] = true,
}
local MODAL_ACTIONS = {
    [ButtonAction.ACTION_MENUCONFIRM] = true, [ButtonAction.ACTION_MENUBACK] = true,
    [ButtonAction.ACTION_PAUSE] = true,
}

local function neutral(hook)
    if hook == InputHook.GET_ACTION_VALUE then return 0.0 end
    return false
end

--- MC_INPUT_ACTION / MC_MENU_INPUT_ACTION handler. Returns a value only for claimed actions.
-- Main menu: its Up/Down navigation does not go through MC_MENU_INPUT_ACTION (verified
-- 2026-12-06: only confirm, back, fullscreen, mute and menu left/right are queried there), so
-- claimed arrows are removed with REPENTOGON's menu input mask while Ctrl or a mod modal holds
-- them, and the game's own mask is restored afterwards.
local savedMask = nil
local MENU_ARROWS = ButtonActionBitwise.ACTION_MENUUP | ButtonActionBitwise.ACTION_MENUDOWN
    | ButtonActionBitwise.ACTION_MENULEFT | ButtonActionBitwise.ACTION_MENURIGHT
-- While a mod screen owns the keyboard, every menu action is blocked (Tab opened the Mods
-- menu under the settings screen, 2026-12-06). REPENTOGON switches this mask off while
-- MC_MAIN_MENU_RENDER callbacks run, so Lua menus drawn there (its change log) still see
-- every key (2026-12-13).
local MENU_MODAL = ButtonActionBitwise.ACTION_MENUCONFIRM | ButtonActionBitwise.ACTION_MENUBACK
    | ButtonActionBitwise.ACTION_MENUTAB | ButtonActionBitwise.ACTION_MENULB | ButtonActionBitwise.ACTION_MENURB
    | ButtonActionBitwise.ACTION_MENULT | ButtonActionBitwise.ACTION_MENURT | ButtonActionBitwise.ACTION_MENUEX

local extraMenuClaim = 0
local lastLoggedClaim = nil

--- Extra main-menu actions to block this frame (set by menus.lua, e.g. Down on the last entry).
function Input.SetMenuExtraClaim(bits)
    extraMenuClaim = bits or 0
end

function Input.UpdateMenuMask()
    local mods = Input.Mods()
    local claim = extraMenuClaim
    if mods.ctrl or claimArrows then claim = claim | MENU_ARROWS end
    if claimArrows then claim = claim | MENU_MODAL end
    if IsaacAccess.Gamepad and IsaacAccess.Gamepad.LayerHeld() then claim = claim | MENU_ARROWS | MENU_MODAL end
    if IsaacAccess.Dev and claim ~= lastLoggedClaim then
        lastLoggedClaim = claim
        local okm, m = pcall(MenuManager.GetInputMask)
        IsaacAccess.Log.Info("MASK claim=" .. tostring(claim) .. " current=" .. tostring(okm and m))
    end
    if claim ~= 0 then
        if savedMask == nil then
            local ok, m = pcall(MenuManager.GetInputMask)
            if not ok then return end
            savedMask = m
        end
        pcall(MenuManager.SetInputMask, savedMask & ~claim)
    elseif savedMask ~= nil then
        pcall(MenuManager.SetInputMask, savedMask)
        savedMask = nil
    end
end

local seenPairs = {}

function Input.OnInputAction(entity, hook, action)
    if IsaacAccess.Dev then
        local k = tostring(action) .. ":" .. tostring(hook) .. ":" .. tostring(entity ~= nil)
        if not seenPairs[k] then
            seenPairs[k] = true
            IsaacAccess.Log.Debug("input action seen " .. k)
        end
    end
    -- Gamepad buttons held for the mod (their own player, or a global query).
    if IsaacAccess.Gamepad and IsaacAccess.Gamepad.Suppress(entity, action) then
        return neutral(hook)
    end
    -- Only the keyboard player's input is claimed; leave controllers alone.
    if entity then
        local player = entity:ToPlayer()
        if player and player.ControllerIndex ~= 0 then return nil end
    end
    local ctrl = pressed(K.KEY_LEFT_CONTROL) or pressed(K.KEY_RIGHT_CONTROL)
    if action == ButtonAction.ACTION_DROP then
        local t = now()
        if t < dropReplayUntil then
            if hook == InputHook.GET_ACTION_VALUE then return 1.0 end
            return true
        end
        if ctrl and ctrlDownSince and (ctrlComboUsed or t - ctrlDownSince < DROP_HOLD_MS) then
            return neutral(hook)
        end
        return nil
    end
    -- Shift+arrows move the room cursor (Shift is not a game key).
    local shift = pressed(K.KEY_LEFT_SHIFT) or pressed(K.KEY_RIGHT_SHIFT)
    if ARROW_ACTIONS[action] and (ctrl or shift or claimArrows) then
        return neutral(hook)
    end
    -- Aim assist (off by default; Settings): redirect the player's own shots.
    if not ctrl and IsaacAccess.Combat then
        local v = IsaacAccess.Combat.AimOverride(action, hook)
        if v ~= nil then return v end
    end
    if claimArrows and MODAL_ACTIONS[action] then
        return neutral(hook)
    end
    -- Dev harness: virtual keys press the game's actions (never in releases).
    if IsaacAccess.Dev and IsaacAccess.DevCmd then
        return IsaacAccess.DevCmd.ActionValue(action, hook)
    end
    return nil
end

return Input
