Properties = {
    targetName = "Мишень",
    distanceM = 8,
    hp = 60,
}

local State = require("shared.gamestate")

local curHp = 60
local down = false
local downT = 0
local basePos, baseRot

local function resetTarget()
    curHp = tonumber(Properties.hp) or 60
    down = false
    downT = 0
    if baseRot and entity and entity:IsValid() then
        entity:SetWorldRotation(baseRot)
    end
end

function TakeDamage(amount, hitPoint, direction, headshot)
    if down then return end
    local dmg = tonumber(amount) or 0
    curHp = curHp - dmg
    Log.info(string.format("[RANGE] hit %s (%dm) dmg=%.1f%s hp=%.1f",
        tostring(Properties.targetName), tonumber(Properties.distanceM) or 0, dmg, headshot and " HEAD" or "", curHp))
    if curHp <= 0 then
        down = true
        downT = 2.4
        if entity and entity:IsValid() and baseRot then
            entity:SetWorldRotation(baseRot * Quaternion.YawPitchRoll(0, math.rad(-82), 0))
        end
        Audio.Play2D("game/audio/step_metal.wav", { volume = 0.55 })
    end
end

function OnStart()
    curHp = tonumber(Properties.hp) or 60
    basePos = entity:GetWorldPosition()
    baseRot = entity:GetWorldRotation()
    State.rangeTargets[tostring(entity:GetId())] = {
        entity = entity,
        name = Properties.targetName,
        dist = Properties.distanceM,
        reset = resetTarget,
    }
end

function OnUpdate(dt)
    if down then
        downT = downT - dt
        if downT <= 0 then
            resetTarget()
        end
    end
end

function OnDestroy()
    State.rangeTargets[tostring(entity:GetId())] = nil
end
