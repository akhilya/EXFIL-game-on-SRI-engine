local Util = {}

function Util.clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

function Util.lerp(a, b, t)
    return a + (b - a) * t
end

function Util.smoothstep(edge0, edge1, x)
    local t = Util.clamp((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)
end

function Util.randRange(a, b)
    return a + math.random() * (b - a)
end

function Util.vcopy(v)
    return Vector3.new(v.x, v.y, v.z)
end

function Util.flatten(v)
    return Vector3.new(v.x, 0, v.z)
end

function Util.rotateXZ(v, rad)
    local c, s = math.cos(rad), math.sin(rad)
    return Vector3.new(v.x * c - v.z * s, 0, v.x * s + v.z * c)
end

function Util.validEntity(e)
    if not e then return false end
    local ok, res = pcall(function() return e:IsValid() end)
    return ok and res == true
end

function Util.safeEntityName(ent)
    if not ent then return "" end
    local ok, name = pcall(function() return ent:GetName() end)
    return ok and name or ""
end

function Util.safeEntityId(ent)
    if not ent then return nil end
    local ok, id = pcall(function() return tostring(ent:GetId()) end)
    return ok and id or nil
end

function Util.hasTag(ent, tag)
    if not ent then return false end
    local ok, res = pcall(function() return ent:HasTag(tag) end)
    return ok and res
end

function Util.liveIgnoreList(list)
    if not list then return {} end
    local out = {}
    for i = 1, #list do
        if Util.validEntity(list[i]) then out[#out + 1] = list[i] end
    end
    return out
end

function Util.destroyEntity(e)
    if Util.validEntity(e) then pcall(Scene.Destroy, e) end
end

function Util.wallProbe(entity, origin, dir, dist, radius, probes)
    local closest = nil
    local opts = { ignore = { entity }, ignoreDescendants = true }
    for i = 1, #probes do
        local p = probes[i]
        local oo = Vector3.new(origin.x, origin.y + p.h, origin.z)
        if p.side and p.side ~= 0.0 then
            local perp = Vector3.new(-dir.z, 0, dir.x) * (p.side * radius)
            oo = Vector3.new(oo.x + perp.x, oo.y, oo.z + perp.z)
        end
        local hit = select(1, Physics.Raycast(oo, dir, dist, opts))
        if hit and (not closest or hit.distance < closest.distance) then
            closest = hit
        end
    end
    return closest
end

function Util.slideMove(entity, pos, move, radius, skin, probes)
    for _ = 1, 3 do
        local len = move:Length()
        if len < 1e-6 then break end
        local dir = move / len
        local hit = Util.wallProbe(entity, pos, dir, len + radius + skin, radius, probes)
        if not hit then
            pos = pos + move
            break
        end
        local allowed = math.max(0.0, hit.distance - radius - skin)
        local step = math.min(allowed, len)
        pos = pos + dir * step
        local remaining = len - step
        if remaining <= 1e-6 or not hit.normal then break end
        local n = Vector3.new(hit.normal.x, 0, hit.normal.z)
        if n:LengthSquared() < 1e-6 then break end
        n = n:Normalized()
        local rem = dir * remaining
        move = rem - n * rem:Dot(n)
    end
    return pos
end

function Util.projectPoint(ep, fwd, right, up, wp, fov, aspect)
    local d = wp - ep
    local z = d:Dot(fwd)
    if z <= 0.15 then return nil end
    local x = d:Dot(right)
    local y = d:Dot(up)
    local tf = math.tan(fov * 0.5)
    local sx = (x / (z * tf * aspect)) * 0.5 + 0.5
    local sy = 0.5 - (y / (z * tf)) * 0.5
    return sx, sy, z
end

return Util
