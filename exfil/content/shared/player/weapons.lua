local State = require("shared.gamestate")
local Items = require("shared.items")
local Combat = require("shared.combat")
local WeaponsCfg = require("shared.config.weapons")
local Util = require("shared.util")

local Weapons = {}
Weapons.__index = Weapons

function Weapons.new()
    return setmetatable({
        reloading = false,
        reloadDuration = 1.4,
        reloadT = 0.0,
        reloadPending = 0,
        fireCooldown = 0.0,
        dryFireCooldown = 0.0,
        fovKick = 0.0,
        recoilPitch = 0.0,
        recoilYaw = 0.0,
        wasInRange = false,
        savedRangeMag = {},
    }, Weapons)
end

function Weapons:cancelReload(vm)
    self.reloading = false
    self.reloadPending = 0
    if vm then vm:clearPending() end
end

function Weapons:handleSwitch(pressW1, pressW2, pressW3, vm)
    if not (pressW1 or pressW2 or pressW3) or not State.Equipment then return end
    if pressW3 then
        if State.weapon then
            State.Equipment.holster(State)
            pcall(Audio.Play2D, WeaponsCfg.Sfx.uiEquip, { bus = "SFX", volume = 0.55 })
        end
        self:cancelReload(vm)
        return
    end
    local slot = pressW1 and "primary" or "secondary"
    local equippedId = State.equipment and State.equipment[slot]
    if equippedId then
        if State.activeWeaponSlot ~= slot or not State.weapon then
            if State.Equipment.activateSlot(State, slot) then
                pcall(Audio.Play2D, WeaponsCfg.Sfx.uiEquip, { bus = "SFX", volume = 0.55 })
                self:cancelReload(vm)
                self.fireCooldown = math.max(self.fireCooldown, 0.22)
            end
        end
    else
        if State.weapon then
            State.Equipment.holster(State)
            pcall(Audio.Play2D, WeaponsCfg.Sfx.uiEquip, { bus = "SFX", volume = 0.55 })
        end
        self:cancelReload(vm)
    end
end

function Weapons:updateRangeZone(hubMode, pos, vm)
    if not hubMode then
        State.inShootingRange = false
        return
    end
    local inRange = pos.x >= 4.9 and pos.z <= 8.5 and pos.z >= -10.5
    State.inShootingRange = inRange
    if inRange and not self.wasInRange then
        self.wasInRange = true
        State.hubNotice = "Стрельбище: бесконечные патроны"
        State.hubNoticeT = 2.4
        self.savedRangeMag = {}
        for wid, m in pairs(State.weaponMags or {}) do self.savedRangeMag[wid] = m end
        if State.weapon and State.weapon.id then
            self.savedRangeMag[State.weapon.id] = State.weapon.magAmmo
            local wdef = Items[State.weapon.id]
            if wdef and (State.weapon.magAmmo or 0) <= 0 then
                State.weapon.magAmmo = wdef.magSize or 8
            end
        end
    elseif not inRange and self.wasInRange then
        self.wasInRange = false
        self:cancelReload(vm)
        for wid, m in pairs(self.savedRangeMag) do
            if State.weaponMags then State.weaponMags[wid] = m end
            if State.weapon and State.weapon.id == wid then
                State.weapon.magAmmo = m
            end
        end
        self.savedRangeMag = {}
    end
end

function Weapons:decayRecoil(dt)
    self.fovKick = math.max(0, self.fovKick - dt * 0.45)
    self.recoilPitch = self.recoilPitch * math.max(0, 1 - dt * 7.5)
    self.recoilYaw = self.recoilYaw * math.max(0, 1 - dt * 8.5)
end

function Weapons:updateFireAndReload(dt, ctx)
    local hubMode = ctx.hubMode
    local uiOpen = ctx.uiOpen
    local canShoot = (not hubMode) or (State.inShootingRange == true)
    self.fireCooldown = math.max(0, self.fireCooldown - dt)
    self.dryFireCooldown = math.max(0, self.dryFireCooldown - dt)

    local wdef = State.weapon and Items[State.weapon.id] or nil
    if wdef and canShoot and not uiOpen then
        local freshPress = ctx.fireCommand or Input.Pressed("Fire")
        local wantFire = freshPress or (wdef.automatic and Input.Down("Fire"))
        if self.reloading then
            ctx.fireCommand = false
        elseif State.weapon.magAmmo <= 0 then
            ctx.fireCommand = false
            if freshPress and self.dryFireCooldown <= 0 then
                self.dryFireCooldown = 0.30
                Audio.Play2D(WeaponsCfg.Sfx.empty)
            end
        elseif wantFire and self.fireCooldown <= 0 then
            ctx.fireCommand = false
            State.weapon.magAmmo = State.weapon.magAmmo - 1
            self.fireCooldown = 60.0 / math.max(30, wdef.rpm or 300)
            if State.weapon.magAmmo <= 0 then
                self.dryFireCooldown = math.max(self.dryFireCooldown, 0.25)
            end
            self:fireShot(wdef, ctx)
        end
    else
        ctx.fireCommand = false
    end

    if (not uiOpen) and (Input.Pressed("Reload") or ctx.reloadCommand) and not self.reloading then
        ctx.reloadCommand = false
        self:startReload(wdef, hubMode, ctx.vm)
    end

    if self.reloading then
        self.reloadT = self.reloadT + dt
        if self.reloadT >= (self.reloadDuration or 1.4) then
            self.reloading = false
            ctx.vm:clearPending()
            if wdef then
                if not (hubMode and State.inShootingRange) then
                    State.playerInventory:removeAmount(wdef.ammoType, self.reloadPending)
                end
                State.weapon.magAmmo = State.weapon.magAmmo + self.reloadPending
            end
            self.reloadPending = 0
        end
    end
