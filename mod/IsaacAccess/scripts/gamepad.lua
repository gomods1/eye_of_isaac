--[[
    Gamepad support (START_HERE 12.4). The pad is read the way the game reads it
    (Input.IsButtonPressed on the controller's index), and every mod function is reached through
    the stick buttons, which the game's default layout does not use. The mod checks that at
    runtime with the game's own bindings (bridge actionbuttons -> InputManager::GetActionButtons)
    and says so if the player bound one of them to a game action.

    Controller button codes (the game's numbering, read from GetControllerButtonFrame, the
    function that picks a button's glyph; Xbox names, by position):
      0 D-pad left, 1 right, 2 up, 3 down, 4 A (bottom), 5 B (right), 6 X (left), 7 Y (top),
      8 LB, 9 LT, 10 left stick button, 11 RB, 12 RT, 13 right stick button, 14 Back/View,
      15 Start/Menu.

    Layout:
      right stick button held (navigation): D-pad = Ctrl+arrows (review lists), RB / LB = G /
        Shift+G (next / previous target), RT = T (where is my target), LT = Z (scan),
        Back = J (next room on the map)
      left stick button held (information, during play): Y = H health, X = C coins bombs keys,
        RB = I items, LB = V stats, RT = B boss, LT = L location, A = Shift+J (previous map
        room), B = F3 (sounds on or off)
      tap either stick button: F2 (repeat); both together: F1 (help, again to close)
      while a mod list is open (help, tutorial, settings): D-pad = arrows, A = Enter,
        B = Escape, LB = Home, RB = End
      in the game's menus the D-pad, A and B are also passed to the mod as arrows, Enter and
        Escape, observed like the keyboard's (so Down past Options reaches the mod's entries)

    Suppression (12.2): a pad button pressed for the mod is held back from the game. The game's
    actions bound to it (its bindings, from the bridge) read as not pressed until it is released;
    the main menu's input mask and the pause menu's pin cover the menus. Movement on the stick is
    never held back.
]]

local Gamepad = {}

local GameInput = _G.Input
local Loc, Speech, Input

local B = {
    DLEFT = 0, DRIGHT = 1, DUP = 2, DDOWN = 3, A = 4, B = 5, X = 6, Y = 7,
    LB = 8, LT = 9, L3 = 10, RB = 11, RT = 12, R3 = 13, BACK = 14, START = 15,
}
Gamepad.Buttons = B
local NBUTTONS = 16
local MAX_DEVICES = 8
local TAP_MS = 400
local REPEAT_DELAY_MS = 400
local REPEAT_RATE_MS = 90
local DEVICE_SCAN_FRAMES = 60
-- Stick buttons first: pressed on the same frame as another button, they still make a chord.
local POLL_ORDER = { 10, 13, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 14, 15 }
local BINDINGS_FRAMES = 120

local K = Keyboard
local CTRL, SHIFT = { ctrl = true, pad = true }, { shift = true, pad = true }
local NONE = { pad = true }

-- Right stick button held.
local NAV = {
    [B.DUP] = { K.KEY_UP, CTRL }, [B.DDOWN] = { K.KEY_DOWN, CTRL },
    [B.DLEFT] = { K.KEY_LEFT, CTRL }, [B.DRIGHT] = { K.KEY_RIGHT, CTRL },
    [B.RB] = { K.KEY_G, NONE, play = true }, [B.LB] = { K.KEY_G, SHIFT, play = true },
    [B.RT] = { K.KEY_T, NONE, play = true }, [B.LT] = { K.KEY_Z, NONE, play = true },
    [B.BACK] = { K.KEY_J, NONE, play = true },
}
-- Left stick button held (only during play: A and B are confirm and back on the pause menu).
local INFO = {
    [B.Y] = { K.KEY_H, NONE }, [B.X] = { K.KEY_C, NONE }, [B.RB] = { K.KEY_I, NONE },
    [B.LB] = { K.KEY_V, NONE }, [B.RT] = { K.KEY_B, NONE }, [B.LT] = { K.KEY_L, NONE },
    [B.A] = { K.KEY_J, SHIFT }, [B.B] = { K.KEY_F3, NONE },
}
-- A mod list is open.
local LIST = {
    [B.DUP] = { K.KEY_UP, NONE }, [B.DDOWN] = { K.KEY_DOWN, NONE },
    [B.DLEFT] = { K.KEY_LEFT, NONE }, [B.DRIGHT] = { K.KEY_RIGHT, NONE },
    [B.A] = { K.KEY_ENTER, NONE }, [B.B] = { K.KEY_ESCAPE, NONE },
    [B.LB] = { K.KEY_HOME, NONE }, [B.RB] = { K.KEY_END, NONE },
}
-- The game's menus (observed, not claimed).
local MENU = {
    [B.DUP] = { K.KEY_UP, NONE }, [B.DDOWN] = { K.KEY_DOWN, NONE },
    [B.DLEFT] = { K.KEY_LEFT, NONE }, [B.DRIGHT] = { K.KEY_RIGHT, NONE },
    [B.A] = { K.KEY_ENTER, NONE }, [B.B] = { K.KEY_ESCAPE, NONE },
}
local LIST_CLAIMS = { [B.DUP] = true, [B.DDOWN] = true, [B.DLEFT] = true, [B.DRIGHT] = true,
    [B.A] = true, [B.B] = true, [B.LB] = true, [B.RB] = true }
local DPAD = { [B.DUP] = true, [B.DDOWN] = true, [B.DLEFT] = true, [B.DRIGHT] = true }

local devices = {}        -- controller index -> device name
local pad = nil           -- the controller index last used
local family = "xbox"
local announced = {}      -- device name -> true once its line was spoken
local state = {}          -- button -> { down, since, nextRepeat }
local layers = {}         -- B.L3 / B.R3 -> { since, used }
local sticky = {}         -- buttons pressed for the mod, held back until released
local beforeLayer = {}    -- buttons already held when a stick button was pressed (stay the game's)
local bindings = nil      -- action -> { b1, b2 } on the current pad (nil: unknown)
local bindingsFor = nil
local bindingsWhy = nil
local frame = 0
local lastPressAt = -1

--- Time of the last pad button press (-1: never).
function Gamepad.LastUsedAt() return lastPressAt end

local function now() return Isaac.GetTime() end
local function enabled() return IsaacAccess.Settings.Get("gamepad") ~= false end

local function virtualPad()
    return IsaacAccess.Dev and IsaacAccess.DevCmd and IsaacAccess.DevCmd.PadUsed()
end

local function isDown(b, idx)
    if virtualPad() and IsaacAccess.DevCmd.PadDown(b) then return true end
    local ok, v = pcall(GameInput.IsButtonPressed, b, idx)
    return ok and v == true
end

local function familyOf(name)
    local n = (name or ""):lower()
    if n:find("dualsense") or n:find("ps5") then return "ps5" end
    if n:find("dualshock") or n:find("playstation") or n:find("ps4") or n:find("ps3")
        or n == "wireless controller" then return "ps4" end
    if n:find("switch") or n:find("joy%-con") or n:find("nintendo") then return "switch" end
    return "xbox"
end

--- The spoken names of the pad's buttons (placeholders of the gamepad help entries).
function Gamepad.Names()
    local f = family
    local function L(k) return Loc.Get(k) end
    local face = f == "switch" and "switch" or ((f == "ps4" or f == "ps5") and "ps" or "xbox")
    return {
        a = L("pad_" .. face .. "_a"), b = L("pad_" .. face .. "_b"),
        x = L("pad_" .. face .. "_x"), y = L("pad_" .. face .. "_y"),
        lb = L("pad_" .. face .. "_lb"), rb = L("pad_" .. face .. "_rb"),
        lt = L("pad_" .. face .. "_lt"), rt = L("pad_" .. face .. "_rt"),
        back = L("pad_" .. (f == "ps5" and "ps5" or face) .. "_back"),
        start = L("pad_" .. face .. "_start"),
        l3 = L("pad_l3"), r3 = L("pad_r3"), dpad = L("pad_dpad"),
    }
end

local function buttonName(b)
    local n = Gamepad.Names()
    local map = { [B.A] = n.a, [B.B] = n.b, [B.X] = n.x, [B.Y] = n.y, [B.LB] = n.lb, [B.RB] = n.rb,
        [B.LT] = n.lt, [B.RT] = n.rt, [B.L3] = n.l3, [B.R3] = n.r3, [B.BACK] = n.back, [B.START] = n.start,
        [B.DUP] = Loc.Get("pad_dpad_up"), [B.DDOWN] = Loc.Get("pad_dpad_down"),
        [B.DLEFT] = Loc.Get("pad_dpad_left"), [B.DRIGHT] = Loc.Get("pad_dpad_right") }
    return map[b] or tostring(b)
end

-- The game's own names of its actions (Key Config labels).
local ACTION_LABELS = {
    [0] = "INPUT_WALK_LEFT", "INPUT_WALK_RIGHT", "INPUT_WALK_UP", "INPUT_WALK_DOWN",
    "INPUT_SHOOT_LEFT", "INPUT_SHOOT_RIGHT", "INPUT_SHOOT_UP", "INPUT_SHOOT_DOWN", "INPUT_BOMB",
    "INPUT_ITEM", "INPUT_PILL_CARD", "INPUT_DROP", "INPUT_PAUSE", "INPUT_MAP",
    [16] = "INPUT_FULLSCREEN", [17] = "INPUT_MUTE", [18] = "INPUT_RESTART", [30] = "INPUT_EMOTE",
}
local function actionName(a)
    local key = ACTION_LABELS[a]
    local s = key and IsaacAccess.GameStrings.Get("Default", key)
    if s and s ~= "" then return (s:gsub("%s*:%s*$", ""):gsub("%s*\239\188\154%s*$", "")) end
    return Loc.Get("pad_action_menu")
end

-- Analog stick directions bound as buttons: 0xABAB0000-3 are the left stick, 4-7 the right
-- (their glyph frames in GetControllerButtonFrame are the L and R stick pictures).
local STICK_BASE = 0xABAB0000
local function stickOf(code)
    if type(code) ~= "number" or code < STICK_BASE or code > STICK_BASE + 7 then return nil end
    return code - STICK_BASE < 4 and "left" or "right"
end

--- The player plays with the pad the mod is reading (not the keyboard).
function Gamepad.IsPlayerOnPad(p)
    return enabled() and pad ~= nil and p ~= nil and p.ControllerIndex == pad and bindings ~= nil
end

--- The spoken name of what a game action is bound to on the pad: a button, a stick, or "the
-- face buttons" for the four shooting directions. nil when unknown or unbound.
function Gamepad.ActionLabel(action)
    if not bindings then return nil end
    local function one(a)
        local bs = bindings[a]
        if not bs then return nil end
        local stick, button = nil, nil
        for i = 1, 2 do
            local c = bs[i]
            stick = stick or stickOf(c)
            if not button and c and c >= 0 and c < NBUTTONS then button = c end
        end
        return stick, button
    end
    local BA = ButtonAction
    if action == BA.ACTION_SHOOTLEFT or action == BA.ACTION_LEFT then
        -- A direction set: the stick if any direction is on it, otherwise the face buttons or the D-pad.
        local first = action
        local stick, buttons = nil, {}
        for a = first, first + 3 do
            local st, b = one(a)
            stick = stick or st
            if b then buttons[#buttons + 1] = b end
        end
        local faces = #buttons > 0
        local dpad = #buttons > 0
        for _, b in ipairs(buttons) do
            if b < B.A or b > B.Y then faces = false end
            if b > B.DDOWN then dpad = false end
        end
        local parts = {}
        if stick then parts[#parts + 1] = Loc.Get("pad_" .. stick .. "_stick") end
        if faces then parts[#parts + 1] = Loc.Get("pad_face_buttons")
        elseif dpad then parts[#parts + 1] = Gamepad.Names().dpad end
        if #parts == 0 then return nil end
        if #parts == 1 then return parts[1] end
        return Loc.Get("pad_or", { a = parts[1], b = parts[2] })
    end
    local stick, button = one(action)
    if button then return buttonName(button) end
    if stick then return Loc.Get("pad_" .. stick .. "_stick") end
    return nil
end

-------------------------------------------------------------------- devices and bindings

local function scanDevices()
    devices = {}
    for idx = 1, MAX_DEVICES do
        local ok, name = pcall(GameInput.GetDeviceNameByIdx, idx)
        if ok and type(name) == "string" and name ~= "" then devices[idx] = name end
    end
    if virtualPad() and not next(devices) then devices[1] = "Virtual pad" end
end

local function readBindings(idx)
    local list, any = {}, false
    for a = 0, 30 do
        local b1, b2 = Speech.ActionButtons(a, idx)
        if b1 == false or b1 == nil then
            bindingsWhy = tostring(b2 or "bridge has no actionbuttons")
            return nil
        end
        list[a] = { math.tointeger(b1) or b1, math.tointeger(b2) or b2 }
        if b1 ~= -1 or b2 ~= -1 then any = true end
    end
    if not any then
        bindingsWhy = "no bindings for controller " .. idx
        return nil
    end
    return list
end

--- The game actions bound to a pad button on the current pad (empty when unknown).
local function actionsOn(b)
    local out = {}
    if not bindings then return out end
    for a, bs in pairs(bindings) do
        if bs[1] == b or bs[2] == b then out[#out + 1] = a end
    end
    table.sort(out)
    return out
end

local BINDINGS_FAKE = false

local function refreshBindings(force)
    if not pad or BINDINGS_FAKE then return end
    if not force and bindingsFor == pad and frame % BINDINGS_FRAMES ~= 0 then return end
    local first = bindingsFor ~= pad
    bindingsFor = pad
    bindings = readBindings(pad)
    if first then
        if bindings then
            local parts = {}
            for a = 0, 30 do
                local bs = bindings[a]
                if bs and (bs[1] ~= -1 or bs[2] ~= -1) then parts[#parts + 1] = a .. "=" .. bs[1] .. "/" .. bs[2] end
            end
            IsaacAccess.Log.Info("PAD bindings " .. tostring(devices[pad]) .. ": " .. table.concat(parts, " "))
        else
            IsaacAccess.Log.Info("PAD bindings unknown: " .. tostring(bindingsWhy))
        end
    end
end

local function announce(idx)
    local name = devices[idx] or "?"
    if announced[name] then return end
    announced[name] = true
    family = familyOf(name)
    refreshBindings(true)
    local n = Gamepad.Names()
    Speech.Say(Loc.Get("pad_connected", { name = name, r3 = n.r3, l3 = n.l3 }))
    -- The stick buttons should be free; say so if the player bound one to a game action.
    for _, b in ipairs({ B.R3, B.L3 }) do
        local acts = actionsOn(b)
        if #acts > 0 then
            Speech.Say(Loc.Get("pad_layer_bound", { button = buttonName(b), action = actionName(acts[1]) }))
        end
    end
end

-------------------------------------------------------------------- input

local function listOpen()
    return IsaacAccess.Help.IsOpen() or IsaacAccess.Settings.IsOpen()
end

local function playing()
    return Isaac.IsInGame() and not Game():IsPaused()
end

local function inject(entry, isRepeat)
    Input.Inject(entry[1], entry[2], isRepeat)
end

local function layerHeld()
    return layers[B.R3] ~= nil or layers[B.L3] ~= nil
end

--- A stick button is held as a layer (the game's menus must not act on the other buttons).
function Gamepad.LayerHeld()
    return enabled() and layerHeld()
end

local function onPress(b)
    local t = now()
    if b == B.L3 or b == B.R3 then
        local other = b == B.L3 and B.R3 or B.L3
        if layers[other] then
            -- Both stick buttons: help (F1 opens and closes it).
            layers[other].used = true
            layers[b] = { since = t, used = true }
            Input.Inject(K.KEY_F1, NONE, false)
            return
        end
        layers[b] = { since = t, used = false }
        sticky[b] = true
        -- A button already held (shooting, say) keeps working for the game.
        beforeLayer = {}
        for c = 0, NBUTTONS - 1 do
            if c ~= b and isDown(c, pad) then beforeLayer[c] = true end
        end
        return
    end
    if layers[B.R3] then
        local e = NAV[b]
        sticky[b] = true
        layers[B.R3].used = true
        if e and (not e.play or playing()) then inject(e, false) end
        return
    end
    if layers[B.L3] then
        local e = INFO[b]
        sticky[b] = true
        layers[B.L3].used = true
        if e and playing() then inject(e, false) end
        return
    end
    if listOpen() then
        local e = LIST[b]
        if e then
            sticky[b] = true
            inject(e, false)
        end
        return
    end
    if not playing() then
        local e = MENU[b]
        if e then inject(e, false) end
        return
    end
    -- Playing: the game's own buttons. Observe the active item (the "not charged" line).
    if bindings and bindings[ButtonAction.ACTION_ITEM] then
        local bs = bindings[ButtonAction.ACTION_ITEM]
        if bs[1] == b or bs[2] == b then Input.Inject(K.KEY_SPACE, NONE, false) end
    end
end

local function onRepeat(b)
    if not DPAD[b] then return end
    if layers[B.R3] then
        local e = NAV[b]
        if e then inject(e, true) end
    elseif not layerHeld() and listOpen() then
        inject(LIST[b], true)
    elseif not layerHeld() and not playing() then
        inject(MENU[b], true)
    end
end

local function onRelease(b)
    sticky[b] = nil
    beforeLayer[b] = nil
    local l = layers[b]
    if l then
        layers[b] = nil
        if not l.used and now() - l.since < TAP_MS then
            Input.Inject(K.KEY_F2, NONE, false)   -- tap: repeat
        end
    end
end

--- Called every frame after the keyboard poll.
function Gamepad.Poll()
    frame = frame + 1
    if not enabled() then
        if next(layers) or next(sticky) then layers, sticky = {}, {} end
        return
    end
    if frame % DEVICE_SCAN_FRAMES == 1 or (virtualPad() and not next(devices)) then scanDevices() end
    if not next(devices) then
        pad = nil
        return
    end
    local t = now()
    for idx in pairs(devices) do
        for _, b in ipairs(POLL_ORDER) do
            local key = idx * 100 + b
            local s = state[key]
            if not s then
                s = { down = false, since = 0, nextRepeat = 0 }
                state[key] = s
            end
            local d = isDown(b, idx)
            if d and not s.down then
                s.down, s.since, s.nextRepeat = true, t, t + REPEAT_DELAY_MS
                lastPressAt = t
                if pad ~= idx then
                    pad = idx
                    layers, sticky = {}, {}
                end
                announce(idx)
                onPress(b)
            elseif d and s.down and t >= s.nextRepeat then
                s.nextRepeat = t + REPEAT_RATE_MS
                if idx == pad then onRepeat(b) end
            elseif not d and s.down then
                s.down = false
                if idx == pad then onRelease(b) end
            end
        end
    end
    refreshBindings(false)
end

local suppressLogged = {}
local suppressImpl

--- MC_INPUT_ACTION: true when the game must not see `action` now (a pad button held for the mod).
function Gamepad.Suppress(entity, action)
    local r = suppressImpl(entity, action)
    if IsaacAccess.Dev then
        if r and not suppressLogged[action] then
            suppressLogged[action] = true
            IsaacAccess.Log.Info("PAD holds back action " .. tostring(action))
        elseif not r and suppressLogged[action] and not next(sticky) and not layerHeld() then
            suppressLogged[action] = nil
        end
    end
    return r
end

suppressImpl = function(entity, action)
    if not pad or not enabled() then return false end
    if entity then
        local p = entity:ToPlayer()
        if p and p.ControllerIndex ~= pad then return false end
    end
    -- The buttons the mod owns right now: any button pressed while a layer is held (even before
    -- the mod's own poll has seen it), the list keys while a mod list is open, and anything
    -- pressed for the mod until it is let go. Buttons held from before the layer stay the game's.
    local held = layerHeld()
    local list = listOpen()
    local function claimed(b)
        if not isDown(b, pad) then return false end
        return (held and not beforeLayer[b]) or sticky[b] or (list and LIST_CLAIMS[b]) or false
    end
    if bindings then
        local bs = bindings[action]
        if not bs then return false end
        for i = 1, 2 do
            local b = bs[i]
            if b and b >= 0 and b < NBUTTONS and claimed(b) then return true end
        end
        return false
    end
    -- Bindings unknown: hold back every action except walking, and walking only while a D-pad
    -- button is held for the mod.
    if action <= ButtonAction.ACTION_DOWN then
        for b in pairs(DPAD) do if claimed(b) then return true end end
        return false
    end
    for b = 0, NBUTTONS - 1 do
        if b ~= B.L3 and b ~= B.R3 and claimed(b) then return true end
    end
    return false
end

--- Dev only: use a made-up binding table for the virtual pad (tests labels and suppression).
function Gamepad.DevFakeBindings(list)
    if not IsaacAccess.Dev then return end
    bindings, bindingsFor = list, pad
    BINDINGS_FAKE = list ~= nil
end

--- Dev: a line about the pad state for the log.
function Gamepad.Describe()
    local parts = {}
    for idx, name in pairs(devices) do parts[#parts + 1] = idx .. "=" .. name end
    return "devices " .. table.concat(parts, ", ") .. " pad=" .. tostring(pad) .. " family=" .. family
        .. " bindings=" .. tostring(bindings ~= nil) .. " (" .. tostring(bindingsWhy) .. ")"
end

function Gamepad.Init()
    Loc, Speech, Input = IsaacAccess.Loc, IsaacAccess.Speech, IsaacAccess.Input
end

return Gamepad
