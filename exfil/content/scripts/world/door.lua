local State = require("shared.gamestate")

Properties = {
    targetX = 0.0, targetY = 1.0, targetZ = 0.0,
    targetYaw = 0.0,
    destTitle = "",
    destSub = "",
    destKind = "interior",
    promptName = "Дверь",
}

local phase = "idle"
local phaseT = 0.0
local myKey

function OnStart()
    myKey = tostring(entity:GetId())
    State.registerDoor(myKey, entity)
    State.doorMeta = State.doorMeta or {}
    State.doorMeta[myKey] = { prompt = Properties.promptName or "Дверь" }
end

function OnDestroy()
    State.doors[myKey] = nil
    if State.doorMeta then State.doorMeta[myKey] = nil end
end

function OnUpdate(dt)
    if phase == "idle" then
        if State.doorRequest == myKey then
            State.doorRequest = nil
            phase = "blacken"
            phaseT = 0
            State.fadeTarget = 1.0
            pcall(Audio.Play2D, "game/audio/ui/door_transition.wav", { bus = "SFX", volume = 0.72 })
        end
    elseif phase == "blacken" then
        if (State.fadeCur or 0) >= 0.98 then
            State.teleportRequest = {
                x = Properties.targetX, y = Properties.targetY, z = Properties.targetZ,
                yaw = math.rad(Properties.targetYaw),
            }
            if Properties.destTitle and Properties.destTitle ~= "" then
                State.pendingBanner = {
                    title = Properties.destTitle,
                    sub = Properties.destSub or "",
                    kind = Properties.destKind or "interior",
                    force = true,
                }
            end
            phase = "hold"
            phaseT = 0
        end
    elseif phase == "hold" then
        phaseT = phaseT + dt
        if phaseT >= 0.28 then
            State.fadeTarget = 0.0
            phase = "idle"
        end
    end
end
