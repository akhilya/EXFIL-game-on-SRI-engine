Properties = {
    archetype = "scav",
    faction = "",
    difficulty = 1,
    hp = 0,
    damage = 0,
    patrolRadius = 5,
    walkSpeed = 0,
    runSpeed = 0,
    heightOffset = 0.0,
    eyeH = 1.55,
}

local State = require("shared.gamestate")
local Combat = require("shared.combat")
local Enemies = require("shared.enemies")
local AiCfg = require("shared.config.ai")
local Util = require("shared.util")
local AiNav = require("shared.ai.navigation")
local Perception = require("shared.ai.perception")

local CLIPS = AiCfg.Clips
local cfg, hp, state, player, home, nav
local patrolTarget, heardNoiseT = nil, -1
local investigatePos, investigateTimeout, curAnim = nil, 0, ""
local seeTimer, lastSeen, lastSeenPlayer = 0, false, false
local warmup, awareness, reactionTime = AiCfg.WarmupFrames, 0, 0.6
local lastKnownPos, unseenTime = nil, 0
local patrolPause, scanTime, scanYaw = 0, nil, nil
local burstLeft, burstCooldown, shotTimer, aimTimer = 0, 0.4, 0, 0
local combatMovePos, combatMoveT, repositionTimer = nil, 0, 1.0
local strafeSign = math.random() < 0.5 and -1 or 1
local staggerTimer, shootAnimT, deathAnimStarted = 0, 0, false
local eyeH, aiRadius = 1.55, AiCfg.Radius
local combatTarget, skirmishTimer, skirmishLimit, npcTruceTimer = nil, 0, 14.0, 0

local function anim(name, loop, fade, restart)
    if not CLIPS[name] then return false end
    if curAnim == name and not restart then return true end
    local ok = entity:play_animation(CLIPS[name], fade or 0.18, loop ~= false)
    if ok then curAnim = name; return true end
    return false
end

local function setState(next)
    if state ~= next then
        state = next
        if nav then nav:resetPath() end
        local e = State.enemies[tostring(entity:GetId())]
        if e then e.state = next end
    end
end

local function face(point)
    local d = point - entity:GetWorldPosition()
    if d.x ~= 0 or d.z ~= 0 then
        entity:SetWorldRotation(Quaternion.YawPitchRoll(math.atan(-d.x, -d.z) + AiCfg.ModelYaw, 0, 0))
    end
end

-- Entity forward is negated because the mannequin mesh faces +Z while engine forward is -Z.
local function facingDir()
    local f = entity:Forward()
    return Vector3.new(-f.x, -f.y, -f.z)
end

local function clearCombatMove()
    combatMovePos, combatMoveT = nil, 0
end

local function startInvestigate(point, timeout)
    investigatePos = Vector3.new(point.x, entity:GetWorldPosition().y, point.z)
    scanTime = nil
    investigateTimeout = timeout or Util.randRange(8.0, 11.0)
    setState("investigate")
end

local function enterEngage()
    if state == "engage" then return end
    setState("engage")
    aimTimer = Util.randRange(0.14, 0.28)
    burstCooldown, shotTimer, unseenTime, skirmishTimer = 0.05, 0, 0, 0
    skirmishLimit = Util.randRange(AiCfg.SkirmishLimitMin, AiCfg.SkirmishLimitMax)
    clearCombatMove()
    repositionTimer = Util.randRange(0.5, 1.3)
    State.emitNoise(entity:GetWorldPosition(), 12, "enemy")
end

