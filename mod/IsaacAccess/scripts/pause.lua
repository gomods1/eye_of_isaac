--[[
    Pause screen (PauseMenu, REPENTOGON). Tier A: the game's arrows move the selection; the mod
    reads it every frame. The screen also shows the seed, the six stat bars and "My stuff";
    those are the details of the focused entry (Ctrl+Up), never read all at once (rule 20).

    Labels: 0 Options, 1 Resume game, 2 Exit game. Order taken from the screenshot
    (2026-12-06, Resume selected on open); index values to be confirmed with the MENU log.
    Options opens the pause menu's options list (PauseMenuStates.OPTIONS), read like the main
    menu's (Menus.ReadOptionRow).
]]

local Pause = {}

local Loc, Speech, Buffers, World
local function L(k, a) return Loc.Get(k, a) end

local LABELS = { [0] = "pause_options", [1] = "pause_resume", [2] = "pause_exit" }

local lastState, lastSel = nil, nil
local heldSel = nil

local function fmt(x)
    return string.format("%.2f", x)
end

local function detailLines()
    local p = Isaac.GetPlayer(0)
    local lines = {}
    lines[#lines + 1] = L("pause_seed", { seed = Game():GetSeeds():GetStartSeedString() })
    lines[#lines + 1] = L("stat_speed", { v = fmt(p.MoveSpeed) })
    lines[#lines + 1] = L("stat_tears", { v = fmt(30 / (p.MaxFireDelay + 1)) })
    lines[#lines + 1] = L("stat_damage", { v = fmt(p.Damage) })
    lines[#lines + 1] = L("stat_range", { v = fmt(p.TearRange / 40) })
    lines[#lines + 1] = L("stat_shot_speed", { v = fmt(p.ShotSpeed) })
    lines[#lines + 1] = L("stat_luck", { v = fmt(p.Luck) })
    -- "My stuff": collected passive and active items, in collection order when available.
    local okh, history = pcall(function() return p:GetHistory():GetCollectiblesHistory() end)
    local names = {}
    if okh and history then
        for _, h in ipairs(history) do
            local okid, id = pcall(h.GetItemID, h)
            local okt, trinket = pcall(h.IsTrinket, h)
            if okid and id and not (okt and trinket) then
                -- One line per item, with the item's own quote (the pause screen shows its icon).
                local cfg = Isaac.GetItemConfig():GetCollectible(id)
                local desc = cfg and cfg.Description and cfg.Description ~= "" and IsaacAccess.GameStrings.Get("Items", cfg.Description)
                local name = World.CollectibleName(id)
                names[#names + 1] = desc and desc ~= "" and L("item_with_desc", { name = name, desc = desc }) or name
            end
        end
    end
    if #names > 0 then
        lines[#lines + 1] = L("pause_my_stuff_count", { n = #names })
        for _, n in ipairs(names) do lines[#lines + 1] = n end
    else
        lines[#lines + 1] = L("pause_my_stuff_empty")
    end
    return lines
end

-- Options page of the pause menu (PauseMenuStates.OPTIONS): the main menu's reader, the pause
-- menu's rows (Menus.ReadOptionRow). Row change: the full line; Left/Right: the new value alone.
local optSel, optValue = nil, nil
local pinned = false
local prevSel, prevField, prevValue = nil, nil, nil   -- the row and value before the pin

local function readField(field)
    if not field then return nil end
    local ok, v = pcall(function() return Options[field] end)
    if ok then return v end
    return nil
end

local function updateOptions(entering)
    local Menus = IsaacAccess.Menus
    local okSel, cur = pcall(OptionsMenu.GetSelectedElement)
    if not okSel or cur == nil then return end
    -- This list reads the keyboard directly (the mod's input filter never sees it), so Ctrl+arrows
    -- and the help list's arrows would also move it and change values (Ctrl+Left toggled
    -- Fullscreen, 2026-12-13). While they own the arrows, the row and its value are put back to
    -- what they were on the last frame before: the game may act on an arrow pressed right after
    -- Ctrl before the mod's first frame with Ctrl down.
    if IsaacAccess.Input.Mods().ctrl or IsaacAccess.Help.IsOpen() or IsaacAccess.Gamepad.LayerHeld() then
        if not pinned then
            pinned = true
            if prevSel == nil then
                prevSel = cur
                prevField = Menus.OptionField(cur, true)
                prevValue = readField(prevField)
            end
        end
        if cur ~= prevSel then pcall(OptionsMenu.SetSelectedElement, prevSel) end
        if prevField and prevValue ~= nil and readField(prevField) ~= prevValue then
            pcall(function() Options[prevField] = prevValue end)
        end
    else
        pinned = false
        prevSel = cur
        prevField = Menus.OptionField(cur, true)
        prevValue = readField(prevField)
    end
    local sel, value, text = Menus.ReadOptionRow(true)
    if sel == nil then return end
    if entering then
        if IsaacAccess.Dev then IsaacAccess.Log.Info("MENU pause options open sel=" .. tostring(sel)) end
        Speech.SayEvent(L("menu_options"))
        Speech.Say(text)
    elseif sel ~= optSel then
        if IsaacAccess.Dev then IsaacAccess.Log.Info("MENU pause options sel=" .. tostring(sel)) end
        Speech.Say(text)
    elseif value ~= optValue then
        if IsaacAccess.Dev then IsaacAccess.Log.Info("MENU pause options value=" .. tostring(value)) end
        if value then Speech.Say(value) end
    else
        return
    end
    optSel, optValue = sel, value
    Buffers.Focus("focus", { text })
end

--- Called every render frame during a run.
function Pause.Update()
    local paused = Game():IsPaused()
    local okS, state = pcall(PauseMenu.GetState)
    if paused and okS and state == PauseMenuStates.OPTIONS then
        updateOptions(lastState ~= PauseMenuStates.OPTIONS)
        lastState, lastSel = state, nil
        return
    end
    if state ~= PauseMenuStates.OPTIONS then
        optSel, optValue, pinned, prevSel, prevField, prevValue = nil, nil, false, nil, nil, nil
    end
    if not paused or not okS or state ~= PauseMenuStates.OPEN then
        if lastState == PauseMenuStates.OPEN and state == PauseMenuStates.CLOSED then
            Buffers.ClearFocus()
        end
        lastState = okS and state or nil
        if state ~= PauseMenuStates.OPEN then lastSel = nil end
        return
    end
    local ok, sel = pcall(PauseMenu.GetSelectedElement)
    if not ok then return end
    -- The pause menu's Up/Down never reach MC_INPUT_ACTION (verified 2026-12-06), so Ctrl+arrows
    -- (review buffers) would also move it. While Ctrl is held the selection is pinned.
    if IsaacAccess.Input.Mods().ctrl or IsaacAccess.Help.IsOpen() or IsaacAccess.Gamepad.LayerHeld() then
        if heldSel == nil then heldSel = sel end
        if sel ~= heldSel then
            pcall(PauseMenu.SetSelectedElement, heldSel)
            sel = heldSel
        end
    else
        heldSel = nil
    end
    local label = L(LABELS[sel] or "item_n", { n = (sel or 0) + 1 })
    if lastState ~= PauseMenuStates.OPEN then
        lastState, lastSel = state, sel
        if IsaacAccess.Dev then IsaacAccess.Log.Info("MENU pause open sel=" .. tostring(sel)) end
        Speech.SayEvent(L("pause_open"))
        Speech.Say(label)
        local lines = { label }
        for _, d in ipairs(detailLines()) do lines[#lines + 1] = d end
        Buffers.Focus("focus", lines)
    elseif sel ~= lastSel then
        lastSel = sel
        if IsaacAccess.Dev then IsaacAccess.Log.Info("MENU pause sel=" .. tostring(sel)) end
        Speech.Say(label)
        local lines = { label }
        for _, d in ipairs(detailLines()) do lines[#lines + 1] = d end
        Buffers.Focus("focus", lines)
    end
end

--- Confirm on "Change controller" opens the game's "Select a controller" prompt, drawn as a
--- sprite the API does not expose: say what it asks. A keyboard key closes it and picks the
--- keyboard (Space verified 2026-12-13); the row is then read again. Never claims the key.
local controllerPrompt = false

function Pause.HandleKey(key, mods, isRepeat)
    if isRepeat or mods.ctrl or (key ~= Keyboard.KEY_ENTER and key ~= Keyboard.KEY_SPACE) then return false end
    local okS, state = pcall(PauseMenu.GetState)
    if not Isaac.IsInGame() or not Game():IsPaused() or not okS or state ~= PauseMenuStates.OPTIONS
        or optSel ~= 0 then
        controllerPrompt = false
        return false
    end
    if controllerPrompt then
        controllerPrompt = false
        optSel = nil   -- read the row again: back on the list
    else
        controllerPrompt = true
        Speech.Say(L("opt_controller_prompt"))
    end
    return false
end

function Pause.Init()
    Loc, Speech, Buffers, World = IsaacAccess.Loc, IsaacAccess.Speech, IsaacAccess.Buffers, IsaacAccess.World
    IsaacAccess.Input.AddLayer("pause", 65, Pause.HandleKey)
end

return Pause
