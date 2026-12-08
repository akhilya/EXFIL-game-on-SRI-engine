local WeaponsCfg = {}

WeaponsCfg.VM_BASE_YAW = math.pi
WeaponsCfg.RANGE_BOUNDS = { minX = 4.9, maxX = 10.7, minZ = -10.8, maxZ = 3.6 }

WeaponsCfg.Rigs = {
    _hands = {
        mesh = "game/models/fp_arms/model.skinned-mesh.json",
        -- Shares fp_ak skeleton/clips because re-exported Blender clips use STEP tangents.
        skeleton = "game/models/fp_ak/model.skeleton.json",
        material = "game/materials/fp_ak.material-instance.json",
        clips = {
            idle = "game/models/fp_ak/idle.animation.json",
            draw = "game/models/fp_ak/draw.animation.json",
            walk = "game/models/fp_ak/walk.animation.json",
            run = "game/models/fp_ak/run.animation.json",
        },
        pos = Vector3.new(0.0, -0.319, -0.107),
        ads = Vector3.new(0.0, -0.319, -0.107),
        yaw = math.pi,
        pitch = 0.0,
        scale = 0.675,
        muzzle = 0.75,
    },
    ak = {
        mesh = "game/models/fp_ak/model.skinned-mesh.json",
        skeleton = "game/models/fp_ak/model.skeleton.json",
        material = "game/materials/fp_ak.material-instance.json",
        clips = {
            idle = "game/models/fp_ak/idle.animation.json",
            draw = "game/models/fp_ak/draw.animation.json",
            walk = "game/models/fp_ak/walk.animation.json",
            run = "game/models/fp_ak/run.animation.json",
            shot = "game/models/fp_ak/shot.animation.json",
            reload = "game/models/fp_ak/reload.animation.json",
            reload_full = "game/models/fp_ak/reload_full.animation.json",
        },
        pos = Vector3.new(0.0, -0.319, -0.107),
        ads = Vector3.new(0.0, -0.319, -0.107),
        yaw = math.pi,
        pitch = 0.0,
        scale = 0.675,
        muzzle = 0.75,
        reloadTime = 2.0,
        reloadFullTime = 2.7,
        reloadSpeed = 1.3,
    },
}

WeaponsCfg.Viewmodels = {
    pm = {
        metal = "game/models/weapons/weapon_pm_metal.obj",
        organic = "game/models/weapons/weapon_pm_organic.obj",
        gloves = "game/models/weapons/weapon_pm_gloves.obj",
        organicMaterial = "game/materials/weapon_polymer.material-instance.json",
        pos = Vector3.new(0.235, -0.215, -0.38),
        ads = Vector3.new(0.0, -0.172, -0.35),
        scale = 0.72,
        muzzle = 0.39,
    },
    smg = {
        metal = "game/models/weapons/weapon_pm_metal.obj",
        organic = "game/models/weapons/weapon_pm_organic.obj",
        gloves = "game/models/weapons/weapon_pm_gloves.obj",
        organicMaterial = "game/materials/weapon_polymer.material-instance.json",
        pos = Vector3.new(0.24, -0.22, -0.40),
        ads = Vector3.new(0.0, -0.175, -0.36),
        scale = 0.82,
        muzzle = 0.44,
    },
    ak = {
        metal = "game/models/weapons/weapon_ak_metal.obj",
        organic = "game/models/weapons/weapon_ak_organic.obj",
        gloves = "game/models/weapons/weapon_ak_gloves.obj",
        organicMaterial = "game/materials/weapon_wood.material-instance.json",
        pos = Vector3.new(0.265, -0.245, -0.50),
        ads = Vector3.new(0.0, -0.185, -0.44),
        scale = 0.58,
        muzzle = 0.69,
    },
    shotgun = {
        metal = "game/models/weapons/weapon_shotgun_metal.obj",
        organic = "game/models/weapons/weapon_shotgun_organic.obj",
        gloves = "game/models/weapons/weapon_shotgun_gloves.obj",
        organicMaterial = "game/materials/weapon_wood.material-instance.json",
        pos = Vector3.new(0.265, -0.242, -0.49),
        ads = Vector3.new(0.0, -0.182, -0.43),
        scale = 0.58,
        muzzle = 0.66,
    },
}
WeaponsCfg.Viewmodels.carbine = WeaponsCfg.Viewmodels.ak

WeaponsCfg.ShotSfx = {
    pm = "game/audio/shot_pm.wav",
    smg = "game/audio/shot_pm.wav",
    shotgun = "game/audio/shot_shotgun.wav",
    ak = "game/audio/shot_ak.wav",
    carbine = "game/audio/shot_ak.wav",
}

WeaponsCfg.Sfx = {
    empty = "game/audio/empty_click.wav",
    reload = "game/audio/reload_click.wav",
    footstepGrass = "game/audio/footstep_grass.wav",
    footstepDirt = "game/audio/footstep_dirt.wav",
    footstepWood = "game/audio/footstep_wood.wav",
    footstepConcrete = "game/audio/footstep_concrete.wav",
    hurt = "game/audio/player_hurt.wav",
    uiOpen = "game/audio/ui/ui_open.wav",
    uiHeal = "game/audio/ui/ui_heal.wav",
    uiEquip = "game/audio/ui/ui_equip.wav",
    door = "game/audio/ui/door_transition.wav",
}

function WeaponsCfg.getRig(weaponId)
    if not weaponId then return WeaponsCfg.Rigs._hands end
    local r = (weaponId == "carbine") and WeaponsCfg.Rigs.ak or WeaponsCfg.Rigs[weaponId]
    if r and r.mesh and r.clips then return r end
    return nil
end

function WeaponsCfg.getVmDef(weaponId)
    if not weaponId then return WeaponsCfg.Rigs._hands end
    return WeaponsCfg.Rigs[weaponId] or WeaponsCfg.Viewmodels[weaponId] or WeaponsCfg.Viewmodels.pm
end

return WeaponsCfg
