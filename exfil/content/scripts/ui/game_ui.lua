-- Refactored UI coordinator
local State = require("shared.gamestate")
local Items = require("shared.items")
local Combat = require("shared.combat")
local UiCfg = require("shared.config.ui")
local Common = require("shared.ui.common")
local DragDrop = require("shared.ui.dragdrop")
local InventoryView = require("shared.ui.inventory_view")
local TraderView = require("shared.ui.trader_view")
local Menus = require("shared.ui.menus")
local Overlays = require("shared.ui.overlays")

local ctx = {}
local dragDrop = DragDrop.new(ctx)
local invView = InventoryView.new(ctx)
local traderView = TraderView.new(ctx)
local menus = Menus.new(ctx)
local overlays = Overlays.new(ctx)
local controls, hudVisible, uiFaultLogCooldown, actionGuardT = nil, true, 0.0, 0.0

ctx.dragDrop = dragDrop
ctx.armActionGuard = function() actionGuardT = UiCfg.OpenActionGuard end
ctx.isBlockedForItemWindows = function() return menus.endShown or menus.menuOpen or menus.settingsOpen end
ctx.closeInventory = function() invView:closeInventory() end
ctx.closeLoot = function() invView:closeLoot() end
ctx.closeTrader = function() traderView:closeTrader() end
ctx.closeDeploy = function() traderView:closeDeploy() end
ctx.closeAllItemWindows = function()
    invView:closeLoot(); invView:closeInventory(); traderView:closeTrader(); traderView:closeDeploy()
end
ctx.startTransition = function(scenePath, beforeOpen) menus:startTransition(scenePath, beforeOpen) end
ctx.hideHudAndMarkers = function()
    if ctx.hudDoc and hudVisible then hudVisible = false; Common.safeHide(ctx.hudDoc) end
    if ctx.markersDoc then Common.safeHide(ctx.markersDoc) end
end

function OpenLoot(key) invView:openLoot(key) end
function CloseLoot() invView:closeLoot() end
function IsLootOpen() return invView.lootOpen end
function OpenInventory() invView:openInventory() end
function CloseInventory() invView:closeInventory() end
function refreshInventory() invView:refreshInventory() end
function OpenTrader(mode) traderView:openTrader(mode) end
function CloseTrader() traderView:closeTrader() end
function sellItem(n) traderView:sellItem(n) end
function buyItem(n) traderView:buyItem(n) end
function OpenDeploy() traderView:openDeploy() end
function CloseDeploy() traderView:closeDeploy() end
function refreshDeploy() traderView:refreshDeploy() end
function deployToMap(n) traderView:deployToMap(n) end

State.sellItem = sellItem
State.buyItem = buyItem
State.showLocationBanner = function(title, sub, kind) overlays:showBanner(title, sub, kind) end

