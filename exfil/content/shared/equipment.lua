local Items = require("shared.items")
local Inventory = require("shared.inventory")

local M = {}

local function copyEquipment(src)
    src = src or {}
    return { primary = src.primary, secondary = src.secondary, armor = src.armor }
end

local function saveActiveMag(State)
    if State.weapon and State.weapon.id then
        State.weaponMags = State.weaponMags or {}
        State.weaponMags[State.weapon.id] = State.weapon.magAmmo or 0
    end
end

local function activateLoadedSlot(State, slot)
    State.equipment = copyEquipment(State.equipment)
    local id = State.equipment[slot]
    if not id then
        if State.equipment.primary then slot, id = "primary", State.equipment.primary
        elseif State.equipment.secondary then slot, id = "secondary", State.equipment.secondary end
    end
    State.activeWeaponSlot = slot
    State.weaponMags = State.weaponMags or {}
    if id and Items[id] and Items[id].type == "weapon" then
        State.weapon = { id = id, magAmmo = State.weaponMags[id] or 0 }
    else
        State.weapon = nil
    end
end

function M.holster(State)
    saveActiveMag(State)
    State.activeWeaponSlot = nil
    State.weapon = nil
    M.persist(State)
    Log.info("[EQUIP] holstered")
end

function M.persist(State)
    local Profile = State.Profile
    if not Profile then return end
    saveActiveMag(State)
    Profile.backpack = {}
    for i = 1, State.playerInventory.slotCount do
        local s = State.playerInventory.slots[i]
        if s and s.id and s.count > 0 then Profile.backpack[s.id] = (Profile.backpack[s.id] or 0) + s.count end
    end
    Profile.equipment = copyEquipment(State.equipment)
    Profile.activeWeaponSlot = State.activeWeaponSlot or "none"
    Profile.weaponMags = {}
    for id, count in pairs(State.weaponMags or {}) do Profile.weaponMags[id] = count end
    Profile.save()
end

function M.grantAkOnce(State)
    local Profile = State.Profile
    if not Profile or Profile.akGranted then return end
    Profile.akGranted = true
    State.equipment = copyEquipment(State.equipment)
    local displaced = State.equipment.primary
    State.equipment.primary = "ak"
    State.weaponMags.ak = math.max(State.weaponMags.ak or 0, 30)
    State.playerInventory:add("ammo_545", 60)
    State.playerInventory:add("bandage", 2)
    if displaced and displaced ~= "ak" then State.playerInventory:add(displaced, 1) end
    State.activeWeaponSlot = "primary"
    activateLoadedSlot(State, "primary")
    M.persist(State)
    Log.info("[EQUIP] ak granted once for testing")
end

function M.loadFromProfile(State)
    local Profile = State.Profile
    State.playerInventory = Inventory.new(24)
    for id, count in pairs(Profile.backpack or {}) do State.playerInventory:add(id, count) end
    State.equipment = copyEquipment(Profile.equipment)
    State.weaponMags = {}
    for id, count in pairs(Profile.weaponMags or {}) do State.weaponMags[id] = count end
    local aws = Profile.activeWeaponSlot or "primary"
    if aws == "none" then State.activeWeaponSlot = nil; State.weapon = nil
    else activateLoadedSlot(State, aws) end
end

function M.activateSlot(State, slot)
    if not State.equipment or not State.equipment[slot] then return false end
    saveActiveMag(State)
    activateLoadedSlot(State, slot)
    M.persist(State)
    Log.info("[EQUIP] active " .. slot .. " = " .. tostring(State.weapon and State.weapon.id))
    return true
end

function M.equipFromInventory(State, index, preferredSlot)
    local inv = State.playerInventory
    local s = inv.slots[index]
    if not s then return false end
    local def = Items[s.id] or {}
    State.equipment = copyEquipment(State.equipment)
    if def.type == "weapon" then
        local slot = preferredSlot or (not State.equipment.primary and "primary") or (not State.equipment.secondary and "secondary") or (State.activeWeaponSlot or "primary")
        if slot ~= "primary" and slot ~= "secondary" then slot = "primary" end
        local id = s.id
        inv:removeAt(index, 1)
        local old = State.equipment[slot]
        if old then
            if not inv.slots[index] then inv.slots[index] = { id = old, count = 1 }
            else inv:add(old, 1) end
        end
        State.equipment[slot] = id
        if State.weaponMags[id] == nil then State.weaponMags[id] = def.magSize or 0 end
        M.activateSlot(State, slot)
        Log.info("[EQUIP] weapon " .. id .. " -> " .. slot)
        return true
    elseif def.type == "armor" then
        local id = s.id
        inv:removeAt(index, 1)
        local old = State.equipment.armor
        if old then
            if not inv.slots[index] then inv.slots[index] = { id = old, count = 1 }
            else inv:add(old, 1) end
        end
        State.equipment.armor = id
        M.persist(State)
        Log.info("[EQUIP] armor " .. id)
        return true
    end
    return false
