--[[
    The mod's own strings (START_HERE 14). One table per language, keyed; English is the fallback.
    Placeholders are named: "{name}". Never concatenate translated fragments in code.

    Strings the GAME has (item names, character names, room names...) are read from the game
    through Game/strings, not stored here.
]]

local Loc = {}

local tables = {}
tables.en = include("scripts/lang/en")
-- Every other language the game supports; a missing or broken table falls back to English.
for _, code in ipairs({ "es", "fr", "de", "ru", "jp", "kr", "zh" }) do
    local ok, t = pcall(include, "scripts/lang/" .. code)
    if ok and type(t) == "table" then
        tables[code] = t
    else
        Isaac.DebugString("[IsaacAccess] WARNING: language table " .. code .. " not loaded: " .. tostring(t))
    end
end

local current = "en"
local warned = {}

-- Options.Language values (REPENTOGON Language enum, verified against stringtable.sta's
-- <languages> list) to language codes. These eight are every language the game supports.
local LANGUAGE_CODES = { [0] = "en", [2] = "jp", [3] = "fr", [4] = "es", [5] = "de", [10] = "ru", [11] = "kr", [13] = "zh" }

local loggedProbe = false

function Loc.Refresh()
    local ok, lang = pcall(function() return Options.Language end)
    if not loggedProbe then
        loggedProbe = true
        local okS, sample = pcall(Isaac.GetString, "Default", "INPUT_BOMB")
        IsaacAccess.Log.Info("Language probe: Options.Language=" .. tostring(lang) .. " GetString(INPUT_BOMB)=" .. tostring(sample))
    end
    -- Verified 2026-12-06 (REPENTOGON 1.1.3a): Options.Language is the language CODE as a string
    -- ("en", "es", ...), not the numeric Language enum. Accept both.
    local code
    if ok and type(lang) == "string" and lang ~= "" then code = lang:lower()
    elseif ok and type(lang) == "number" then code = LANGUAGE_CODES[lang] end
    code = code or "en"
    if code ~= current then
        IsaacAccess.Log.Info("Language: " .. tostring(code))
        if IsaacAccess.World and IsaacAccess.World.ClearNameCache then IsaacAccess.World.ClearNameCache() end
    end
    current = tables[code] and code or "en"
    Loc.GameLanguageCode = code or "en"
end

--- True when `key` exists in the current language or English (no warning).
function Loc.Has(key)
    return (tables[current] and tables[current][key] ~= nil) or tables.en[key] ~= nil
end

--- Looks up `key`. When args.n is 1 (or "1"; or args.count is 1 and there is no n) and a "<key>_one" string exists, that singular form is
--- used (languages with more plural forms can add their own suffixes here later).
function Loc.Get(key, args)
    if args and (args.n == 1 or args.n == "1" or (args.n == nil and args.count == 1)) then
        local one = key .. "_one"
        if (tables[current] and tables[current][one]) or tables.en[one] then key = one end
    end
    local s = tables[current] and tables[current][key]
    if s == nil then
        s = tables.en[key]
        if s == nil then
            if not warned[key] then
                warned[key] = true
                IsaacAccess.Log.Warn("Missing string key: " .. tostring(key))
            end
            return key
        end
        if current ~= "en" and not warned[current .. key] then
            warned[current .. key] = true
            IsaacAccess.Log.Warn("String " .. key .. " missing in " .. current .. ", using English")
        end
    end
    if args then
        s = s:gsub("{(%w+)}", function(name)
            local v = args[name]
            if v == nil then return "" end
            return tostring(v)
        end)
    end
    return s
end

--- Plural of a game name ("Gaper" -> "Gapers") for languages whose table has a `_plural`
--- function; other languages keep the name as the game writes it.
function Loc.Plural(name, n)
    if n == 1 then return name end
    local t = tables[current]
    local f = t and t._plural
    if type(f) ~= "function" then return name end
    local ok, r = pcall(f, name)
    return ok and r or name
end

return Loc
