local State = require("shared.gamestate")
local UiCfg = require("shared.config.ui")
local Common = require("shared.ui.common")

local Menus = {}
Menus.__index = Menus

function Menus.new(ctx)
    return setmetatable({
        ctx = ctx,
        menuOpen = false,
        menuMode = "main",
        settingsOpen = false,
        settingsReturnMenu = nil,
        endShown = false,
        syncingSettings = false,
        settingsDirty = false,
        settingsSaveT = 0,
        levelTransition = nil,
    }, Menus)
end

function Menus:applyAudioVolumes()
    local st = State.settings or {}
    pcall(Audio.SetMasterVolume, st.volume or 1.0)
    pcall(Audio.SetBusVolume, "Music", st.musicVolume or 1.0)
    pcall(Audio.SetBusVolume, "SFX", st.sfxVolume or 1.0)
end

function Menus:syncSettingsModel()
    local model = self.ctx.settingsModel
    if not model or self.syncingSettings then return end
    self.syncingSettings = true
    local st = State.settings or { sensitivity = 1, fov = 1, volume = 1, musicVolume = 1, sfxVolume = 1 }
    model:Set("sensRaw", tostring(math.floor((st.sensitivity or 1) * 100 + 0.5)))
    model:Set("fovRaw", tostring(math.floor((st.fov or 1) * 100 + 0.5)))
    model:Set("volRaw", tostring(math.floor((st.volume or 1) * 100 + 0.5)))
    model:Set("mvolRaw", tostring(math.floor((st.musicVolume or 1) * 100 + 0.5)))
    model:Set("svolRaw", tostring(math.floor((st.sfxVolume or 1) * 100 + 0.5)))
    model:Set("sens", string.format("%.1f", st.sensitivity or 1))
    model:Set("fov", string.format("%.0f", (st.fov or 1) * 100))
    model:Set("vol", string.format("%.0f", (st.volume or 1) * 100))
    model:Set("mvol", string.format("%.0f", (st.musicVolume or 1) * 100))
    model:Set("svol", string.format("%.0f", (st.sfxVolume or 1) * 100))
    -- Avoid element:SetValue back into range inputs to prevent model->element->model change loops.
    self.syncingSettings = false
end

function Menus:flushSettingsSave()
    if not self.settingsDirty then return end
    self.settingsDirty = false
    self.settingsSaveT = 0
    State.Profile.settings = State.settings
    State.Profile.save()
end

function Menus:tickSettingsSave(dt)
    if not self.settingsDirty then return end
    self.settingsSaveT = self.settingsSaveT - dt
    if self.settingsSaveT <= 0 then self:flushSettingsSave() end
end

function Menus:setSetting(key, value, minv, maxv)
    State.settings = State.settings or { sensitivity = 1, fov = 1, volume = 1, musicVolume = 1, sfxVolume = 1 }
    State.settings[key] = math.max(minv, math.min(maxv, tonumber(value) or 1))
    if key == "volume" or key == "musicVolume" or key == "sfxVolume" then self:applyAudioVolumes() end
    self.settingsDirty = true
    self.settingsSaveT = 0.35
    self:syncSettingsModel()
end

function Menus:readRawSetting(field, fallback)
    local v = self.ctx.settingsModel and self.ctx.settingsModel:Get(field) or nil
    return tonumber(v) or fallback
end

function Menus:openMenu(mode)
    local doc = self.ctx.menuDoc
    if not doc then return end
    if (mode or "pause") == "pause" then
        self.ctx.closeAllItemWindows()
    end
    self.menuOpen = true
    self.menuMode = mode or "pause"
    if self.menuMode == "main" then
        State.mainMenuPending = false
    else
        Common.playSfx("ui_open.wav", 0.54)
    end
    State.paused = true
    local main = doc:GetElement("mainmenu")
    local pause = doc:GetElement("pausemenu")
    if main then main:SetClass("hidden", self.menuMode ~= "main") end
    if pause then pause:SetClass("hidden", self.menuMode ~= "pause") end
    Common.safeShow(doc, "interactive")
