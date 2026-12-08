local AiCfg = {}

AiCfg.ModelYaw = math.pi
AiCfg.Radius = 0.35
AiCfg.Skin = 0.05
AiCfg.WarmupFrames = 8
AiCfg.SkirmishLimitMin = 12.0
AiCfg.SkirmishLimitMax = 18.0
AiCfg.MinActiveRatio = 0.65
AiCfg.MinActiveFloor = 3
AiCfg.NpcToNpcDamageScale = 0.25
AiCfg.NpcToNpcSpreadDeg = 3.5

AiCfg.WallProbes = {
    { h = 0.25, side = 0.0 },
    { h = 0.90, side = 0.0 },
    { h = 1.55, side = 0.0 },
    { h = 0.90, side = -0.7 },
    { h = 0.90, side = 0.7 },
}

AiCfg.Clips = {
    idle = { id = "d8495af8-e199-4d04-a028-3db62baf0490", path = "game/models/Soldier/idle_loop.animation.json" },
    walk = { id = "842ae129-d27a-4bb5-9204-d1eabc70bf9a", path = "game/models/Soldier/walk_loop.animation.json" },
    run = { id = "ff29053b-26c6-4cbe-bac2-d4f1c86446ad", path = "game/models/Soldier/jog_fwd_loop.animation.json" },
    sprint = { id = "c73ce50a-0e7e-4eae-8e15-516d37122af9", path = "game/models/Soldier/sprint_loop.animation.json" },
    aim = { id = "bf7fba3a-8c61-4b08-8792-ff0dbd211695", path = "game/models/Soldier/pistol_aim_neutral.animation.json" },
    shoot = { id = "9a89991c-b3e0-4858-a7e1-4d9b9aff9c83", path = "game/models/Soldier/pistol_shoot.animation.json" },
    hit_chest = { id = "c726865b-2fd9-4ca0-876b-f467377e56df", path = "game/models/Soldier/hit_chest.animation.json" },
    hit_head = { id = "bd691972-43ca-4426-8674-8e34de267729", path = "game/models/Soldier/hit_head.animation.json" },
    death = { id = "d99702ab-353f-4fde-9e07-71ca1f8966f0", path = "game/models/Soldier/death01.animation.json" },
}

return AiCfg
