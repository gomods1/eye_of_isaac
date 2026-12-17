--[[
    Dev only (IsaacAccess.Dev): a command file for the playtest harness, so test states can be set
    up and the game driven without sending OS keys to the window (START_HERE 17.1 "state probe",
    "reset" and "hands").

    tools/playtest/isaac.py writes lines to <mod>/devcmd.txt:
      con <console command>   Isaac.ExecuteCommand (stage 6, goto s.boss.1010, g c1, debug 3 ...)
      lua <chunk>             runs the chunk; returned values are printed
      state                   player, room and entity summary
      key <step> [step ...]   virtual keys, e.g. "key w:400 wait:300 up ctrl+up space"
                              step = names joined by "+", optional ":ms" hold (default 80)
                              pad buttons: pad_a pad_b pad_x pad_y pad_lb pad_rb pad_lt pad_rt
                              pad_l3 pad_r3 pad_back pad_start pad_up pad_down pad_left pad_right
                              (a virtual controller 1 for gamepad.lua, mod side only)
    Virtual keys are seen by the mod's own key polling (Input.Pressed) and by the game through
    MC_INPUT_ACTION (the default keyboard binding of each action), so they work while the game
    window is in the background (with PauseOnFocusLost=0). Menu Up/Down never pass through
    MC_INPUT_ACTION: set the selection with lua for those.
    Results are written to <mod>/devout.txt (appended) and the mod log. Never in releases.
]]

local DevCmd = {}

local dir = nil
local pending = {}       -- command lines not yet run
local steps = {}         -- queued key steps { keys = {...}, hold = ms } or { wait = ms }
local stepEnds = 0       -- time the current step ends
local down = {}          -- key code -> true while virtually held
local pressSerial = {}   -- key code -> press number (for "triggered")
local consumed = {}      -- action .. ":" .. serial -> true once triggered was reported

local function now() return Isaac.GetTime() end

local function out(line)
    IsaacAccess.Log.Info("DEV> " .. line)
    local f = io.open(dir .. "/devout.txt", "a")
    if f then
        f:write(line, "\n")
        f:close()
    end
end

local K = Keyboard
local NAMES = {
    up = K.KEY_UP, down = K.KEY_DOWN, left = K.KEY_LEFT, right = K.KEY_RIGHT,
    enter = K.KEY_ENTER, esc = K.KEY_ESCAPE, space = K.KEY_SPACE, tab = K.KEY_TAB,
    ctrl = K.KEY_LEFT_CONTROL, shift = K.KEY_LEFT_SHIFT, backspace = K.KEY_BACKSPACE,
    home = K.KEY_HOME, ["end"] = K.KEY_END,
}
for i = 1, 12 do NAMES["f" .. i] = K["KEY_F" .. i] end
for c in ("abcdefghijklmnopqrstuvwxyz"):gmatch(".") do NAMES[c] = K["KEY_" .. c:upper()] end
for d = 0, 9 do NAMES[tostring(d)] = K["KEY_" .. d] end
-- Virtual pad buttons: codes below -100 (never a keyboard key), button = -100 - code.
local PAD_NAMES = { left = 0, right = 1, up = 2, down = 3, a = 4, b = 5, x = 6, y = 7, lb = 8, lt = 9,
    l3 = 10, rb = 11, rt = 12, r3 = 13, back = 14, start = 15 }
for n, b in pairs(PAD_NAMES) do NAMES["pad_" .. n] = -100 - b end
local padUsed = false

-- Default keyboard binding of each action (Key Config screen, CLAUDE.md).
local BA = ButtonAction
local ACTION_KEYS = {
    [BA.ACTION_LEFT] = { K.KEY_A }, [BA.ACTION_RIGHT] = { K.KEY_D }, [BA.ACTION_UP] = { K.KEY_W },
    [BA.ACTION_DOWN] = { K.KEY_S }, [BA.ACTION_SHOOTLEFT] = { K.KEY_LEFT }, [BA.ACTION_SHOOTRIGHT] = { K.KEY_RIGHT },
    [BA.ACTION_SHOOTUP] = { K.KEY_UP }, [BA.ACTION_SHOOTDOWN] = { K.KEY_DOWN }, [BA.ACTION_BOMB] = { K.KEY_E },
    [BA.ACTION_ITEM] = { K.KEY_SPACE }, [BA.ACTION_PILLCARD] = { K.KEY_Q }, [BA.ACTION_DROP] = { K.KEY_LEFT_CONTROL },
    [BA.ACTION_PAUSE] = { K.KEY_P, K.KEY_ESCAPE }, [BA.ACTION_MAP] = { K.KEY_TAB },
    [BA.ACTION_MENUCONFIRM] = { K.KEY_ENTER, K.KEY_SPACE }, [BA.ACTION_MENUBACK] = { K.KEY_ESCAPE },
    [BA.ACTION_RESTART] = { K.KEY_R }, [BA.ACTION_MENULEFT] = { K.KEY_LEFT }, [BA.ACTION_MENURIGHT] = { K.KEY_RIGHT },
    [BA.ACTION_MENUUP] = { K.KEY_UP }, [BA.ACTION_MENUDOWN] = { K.KEY_DOWN }, [BA.ACTION_MENUTAB] = { K.KEY_TAB },
}

