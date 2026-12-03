local Particles = {}

function Particles.upTo(d)
    local len = math.sqrt(d.x * d.x + d.y * d.y + d.z * d.z)
    if len < 1e-6 then return Quaternion.Identity() end
    local dy, dx, dz = d.y / len, d.x / len, d.z / len
    local cosA = math.max(-1, math.min(1, dy))
    if cosA > 0.9999 then return Quaternion.Identity() end
    if cosA < -0.9999 then return Quaternion.AxisAngle(Vector3.new(1, 0, 0), math.pi) end
    local ax, ay, az = dz, 0, -dx
    local alen = math.sqrt(ax * ax + az * az)
    if alen < 1e-6 then return Quaternion.Identity() end
    return Quaternion.AxisAngle(Vector3.new(ax / alen, ay, az / alen), math.acos(cosA))
end

-- overrides: rate, zeroAfter, killAfter, seed, tint
function Particles.burst(effect, pos, dir, overrides)
    local o = overrides or {}
    local rot = dir and Particles.upTo(dir) or Quaternion.Identity()
    local emitter = {
        appearance = 0,
        maxAlive = 64,
        seed = math.random(1, 100000),
        rate = o.rate or 240,
        lifetime = 1.0,
        speed = 1.0,
        radius = 0.1,
        spread = 0.5,
        tint = o.tint or Vector3.new(1, 1, 1),
        effect = effect,
        overrideEmission = false,
    }
    local ok, handle = pcall(function()
        return Scene.Spawn("fx_burst", {
            position = pos,
            rotation = rot,
            components = {
                ParticleEmitter = emitter,
                Script = {
                    script = "game/scripts/particles/burst.lua",
                    enabled = true,
                    properties = {
                        rateZeroAfter = o.zeroAfter or 0.07,
                        killAfter = o.killAfter or 2.5,
                    },
                },
            },
        })
    end)
    if not ok then Log.warning("[FX] burst spawn failed: " .. tostring(handle)) end
    return ok and handle or nil
end

return Particles
