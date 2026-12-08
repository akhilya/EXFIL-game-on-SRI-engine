local WeaponsCfg = require("shared.config.weapons")
local Util = require("shared.util")

local Viewmodel = {}
Viewmodel.__index = Viewmodel

function Viewmodel.new()
    return setmetatable({
        entity = nil,
        parts = {},
        weaponId = nil,
        basePos = nil,
        yawBase = WeaponsCfg.VM_BASE_YAW,
        animClip = nil,
        oneshot = nil,
        oneshotLeft = 0.0,
        pendingOneshot = nil,
        locomotionHold = 0.0,
        swayX = 0.0,
        swayY = 0.0,
        kick = 0.0,
    }, Viewmodel)
end

function Viewmodel:clearPending()
    self.pendingOneshot = nil
end

function Viewmodel:addKick(amount)
    self.kick = math.min(1.0, self.kick + amount)
end

function Viewmodel:destroy()
    for _, part in ipairs(self.parts) do
        Util.destroyEntity(part)
    end
    self.parts = {}
    self.entity = nil
    self.weaponId = nil
    self.pendingOneshot = nil
end

function Viewmodel:play(name, loop, fade, speed)
    local rig = WeaponsCfg.getRig(self.weaponId == "_hands" and nil or self.weaponId)
    if not (rig and Util.validEntity(self.entity)) then return false end
    local clip = rig.clips[name]
    if not clip then return false end
    pcall(function() self.entity:set_animation_speed(speed or 1.0) end)
    local ok, res = pcall(function() return self.entity:play_animation(clip, fade or 0.1, loop ~= false) end)
    if ok and res then
        self.animClip = name
        return true
    end
    return false
end

function Viewmodel:playOneshot(name, dur, fade, speed)
    if self:play(name, false, fade or 0.06, speed) then
        self.pendingOneshot = nil
        self.oneshot = name
        self.oneshotLeft = dur
        return true
    end
    return false
end

function Viewmodel:queueOneshot(name, dur, fade, speed)
    if self:playOneshot(name, dur, fade, speed) then return true end
    self.oneshot = nil
    self.oneshotLeft = 0.0
    self.pendingOneshot = {
        name = name,
        dur = dur,
        fade = fade or 0.06,
        speed = speed or 1.0,
    }
    return false
end

