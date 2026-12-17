--[[
    Speech and cue output through the native bridge (bridge/isaacaccess_bridge.dll), which
    forwards command lines to SpeechHost.exe (Prism + miniaudio, x64).

    Entry points (START_HERE 8.1):
      Speech.Say(text)                 focus echoes and on-demand readouts; queued, never interrupts
      Speech.SayEvent(text)            unsolicited announcements; also logged to the Events buffer
      Speech.Channel(key, text, opts)  real-time gameplay messages: sent on the next frame,
                                       highest priority first; bursts on a merging key collapse
                                       into the newest message
      Speech.Cue(name, pan, pitch, gain, muffled)   one-shot audio cue
]]

local Speech = {}

local BRIDGE_FILE = "bridge/isaacaccess_bridge.dll"
local HOST_FILE = "bridge/SpeechHost.exe"
local OPEN_FN = "luaopen_isaacaccess_bridge"

local bridge = nil
local cueCounts, nextCueReport = {}, 0   -- dev: verify sensors fire without hearing them
local lastText, lastTextTime = nil, -math.huge

-- Pending real-time messages, sent on the next frame (no pacing: the screen reader queues).
local channels = {}       -- key -> { text, priority, event, seq, merge }
local seqCounter = 0
local lastSent = {}       -- merging keys: key -> time its last message was sent
Speech.BURST_MS = 700     -- merge window for counts and similar running totals

local function now()
    return Isaac.GetTime()
end

function Speech.Init(modDir)
    if type(package) ~= "table" or type(package.loadlib) ~= "function" then
        return false, "package.loadlib unavailable; start the game with luadebug enabled"
    end
    local opener, err, stage = package.loadlib(modDir .. "/" .. BRIDGE_FILE, OPEN_FN)
    if not opener then
        return false, "loadlib failed: " .. tostring(err) .. " (" .. tostring(stage) .. ")"
    end
    local ok, lib = pcall(opener)
    if not ok then
        return false, "bridge open raised: " .. tostring(lib)
    end
    if type(lib) ~= "table" then
        return false, "bridge could not find the game's Lua API"
    end
    local started, detail = lib.start(modDir .. "/" .. HOST_FILE)
    if not started then
        return false, "bridge start failed: " .. tostring(detail)
    end
    bridge = lib
    IsaacAccess.Log.Info("Speech bridge " .. tostring(lib.version) .. " " .. tostring(detail))
    return true
end

function Speech.IsAvailable()
    return bridge ~= nil
end

function Speech.Status()
    if not bridge then return "unavailable", "" end
    return bridge.status()
end

--- The game's bindings of a ButtonAction on a controller (keyboard 0): b1, b2 (-1 = empty), or
-- false and a reason when the bridge cannot ask the game.
function Speech.ActionButtons(action, controller)
    if not bridge or not bridge.actionbuttons then return false, "bridge has no actionbuttons" end
    return bridge.actionbuttons(action, controller)
end

function Speech.IsForeground()
    if not bridge then return true end
    return bridge.isforeground()
end

local function send(line)
    if bridge then
        bridge.send(line)
    end
end

local function output(text)
    text = IsaacAccess.Text.Clean(text)
    if text == "" then
        return false
    end
    IsaacAccess.Log.Spoke(text)
    send("say 0 " .. text)
    lastText, lastTextTime = text, now()
    return true
end

--- Focus echoes and on-demand readouts. Never interrupts (rule 4).
function Speech.Say(text)
    if text == nil then return false end
    return output(tostring(text))
end

--- Unsolicited announcements: spoken and recorded in the Events buffer and events.log.
function Speech.SayEvent(text)
    if text == nil or text == "" then return false end
    IsaacAccess.Log.Event(text)
    if IsaacAccess.Buffers then
        IsaacAccess.Buffers.AddEvent(text)
    end
    return output(tostring(text))
end

