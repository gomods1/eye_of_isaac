--[[
    Review buffers (START_HERE 11). Ctrl+Up / Ctrl+Down move inside the current buffer,
    Ctrl+Left / Ctrl+Right switch buffers (skipping empty ones).

    The focused thing's buffer ("Focus") holds that one thing only: line 0 is its name/summary,
    then its detail lines. Focusing something makes Focus the current buffer with the cursor on
    line 0, so the first Ctrl+Up reads the first detail (rule 17).
]]

local Buffers = {}

local Buffer = {}
Buffer.__index = Buffer

local function newBuffer(id, opts)
    opts = opts or {}
    return setmetatable({
        id = id,
        items = {},
        cursor = -1,
        maxItems = opts.maxItems or 200,
        followLatest = opts.followLatest or false,
        refresher = opts.refresher,
    }, Buffer)
end

function Buffer:Add(text)
    table.insert(self.items, 1, text)
    if self.cursor >= 0 then self.cursor = self.cursor + 1 end
    while #self.items > self.maxItems do table.remove(self.items) end
    if self.cursor >= #self.items then self.cursor = #self.items - 1 end
end

function Buffer:Set(items, cursor)
    self.items = items
    self.cursor = cursor or -1
end

function Buffer:Refresh()
    if not self.refresher then return end
    local ok, items = pcall(self.refresher)
    if not ok then
        IsaacAccess.Log.Error("Buffer " .. self.id .. " refresher: " .. tostring(items))
        items = nil
    end
    items = items or {}
    -- Reset the cursor only when the content changed (START_HERE 11.2).
    local changed = #items ~= #self.items
    if not changed then
        for i = 1, #items do
            if items[i] ~= self.items[i] then changed = true break end
        end
    end
    self.items = items
    if changed then self.cursor = -1 end
end

function Buffer:IsEmpty()
    return #self.items == 0
end

local list = {}   -- ordered buffers
local byId = {}
local currentIndex = 1

local function name(buf)
    return IsaacAccess.Loc.Get("buffer_" .. buf.id)
end

function Buffers.Register(id, opts)
    local b = newBuffer(id, opts)
    list[#list + 1] = b
    byId[id] = b
    return b
end

function Buffers.Get(id)
    return byId[id]
end

function Buffers.AddEvent(text)
    local ev = byId.events
    if ev then ev:Add(text) end
end

--- Makes `id` the current buffer holding `items` (line 0 = summary), cursor on line 0.
function Buffers.Focus(id, items)
    local b = byId[id]
    if not b then return end
    b:Set(items or {}, 0)
    for i, x in ipairs(list) do
        if x == b then currentIndex = i end
    end
end

--- Clears focus-fed content (screen change, leaving gameplay).
function Buffers.ClearFocus()
    local b = byId.focus
    if b then b:Set({}, -1) end
end

local function current()
    return list[currentIndex]
end

local function speakItem(b)
    local text = b.items[b.cursor + 1]
    if text then IsaacAccess.Speech.Say(text) end
end

function Buffers.MoveDeeper()
    local b = current()
    if not b then return end
    if b.refresher and b.cursor < 0 then b:Refresh() end
    if b:IsEmpty() then
        IsaacAccess.Speech.Say(IsaacAccess.Loc.Get("buffer_empty", { name = name(b) }))
        return
    end
    if b.cursor >= #b.items - 1 then
        IsaacAccess.Speech.Say(IsaacAccess.Loc.Get("buffer_end"))
        speakItem(b)
        return
    end
    b.cursor = b.cursor + 1
    speakItem(b)
end

function Buffers.MoveTowardTop()
    local b = current()
    if not b or b:IsEmpty() then
        IsaacAccess.Speech.Say(IsaacAccess.Loc.Get("buffer_empty", { name = b and name(b) or "" }))
        return
    end
    if b.cursor <= 0 then
        b.cursor = 0
        IsaacAccess.Speech.Say(IsaacAccess.Loc.Get("buffer_top"))
        speakItem(b)
        return
    end
    b.cursor = b.cursor - 1
    speakItem(b)
end

function Buffers.Switch(delta)
    local n = #list
    if n == 0 then return end
    for step = 1, n do
        local i = ((currentIndex - 1 + delta * step) % n) + 1
        local b = list[i]
        if b.refresher then b:Refresh() end
        if not b:IsEmpty() then
            currentIndex = i
            if b.followLatest then b.cursor = -1 end
            IsaacAccess.Speech.Say(IsaacAccess.Loc.Get("buffer_switch", { name = name(b), count = #b.items }))
            return
        end
    end
    IsaacAccess.Speech.Say(IsaacAccess.Loc.Get("buffers_all_empty"))
end

return Buffers
