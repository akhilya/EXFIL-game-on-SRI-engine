local Items = require("shared.items")

local Inventory = {}
Inventory.__index = Inventory

function Inventory.new(slotCount)
    return setmetatable({ slots = {}, slotCount = slotCount or 24 }, Inventory)
end

function Inventory:usedCount()
    local n = 0
    for i = 1, self.slotCount do
        if self.slots[i] then n = n + 1 end
    end
    return n
end

function Inventory:firstEmpty()
    for i = 1, self.slotCount do
        if not self.slots[i] then return i end
    end
    return nil
end

function Inventory:slotAt(index)
    if index < 1 or index > self.slotCount then return nil end
    return self.slots[index]
end

function Inventory:weight()
    local w = 0
    for i = 1, self.slotCount do
        local s = self.slots[i]
        if s then
            local def = Items[s.id]
            if def then w = w + def.weight * s.count end
        end
    end
    return w
end

function Inventory:countOf(id)
    local n = 0
    for i = 1, self.slotCount do
        local s = self.slots[i]
        if s and s.id == id then n = n + s.count end
    end
    return n
end

function Inventory:add(id, count)
    count = count or 1
    local def = Items[id]
    if not def then return count end
    local stack = def.stack or 1
    for i = 1, self.slotCount do
        if count <= 0 then break end
        local s = self.slots[i]
        if s and s.id == id and s.count < stack then
            local take = math.min(count, stack - s.count)
            s.count = s.count + take
            count = count - take
        end
    end
    while count > 0 do
        local emptyIdx = self:firstEmpty()
        if not emptyIdx then break end
        local take = math.min(count, stack)
        self.slots[emptyIdx] = { id = id, count = take }
        count = count - take
    end
    return count
end

function Inventory:addToSlot(index, id, count)
    count = count or 1
    if index < 1 or index > self.slotCount or count <= 0 then return count end
    local def = Items[id]
    if not def then return count end
    local stack = def.stack or 1
    local s = self.slots[index]
    if not s then
        local take = math.min(count, stack)
        self.slots[index] = { id = id, count = take }
        return count - take
    elseif s.id == id and s.count < stack then
        local take = math.min(count, stack - s.count)
        s.count = s.count + take
        return count - take
    end
    return count
end

function Inventory:moveOrSwap(fromIdx, toIdx)
    if not fromIdx or not toIdx then return false end
    if fromIdx < 1 or fromIdx > self.slotCount or toIdx < 1 or toIdx > self.slotCount then return false end
    if fromIdx == toIdx then return false end
    local src = self.slots[fromIdx]
    if not src then return false end
    local dst = self.slots[toIdx]
    if not dst then
        self.slots[toIdx] = src
        self.slots[fromIdx] = nil
        return true
    end
    local def = Items[src.id] or {}
    local stack = def.stack or 1
    if src.id == dst.id and dst.count < stack then
        local take = math.min(src.count, stack - dst.count)
        dst.count = dst.count + take
        src.count = src.count - take
        if src.count <= 0 then self.slots[fromIdx] = nil end
        return true
    end
    self.slots[toIdx] = src
    self.slots[fromIdx] = dst
    return true
end

function Inventory:removeAt(index, count)
    if index < 1 or index > self.slotCount then return nil end
    local s = self.slots[index]
    if not s then return nil end
    count = math.min(count or s.count, s.count)
    local out = { id = s.id, count = count }
    s.count = s.count - count
    if s.count <= 0 then self.slots[index] = nil end
    return out
end

function Inventory:removeAmount(id, count)
    local need = count
    for i = self.slotCount, 1, -1 do
        local s = self.slots[i]
        if s and s.id == id then
            local take = math.min(need, s.count)
            s.count = s.count - take
            need = need - take
            if s.count <= 0 then self.slots[i] = nil end
            if need <= 0 then return true end
        end
    end
    return need <= 0
end

function Inventory:serialize()
    local out = {}
    for i = 1, self.slotCount do
        local s = self.slots[i]
        if s then
            local def = Items[s.id] or {}
            out[#out + 1] = {
                index = i, id = s.id, count = s.count, name = def.name or s.id,
                type = def.type or "?", weight = def.weight or 0, price = def.price or 0,
                rarity = def.rarity or 1,
            }
        end
    end
    return out
end

return Inventory
