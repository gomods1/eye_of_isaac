--[[
    Mod settings (START_HERE 16, rule 18) and the settings screen.

    Players change settings only on the settings screen, which is an entry of the game's main menu:
    "The Eye of Isaac settings" sits right after Options (Down from Options). Values are stored with
    Isaac's own per-mod save data (mod:SaveData, JSON); the file is storage, never documentation.

    Assists (rule 22) are off by default and listed in the README.
]]

local Settings = {}

local Loc, Speech, Input, Buffers
local function L(k, a) return Loc.Get(k, a) end

-- Definitions in screen order. kind: toggle | slider (min, max, step) | choice (values = {...}).
local DEFS = {
    { section = "set_section_speech" },
    { key = "describeRooms", kind = "toggle", default = true },
    { key = "describeScenes", kind = "toggle", default = true },
    { key = "announceCounts", kind = "toggle", default = true },
    { key = "announceEnemiesLeft", kind = "toggle", default = true },
    { key = "announceAppeared", kind = "toggle", default = true },
    { section = "set_section_cues" },
    { key = "cueVolume", kind = "slider", min = 0, max = 100, step = 10, default = 60 },
    { key = "enemyCues", kind = "toggle", default = true },
    { key = "projectileCues", kind = "toggle", default = true },
    { key = "aimCue", kind = "toggle", default = true },
    { key = "threatCues", kind = "toggle", default = true },
    { key = "obstacleCues", kind = "toggle", default = true },
    { key = "hazardCues", kind = "toggle", default = true },
    { key = "guidanceCues", kind = "toggle", default = true },
    { section = "set_section_assists" },
    { key = "aimAssist", kind = "toggle", default = false },
    { key = "aimSteer", kind = "toggle", default = false },
    { key = "slowMotion", kind = "choice", values = { 0, 1, 2 }, default = 0 },
    { section = "set_section_controls" },
    { key = "gamepad", kind = "toggle", default = true },
}

local values = {}
local mod

local function def(key)
    for _, d in ipairs(DEFS) do if d.key == key then return d end end
end

function Settings.Get(key)
    local v = values[key]
    if v == nil then
        local d = def(key)
        return d and d.default
    end
    return v
end

local function save()
    local ok, json = pcall(require, "json")
    if not ok then return end
    local okE, text = pcall(json.encode, values)
    if okE then mod:SaveData(text) end
end

local function apply()
    Speech.SetCueVolume(Settings.Get("cueVolume") / 100)
end

function Settings.Set(key, v)
    values[key] = v
    save()
    apply()
end

function Settings.Load()
    values = {}
    if mod:HasData() then
        local okJ, json = pcall(require, "json")
        local raw = mod:LoadData()
        local ok, data = false, nil
        if okJ then ok, data = pcall(json.decode, raw) end
        if ok and type(data) == "table" then
            for _, d in ipairs(DEFS) do
                -- Tolerate bad values: keep the default and log (START_HERE 16.5).
                local v = d.key and data[d.key]
                if v ~= nil then
                    if (d.kind == "toggle" and type(v) == "boolean") or (d.kind ~= "toggle" and type(v) == "number") then
                        values[d.key] = v
                    else
                        IsaacAccess.Log.Warn("Setting " .. d.key .. " has a bad value; using the default")
                    end
                end
            end
        else
            IsaacAccess.Log.Warn("Settings data unreadable; using defaults")
        end
    end
    apply()
end

-------------------------------------------------------------------- screen

local open = false
local cursor = 1
local closedAt = 0

local function itemText(d)
    if d.section then return L(d.section) end
    local v = Settings.Get(d.key)
    local label = L("set_" .. d.key)
    if d.kind == "toggle" then
        return L("option_choice", { label = label, value = L(v and "on" or "off") }) .. ", " .. L("set_role_toggle")
    elseif d.kind == "slider" then
        return L("option_slider", { label = label, value = tostring(v) })
    else
        return L("option_choice", { label = label, value = L("set_" .. d.key .. "_" .. tostring(v)) })
    end
