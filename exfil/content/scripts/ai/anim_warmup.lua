Properties = {}

local CLIPS = {
    { id = "d99702ab-353f-4fde-9e07-71ca1f8966f0", path = "game/models/Soldier/death01.animation.json" },
    { id = "c726865b-2fd9-4ca0-876b-f467377e56df", path = "game/models/Soldier/hit_chest.animation.json" },
    { id = "bd691972-43ca-4426-8674-8e34de267729", path = "game/models/Soldier/hit_head.animation.json" },
    { id = "9a89991c-b3e0-4858-a7e1-4d9b9aff9c83", path = "game/models/Soldier/pistol_shoot.animation.json" },
    { id = "c73ce50a-0e7e-4eae-8e15-516d37122af9", path = "game/models/Soldier/sprint_loop.animation.json" },
    { id = "ff29053b-26c6-4cbe-bac2-d4f1c86446ad", path = "game/models/Soldier/jog_fwd_loop.animation.json" },
    { id = "bf7fba3a-8c61-4b08-8792-ff0dbd211695", path = "game/models/Soldier/pistol_aim_neutral.animation.json" },
    { id = "842ae129-d27a-4bb5-9204-d1eabc70bf9a", path = "game/models/Soldier/walk_loop.animation.json" },
}

local index = 1
local wait = 0

function OnStart()
    entity:play_animation(CLIPS[index], 0, false)
end

function OnUpdate(dt)
    if index >= #CLIPS then return end
    wait = wait - dt
    if wait > 0 then return end
    local state = entity:animation_state()
    if state and not state.transitioning then
        index = index + 1
        entity:play_animation(CLIPS[index], 0, false)
        wait = 0.08
    end
end
