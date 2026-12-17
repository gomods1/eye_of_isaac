--[[
    Strings the game itself has, in the game's current language (stringtable.sta through
    Isaac.GetString). Data files store names as "#KEY"; anything without "#" is literal text.
]]

local GS = {}

-- Category lookup order for a bare key when the caller does not know the category.
local CATEGORIES = { "Players", "Items", "PocketItems", "Entities", "Stages", "Curses", "Minibosses", "RunStatus", "Default" }

local function try(category, key)
    local ok, s = pcall(Isaac.GetString, category, key)
    if ok and type(s) == "string" and s ~= "" and s ~= key and s ~= "StringTable::InvalidKey" then
        return s
    end
    return nil
end

--- Localizes "#KEY" (or "KEY") in `category`; literal text is returned unchanged.
function GS.Get(category, keyOrText)
    if keyOrText == nil then return nil end
    local s = tostring(keyOrText)
    if s:sub(1, 1) ~= "#" then
        if category then
            return try(category, s) or s
        end
        return s
    end
    local key = s:sub(2)
    if category then
        local r = try(category, key)
        if r then return r end
    end
    for _, c in ipairs(CATEGORIES) do
        local r = try(c, key)
        if r then return r end
    end
    -- Last resort: a readable version of the key.
    return (key:gsub("_NAME$", ""):gsub("_", " "):lower())
end

return GS
