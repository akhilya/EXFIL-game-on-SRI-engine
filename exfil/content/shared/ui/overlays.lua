local State = require("shared.gamestate")
local UiCfg = require("shared.config.ui")
local Util = require("shared.util")
local Common = require("shared.ui.common")

local Overlays = {}
Overlays.__index = Overlays

local WM_COUNT, EH_COUNT = 14, 10

function Overlays.new(ctx)
    return setmetatable({
        ctx = ctx,
        stealthStatus = "",
        dmgSlotSprite = {},
        locBanner = nil,
        zoneProbeT = 0.0,
        zoneCooldowns = {},
        lastRaidZoneId = nil,
        lastHubWing = nil,
        ecgT = 0,
        ecgFrame = 0,
        ecgLastMode = "",
        lastHp = nil,
        hurtFlashT = 0,
        uiClock = 0,
    }, Overlays)
end

function Overlays:resetZones()
    self.lastHubWing = nil
    self.lastRaidZoneId = nil
end

function Overlays:updateStealthIcon()
    local hud = self.ctx.hudDoc
    if not hud then return end
    local alert, suspicious = false, false
    for _, e in pairs(State.enemies) do
        if e.targetIsPlayer then alert = true end
        if e.state == "investigate" or (e.awareness or 0) > 0.35 then suspicious = true end
    end
    local nextStatus = alert and "alert" or (suspicious and "sus" or (State.playerCrouched and "hidden" or ""))
    if nextStatus == self.stealthStatus then return end
    self.stealthStatus = nextStatus
    local el = hud:GetElement("stealthicon")
    if not el then return end
    if nextStatus == "" then
        el:SetClass("hidden", true)
    else
        local icon = nextStatus == "alert" and "ui_eye_alert" or (nextStatus == "sus" and "ui_eye_sus" or "ui_eye_off")
        el:SetInnerRml('<img src="game/ui/icons/' .. icon .. '.png"/>')
        el:SetClass("hidden", false)
    end
end

function Overlays:updateTopMode()
    local hud = self.ctx.hudDoc
    local timerEl = hud and hud:GetElement("timerhud") or nil
    local moneyEl = hud and hud:GetElement("moneyhud") or nil
    local hub = State.mode == "hub"
    if timerEl then timerEl:SetClass("hidden", hub) end
    if moneyEl then moneyEl:SetClass("hidden", not hub) end
    if hub and self.ctx.hudModel then self.ctx.hudModel:Set("money", tostring(State.Profile.money)) end
end

local function projectPct(ep, fwd, right, up, wp, fov, aspect)
    local sx, sy, z = Util.projectPoint(ep, fwd, right, up, wp, fov, aspect)
    if not sx then return nil end
    return sx * 100, sy * 100, z
end

