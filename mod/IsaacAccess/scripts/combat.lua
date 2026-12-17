--[[
    Combat information and assists (template_shooter 12).

    Information (always available, per-family toggles in Settings):
      * aim cue: a short ping at the enemy when one is lined up with one of the four shooting
        directions and the engine's projectile line check is clear. Isaac only shoots up, down,
        left and right, so "lined up" is what a sighted player judges by eye.
      * threat cues: enemy lasers passing close, enemy creep (damaging puddles) under or next to
        the player, enemies charging at the player.

    Assists (rule 22: off by default, chosen in Settings, listed in the README):
      * aim assist: while any shoot key is held, the shot goes toward the nearest enemy the player
        can hit (the axis it is closest to), through the game's own input (MC_INPUT_ACTION).
      * slow motion: the game's own room slowdown (Room:SetSlowDown, the Broken Watch effect)
        kept running during fights, or always.
]]

local Combat = {}

local Speech, Spatial, World, Settings, Loc
local function L(k, a) return Loc.Get(k, a) end

local AIM_REPEAT = 220
local AIM_SLACK = 12          -- units added to the enemy's size for "lined up"
local LASER_RANGE = 60
local CREEP_MARGIN = 18
local CHARGE_RANGE = 170
local CHARGE_SPEED = 5
local THREAT_REPEAT = 300

local nextAim = 0
local nextThreat = {}
local laserSpoken = {}
local stompSpoken = {}
-- Bosses whose foot comes down on the player's spot: type, variant, sprite frame of impact.
local STOMPS = {
    { type = EntityType.ENTITY_MOM, variant = 10, landFrame = 29 },
    { type = EntityType.ENTITY_SATAN, variant = 10, landFrame = 29 },
}
local STOMP_MARGIN = 12

local function now() return Isaac.GetTime() end

local ENEMY_CREEP = {
    [EffectVariant.CREEP_RED] = true, [EffectVariant.CREEP_GREEN] = true, [EffectVariant.CREEP_YELLOW] = true,
    [EffectVariant.CREEP_WHITE] = true, [EffectVariant.CREEP_BLACK] = true, [EffectVariant.CREEP_BROWN] = true,
    [EffectVariant.CREEP_SLIPPERY_BROWN] = true, [EffectVariant.CREEP_SLIPPERY_BROWN_GROWING] = true,
    [EffectVariant.CREEP_STATIC] = true, [EffectVariant.CREEP_LIQUID_POOP] = true,
}

local function fromPlayerSide(e)
    local t = e.SpawnerType
    return t == EntityType.ENTITY_PLAYER or t == EntityType.ENTITY_FAMILIAR
end

--- The enemy the player could hit now, with the shooting direction: returns npc, dirKey.
--- dirKey: "up" | "down" | "left" | "right".
function Combat.AlignedEnemy(p)
    local room = Game():GetRoom()
    local best, bestDist, bestDir
    for _, e in ipairs(World.Enemies()) do
        local d = e.Position - p.Position
        local band = e.Size + AIM_SLACK
        local dir
        if math.abs(d.Y) <= band then dir = d.X > 0 and "right" or "left"
        elseif math.abs(d.X) <= band then dir = d.Y > 0 and "down" or "up" end
        if dir then
            local dist = d:Length()
            if (not bestDist or dist < bestDist) and room:CheckLine(p.Position, e.Position, LineCheckMode.PROJECTILE, 0, false, false) then
                best, bestDist, bestDir = e, dist, dir
            end
        end
    end
    return best, bestDir
end

--- Nearest enemy with a clear projectile line, and the axis to shoot along: returns dir, npc.
local function assistTarget(p)
    local aligned, dir = Combat.AlignedEnemy(p)
    if aligned then return dir, aligned end
    local room = Game():GetRoom()
    local best, bestDist
    for _, e in ipairs(World.Enemies()) do
        local dist = (e.Position - p.Position):Length()
        if (not bestDist or dist < bestDist) and room:CheckLine(p.Position, e.Position, LineCheckMode.PROJECTILE, 0, false, false) then
            best, bestDist = e, dist
        end
    end
    if not best then return nil end
    local d = best.Position - p.Position
    if math.abs(d.X) >= math.abs(d.Y) then return d.X > 0 and "right" or "left", best end
    return d.Y > 0 and "down" or "up", best