end

local function speakCurrent()
    local d = DEFS[cursor]
    Speech.Say(itemText(d))
    local lines = { itemText(d) }
    if d.key then lines[#lines + 1] = L("set_" .. d.key .. "_help") end
    Buffers.Focus("focus", lines)
end

function Settings.IsOpen() return open end

function Settings.Open()
    open = true
    cursor = 2   -- first setting (skip the section heading)
    Input.SetModalClaim(true)
    Speech.SayEvent(L("set_title"))
    speakCurrent()
end

function Settings.Close()
    open = false
    closedAt = Isaac.GetTime()
    Input.SetModalClaim(false)
    Speech.Say(L("set_closed"))
    IsaacAccess.Menus.Refocus()
end

function Settings.JustClosed()
    return Isaac.GetTime() - closedAt < 300
end

local function move(delta)
    local n = cursor + delta
    if n < 1 or n > #DEFS then
        Speech.Say(L(delta < 0 and "list_first" or "list_last"))
        speakCurrent()
        return
    end
    cursor = n
    speakCurrent()
end

local function adjust(delta)
    local d = DEFS[cursor]
    if not d.key then return end
    local v = Settings.Get(d.key)
    if d.kind == "toggle" then
        v = not v
    elseif d.kind == "slider" then
        v = math.max(d.min, math.min(d.max, v + delta * d.step))
    else
        local i = 1
        for k, x in ipairs(d.values) do if x == v then i = k end end
        i = ((i - 1 + delta) % #d.values) + 1
        v = d.values[i]
    end
    Settings.Set(d.key, v)
    speakCurrent()
    -- Changing a cue setting plays a preview of that family (START_HERE 13.7).
    if d.key == "cueVolume" then Speech.Cue("enemy", 0, 1, 0.8, false) end
end

--- Keys while the screen is open. Returns true when handled (all keys are owned while open).
function Settings.HandleKey(key, mods)
    if not open then return false end
    if mods.ctrl then return false end   -- Ctrl+arrows stay with the review buffers
    local K = Keyboard
    if key == K.KEY_UP then move(-1)
    elseif key == K.KEY_DOWN then move(1)
    elseif key == K.KEY_HOME then cursor = 2; speakCurrent()
    elseif key == K.KEY_END then cursor = #DEFS; speakCurrent()
    elseif key == K.KEY_LEFT then adjust(-1)
    elseif key == K.KEY_RIGHT then adjust(1)
    elseif key == K.KEY_ENTER or key == K.KEY_SPACE then
        local d = DEFS[cursor]
        if d.kind == "toggle" or d.kind == "choice" then adjust(1) else speakCurrent() end
    elseif key == K.KEY_ESCAPE or key == K.KEY_BACKSPACE then Settings.Close()
    elseif key == K.KEY_TAB then
        -- Next section heading (Tab = sections, START_HERE 10.4).
        local step = mods.shift and -1 or 1
        local i = cursor + step
        while i >= 1 and i <= #DEFS and not DEFS[i].section do i = i + step end
        if i >= 1 and i <= #DEFS then
            cursor = math.min(#DEFS, i + 1); speakCurrent()
        else
            Speech.Say(L(step > 0 and "list_last_section" or "list_first_section"))
        end
    else
        return true
    end
    return true
end

function Settings.Init(modRef)
    mod = modRef
    Loc, Speech, Input, Buffers = IsaacAccess.Loc, IsaacAccess.Speech, IsaacAccess.Input, IsaacAccess.Buffers
    for _, k in ipairs({ Keyboard.KEY_HOME, Keyboard.KEY_END, Keyboard.KEY_ENTER, Keyboard.KEY_SPACE,
                         Keyboard.KEY_ESCAPE, Keyboard.KEY_BACKSPACE, Keyboard.KEY_TAB }) do
        Input.Watch(k)
    end
    Input.AddLayer("settings", 200, Settings.HandleKey)
    Settings.Load()
end

return Settings
