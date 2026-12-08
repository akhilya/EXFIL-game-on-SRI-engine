Properties = {
    mode = "raid",
    startYawDeg = 0,
    walkSpeed = 4.5,
    sprintSpeed = 7.0,
    crouchSpeed = 2.05,
    mouseSensitivity = 0.0022,
    keyLookSpeed = 2.2,
    eyeHeight = 0.7,
    radius = 0.35,
    halfHeight = 0.9,
    gravity = 18.0,
    jumpSpeed = 6.5,
    skin = 0.03,
}

local State = require("shared.gamestate")
local Items = require("shared.items")
local Util = require("shared.util")
local Viewmodel = require("shared.player.viewmodel")
local Weapons = require("shared.player.weapons")
local Interact = require("shared.player.interact")

local yaw, pitch, velY = 0.0, 0.0, 0.0
local grounded, wasGrounded, fallImpact, airTime = false, false, 0.0, 0.0
local stepTimer, warmupFrames = 0.1, 0
local fireCommand, jumpCommand, interactCommand, reloadCommand = false, false, false, false
local bobPhase, breathPhase, stillness, bobAmp = 0.0, 0.0, 0.0, 0.0
local fovCurrent, rollCurrent, landDip, landVel, crouchLerp = 1.2217, 0.0, 0.0, 0.0, 0.0
local aimLerp, lastFovApplied = 0.0, nil
local eye, eyeBasePos, controls = nil, nil, nil
local hubMode = false
local lastFwd = Vector3.new(0, 0, -1)
local lastRight = Vector3.new(1, 0, 0)
local lastFaultLogT = -10.0

local vm = Viewmodel.new()
local weapons = Weapons.new()
local interact = Interact.new()

local WALL_PROBES = nil

local function getEyeBasis(pos)
    local fallbackOrigin = pos + Vector3.new(0, Properties.eyeHeight, 0)
    local fallbackDir = Vector3.new(lastFwd.x * math.cos(pitch), math.sin(pitch), lastFwd.z * math.cos(pitch))
    if fallbackDir:LengthSquared() > 1e-6 then fallbackDir = fallbackDir:Normalized() end
    if eye then
        local ok, o, f = pcall(function()
            if not eye:IsValid() then return nil, nil end
            return eye:GetWorldPosition(), eye:Forward()
        end)
        if ok and o and f then return o, f end
        eye = nil
    end
    return fallbackOrigin, fallbackDir
end

function TakeDamage(amount, direction, sourcePos)
    local ok, err = pcall(function()
        local final = tonumber(amount) or 0
        local armorId = State.equipment and State.equipment.armor
        local armor = armorId and Items[armorId] or nil
        if armor and armor.absorb then final = final * (1 - armor.absorb) end
        if final > 0 then
            Audio.Play2D("game/audio/hit_player.wav")
            State.combatTimer = math.max(State.combatTimer or 0, 8.0)
            local src = sourcePos
            if (not src or not src.x) and direction and Util.validEntity(entity) then
                src = entity:GetWorldPosition() - direction * 20.0
            end
            if src and State.addDamageIndicator then State.addDamageIndicator(src) end
        end
        State.health = math.max(0, State.health - final)
        State.extractChannel = nil
        State.lastDamageDirection = direction
        State.notifyUiChanged()
    end)
    if not ok then Log.warning("[PLAYER] TakeDamage error: " .. tostring(err)) end
end

