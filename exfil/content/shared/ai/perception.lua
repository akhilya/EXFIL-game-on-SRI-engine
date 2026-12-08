local State = require("shared.gamestate")
local AiCfg = require("shared.config.ai")
local Util = require("shared.util")

local Perception = {}

function Perception.playerVisibility()
    local v = 1.0
    if State.playerCrouched then v = v * 0.55 end
    if State.playerSprinting then
        v = v * 1.35
    elseif (State.playerSpeed or 0) > 0.7 then
        v = v * 1.08
    else
        v = v * 0.82
    end
    return Util.clamp(v, 0.35, 1.45)
end

function Perception.canSeeTarget(entity, eyeOffsetY, fwd, cfg, player, targetEnt, targetPos, maxDistOverride)
    local pos = entity:GetWorldPosition()
    local offset = targetPos - pos
    offset.y = 0
    local dist = offset:Length()
    local isPlayer = (not targetEnt) or (player and targetEnt == player)
    local effectiveSight = maxDistOverride or cfg.sightRange
    if isPlayer then
        local rangeFactor = 0.68 + 0.34 * math.min(1.35, Perception.playerVisibility())
        effectiveSight = effectiveSight * math.min(1.10, rangeFactor)
    end
    if dist > effectiveSight then return false end
    local dot = (fwd.x * offset.x + fwd.z * offset.z) / math.max(dist, 0.001)
    if dist > 2.5 and dot < math.cos(math.rad(cfg.sightFovDeg / 2)) then return false end
    local eyePos = pos + Vector3.new(0, eyeOffsetY, 0)
    local dir = targetPos - eyePos
    local len = dir:Length()
    if len < 0.1 then return true end
    dir = dir * (1 / len)
    local ignoreList = { entity }
    if Util.validEntity(targetEnt) then ignoreList[2] = targetEnt end
    local hit = select(1, Physics.Raycast(eyePos, dir, len, { ignore = ignoreList, ignoreDescendants = true }))
    return hit == nil
end

function Perception.findRivalNpc(entity, eyeOffsetY, fwd, cfg, player, pos, home)
    local homeDx, homeDz = pos.x - home.x, pos.z - home.z
    if (homeDx * homeDx + homeDz * homeDz) > 22 * 22 then return nil end
    local bestKey, bestEnt, bestFaction, bestDist = nil, nil, nil, math.min(24, cfg.sightRange)
    for key, e in pairs(State.enemies) do
        if Util.validEntity(e.entity) and (e.hp or 0) > 0 and e.faction and e.faction ~= cfg.faction then
            local ep = e.entity:GetWorldPosition()
            local d = Vector3.new(ep.x - pos.x, 0, ep.z - pos.z):Length()
            if d < bestDist and Perception.canSeeTarget(entity, eyeOffsetY, fwd, cfg, player, e.entity, ep + Vector3.new(0, 1.0, 0), bestDist) then
                bestDist, bestKey, bestEnt, bestFaction = d, key, e.entity, e.faction
            end
        end
    end
    if bestEnt then
        return { kind = "npc", entity = bestEnt, key = bestKey, faction = bestFaction }
    end
    return nil
end

function Perception.sampleNoise(pos, heardNoiseT, state)
    local latestT = heardNoiseT
    local bestGuess = nil
    for _, n in ipairs(State.noises) do
        if n.t > latestT then
            latestT = n.t
            local dx, dz = n.x - pos.x, n.z - pos.z
            local ndist = math.sqrt(dx * dx + dz * dz)
            if ndist <= n.radius and state ~= "engage" and not (n.source == "enemy" and ndist > 20) then
                local errRadius = math.min(9.0, 0.8 + ndist * 0.11)
                local a = math.random() * math.pi * 2
                local r = math.sqrt(math.random()) * errRadius
                bestGuess = { x = n.x + math.cos(a) * r, y = n.y, z = n.z + math.sin(a) * r }
            end
        end
    end
    return latestT, bestGuess
end

function Perception.shouldAvoidNpcKill(ownFaction, hp, cfgHp, finalDmg)
    local totalAlive, ownFactionAlive = 0, 0
    for _, e in pairs(State.enemies) do
        if e.hp and e.hp > 0 then
            totalAlive = totalAlive + 1
            if e.faction == ownFaction then ownFactionAlive = ownFactionAlive + 1 end
        end
    end
    local minTotal = math.max(AiCfg.MinActiveFloor, math.ceil((State.initialEnemyCount or 5) * AiCfg.MinActiveRatio))
    return (hp - finalDmg) <= 0 and (totalAlive <= minTotal or ownFactionAlive <= 1)
end

return Perception