--- True while the harness holds `key` (seen by the mod's own polling).
function DevCmd.IsDown(key)
    return down[key] == true
end

--- True while the harness holds pad button `b` (gamepad.lua numbering).
function DevCmd.PadDown(b)
    return down[-100 - b] == true
end

--- A virtual pad was used this session (gamepad.lua then sees a controller 1).
function DevCmd.PadUsed()
    return padUsed
end

function DevCmd.Active()
    return next(down) ~= nil
end

--- MC_INPUT_ACTION override for virtual keys; nil when no virtual key maps to `action`.
function DevCmd.ActionValue(action, hook)
    local keys = ACTION_KEYS[action]
    if not keys then return nil end
    for _, k in ipairs(keys) do
        if down[k] then
            if hook == InputHook.GET_ACTION_VALUE then return 1.0 end
            if hook == InputHook.IS_ACTION_TRIGGERED then
                local tag = action .. ":" .. k .. ":" .. tostring(pressSerial[k])
                if consumed[tag] then return false end
                consumed[tag] = true
                return true
            end
            return true
        end
    end
    return nil
end

local function parseStep(s)
    local name, ms = s:match("^([^:]+):(%d+)$")
    if s:match("^wait:%d+$") then return { wait = tonumber(s:sub(6)) } end
    name = name or s
    local keys = {}
    for part in name:gmatch("[^+]+") do
        local k = NAMES[part:lower()]
        if not k then return nil, "unknown key " .. part end
        if k <= -100 then padUsed = true end
        keys[#keys + 1] = k
    end
    return { keys = keys, hold = tonumber(ms) or 80, name = s }
end

local function releaseAll()
    for k in pairs(down) do down[k] = nil end
end

-- Advances the virtual key queue; returns true while keys are still pending.
local function pumpKeys()
    local t = now()
    if t < stepEnds then return true end
    if next(down) then
        releaseAll()
        stepEnds = t + 60   -- gap between steps so edges are seen
        return true
    end
    local step = table.remove(steps, 1)
    if not step then return false end
    if step.wait then
        stepEnds = t + step.wait
    else
        for _, k in ipairs(step.keys) do
            down[k] = true
            pressSerial[k] = (pressSerial[k] or 0) + 1
        end
        stepEnds = t + step.hold
    end
    return true
end

local function fmtVec(v)
    return string.format("(%.0f,%.0f)", v.X, v.Y)
end

function DevCmd.State()
    local lines = {}
    local okm, menu = pcall(MenuManager.GetActiveMenu)
    lines[#lines + 1] = "inGame=" .. tostring(Isaac.IsInGame()) .. " menu=" .. tostring(okm and menu)
    if not Isaac.IsInGame() then return table.concat(lines, "\n") end
    local game = Game()
    local level, room = game:GetLevel(), game:GetRoom()
    local p = Isaac.GetPlayer(0)
    lines[#lines + 1] = string.format("stage=%d type=%d name=%s room=%d roomType=%d shape=%d clear=%s paused=%s",
        level:GetStage(), level:GetStageType(), level:GetName(), level:GetCurrentRoomIndex(), room:GetType(),
        room:GetRoomShape(), tostring(room:IsClear()), tostring(game:IsPaused()))
    if p then
        lines[#lines + 1] = string.format("player %s hp=%d/%d soul=%d coins=%d bombs=%d keys=%d",
            fmtVec(p.Position), p:GetHearts(), p:GetMaxHearts(), p:GetSoulHearts(), p:GetNumCoins(),
            p:GetNumBombs(), p:GetNumKeys())
    end
    for _, e in ipairs(Isaac.GetRoomEntities()) do
        if e.Type ~= EntityType.ENTITY_EFFECT then
            lines[#lines + 1] = string.format("  %d.%d.%d %s %s hp=%.1f", e.Type, e.Variant, e.SubType,
                IsaacAccess.World.EntityName(e), fmtVec(e.Position), e.HitPoints)
        end
    end
    return table.concat(lines, "\n")
end

local function run(line)
    out("< " .. line)
    local verb, rest = line:match("^(%S+)%s*(.*)$")
    if verb == "con" then
        local ok, res = pcall(Isaac.ExecuteCommand, rest)
        out(ok and ("= " .. tostring(res)) or ("! " .. tostring(res)))
    elseif verb == "lua" then
        local chunk, err = load("return " .. rest, "devcmd", "t", _ENV)
        if not chunk then chunk, err = load(rest, "devcmd", "t", _ENV) end
        if not chunk then
            out("! " .. tostring(err))
            return
        end
        local res = table.pack(pcall(chunk))
        if not res[1] then
            out("! " .. tostring(res[2]))
        else
            local parts = {}
            for i = 2, res.n do parts[#parts + 1] = tostring(res[i]) end
            out("= " .. table.concat(parts, "\t"))
        end
    elseif verb == "state" then
        local ok, s = pcall(DevCmd.State)
        out(ok and s or ("! " .. tostring(s)))
    elseif verb == "key" then
        for s in rest:gmatch("%S+") do
            local step, err = parseStep(s)
            if not step then out("! " .. err) return end
            steps[#steps + 1] = step
        end
    else
        out("! unknown verb")
    end
end

--- Called every render frame (menus, runs and cutscenes).
function DevCmd.Poll()
    if not dir then return end
    if pumpKeys() then return end
    if #pending > 0 then
        run(table.remove(pending, 1))
        return
    end
    if DevCmd.waitingDone then
        DevCmd.waitingDone = nil
        out("--")
        return
    end
    local f = io.open(dir .. "/devcmd.txt", "r")
    if not f then return end
    local text = f:read("a")
    f:close()
    if not text or text == "" then return end
    local w = io.open(dir .. "/devcmd.txt", "w")
    if w then w:close() end
    for line in text:gmatch("[^\r\n]+") do pending[#pending + 1] = line end
    DevCmd.waitingDone = true
end

function DevCmd.Init(modDir)
    if type(io) ~= "table" then return end
    dir = modDir
end

return DevCmd