end

local function takeStash(State, id, count)
    local p = State.Profile
    if (p.stash[id] or 0) < count then return false end
    p.stash[id] = p.stash[id] - count
    if p.stash[id] <= 0 then p.stash[id] = nil end
    return true
end

function M.equipFromStash(State, id, preferredSlot)
    local def = Items[id] or {}
    State.equipment = copyEquipment(State.equipment)
    if def.type == "weapon" then
        local slot = preferredSlot or (not State.equipment.primary and "primary") or (not State.equipment.secondary and "secondary") or (State.activeWeaponSlot or "primary")
        if slot ~= "primary" and slot ~= "secondary" then slot = "primary" end
        if not takeStash(State, id, 1) then return false end
        local old = State.equipment[slot]
        if old then State.Profile.stash[old] = (State.Profile.stash[old] or 0) + 1 end
        State.equipment[slot] = id
        if State.weaponMags[id] == nil then State.weaponMags[id] = def.magSize or 0 end
        M.activateSlot(State, slot)
        Log.info("[EQUIP] stash weapon " .. id .. " -> " .. slot)
        return true
    elseif def.type == "armor" then
        if not takeStash(State, id, 1) then return false end
        local old = State.equipment.armor
        if old then State.Profile.stash[old] = (State.Profile.stash[old] or 0) + 1 end
        State.equipment.armor = id
        M.persist(State)
        Log.info("[EQUIP] stash armor " .. id)
        return true
    end
    return false
end

function M.unequip(State, slot)
    State.equipment = copyEquipment(State.equipment)
    local id = State.equipment[slot]
    if not id then return false end
    if State.playerInventory:usedCount() >= State.playerInventory.slotCount then return false end
    if slot == "primary" or slot == "secondary" then saveActiveMag(State) end
    State.equipment[slot] = nil
    State.playerInventory:add(id, 1)
    activateLoadedSlot(State, State.activeWeaponSlot or "primary")
    M.persist(State)
    Log.info("[EQUIP] unequip " .. slot .. " " .. id)
    return true
end

function M.swapWeaponSlots(State)
    State.equipment = copyEquipment(State.equipment)
    if not State.equipment.primary and not State.equipment.secondary then return false end
    saveActiveMag(State)
    State.equipment.primary, State.equipment.secondary = State.equipment.secondary, State.equipment.primary
    if State.activeWeaponSlot == "primary" then State.activeWeaponSlot = "secondary"
    elseif State.activeWeaponSlot == "secondary" then State.activeWeaponSlot = "primary" end
    activateLoadedSlot(State, State.activeWeaponSlot or "primary")
    M.persist(State)
    return true
end

function M.unequipToSlot(State, slot, targetIndex)
    State.equipment = copyEquipment(State.equipment)
    local id = State.equipment[slot]
    if not id then return false end
    local inv = State.playerInventory
    if not targetIndex or targetIndex < 1 or targetIndex > inv.slotCount then return M.unequip(State, slot) end
    local dst = inv.slots[targetIndex]
    if not dst then
        if slot == "primary" or slot == "secondary" then saveActiveMag(State) end
        State.equipment[slot] = nil
        inv.slots[targetIndex] = { id = id, count = 1 }
        activateLoadedSlot(State, State.activeWeaponSlot or "primary")
        M.persist(State)
        return true
    end
    local dstDef = Items[dst.id] or {}
    if ((slot == "primary" or slot == "secondary") and dstDef.type == "weapon") or (slot == "armor" and dstDef.type == "armor") then
        return M.equipFromInventory(State, targetIndex, slot)
    end
    return M.unequip(State, slot)
end

function M.unequipToStash(State, slot)
    State.equipment = copyEquipment(State.equipment)
    local id = State.equipment[slot]
    if not id then return false end
    if slot == "primary" or slot == "secondary" then saveActiveMag(State) end
    State.equipment[slot] = nil
    State.Profile.stash[id] = (State.Profile.stash[id] or 0) + 1
    activateLoadedSlot(State, State.activeWeaponSlot or "primary")
    M.persist(State)
    return true
end

function M.moveStashToInventorySlot(State, id, targetIndex)
    local count = State.Profile.stash[id] or 0
    if count <= 0 then return false end
    local inv = State.playerInventory
    if not targetIndex or targetIndex < 1 or targetIndex > inv.slotCount then
        return M.moveStashToInventory(State, id)
    end
    local def = Items[id] or { stack = 1 }
    local want = math.min(count, def.stack or 1)
    local dst = inv.slots[targetIndex]
    if not dst or (dst.id == id and dst.count < (def.stack or 1)) then
        if not takeStash(State, id, want) then return false end
        local left = inv:addToSlot(targetIndex, id, want)
        if left > 0 then State.Profile.stash[id] = (State.Profile.stash[id] or 0) + left end
        M.persist(State)
        return left < want
    end
    return M.moveStashToInventory(State, id)
