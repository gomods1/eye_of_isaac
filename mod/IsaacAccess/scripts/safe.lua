--[[
    Error-visible callback registration (START_HERE 9: every hook body is fault-isolated).

    REPENTOGON runs mod callbacks under xpcall and only writes failures to log.txt. For a blind
    player a silent failure looks like "nothing to report", so every callback of this mod goes
    through Safe.AddCallback, which logs a traceback and speaks a short notice the first few
    times one call site fails.
]]

local Safe = {}

local SPEAK_COOLDOWN_MS = 10000
local SPEAK_MAX_PER_SITE = 2

local sites = {}

local function now()
    local ok, t = pcall(Isaac.GetTime)
    return ok and t or 0
end

local function report(siteKey, err)
    local site = sites[siteKey]
    if not site then
        site = { count = 0, spoken = 0, lastSpoken = -math.huge }
        sites[siteKey] = site
    end
    site.count = site.count + 1
    if site.count <= 20 or site.count % 500 == 0 then
        IsaacAccess.Log.Error("Callback " .. siteKey .. " failed (" .. site.count .. "x): " .. tostring(err))
    end
    local Speech = IsaacAccess.Speech
    if not Speech or not Speech.IsAvailable() or site.spoken >= SPEAK_MAX_PER_SITE then
        return
    end
    local t = now()
    if t - site.lastSpoken < SPEAK_COOLDOWN_MS then
        return
    end
    site.spoken = site.spoken + 1
    site.lastSpoken = t
    Speech.Say(IsaacAccess.Loc.Get("internal_error", { site = siteKey }))
end

--- Wraps fn so a raised error is logged and announced instead of vanishing.
function Safe.Wrap(name, fn)
    local traceback = (type(debug) == "table" and debug.traceback) or tostring
    return function(...)
        local results = table.pack(xpcall(fn, traceback, ...))
        if not results[1] then
            report(name, results[2])
            return nil
        end
        return table.unpack(results, 2, results.n)
    end
end

--- Registers a mod callback whose handler cannot fail silently.
function Safe.AddCallback(name, callbackId, fn, param)
    if callbackId == nil then
        IsaacAccess.Log.Error("Safe.AddCallback(" .. tostring(name) .. "): callback id is nil in this build")
        return false
    end
    local wrapped = Safe.Wrap(name, fn)
    if param == nil then
        IsaacAccess.Mod:AddCallback(callbackId, wrapped)
    else
        IsaacAccess.Mod:AddCallback(callbackId, wrapped, param)
    end
    return true
end

--- Same, with a callback priority (REPENTOGON AddPriorityCallback).
function Safe.AddPriorityCallback(name, callbackId, priority, fn, param)
    if callbackId == nil then
        IsaacAccess.Log.Error("Safe.AddPriorityCallback(" .. tostring(name) .. "): callback id is nil in this build")
        return false
    end
    local wrapped = Safe.Wrap(name, fn)
    IsaacAccess.Mod:AddPriorityCallback(callbackId, priority, wrapped, param)
    return true
end

--- Calls an API that may be absent or may raise in the current context. Returns ok, value.
function Safe.Call(name, fn, ...)
    local ok, value = pcall(fn, ...)
    if not ok then
        local site = sites[name]
        if not site then
            sites[name] = { count = 1, spoken = 0, lastSpoken = -math.huge }
            IsaacAccess.Log.Debug("Safe.Call " .. name .. " failed: " .. tostring(value))
        else
            site.count = site.count + 1
        end
        return false, value
    end
    return true, value
end

return Safe