local function chooseCombatMove(pos, targetPos, dist)
    local toPlayer = Vector3.new(targetPos.x - pos.x, 0, targetPos.z - pos.z)
    if toPlayer:LengthSquared() < 1e-5 then return nil end
    toPlayer = toPlayer:Normalized()

    local radial = 0
    if cfg.archetype == "storm" then
        radial = dist > cfg.preferredMax and 1.0 or 0.15
    elseif cfg.archetype == "marksman" then
        radial = dist < cfg.preferredMin and -1.0 or (dist > cfg.preferredMax and 0.55 or 0.0)
    else
        if dist > cfg.preferredMax then radial = 0.82
        elseif dist < cfg.preferredMin then radial = -0.78
        else radial = (math.random() - 0.5) * 0.45 end
    end
    if cfg.archetype == "scav" and hp < cfg.hp * 0.42 then radial = radial - 0.45 end

    for _ = 1, 5 do
        local perp = Vector3.new(-toPlayer.z, 0, toPlayer.x) * strafeSign
        local strafeWeight = Util.randRange(0.65, 1.25)
        if cfg.archetype == "raider" then strafeWeight = strafeWeight + 0.25 end
        if cfg.archetype == "scav" then strafeWeight = strafeWeight * Util.randRange(0.75, 1.5) end
        local dir = toPlayer * radial + perp * strafeWeight
        if dir:LengthSquared() > 1e-5 then
            dir = dir:Normalized()
            local stepLen = cfg.repositionDist * Util.randRange(0.75, 1.25)
            if not Util.wallProbe(entity, pos, dir, stepLen + aiRadius + AiCfg.Skin, aiRadius, AiCfg.WallProbes) then
                return Vector3.new(pos.x + dir.x * stepLen, pos.y, pos.z + dir.z * stepLen)
            end
        end
        strafeSign = -strafeSign
    end
    return nil
end

local function enemySpread(dist, moving, suppressing)
    local spread = cfg.spreadDeg * (0.72 + math.min(1.15, dist / math.max(1, cfg.engageRange)) * 0.36)
    if State.playerSprinting then spread = spread * 1.25
    elseif (State.playerSpeed or 0) > 0.7 then spread = spread * 1.12 end
    if moving then spread = spread * 1.18 end
    if suppressing then spread = spread * 1.35 end
    if dist < 6.0 then spread = spread * 0.70 end
    return spread
end

local function fireOnce(targetPoint, moving, suppressing, dist)
    local pos = entity:GetWorldPosition()
    local fwd = facingDir()
    local chest = pos + Vector3.new(0, 1.35 * (cfg.scale or 1.0), 0)
    local aim = targetPoint - chest
    if aim:LengthSquared() < 1e-5 then return end
    local targetEnt = (combatTarget and combatTarget.entity) or player
    local isNpcTarget = combatTarget ~= nil and combatTarget.kind == "npc"
    if not suppressing then
        local ignoreList = { entity }
        if Util.validEntity(targetEnt) then ignoreList[2] = targetEnt end
        if select(1, Physics.Linecast(chest, targetPoint, { ignore = ignoreList, ignoreDescendants = true })) then return end
    end
    aim = aim:Normalized()
    local muzzle = chest + aim * 0.38
    Combat.fireVolley({
        origin = muzzle,
        dir = aim,
        speed = cfg.projectileSpeed,
        damage = cfg.damage,
        owner = entity,
        hostile = true,
        faction = cfg.faction,
        targetPlayer = not isNpcTarget,
        pellets = cfg.pellets or 1,
        spreadDeg = enemySpread(dist, moving, suppressing) + (isNpcTarget and AiCfg.NpcToNpcSpreadDeg or 0),
        maxRange = cfg.sightRange * 1.8 + 20,
        tracerTint = cfg.tracer,
        tracerRadius = cfg.archetype == "marksman" and 0.042 or 0.034,
        tracerRate = cfg.archetype == "marksman" and 520 or 390,
        heavy = (cfg.pellets or 1) > 1,
    })
    Combat.muzzleFlash(muzzle, fwd, cfg.tracer, cfg.archetype == "storm" and 4.2 or 3.1)
    Audio.PlayAt("game/audio/shot_generic.wav", pos, { minDistance = 4, maxDistance = 115, volume = cfg.archetype == "marksman" and 1.0 or 0.88 })
    State.emitNoise(pos, math.min(26, cfg.noiseRadius or 22), "enemy")
    shootAnimT = math.max(0.12, cfg.shotInterval * 0.7)
    anim("shoot", false, 0.07, true)
