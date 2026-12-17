--[[
    Text pipeline (START_HERE 14). Every spoken string passes through Text.Clean.
]]

local Text = {}

function Text.Clean(s)
    if s == nil then return "" end
    s = tostring(s)
    s = s:gsub("\\n", " ")             -- escaped newlines from the string table
    s = s:gsub("[\r\n\t]", " ")
    s = s:gsub("{{[^}]*}}", "")        -- inline icon tags, if any reach us
    s = s:gsub("%s+", " ")
    s = s:gsub("([%.!%?])%s*%.", "%1")   -- "Bomb it.. 1 of 6" from joined sentences
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    return s
end

--- Splits long text into buffer-sized items at sentence and line boundaries.
function Text.SplitIntoItems(s)
    local items = {}
    s = tostring(s or ""):gsub("\\n", "\n")
    for line in s:gmatch("[^\n]+") do
        for sentence in line:gmatch("[^%.!%?]+[%.!%?]*") do
            local c = Text.Clean(sentence)
            if c ~= "" then items[#items + 1] = c end
        end
    end
    return items
end

--- Joins non-empty parts with ", ".
function Text.Join(parts, sep)
    local out = {}
    for _, p in ipairs(parts) do
        if p ~= nil and p ~= "" then out[#out + 1] = p end
    end
    return table.concat(out, sep or ", ")
end

return Text