function OnStart()
    ctx.hudModel = assert(UI.CreateModel("exfil_hud", {
        weaponName = "ПМ", magAmmo = "8", poolAmmo = "0",
        interactHint = "", raidTimer = "30:00", extractHint = "", money = "1500",
        conditionText = "НОРМА",
    }))
    ctx.endModel = assert(UI.CreateModel("exfil_raidend", {
        title = "", subtitle = "", summary = "", lines = {},
    }, {
        type = "object", fields = {
            title = "string", subtitle = "string", summary = "string",
            lines = { type = "array", element = { type = "object", fields = { text = "string" } } },
        },
    }))
    ctx.lootModel = assert(UI.CreateModel("exfil_loot", {
        containerName = "", containerItems = {}, inventoryItems = {}, weight = "0.0",
    }, {
        type = "object", fields = {
            containerName = "string", weight = "string",
            containerItems = { type = "array", element = { type = "object", fields = {
                index = "number", id = "string", count = "number", name = "string", rarity = "number" } } },
            inventoryItems = { type = "array", element = { type = "object", fields = {
                index = "number", id = "string", count = "number", name = "string", rarity = "number" } } },
        },
    }))
    ctx.traderModel = assert(UI.CreateModel("exfil_trader", { money = "1500", shopTitle = "ОРУЖЕЙНИК" }))
    ctx.inventoryModel = assert(UI.CreateModel("exfil_inventory", { weight = "0.0", money = "1500", conditionText = "НОРМА" }))
    ctx.deployModel = assert(UI.CreateModel("exfil_deploy", { dummy = "1" }))
    ctx.menuModel = assert(UI.CreateModel("exfil_menu", { title = "EXFIL", pauseTitle = "ПАУЗА" }))
    ctx.settingsModel = assert(UI.CreateModel("exfil_settings", {
        sens = "1.0", fov = "100", vol = "100", mvol = "100", svol = "100",
        sensRaw = "100", fovRaw = "100", volRaw = "100", mvolRaw = "100", svolRaw = "100",
    }))

    ctx.hudDoc = assert(UI.LoadDocument("game/ui/hud.rml"))
    ctx.lootDoc = assert(UI.LoadDocument("game/ui/loot.rml"))
    ctx.endDoc = assert(UI.LoadDocument("game/ui/raidend.rml"))
    ctx.traderDoc = assert(UI.LoadDocument("game/ui/trader.rml"))
    ctx.inventoryDoc = assert(UI.LoadDocument("game/ui/inventory.rml"))
    ctx.deployDoc = assert(UI.LoadDocument("game/ui/deploy.rml"))
    ctx.menuDoc = assert(UI.LoadDocument("game/ui/menu.rml"))
    ctx.settingsDoc = assert(UI.LoadDocument("game/ui/settings.rml"))
    ctx.markersDoc = assert(UI.LoadDocument("game/ui/worldmarkers.rml"))
    assert(ctx.markersDoc:Show("hud"))
    assert(ctx.hudDoc:Show("hud"))

    invView:bindEvents()
    traderView:bindEvents()
    menus:bindEvents()
    menus:applyAudioVolumes()
    menus:syncSettingsModel()
    if State.mode == "hub" then menus:openMenu("main") end

    controls = assert(Input.GetContext("GameplayUI"))
    controls:BindAction("CloseLoot", PhysicalKey.Escape)
    controls:BindAction("CloseLootE", PhysicalKey.E)
    controls:BindAction("RestartRaid", PhysicalKey.Enter)
    controls:BindAction("InventoryToggle", PhysicalKey.Tab)
    controls:BindAction("InventoryToggleI", PhysicalKey.I)
    controls:Capture(1, false, false)

    State.ui = {
        refresh = function()
            invView:refreshLoot()
            if invView.inventoryOpen then invView:refreshInventory() end
        end,
    }
end

local function handleRequestsAndKeys()
    if State.openRequest then
        local key = State.openRequest; State.openRequest = nil; OpenLoot(key)
    end
    if State.closeRequest then State.closeRequest = false; CloseLoot() end
    if State.hubUi == "trader" then State.hubUi = nil; OpenTrader("gunsmith")
    elseif State.hubUi == "vending" then State.hubUi = nil; OpenTrader("vending")
    elseif State.hubUi == "deploy" then State.hubUi = nil; OpenDeploy() end
    if State.testUi == "inventory" then State.testUi = nil; OpenInventory()
    elseif State.testUi == "settings" then State.testUi = nil; menus:openSettings()
    elseif State.testUi == "pause" then State.testUi = nil; menus:openMenu("pause") end

    if (controls:Pressed("InventoryToggle") or controls:Pressed("InventoryToggleI")) and not ctx.isBlockedForItemWindows() then
        if invView.inventoryOpen then CloseInventory() else OpenInventory() end
    end
    if controls:Pressed("CloseLoot") then
        if dragDrop.drag then dragDrop:cancel()
        elseif menus.settingsOpen then menus:closeSettings()
        elseif invView.lootOpen then CloseLoot()
        elseif invView.inventoryOpen then CloseInventory()
        elseif traderView.traderOpen then CloseTrader()
        elseif traderView.deployOpen then CloseDeploy()
        elseif menus.menuOpen then if menus.menuMode == "pause" then menus:closeMenu() end
        elseif not menus.endShown then menus:openMenu("pause") end
    elseif controls:Pressed("CloseLootE") then
        if actionGuardT <= 0 then
            if invView.inventoryOpen then invView:primaryAction()
            elseif traderView.traderOpen then traderView:primaryAction()
            elseif invView.lootOpen then invView:lootPrimaryAction()
            elseif traderView.deployOpen then CloseDeploy() end
        end
    end