end

function Weapons:fireShot(wdef, ctx)
    local origin, fdir = ctx.getEyeBasis(ctx.pos)
    local movingHeat = math.min(1, ctx.wish:Length())
        * ((Input.Down("Sprint") and not ctx.crouched) and 1.0 or (ctx.crouched and 0.34 or 0.58))
    local baseSpread = wdef.spreadBase or wdef.spread or 1.5
    local moveSpread = wdef.spreadMove or (baseSpread * 1.8)
    local aimSpread = wdef.spreadAim or (baseSpread * 0.45)
    local spreadDeg = Util.lerp(baseSpread, moveSpread, movingHeat)
    spreadDeg = Util.lerp(aimSpread, spreadDeg, 1.0 - ctx.aimLerp)
    if (wdef.pellets or 1) > 1 then spreadDeg = baseSpread end
    if ctx.crouched then spreadDeg = spreadDeg * 0.82 end
    State.spreadDeg = spreadDeg

    local rvec = ctx.lastRight
    local okRv, rv = pcall(function() return Util.flatten(ctx.entity:Right()) end)
    if okRv and rv and rv:LengthSquared() > 1e-6 then rvec = rv:Normalized() end
    local vmdef = WeaponsCfg.getVmDef(State.weapon.id)
    local sideOffset = 0.14 * (1.0 - ctx.aimLerp)
    local muzzlePos = origin + fdir * (vmdef.muzzle or 0.55) + rvec * sideOffset + Vector3.new(0, -0.14 * (1.0 - ctx.aimLerp * 0.45), 0)
    local aimPoint = origin + fdir * 220
    local eyeHit = select(1, Physics.Raycast(origin, fdir, 220, { ignore = { ctx.entity }, ignoreDescendants = true }))
    if eyeHit and eyeHit.point then aimPoint = eyeHit.point end
    local shotDir = aimPoint - muzzlePos
    if shotDir:LengthSquared() < 1e-8 or shotDir:Dot(fdir) < 0.05 then
        shotDir = fdir
    else
        shotDir = shotDir:Normalized()
    end

    Combat.fireVolley({
        origin = muzzlePos,
        dir = shotDir,
        speed = wdef.projectileSpeed or 280,
        damage = wdef.damage or 22,
        owner = ctx.entity,
        hostile = false,
        faction = "player",
        pellets = wdef.pellets or 1,
        spreadDeg = spreadDeg,
        maxRange = 220,
        tracerTint = wdef.tracerTint or { 2.8, 1.8, 0.55 },
        tracerRadius = 0.032,
        tracerRate = 470,
        heavy = (wdef.pellets or 1) > 1,
    })

    local wid = State.weapon.id
    Combat.muzzleFlash(muzzlePos, fdir, { 3.2, 1.8, 0.55 }, wid == "ak" and 4.2 or (wid == "shotgun" and 4.6 or 3.2))
    self.fovKick = math.min(self.fovKick + 0.055, 0.09)
    self.recoilPitch = math.min(0.09, self.recoilPitch + (wdef.recoilPitch or 0.012) * (0.82 + math.random() * 0.36))
    self.recoilYaw = Util.clamp(self.recoilYaw + (math.random() * 2 - 1) * (wdef.recoilYaw or 0.004), -0.035, 0.035)
    ctx.vm:addKick(wid == "shotgun" and 0.75 or (wid == "ak" and 0.38 or 0.48))
    if WeaponsCfg.getRig(wid) then ctx.vm:playOneshot("shot", 0.3, 0.02) end

    State.emitNoise(ctx.entity:GetWorldPosition(), 42, "player")
    local snd = (wid == "pm" or wid == "smg") and "game/audio/shot_pistol.wav" or "game/audio/shot_rifle.wav"
    Audio.Play2D(snd)
end

function Weapons:startReload(wdef, hubMode, vm)
    local ammoType = wdef and wdef.ammoType or nil
    local need = wdef and ((wdef.magSize or 8) - State.weapon.magAmmo) or 0
    if need <= 0 or not ammoType then return end
    local freeRange = hubMode and State.inShootingRange
    local have = freeRange and need or State.playerInventory:countOf(ammoType)
    local take = math.min(need, have)
    if take <= 0 then return end

    self.reloading = true
    self.reloadT = 0.0
    self.reloadPending = take
    local rig = WeaponsCfg.getRig(State.weapon.id)
    if rig then
        local empty = State.weapon.magAmmo <= 0
        local clipName = empty and "reload_full" or "reload"
        self.reloadDuration = empty and (rig.reloadFullTime or 2.7) or (rig.reloadTime or 2.0)
        vm:queueOneshot(clipName, self.reloadDuration, 0.12, rig.reloadSpeed or 1.0)
    else
        self.reloadDuration = 1.4
    end
    Audio.Play2D("game/audio/reload.wav")
end

return Weapons
