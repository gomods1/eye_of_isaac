--[[
    Logging. Every line goes to the game's log.txt (Isaac.DebugString) with an [IsaacAccess]
    prefix, and to IsaacAccess.log next to the mod (overwritten each launch).
    Spoken lines additionally go to speech.log, so a "it said this wrong" report can be matched
    against what was actually sent to the screen reader (START_HERE 8.1).
]]

local Log = {}

local PREFIX = "[IsaacAccess] "
local debugEnabled = true
local modFile, speechFile, eventFile

local function stamp()
    local ok, t = pcall(Isaac.GetTime)
    return ok and string.format("%10d ", t) or ""
end

local function write(level, message)
    local line = level .. tostring(message)
    Isaac.DebugString(PREFIX .. line)
    if modFile then
        modFile:write(stamp(), line, "\n")
        modFile:flush()
    end
end

--- Opens the mod's own log files. Needs io (luadebug); without it only log.txt is used.
function Log.OpenFiles(modDir)
    if type(io) ~= "table" or not modDir then
        return
    end
    modFile = io.open(modDir .. "/IsaacAccess.log", "w")
    speechFile = io.open(modDir .. "/speech.log", "w")
    eventFile = io.open(modDir .. "/events.log", "w")
end

function Log.Info(message) write("", message) end
function Log.Warn(message) write("WARNING: ", message) end
function Log.Error(message) write("ERROR: ", message) end

function Log.Debug(message)
    if debugEnabled then
        write("DEBUG: ", message)
    end
end

--- Every line handed to the screen reader, verbatim.
function Log.Spoke(text)
    if speechFile then
        speechFile:write(stamp(), text, "\n")
        speechFile:flush()
    end
    if debugEnabled then
        Isaac.DebugString(PREFIX .. "Spoke: " .. text)
    end
end

--- Unsolicited game events (the Events buffer has the same lines).
function Log.Event(text)
    if eventFile then
        eventFile:write(stamp(), text, "\n")
        eventFile:flush()
    end
end

function Log.SetDebugEnabled(enabled)
    debugEnabled = enabled and true or false
end

return Log