function OnStart()
    State.mode = Properties.mode or "raid"
    State.playerEntity = entity
    hubMode = State.mode == "hub"
    yaw = math.rad(Properties.startYawDeg or 0)
    WALL_PROBES = {
        { h = -Properties.halfHeight + 0.2, side = 0.0 },
        { h = -Properties.halfHeight + 0.2, side = -0.7 },
        { h = -Properties.halfHeight + 0.2, side = 0.7 },
        { h = 0.0, side = 0.0 },
        { h = 0.0, side = -0.7 },
        { h = 0.0, side = 0.7 },
        { h = Properties.halfHeight - 0.2, side = 0.0 },
        { h = Properties.halfHeight - 0.2, side = -0.7 },
        { h = Properties.halfHeight - 0.2, side = 0.7 },
    }
    controls = Input.GetContext("Gameplay")
    if controls then
        controls:BindAxis2D("Move", PhysicalKey.W, Vector2.new(0, 1))
        controls:BindAxis2D("Move", PhysicalKey.S, Vector2.new(0, -1))
        controls:BindAxis2D("Move", PhysicalKey.A, Vector2.new(-1, 0))
        controls:BindAxis2D("Move", PhysicalKey.D, Vector2.new(1, 0))
        controls:BindAxis2D("Look", PhysicalKey.Right, Vector2.new(1, 0))
        controls:BindAxis2D("Look", PhysicalKey.Left, Vector2.new(-1, 0))
        controls:BindAxis2D("Look", PhysicalKey.Up, Vector2.new(0, 1))
        controls:BindAxis2D("Look", PhysicalKey.Down, Vector2.new(0, -1))
        controls:BindAction("Jump", PhysicalKey.Space)
        controls:BindAction("Sprint", PhysicalKey.LeftShift)
        controls:BindAction("Crouch", PhysicalKey.LeftControl)
        controls:BindAction("Crouch", PhysicalKey.C)
        controls:BindMouseAction("Fire", MouseButton.Left)
        controls:BindMouseAction("Aim", MouseButton.Right)
        controls:BindAction("Interact", PhysicalKey.E)
        controls:BindAction("Reload", PhysicalKey.R)
        controls:BindAction("Weapon1", PhysicalKey.Num1)
        controls:BindAction("Weapon2", PhysicalKey.Num2)
        controls:BindAction("WeaponHolster", PhysicalKey.Num3)
        controls:Capture(0, true, true)
        Physics.SyncQueries()
        warmupFrames = 5
    end
    Input.SetCursorMode(CursorMode.Locked)
    for _, child in ipairs(entity:GetChildren()) do
        if child:GetName() == "Eye" then eye = child end
    end
    vm:spawn(eye, State.weapon and State.weapon.id or nil)
    if hubMode then
        State.lastBannerZone = nil
        State.pendingBanner = { title = "УБЕЖИЩЕ", sub = "БАЗА ВЫЖИВШЕГО", kind = "level", force = true }
    end
end

local function updateCameraAndEye(dt, md)
    if Input.GetCursorMode() == CursorMode.Locked and not State.uiOpen then
        local sens = State.settings and State.settings.sensitivity or 1.0
        yaw = yaw - md.x * Properties.mouseSensitivity * sens
        pitch = pitch - md.y * Properties.mouseSensitivity
        local look = Input.Axis2D("Look")
        if look and look:LengthSquared() > 0 then
            local rate = Properties.keyLookSpeed * sens
            yaw = yaw - look.x * rate * dt
            pitch = pitch + look.y * rate * dt
        end
    end
    local limit = math.rad(85)
    pitch = Util.clamp(pitch, -limit, limit)
    entity:SetWorldRotation(Quaternion.YawPitchRoll(yaw, 0, 0))

    if eye and not Util.validEntity(eye) then eye = nil end
    if not eye then
        for _, child in ipairs(entity:GetChildren()) do
            if child:GetName() == "Eye" then eye = child end
        end
    end
    State.eye = eye
    State.camFov = fovCurrent
    if not eye then return end

    if not eyeBasePos then
        local okPos, basePos = pcall(function() return eye:GetPosition() end)
        if okPos and basePos then eyeBasePos = basePos end
    end
    local shk = State.shake or 0
    local sp, sr = 0, 0
    if shk > 0.003 then
        sp = (math.random() * 2 - 1) * shk * 0.045
        sr = (math.random() * 2 - 1) * shk * 0.08
        State.shake = shk * math.max(0, 1 - dt * 4.2)
    else
        State.shake = 0
    end
    local okEye = pcall(function()
        eye:SetRotation(Quaternion.YawPitchRoll(weapons.recoilYaw, pitch + weapons.recoilPitch + sp, rollCurrent + sr))
    end)
    -- Camera basis is forwarded to composite shader for procedural skybox orientation.
    local okBasis = pcall(function()
        local f = eye:Forward()
        local r = eye:Right()
        State.camF = { f.x, f.y, f.z }
        State.camR = { r.x, r.y, r.z }
        State.camU = { r.y * f.z - r.z * f.y, r.z * f.x - r.x * f.z, r.x * f.y - r.y * f.x }
    end)
    if not okEye or not okBasis then eye = nil end
