Properties = {
    rateZeroAfter = 0.08,
    killAfter = 2.5,
}

local t = 0
local zeroed = false

function OnUpdate(dt)
    t = t + dt
    local zeroAt = tonumber(Properties.rateZeroAfter) or 0.08
    local killAt = tonumber(Properties.killAfter) or 2.5
    if not zeroed and t >= zeroAt then
        zeroed = true
        pcall(function()
            local c = entity:GetComponent("ParticleEmitter")
            if c then
                c.rate = 0
                entity:SetComponent("ParticleEmitter", c)
            end
        end)
    end
    if t >= killAt then
        pcall(function() Scene.Destroy(entity) end)
    end
end
