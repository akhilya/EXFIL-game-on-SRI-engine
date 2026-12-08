local State = require("shared.gamestate")
local AiCfg = require("shared.config.ai")
local Util = require("shared.util")

local AiNav = {}
AiNav.__index = AiNav

function AiNav.new(entity, heightOffset, radius)
    return setmetatable({
        entity = entity,
        heightOffset = heightOffset or 0.0,
        radius = radius or AiCfg.Radius,
        navMesh = nil,
        path = {},
        nextPoint = 1,
        pathGoal = nil,
        repathIn = 0.0,
        stuckAcc = 0.0,
        lastProgPos = nil,
        blockedTime = 0.0,
        detourDir = nil,
        detourTime = 0.0,
        moving = true,
    }, AiNav)
end

function AiNav:resetPath()
    self.repathIn = 0.0
end

function AiNav:snapGroundY(x, y, z)
    local origin = Vector3.new(x, y + 1.2, z)
    local hit = select(1, Physics.Raycast(origin, Vector3.new(0, -1, 0), 3.2, { ignore = { self.entity }, ignoreDescendants = true }))
    if hit and hit.point then
        return hit.point.y + self.heightOffset
    end
    return y
end

function AiNav:isSpawnClear(pos)
    local dirs = {
        Vector3.new(1, 0, 0),
        Vector3.new(-1, 0, 0),
        Vector3.new(0, 0, 1),
        Vector3.new(0, 0, -1),
    }
    for _, d in ipairs(dirs) do
        if Util.wallProbe(self.entity, pos, d, 0.45, self.radius, AiCfg.WallProbes) then
            return false
        end
    end
    return true
end

function AiNav:repath(feet, goal)
    if not self.navMesh then self.navMesh = Scene.FindByName("NavMesh") end
    self.path = (self.navMesh and Navigation.FindPath(feet, goal, self.navMesh) or Navigation.FindPath(feet, goal)) or {}
    self.pathGoal = Util.vcopy(goal)
    self.nextPoint = 1
    local pos = self.entity:GetWorldPosition()
    while self.nextPoint <= #self.path do
        local wp = self.path[self.nextPoint]
        local dx, dz = wp.x - pos.x, wp.z - pos.z
        if dx * dx + dz * dz < 0.36 then
            self.nextPoint = self.nextPoint + 1
        else
            break
        end
    end
end

function AiNav:separationVector(pos)
    local out = Vector3.new(0, 0, 0)
    local ownId = tostring(self.entity:GetId())
    for key, e in pairs(State.enemies) do
        if key ~= ownId and Util.validEntity(e.entity) then
            local otherPos = e.entity:GetWorldPosition()
            local d = Vector3.new(pos.x - otherPos.x, 0, pos.z - otherPos.z)
            local dsq = d:LengthSquared()
            if dsq > 1e-5 and dsq < 1.44 then
                local dist = math.sqrt(dsq)
                out = out + (d / dist) * (1.2 - dist)
            end
        end
    end
    return out
end

function AiNav:waypointTarget(pos, goal)
    if self.path and self.nextPoint <= #self.path then
        local pt = self.path[self.nextPoint]
        return Vector3.new(pt.x, pos.y, pt.z)
    end
    return Vector3.new(goal.x, pos.y, goal.z)
end

function AiNav:stepTowards(goal, speed, dt, faceFn)
    local position = self.entity:GetWorldPosition()

    self.stuckAcc = self.stuckAcc + dt
    if self.stuckAcc >= 0.8 then
        self.stuckAcc = 0
        if self.lastProgPos then
            local dx, dz = position.x - self.lastProgPos.x, position.z - self.lastProgPos.z
            if dx * dx + dz * dz < 0.022 then self.repathIn = 0 end
        end
        self.lastProgPos = Util.vcopy(position)
    end

    self.repathIn = self.repathIn - dt
    local needRepath = self.repathIn <= 0 or not self.path or #self.path == 0 or self.nextPoint > #self.path
    if not needRepath and self.pathGoal then
        local gx, gz = goal.x - self.pathGoal.x, goal.z - self.pathGoal.z
        if gx * gx + gz * gz > 2.25 then needRepath = true end
    end
    if needRepath then
        self.repathIn = 1.2
        local feet = Vector3.new(position.x, position.y - self.heightOffset, position.z)
        self:repath(feet, goal)
    end

    local step = speed * dt
    local target = self:waypointTarget(position, goal)
    while true do
        local delta = target - position
        delta.y = 0
        if delta:Length() > math.max(step, 0.1) then break end
        if self.nextPoint <= #self.path then
            self.nextPoint = self.nextPoint + 1
            target = self:waypointTarget(position, goal)
        else
            self.blockedTime = 0
            self.detourDir = nil
            self.detourTime = 0
            return true, false
        end
    end

    local delta = target - position
    delta.y = 0
    local distance = delta:Length()
    if distance > 0.05 then
        local moveDir = delta / distance
        if self.detourTime > 0 and self.detourDir then
            self.detourTime = self.detourTime - dt
            moveDir = self.detourDir
            if self.detourTime <= 0 then self.detourDir = nil end
        end
        faceFn(position + moveDir)
        local move = moveDir * math.min(step, distance)
        local sep = self:separationVector(position)
        if sep:LengthSquared() > 1e-5 then
            local len = move:Length()
            local mixed = move + sep * math.max(0.4, speed * 0.35) * dt
            if mixed:LengthSquared() > 1e-5 then move = mixed:Normalized() * len end
        end
        local slid = Util.slideMove(self.entity, position, move, self.radius, AiCfg.Skin, AiCfg.WallProbes)
        local moved = Vector3.new(slid.x - position.x, 0, slid.z - position.z):Length()
        self.moving = moved > step * 0.3
        if moved < step * 0.25 then
            self.blockedTime = self.blockedTime + dt
            if self.blockedTime >= 0.35 and self.detourTime <= 0 then
                local baseDir = delta / distance
                for _, deg in ipairs({ 65, -65, 110, -110, 180 }) do
                    local cand = Util.rotateXZ(baseDir, math.rad(deg))
                    if not Util.wallProbe(self.entity, position, cand, 2.2, self.radius, AiCfg.WallProbes) then
                        self.detourDir = cand
                        self.detourTime = 0.85
                        break
                    end
                end
            end
        else
            self.blockedTime = 0
        end
        local newY = self:snapGroundY(slid.x, position.y, slid.z)
        self.entity:SetWorldPosition(Vector3.new(slid.x, newY, slid.z))
        return false, self.blockedTime >= 1.2
    end
    self.moving = true
    return self.nextPoint > #self.path, false
end

return AiNav
