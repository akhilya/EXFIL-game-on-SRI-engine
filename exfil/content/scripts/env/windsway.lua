Properties = {
    amplitude = 1.9,
    speed = 1.0,
    phase = 0.0,
}

local baseRot = nil
local t = 0

function OnStart()
    local ok, r = pcall(function() return entity:GetRotation() end)
    if ok and r then baseRot = r end
    local okp, p = pcall(function() return entity:GetWorldPosition() end)
    if okp and p and (tonumber(Properties.phase) or 0) == 0 then
        t = (p.x * 0.37 + p.z * 0.91) % 6.283
    end
end

function OnUpdate(dt)
    if not baseRot then return end
    t = t + dt * (tonumber(Properties.speed) or 1.0)
    local amp = math.rad(tonumber(Properties.amplitude) or 1.9)
    local gust = 0.45 + 0.55 * (0.5 + 0.5 * math.sin(t * 0.43) * math.sin(t * 0.171 + 1.7))
    local yaww = math.sin(t * 1.13) * amp * gust
    local pitchh = (math.sin(t * 1.71 + 0.9) * 0.7 + math.sin(t * 2.9 + 2.2) * 0.3) * amp * gust
    pcall(function()
        entity:SetRotation(Quaternion.YawPitchRoll(yaww, pitchh, 0) * baseRot)
    end)
end