function Viewmodel:spawn(parent, activeWeaponId)
    if not parent then return end
    self:destroy()
    self.animClip, self.oneshot, self.oneshotLeft = nil, nil, 0.0
    local rig = WeaponsCfg.getRig(activeWeaponId)
    if rig then
        self.yawBase = rig.yaw or 0.0
        local okRig, root = pcall(function()
            return Scene.Spawn("ViewmodelRig", {
                parent = parent,
                position = rig.pos,
                rotation = Quaternion.YawPitchRoll(self.yawBase, rig.pitch or 0, 0),
                scale = Vector3.new(rig.scale, rig.scale, rig.scale),
                components = {
                    SkinnedMeshRenderer = { mesh = rig.mesh, materialInstance = rig.material },
                    Animator = {
                        skeleton = rig.skeleton,
                        clip = rig.clips.idle,
                        speed = 1.0,
                        loop = true,
                        playOnStart = true,
                    },
                },
            })
        end)
        if not (okRig and root) then
            Log.warning("[VM] rig spawn failed " .. tostring(root))
            return
        end
        self.entity = root
        self.weaponId = activeWeaponId or "_hands"
        self.parts[#self.parts + 1] = root
        self.basePos = Util.vcopy(rig.pos)
        self.animClip = "idle"
        self:playOneshot("draw", 0.62, 0.04, 1.4)
        return
    end

    self.yawBase = WeaponsCfg.VM_BASE_YAW
    local def = WeaponsCfg.getVmDef(activeWeaponId)
    if not def then return end
    local okRoot, root = pcall(function()
        return Scene.Spawn("Viewmodel", {
            parent = parent,
            position = def.pos,
            rotation = Quaternion.YawPitchRoll(WeaponsCfg.VM_BASE_YAW, 0, 0),
            scale = Vector3.new(def.scale, def.scale, def.scale),
            components = {
                MeshRenderer = {
                    mesh = def.metal,
                    materialInstance = "game/materials/weapon_metal.material-instance.json",
                },
            },
        })
    end)
    if not (okRoot and root) then
        Log.warning("[VM] root spawn failed " .. tostring(root))
        return
    end
    self.entity = root
    self.weaponId = activeWeaponId or "pm"
    self.parts[#self.parts + 1] = root
    self.basePos = Util.vcopy(def.pos)

    local subParts = {
        { "ViewmodelFurniture", def.organic, def.organicMaterial },
        { "ViewmodelGloves", def.gloves, "game/materials/weapon_polymer.material-instance.json" },
    }
    for _, sp in ipairs(subParts) do
        local okPart, part = pcall(function()
            return Scene.Spawn(sp[1], {
                parent = root,
                position = Vector3.new(0, 0, 0),
                rotation = Quaternion.Identity(),
                scale = Vector3.new(1, 1, 1),
                components = { MeshRenderer = { mesh = sp[2], materialInstance = sp[3] } },
            })
        end)
        if okPart and part then self.parts[#self.parts + 1] = part end
    end
end

function Viewmodel:sync(eye, activeWeaponId)
    local wanted = activeWeaponId or "_hands"
    if eye and wanted ~= self.weaponId then
        self:spawn(eye, activeWeaponId)
    end
end

function Viewmodel:update(dt, md, hSpeed, sprinting, aimLerp, bobX, bobY, reloading, reloadT, reloadDuration, activeWeaponId, timeNow)
    self.kick = self.kick * math.max(0, 1 - dt * 13.0)
    if not self.entity then return end
    if not Util.validEntity(self.entity) then
        self.entity = nil
        return
    end
    if Input.GetCursorMode() == CursorMode.Locked then
        self.swayX = Util.clamp(self.swayX + md.x * 0.0011, -0.055, 0.055)
        self.swayY = Util.clamp(self.swayY + md.y * 0.0011, -0.055, 0.055)
    end
    local decay = math.min(1, dt * 7.5)
    self.swayX = self.swayX - self.swayX * decay
    self.swayY = self.swayY - self.swayY * decay
    if not self.basePos then return end

    local breathe = math.sin((timeNow or 0) * 1.65) * 0.004 * (1.0 - aimLerp * 0.7)
    local bobLagY = bobY * 0.55 * (1.0 - aimLerp * 0.5)
    local bobLagX = bobX * 0.4 * (1.0 - aimLerp * 0.5)
    local vmdef = WeaponsCfg.getVmDef(activeWeaponId)
    local adsPos = vmdef.ads or Vector3.new(0.0, -0.185, -0.46)
    local bx = Util.lerp(self.basePos.x, adsPos.x, aimLerp)
    local by = Util.lerp(self.basePos.y, adsPos.y, aimLerp)
    local bz = Util.lerp(self.basePos.z, adsPos.z, aimLerp)
    local swayScale = 1.0 - aimLerp * 0.62

    local rig = WeaponsCfg.getRig(activeWeaponId)
    local dipY, dipRoll, dipPitch = 0, 0, 0
    if reloading and not rig then
        local rt = math.min(1, reloadT / math.max(0.1, reloadDuration or 1.4))
        local curve = math.sin(math.min(1, rt * 1.15) * math.pi)
        dipY = -0.16 * curve
        dipRoll = 0.55 * curve
        dipPitch = -0.35 * curve
    end

    local vp = Vector3.new(
        bx - self.swayX * 0.55 * swayScale + bobLagX,
        by + self.swayY * 0.45 * swayScale + breathe + bobLagY + dipY,
        bz + self.kick * 0.075
    )
    local rigPitch = (rig and rig.pitch) or 0
    local vr = Quaternion.YawPitchRoll(
        self.yawBase + self.swayX * 2.1 * swayScale,
        self.swayY * 1.7 * swayScale + dipPitch + self.kick * 0.14 + rigPitch,
        self.swayX * 0.9 + dipRoll + self.kick * 0.035
    )
    pcall(function()
        self.entity:SetPosition(vp)
        self.entity:SetRotation(vr)
    end)

    if rig then
        if self.pendingOneshot then
            local p = self.pendingOneshot
            if not self:playOneshot(p.name, math.max(0.25, p.dur), p.fade, p.speed) then
                p.dur = p.dur - dt
                if p.dur <= 0 and not reloading then
                    self.pendingOneshot = nil
                end
            end
        end
        if self.oneshot then
            self.oneshotLeft = self.oneshotLeft - dt
            if self.oneshotLeft <= 0 then
                self.oneshot = nil
                self.animClip = nil
            end
        end
        if not self.oneshot and not self.pendingOneshot and not reloading then
            self.locomotionHold = math.max(0, self.locomotionHold - dt)
            local want = "idle"
            if hSpeed > 0.5 then want = sprinting and "run" or "walk" end
            if self.animClip ~= want and self.locomotionHold <= 0 then
                self:play(want, true, 0.22)
                self.locomotionHold = 0.12
            end
        end
    end
end

return Viewmodel