--[[
    Real-time message, sent to the screen reader on the next frame (never held back: the user
    wants text as soon as it happens and the screen reader does its own queueing; 2026-12-12).
    Within one frame a newer message on the same key replaces the older one, and higher
    priority goes first, then oldest first.
    opts.merge = ms (running totals: coins, enemies left, drops...): the first message of a
    burst goes at once; later ones on that key within `merge` ms of the last send wait, newer
    replacing older, and only the newest is sent when the window ends ("1 coin", "4 coins"
    instead of four lines). Only that key waits; nothing else is held. Urgent (priority 3)
    messages never wait.
    text may be a function returning the text (or nil to say nothing), called when it is sent,
    so positions and counts are current.
    opts: { priority = 1..3 (3 urgent), merge = ms, event = bool (log to Events) }
]]
function Speech.Channel(key, text, opts)
    if text == nil or text == "" then return end
    opts = opts or {}
    seqCounter = seqCounter + 1
    channels[key] = {
        text = text,
        priority = opts.priority or 2,
        event = opts.event ~= false,
        seq = seqCounter,
        merge = opts.merge,
    }
end

--- Called every render frame: sends every pending channel message.
function Speech.Pump()
    if IsaacAccess.Dev and next(cueCounts) and now() >= nextCueReport then
        local parts = {}
        for k, v in pairs(cueCounts) do parts[#parts + 1] = k .. "=" .. v end
        table.sort(parts)
        IsaacAccess.Log.Info("CUES " .. table.concat(parts, " "))
        cueCounts, nextCueReport = {}, now() + 5000
    end
    if not next(channels) then return end
    local t = now()
    local pending = {}
    for key, msg in pairs(channels) do
        local last = msg.merge and msg.priority < 3 and lastSent[key]
        if not (last and t - last < msg.merge) then
            msg.key = key
            pending[#pending + 1] = msg
            channels[key] = nil
            if msg.merge then lastSent[key] = t end
        end
    end
    if #pending == 0 then return end
    table.sort(pending, function(a, b)
        if a.priority ~= b.priority then return a.priority > b.priority end
        return a.seq < b.seq
    end)
    for _, msg in ipairs(pending) do
        local text = msg.text
        if type(text) == "function" then
            local ok, r = pcall(text)
            text = ok and r or nil
            if not ok then IsaacAccess.Log.Error("channel " .. tostring(msg.key) .. ": " .. tostring(r)) end
        end
        if text and text ~= "" then
            if msg.event then
                IsaacAccess.Log.Event(text)
                if IsaacAccess.Buffers then IsaacAccess.Buffers.AddEvent(text) end
            end
            output(text)
        end
    end
end

function Speech.ClearChannel(key)
    channels[key] = nil
end

function Speech.ClearChannels()
    channels = {}
    lastSent = {}
end

--- Repeats the last spoken line.
function Speech.LastText()
    return lastText
end

-------------------------------------------------------------------- cues

local cueVolume = 1.0

local function fmt(x)
    return string.format("%.3f", x)
end

--- One-shot cue. pan -1..1, pitch multiplier, gain 0..1, muffled = below/behind.
function Speech.Cue(name, pan, pitch, gain, muffled)
    if not bridge or cueVolume <= 0 then return end
    if IsaacAccess.Dev then cueCounts[name] = (cueCounts[name] or 0) + 1 end
    send("cue " .. name .. " " .. fmt(pan or 0) .. " " .. fmt(pitch or 1) .. " " .. fmt(gain or 1) .. " " .. (muffled and "1" or "0"))
end

function Speech.Loop(slot, name, pan, pitch, gain, muffled)
    if not bridge then return end
    send("loop " .. slot .. " " .. name .. " " .. fmt(pan or 0) .. " " .. fmt(pitch or 1) .. " " .. fmt(gain or 1) .. " " .. (muffled and "1" or "0"))
end

function Speech.Unloop(slot)
    send("unloop " .. slot)
end

function Speech.SetCueVolume(v)
    cueVolume = v
    send("volume " .. fmt(v))
end

function Speech.SilenceCues()
    send("silence")
end

function Speech.Shutdown()
    if bridge then
        bridge.shutdown()
        bridge = nil
    end
end

return Speech
