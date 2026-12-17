--[[
    REPENTOGON's change log on the title screen (Tab, or the map button on a controller).
    REPENTOGON's repentogon_extras/changelog.lua draws a paper with one page per REPENTOGON
    version (page 1 is the newest). Its own keys: Left/Right turn the page, Up/Down scroll the
    paper, Tab or Escape close it. While it is open the active menu id is 0, which REPENTOGON
    reserves for it (verified 2026-12-13, REPENTOGON 1.1.3a: 48 pages).

    State comes from REPENTOGON itself: REPENTOGON.Extras.ChangeLog.CurrentState (open),
    .Sheets[page].Text (the page's text), and the page shown, the script's local CurrentPage,
    read as an upvalue of ChangeLog.MenuRender (the debug library is there: the mod needs
    luadebug anyway). If that upvalue ever disappears, the page is counted from Left/Right with
    the script's own clamping.

    The mod adds a line cursor (rule 9): Up/Down read the page one line at a time, Home/End jump.
    The game's scroll still runs underneath (Up/Down are not taken from it), so the paper moves
    with the cursor for a sighted helper.
]]

local Changelog = {}

local Loc, Speech, Text
local function L(k, a) return Loc.Get(k, a) end

local line = 1             -- line cursor on the current page
local lastPage = nil       -- page seen on the previous read
local trackedPage = 1      -- fallback page count when the upvalue cannot be read
local pageSlot = nil       -- upvalue index of CurrentPage in ChangeLog.MenuRender
local pending = nil        -- { dir, frames }: Left/Right pressed, page not changed yet
local cache = {}           -- page -> cleaned lines
local cacheLang = nil

local function changeLog()
    local extras = REPENTOGON and REPENTOGON.Extras
    return extras and extras.ChangeLog or nil
end

local function pageCount(C)
    return type(C.Sheets) == "table" and #C.Sheets or 0
end

--- True while the change log is up (menu id 0 with REPENTOGON's change log open).
function Changelog.IsOpen(menu)
    if menu == nil then
        local ok, m = pcall(MenuManager.GetActiveMenu)
        menu = ok and m or nil
    end
    if menu ~= 0 then return false end
    local C = changeLog()
    return C ~= nil and C.CurrentState == true
end

local function currentPage(C)
    local fn = C.MenuRender
    if type(fn) == "function" and type(debug) == "table" and debug.getupvalue then
        if pageSlot then
            local n, v = debug.getupvalue(fn, pageSlot)
            if n == "CurrentPage" and type(v) == "number" then return v end
        end
        for i = 1, 64 do
            local n, v = debug.getupvalue(fn, i)
            if n == nil then break end
            if n == "CurrentPage" and type(v) == "number" then
                pageSlot = i
                return v
            end
        end
    end
    return trackedPage
end

-- The page's text as spoken lines: REPENTOGON's markers removed ("/newline/" is a blank line,
-- "/fade/" greys a line), bullets dropped, links shortened as the paper does.
local function pageLines(C, page)
    local lang = Loc.GameLanguageCode
    if lang ~= cacheLang then cache, cacheLang = {}, lang end
    if cache[page] then return cache[page] end
    local lines = {}
    local sheet = type(C.Sheets) == "table" and C.Sheets[page] or nil
    if sheet and sheet.Text then
        for raw in tostring(sheet.Text):gmatch("[^\n]+") do
            local s = raw:gsub("/newline/", ""):gsub("/fade/", ""):gsub("/f/", "")
            local link = L("changelog_link")
            s = s:gsub("https?://%S+", function() return link end)
            s = s:gsub("^%s*[%*%-]+%s*", "")
            s = Text.Clean(s)
            if s ~= "" then lines[#lines + 1] = s end
        end
    end
    -- The first line is the version heading, written "v1.1.3a -".
    if lines[1] then lines[1] = lines[1]:gsub("%s*%-$", "") end
    cache[page] = lines
    return lines
end

local function heading(C, page, lines)
    return L("changelog_page", { version = lines[1] or "", n = page, count = pageCount(C) })
end

--- Reader for menus.lua: selection key, text. nil when the change log is not open.
function Changelog.Read()
    local C = changeLog()
    if not C or C.CurrentState ~= true then return nil end
    local page = currentPage(C)
    if page ~= lastPage then
        lastPage, line, pending = page, 1, nil
    elseif pending then
        -- Left/Right that did not turn the page: the first or last page is showing.
        pending.frames = pending.frames - 1
        if pending.frames <= 0 then
            if pending.dir < 0 and page <= 1 then Speech.Say(L("changelog_first_page"))
            elseif pending.dir > 0 and page >= pageCount(C) then Speech.Say(L("changelog_last_page")) end
            pending = nil
        end
    end
    local lines = pageLines(C, page)
    if line > #lines then line = math.max(#lines, 1) end
    local text = line == 1 and heading(C, page, lines) or lines[line]
    return page .. ":" .. line, text
end

local function lineCount()
    local C = changeLog()
    if not C then return 0 end
    return #pageLines(C, currentPage(C))
end

--- Keys while the change log is open. Up/Down/Home/End move the line cursor (spoken by
-- menus.lua when the selection key changes); Left/Right are the game's page turns.
function Changelog.HandleKey(key)
    local K = Keyboard
    local n = lineCount()
    -- At either end: say so and read the line again (as the help list does).
    if key == K.KEY_DOWN then
        if line < n then line = line + 1 else Speech.Say(L("list_last")); Changelog.Repeat() end
        return true
    elseif key == K.KEY_UP then
        if line > 1 then line = line - 1 else Speech.Say(L("list_first")); Changelog.Repeat() end
        return true
    elseif key == K.KEY_HOME then
        line = 1
        return true
    elseif key == K.KEY_END then
        line = math.max(n, 1)
        return true
    elseif key == K.KEY_LEFT or key == K.KEY_RIGHT then
        local dir = key == K.KEY_RIGHT and 1 or -1
        local C = changeLog()
        if C then
            -- Fallback count, clamped as changelog.lua clamps CurrentPage.
            trackedPage = math.max(1, math.min(pageCount(C), trackedPage + dir))
        end
        pending = { dir = dir, frames = 3 }
        return true
    end
    return false
end

--- The line under the cursor (F2).
function Changelog.Repeat()
    local _, text = Changelog.Read()
    if text then Speech.Say(text) end
end

--- Forget the cursor so the next opening starts at the top of the page. (The page itself is
-- kept: changelog.lua reopens on the page it was closed on.)
function Changelog.Reset()
    line, lastPage, pending = 1, nil, nil
end

function Changelog.Init()
    Loc, Speech, Text = IsaacAccess.Loc, IsaacAccess.Speech, IsaacAccess.Text
    IsaacAccess.Input.Watch(Keyboard.KEY_HOME)
    IsaacAccess.Input.Watch(Keyboard.KEY_END)
end

return Changelog