end

local function updateVerticalPhysics(dt, pos, uiOpen)
    velY = velY - Properties.gravity * dt
    local dy = velY * dt
    local stickDown = (wasGrounded and velY <= 0) and 0.35 or 0.0
    local downHit = select(1, Physics.Raycast(pos, Vector3.new(0, -1, 0),
        Properties.halfHeight + Properties.skin + math.max(0, -dy) + stickDown,
        { ignore = { entity }, ignoreDescendants = true }))
    grounded = false
    if dy <= 0 and downHit then
        local floorY = pos.y - downHit.distance + Properties.halfHeight
        local stepUp = floorY - pos.y
        if stepUp <= 0.45 and (pos.y + dy <= floorY + 0.001 or (wasGrounded and stepUp >= -0.35)) then
            pos.y = floorY
            dy = 0
            fallImpact = velY
            velY = 0
            grounded = true
        end
    end
    if (not uiOpen) and (Input.Pressed("Jump") or jumpCommand) and grounded then
        jumpCommand = false
        velY = Properties.jumpSpeed
        dy = velY * dt
        grounded = false
    end
    if dy > 0 then
        local upHit = select(1, Physics.Raycast(pos, Vector3.new(0, 1, 0),
            Properties.halfHeight + Properties.skin + dy,
            { ignore = { entity }, ignoreDescendants = true }))
        if upHit then
            local ceilY = pos.y + upHit.distance - Properties.halfHeight
            if pos.y + dy > ceilY then
                dy = math.max(0, ceilY - pos.y)
                velY = 0
            end
        end
    end
    pos.y = pos.y + dy
    return pos, downHit
end

