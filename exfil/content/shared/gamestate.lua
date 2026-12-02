local Inventory = require("shared.inventory")
local Profile = require("shared.profile")
local Equipment = require("shared.equipment")

local State = {
    playerInventory = Inventory.new(24),
    equipment = { primary = nil, secondary = nil, armor = nil },
    activeWeaponSlot = "primary",
    weapon = nil,
    weaponMags = {},
    health = 100,
    maxHealth = 100,
    containers = {},
    doors = {},
    doorMeta = {},
    enemies = {},
    pendingBanner = nil,
    lastBannerZone = nil,
    initialEnemyCount = 0,
    openContainer = nil,
    openRequest = nil,
    closeRequest = false,
    raidTime = 0,
    raidDuration = 1800,
    raidEnded = nil,
    lastRaidLoot = {},
    extractions = { { x = 6.0, z = -4.0, radius = 2.5, name = "Выход" } },
    extractChannelTime = 6,
    currentMap = nil,
    extractChannel = nil,
    noises = {},
    ui = nil,
    hitmarkerT = 0, hitmarkerHead = false,
    damageIndicators = {},
    rangeTargets = {},
    inShootingRange = false,
    hubRadioOn = false,
    hubNotice = nil,
    hubNoticeT = 0,
    playerSpeed = 0, playerSprinting = false, playerCrouched = false,
    playerEntity = nil,
    combatTimer = 0,
    inCombat = false,
    uiOpen = false,
    medCooldown = 0,
    settings = { sensitivity = 1.0, fov = 1.0, volume = 1.0, musicVolume = 1.0, sfxVolume = 1.0 },
    paused = false,
    mainMenuPending = true,
}

State.Profile = Profile
State.Equipment = Equipment

function State.registerContainer(entityKey, data)
    State.containers[entityKey] = data
end

function State.findContainer(entityKey)
    return State.containers[entityKey]
end

function State.registerDoor(entityKey, ent)
    State.doors[entityKey] = ent or true
end

function State.findDoor(entityKey)
    return State.doors[entityKey]
end

function State.endRaid(reason)
    if State.raidEnded then return end
    State.lastRaidLoot = State.playerInventory:serialize()
    if reason == "extracted" then
        Equipment.depositCarried(State)
    else
        Equipment.loseCarried(State)
        Equipment.ensureStarter(State)
    end
    State.raidEnded = reason
    State.extractChannel = nil
end

function State.resetRaid()
    State.health = State.maxHealth
    State.noises = {}
    State.raidTime = 0
    State.raidEnded = nil
    State.lastRaidLoot = {}
    State.extractChannel = nil
    State.openContainer = nil
    State.containers = {}
    State.doors = {}
    State.enemies = {}
    State.initialEnemyCount = 0
    State.hitmarkerT = 0
    State.hitmarkerHead = false
    State.damageIndicators = {}
    State.rangeTargets = {}
    State.inShootingRange = false
    State.playerCrouched = false
    State.medUse = nil
    State.combatTimer = 0
    State.inCombat = false
    State.uiOpen = false
    State.medCooldown = 0
end

function State.emitNoise(pos, radius, source)
    State.noises[#State.noises + 1] = { x = pos.x, y = pos.y, z = pos.z, radius = radius, t = State.raidTime, source = source or "player" }
    if #State.noises > 32 then table.remove(State.noises, 1) end
end

function State.notifyUiChanged()
    if State.ui and State.ui.refresh then State.ui.refresh() end
end

Profile.load()
State.settings = Profile.settings
Equipment.loadFromProfile(State)
Equipment.ensureStarter(State)
Equipment.grantAkOnce(State)
Equipment.ensureCombatLoadout(State)
State.resetRaid()

function State.addDamageIndicator(srcPos)
    if not srcPos or not srcPos.x or not srcPos.z then return end
    local list = State.damageIndicators
    local ppos = (State.playerEntity and State.playerEntity:IsValid()) and State.playerEntity:GetWorldPosition() or nil
    if ppos then
        local dx, dz = srcPos.x - ppos.x, srcPos.z - ppos.z
        local len = math.sqrt(dx * dx + dz * dz)
        if len > 1e-4 then
            dx, dz = dx / len, dz / len
            local cos28 = math.cos(math.rad(28))
            for i = 1, #list do
                local ind = list[i]
                local ix, iz = ind.x - ppos.x, ind.z - ppos.z
                local ilen = math.sqrt(ix * ix + iz * iz)
                if ilen > 1e-4 and (dx * (ix / ilen) + dz * (iz / ilen)) >= cos28 then
                    ind.x = srcPos.x
                    ind.z = srcPos.z
                    ind.t = 1.6
                    ind.maxT = 1.6
                    return
                end
            end
        end
    end
    list[#list + 1] = { x = srcPos.x, z = srcPos.z, t = 1.6, maxT = 1.6 }
    if #list > 4 then table.remove(list, 1) end
end

function State.registerEnemy(entityKey, data)
    if not State.enemies[entityKey] then
        State.initialEnemyCount = (State.initialEnemyCount or 0) + 1
    end
    State.enemies[entityKey] = data
end

return State