end

local function updateHudValues(dt)
    local hud, hudModel = ctx.hudDoc, ctx.hudModel
    if State.mode == "hub" then
        if (State.hubNoticeT or 0) > 0 then
            State.hubNoticeT = math.max(0, State.hubNoticeT - dt)
            if State.hubNoticeT <= 0 then State.hubNotice = nil end
        end
        local hints = {
            StationStash = "Хранилище",
            StationTrader = "Оружейник (оружие и броня)",
            StationVending = "Торговый автомат (медицина и припасы)",
            StationDeploy = "Стол планирования (выход в рейд)",
            StationInventory = "Верстак снаряжения",
            StationMed = "Медпункт (восстановить здоровье)",
            StationBed = "Койка (отдохнуть — восстановить здоровье)",
            StationRadio = (State.hubRadioOn == false) and "Радиоприёмник (включить музыку)" or "Радиоприёмник (выключить музыку)",
            StationRangeReset = "Стрельбище (сбросить мишени)",
            StationSettings = "Терминал настроек",
            StationPause = "Меню паузы",
        }
        Common.setHint(hud, hudModel, "interactHint", "interactprompt", State.hubNotice or hints[State.hubStation or ""] or "")
        Common.setHint(hud, hudModel, "extractHint", "extractprompt", "")
        if hudModel then
            local wdef = State.weapon and Items[State.weapon.id] or nil
            hudModel:Set("weaponName", wdef and wdef.name or "")
            if State.inShootingRange and State.weapon then
                hudModel:Set("magAmmo", tostring(State.weapon.magAmmo or 0))
                hudModel:Set("poolAmmo", "INF")
            elseif State.weapon and wdef then
                hudModel:Set("magAmmo", tostring(State.weapon.magAmmo or 0))
                hudModel:Set("poolAmmo", tostring(State.playerInventory:countOf(wdef.ammoType or "")))
            else
                hudModel:Set("magAmmo", "--"); hudModel:Set("poolAmmo", "--")
            end
        end
        overlays:updateTopMode()
        overlays:updateStealthIcon()
        return
    end

    if not State.raidEnded then
        overlays:updateTopMode()
        hudModel:Set("raidTimer", Common.fmtTime(State.raidDuration - State.raidTime))
        local wdef = State.weapon and Items[State.weapon.id] or nil
        hudModel:Set("weaponName", wdef and wdef.name or "")
        hudModel:Set("magAmmo", State.weapon and tostring(State.weapon.magAmmo or 0) or "--")
        hudModel:Set("poolAmmo", wdef and tostring(State.playerInventory:countOf(wdef.ammoType or "")) or "--")
        overlays:updateStealthIcon()
        if State.health <= 0 then State.endRaid("dead") end
        if State.raidTime >= State.raidDuration then State.endRaid("mia") end
        local hint = ""
        if State.nearExtraction then
            hint = State.extractChannel and string.format("ЭВАКУАЦИЯ %.1f СЕК", math.max(0, (State.extractChannelTime or 6) - State.extractChannel))
                or ((State.nearExtractName or "Выход") .. " / [E] ВЫХОД")
        end
        Common.setHint(hud, hudModel, "extractHint", "extractprompt", hint)
        Common.setHint(hud, hudModel, "interactHint", "interactprompt", State.lookInteractName or "")
    else
        menus:showRaidEnd(State.raidEnded)
        if controls:Pressed("RestartRaid") then
            menus:startTransition("game/scenes/hub.scene.json", function() State.raidEnded = nil end)
        end
    end