end

--- MC_POST_FIRE_TEAR. Tear steering (assist, rule 22): a tear the player fires roughly toward
--- an enemy (within 60 degrees of the shot) flies straight at it instead, aimed ahead of a
--- moving enemy. Isaac only shoots along four axes from the keyboard; this removes the need
--- to line up exactly, which is the hard part by ear.
function Combat.OnFireTear(tear)
    if not Settings.Get("aimSteer") then return end
    local p = tear.SpawnerEntity and tear.SpawnerEntity:ToPlayer()
    if not p or GetPtrHash(p) ~= GetPtrHash(Isaac.GetPlayer(0)) then return end
    local speed = tear.Velocity:Length()
    if speed < 1 then return end
    local shot = tear.Velocity / speed
    local room = Game():GetRoom()
    local best, bestScore
    for _, e in ipairs(World.Enemies()) do
        local d = e.Position - tear.Position
        local dist = d:Length()
        if dist > 1 and d:Dot(shot) / dist >= 0.5
            and room:CheckLine(tear.Position, e.Position, LineCheckMode.PROJECTILE, 0, false, false) then
            if not bestScore or dist < bestScore then best, bestScore = e, dist end
        end
    end
    if not best then return end
    -- Lead: where the enemy will be when the tear gets there.
    local aim = best.Position + best.Velocity * (bestScore / speed)
    local dir = aim - tear.Position
    if dir:Length() < 1 then return end
    tear.Velocity = dir:Normalized() * speed
end

local SHOOT = {
    [ButtonAction.ACTION_SHOOTLEFT] = "left", [ButtonAction.ACTION_SHOOTRIGHT] = "right",
    [ButtonAction.ACTION_SHOOTUP] = "up", [ButtonAction.ACTION_SHOOTDOWN] = "down",
}
local assistDir, assistFrame = nil, -1

--- Called from MC_INPUT_ACTION for the keyboard player. Returns a value to override, or nil.
function Combat.AimOverride(action, hook)
    local want = SHOOT[action]
    if not want or not Settings.Get("aimAssist") then return nil end
    local K = Keyboard
    local pressed = IsaacAccess.Input.Pressed
    local holding = pressed(K.KEY_UP) or pressed(K.KEY_DOWN) or pressed(K.KEY_LEFT) or pressed(K.KEY_RIGHT)
    if not holding then return nil end
    -- One decision per game frame, shared by the four shoot actions.
    local frame = Isaac.GetFrameCount()
    if frame ~= assistFrame then
        assistFrame = frame
        local p = Isaac.GetPlayer(0)
        assistDir = p and assistTarget(p) or nil
        if IsaacAccess.Dev and frame % 30 == 0 then
            IsaacAccess.Log.Info("ASSIST dir=" .. tostring(assistDir))
        end
    end
    if not assistDir then return nil end
    local on = (want == assistDir)
    if hook == InputHook.GET_ACTION_VALUE then return on and 1.0 or 0.0 end
    return on
end

local function segmentDistance(a, b, pnt)
    local ab = b - a
    local len2 = ab:LengthSquared()
    if len2 < 1 then return (pnt - a):Length(), a end
    local t = math.max(0, math.min(1, (pnt - a):Dot(ab) / len2))
    local closest = a + ab * t
    return (pnt - closest):Length(), closest
end

local function threatCue(key, pos, p, t)
    if (nextThreat[key] or 0) > t then return end
    local pan, c, muffled = Spatial.CueParams(p.Position, pos)
    Speech.Cue("hazard", pan, 1.0 + 0.4 * c, 0.8, muffled)
    nextThreat[key] = t + THREAT_REPEAT
end