local function updateCameraFeelAndVm(dt, md, axis, wish, speed, crouched, uiOpen)
    airTime = grounded and 0.0 or (airTime + dt)
    local effectiveGrounded = grounded or airTime < 0.18
    local hSpeed = effectiveGrounded and (math.min(1, wish:Length()) * speed) or 0
    local sprinting = (not uiOpen) and Input.Down("Sprint") and not crouched and hSpeed > 4.0
    State.playerSpeed = hSpeed
    State.playerSprinting = sprinting
    if sprinting and State.medUse then State.medUse = nil end

    if effectiveGrounded and hSpeed > 0.4 then
        bobPhase = bobPhase + dt * (4.6 + hSpeed * 1.05)
    end
    local targetAmp = (effectiveGrounded and hSpeed > 0.4) and ((sprinting and 0.058 or 0.034) * (crouched and 0.55 or 1.0)) or 0
    bobAmp = bobAmp + (targetAmp - bobAmp) * math.min(1, dt * 10.0)
    local bobY = math.sin(bobPhase * 2.0) * bobAmp * 0.55
    local bobX = math.cos(bobPhase) * bobAmp * 0.8

    stillness = (effectiveGrounded and hSpeed < 0.4) and math.min(1, stillness + dt * 0.85) or math.max(0, stillness - dt * 3.5)
    breathPhase = breathPhase + dt * (2 * math.pi / 4.4)
    local breathY = math.sin(breathPhase) * 0.0085 * stillness * (1.0 - aimLerp * 0.6)
    local breathRoll = math.sin(breathPhase * 0.5) * 0.0016 * stillness

    if grounded and not wasGrounded and fallImpact < -2.5 then
        State.shake = math.min(1.2, (State.shake or 0) + math.abs(fallImpact) * 0.07)
        landVel = landVel + math.min(0.55 + (-fallImpact) * 0.13, 1.7)
        fallImpact = 0
    end
    wasGrounded = grounded
    local lacc = -110 * landDip - 15 * landVel
    landVel = landVel + lacc * dt
    landDip = landDip + landVel * dt
    if math.abs(landDip) < 0.0005 and math.abs(landVel) < 0.005 then landDip, landVel = 0, 0 end

    local wantAim = (not uiOpen) and Input.Down("Aim") and not weapons.reloading and hSpeed < 6.0
    aimLerp = aimLerp + ((wantAim and 1 or 0) - aimLerp) * math.min(1, dt * 11)
    if aimLerp < 0.01 then aimLerp = 0 end

    local fovTarget = (sprinting and 1.33 or 1.2217) * (State.settings and State.settings.fov or 1.0)
    if crouched then fovTarget = fovTarget * 1.045 end
    fovTarget = fovTarget * (1.0 - aimLerp * 0.26)
    fovCurrent = fovCurrent + (fovTarget - fovCurrent) * math.min(1, dt * 6.5)
    weapons:decayRecoil(dt)
    local fov = fovCurrent + weapons.fovKick
    if eye and math.abs(fov - (lastFovApplied or 0)) > 0.0008 then
        lastFovApplied = fov
        pcall(function() eye:SetComponent("Camera", { fovY = fov, nearPlane = 0.08, farPlane = 300.0 }) end)
    end

    rollCurrent = rollCurrent + (-axis.x * 0.021 + bobX * 0.1 + breathRoll - rollCurrent) * math.min(1, dt * 9)
    crouchLerp = crouchLerp + ((crouched and 1 or 0) - crouchLerp) * math.min(1, dt * 10.5)
    if crouchLerp < 0.01 then crouchLerp = 0 end
    if eye and eyeBasePos then
        local ep = eyeBasePos + Vector3.new(bobX, bobY + breathY - landDip - crouchLerp * 0.38, 0)
        pcall(function() eye:SetPosition(ep) end)
    end

    local activeId = State.weapon and State.weapon.id or nil
    vm:sync(eye, activeId)
    vm:update(dt, md, hSpeed, sprinting, aimLerp, bobX, bobY, weapons.reloading, weapons.reloadT, weapons.reloadDuration, activeId, State.raidTime)
end

local function updateFootsteps(dt, pos, axis, crouched, downHit)
    local moving = (math.abs(axis.x) + math.abs(axis.y)) > 0.1
    if not (moving and grounded) then
        stepTimer = 0.1
        return
    end
    stepTimer = stepTimer - dt
    if stepTimer > 0 then return end
    stepTimer = crouched and 0.62 or ((Input.Down("Sprint") and not crouched) and 0.32 or 0.44)
    local surf = nil
    local n = (downHit and Util.safeEntityName(downHit.entity)) or ""
    if n ~= "" then
        if n:sub(1, 3) == "Int" then surf = "wood"
        elseif not (n:sub(1, 6) == "Ground" or n:sub(1, 7) == "Terrain") then surf = "concrete" end
    end
    local pool = surf and (surf .. "_") or (math.random(2) == 1 and "dirt_" or "grass_")
    Audio.Play2D("game/audio/steps/" .. pool .. math.random(1, 5) .. ".wav", { volume = crouched and 0.13 or 0.35 })
    State.emitNoise(pos, crouched and 1.7 or ((Input.Down("Sprint") and not crouched) and 12 or 5))