end

local function updateImpl(dt)
    Common.tick(dt)
    actionGuardT = math.max(0.0, actionGuardT - (dt or 0.016))
    menus:tickSettingsSave(dt)
    if menus:updateTransition(dt) then overlays:resetZones(); return end

    overlays:updateEcgAndHurt(dt, hudVisible, invView.inventoryOpen, menus.endShown)
    pcall(function() overlays:updateDamageIndicators(dt, hudVisible, menus.endShown) end)
    invView:tickAnimations(dt)
    traderView:tickAnimations(dt)

    if State.mode == "hub" and State.mainMenuPending and not menus.menuOpen then menus:openMenu("main") end

    local anyWindowOpen = invView.lootOpen or invView.inventoryOpen or traderView.traderOpen or traderView.deployOpen or menus.endShown or menus.menuOpen or menus.settingsOpen
    local pauseWindowOpen = menus.menuOpen or menus.settingsOpen or traderView.traderOpen or traderView.deployOpen or menus.endShown

    pcall(function() overlays:updateWorldMarkers(anyWindowOpen) end)
    pcall(function() overlays:updateZoneTracker(dt, anyWindowOpen or (menus.levelTransition ~= nil)) end)
    pcall(function() overlays:updateBanner(dt, anyWindowOpen, (State.fadeCur or 0) > 0.35 or (menus.levelTransition ~= nil)) end)

    if menus.endShown and Input.Pressed("RestartRaid") then
        menus:startTransition("game/scenes/hub.scene.json", function() State.raidEnded = nil end)
    end

    if State.mode == "raid" and not State.raidEnded then
        local combatActive = Combat.hasHostileProjectiles()
        if not combatActive then
            for _, e in pairs(State.enemies) do
                if e.hp and e.hp > 0 and e.targetIsPlayer then combatActive = true; break end
            end
        end
        if combatActive then State.combatTimer = math.max(State.combatTimer or 0, 6.0)
        elseif not State.paused then State.combatTimer = math.max(0, (State.combatTimer or 0) - dt) end
        State.inCombat = (State.combatTimer or 0) > 0
        State.paused = (not State.inCombat) and pauseWindowOpen
    else
        State.combatTimer, State.inCombat, State.paused = 0, false, anyWindowOpen
    end
    State.uiOpen = anyWindowOpen
    if menus.menuOpen and ctx.menuModel then
        ctx.menuModel:Set("pauseTitle", (State.mode == "raid" and State.inCombat) and "В БОЮ / БЕЗ ПАУЗЫ" or "ПАУЗА")
    end

    local wantCursor = anyWindowOpen and CursorMode.Normal or CursorMode.Locked
    if Input.GetCursorMode() ~= wantCursor then Input.SetCursorMode(wantCursor) end
    if ctx.hudDoc then
        if anyWindowOpen and hudVisible then hudVisible = false; Common.safeHide(ctx.hudDoc)
        elseif not anyWindowOpen and not hudVisible then hudVisible = true; Common.safeShow(ctx.hudDoc, "hud") end
    end

    invView:updateMedUse(dt)
    handleRequestsAndKeys()
    updateHudValues(dt)
end

function OnUpdate(dt)
    uiFaultLogCooldown = math.max(0.0, uiFaultLogCooldown - (dt or 0.016))
    if not menus.levelTransition and not State.paused then
        local okC, errC = pcall(Combat.update, dt)
        if not okC then Log.warning("[COMBAT] update err: " .. tostring(errC)) end
    end
    local ok, err = pcall(updateImpl, dt)
    if not ok and uiFaultLogCooldown <= 0.0 then
        uiFaultLogCooldown = 2.0
        Log.warning("[UI] OnUpdate recovered from error: " .. tostring(err))
    end
end