--- Per frame while in a run and not paused.
function Combat.Update(p)
    local t = now()
    local room = Game():GetRoom()

    -- Slow motion assist: refresh the game's own slowdown while it applies.
    local slow = Settings.Get("slowMotion")
    if slow == 2 or (slow == 1 and #World.Enemies() > 0) then
        room:SetSlowDown(30)
    end
    if IsaacAccess.Dev and Isaac.GetFrameCount() % 150 == 0 then
        local ok, has = pcall(room.HasSlowDown, room)
        IsaacAccess.Log.Info("SLOW setting=" .. tostring(slow) .. " active=" .. tostring(ok and has))
    end

    if Settings.Get("aimCue") and t >= nextAim then
        local e = Combat.AlignedEnemy(p)
        if e then
            local pan, c, muffled = Spatial.CueParams(p.Position, e.Position)
            Speech.Cue("aim", pan, 0.9 + 0.4 * c, 0.6, muffled)
            nextAim = t + AIM_REPEAT
        end
    end

    if not Settings.Get("threatCues") then return end

    -- Enemy lasers passing close to the player.
    for _, e in ipairs(Isaac.FindByType(EntityType.ENTITY_LASER)) do
        local laser = e:ToLaser()
        if laser and not fromPlayerSide(laser) then
            local ok, finish = pcall(laser.GetEndPoint, laser)
            if ok and finish then
                local dist, closest = segmentDistance(laser.Position, finish, p.Position)
                if dist < LASER_RANGE then
                    threatCue("laser" .. laser.InitSeed, closest, p, t)
                    if not laserSpoken[laser.InitSeed] then
                        laserSpoken[laser.InitSeed] = true
                        Speech.Channel("threat", L("threat_laser"), { priority = 3 })
                    end
                end
            end
        end
    end

    -- Enemy creep under or next to the player.
    for _, e in ipairs(Isaac.FindByType(EntityType.ENTITY_EFFECT)) do
        if ENEMY_CREEP[e.Variant] then
            local reach = (e.Size or 20) * math.max(e.SpriteScale.X, 1) + CREEP_MARGIN
            if (e.Position - p.Position):Length() < reach then
                threatCue("creep" .. e.InitSeed, e.Position, p, t)
            end
        end
    end

    -- Stomps: Mom's (and Satan's) foot picks the player's spot (state STOMP), its shadow
    -- grows and it lands about a second later (sprite frame ~29; verified 2026-12-12). Spoken
    -- once per stomp; the cue sounds at the landing spot while the player is still under it.
    for _, def in ipairs(STOMPS) do
        for _, e in ipairs(Isaac.FindByType(def.type, def.variant)) do
            local npc = e:ToNPC()
            local spr = e:GetSprite()
            local falling = npc and npc.State == NpcState.STATE_STOMP and spr:GetAnimation() == "Stomp"
                and spr:GetFrame() < def.landFrame
            local key = "stomp" .. e.InitSeed
            if falling then
                local reach = math.max(e.Size, 40) + p.Size + STOMP_MARGIN
                if (e.Position - p.Position):Length() < reach then
                    threatCue(key, e.Position, p, t)
                    if not stompSpoken[key] then
                        stompSpoken[key] = true
                        Speech.Channel("threat", L("threat_stomp"), { priority = 3 })
                    end
                end
            else
                stompSpoken[key] = nil
            end
        end
    end

    -- Enemies charging at the player.
    for _, e in ipairs(World.Enemies()) do
        local d = p.Position - e.Position
        local dist = d:Length()
        if dist < CHARGE_RANGE and e.Velocity:Length() > CHARGE_SPEED and e.Velocity:Dot(d) > 0 then
            local key = "charge" .. e.InitSeed
            if (nextThreat[key] or 0) <= t then
                local pan, c, muffled = Spatial.CueParams(p.Position, e.Position)
                Speech.Cue("projectile", pan, 0.8, 0.8, muffled)
                nextThreat[key] = t + THREAT_REPEAT
            end
        end
    end
end

function Combat.OnNewRoom()
    nextThreat, laserSpoken, stompSpoken = {}, {}, {}
end

function Combat.Init()
    Speech, Spatial, World, Settings, Loc = IsaacAccess.Speech, IsaacAccess.Spatial, IsaacAccess.World,
        IsaacAccess.Settings, IsaacAccess.Loc
end

return Combat
