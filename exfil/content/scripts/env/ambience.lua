local player = nil
local retry = 0.0

local function acquire()
    local ok, found = pcall(function() return Scene.FindByTag("Player") end)
    if ok and found and found[1] then player = found[1] end
end

function OnUpdate(dt)
    retry = retry - dt
    if not player and retry <= 0.0 then
        retry = 1.0
        acquire()
    end
    if not player then return end
    local ok, pos = pcall(function() return player:GetWorldPosition() end)
    if not ok or not pos then
        player = nil
        return
    end
    pcall(function()
        entity:SetWorldPosition(Vector3.new(pos.x + 1.5, pos.y + 2.6, pos.z + 1.0))
    end)
end