end

local function updateImpl(dt)
    if State.paused then return end
    State.raidTime = State.raidTime + dt
    interact:updateBedRest(dt)
    if warmupFrames > 0 then warmupFrames = warmupFrames - 1; return end
    if State.raidEnded then return end

    local md = Input.MouseDelta()
    updateCameraAndEye(dt, md)

    local uiOpen = State.uiOpen == true
    local axis = (not uiOpen) and Input.Axis2D("Move") or Vector2.new(0, 0)
    local fwd, right = lastFwd, lastRight
    local okBasisEnt, ef, er = pcall(function() return Util.flatten(entity:Forward()), Util.flatten(entity:Right()) end)
    if okBasisEnt and ef and er then
        if ef:LengthSquared() > 1e-6 then fwd = ef:Normalized(); lastFwd = fwd end
        if er:LengthSquared() > 1e-6 then right = er:Normalized(); lastRight = right end
    end
    local wish = fwd * axis.y + right * axis.x
    if wish:LengthSquared() > 1 then wish = wish:Normalized() end

    local crouched = (not uiOpen) and Input.Down("Crouch") or false
    local carryWeight = State.playerInventory and State.playerInventory:weight() or 0
    local speed = Properties.walkSpeed
    if carryWeight > 45 then speed = speed * 0.62 end
    if crouched then
        speed = Properties.crouchSpeed or 2.05
    elseif (not uiOpen) and Input.Down("Sprint") and carryWeight <= 30 then
        speed = Properties.sprintSpeed
    end
    State.playerCrouched = crouched
    State.carryWeight = carryWeight

    if State.teleportRequest then
        local tr = State.teleportRequest
        State.teleportRequest = nil
        entity:SetWorldPosition(Vector3.new(tr.x, tr.y, tr.z))
        yaw = tr.yaw or yaw
        pitch, velY = 0, 0.0
    end

    local pos = entity:GetWorldPosition()
    if not uiOpen then
        weapons:handleSwitch(Input.Pressed("Weapon1"), Input.Pressed("Weapon2"), Input.Pressed("WeaponHolster"), vm)
    end

    pos = Util.slideMove(entity, pos, wish * (speed * dt), Properties.radius, Properties.skin, WALL_PROBES)
    weapons:updateRangeZone(hubMode, pos, vm)

    local fireCtx = {
        hubMode = hubMode, uiOpen = uiOpen, entity = entity, pos = pos,
        wish = wish, crouched = crouched, aimLerp = aimLerp,
        lastRight = lastRight, getEyeBasis = getEyeBasis, vm = vm,
        fireCommand = fireCommand, reloadCommand = reloadCommand,
    }
    weapons:updateFireAndReload(dt, fireCtx)
    fireCommand, reloadCommand = fireCtx.fireCommand, fireCtx.reloadCommand

    local downHit
    pos, downHit = updateVerticalPhysics(dt, pos, uiOpen)
    entity:SetWorldPosition(pos)

    updateCameraFeelAndVm(dt, md, axis, wish, speed, crouched, uiOpen)
    interact:updateLookAndStations(dt, hubMode, uiOpen, entity, pos, getEyeBasis)
    interact:updateExtraction(dt, pos, (math.abs(axis.x) + math.abs(axis.y)) > 0.1)

    if (not uiOpen) and (Input.Pressed("Interact") or interactCommand) then
        interactCommand = false
        interact:tryInteract(hubMode, entity, pos, getEyeBasis)
    end
    updateFootsteps(dt, pos, axis, crouched, downHit)
end

function OnUpdate(dt)
    local ok, err = pcall(updateImpl, dt)
    if not ok then
        eye = nil
        local now = State.raidTime or 0
        if now - lastFaultLogT >= 2.0 then
            lastFaultLogT = now
            Log.warning("[PLAYER] OnUpdate recovered from error: " .. tostring(err))
        end
    end
end
