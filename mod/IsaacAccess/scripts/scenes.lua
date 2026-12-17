--[[
    Scene description for the game's cutscenes (rule 26, game-mod-narration 13.9).

    The intro and the epilogue are animations of pencil drawings (gfx/cutscenes/intro.anm2 and
    epilogue.anm2) with a narrator's voice in English. Each line below was written by looking at
    frames rendered from those files with tools/anm2render.py (2026-12-13); the time is when that
    picture appears, in seconds from the start of the cutscene. Descriptions say what is shown,
    never what the narrator says.

    The narrator speaks English in every language; the game shows subtitles in the player's
    language. Those subtitles live in the game's packed archives, out of the mod's reach, so when
    the game runs in another language the mod tells the story itself at the same moments
    ("story" lines: the mod's own short retelling, in the player's language).

    Cutscenes are detected by main.lua (no menu or game render for a few frames); which one is
    playing is inferred: at launch or from the title it is the intro, after winning against Mom or
    from the Movies menu's first entry it is the epilogue.
]]

local Scenes = {}

local Loc, Speech
local function L(k, a) return Loc.Get(k, a) end

-- { seconds, key, story = true for the retelling spoken only outside English }
local TIMELINES = {
    intro = {
        { 0.3, "intro_d1" }, { 5.0, "intro_d2" }, { 6.2, "intro_d3" },
        { 7.3, "intro_s1", story = true },
        { 10.5, "intro_d4" }, { 13.0, "intro_d5" },
        { 13.5, "intro_s2", story = true },
        { 17.5, "intro_d6" }, { 22.0, "intro_d7" },
        { 22.3, "intro_s3", story = true },
        { 33.0, "intro_d8" },
        { 33.3, "intro_s4", story = true },
        { 45.0, "intro_d9" }, { 46.5, "intro_d10" }, { 50.5, "intro_d11" },
        { 50.8, "intro_s5", story = true },
        { 52.5, "intro_d12" }, { 68.5, "intro_d13" }, { 74.0, "intro_d14" },
        { 74.8, "intro_s6", story = true },
        { 90.6, "intro_s7", story = true },
        { 94.4, "intro_s8", story = true },
        { 112.4, "intro_s9", story = true },
        { 114.0, "intro_d15" }, { 116.0, "intro_d16" }, { 118.5, "intro_d17" },
        { 118.8, "intro_s10", story = true },
        { 122.5, "intro_d18" }, { 124.5, "intro_d19" },
        { 124.6, "intro_s11", story = true },
        { 128.0, "intro_d20" }, { 130.5, "intro_d21" },
        { 133.4, "intro_s12", story = true },
        { 135.0, "intro_d22" }, { 137.0, "intro_d23" }, { 138.5, "intro_d24" }, { 140.5, "intro_d25" },
        { 142.5, "intro_d26" },
    },
    epilogue = {
        { 0.0, "epi_s1", story = true },
        { 0.5, "epi_d1" }, { 3.0, "epi_d2" }, { 9.0, "epi_d3" },
        { 9.5, "epi_s2", story = true },
        { 12.0, "epi_d4" }, { 15.0, "epi_d5" },
        { 17.1, "epi_s3", story = true },
        { 18.5, "epi_d6" }, { 21.0, "epi_d7" },
        { 24.1, "epi_s4", story = true },
        { 24.5, "epi_d8" }, { 27.0, "epi_d9" }, { 29.0, "epi_d10" }, { 31.0, "epi_d11" }, { 32.0, "epi_d12" },
        { 33.3, "epi_s5", story = true },
        { 34.0, "epi_d13" }, { 36.5, "epi_d14" },
        -- Then 001_Epilogue.ogv (7 s, frames looked at with ffmpeg) and the credits.
        { 37.8, "epi_d15" }, { 40.3, "epi_d16" }, { 45.0, "epi_d17" },
    },
}

local running = nil      -- { list, start, nextIndex, story }

local function now() return Isaac.GetTime() end

--- Is the game's language English (the narrator's language)?
local function englishGame()
    return (Loc.GameLanguageCode or "en") == "en"
end

local function musicIsLow()
    local okE, enabled = pcall(function() return Options.MusicEnabled end)
    local okV, vol = pcall(function() return Options.MusicVolume end)
    if okE and enabled == false then return true end
    return okV and type(vol) == "number" and vol < 0.3
end

--- Start describing a cutscene: "intro" or "epilogue". Speaks the opening line.
function Scenes.Start(name)
    local list = TIMELINES[name]
    if not list then return false end
    running = { list = list, elapsed = 0, last = now(), nextIndex = 1, story = not englishGame() }
    local first = L("scene_" .. name)
    if not running.story and musicIsLow() then first = first .. " " .. L("scene_music_low") end
    Speech.SayEvent(first)
    IsaacAccess.Log.Info("Scene description: " .. name .. (running.story and " (with story lines)" or ""))
    return true
end

function Scenes.Stop()
    running = nil
end

function Scenes.Active()
    return running ~= nil
end

--- Every frame while a cutscene is up: speak the lines that are due.
function Scenes.Update()
    if not running then return end
    -- Cutscene time advances only while frames are drawn: with "pause on focus lost" the game
    -- stops while its window is in the background, and the pictures stop with it.
    local t = now()
    local dt = t - running.last
    running.last = t
    if dt > 0 and dt < 250 then running.elapsed = running.elapsed + dt end
    if not IsaacAccess.Settings.Get("describeScenes") then return end
    local elapsed = running.elapsed / 1000
    local list = running.list
    while running.nextIndex <= #list and list[running.nextIndex][1] <= elapsed do
        local e = list[running.nextIndex]
        running.nextIndex = running.nextIndex + 1
        if not e.story or running.story then Speech.SayEvent(L(e[2])) end
    end
    if running.nextIndex > #list then running = nil end
end

--- Which cutscene is starting: nil when the mod has no description for it.
--- inGame: a run exists; justWon: a run was just won (ending: the ending key Gameplay chose);
--- movie: the Movies menu entry chosen, when the cutscene was started from there.
function Scenes.Guess(inGame, justWon, ending, movie)
    if justWon then return ending == "ending_mom" and "epilogue" or nil end
    if movie ~= nil then return movie == 0 and "epilogue" or nil end
    if not inGame then return "intro" end
    return nil
end

function Scenes.Init()
    Loc, Speech = IsaacAccess.Loc, IsaacAccess.Speech
end

return Scenes
