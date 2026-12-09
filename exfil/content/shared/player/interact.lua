local State = require("shared.gamestate")
local TraderCfg = require("shared.config.trader")
local WeaponsCfg = require("shared.config.weapons")
local Util = require("shared.util")

local Interact = {}
Interact.__index = Interact

function Interact.new()
    return setmetatable({
        lookProbeT = 0.0,
        bedRestTimer = 0.0,
        nearStation = nil,
    }, Interact)
end

function Interact:updateBedRest(dt)
    if self.bedRestTimer <= 0 then return end
    self.bedRestTimer = self.bedRestTimer - dt
    if self.bedRestTimer <= 0 then
        self.bedRestTimer = 0.0
        State.health = State.maxHealth
        State.fadeTarget = 0.0
        State.fadeSpeed = 1.6
        State.hubNotice = "Вы отдохнули на койке - здоровье 100%"
        State.hubNoticeT = 2.6
    end
end

function Interact:updateLookAndStations(dt, hubMode, uiOpen, entity, pos, getEyeBasis)
    self.nearStation = nil
    if hubMode then
        local sd = 2.6
        for _, st in ipairs(Scene.FindByTag("Station")) do
            local okD, d = pcall(function() return (st:GetWorldPosition() - pos):Length() end)
            if okD and d and d < sd then self.nearStation, sd = st, d end
        end
        State.hubStation = Util.safeEntityName(self.nearStation)
        State.lookInteractName = nil
        return
    end

    if uiOpen then
        State.lookInteractName = nil
        return
    end

    self.lookProbeT = self.lookProbeT - dt
    if self.lookProbeT > 0 then return end
    self.lookProbeT = 0.08

    local iorigin, idir = getEyeBasis(pos)
    local ihit = select(1, Physics.Raycast(iorigin, idir, 3.6, { ignore = { entity }, ignoreDescendants = true, includeTriggers = true }))
    local key = ihit and Util.safeEntityId(ihit.entity) or nil
    if not key then
        State.lookInteractName = nil
        return
    end
    if State.findDoor and State.findDoor(key) then
        local dm = State.doorMeta and State.doorMeta[key]
        State.lookInteractName = (dm and dm.prompt) or "Дверь"
    elseif State.findContainer and State.findContainer(key) then
        local c = State.findContainer(key)
        State.lookInteractName = (c and c.name) or "Контейнер"
    else
        State.lookInteractName = nil
    end
end

function Interact:updateExtraction(dt, pos, moving)
    State.nearExtraction = false
    State.nearExtractName = nil
    for _, ex in ipairs(State.extractions or {}) do
        local dxp, dzp = pos.x - ex.x, pos.z - ex.z
        if (dxp * dxp + dzp * dzp) <= (ex.radius * ex.radius) then
            State.nearExtraction = true
            State.nearExtractName = ex.name
            break
        end
    end
    if not State.extractChannel then return end
    if moving or not State.nearExtraction then
        State.extractChannel = nil
        Log.info("[RAID] extract cancelled")
        return
    end
    State.extractChannel = State.extractChannel + dt
    if State.extractChannel >= (State.extractChannelTime or 6.0) then
        State.extractChannel = nil
        State.endRaid("extracted")
        Log.info("[RAID] extracted!")
    end
end

function Interact:handleHubStation(sn)
    local cfg = TraderCfg.HubStations[sn]
    if sn == "StationDeploy" then
        State.hubUi = "deploy"
    elseif sn == "StationStash" then
        local items = {}
        for id, count in pairs(State.Profile.stash) do
            items[#items + 1] = { id = id, count = count }
        end
        State.containers["stash"] = { items = items, stashBacked = true, name = "Хранилище" }
        State.openRequest = "stash"
    elseif sn == "StationTrader" then
        State.hubUi = "trader"
    elseif sn == "StationVending" then
        State.hubUi = "vending"
    elseif sn == "StationInventory" then
        State.testUi = "inventory"
    elseif sn == "StationSettings" then
        State.testUi = "settings"
    elseif sn == "StationPause" then
        State.testUi = "pause"
    elseif sn == "StationMed" then
        State.health = State.maxHealth
        pcall(Audio.Play2D, WeaponsCfg.Sfx.uiHeal, { bus = "SFX", volume = 0.65 })
        State.hubNotice = "Здоровье восстановлено (100%)"
        State.hubNoticeT = 2.2
    elseif sn == "StationBed" then
        State.health = State.maxHealth
        self.bedRestTimer = 0.38
        State.fadeTarget = 0.82
        State.fadeSpeed = 3.2
        pcall(Audio.Play2D, WeaponsCfg.Sfx.uiHeal, { bus = "SFX", volume = 0.65 })
        State.hubNotice = "Вы отдыхаете на койке..."
        State.hubNoticeT = 1.2
    elseif sn == "StationRadio" then
        if State.hubRadioOn == nil then State.hubRadioOn = true end
        State.hubRadioOn = not State.hubRadioOn
        pcall(Audio.Play2D, "game/audio/ui/ui_select.wav", { bus = "SFX", volume = 0.55 })
        State.hubNotice = State.hubRadioOn and "Радио: музыка включена" or "Радио: музыка выключена"
        State.hubNoticeT = 2.2
    elseif sn == "StationRangeReset" then
        for _, t in pairs(State.rangeTargets or {}) do
            if t.reset then t.reset() end
        end
        Audio.Play2D("game/audio/ui_click.wav")
        State.hubNotice = "Стрельбище: мишени подняты"
        State.hubNoticeT = 2.0
    elseif cfg and cfg.action then
        Log.info("[HUB] station " .. sn)
    end
end

function Interact:tryInteract(hubMode, entity, pos, getEyeBasis)
    if hubMode and self.nearStation then
        local sn = Util.safeEntityName(self.nearStation)
        if sn ~= "" then self:handleHubStation(sn) end
        return
    end
    if State.nearExtraction and not State.extractChannel and not State.openContainer then
        State.extractChannel = 0
        Log.info("[RAID] extracting...")
        return
    end
    if State.extractChannel then
        State.extractChannel = nil
        return
    end
    if State.openContainer ~= nil then
        State.closeRequest = true
        return
    end
    local iorigin, idir = getEyeBasis(pos)
    local ihit = select(1, Physics.Raycast(iorigin, idir, 3.6, { ignore = { entity }, ignoreDescendants = true, includeTriggers = true }))
    local key = ihit and Util.safeEntityId(ihit.entity) or nil
    if ihit and key then
        if State.findDoor and State.findDoor(key) then
            State.doorRequest = key
        elseif State.findContainer(key) then
            State.openRequest = key
        end
    end
end

return Interact
