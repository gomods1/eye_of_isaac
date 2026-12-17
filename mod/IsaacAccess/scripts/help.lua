--[[
    F1 help and the tutorial (START_HERE 15): browsable lists of short entries in sections.

      F1          help for the current context (menus, playing, pause, settings, change log)
      Shift+F1    the Eye of Isaac tutorial (also on the main menu, below Options)
      Up / Down   one entry at a time; Left / Right the previous / next section
      Home / End  first / last entry; F1, Shift+F1, Escape or Backspace close

    While a list is open the arrows and confirm keys belong to it (shooting and menu movement are
    suppressed; the pause menu selection is pinned).

    Strings: "<prefix>_s<k>" is the title of section k, "<prefix>_s<k>_<n>" its entries, both
    numbered from 1. Help prefixes are "help_<context>", the tutorial's is "tut".
]]

local Help = {}

local Loc, Speech, Input
local function L(k, a) return Loc.Get(k, a) end

local open = false
local openContext = nil   -- help context, or "tutorial"
local items = {}          -- { text, header = bool, section = k }
local sections = 0
local cursor = 1

local function context()
    if IsaacAccess.Settings.IsOpen() then return "settings" end
    if not Isaac.IsInGame() and IsaacAccess.Changelog.IsOpen() then return "changelog" end
    if Isaac.IsInGame() then
        if Game():IsPaused() then return "pause" end
        return "run"
    end
    return "menu"
end

-- The section about the gamepad in each list: help starts there when the pad was used last.
local PAD_SECTION = { run = 6, menu = 3, pause = 2, tutorial = 11 }

local function load(prefix)
    local list, s = {}, 1
    -- Gamepad entries name the buttons of the pad in use ({r3}, {a}, {lb}...).
    local names = IsaacAccess.Gamepad.Names()
    while Loc.Has(prefix .. "_s" .. s) do
        list[#list + 1] = { text = L(prefix .. "_s" .. s, names), header = true, section = s }
        local n = 1
        while Loc.Has(prefix .. "_s" .. s .. "_" .. n) do
            list[#list + 1] = { text = L(prefix .. "_s" .. s .. "_" .. n, names), section = s }
            n = n + 1
        end
        s = s + 1
    end
    return list, s - 1
end

function Help.IsOpen() return open end
function Help.Context() return open and openContext or nil end

local function speak()
    local it = items[cursor]
    if it then Speech.Say(it.text) end
end

local function show(ctx, prefix, openLine)
    openContext = ctx
    items, sections = load(prefix)
    if #items == 0 then items, sections = { { text = L("help_none"), section = 1 } }, 1 end
    cursor = 1
    if PAD_SECTION[ctx] and IsaacAccess.Gamepad.LastUsedAt() > Input.LastKeyAt() then
        for i, it in ipairs(items) do
            if it.header and it.section == PAD_SECTION[ctx] then cursor = i break end
        end
    end
    open = true
    Input.SetModalClaim(true)
    Speech.SayEvent(openLine)
    speak()
end

local function countSections(prefix)
    local s = 1
    while Loc.Has(prefix .. "_s" .. s) do s = s + 1 end
    return s - 1
end

function Help.Open()
    local ctx = context()
    local n = countSections("help_" .. ctx)
    show(ctx, "help_" .. ctx, L("help_open", { name = L("help_ctx_" .. ctx), n = n }))
end

--- The tutorial: how the game plays and how to use the mod, chapter by chapter.
function Help.OpenTutorial()
    show("tutorial", "tut", L("tut_open", { n = countSections("tut") }))
end

function Help.Close()
    open = false
    Input.SetModalClaim(false)
    Speech.Say(L(openContext == "tutorial" and "tut_closed" or "help_closed"))
    -- Back on a menu: say where the selection is again.
    if not Isaac.IsInGame() and not IsaacAccess.Settings.IsOpen() then IsaacAccess.Menus.Refocus() end
end

local function jumpSection(step)
    local sec = items[cursor] and items[cursor].section or 1
    -- From inside a section, Left goes back to its own heading first.
    if step < 0 and not items[cursor].header then
        for i = cursor, 1, -1 do
            if items[i].header then cursor = i; speak(); return end
        end
    end
    local target = sec + step
    for i, it in ipairs(items) do
        if it.header and it.section == target then cursor = i; speak(); return end
    end
    Speech.Say(L(step > 0 and "list_last_section" or "list_first_section"))
end

function Help.HandleKey(key, mods)
    local K = Keyboard
    if key == K.KEY_F1 then
        if open then
            Help.Close()
        elseif mods.shift then
            Help.OpenTutorial()
        else
            Help.Open()
        end
        return true
    end
    if not open or mods.ctrl then return false end
    if key == K.KEY_DOWN then
        if cursor < #items then cursor = cursor + 1 else Speech.Say(L("list_last")) end
        speak()
    elseif key == K.KEY_UP then
        if cursor > 1 then cursor = cursor - 1 else Speech.Say(L("list_first")) end
        speak()
    elseif key == K.KEY_RIGHT then jumpSection(1)
    elseif key == K.KEY_LEFT then jumpSection(-1)
    elseif key == K.KEY_F2 then speak()
    elseif key == K.KEY_HOME then cursor = 1; speak()
    elseif key == K.KEY_END then cursor = #items; speak()
    elseif key == K.KEY_ESCAPE or key == K.KEY_BACKSPACE then Help.Close()
    end
    return true   -- every other key is swallowed while a list is open
end

--- Repeat the current entry (F2).
function Help.Repeat()
    speak()
end

function Help.Init()
    Loc, Speech, Input = IsaacAccess.Loc, IsaacAccess.Speech, IsaacAccess.Input
    Input.Watch(Keyboard.KEY_F1)
    Input.Watch(Keyboard.KEY_HOME)
    Input.Watch(Keyboard.KEY_END)
    Input.Watch(Keyboard.KEY_ESCAPE)
    Input.Watch(Keyboard.KEY_BACKSPACE)
    Input.AddLayer("help", 300, Help.HandleKey)
end

return Help
