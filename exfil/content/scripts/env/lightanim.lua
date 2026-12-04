Properties = {
    mode = "flicker",
    speed = 7.0,
    depth = 0.3,
    phase = 0.0,
}

local base = nil
local t = 0

local function noise1(x)
    return math.sin(x) * 0.55 + math.sin(x * 1.73 + 1.3) * 0.3 + math.sin(x * 2.41 + 4.1) * 0.15
end

function OnStart()
    local ok, c = pcall(function() return entity:GetComponent("PointLight") end)
    if ok and c then
        base = {
            intensity = c.intensity or 1.0,
            color = c.color,
            range = c.range,
        }
        Log.info("[LIGHTANIM] base " .. tostring(base.intensity) .. " range " .. tostring(base.range) .. " color " .. tostring(base.color))
    else
        Log.warning("[LIGHTANIM] no PointLight on " .. entity:GetName())
    end
end

function OnUpdate(dt)
    if not base then return end
    t = t + dt
    local ph = tonumber(Properties.phase) or 0
    local sp = tonumber(Properties.speed) or 7.0
    local depth = tonumber(Properties.depth) or 0.3
    local scale
    if Properties.mode == "pulse" then
        scale = 1.0 + depth * math.sin(t * sp + ph)
    else
        local n = noise1(t * sp + ph) * 0.5 + 0.5
        scale = 1.0 - depth * (1.0 - n)
        local gate = math.sin(t * 0.77 + ph * 2.1) * math.sin(t * 1.31 + ph)
        if gate > 0.965 then
            scale = scale * 0.25
        end
    end
    pcall(function()
        entity:SetComponent("PointLight", {
            intensity = base.intensity * scale,
            color = base.color,
            range = base.range,
        })
    end)
end