end

local function updateEngage(dt, pos, targetPos, seen)
    local focusPos = seen and targetPos or (lastKnownPos or targetPos)
    local focusDist = Vector3.new(focusPos.x - pos.x, 0, focusPos.z - pos.z):Length()
    face(focusPos)

    if seen then unseenTime, lastKnownPos = 0, Util.vcopy(targetPos)
    else unseenTime = unseenTime + dt end

    if combatTarget and combatTarget.kind == "npc" then
        skirmishTimer = skirmishTimer + dt
        if skirmishTimer >= skirmishLimit then
            combatTarget, skirmishTimer = nil, 0
            npcTruceTimer = Util.randRange(15.0, 24.0)
            clearCombatMove()
            burstLeft = 0
            startInvestigate(home, 7.0)
            return
        end
    end

    if not seen and unseenTime > cfg.lossTime then
        clearCombatMove()
        burstLeft = 0
        local wasNpc = combatTarget and combatTarget.kind == "npc"
        combatTarget, skirmishTimer = nil, 0
        startInvestigate(wasNpc and home or (lastKnownPos or targetPos), wasNpc and 7.0 or Util.randRange(7.0, 9.5))
        return
    end

    local moving = false
    if combatMovePos then
        combatMoveT = combatMoveT - dt
        local arrived, stuck = nav:stepTowards(combatMovePos, cfg.runSpeed, dt, face)
        if seen then face(focusPos) end
        moving = not arrived and nav.moving
        if arrived or stuck or combatMoveT <= 0 then
            clearCombatMove()
            repositionTimer = Util.randRange(cfg.repositionMin, cfg.repositionMax)
        end
    else
        repositionTimer = repositionTimer - dt
        local outOfRange = focusDist > cfg.preferredMax or focusDist < cfg.preferredMin
        local mustMove = cfg.archetype == "storm" and focusDist > cfg.preferredMax
        if (repositionTimer <= 0 and (outOfRange or not seen or math.random() < 0.75)) or (mustMove and repositionTimer <= 0.25) then
            local candidate = chooseCombatMove(pos, focusPos, focusDist)
            if candidate then combatMovePos, combatMoveT = candidate, 2.8
            else repositionTimer = Util.randRange(cfg.repositionMin, cfg.repositionMax) end
        end
    end

    local suppressing, targetPoint = false, nil
    local aimY = (combatTarget and combatTarget.kind == "npc") and 1.15 or (State.playerCrouched and -0.18 or 0.15)
    if seen then
        targetPoint = targetPos + Vector3.new(0, aimY, 0)
    elseif lastKnownPos and unseenTime < (cfg.suppressTime or 0) then
        suppressing = true
        targetPoint = lastKnownPos + Vector3.new(0, aimY, 0)
    end

    if targetPoint and (not moving or cfg.fireWhileMoving) then
        if aimTimer > 0 then
            aimTimer = aimTimer - dt
        else
            if burstLeft <= 0 then
                burstCooldown = burstCooldown - dt
                if burstCooldown <= 0 then
                    burstLeft = math.random(cfg.burstMin, cfg.burstMax)
                    shotTimer = 0
                end
            end
            if burstLeft > 0 then
                shotTimer = shotTimer - dt
                if shotTimer <= 0 then
                    fireOnce(targetPoint, moving, suppressing, focusDist)
                    burstLeft = burstLeft - 1
                    shotTimer = cfg.shotInterval
                    if burstLeft <= 0 then burstCooldown = Util.randRange(cfg.cooldownMin, cfg.cooldownMax) end
                end
            end
        end
    end

    if shootAnimT <= 0 and staggerTimer <= 0 then
        anim(moving and (cfg.archetype == "storm" and "sprint" or "run") or "aim", true, moving and 0.18 or 0.16)
    end
end

