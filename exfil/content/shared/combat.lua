local State = require("shared.gamestate")
local Particles = require("shared.particles")

local Combat = {
    projectiles = {},
    transients = {},
    maxProjectiles = 96,
}

local function vcopy(v)
    return Vector3.new(v.x, v.y, v.z)
end

local function validEntity(e)
    if not e then return false end
    local ok, res = pcall(function() return e:IsValid() end)
    return ok and res == true
end

local function liveIgnoreList(list)
    local out = {}
    if not list then return out end
    for i = 1, #list do
        local e = list[i]
        if validEntity(e) then out[#out + 1] = e end
    end
    return out
end

local function destroyEntity(e)
    if validEntity(e) then
        local ok, err = pcall(function() Scene.Destroy(e) end)
        if not ok then Log.warning("[COMBAT] destroyEntity failed: " .. tostring(err)) end
    end
end

function Combat.reset()
    for _, p in ipairs(Combat.projectiles) do
        destroyEntity(p.visual)
        destroyEntity(p.beam)
    end
    for _, t in ipairs(Combat.transients) do destroyEntity(t.entity) end
    Combat.projectiles = {}
    Combat.transients = {}
end

local function tintVector(t, fallback)
    if type(t) == "table" then return Vector3.new(t[1] or 1, t[2] or 1, t[3] or 1) end
    if t then return t end
    return fallback or Vector3.new(2.0, 1.2, 0.45)
end

function Combat.muzzleFlash(pos, dir, tint, power)
    local color = tintVector(tint, Vector3.new(3.2, 1.8, 0.55))
    Particles.burst("game/particles/muzzle.particle-effect.json", pos, dir, {
        rate = 900, zeroAfter = 0.025, killAfter = 0.35, tint = color,
    })
    Particles.burst("game/particles/muzzlesmoke.particle-effect.json", pos + dir * 0.08, dir, {
        rate = 120, zeroAfter = 0.08, killAfter = 1.2,
    })
    if (power or 0) >= 4.0 then
        Particles.burst("game/particles/sparks.particle-effect.json", pos + dir * 0.04, dir, {
            rate = 90, zeroAfter = 0.025, killAfter = 0.45, tint = color,
        })
    end
    local ok, light = pcall(function()
        return Scene.Spawn("fx_muzzle_light", {
            position = pos,
            components = {
                PointLight = {
                    color = color,
                    intensity = power or 3.4,
                    range = 5.5,
                },
            },
        })
    end)
    if ok and validEntity(light) then
        Combat.transients[#Combat.transients + 1] = { entity = light, ttl = 0.045 }
    end
end

local function rotationFromZ(dir)
    local z = Vector3.new(0, 0, 1)
    local d = dir
    if d:LengthSquared() < 1e-8 then return Quaternion.Identity() end
    d = d:Normalized()
    local dot = math.max(-1, math.min(1, z:Dot(d)))
    if dot > 0.9999 then return Quaternion.Identity() end
    if dot < -0.9999 then return Quaternion.AxisAngle(Vector3.new(1, 0, 0), math.pi) end
    local axis = z:Cross(d)
    if axis:LengthSquared() < 1e-8 then return Quaternion.Identity() end
    return Quaternion.AxisAngle(axis:Normalized(), math.acos(dot))
end

local function spawnTracerBeam(origin, dir, radius, speed)
    local length = math.max(0.55, math.min(1.45, (speed or 150) * 0.0042))
    local width = math.max(0.012, (radius or 0.034) * 0.42)
    local ok, beam = pcall(function()
        return Scene.Spawn("fx_tracer_beam", {
            position = origin + dir * (length * 0.5),
            rotation = rotationFromZ(dir),
            scale = Vector3.new(width, width, length),
            components = {
                MeshRenderer = {
                    mesh = "engine/primitives/cube/model.obj",
                    materialInstance = "game/materials/tracer_hot.material-instance.json",
                },
            },
        })
    end)
    if not ok then return nil, length end
    return beam, length
end

local function spawnTracerVisual(origin, dir, tint, radius, rate)
    local color = tintVector(tint, Vector3.new(2.2, 1.2, 0.35))
    local ok, visual = pcall(function()
        return Scene.Spawn("fx_projectile", {
            position = origin,
            rotation = Particles.upTo(dir),
            components = {
                ParticleEmitter = {
                    appearance = 3,
                    maxAlive = 40,
                    seed = math.random(1, 100000),
                    rate = rate or 420,
                    lifetime = 0.105,
                    speed = 0.0,
                    radius = radius or 0.035,
                    spread = 0.0,
                    tint = color,
                    effect = "game/particles/tracer.particle-effect.json",
                    overrideEmission = true,
                },
            },
        })
    end)
    if not ok then return nil end
    return visual
end

local function destroyProjectileAt(index)
    local p = Combat.projectiles[index]
    if not p then return end
    destroyEntity(p.visual)
    destroyEntity(p.beam)
    table.remove(Combat.projectiles, index)
end

local function hasTag(ent, tag)
    if not validEntity(ent) then return false end
    local ok, res = pcall(function() return ent:HasTag(tag) end)
    return ok and res == true
end

local function fleshImpact(hit, projectile, enemyData)
    local ent = hit.entity
    local base = ent:GetWorldPosition()
    local point = hit.point or projectile.pos
    local height = point.y - base.y
    local headY = 1.38 * ((enemyData and enemyData.scale) or 1.0)
    local headshot = height >= headY
    local away = hit.normal or Vector3.new(-projectile.dir.x, -projectile.dir.y + 0.25, -projectile.dir.z)
    Particles.burst("game/particles/blood.particle-effect.json", point, away, {
        rate = headshot and 430 or 300,
        zeroAfter = 0.05,
        killAfter = 1.1,
    })
    Audio.PlayAt("game/audio/hit_flesh.wav", point, { minDistance = 2, maxDistance = 34, volume = headshot and 0.9 or 0.65 })
    local damage
    if projectile.faction == "player" then
        damage = projectile.damage * (headshot and 2.0 or 1.0)
        State.hitmarkerT = 0.16
        State.hitmarkerHead = headshot
    else
        damage = projectile.damage * 0.25 * (headshot and 1.2 or 1.0)
    end
    ent:CallScript("TakeDamage", damage, point, projectile.dir, headshot, projectile.owner, projectile.faction)
end

local function surfaceImpact(hit, projectile)
    local point = hit.point or projectile.pos
    local away = hit.normal or Vector3.new(-projectile.dir.x, -projectile.dir.y + 0.35, -projectile.dir.z)
    Particles.burst("game/particles/sparks.particle-effect.json", point, away, {
        rate = projectile.heavy and 650 or 430,
        zeroAfter = 0.04,
        killAfter = 0.8,
    })
    Particles.burst("game/particles/impactdust.particle-effect.json", point, away, {
        rate = projectile.heavy and 300 or 190,
        zeroAfter = 0.06,
        killAfter = 1.35,
    })
    if projectile.heavy then
        Particles.burst("game/particles/shockring.particle-effect.json", point, away, {
            rate = 30, zeroAfter = 0.03, killAfter = 0.65,
        })
    end
    Audio.PlayAt("game/audio/bullet_impact.wav", point, { minDistance = 2, maxDistance = 30, volume = 0.28 })
end

local function processImpact(hit, projectile)
    if not validEntity(hit.entity) then return end
    local key = tostring(hit.entity:GetId())
    local enemyData = State.enemies[key]
    if hasTag(hit.entity, "Player") then
        if projectile.faction ~= "player" then
            local point = hit.point or projectile.pos
            local srcPos = validEntity(projectile.owner) and projectile.owner:GetWorldPosition()
                or (point - projectile.dir * 20.0)
            hit.entity:CallScript("TakeDamage", projectile.damage, projectile.dir, srcPos)
            Audio.PlayAt("game/audio/hit_flesh.wav", point, { minDistance = 1, maxDistance = 18, volume = 0.45 })
        end
    elseif enemyData then
        if enemyData.faction ~= projectile.faction then
            fleshImpact(hit, projectile, enemyData)
        end
    elseif State.rangeTargets and State.rangeTargets[key] then
        local point = hit.point or projectile.pos
        local base = hit.entity:GetWorldPosition()
        local headshot = (point.y - base.y) >= 1.32
        local away = hit.normal or Vector3.new(-projectile.dir.x, -projectile.dir.y + 0.25, -projectile.dir.z)
        Particles.burst("game/particles/sparks.particle-effect.json", point, away, {
            rate = headshot and 420 or 260,
            zeroAfter = 0.04,
            killAfter = 0.65,
        })
        Audio.PlayAt("game/audio/bullet_impact.wav", point, { minDistance = 2, maxDistance = 28, volume = 0.45 })
        State.hitmarkerT = 0.16
        State.hitmarkerHead = headshot
        hit.entity:CallScript("TakeDamage", projectile.damage * (headshot and 2.0 or 1.0), point, projectile.dir, headshot)
    else
        surfaceImpact(hit, projectile)
    end
end

function Combat.coneDirection(dir, spreadDeg)
    local len = dir:Length()
    if len < 1e-6 then return dir end
    local nd = dir / len
    local spread = tonumber(spreadDeg) or 0
    if spread <= 0.001 then return nd end
    local angle = math.rad(spread) * math.sqrt(math.random())
    local theta = math.random() * math.pi * 2
    local upSeed = math.abs(nd.y) < 0.92 and Vector3.new(0, 1, 0) or Vector3.new(1, 0, 0)
    local right = nd:Cross(upSeed)
    if right:LengthSquared() < 1e-8 then right = Vector3.new(1, 0, 0) else right = right:Normalized() end
    local up = right:Cross(nd):Normalized()
    local radial = (right * math.cos(theta) + up * math.sin(theta)) * math.tan(angle)
    local out = nd + radial
    if out:LengthSquared() < 1e-8 then return nd end
    return out:Normalized()
end

-- origin/dir Vector3, speed m/s, damage, owner Entity, hostile bool, spreadDeg,
-- maxRange, tracerTint table/Vector3, visual bool, heavy bool, gravity.
function Combat.spawnProjectile(cfg)
    if #Combat.projectiles >= Combat.maxProjectiles then return nil end
    if not cfg or not cfg.origin or not cfg.dir then return nil end
    local dir = Combat.coneDirection(cfg.dir, cfg.spreadDeg or 0)
    local speed = math.max(1, tonumber(cfg.speed) or 120)
    local visual, beam, beamLength = nil, nil, 0.8
    if cfg.visual ~= false then
        visual = spawnTracerVisual(cfg.origin, dir, cfg.tracerTint, cfg.tracerRadius, cfg.tracerRate)
        beam, beamLength = spawnTracerBeam(cfg.origin, dir, cfg.tracerRadius, speed)
    end
    local faction = cfg.faction or (cfg.hostile and "raiders" or "player")
    local ignore = {}
    if cfg.owner then ignore[#ignore + 1] = cfg.owner end
    if faction ~= "player" then
        for _, e in pairs(State.enemies) do
            if e.entity and validEntity(e.entity) and e.faction == faction then
                ignore[#ignore + 1] = e.entity
            end
        end
    end
    local p = {
        pos = vcopy(cfg.origin),
        vel = dir * speed,
        dir = dir,
        speed = speed,
        damage = tonumber(cfg.damage) or 1,
        owner = cfg.owner,
        hostile = cfg.hostile == true,
        faction = faction,
        targetPlayer = cfg.targetPlayer == true,
        gravity = tonumber(cfg.gravity) or 0,
        traveled = 0,
        age = 0,
        maxRange = tonumber(cfg.maxRange) or 170,
        visual = visual,
        beam = beam,
        beamLength = beamLength,
        ignore = ignore,
        heavy = cfg.heavy == true,
        crackDone = false,
    }
    Combat.projectiles[#Combat.projectiles + 1] = p
    return p
end

function Combat.fireVolley(cfg)
    local pellets = math.max(1, tonumber(cfg.pellets) or 1)
    local out = {}
    for i = 1, pellets do
        local visual = cfg.visual
        if pellets > 1 then visual = (i == 1 or i % 3 == 0) end
        out[#out + 1] = Combat.spawnProjectile({
            origin = cfg.origin,
            dir = cfg.dir,
            speed = cfg.speed,
            damage = cfg.damage,
            owner = cfg.owner,
            hostile = cfg.hostile,
            faction = cfg.faction,
            targetPlayer = cfg.targetPlayer,
            spreadDeg = cfg.spreadDeg,
            maxRange = cfg.maxRange,
            tracerTint = cfg.tracerTint,
            tracerRadius = cfg.tracerRadius,
            tracerRate = cfg.tracerRate,
            visual = visual,
            heavy = cfg.heavy,
            gravity = cfg.gravity,
        })
    end
    return out
end

local function segmentClosestSq(a, b, p)
    local ab = b - a
    local lenSq = ab:LengthSquared()
    if lenSq < 1e-8 then return (p - a):LengthSquared() end
    local t = (p - a):Dot(ab) / lenSq
    t = math.max(0, math.min(1, t))
    local q = a + ab * t
    return (p - q):LengthSquared()
end

local function nearMissCheck(projectile, from, to)
    if not projectile.hostile or projectile.crackDone then return end
    local players = Scene.FindByTag("Player")
    local player = players and players[1]
    if not validEntity(player) then return end
    local pp = player:GetWorldPosition() + Vector3.new(0, 0.55, 0)
    local dsq = segmentClosestSq(from, to, pp)
    if dsq < 1.45 then
        projectile.crackDone = true
        Audio.PlayAt("game/audio/bullet_crack.wav", pp, { minDistance = 1, maxDistance = 15, volume = 0.55 })
        State.shake = math.min(0.5, (State.shake or 0) + 0.07)
    end
end

function Combat.hasHostileProjectiles()
    for i = 1, #Combat.projectiles do
        local p = Combat.projectiles[i]
        if p.hostile and p.targetPlayer then return true end
    end
    return false
end

function Combat.update(dt)
    for i = #Combat.transients, 1, -1 do
        local t = Combat.transients[i]
        t.ttl = t.ttl - dt
        if t.ttl <= 0 or not validEntity(t.entity) then
            destroyEntity(t.entity)
            table.remove(Combat.transients, i)
        end
    end

    for i = #Combat.projectiles, 1, -1 do
        local p = Combat.projectiles[i]
        local remove = false
        p.age = (p.age or 0) + dt
        if p.age >= 2.5 then
            remove = true
        else
            if p.gravity ~= 0 then
                p.vel = Vector3.new(p.vel.x, p.vel.y - p.gravity * dt, p.vel.z)
            end
            local move = p.vel * dt
            local dist = move:Length()
            if dist <= 1e-6 then
                remove = true
            else
                local from = p.pos
                local to = from + move
                p.dir = move / dist
                local hit, err = Physics.Linecast(from, to, {
                    ignore = liveIgnoreList(p.ignore),
                    ignoreDescendants = true,
                })
                if err ~= "" then
                    remove = true
                elseif hit then
                    p.pos = hit.point or to
                    local okImp, ierr = pcall(processImpact, hit, p)
                    if not okImp then Log.warning("[COMBAT] impact err: " .. tostring(ierr)) end
                    remove = true
                else
                    nearMissCheck(p, from, to)
                    p.pos = to
                    p.traveled = p.traveled + dist
                    if validEntity(p.visual) then
                        pcall(function() p.visual:SetPosition(p.pos) end)
                    end
                    if validEntity(p.beam) then
                        pcall(function()
                            p.beam:SetPosition(p.pos - p.dir * ((p.beamLength or 0.8) * 0.5))
                            p.beam:SetRotation(rotationFromZ(p.dir))
                        end)
                    end
                    if p.traveled >= p.maxRange then remove = true end
                end
            end
        end
        if remove then destroyProjectileAt(i) end
    end
end

return Combat