end

function M.moveStashToInventory(State, id)
    local count = State.Profile.stash[id] or 0
    if count <= 0 then return false end
    local def = Items[id] or { stack = 1 }
    local want = math.min(count, def.stack or count)
    if not takeStash(State, id, want) then return false end
    local left = State.playerInventory:add(id, want)
    if left > 0 then State.Profile.stash[id] = (State.Profile.stash[id] or 0) + left end
    M.persist(State)
    return left < want
end

function M.moveInventoryToStash(State, index)
    local s = State.playerInventory:removeAt(index)
    if not s then return false end
    State.Profile.stash[s.id] = (State.Profile.stash[s.id] or 0) + s.count
    M.persist(State)
    return true
end

function M.depositCarried(State)
    saveActiveMag(State)
    for i = State.playerInventory.slotCount, 1, -1 do
        local s = State.playerInventory.slots[i]
        if s then
            State.Profile.stash[s.id] = (State.Profile.stash[s.id] or 0) + s.count
            State.playerInventory.slots[i] = nil
        end
    end
    activateLoadedSlot(State, State.activeWeaponSlot or "primary")
    M.persist(State)
end

function M.loseCarried(State)
    State.playerInventory = Inventory.new(24)
    State.equipment = { primary = nil, secondary = nil, armor = nil }
    State.weapon = nil
    M.persist(State)
end

function M.hasWeaponAnywhere(State)
    for _, slot in ipairs({ "primary", "secondary" }) do if State.equipment and State.equipment[slot] then return true end end
    for i = 1, State.playerInventory.slotCount do
        local s = State.playerInventory.slots[i]
        if s and (Items[s.id] or {}).type == "weapon" then return true end
    end
    for id, count in pairs(State.Profile.stash or {}) do if count > 0 and (Items[id] or {}).type == "weapon" then return true end end
    return false
end

function M.ensureStarter(State)
    if M.hasWeaponAnywhere(State) then return end
    State.equipment.primary = "ak"
    State.activeWeaponSlot = "primary"
    State.weaponMags.ak = math.max(State.weaponMags.ak or 0, 30)
    State.playerInventory:add("ammo_545", 60)
    State.playerInventory:add("bandage", 2)
    activateLoadedSlot(State, "primary")
    M.persist(State)
    Log.info("[EQUIP] starter kit issued")
end

function M.ensureCombatLoadout(State)
    local changed = false
    State.equipment = copyEquipment(State.equipment)
    State.weaponMags = State.weaponMags or {}

    if not State.equipment.primary and not State.equipment.secondary then
        local order = { "ak", "shotgun", "pm" }
        local equipped = false
        for _, wid in ipairs(order) do
            for i = 1, State.playerInventory.slotCount do
                local s = State.playerInventory.slots[i]
                if s and s.id == wid then
                    if M.equipFromInventory(State, i, "primary") then
                        equipped = true
                        changed = true
                        break
                    end
                end
            end
            if equipped then break end
        end
        if not equipped then
            for _, wid in ipairs(order) do
                if (State.Profile and State.Profile.stash and State.Profile.stash[wid] or 0) > 0 then
                    if M.equipFromStash(State, wid, "primary") then
                        equipped = true
                        changed = true
                        break
                    end
                end
            end
        end
        if not equipped then
            M.ensureStarter(State)
            changed = true
        end
    end

    if not State.weapon and (State.equipment.primary or State.equipment.secondary) then
        local slot = State.equipment.primary and "primary" or "secondary"
        activateLoadedSlot(State, slot)
        changed = true
    end

    if State.weapon and State.weapon.id then
        local wdef = Items[State.weapon.id]
        local magSize = (wdef and wdef.magSize) or 12
        local ammoType = wdef and wdef.ammoType or nil
        if ammoType then
            local inInv = State.playerInventory:countOf(ammoType)
            local inStash = (State.Profile and State.Profile.stash and State.Profile.stash[ammoType]) or 0
            local total = (State.weapon.magAmmo or 0) + inInv + inStash
            if total < magSize then
                State.weapon.magAmmo = magSize
                State.weaponMags[State.weapon.id] = magSize
                State.playerInventory:add(ammoType, magSize * 2)
                if State.playerInventory:countOf("bandage") == 0 and State.playerInventory:countOf("medkit") == 0 then
                    State.playerInventory:add("bandage", 2)
                end
                changed = true
                Log.info(string.format("[EQUIP] combat ammo issued: %s mag=%d reserve=%d", ammoType, magSize, magSize * 2))
            elseif (State.weapon.magAmmo or 0) <= 0 and inInv > 0 then
                local loadCount = math.min(magSize, inInv)
                if State.playerInventory:removeAmount(ammoType, loadCount) then
                    State.weapon.magAmmo = loadCount
                    State.weaponMags[State.weapon.id] = loadCount
                    changed = true
                end
            end
        end
    end

    if changed then M.persist(State) end
end

return M