function Overlays:updateWorldMarkers(uiHidden)
    local markersDoc = self.ctx.markersDoc
    if not markersDoc then return end
    local eye = State.eye
    if not eye or not eye:IsValid() or uiHidden then
        for i = 1, WM_COUNT do local m = markersDoc:GetElement("wm-" .. i); if m then m:SetClass("hidden", true) end end
        for i = 1, EH_COUNT do local m = markersDoc:GetElement("eh-" .. i); if m then m:SetClass("hidden", true) end end
        local exb = markersDoc:GetElement("exbeacon")
        if exb then exb:SetClass("hidden", true) end
        return
    end
    local okCam, ep, fwd, right, up = pcall(function()
        return eye:GetWorldPosition(), eye:Forward(), eye:Right(), eye:Up()
    end)
    if not okCam or not ep or not fwd or not right or not up then return end

    local fov, aspect = State.camFov or 1.2217, 16.0 / 9.0
    local limits = UiCfg.MarkerLimits
    local mi = 1
    local function mark(wp, zMax, zFull, targetEnt)
        if mi > WM_COUNT then return end
        local dist = (wp - ep):Length()
        if dist >= zMax then return end
        local sx, sy = projectPct(ep, fwd, right, up, wp, fov, aspect)
        if not sx or sx <= 2 or sx >= 98 or sy <= 2 or sy >= 98 then return end
        if dist > limits.losDist then
            local ignoreList = {}
            if Util.validEntity(targetEnt) then ignoreList[#ignoreList + 1] = targetEnt end
            if Util.validEntity(State.playerEntity) then ignoreList[#ignoreList + 1] = State.playerEntity end
            local hit, err = Physics.Linecast(ep, wp, { ignore = ignoreList, ignoreDescendants = true })
            if err == "" and hit ~= nil then return end
        end
        local alpha = Util.smoothstep(zMax, zFull, dist) * 0.95
        if alpha < 0.03 then return end
        local m = markersDoc:GetElement("wm-" .. mi)
        if m then
            m:SetProperty("left", string.format("%.2f%%", sx))
            m:SetProperty("top", string.format("%.2f%%", sy))
            m:SetProperty("opacity", string.format("%.2f", alpha))
            m:SetClass("near", dist < 3.5)
            m:SetClass("hidden", false)
        end
        mi = mi + 1
    end

    for _, cont in pairs(State.containers) do
        if not cont.looted and Util.validEntity(cont.entity) then
            local okWp, wp = pcall(function() return cont.entity:GetWorldPosition() end)
            if okWp and wp then mark(Vector3.new(wp.x, wp.y + 0.55, wp.z), limits.lootMaxDist, limits.lootFadeDist, cont.entity) end
        end
    end
    for _, ent in pairs(State.doors) do
        if type(ent) ~= "boolean" and Util.validEntity(ent) then
            local okWp, wp = pcall(function() return ent:GetWorldPosition() end)
            if okWp and wp then mark(Vector3.new(wp.x, wp.y + 1.0, wp.z), limits.doorMaxDist, limits.doorFadeDist, ent) end
        end
    end
    for i = mi, WM_COUNT do local m = markersDoc:GetElement("wm-" .. i); if m then m:SetClass("hidden", true) end end

    local ei = 1
    for _, e in pairs(State.enemies) do
        if ei > EH_COUNT then break end
        if Util.validEntity(e.entity) and e.hp and e.hp > 0 and e.maxHp then
            local okWp, wp = pcall(function() return e.entity:GetWorldPosition() end)
            if okWp and wp then
                local sx, sy, z = projectPct(ep, fwd, right, up, Vector3.new(wp.x, wp.y + 2.05, wp.z), fov, aspect)
                if sx and z < limits.enemyMaxDist and sx > 2 and sx < 98 and sy > 2 and sy < 98 then
                    local ignoreList = { e.entity }
                    if Util.validEntity(State.playerEntity) then ignoreList[2] = State.playerEntity end
                    local hit, err = Physics.Linecast(ep, Vector3.new(wp.x, wp.y + 1.45, wp.z), { ignore = ignoreList, ignoreDescendants = true })
                    if err == "" and hit == nil then
                        local bar = markersDoc:GetElement("eh-" .. ei)
                        local fill = markersDoc:GetElement("ehf-" .. ei)
                        if bar and fill then
                            bar:SetProperty("left", string.format("%.2f%%", sx))
                            bar:SetProperty("top", string.format("%.2f%%", sy))
                            bar:SetClass("hidden", false)
                            fill:SetClass("fac-scavs", e.faction == "scavs")
                            fill:SetClass("fac-raiders", e.faction == "raiders")
                            fill:SetProperty("width", string.format("%.0fdp", 48 * Util.clamp(e.hp / e.maxHp, 0, 1)))
                        end
                        ei = ei + 1
                    end
                end
            end
        end
    end
    for i = ei, EH_COUNT do local m = markersDoc:GetElement("eh-" .. i); if m then m:SetClass("hidden", true) end end

    local exb = markersDoc:GetElement("exbeacon")
    if exb then
        local ex = (State.mode ~= "hub" and State.extractions and State.extractions[1]) or nil
        if not ex then
            exb:SetClass("hidden", true)
        else
            local distF = math.sqrt((ex.x - ep.x) ^ 2 + (ex.z - ep.z) ^ 2)
            local sx, sy, z = projectPct(ep, fwd, right, up, Vector3.new(ex.x, 4.2, ex.z), fov, aspect)
            if distF <= limits.beaconMaxDist and sx and z > 0.2 and sx > 2 and sx < 98 and sy > 2 and sy < 98 then
                local alpha = Util.smoothstep(limits.beaconMaxDist, limits.beaconFullDist, distF) * 0.95
                if alpha >= 0.03 then
                    exb:SetProperty("left", string.format("%.2f%%", sx))
                    exb:SetProperty("top", string.format("%.2f%%", sy))
                    exb:SetProperty("opacity", string.format("%.2f", alpha))
                    exb:SetClass("hidden", false)
                    local txt = markersDoc:GetElement("exbeacon-txt")
                    if txt then txt:SetInnerRml(distF <= 7.0 and "БУНКЕР / ВЫХОД" or ("БУНКЕР / " .. tostring(math.floor(distF + 0.5)) .. "М")) end
                else
                    exb:SetClass("hidden", true)
                end
            else
                exb:SetClass("hidden", true)
            end
        end
    end
end

function Overlays:updateDamageIndicators(dt, hudVisible, endShown)
    local list = State.damageIndicators
    if not list then return end
    for i = #list, 1, -1 do
        list[i].t = list[i].t - dt
        if list[i].t <= 0 then table.remove(list, i) end
    end
    local hud = self.ctx.hudDoc
    if not hud then return end
    local eye = State.eye
    if not eye or not eye:IsValid() or endShown or not hudVisible or #list == 0 then
        for i = 1, 4 do local el = hud:GetElement("dmgind-" .. i); if el then el:SetClass("hidden", true) end end
        return
    end
    local okCam, ep, fwd, right = pcall(function() return eye:GetWorldPosition(), eye:Forward(), eye:Right() end)
    if not okCam or not ep or not fwd or not right then return end
    local fl = math.max(1e-4, math.sqrt(fwd.x * fwd.x + fwd.z * fwd.z))
    local rl = math.max(1e-4, math.sqrt(right.x * right.x + right.z * right.z))
    local fx, fz, rx, rz = fwd.x / fl, fwd.z / fl, right.x / rl, right.z / rl
    for i = 1, 4 do
        local el = hud:GetElement("dmgind-" .. i)
        local ind = list[i]
        if el and ind then
            local dx, dz = ind.x - ep.x, ind.z - ep.z
            local ang = math.atan(dx * rx + dz * rz, dx * fx + dz * fz)
            local deg = (math.deg(ang) % 360 + 360) % 360
            local spriteIdx = math.floor(deg / 22.5 + 0.5) % 16
            el:SetProperty("left", string.format("%.2f%%", 50.0 + math.sin(ang) * 7.5))
            el:SetProperty("top", string.format("%.2f%%", 50.0 - math.cos(ang) * 13.3))
            el:SetProperty("opacity", string.format("%.2f", (Util.clamp(ind.t / ind.maxT, 0, 1) ^ 0.75) * 0.95))
            if self.dmgSlotSprite[i] ~= spriteIdx then
                self.dmgSlotSprite[i] = spriteIdx
                el:SetInnerRml('<img src="game/ui/icons/dmg_dir_' .. spriteIdx .. '.png"/>')
            end
            el:SetClass("hidden", false)
        elseif el then
            el:SetClass("hidden", true)
        end
    end
end

function Overlays:showBanner(title, sub, kind)
    if not title or title == "" then return end
    kind = kind or "zone"
    local tcfg = UiCfg.BannerTiming[kind] or UiCfg.BannerTiming.zone
    self.locBanner = {
        title = title, sub = sub or "", kind = kind, t = 0.0,
        fadeIn = tcfg.fadeIn, hold = tcfg.hold, fadeOut = tcfg.fadeOut,
        total = tcfg.fadeIn + tcfg.hold + tcfg.fadeOut, audioPlayed = false,
    }
end

function Overlays:updateBanner(dt, blocked, fadingIn)
    local doc = self.ctx.markersDoc
    if not doc then return end
    local el = doc:GetElement("locbanner")
    if not el then return end

    if State.pendingBanner and not blocked and not fadingIn then
        local pb = State.pendingBanner
        State.pendingBanner = nil
        self:showBanner(pb.title, pb.sub, pb.kind)
    end
    local b = self.locBanner
    if not b or blocked then el:SetClass("hidden", true); return end

    if not b.audioPlayed then
        b.audioPlayed = true
        local tcfg = UiCfg.BannerTiming[b.kind] or UiCfg.BannerTiming.zone
        Common.playSfx(tcfg.sfx, tcfg.vol, tcfg.scope)
    end

    b.t = b.t + math.min(dt, 0.05)
    if b.t >= b.total then
        self.locBanner = nil
        el:SetClass("hidden", true)
        return
    end

    local alpha, inU = 1.0, 1.0
    if b.t < b.fadeIn then
        local u = Util.clamp(b.t / b.fadeIn, 0.0, 1.0)
        inU = 1.0 - (1.0 - u) ^ 3
        alpha = inU
    elseif b.t > b.fadeIn + b.hold then
        local u = Util.clamp((b.t - b.fadeIn - b.hold) / b.fadeOut, 0.0, 1.0)
        alpha = 1.0 - (u * u * (3.0 - 2.0 * u))
    end

    local isMinor = (b.kind ~= "level")
    el:SetClass("minor", isMinor)
    el:SetClass("hidden", false)
    el:SetProperty("opacity", string.format("%.3f", Util.clamp(alpha, 0.0, 1.0)))
    el:SetProperty("top", string.format("%.2f%%", (isMinor and 19.0 or 22.2) - inU * 1.8))

    local titleEl = doc:GetElement("locbanner-title")
    local subEl = doc:GetElement("locbanner-sub")
    local ruleEl = doc:GetElement("locbanner-rule")
    if titleEl then
        titleEl:SetInnerRml(b.title)
        local baseLs, targetLs = isMinor and 1.4 or 2.2, isMinor and 2.8 or 4.6
        titleEl:SetProperty("letter-spacing", string.format("%.2fdp", Util.lerp(baseLs, targetLs, inU)))
    end
    if subEl then subEl:SetInnerRml(b.sub); subEl:SetClass("hidden", b.sub == "") end
    if ruleEl then ruleEl:SetProperty("width", string.format("%.0fdp", (isMinor and 210 or 320) * inU)) end
end

function Overlays:updateZoneTracker(dt, blocked)
    for k, cd in pairs(self.zoneCooldowns) do
        if cd > 0 then self.zoneCooldowns[k] = math.max(0.0, cd - dt) end
    end
    self.zoneProbeT = self.zoneProbeT - dt
    if self.zoneProbeT > 0 or blocked then return end
    self.zoneProbeT = 0.25

    local pe = State.playerEntity
    if not Util.validEntity(pe) then return end
    local okP, pos = pcall(function() return pe:GetWorldPosition() end)
    if not okP or not pos then return end

    if State.mode == "hub" then
        local wing, title, sub
        if pos.x <= -4.7 then wing, title, sub = "west", "АРСЕНАЛ И СХРОН", "ЗАПАДНОЕ КРЫЛО"
        elseif pos.x >= 4.9 then wing, title, sub = "east", "СТРЕЛЬБИЩЕ", "ВОСТОЧНОЕ КРЫЛО"
        elseif pos.x > -4.2 and pos.x < 4.3 then wing, title, sub = "lounge", "ЖИЛАЯ ЗОНА", "УБЕЖИЩЕ"
        else return end
        if not self.lastHubWing then self.lastHubWing = wing; return end
        if wing ~= self.lastHubWing then
            self.lastHubWing = wing
            if (self.zoneCooldowns["hub_" .. wing] or 0) <= 0 then
                self.zoneCooldowns["hub_" .. wing] = 4.5
                self:showBanner(title, sub, "zone")
            end
        end
        return
    end

    if pos.y < -40.0 then self.lastRaidZoneId = "interior"; return end
    local map = State.currentMap
    local zones = map and map.zones
    if not zones then return end
    local matched = nil
    for _, z in ipairs(zones) do
        if (pos.x - z.x) ^ 2 + (pos.z - z.z) ^ 2 <= z.r * z.r then matched = z; break end
    end
    if not matched then self.lastRaidZoneId = nil; return end
    if self.lastRaidZoneId == nil and (State.raidTime or 0) < 4.5 and matched.id == "bunker" then
        self.lastRaidZoneId = matched.id
        return
    end
    if matched.id ~= self.lastRaidZoneId then
        self.lastRaidZoneId = matched.id
        if (self.zoneCooldowns[matched.id] or 0) <= 0 then
            self.zoneCooldowns[matched.id] = 14.0
            self:showBanner(matched.name, map.title or map.name, "zone")
        end
    end
end

function Overlays:updateEcgAndHurt(dt, hudVisible, invOpen, endShown)
    local hud = self.ctx.hudDoc
    local invDoc = self.ctx.inventoryDoc
    local hm = hud and hud:GetElement("hitmarker")
    if hm then
        if (State.hitmarkerT or 0) > 0 then
            State.hitmarkerT = math.max(0, State.hitmarkerT - dt)
            hm:SetClass("hidden", false)
            hm:SetClass("head", State.hitmarkerHead == true)
        else
            hm:SetClass("hidden", true)
        end
    end

    local hpNow = State.health or 100
    local frac = hpNow / math.max(1, State.maxHealth or 100)
    local mode = (frac > 0.60 and "fine") or (frac > 0.25 and "caution") or "danger"
    local label = (mode == "fine" and "НОРМА") or (mode == "caution" and "ОСТОРОЖНО") or "ОПАСНОСТЬ"
    local step = (mode == "fine" and 0.15) or (mode == "caution" and 0.11) or 0.08
    local modeChanged = (mode ~= self.ecgLastMode)
    if modeChanged then
        self.ecgLastMode = mode
        if self.ctx.hudModel then self.ctx.hudModel:Set("conditionText", label) end
        if self.ctx.inventoryModel then self.ctx.inventoryModel:Set("conditionText", label) end
        for _, el in ipairs({ hud and hud:GetElement("hud-ecg-label"), invDoc and invDoc:GetElement("inv-ecg-status") }) do
            if el then
                el:SetClass("cond-fine", mode == "fine")
                el:SetClass("cond-caution", mode == "caution")
                el:SetClass("cond-danger", mode == "danger")
            end
        end
    end
    self.ecgT = self.ecgT + dt
    if self.ecgT >= step or modeChanged then
        if self.ecgT >= step then self.ecgT = 0; self.ecgFrame = (self.ecgFrame + 1) % 8 end
        local src = "game/ui/ecg/ecg_" .. mode .. "_f" .. self.ecgFrame .. ".png"
        if hudVisible and hud then
            local he = hud:GetElement("hud-ecg-img")
            if he then he:SetInnerRml('<img src="' .. src .. '"/>') end
        end
        if invOpen and invDoc then
            local ie = invDoc:GetElement("inv-ecg-img")
            if ie then ie:SetInnerRml('<img class="ecg-monitor" src="' .. src .. '"/>') end
        end
    end

    if hpNow < (self.lastHp or hpNow) then
        self.hurtFlashT = 0.22
        State.shake = math.min(1.4, (State.shake or 0) + 0.35 + ((self.lastHp or hpNow) - hpNow) * 0.03)
    end
    self.lastHp = hpNow
    if self.hurtFlashT > 0 then self.hurtFlashT = self.hurtFlashT - dt end
    local base = math.max(0, (0.55 - frac) / 0.55)
    if self.hurtFlashT > 0 then base = math.min(1, base + 0.55) end
    State.hurtFx = (State.hurtFx or 0) + (base - (State.hurtFx or 0)) * math.min(1, dt * 5)

    self.uiClock = self.uiClock + dt
    local wt = hud and hud:GetElement("warntime")
    if wt then
        local lowTime = ((State.raidDuration or 1800) - (State.raidTime or 0)) < 90 and not endShown
        wt:SetClass("hidden", not lowTime)
        if lowTime then wt:SetClass("dim", math.floor(self.uiClock * 2.2) % 2 == 1) end
    end
end

return Overlays