local function die()
    hp = 0
    State.enemies[tostring(entity:GetId())] = nil
    setState("dead")
    deathAnimStarted = anim("death", false, 0.08, true)
    Audio.PlayAt("game/audio/death.wav", entity:GetWorldPosition(), { minDistance = 3, maxDistance = 42 })
    pcall(function()
        local c = entity:GetComponent("Collider")
        if c then c.isTrigger = true; entity:SetComponent("Collider", c) end
    end)
    State.registerContainer(tostring(entity:GetId()), {
        items = Enemies.rollCorpseLoot(cfg.archetype, cfg.difficulty),
        type = "corpse",
        name = "Труп: " .. cfg.displayName .. " [" .. (cfg.factionName or "") .. "]",
        entity = entity,
        corpse = true,
    })
end

function TakeDamage(amount, hitPoint, direction, headshot, attackerEntity, attackerFaction)
    if state == "dead" then return end
    local final = tonumber(amount) or 0
    local fromNpc = type(attackerFaction) == "string" and attackerFaction ~= "" and attackerFaction ~= "player"

    if fromNpc and Perception.shouldAvoidNpcKill(cfg.faction, hp, cfg.hp, final) then
        hp = math.max(hp, math.ceil(cfg.hp * 0.22))
        local e = State.enemies[tostring(entity:GetId())]
        if e then e.hp = hp end
        npcTruceTimer = Util.randRange(18.0, 26.0)
        combatTarget, skirmishTimer, burstLeft = nil, 0, 0
        clearCombatMove()
        startInvestigate(home, 7.0)
        return
    end

    hp = hp - final
    local e = State.enemies[tostring(entity:GetId())]
    if e then e.hp = hp end
    if hp <= 0 then die(); return end

    if final >= 12 or headshot or math.random() < 0.55 then
        staggerTimer = math.max(staggerTimer, cfg.stagger * (headshot and 1.55 or 1.0))
        anim(headshot and "hit_head" or "hit_chest", false, 0.06, true)
    end

    if fromNpc then
        if hp < cfg.hp * 0.35 and (not combatTarget or combatTarget.kind ~= "player") then
            npcTruceTimer = Util.randRange(14.0, 22.0)
            combatTarget, skirmishTimer, burstLeft = nil, 0, 0
            clearCombatMove()
            startInvestigate(home, 7.0)
            return
        end
        if Util.validEntity(attackerEntity) and (not combatTarget or combatTarget.kind ~= "player") then
            combatTarget = { kind = "npc", entity = attackerEntity, key = tostring(attackerEntity:GetId()), faction = attackerFaction }
            lastKnownPos = Util.vcopy(attackerEntity:GetWorldPosition())
            enterEngage()
        end
        return
    end

    awareness = 1.0
    if Util.validEntity(player) then
        combatTarget = { kind = "player", entity = player, key = "player", faction = "player" }
        lastKnownPos = Util.vcopy(player:GetWorldPosition())
        enterEngage()
    end
end