end

function Menus:closeMenu()
    if not self.menuOpen then return end
    self.menuOpen = false
    State.paused = false
    Common.playSfx("ui_close.wav", 0.50)
    Common.safeHide(self.ctx.menuDoc)
end

function Menus:openSettings()
    local doc = self.ctx.settingsDoc
    if not doc then return end
    if self.menuOpen then
        self.settingsReturnMenu = self.menuMode
        self.menuOpen = false
        Common.safeHide(self.ctx.menuDoc)
    end
    self.settingsOpen = true
    self:syncSettingsModel()
    Common.playSfx("ui_open.wav", 0.54)
    Common.safeShow(doc, "interactive")
end

function Menus:closeSettings()
    if not self.settingsOpen then return end
    self.settingsOpen = false
    self:flushSettingsSave()
    Common.playSfx("ui_close.wav", 0.50)
    Common.safeHide(self.ctx.settingsDoc)
    if self.settingsReturnMenu then
        local ret = self.settingsReturnMenu
        self.settingsReturnMenu = nil
        self:openMenu(ret)
    end
end

function Menus:showRaidEnd(reason)
    if self.endShown then return end
    self.endShown = true
    if reason == "extracted" then
        Audio.Play2D("game/audio/extract_done.wav")
    elseif reason == "dead" then
        Common.playSfx("ui_death.wav", 0.72, "session")
    end
    self.ctx.closeAllItemWindows()
    self:closeSettings()
    self:closeMenu()

    local endModel = self.ctx.endModel
    local endDoc = self.ctx.endDoc
    endModel:Set("title", UiCfg.RaidEndTitles[reason] or reason)
    endModel:Set("subtitle", UiCfg.RaidEndSubs[reason] or "")
    local lines = {}
    if reason == "extracted" then
        local byKey, ordered, total, totalCount = {}, {}, 0, 0
        for _, s in ipairs(State.lastRaidLoot or {}) do
            local k = s.id or s.name or "?"
            local val = (s.price or 0) * (s.count or 1)
            local entry = byKey[k]
            if not entry then
                entry = { name = s.name or k, count = s.count or 1, totalVal = val }
                byKey[k] = entry
                ordered[#ordered + 1] = entry
            else
                entry.count = entry.count + (s.count or 1)
                entry.totalVal = entry.totalVal + val
            end
            total = total + val
            totalCount = totalCount + (s.count or 1)
        end
        table.sort(ordered, function(a, b) return a.totalVal > b.totalVal end)
        for _, e in ipairs(ordered) do
            lines[#lines + 1] = { text = e.name .. " × " .. e.count .. " / " .. e.totalVal .. " ₽" }
        end
        if #lines == 0 then lines[1] = { text = "(пустые руки)" } end
        endModel:Set("summary", "ИТОГО: " .. total .. " ₽ / Предметов: " .. totalCount .. " / Время в рейде: " .. Common.fmtTime(State.raidTime))
    else
        endModel:Set("summary", "Время в рейде: " .. Common.fmtTime(State.raidTime) .. " / Баланс в убежище: " .. tostring(State.Profile.money) .. " ₽")
    end
    endModel:Set("lines", lines)

    local endIcon = endDoc:GetElement("end-status-icon")
    if endIcon then
        endIcon:SetInnerRml('<img src="game/ui/icons/' .. (reason == "extracted" and "ui_extract" or "ui_skull") .. '.png"/>')
    end
    local endPanel = endDoc:GetElement("endpanel")
    if endPanel then
        endPanel:SetClass("end-extracted", reason == "extracted")
        endPanel:SetClass("end-dead", reason ~= "extracted")
    end
    Common.safeShow(endDoc, "modal")
end

function Menus:startTransition(scenePath, beforeOpen)
    if self.levelTransition then return end
    self.ctx.closeAllItemWindows()
    self.settingsReturnMenu = nil
    self:closeSettings()
    self:closeMenu()
    self.endShown = false
    if self.ctx.endDoc then Common.safeHide(self.ctx.endDoc) end
    State.fadeSpeed = 2.6
    State.fadeTarget = 1.0
    self.levelTransition = { phase = "out", scene = scenePath, beforeOpen = beforeOpen, holdT = 0 }
end

function Menus:updateTransition(dt)
    local lt = self.levelTransition
    if not lt then return false end
    State.paused = true
    self.ctx.hideHudAndMarkers()
    if lt.phase == "out" then
        if (State.fadeCur or 0) >= 0.98 then
            if lt.beforeOpen then lt.beforeOpen() end
            Scene.OpenLevel(lt.scene)
            lt.phase = "hold"
            lt.holdT = 0.25
        end
    elseif lt.phase == "hold" then
        lt.holdT = lt.holdT - math.min(dt, 0.05)
        if lt.holdT <= 0 then
            State.fadeSpeed = 1.8
            State.fadeTarget = 0.0
            self.levelTransition = nil
            if self.ctx.markersDoc then Common.safeShow(self.ctx.markersDoc, "hud") end
        end
    end
    return true
end

function Menus:bindEvents()
    local menuDoc = self.ctx.menuDoc
    local settingsDoc = self.ctx.settingsDoc
    local endDoc = self.ctx.endDoc

    endDoc:On("end-restart", "mousedown", function()
        self:startTransition("game/scenes/hub.scene.json", function() State.raidEnded = nil end)
    end)
    for _, id in ipairs({ "menu-enter", "menu-settings", "menu-quit", "pause-resume", "pause-settings", "pause-hub", "pause-quit" }) do
        menuDoc:On(id, "mouseover", Common.playHover)
    end
    menuDoc:On("menu-enter", "mousedown", function() Common.playSfx("ui_select.wav", 0.55); self:closeMenu() end)
    menuDoc:On("menu-settings", "mousedown", function() Common.playSfx("ui_select.wav", 0.50); self:openSettings() end)
    menuDoc:On("menu-quit", "mousedown", function() Common.playSfx("ui_select.wav", 0.50); Game.Quit() end)
    menuDoc:On("pause-resume", "mousedown", function() Common.playSfx("ui_select.wav", 0.50); self:closeMenu() end)
    menuDoc:On("pause-settings", "mousedown", function() Common.playSfx("ui_select.wav", 0.50); self:openSettings() end)
    menuDoc:On("pause-hub", "mousedown", function()
        self:startTransition("game/scenes/hub.scene.json", function()
            if State.mode ~= "hub" and not State.raidEnded then State.endRaid("mia") end
            State.raidEnded = nil
        end)
    end)
    menuDoc:On("pause-quit", "mousedown", function() Game.Quit() end)
    settingsDoc:On("settings-close", "mousedown", function() self:closeSettings() end)
    settingsDoc:On("set-sens", "change", function() if not self.syncingSettings then self:setSetting("sensitivity", self:readRawSetting("sensRaw", 100) / 100, 0.3, 3.0) end end)
    settingsDoc:On("set-fov", "change", function() if not self.syncingSettings then self:setSetting("fov", self:readRawSetting("fovRaw", 100) / 100, 0.8, 1.25) end end)
    settingsDoc:On("set-vol", "change", function() if not self.syncingSettings then self:setSetting("volume", self:readRawSetting("volRaw", 100) / 100, 0.0, 1.0) end end)
    settingsDoc:On("set-mvol", "change", function() if not self.syncingSettings then self:setSetting("musicVolume", self:readRawSetting("mvolRaw", 100) / 100, 0.0, 1.0) end end)
    settingsDoc:On("set-svol", "change", function() if not self.syncingSettings then self:setSetting("sfxVolume", self:readRawSetting("svolRaw", 100) / 100, 0.0, 1.0) end end)
end

return Menus