function OnStart()
    local factionProp = (type(Properties.faction) == "string" and Properties.faction ~= "") and Properties.faction or nil
    cfg = Enemies.config(Properties.archetype, Properties.difficulty, true, factionProp)
    if tonumber(Properties.hp) and Properties.hp > 0 then cfg.hp = Properties.hp end
    if tonumber(Properties.damage) and Properties.damage > 0 then cfg.damage = Properties.damage end
    if tonumber(Properties.walkSpeed) and Properties.walkSpeed > 0 then cfg.walkSpeed = Properties.walkSpeed end
    if tonumber(Properties.runSpeed) and Properties.runSpeed > 0 then cfg.runSpeed = Properties.runSpeed end
    hp = cfg.hp
    reactionTime = Util.randRange(cfg.reactionMin, cfg.reactionMax)
    eyeH = (tonumber(Properties.eyeH) or 1.55) * (cfg.scale or 1.0)
    aiRadius = AiCfg.Radius * (cfg.scale or 1.0)
    nav = AiNav.new(entity, Properties.heightOffset, aiRadius)

    pcall(function()
        entity:SetScale(Vector3.new(cfg.scale, cfg.scale, cfg.scale))
        local col = entity:GetComponent("Collider")
        if col then
            col.radius = 0.35 * cfg.scale
            col.halfHeight = 0.55 * cfg.scale
            col.center = Vector3.new(0, 0.9 * cfg.scale, 0)
            entity:SetComponent("Collider", col)
        end
    end)

    State.registerEnemy(tostring(entity:GetId()), {
        entity = entity, hp = hp, maxHp = hp, archetype = cfg.archetype,
        faction = cfg.faction, factionName = cfg.factionName, scale = cfg.scale,
        difficulty = cfg.difficulty, state = "patrol", awareness = 0, targetIsPlayer = false,
    })

    local sp = entity:GetWorldPosition()
    sp = Vector3.new(sp.x, nav:snapGroundY(sp.x, sp.y, sp.z), sp.z)
    if not nav:isSpawnClear(sp) then
        for _, rad in ipairs({ 1.2, 2.2 }) do
            local placed = false
            for a = 0, 7 do
                local ang = a * (math.pi * 0.25)
                local cx, cz = sp.x + math.cos(ang) * rad, sp.z + math.sin(ang) * rad
                local cand = Vector3.new(cx, nav:snapGroundY(cx, sp.y, cz), cz)
                if nav:isSpawnClear(cand) then sp, placed = cand, true; break end
            end
            if placed then break end
        end
    end
    entity:SetWorldPosition(sp)
    home, state, curAnim = sp, "patrol", "idle"
    seeTimer = math.random() * 0.15
    repositionTimer = Util.randRange(cfg.repositionMin, cfg.repositionMax)
end

function OnUpdate(dt)
    if State.paused then return end
    shootAnimT = math.max(0, shootAnimT - dt)
    if state == "dead" then
        if not deathAnimStarted then deathAnimStarted = anim("death", false, 0.08, true) end
        return
    end
    if staggerTimer > 0 then staggerTimer = staggerTimer - dt; return end
    if warmup > 0 then warmup = warmup - 1; return end
    if not Util.validEntity(player) then
        player = Scene.FindByTag("Player")[1]
        if not player then return end
    end

    local playerPos = player:GetWorldPosition()
    local pos = entity:GetWorldPosition()
    local pflat = playerPos - pos
    pflat.y = 0
    local playerDist = pflat:Length()
    npcTruceTimer = math.max(0, npcTruceTimer - dt)

    if combatTarget and combatTarget.kind == "npc" then
        local ce = State.enemies[combatTarget.key]
        if not Util.validEntity(combatTarget.entity) or not ce or (ce.hp or 0) <= 0 then
            combatTarget, skirmishTimer, burstLeft = nil, 0, 0
            clearCombatMove()
            setState("patrol")
        end
    end

    local nextNoiseT, noiseGuess = Perception.sampleNoise(pos, heardNoiseT, state)
    heardNoiseT = nextNoiseT
    if noiseGuess then
        awareness = math.max(awareness, 0.40)
        startInvestigate(noiseGuess, Util.randRange(8.0, 11.0))
    end

    seeTimer = seeTimer - dt
    if seeTimer <= 0 then
        seeTimer = 0.15 + math.random() * 0.035
        local eyeOff = eyeH - Properties.heightOffset
        local fwd = facingDir()
        lastSeenPlayer = Perception.canSeeTarget(entity, eyeOff, fwd, cfg, player, player, playerPos + Vector3.new(0, State.playerCrouched and -0.28 or 0.2, 0))
        if combatTarget and combatTarget.kind == "npc" and Util.validEntity(combatTarget.entity) then
            local npcPos = combatTarget.entity:GetWorldPosition() + Vector3.new(0, 1.0, 0)
            lastSeen = Perception.canSeeTarget(entity, eyeOff, fwd, cfg, player, combatTarget.entity, npcPos, math.min(26, cfg.sightRange))
        else
            lastSeen = lastSeenPlayer
        end
    end

    if lastSeenPlayer then
        local vis = Perception.playerVisibility()
        local closeBoost = 1.0 + math.max(0, (12.0 - playerDist) / 12.0) * 1.8
        local moveBoost = State.playerSprinting and 1.35 or ((State.playerSpeed or 0) > 0.7 and 1.15 or 1.0)
        local distFactor = 1.25 - math.min(1.0, playerDist / math.max(1.0, cfg.sightRange)) * 0.65
        awareness = awareness + dt * closeBoost * moveBoost * vis * distFactor / math.max(0.08, reactionTime)
        if playerDist < 4.0 then awareness = awareness + dt * 2.5 / math.max(0.08, reactionTime) end
        if awareness >= 1.0 then
            if not combatTarget or combatTarget.kind ~= "player" then
                combatTarget = { kind = "player", entity = player, key = "player", faction = "player" }
                lastSeen = true
            end
            enterEngage()
        elseif state == "patrol" and awareness > 0.48 then
            startInvestigate(playerPos, Util.randRange(7.0, 9.5))
        end
    else
        awareness = math.max(0, awareness - dt * (State.playerCrouched and 0.68 or 0.5))
    end

    if npcTruceTimer <= 0 and (not combatTarget or combatTarget.kind ~= "player") and state ~= "engage" then
        local rival = Perception.findRivalNpc(entity, eyeH - Properties.heightOffset, facingDir(), cfg, player, pos, home)
        if rival then
            combatTarget, lastSeen = rival, true
            lastKnownPos = Util.vcopy(rival.entity:GetWorldPosition())
            enterEngage()
        end
    end

    local targetPos, seen = playerPos, lastSeen
    if combatTarget and combatTarget.kind == "npc" and Util.validEntity(combatTarget.entity) then
        targetPos = combatTarget.entity:GetWorldPosition()
    end

    local er = State.enemies[tostring(entity:GetId())]
    if er then
        er.state, er.awareness = state, awareness
        er.targetIsPlayer = (state == "engage" and combatTarget ~= nil and combatTarget.kind == "player") or (awareness >= 0.75 and lastSeenPlayer)
    end

    if state == "engage" then
        updateEngage(dt, pos, targetPos, seen)
    elseif state == "investigate" then
        if investigatePos then
            investigateTimeout = investigateTimeout - dt
            if investigateTimeout <= 0 then
                investigatePos, scanTime, scanYaw = nil, Util.randRange(1.6, 2.6), nil
            end
        end
        if investigatePos then
            local arrived, stuck = nav:stepTowards(investigatePos, cfg.runSpeed, dt, face)
            if shootAnimT <= 0 then anim(nav.moving and "run" or "aim", true, 0.18) end
            if arrived or stuck then
                investigatePos, scanTime, scanYaw = nil, Util.randRange(2.4, 3.8), nil
            end
        elseif scanTime then
            anim("aim", true, 0.18)
            scanTime = scanTime - dt
            if not scanYaw then
                local f = facingDir()
                scanYaw = math.atan(-f.x, -f.z) + AiCfg.ModelYaw
            end
            scanYaw = scanYaw + dt * 1.2
            entity:SetWorldRotation(Quaternion.YawPitchRoll(scanYaw, 0, 0))
            if scanTime <= 0 then scanTime, awareness = nil, 0; setState("patrol") end
        else
            setState("patrol")
        end
    else
        if patrolPause > 0 then
            patrolPause = patrolPause - dt
            anim("idle", true, 0.22)
        else
            if not patrolTarget then
                local a, r = math.random() * math.pi * 2, math.random() * Properties.patrolRadius
                patrolTarget = Vector3.new(home.x + math.cos(a) * r, home.y, home.z + math.sin(a) * r)
            end
            anim("walk", true, 0.22)
            local arrived, stuck = nav:stepTowards(patrolTarget, cfg.walkSpeed, dt, face)
            if arrived or stuck then patrolTarget, patrolPause = nil, Util.randRange(1.2, 3.8) end
        end
    end
end
